import Reasoner.Direct

namespace Reasoner.IdeationAttributes
open Lean

-- Unknown to the extractor is different from a speaker expressing uncertainty.
inductive Timing where
  | unstated | unsure | now | recent | past
  deriving DecidableEq, Repr, ToJson

inductive Frequency where
  | unstated | unsure | frequent | notFrequent
  deriving DecidableEq, Repr, ToJson

def timeTopic : Timing → Option Topic
  | .now => some .thoughtsRightNow
  | .recent => some .recentIdeation
  | .past => some .priorIdeation
  | _ => none

-- Only for affirmative ideation. Denial of ideation is not a frequency report.
def frequencyReply : Frequency → Option Reply
  | .frequent => some .yes
  | .notFrequent => some .no
  | .unsure => some .unclear
  | .unstated => none

def project (t : Timing) (f : Frequency) : List (Topic × Reply) :=
  (timeTopic t).toList.map (fun q => (q, .yes)) ++
  (if t = .past ∨ t = .unsure then [] else (frequencyReply f).toList.map (fun a => (.frequentThoughts, a)))

theorem no_fabricated_now (t : Timing) (f : Frequency) :
    (.thoughtsRightNow, .yes) ∈ project t f ↔ t = .now := by
  cases t <;> cases f <;> decide

theorem frequent_requires_report (t : Timing) (f : Frequency) :
    (.frequentThoughts, .yes) ∈ project t f ↔ f = .frequent ∧ t ≠ .past ∧ t ≠ .unsure := by
  cases t <;> cases f <;> decide

theorem missing_is_silent : project .unstated .unstated = [] := rfl

theorem uncertain_time_no_specific_claim (f : Frequency) :
    project .unsure f = [] := by cases f <;> decide

theorem past_stays_past (f : Frequency) :
    project .past f = [(.priorIdeation, .yes)] := by cases f <;> decide

theorem no_behavior_inference (t : Timing) (f : Frequency) (r : Reply) :
    (.currentBehavior, r) ∉ project t f := by
  cases t <;> cases f <;> cases r <;> decide
end Reasoner.IdeationAttributes
