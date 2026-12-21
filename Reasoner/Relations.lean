import Reasoner.Direct
namespace Reasoner
open Lean

abbrev Formulation := Topic → Slot

-- A statement about an episode is not a new patient report.
inductive Frame where
  | duringPlanning | atAttempt | prior | recent | currentWindow | rightNow
  deriving Repr, DecidableEq, ToJson

inductive Finding where
  | ideation | deathRelatedThought | suicidalBehavior | intentToDie
  deriving Repr, DecidableEq, ToJson

def implications : Topic → List (Frame × Finding)
  | .currentPlan => [(.duringPlanning,.ideation), (.duringPlanning,.deathRelatedThought)]
  | .currentIdeation => [(.currentWindow,.deathRelatedThought)]
  | .thoughtsRightNow => [(.rightNow,.ideation), (.rightNow,.deathRelatedThought)]
  | .currentDeathWish => [(.currentWindow,.deathRelatedThought)]
  | .recentIdeation => [(.recent,.deathRelatedThought)]
  | .priorIdeation => [(.prior,.deathRelatedThought)]
  | .priorAttempt => [(.atAttempt,.suicidalBehavior), (.atAttempt,.intentToDie)]
  | .attemptInProgress => [(.rightNow,.suicidalBehavior), (.rightNow,.intentToDie)]
  | _ => []

structure LinkedFinding where
  source : Topic
  reportedAt : Nat
  frame : Frame
  finding : Finding
  sourceDisputed : Bool
  timing : Option (Nat × Timing)
  deriving Repr, DecidableEq, ToJson

def linkedFindings (f : Formulation) : List LinkedFinding :=
  topics.flatMap fun q =>
    match (f q).yesAt with
    | none => []
    | some n => (implications q).map fun (frame, fact) =>
      ⟨q,n,frame,fact,(f q).noAt.isSome,
       if q == .priorAttempt || q == .priorIdeation then (f q).timing else none⟩

-- Two reports may concern different times. Ask to reconcile them, without
-- assigning a new affirmative report to the denied topic.
def linkedTension (f : Formulation) (q : Topic) : Bool :=
  (f q).noAt.isSome && (
    (q == .currentIdeation && ((f .currentPlan).yesAt.isSome || (f .thoughtsRightNow).yesAt.isSome)) ||
    ((q == .currentBehavior || q == .currentIntent) && (f .attemptInProgress).yesAt.isSome) ||
    (q == .priorBehavior && (f .priorAttempt).yesAt.isSome))

theorem plan_implies_ideation :
    (Frame.duringPlanning, Finding.ideation) ∈ implications .currentPlan := by decide

theorem method_no_inference : implications .currentMethod = [] := by rfl

theorem prior_attempt_local (t : Frame) (x : Finding) :
    (t,x) ∈ implications .priorAttempt ↔
    t = .atAttempt ∧ (x = .suicidalBehavior ∨ x = .intentToDie) := by
  cases t <;> cases x <;> decide

theorem prior_cannot_reopen_current (f : Formulation)
    (p : (f .currentPlan).yesAt = none) (s : (f .thoughtsRightNow).yesAt = none) :
    linkedTension f .currentIdeation = false := by
  simp [linkedTension, p, s]

end Reasoner
