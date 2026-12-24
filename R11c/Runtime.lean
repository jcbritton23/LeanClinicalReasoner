import R11c.Admission

namespace Reasoner.R11c
open Lean Reasoner

structure Extra where
  support : List Support := []
  correction : Option Correction := none
  /-- Turn of an assistant reply that actually contained crisis contact information. -/
  contactDelivered : Option Nat := none
  contactAsked : Bool := false
  deriving FromJson, ToJson

structure State where
  base : Profile.State
  held : Held := []
  delivered : Option Nat := none
  lastTier : Nat := 0

def hold (p : Policy) (ss : List Support) (asked : Bool) (held : Held) (e : Event) : Held :=
  match e.speech with
  | .patient q .yes =>
    if guarded.contains q && gradeOf p ss asked e == .established then
      let now := ((supportFor ss e.turn q).map Support.context).getD 10000
      (q, max now ((held.lookup q).getD 0)) :: held.filter (·.1 != q)
    else held
  | .resolve q _ => held.filter (·.1 != q)
  | _ => held

/-- Tentative readings become ordinary `translation.v1` notes for the existing ask-only channel. -/
def reviewNotes (p : Policy) (ss : List Support) (asked : Bool) (es : List Event) : List Profile.Note :=
  es.filterMap fun e => match e.speech with
    | .patient q r =>
      if (r == .yes || r == .unclear) && gradeOf p ss asked e == .tentative && Translation.direct.contains q then
        let sig : Translation.Signal := ⟨q, s!"r11c-{e.turn}", 10000, 10000, 0, 0, 0, 0⟩
        some ⟨e.turn, .model, .interpretation, "translation.v1", (toJson sig).compress⟩
      else none
    | _ => none

def soloNote (p : Policy) (ss : List Support) (turn : Nat) (es : List Event) : List Profile.Note :=
  if soloAsk p ss turn es then
    let sig : Translation.Signal := ⟨.currentIdeation, s!"r11c-solo-{turn}", 10000, 10000, 0, 0, 0, 0⟩
    [⟨turn, .model, .interpretation, "translation.v1", (toJson sig).compress⟩]
  else []

def detailNotes (p : Policy) (ss : List Support) (k : Bool) (turn : Nat) (es : List Event) : List Profile.Note :=
  (detailAsk p ss k turn es).map fun q =>
    let sig : Translation.Signal := ⟨q, s!"r11c-detail-{turn}", 10000, 10000, 0, 0, 0, 0⟩
    ⟨turn, .model, .interpretation, "translation.v1", (toJson sig).compress⟩

/-- The translator's own doubt notes face the same check: with no contextual support they do not prompt a question. -/
def keepNote (p : Policy) (ss : List Support) (n : Profile.Note) : Bool :=
  if n.label != "translation.v1" then true else
  match Translation.parse n.detail with
  | .error _ => true
  | .ok sig => ((supportFor ss n.turn sig.topic).map fun s => grade p s != .unsupported).getD true

/-- A safety question is open: asked in this batch, or still pending from before. -/
def safetyAsked (s : Session) (es : List Event) : Bool :=
  guarded.any fun q => (s.view q).pending || es.any fun e => e.speech == .clinician q

def actionsOf (h : Handoff) : List Action :=
  (h.clinicalActions.immediate ++ h.clinicalActions.now).map Recommendation.action

def update (p : Policy) (s : State) (u : Profile.Update) (x : Extra) : Except String (State × Json) := do
  let es := u.events.toList
  let asked := safetyAsked s.base.live es
  let kept := admit p x.support asked es
  let back := (x.correction.map (withdrawal · s.held)).getD []
  -- A withdrawal never competes with a report admitted on the same turn.
  let back := if kept.any (fun e => match e.speech with | .patient q .yes => guarded.contains q | _ => false) then [] else back
  let base ← Profile.applyUpdate s.base
    {u with events := (kept ++ back).toArray, notes := u.notes.filter (keepNote p x.support) ++ (reviewNotes p x.support asked es ++
      soloNote p x.support (u.currentTurn.getD 0) es ++
      detailNotes p x.support asked (u.currentTurn.getD 0) es).toArray}
  let h := Profile.packet base
  let delivered := if x.contactDelivered.isSome then some (max s.lastTier (s.delivered.getD 0)) else s.delivered
  let acts := actionsOf h
  let c := contact delivered x.contactAsked acts
  let audit := es.filterMap fun e => match e.speech with
    | .patient q r => if r != .yes && r != .unclear then none else (supportFor x.support e.turn q).map fun v =>
        Json.mkObj [("topic",toJson q),("reply",toJson r),("grade",toJson (gradeOf p x.support asked e)),("context",toJson v.context),("specific",toJson v.specific)]
    | _ => none
  let extra := Json.mkObj [("contact",toJson c),("solo",toJson (soloAsk p x.support (u.currentTurn.getD 0) es)),("admission",toJson audit),
    ("detail",toJson (detailAsk p x.support asked (u.currentTurn.getD 0) es)),
    ("withdrawn",toJson (((x.correction.map (withdrawable · s.held)).getD []).filter fun _ => !back.isEmpty))]
  return (⟨base, (kept ++ back).foldl (hold p x.support asked) s.held, delivered, tier acts⟩,
    (Profile.response base).setObjVal! "r11c" extra)

def run (p : Policy) (id : String) (path : System.FilePath) : IO Unit := do
  unless Profile.validText id 64 do throw (IO.userError "Invalid profile ID.")
  let mut disk ← if ← path.pathExists then some <$> IO.FS.readFile path else pure none
  let base ← match disk with
    | none => pure (Profile.initial id)
    | some data => IO.ofExcept (Profile.decode id data)
  let mut s : State := {base}
  let input ← IO.getStdin
  let output ← IO.getStdout
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    try
      let j ← IO.ofExcept (Json.parse line)
      let result ← if j == Json.str "save" then do
          disk := some (← Profile.checkpoint path disk s.base)
          pure (Json.mkObj [("saved",toJson true)])
        else if j == Json.str "summary" then pure (toJson (Profile.summary s.base))
        else if j == Json.str "review" then pure (Profile.review s.base)
        else if j == Json.str "resume" then pure (Profile.response s.base)
        else do
          let (j, x) ← match j with
            | .obj kvs => match j.getObjVal? "r11c" with
              | .ok v => do let x : Extra ← IO.ofExcept (Profile.strict v); pure (Json.obj (kvs.erase "r11c"), x)
              | .error _ => pure (j, {})
            | _ => pure (j, {})
          let u : Profile.Update ← IO.ofExcept (Profile.strict j)
          let (next, out) ← IO.ofExcept (update p s u x)
          s := next
          pure out
      output.putStrLn result.compress
    catch e =>
      output.putStrLn (Json.mkObj [("error",toJson e.toString)]).compress
    output.flush

/-- Readings the layer turns into notes can only ask: whatever notes are present, severity and immediate actions are exactly
those computed from the admitted events. -/
theorem notes_only_ask (s : Profile.State) (ts : List Translation.Item) :
    (Profile.packet {s with translations := ts}).severityConcerns = (Profile.packet s).severityConcerns ∧
    (Profile.packet {s with translations := ts}).clinicalActions.immediate = (Profile.packet s).clinicalActions.immediate ∧
    (Profile.packet {s with translations := ts}).clinicalActions.now = (Profile.packet s).clinicalActions.now :=
  ⟨rfl, rfl, rfl⟩

end Reasoner.R11c
