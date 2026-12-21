import Lean.Data.Json

namespace Reasoner.Memory
open Lean

-- An index of short first-person observations. The event log is authoritative.
structure Entry where
  key : String
  baseline? : Option (Nat × String) := none
  latest? : Option (Nat × String) := none
  deriving Repr, ToJson

abbrev Index := List Entry
def capacity := 64

-- Only whole, domain-qualified phrases. No fuzzy, substring or person matching.
def normalize (key : String) := key.trimAscii.toString.toLower
def aliasPairs : List (String × String) := [
  ("social/the choir", "social/choir"),
  ("social/the book club", "social/book club"),
  ("coping/taking my dog for a walk", "coping/walking my dog"),
  ("coping/taking a walk", "coping/a walk"),
  ("coping/going for a walk", "coping/a walk"),
  ("coping/breathing slowly", "coping/slow breathing"),
  ("coping/playing the guitar", "coping/playing guitar"),
  ("sleep/time i go to bed", "sleep/bedtime"),
  ("sleep/time i wake up", "sleep/wake time"),
  ("sleep/hours of sleep", "sleep/sleep duration"),
  ("care/counselling", "care/counseling"),
  ("other/my rent", "other/rent")]

def synonym (k : String) : String :=
  (aliasPairs.lookup k).getD k

def canonical (key : String) := synonym (normalize key)
def domain (key : String) := (key.splitOn "/").headD ""
def validKey (key : String) : Bool :=
  match (canonical key).splitOn "/" with
  | [d,k] => ["social","coping","support","sleep","activity","care","other"].contains d &&
      !k.trimAscii.isEmpty && k.trimAscii.toString == k
  | _ => false

def replaceIfNewer (old : Option (Nat × String)) (turn : Nat) (detail : String) :=
  if old.any (·.1 > turn) then old else some (turn,detail)

def remember (idx : Index) (key : String) (turn : Nat) (detail : String) (baseline : Bool) : Index :=
  let k := canonical key
  let prev := (idx.find? (·.key == k)).getD {key := k}
  let updated := if baseline then
      {prev with baseline? := replaceIfNewer prev.baseline? turn detail}
    else {prev with latest? := replaceIfNewer prev.latest? turn detail}
  (updated :: idx.filter (·.key != k)).take capacity

-- Domain matches are hints only. Never substitute one activity for another.
def related (idx : Index) (key : String) : Index :=
  let k := canonical key
  (idx.filter fun e => e.key != k && domain e.key == domain k).take 2

def lookup (idx : Index) (key : String) : Option Entry :=
  idx.find? (·.key == canonical key)

theorem index_bound (idx : Index) (k : String) (n : Nat) (d : String) (b : Bool) :
    (remember idx k n d b).length ≤ capacity := by
  unfold remember
  exact List.length_take_le _ _

theorem related_bound (idx : Index) (k : String) :
    (related idx k).length ≤ 2 := by
  exact List.length_take_le _ _

theorem exact_only (idx : Index) (k : String) (e : Entry) (h : lookup idx k = some e) :
    e.key = canonical k := by
  simpa using List.find?_some h
theorem unlisted_keys_unchanged (k : String)
    (h : aliasPairs.lookup (normalize k) = none) : canonical k = normalize k := by
  simp [canonical, synonym, h]

theorem aliases_stable_and_scoped :
    aliasPairs.all (fun p => domain p.1 == domain p.2 &&
      canonical p.1 == p.2 && canonical p.2 == p.2 &&
      validKey p.1 && validKey p.2) = true := by native_decide

theorem matching_recall (idx : Index) (a b : String) (h : canonical a = canonical b) :
    lookup idx a = lookup idx b := by simp [lookup, h]

theorem matching_update (idx : Index) (a b : String) (t : Nat) (s : String)
    (base : Bool) (h : canonical a = canonical b) :
    remember idx a t s base = remember idx b t s base := by simp [remember, h]

theorem distinct_choirs : canonical "social/choir" ≠ canonical "social/church choir" := by native_decide
end Reasoner.Memory
