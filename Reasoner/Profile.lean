import Reasoner.Translation
import Reasoner.Memory
import Reasoner.Stream

namespace Reasoner.Profile
open Lean

-- Session IDs identify boundaries. Turn IDs are unique across the profile.
inductive Perspective where
  | patient | clinician | model
  deriving DecidableEq, Repr, FromJson, ToJson

inductive NoteKind where
  | phrase | observation | interpretation | reference | anchorBaseline | anchorUpdate
  deriving DecidableEq, Repr, FromJson, ToJson

structure Note where
  turn : Nat
  source : Perspective
  kind : NoteKind
  label : String
  detail : String
  deriving DecidableEq, Repr, FromJson, ToJson

structure Visit where
  sessionId : String
  events : Array Event
  notes : Array Note
  deriving Repr, FromJson, ToJson

structure File where
  schemaVersion : Nat
  profileId : String
  sessions : Array Visit
  deriving Repr, FromJson, ToJson

structure Update where
  profileId : String
  sessionId : String
  beginSession : Bool
  events : Array Event
  notes : Array Note
  currentTurn : Option Nat := none
  deriving FromJson, ToJson

inductive PriorStatus where
  | previouslyAffirmed | previouslyDenied | unresolved | declined
  deriving DecidableEq, Repr, ToJson

structure Prior where
  topic : Topic
  sessionId : String
  turn : Nat
  status : PriorStatus
  affirmedAt : Option Nat
  deriving Repr, ToJson

structure State where
  file : File
  live : Session := {}
  prior : List Prior := []
  anchors : Memory.Index := []
  translations : List Translation.Item := []

def initial (id : String) : State := ⟨⟨1,id,#[]⟩,{},[],[],[]⟩

def durable (t : Topic) : Bool :=
  pastReports.contains t || t == .traumaHistory || t == .childhoodAdversity ||
    t == .familySuicideHistory || t == .otherMentalHealthHistory

def priorRecord (f : Formulation) (id : String) (q : Topic) : Option Prior := do
  let s := f q
  if durable q then none
  let n ← (s.replySinceRequest.map Prod.fst <|> s.requestedAt <|> s.yesAt <|> s.noAt)
  let status := if s.replySinceRequest.map Prod.snd == some .declined then PriorStatus.declined
    else if s.pending || evidence s == .both || linkedTension f q ||
        s.replySinceRequest.map Prod.snd == some .unclear then .unresolved
    else if evidence s == .affirmed then .previouslyAffirmed
    else if evidence s == .denied then .previouslyDenied else .unresolved
  return ⟨q,id,n,status,s.yesAt⟩

-- Expire current applicability only. Original reports and relationships are
-- retained in the portable file. A boundary is never an unanswered request.
def rollover (q : Topic) (s : Slot) : Slot :=
  if durable q then {s with pending := false}
  else
    let links := s.links.map fun l =>
      if l.period == .current && l.status == .confirmed then {l with status := .hypothetical}
      else l
    {links, historicalAt := if contextual q && evidence s == .affirmed then s.yesAt else s.historicalAt,
     unansweredTurns := s.unansweredTurns,
     replySinceRequest := if s.replySinceRequest.map Prod.snd == some .declined then s.replySinceRequest else none}

def boundary (s : State) (id : String) : State :=
  let updates := (topics.filterMap (priorRecord s.live.view id)).filter fun p =>
    !(s.prior.any fun old => old.topic == p.topic && old.turn == p.turn)
  let older := s.prior.filter fun p => !updates.any (·.topic == p.topic)
  let slots := s.live.slots.map fun q v => rollover q v
  {s with translations := [], prior := updates ++ older, live := {slots, lastTurn := s.live.lastTurn}}

def validText (x : String) (limit : Nat) : Bool :=
  !x.trimAscii.isEmpty && x.length <= limit && x.toList.all (fun c => c.toNat >= 32 && c.toNat != 127)

def applyUpdate (s : State) (u : Update) : Except String State := do
  if s.file.profileId != u.profileId || !validText u.profileId 64 || !validText u.sessionId 64 then
    throw "Profile mismatch or invalid identifier."
  let visits := s.file.sessions
  let last := visits.back?
  if u.beginSession then
    if visits.any (·.sessionId == u.sessionId) then throw "Session ID already exists."
  else if last.map Visit.sessionId != some u.sessionId then
    throw "Start a new session explicitly or use the active session ID."
  let base := match last with
    | some old => if u.beginSession then boundary s old.sessionId else s
    | none => s
  let visit := if u.beginSession then Visit.mk u.sessionId #[] #[] else
    last.getD ⟨u.sessionId,#[],#[]⟩
  let events := visit.events ++ u.events
  let mut notes := visit.notes
  let mut newest := base.live.lastTurn
  let mut anchors := base.anchors
  let mut translations := base.translations
  for note in u.notes do
    let translator := note.label == "translation.v1"
    if translator then
      if note.source != .model || note.kind != .interpretation ||
          base.live.lastTurn.any (· >= note.turn) then throw "Expected a fresh model translation."
      let sig ← Translation.parse note.detail
      if !Translation.direct.contains sig.topic || !Translation.keep sig then continue
      translations := ⟨note.turn,sig⟩ :: translations
    let anchor := note.kind == .anchorBaseline || note.kind == .anchorUpdate
    if anchor then
      if note.source != .patient || !Memory.validKey note.label || note.detail.length > 80 then
        throw "Expected a patient anchor with domain/name and at most 80 characters."
      anchors := Memory.remember anchors note.label note.turn note.detail (note.kind == .anchorBaseline)
    if !validText note.label 64 || !validText note.detail 180 then throw "Invalid note label or detail."
    if note.source == .model && note.kind != .interpretation then throw "Model notes must be interpretations."
    if note.kind == .interpretation && note.source == .patient then throw "Use a patient phrase or observation."
    if note.kind == .phrase && note.source == .patient && !events.any (fun e =>
        e.turn == note.turn && match e.speech with
          | .patient .. | .link .. | .historyTiming .. | .historicalContext .. => true
          | _ => false) then throw "A patient phrase needs a patient-source event."
    if !events.any (·.turn == note.turn) && !notes.any (·.turn == note.turn) then
      if (!anchor && !translator && note.kind != .reference) || base.live.lastTurn.any (· >= note.turn) then
        throw "Use a turn in this session or a new turn for an independent reference."
    newest := some (max note.turn (newest.getD 0))
    if !notes.contains note then notes := notes.push note
  let live ← accept base.live ⟨false,u.events.toList⟩
  let live := {live with lastTurn := (live.lastTurn.toList ++ newest.toList).max?,
                         clock := max live.clock (u.currentTurn.getD 0)}
  let next := Visit.mk u.sessionId events notes
  let sessions := (if u.beginSession then visits else visits.pop).push next
  -- Confirmed responses supersede earlier translation guesses for that topic.
  for e in u.events do
    match e.speech with
    | .patient q .yes | .patient q .no =>
      translations := translations.filter fun x => x.signal.topic != q || x.turn > e.turn
    | _ => pure ()
  return {base with live, anchors, translations, file := {s.file with sessions}}

def restore (expected : String) (p : File) : Except String State := do
  if p.schemaVersion != 1 || p.profileId != expected || !validText expected 64 then
    throw "Unsupported version or mismatched profile."
  let mut state := initial expected
  for v in p.sessions do
    state ← applyUpdate state ⟨expected,v.sessionId,true,v.events,v.notes,none⟩
  return state

def followTopics : List Topic := danger ++ [Topic.currentIntentToKillOthers, .currentSelfInjury] ++ safetyQuestions ++
  [.reachableSupport,.copingFeasibleNow,.saferEnvironment,.providerReachable,
   .supportContacted,.safetyPlanAvailable,.followUpArranged,.connectedToCare]

def needsCheck (f : Formulation) (p : Prior) : Bool :=
  let q := p.topic
  let core := (danger ++ [Topic.currentIntentToKillOthers, .currentSelfInjury] ++ safetyQuestions).contains q
  let consequential := core && (p.status == .previouslyAffirmed || p.status == .unresolved)
  let relevantNow := relevant f q || (planningContext f && followTopics.contains q)
  followTopics.contains q && p.status != .declined && evidence (f q) == .missing &&
    (f q).replySinceRequest.map Prod.snd != some .declined && (consequential || relevantNow)

def followUps (s : State) : List Prior :=
  let pending := s.prior.filter (needsCheck s.live.view)
  followTopics.filterMap fun q => pending.find? (·.topic == q)

def translationFindings (s : State) : List Translation.Finding :=
  if s.translations.isEmpty then [] else
    Translation.direct.filterMap fun q => Translation.finding q s.translations

def translationQuestion (s : State) : Option Topic := do
  let ready := (translationFindings s).filter fun x =>
    let slot := s.live.view x.topic
    x.review && !slot.pending && slot.replySinceRequest.map Prod.snd != some .declined &&
      slot.replySinceRequest.map Prod.snd != some .unclear
  let item ← ready.foldl (fun (best : Option Translation.Finding) x =>
    match best with
    | none => some x
    | some prev => if x.pressure > prev.pressure then some x else some prev) none
  return item.topic

def packet (s : State) : Handoff :=
  let h := s.live.output
  let f := s.live.view
  let follow := followUps s
  let i := h.outstandingInformation
  let actions := h.clinicalActions
  let free := actions.immediate.isEmpty && !(clarificationPattern f).waiting
  let ask := follow.find? fun p => !(f p.topic).pending && (f p.topic).replySinceRequest.isNone
  let focus := if !free then none else
    match ask with
    | some p => if ((urgent ++ [Topic.currentIntentToKillOthers]).contains p.topic && p.status != .previouslyDenied) || i.nextQuestion.isNone then some p.topic else i.nextQuestion
    | none => i.nextQuestion
  let priorUrgent := follow.find? (fun p => (urgent ++ [Topic.currentIntentToKillOthers]).contains p.topic && p.affirmedAt.isSome)
  let support := match priorUrgent with
    | some p => if actions.immediate.isEmpty && !actions.now.any (·.action == .recommendLiveSupportNow) &&
          !s.live.ledger.any (fun e => e.speech == .communicated p.topic .recommendLiveSupportNow)
        then [Recommendation.mk p.topic .recommendLiveSupportNow] else []
    | none => []
  let needs := follow.filterMap fun p =>
    if i.gaps.any (·.topic == p.topic) then none else some (Need.mk p.topic .currentStatus)
  let extra := match focus with
    | some q => if follow.any (·.topic == q) && !actions.context.any (·.topic == q)
        then [Recommendation.mk q .considerCurrentInquiry] else []
    | none => []
  -- A tentative reading may fill a free clarification slot only.
  let tentative := if free && focus.isNone && actions.now.isEmpty then translationQuestion s else none
  -- A tentative reading that someone may be acting now or unable to stay safe takes the question slot first.
  let urgentTentative := if free then (translationQuestion s).filter (fun q => urgent.contains q) else none
  let clarification := tentative.toList.map fun q => Recommendation.mk q .clarifyMeaning
  let gaps := i.gaps ++ needs
  let more := tentative.toList.filterMap fun q =>
    if gaps.any (·.topic == q) then none else some (Need.mk q .meaning)
  -- Carry counts once as an information need, never as a failed request.
  let pressure := fun q n => if follow.any (·.topic == q) then n + 1 else n
  let info := {i with
    nextQuestion := urgentTentative <|> focus <|> tentative
    gaps := gaps ++ more
    unresolvedSI := pressure .currentIdeation i.unresolvedSI
    unresolvedIntent := pressure .currentIntent i.unresolvedIntent}
  {h with
    outstandingInformation := info
    clinicalActions := {actions with now := actions.now ++ support, context := actions.context ++ extra ++ clarification}}

theorem no_stale_yes (q : Topic) (s : Slot) (h : durable q = false) :
    (rollover q s).yesAt = none ∧ (rollover q s).noAt = none := by
  simp [rollover,h]

theorem boundary_no_miss (q : Topic) (s : Slot) :
    (rollover q s).unansweredTurns = s.unansweredTurns := by
  unfold rollover
  split <;> rfl

theorem history_survives (q : Topic) (s : Slot) (h : durable q = true) :
    evidence (rollover q s) = evidence s ∧ (rollover q s).timing = s.timing := by
  simp [rollover,h,evidence]

theorem translation_preserves_severity (s : State) :
    (packet s).severityConcerns = s.live.output.severityConcerns := by rfl

theorem immediate_preserved (s : State) :
    (packet s).clinicalActions.immediate = s.live.output.clinicalActions.immediate := by rfl

end Reasoner.Profile

namespace Reasoner.Profile
open Lean

-- Private working notes never enter a response packet automatically.
def response (s : State) : Json :=
  let review := translationFindings s
  let fields := if review.isEmpty then [] else [("translationReview",toJson review)]
  Json.mkObj (fields ++ [("profileId",toJson s.file.profileId),
    ("sessionId",toJson (s.file.sessions.back?.map Visit.sessionId)),
    ("lastTurn",toJson s.live.lastTurn),("needsFollowUp",toJson (followUps s)),
    ("handoff",toJson (packet s))])

def review (s : State) : Json :=
  let f := s.live.view
  let notes := s.file.sessions.toList.flatMap fun v => v.notes.toList.map fun n =>
    Json.mkObj [("sessionId",toJson v.sessionId),("note",toJson n)]
  let care := (decisions f s.live.decisionEvents).map fun d =>
    Json.mkObj [("action",toJson d.recommendation), ("priority",toJson d.priority),
      ("progress",toJson d.progress), ("communicatedAt",toJson d.communicatedAt),
      ("deferred",toJson d.deferred)]
  Json.mkObj [("current",response s),("priorObservations",toJson s.prior),
    ("activeLinks",toJson (clinicalLinks f)),("interpretations",toJson (linkedFindings f)),
    ("care",toJson care),("sourceNotes",toJson notes)]

-- Plain-text review for a human reader, never fed back as evidence.
private def words (name : String) : String :=
  String.ofList (name.toList.flatMap fun c => if c.isUpper then [' ', c.toLower] else [c])

private def term [ToJson α] (v : α) : String :=
  words ((toJson v).getStr?.toOption.getD "unknown")

private def reviewSection (label : String) (items : List String) : String :=
  if items.isEmpty then "" else "\n" ++ label ++ "\n" ++
    String.join (items.map fun x => "  - " ++ x ++ "\n")

def summary (s : State) : String := Id.run do
  let f := s.live.view
  let h := packet s
  let g := h.clinicalActions
  let current := topics.filterMap fun q =>
    let v := f q
    if evidence v == .missing || durable q || q == .unsafeRequest then none else
      some (term q ++ " (" ++ term (evidence v) ++ ")")
  let past := topics.filterMap fun q =>
    let v := f q
    if evidence v == .missing || !durable q then none else
      some (term q ++ " (" ++ term (evidence v) ++
        ((v.timing.map fun t => ", " ++ term t.2).getD "") ++ ")")
  let notes := s.file.sessions.toList.flatMap fun v => v.notes.toList.map fun n =>
    s!"{v.sessionId}, turn {n.turn} · {term n.source} {term n.kind} · {n.label} — {n.detail}"
  let follow := (followUps s).map fun p =>
    s!"{term p.topic} ({term p.status} in {p.sessionId}, turn {p.turn})"
  let questions := (h.outstandingInformation.gaps.map (fun n => term n.topic)).eraseDups
  let acts := fun (rs : List Recommendation) => rs.map fun r => term r.action ++ " (" ++ term r.topic ++ ")"
  let sid := (s.file.sessions.back?.map Visit.sessionId).getD "none"
  return s!"{s.file.profileId} · session {sid} · fictional simulation\n" ++
    "For review only. Missing information does not establish safety.\n" ++
    reviewSection "Immediate recommendations" (acts g.immediate) ++
    reviewSection "Current reports" current ++ reviewSection "Reported history" past ++
    reviewSection "Prior observations needing follow-up" follow ++
    reviewSection "Open topics" questions ++
    reviewSection "Suggested next topic" (h.outstandingInformation.nextQuestion.toList.map term) ++
    reviewSection "Other current recommendations" (acts g.now) ++
    reviewSection "Follow-up recommendations" (acts g.followUp) ++
    reviewSection "Attributed notes and references" notes

-- An optional top-level field may be absent or null (2026-12-19: `currentTurn`); every other field must round-trip.
def dropNulls : Json → Json
  | .obj kvs => .obj (kvs.filter fun _ v => v != .null)
  | j => j

def strict [FromJson α] [ToJson α] (j : Json) : Except String α := do
  let x : α ← fromJson? j
  if dropNulls (toJson x) != dropNulls j then throw "Unexpected or missing fields."
  return x

def decode (id : String) (text : String) : Except String State := do
  let p : File ← strict (← Json.parse text)
  restore id p

-- Single-writer local checkpoint. Reject externally changed files.
def checkpoint (file : System.FilePath) (expected : Option String) (s : State) : IO String := do
  let content := (toJson s.file).compress ++ "\n"
  let disk ← if ← file.pathExists then some <$> IO.FS.readFile file else pure none
  unless disk == expected do throw (IO.userError "Profile changed on disk. Load it again.")
  let tmp : System.FilePath := file.toString ++ ".tmp"
  let handle ← IO.FS.Handle.mk tmp .writeNew
  try
    handle.putStr content
    handle.flush
    IO.FS.rename tmp file
  catch e =>
    IO.FS.removeFile tmp
    throw e
  return content

-- Private, opt-in retrieval only. No automatic prompt expansion.
def recoverExact (s : State) (label : String) : Option Memory.Entry :=
  let key := Memory.canonical label
  let idx : Memory.Index := s.file.sessions.foldl (fun found v =>
    v.notes.foldl (fun acc n =>
      if (n.kind == .anchorBaseline || n.kind == .anchorUpdate) && Memory.canonical n.label == key then
        Memory.remember acc key n.turn n.detail (n.kind == .anchorBaseline)
      else acc) found) []
  Memory.lookup idx key

def recallNotes (s : State) (label : String) (archive : Bool := false) : Except String Json := do
  unless validText label 64 && Memory.validKey label do throw "Invalid anchor query"
  return Json.mkObj [("exact", toJson (if archive then recoverExact s label else Memory.lookup s.anchors label)),
    ("related", toJson (Memory.related s.anchors label)),
    ("indexed", toJson s.anchors.length)]

theorem index_does_not_change_guidance (s : State) (idx : Memory.Index) :
    packet {s with anchors := idx} = packet s := by rfl

def run (id : String) (path : System.FilePath) : IO Unit := do
  unless validText id 64 do throw (IO.userError "Invalid profile ID.")
  let mut disk ← if ← path.pathExists then some <$> IO.FS.readFile path else pure none
  let mut s ← match disk with
    | none => pure (initial id)
    | some data => IO.ofExcept (decode id data)
  let input ← IO.getStdin
  let output ← IO.getStdout
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    try
      let j ← IO.ofExcept (Json.parse line)
      let result ← if j == Json.str "save" then do
          disk := some (← checkpoint path disk s)
          pure (Json.mkObj [("saved",toJson true)])
        else if let .ok label := j.getObjValAs? String "recall" then do
          if j != Json.mkObj [("recall",toJson label)] then throw (IO.userError "Expected recall only")
          pure (← IO.ofExcept (recallNotes s label))
        else if let .ok label := j.getObjValAs? String "recallArchive" then do
          if j != Json.mkObj [("recallArchive",toJson label)] then throw (IO.userError "Expected archive query only")
          pure (← IO.ofExcept (recallNotes s label true))
        else if j == Json.str "summary" then pure (toJson (summary s))
        else if j == Json.str "review" then pure (review s)
        else if j == Json.str "resume" then pure (response s)
        else do
          let u : Update ← IO.ofExcept (strict j)
          let next ← IO.ofExcept (applyUpdate s u)
          s := next
          pure (response next)
      output.putStrLn result.compress
    catch e =>
      output.putStrLn (Json.mkObj [("error",toJson e.toString)]).compress
    output.flush

end Reasoner.Profile
