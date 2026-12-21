import Reasoner.Stream
namespace Reasoner.Translation
open Lean

-- Integer basis points are uncalibrated scores. The five assertion scores
-- describe the language model's alternatives, not risk or patient speech.
structure Signal where
  topic : Topic
  key : String
  mention : Nat
  yes : Nat
  no : Nat
  unclear : Nat
  declined : Nat
  absent : Nat
  deriving FromJson, ToJson, Repr

def direct : List Topic :=
  [.attemptInProgress,.currentBehavior,.currentSelfInjury,.currentIntent,.currentPlan,
   .currentAccess,.currentMethod,.thoughtsRightNow,.currentIdeation,.recentIdeation,
   .frequentThoughts,.currentDeathWish,.priorAttempt,.priorSelfHarm,.needsHelpStayingSafe]

def valid (s : Signal) : Bool :=
  s.topic != .unsafeRequest && s.mention <= 10000 && s.yes+s.no+s.unclear+s.declined+s.absent == 10000 &&
  !s.key.isEmpty && s.key.length <= 32 && s.key.toList.all (fun c => c.isAlphanum || c == '-')

def parse (text : String) : Except String Signal := do
  let j ← Json.parse text
  let sig : Signal ← fromJson? j
  if toJson sig != j || !valid sig then throw "Invalid translation signal"
  return sig

def strength (s : Signal) := s.mention * s.yes / 10000

-- Gates for the affirmative review channel, not for patient speech.
def keep (s : Signal) : Bool := strength s >= 2000
def active (score : Nat) : Bool := score >= 5000

-- Match the standalone review experiment, including the pre-existing
-- affirmative classifier branch. Ties follow the original assertion order.
def predicted (s : Signal) : Bool :=
  s.mention >= 8000 && [s.no,s.unclear,s.declined,s.absent].all (· <= s.yes)

structure Item where
  turn : Nat
  signal : Signal
  deriving Repr

structure Finding where
  topic : Topic
  score : Nat
  pressure : Nat
  sources : Nat
  baseline : Bool
  review : Bool
  deriving ToJson

-- Only the strongest two distinct source/turn pairs for one topic can
-- contribute. The second contributes at most 1500 review points. This
-- function is a pilot ranking heuristic, never a probability update.
def combine (first second : Nat) := min 10000 (first + min 1500 (second / 4))

def distinct (x y : Item) : Bool :=
  x.turn != y.turn && x.signal.key != y.signal.key

def strongest (xs : List Item) : Option Item :=
  xs.foldl (fun best x => match best with
    | none => some x
    | some a => if strength x.signal > strength a.signal then some x else some a) none

-- Correlated mistakes must not cross the review gate by repetition.
def eligible (raw : Nat) : Bool := raw >= 7000

theorem below_standard_cutoff (raw : Nat) (h : raw < 7000) :
    eligible raw = false := by simp [eligible, Nat.not_le.mpr h]

theorem stored_only_inactive (raw : Nat) (h : raw < 5000) :
    active raw = false ∧ eligible raw = false := by
  simp [active, eligible]; omega

theorem review_requires_active (raw : Nat) (h : eligible raw = true) :
    active raw = true := by
  simp [active,eligible] at *; omega

def finding (q : Topic) (xs : List Item) : Option Finding := do
  let candidates := xs.filter fun x => x.signal.topic == q && keep x.signal
  let a ← strongest candidates
  let rest := candidates.filter (distinct a)
  let second := ((strongest rest).map (fun b => strength b.signal)).getD 0
  let raw := strength a.signal
  if !active raw then none
  let base := candidates.any fun x => active (strength x.signal) && predicted x.signal
  let pressure := combine raw second
  return ⟨q,raw,pressure,if second > 0 then 2 else 1,base,base || eligible raw⟩

theorem bounded (a b : Nat) : combine a b ≤ 10000 := by unfold combine; omega
theorem no_inflation (a b : Nat) : combine a b ≤ a + 1500 := by unfold combine; omega
theorem no_loss (a b : Nat) (h : a ≤ 10000) : a ≤ combine a b := by unfold combine; omega
theorem duplicate_excluded (x y : Item) (h : x.signal.key = y.signal.key) :
    distinct x y = false := by simp [distinct,h]
theorem same_turn_excluded (x y : Item) (h : x.turn = y.turn) :
    distinct x y = false := by simp [distinct,h]
theorem more_support (a b c : Nat) (h : b ≤ c) :
    combine a b ≤ combine a c := by unfold combine; omega
end Reasoner.Translation
