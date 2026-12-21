import Reasoner.Outputs

namespace Reasoner
open Lean

-- Explicit timeline clarification points at an existing direct answer.
-- No correction is inferred from recency, silence, or an outcome.
def resolveSlot (q : Topic) (s : Slot) (answer now : Nat) : Slot :=
  if !isCurrent q || s.pending || answer > now then s
  else match s.replySinceRequest with
  | some (n,.yes) =>
    if n == answer && s.yesAt == some n && s.noAt.any (· < n)
    then {s with noAt := none} else s
  | some (n,.no) =>
    if n == answer && s.noAt == some n && s.yesAt.any (· < n)
    then {s with yesAt := none} else s
  | _ => s

def activeStep (q : Topic) (s : Slot) (e : Event) : Slot :=
  match e.speech with
  | .resolve t n => if t == q then resolveSlot q s n e.turn else s
  | _ => step q s e

-- The raw materialization and its report-origin proofs remain intact.
def activeFormulation (es : List Event) : Formulation :=
  let raw := materialize es
  let revised := es.filterMap fun e => match e.speech with
    | .resolve q _ => some q
    | _ => none
  let updates := revised.eraseDups.map fun q => (q, es.foldl (activeStep q) {})
  fun q => (updates.lookup q).getD (raw q)

theorem past_not_rewritten (q : Topic) (s : Slot) (n m : Nat) (past : isCurrent q = false) :
    resolveSlot q s n m = s := by simp [resolveSlot, past]

theorem pending_not_resolved (q : Topic) (s : Slot) (n m : Nat) (h : s.pending = true) :
    resolveSlot q s n m = s := by simp [resolveSlot, h]

theorem unrelated_resolution (q t : Topic) (s : Slot) (n m : Nat) (h : t ≠ q) :
    activeStep q s ⟨m,.resolve t n⟩ = s := by simp [activeStep, h]

theorem no_invented_affirmation (q : Topic) (s : Slot) (n m : Nat)
    (h : s.yesAt = none) : (resolveSlot q s n m).yesAt = none := by
  unfold resolveSlot
  split
  · exact h
  split <;> simp [h]

end Reasoner
