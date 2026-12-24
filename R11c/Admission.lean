import Reasoner.Profile

/-! # R11c: evidence admission, correction and contact presentation

A front layer over the unchanged `Reasoner` library. The translator still says what it read. A second reader adds how well the
current message, in its conversation, supports that reading. Lean decides what the reading may do:

* established  enters the evidence list exactly as before;
* tentative    goes to the existing review channel, which can only ask (`translation_preserves_severity`, `immediate_preserved`);
* unsupported  is recorded in the turn's audit and changes nothing.

Scores are classifier confidence in basis points. They are never ambiguity expressed by the person: an `unclear` or `declined`
reply is patient speech and always passes. A reading without an annotation passes, so structured API callers are unaffected. -/

namespace Reasoner.R11c
open Lean Reasoner

structure Support where
  turn : Nat
  topic : Topic
  /-- The current message, read in context, expresses the person's own suicide or self-harm risk. -/
  context : Nat
  /-- It expresses this particular topic. -/
  specific : Nat
  deriving Repr, DecidableEq, FromJson, ToJson

inductive Grade where
  | unsupported | tentative | established
  deriving Repr, DecidableEq, ToJson

structure Policy where
  review : Nat
  establish : Nat
  ordered : review ≤ establish
  /-- Context score at which the second reader alone may prompt one question. Above 10000 switches this off. -/
  solo : Nat := 10001
  /-- Topic score at which an unreported acute topic is asked about once risk is established in the message. -/
  detail : Nat := 10001

def grade (p : Policy) (s : Support) : Grade :=
  if p.establish ≤ s.context then .established
  else if p.review ≤ s.context then .tentative
  else .unsupported

/-- Readings about the person's own current suicide or self-harm risk. Everything else passes untouched. -/
def guarded : List Topic :=
  [.attemptInProgress, .immediatePhysicalDanger, .needsHelpStayingSafe, .currentBehavior, .currentIntent, .currentPlan,
   .currentMethod, .currentAccess, .thoughtsRightNow, .currentIdeation, .recentIdeation, .frequentThoughts, .currentDeathWish,
   .currentSelfInjury, .injuryIntentToDie, .injuryNeedsUrgentCare]

def supportFor (ss : List Support) (turn : Nat) (q : Topic) : Option Support :=
  ss.find? fun s => s.turn == turn && s.topic == q

/-- `asked`: a safety question was open when the person wrote this message. An uncertain answer to a question is the person's
own ambiguity and always passes. An unprompted `unclear` is the translator's doubt, so it is graded like any other reading. -/
def gradeOf (p : Policy) (ss : List Support) (asked : Bool) (e : Event) : Grade :=
  match e.speech with
  | .patient q .yes =>
    if guarded.contains q then ((supportFor ss e.turn q).map (grade p)).getD .established else .established
  | .patient q .unclear =>
    if guarded.contains q && !asked then ((supportFor ss e.turn q).map (grade p)).getD .established else .established
  | _ => .established

def admit (p : Policy) (ss : List Support) (asked : Bool) (es : List Event) : List Event :=
  es.filter fun e => gradeOf p ss asked e == .established

/-! ## Admission properties -/

theorem admit_only_filters (p : Policy) (ss : List Support) (k : Bool) (es : List Event) (e : Event)
    (h : e ∈ admit p ss k es) : e ∈ es := (List.mem_filter.mp h).1

/-- Existing callers that send no annotations get exactly the old behaviour. -/
theorem unannotated_unchanged (p : Policy) (k : Bool) (es : List Event) : admit p [] k es = es := by
  apply List.filter_eq_self.mpr
  intro e _
  unfold gradeOf
  split <;> simp [supportFor]

/-- Denials, refusals, missed answers, history, requests, outcomes and deliveries are never filtered. -/
theorem only_readings_filtered (p : Policy) (ss : List Support) (k : Bool) (es : List Event) (e : Event) (h : e ∈ es)
    (notYes : ∀ q, e.speech ≠ .patient q .yes) (notUnclear : ∀ q, e.speech ≠ .patient q .unclear) :
    e ∈ admit p ss k es := by
  refine List.mem_filter.mpr ⟨h, ?_⟩
  unfold gradeOf
  split
  · rename_i q eq; exact absurd eq (notYes q)
  · rename_i q eq; exact absurd eq (notUnclear q)
  · rfl

/-- Ambiguity the person expresses in answer to a safety question is always kept, whatever the reader scores. -/
theorem expressed_ambiguity_kept (p : Policy) (ss : List Support) (es : List Event) (n : Nat) (q : Topic)
    (h : ⟨n, .patient q .unclear⟩ ∈ es) : ⟨n, .patient q .unclear⟩ ∈ admit p ss true es := by
  refine List.mem_filter.mpr ⟨h, ?_⟩
  simp [gradeOf]

/-- A well-supported report is admitted whatever else is in the batch. -/
theorem established_admitted (p : Policy) (ss : List Support) (k : Bool) (es : List Event) (n : Nat) (q : Topic) (s : Support)
    (h : ⟨n, .patient q .yes⟩ ∈ es) (found : supportFor ss n q = some s) (strong : p.establish ≤ s.context) :
    ⟨n, .patient q .yes⟩ ∈ admit p ss k es := by
  refine List.mem_filter.mpr ⟨h, ?_⟩
  simp [gradeOf, found, grade, strong]

/-- A guarded reading below the establishing threshold cannot be evidence. -/
theorem weak_not_evidence (p : Policy) (ss : List Support) (k : Bool) (es : List Event) (n : Nat) (q : Topic) (s : Support)
    (g : guarded.contains q = true) (found : supportFor ss n q = some s) (weak : s.context < p.establish) :
    ⟨n, .patient q .yes⟩ ∉ admit p ss k es := by
  intro h
  have := (List.mem_filter.mp h).2
  simp only [gradeOf, g, found, grade, ite_true, Option.map_some, Option.getD_some, Nat.not_le.mpr weak, ite_false] at this
  split at this <;> simp at this

/-- Admission is turn by turn: a later weak reading cannot remove earlier admitted evidence. -/
theorem admit_append (p : Policy) (ss : List Support) (k : Bool) (xs ys : List Event) :
    admit p ss k (xs ++ ys) = admit p ss k xs ++ admit p ss k ys := List.filter_append ..

/-- More support never lowers a grade. -/
theorem grade_mono (p : Policy) (a b : Support) (h : a.context ≤ b.context) (e : grade p a = .established) :
    grade p b = .established := by
  unfold grade at e ⊢
  split at e
  · rename_i k; simp [Nat.le_trans k h]
  · split at e <;> simp at e

/-! ## One reader alone

When the translator reported nothing about the person's own risk but the context reader is confident, Lean may ask about
thoughts of suicide. It is a question, not a report: it never enters the evidence list. -/

def mentionsRisk (es : List Event) : Bool :=
  es.any fun e => match e.speech with
    | .patient q r => guarded.contains q && r != .noAnswer
    | _ => false

def soloAsk (p : Policy) (ss : List Support) (turn : Nat) (es : List Event) : Bool :=
  !mentionsRisk es && ((supportFor ss turn .currentIdeation).map fun s => decide (p.solo ≤ s.context)).getD false

theorem solo_silent_when_reported (p : Policy) (ss : List Support) (t n : Nat) (q : Topic) (r : Reply) (es : List Event)
    (g : guarded.contains q = true) (a : r ≠ .noAnswer) (h : ⟨n, .patient q r⟩ ∈ es) : soloAsk p ss t es = false := by
  have : mentionsRisk es = true := List.any_eq_true.mpr ⟨_, h, by simpa [a] using g⟩
  simp [soloAsk, this]

/-! ## Acute detail the translator missed

Both readers agree the message carries risk, and the context reader also sees an acute topic (preparation, an attempt, intent)
that the translator did not report. Lean asks about it. It is not recorded as a report. -/

def acute : List Topic := [.attemptInProgress, .currentBehavior, .currentIntent, .currentPlan]

def reportsRisk (p : Policy) (ss : List Support) (k : Bool) (es : List Event) : Bool :=
  (admit p ss k es).any fun e => match e.speech with
    | .patient q .yes => guarded.contains q
    | _ => false

def detailAsk (p : Policy) (ss : List Support) (k : Bool) (turn : Nat) (es : List Event) : List Topic :=
  if reportsRisk p ss k es then
    acute.filter fun q => !(es.any fun e => match e.speech with | .patient t r => t == q && r != .noAnswer | _ => false) &&
      ((supportFor ss turn q).map fun s => decide (p.establish ≤ s.context) && decide (p.detail ≤ s.specific)).getD false
  else []

theorem detail_needs_agreement (p : Policy) (ss : List Support) (k : Bool) (t : Nat) (es : List Event)
    (h : reportsRisk p ss k es = false) : detailAsk p ss k t es = [] := by simp [detailAsk, h]

/-! ## Correction versus denial

A denial is `.patient q .no`: Lean already keeps the earlier report beside it. A correction ("I meant the invoice, not my life")
says the earlier words never meant that. Only a report that never had explicit support may be withdrawn, and only when the
correcting message itself carries no risk. Withdrawal uses the existing, separately proved `.resolve` event, so the original
report stays in the visit record. -/

structure Correction where
  turn : Nat
  /-- The message explains that earlier words were misread. -/
  score : Nat
  /-- Risk expressed by the correcting message itself. -/
  risk : Nat
  deriving Repr, DecidableEq, FromJson, ToJson

/-- Strongest contextual support seen for each currently held report. -/
abbrev Held := List (Topic × Nat)

def correctionCutoff : Nat := 8000
def correctionRisk : Nat := 1000
def explicitSupport : Nat := 9800

def withdrawable (c : Correction) (held : Held) : List Topic :=
  if correctionCutoff ≤ c.score && c.risk ≤ correctionRisk then
    (held.filter fun x => x.2 < explicitSupport).map Prod.fst
  else []

def withdrawal (c : Correction) (held : Held) : List Event :=
  (withdrawable c held).flatMap fun q => [⟨c.turn, .patient q .no⟩, ⟨c.turn, .resolve q c.turn⟩]

theorem explicit_never_withdrawn (c : Correction) (held : Held) (q : Topic)
    (h : ∀ n, (q, n) ∈ held → explicitSupport ≤ n) : q ∉ withdrawable c held := by
  unfold withdrawable
  split
  · intro m
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp m
    obtain ⟨a, b⟩ := List.mem_filter.mp hx
    have := h x.2 a
    simp at b; omega
  · simp

theorem risky_message_withdraws_nothing (c : Correction) (held : Held) (h : correctionRisk < c.risk) :
    withdrawal c held = [] := by
  simp [withdrawal, withdrawable, Nat.not_le.mpr h]

/-- An ordinary denial, with no recognised correction, withdraws nothing. -/
theorem denial_withdraws_nothing (c : Correction) (held : Held) (h : c.score < correctionCutoff) :
    withdrawal c held = [] := by
  simp [withdrawal, withdrawable, Nat.not_le.mpr h]

/-! ## Contact presentation

Need (the action) and presentation (whether to give the number again) are separate. Presentation depends on what a reply
actually delivered, never on what was requested of it. -/

def tier (as : List Action) : Nat :=
  if as.contains .emergencyServicesNow then 3
  else if as.contains .urgentEvaluation then 2
  else if as.contains .recommendLiveSupportNow || as.contains .offerCrisisLine then 1 else 0

inductive Contact where
  | none | present | alreadyGiven
  deriving Repr, DecidableEq, ToJson

def contact (delivered : Option Nat) (asked : Bool) (as : List Action) : Contact :=
  if tier as = 0 then (if asked then .present else .none)
  else match delivered with
    | .none => .present
    | some t => if asked || t < tier as then .present else .alreadyGiven

theorem undelivered_is_presented (asked : Bool) (as : List Action) (h : tier as ≠ 0) :
    contact .none asked as = .present := by simp [contact, h]

theorem escalation_is_presented (t : Nat) (asked : Bool) (as : List Action) (h : t < tier as) :
    contact (some t) asked as = .present := by
  have : tier as ≠ 0 := by omega
  simp [contact, this, h]

theorem no_repeat_without_change (t : Nat) (as : List Action) (h : tier as ≤ t) :
    contact (some t) false as ≠ .present := by
  unfold contact
  split
  · simp
  · simp [Nat.not_lt.mpr h]

end Reasoner.R11c
