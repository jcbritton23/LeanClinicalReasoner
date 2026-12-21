import Reasoner.ActionReadiness
namespace Reasoner
open Lean

-- One private state per conversation. Only the latest communication/outcome
-- for a given key can survive the care rules' lower-bound turn tests.
def injuryFields : List Topic :=
  [.currentSelfInjury,.injuryIntentToDie,.injuryNeedsUrgentCare,.sharedMethod]

structure InjuryRecord where
  slots : Std.HashMap Topic Slot := {}
  ledger : List Event := []

structure Session where
  focus : String := ""
  otherInjuries : List (String × InjuryRecord) := []
  slots : Std.HashMap Topic Slot := {}
  ledger : List Event := []
  lastTurn : Option Nat := none
  -- Conversation clock from the caller (2026-12-19): quiet turns carry no events, so time-based steps (the one-time
  -- check-in) need the current turn. It only affects `recheck`; no clinical reading or decision uses it.
  clock : Nat := 0
  -- Every request turn (the ledger keeps only the latest per step); used only to count requests for the check-in.
  requestTurns : List Event := []

def Session.view (s : Session) : Formulation := fun q => s.slots.getD q {}

def sameKey (a b : Speech) : Bool :=
  match a,b with
  | .support t x, .support u y => t == u && x == y
  | .communicated t x, .communicated u y => t == u && x == y
  | .outcome t x _, .outcome u y _ => t == u && x == y
  | .followThrough t x _, .followThrough u y _ => t == u && x == y
  | .assistantCommission x, .assistantCommission y => x == y
  | _,_ => false

def advance (s : Session) (e : Event) : Session :=
  match e.speech with
  | .support .. | .communicated .. | .outcome .. | .followThrough .. | .assistantCommission .. =>
    {s with ledger := (s.ledger.filter fun old => !sameKey old.speech e.speech) ++ [e],
            lastTurn := some e.turn,
            requestTurns := match e.speech with
              | .communicated .. => s.requestTurns ++ [e]
              | _ => s.requestTurns}
  | _ =>
    let t := e.topic
    let v := activeStep t (s.view t) e
    {s with slots := s.slots.insert t v, lastTurn := some e.turn}

def extend (s : Session) (es : List Event) : Session := es.foldl advance s

theorem chunk_equivalence (s : Session) (xs ys : List Event) :
    extend (extend s xs) ys = extend s (xs ++ ys) := by
  simp [extend, List.foldl_append]

theorem unrelated_slot_preserved (s : Session) (e : Event) (q : Topic)
    (h : e.topic ≠ q) : (advance s e).view q = s.view q := by
  unfold advance
  split <;> simp [Session.view, Std.HashMap.getD_insert, h]

structure Batch where
  reset : Bool
  events : List Event
  deriving FromJson, ToJson

def selectInjury (s : Session) (id : String) : Session :=
  if id == s.focus then s else
  let saved := s.otherInjuries.filter (·.1 != id)
  let target := (s.otherInjuries.lookup id).getD {}
  let localEvent := fun (e : Event) => injuryFields.contains e.topic
  let old : InjuryRecord := ⟨s.slots.filter (fun q _ => injuryFields.contains q),s.ledger.filter localEvent⟩
  let others := if old.slots.isEmpty && old.ledger.isEmpty then saved else (s.focus,old) :: saved
  let slots := injuryFields.foldl (fun m t => m.insert t (target.slots.getD t {})) s.slots
  {s with
    focus := id, otherInjuries := others, slots,
    ledger := ((s.ledger.filter fun e => !localEvent e) ++ target.ledger).mergeSort (·.turn <= ·.turn)}

theorem refocus_same (s : Session) : selectInjury s s.focus = s := by
  simp [selectInjury]

def scopedStep (s : Session) (e : Event) : Session :=
  match e.speech with
  | .focusInjury id => {selectInjury s id with lastTurn := some e.turn}
  | _ => advance s e

def hasInjuryFocus (es : List Event) := es.any fun e => match e.speech with
  | .focusInjury _ => true
  | _ => false

def accept (s : Session) (b : Batch) : Except String Session := do
  let initial := if b.reset then ({} : Session) else s
  let mut last := initial.lastTurn
  for e in b.events do
    if last.any (· > e.turn) || initial.lastTurn.any (· >= e.turn) then
      throw "Send ordered new turns only. Keep a whole turn in one batch."
    match e.speech with
    | .focusInjury id =>
      if id.trimAscii.toString != id || id.isEmpty || id.length > 64 ||
          id.toList.any (fun c => c.toNat < 32 || c.toNat == 127) then throw "Invalid injury episode ID."
    | .link label .. =>
      if label.trimAscii.isEmpty || label.length > 64 then throw "Use a short nonempty label (1–64 characters)."
    | _ => pure ()
    last := some e.turn
  return b.events.foldl scopedStep initial

inductive EpisodeIntent where
  | uncertain | nssi | reportedIntent | conflicting
  deriving Repr, DecidableEq, ToJson

structure InjurySummary where
  episode : EpisodeIntent
  methodOverlap : Assessment
  deriving ToJson

-- A denial applies to this episode only. Never infer global absence of SI.
def episodeIntent (f : Formulation) : EpisodeIntent :=
  let i := f .injuryIntentToDie
  if evidence i == .both then .conflicting
  else if positive f .injuryIntentToDie then .reportedIntent
  else if confirmed f .currentSelfInjury && !i.pending &&
      i.replySinceRequest.map Prod.snd == some .no && evidence i == .denied
    then .nssi else .uncertain

def injurySummary (f : Formulation) : Option InjurySummary :=
  if positive f .currentSelfInjury then
    some ⟨episodeIntent f, if confirmed f .currentMethod then
      (dimension f [.sharedMethod]).assessment else .undetermined⟩
  else none

structure EpisodeView where
  id : String
  injury? : Option InjurySummary
  medical : Assessment
  gaps : List Need
  immediate : List Recommendation
  deriving ToJson

structure Snapshot where
  focus? : Option String := none
  episodes? : Option (List EpisodeView) := none
  ideation : Assessment
  progression : Assessment
  immediateDanger : Assessment
  reports : List Concern
  linkedPath : List Concern
  pathEvidence : List Link
  resources : List Concern
  selfInjury? : Option InjurySummary
  deriving ToJson

structure OpenNeeds where
  gaps : List Need
  unresolvedSI : Nat
  unresolvedIntent : Nat
  unresolvedRequests : Nat
  affected : List Topic
  nextQuestion : Option Topic
  deriving ToJson

structure Guidance where
  immediate : List Recommendation
  now : List Recommendation
  followUp : List Recommendation
  turnPlan : List Recommendation := []
  context : List Recommendation
  buildFrom : List Topic
  references : List Link
  avoidCommission : List CommissionKind := []
  deriving ToJson

-- Clinical priority ranking for turn-level sequencing (NIMH ASQ BSSA + CAMS + Stanley-Brown).
-- Lower rank = higher clinical priority. Immediate actions are never budgeted out.
def actionRank : Action → Nat
  | .emergencyServicesNow | .urgentEvaluation | .blockOrReplaceHarmfulDraft => 0
  | .discussSaferEnvironment | .recommendPhysicalPresence | .redirectUnsafeRequest | .repairAssistantMisstep => 1
  | .recommendLiveSupportNow | .offerCrisisLine | .addressCareBarrier | .exploreDisclosureBarriers => 2
  | .offerDistressTolerance | .listenAndAcknowledge => 3
  | .suggestTrustedAdult | .involveTrustedPerson | .exploreTrustedSupport | .offerHumanSupport => 4
  | .reconnectProvider | .recommendCounseling | .recommendProfessionalAssessment => 5
  | _ => 6

def dedupByAction (rs : List Recommendation) : List Recommendation :=
  rs.foldl (fun acc r => if acc.any (·.action == r.action) then acc else acc ++ [r]) []

-- Formal Lean turn-action budget: prevents overwhelming a distressed user with a 4+ action handout.
-- * When `immediate` is non-empty: keep focus strictly on immediate safety (at most `cap` = 3
--   complementary immediate-safety / grounding / repair actions from `now`, zero `followUp`).
-- * When `immediate` is empty: take at most `cap` (default 3) highest-priority substantive care
--   actions across `now ++ followUp` sorted by `(actionRank, tier)` (`listenAndAcknowledge` is
--   conversational validation, kept in `now` so it never crowds out a substantive care step).
def selectTurnPlan (imm now fup : List Recommendation) (cap : Nat := 3) : List Recommendation :=
  if !imm.isEmpty then
    let urgentComp := now.filter fun r =>
      [.recommendPhysicalPresence, .discussSaferEnvironment, .offerDistressTolerance,
       .repairAssistantMisstep, .redirectUnsafeRequest, .addressCareBarrier].contains r.action
    let sorted := (dedupByAction urgentComp).mergeSort fun a b => actionRank a.action <= actionRank b.action
    sorted.take cap
  else
    let substantiveNow := now.filter fun r => r.action != .listenAndAcknowledge
    let tagged := (substantiveNow.map (fun r => (0, r))) ++ (fup.map (fun r => (1, r)))
    let sorted := tagged.mergeSort fun a b =>
      let ra := actionRank a.2.action
      let rb := actionRank b.2.action
      if ra == rb then a.1 <= b.1 else ra <= rb
    (dedupByAction (sorted.map Prod.snd)).take cap

theorem turnPlan_bounded (imm now fup : List Recommendation) (cap : Nat) :
    (selectTurnPlan imm now fup cap).length ≤ cap := by
  unfold selectTurnPlan
  split
  · exact List.length_take_le _ _
  · exact List.length_take_le _ _

-- Astra + John 2026-12-18: a step the assistant has delivered and the person has not yet reported done or blocked.
-- Lean names these so the translator listens for follow-through only on them; Lean decides what a reply changes.
structure Awaited where
  topic : Topic
  action : Action
  requestedAt : Nat
  -- John 2026-12-19: asked once, no word on it after five conversation turns (ten event turns): check in once more.
  recheck : Bool := false
  deriving Repr, DecidableEq, ToJson

def recheckAfter : Nat := 10

-- Steps that ask the person to do something they can later report done, started, refused or unable to do. Offering
-- information (offerCrisisLine: "988 is there any time") is not a request, so no follow-through is expected (Astra 2026-12-18).
def asksPersonToAct : Action → Bool
  | .emergencyServicesNow | .urgentEvaluation | .recommendLiveSupportNow | .recommendPhysicalPresence
  | .involveTrustedPerson | .discussSaferEnvironment | .reconnectProvider | .recommendCounseling
  | .recommendProfessionalAssessment | .suggestTrustedAdult => true
  | _ => false

-- Requests for this step since its newest supporting evidence. New escalation evidence starts a fresh count, so the
-- step can be asked again, with its own single check-in (John 2026-12-19).
def timesRequested (es : List Event) (a : Action) (since : Nat) : Nat :=
  -- counted per reply (turn), not per topic: one reply delivering a step for two concerns is one request
  (es.filterMap fun e => match e.speech with
    | .communicated _ b => if b == a && e.turn >= since then some e.turn else none
    | _ => none).eraseDups.length

def awaitedSteps (es : List Event) (ds : List Decision) (clock : Nat := 0) (requests : List Event := es)
    (f : Formulation := fun _ => {}) : List Awaited :=
  let now := es.foldl (fun m e => max m e.turn) clock
  ds.filterMap fun d => match d.communicatedAt with
    -- follow-up priority requests (counseling, provider) are included: they are requests too (John 2026-12-18)
    | some n => if d.progress.state == .open && asksPersonToAct d.recommendation.action
        then some ⟨d.recommendation.topic, d.recommendation.action, n,
          -- episode start: a repeated disclosure is not an escalation and does not renew the check-in
          timesRequested requests d.recommendation.action
            (d.evidenceTurns.foldl (fun m c => max m ((f c.topic).affirmativeSince.getD c.turn)) 0) ≤ 1 &&
            n + recheckAfter ≤ now⟩ else none
    | none => none

theorem recheck_only_once (es : List Event) (ds : List Decision) (w : Awaited) (h : w ∈ awaitedSteps es ds)
    (hr : w.recheck = true) : ∃ since, timesRequested es w.action since ≤ 1 := by
  simp only [awaitedSteps, List.mem_filterMap] at h
  obtain ⟨d, _, hd⟩ := h
  split at hd
  · split at hd
    · simp at hd; subst hd; simp at hr; exact ⟨_, hr.1⟩
    · simp at hd
  · simp at hd

structure Handoff where
  severityConcerns : Snapshot
  outstandingInformation : OpenNeeds
  clinicalActions : Guidance
  awaitingFollowThrough : List Awaited := []
  deriving ToJson

def atPriority (ds : List Decision) (p : Priority) :=
  careActions (ds.filter fun d => d.priority == p)

theorem dueAtOwnPriority {ds : List Decision} {d : Decision}
    (member : d ∈ ds) (due : d.due = true) :
    d.recommendation ∈ atPriority ds d.priority := by
  unfold atPriority careActions
  exact List.mem_map.mpr ⟨d, List.mem_filter.mpr
    ⟨List.mem_filter.mpr ⟨member, by simp⟩, due⟩, rfl⟩

-- An in-flight question, explicit refusal or urgent action takes precedence.
def chooseQuestion (f : Formulation) (i : OutstandingInformation) (ds : List Decision)
    (rs : List Recommendation) : Option Topic := Id.run do
  if urgent.any (positive f) || positive f .currentIntentToKillOthers || positive f .injuryNeedsUrgentCare || positive f .injuryIntentToDie || i.pattern.waiting then return none
  let asks := rs.filter fun r => [Action.considerCurrentInquiry,.clarifyMeaning,.reviewTimeline].contains r.action
  let available := fun q => asks.any (·.topic == q)
  if available .injuryNeedsUrgentCare then return some .injuryNeedsUrgentCare
  if (atPriority ds .now).any (·.action == .exploreDisclosureBarriers) then return none
  let transition := topics.any (transitionReview f)
  let indirect := (motivational f || screenSignal f) && !(activeSource f).isSome
  if indirect && available .currentIdeation then return some .currentIdeation
  -- Graded inquiry: after a passive wish to be dead, ask about active thoughts before the safety check.
  if passiveOnly f && available .currentIdeation then return some .currentIdeation
  -- Graded inquiry (reviewed with John 2026-12-17): with active thoughts, ask about intent and plan before the
  -- safety check. Signs of acting now never reach this point: urgent reports return above, and an urgent
  -- tentative reading takes the question slot first (Profile.packet).
  -- An unclear reply about acting now or staying safe is clarified before anything else.
  let acting := urgent.filter fun q => (f q).replySinceRequest.map Prod.snd == some .unclear
  if let some q := acting.find? available then return some q
  let graded := activeThoughts f
  -- Decided with John 2026-12-17: when active thoughts carry no time frame (no "right now" report and no recent-window
  -- report), ask whether they are present right now second, before intent; thoughts already placed in time skip it.
  let timingUnclear := (positive f .currentIdeation || positive f .frequentThoughts) &&
    evidence (f .thoughtsRightNow) == .missing && !positive f .recentIdeation
  let order := (if graded then (if timingUnclear then [Topic.thoughtsRightNow] else []) ++
        [Topic.injuryIntentToDie, .currentIntent, .currentPlan, .needsHelpStayingSafe]
      else [Topic.needsHelpStayingSafe, .injuryIntentToDie]) ++
    (if transition then [Topic.currentIntent] else []) ++
    [.thoughtsRightNow,.currentIdeation,.currentIntent,.currentPlan,.currentAccess,.currentBehavior]
  if let some q := order.find? available then return some q
  if let some d := ds.find? (fun d => d.due && d.nextPlanQuestion.isSome) then
    return d.nextPlanQuestion
  return asks.head?.map (·.topic)

def handoff (f : Formulation) (es : List Event) (clock : Nat := 0) (requests : List Event := es) : Handoff :=
  let ds := decisions f es
  let base := schedule (deriveOutputs f) (supportState f es)
  let i := base.outstandingInformation
  let sf := severityFormulation f
  let path := if motivational f then witnesses f (pathSources f .confirmed ++ [Topic.entrapment]) else []
  let pathEvidence := (pathSources f .confirmed).filterMap fun q =>
    (f q).links.find? fun l => l.status == .confirmed && l.period == .current
  let focus := (focusedLink f).toList.filterMap fun (l,a) =>
    if ds.any (fun d => d.due && d.recommendation.action == a) then some l else none
  let coping := if confirmed f .copingFeasibleNow && !urgent.any (positive f) &&
      ds.any (fun d => d.due && d.buildFrom.contains .copingFeasibleNow) then
    ((f .effectiveCoping).links.filter fun l =>
      l.period == .current && l.status == .confirmed && l.relation == .coping && !strained f l.label).take 1
    else []
  let imm := atPriority ds .immediate
  let now := atPriority ds .now
  let fup := atPriority ds .followUp
  ⟨⟨none, none, sf.ideation.assessment, sf.progression.assessment, sf.immediateDanger.assessment,
     base.severityConcerns, path, pathEvidence, sf.usableResources, injurySummary f⟩,
   ⟨i.gaps,i.inquiryPressure.unresolvedWeight,i.intentPressure.unresolvedWeight,
     i.pattern.requestTurns.length,i.pattern.affected,chooseQuestion f i ds base.clinicalActions⟩,
   ⟨imm, now, fup, selectTurnPlan imm now fup 3, base.clinicalActions,
     ((ds.filter Decision.due).flatMap Decision.buildFrom).eraseDups,focus ++ coping,
     ((unrepairedCommissions es).map Prod.fst).eraseDups⟩, awaitedSteps es ds clock requests f⟩

def Session.decisionEvents (s : Session) : List Event :=
  match s.lastTurn with
  | some n => if (s.view .unsafeRequest).yesAt == some n
    then s.ledger ++ [⟨n,.patient .unsafeRequest .yes⟩] else s.ledger
  | none => s.ledger

def Session.output (s : Session) : Handoff := Id.run do
  let h := handoff s.view s.decisionEvents s.clock (s.requestTurns ++ s.decisionEvents)
  if s.focus.isEmpty && s.otherInjuries.isEmpty then return h
  let episodes := (s.focus :: s.otherInjuries.map Prod.fst).map fun id =>
    let f := (selectInjury s id).view
    let medical := (dimension f [.injuryNeedsUrgentCare]).assessment
    let gaps := injuryFields.flatMap fun t => (topicGaps f t).map (Need.mk t)
    let immediate := if positive f .injuryNeedsUrgentCare then
        [Recommendation.mk .injuryNeedsUrgentCare .urgentEvaluation]
      else if positive f .injuryIntentToDie then [Recommendation.mk .injuryIntentToDie .urgentEvaluation] else []
    EpisodeView.mk id (injurySummary f) medical gaps immediate
  let a := h.clinicalActions
  let extra := (episodes.flatMap EpisodeView.immediate).filter fun r =>
    !a.immediate.any (·.action == r.action)
  let immediate := a.immediate ++ extra.eraseDups
  let followUp := if immediate.isEmpty then a.followUp else []
  let info := h.outstandingInformation
  return {h with
    severityConcerns := {h.severityConcerns with focus? := some s.focus, episodes? := some episodes}
    outstandingInformation := {info with nextQuestion := if immediate.isEmpty then info.nextQuestion else none}
    clinicalActions := {a with immediate, followUp, turnPlan := selectTurnPlan immediate a.now followUp 3}}

theorem urgent_survives_handoff (f : Formulation) (es : List Event) (d : Decision)
    (present : d ∈ decisions f es) (priority : d.priority = .immediate) (due : d.due = true) :
    d.recommendation ∈ (handoff f es).clinicalActions.immediate := by
  exact List.mem_map.mpr ⟨d,List.mem_filter.mpr ⟨List.mem_filter.mpr ⟨present,by simp [priority]⟩,due⟩,rfl⟩

end Reasoner

namespace Reasoner

theorem advance_slot (s : Session) (e : Event) (q : Topic) :
    (advance s e).view q = activeStep q (s.view q) e := by
  by_cases h : e.topic = q
  · subst q
    unfold advance
    split
    · rename_i a b eq
      simp [activeStep, eq, step, applySpeech, Session.view]
    · rename_i a b eq
      simp [activeStep, eq, step, applySpeech, Session.view]
    · rename_i a b c eq
      simp [activeStep, eq, step, applySpeech, Session.view]
    · rename_i a b c eq
      simp [activeStep, eq, step, applySpeech, Session.view]
    · rename_i k eq
      simp [activeStep, eq, step, applySpeech, Session.view]
    · simp [Session.view]
  · rw [unrelated_slot_preserved s e q h]
    obtain ⟨n,sp⟩ := e
    cases sp <;> simp_all [activeStep,step,Event.topic]

theorem stream_matches_fold (s : Session) (es : List Event) (q : Topic) :
    (extend s es).view q = es.foldl (activeStep q) (s.view q) := by
  induction es generalizing s with
  | nil => rfl
  | cons e es ih =>
    change (extend (advance s e) es).view q = es.foldl (activeStep q) (activeStep q (s.view q) e)
    rw [ih,advance_slot]

end Reasoner

namespace Reasoner

theorem nssi_requires_explicit_denial (f : Formulation)
    (h : episodeIntent f = .nssi) :
    confirmed f .currentSelfInjury = true ∧
    evidence (f .injuryIntentToDie) = .denied ∧
    (f .injuryIntentToDie).pending = false := by
  simp only [episodeIntent] at h
  split at h <;> try contradiction
  split at h <;> try contradiction
  split at h
  · rename_i reported
    simp at reported
    exact ⟨reported.1.1.1, reported.2, reported.1.1.2⟩
  · contradiction

theorem injury_urgent_independent_of_si (es : List Event)
    (q : Topic) (kind : q = .injuryNeedsUrgentCare ∨ q = .injuryIntentToDie)
    (h : positive (activeFormulation es) q = true)
    (notDone : ∀ a s m, (progressFor es a s m).state ≠ .completed)
    (fresh : ∀ d ∈ decisions (activeFormulation es) es, d.priority = .immediate → d.communicatedAt = none) :
    ∃ t, Recommendation.mk t .urgentEvaluation ∈ (turnOutputs es).clinicalActions := by
  unfold turnOutputs
  refine immediate_reaches_output _ _ _ _
    (urgent ++ impliedIntent (activeFormulation es) ++ [.currentIntentToKillOthers,.injuryNeedsUrgentCare,.injuryIntentToDie]) q ?_
    (by rcases kind with rfl | rfl <;> simp) h (covered_not_done es notDone _) fresh
  exact List.mem_cons_of_mem _ List.mem_cons_self

theorem injury_no_automatic_implications :
    implications .currentSelfInjury = [] ∧ implications .recurrentNSSI = [] ∧
    implications .intrusiveSelfHarmThoughts = [] ∧ implications .sharedMethod = [] := by
  exact ⟨rfl,rfl,rfl,rfl⟩

theorem overlap_requires_method (f : Formulation)
    (h : confirmed f .currentMethod = false) (i : InjurySummary)
    (reported : injurySummary f = some i) : i.methodOverlap = .undetermined := by
  unfold injurySummary at reported
  split at reported
  · simp [h] at reported
    subst i
    rfl
  · contradiction

end Reasoner
