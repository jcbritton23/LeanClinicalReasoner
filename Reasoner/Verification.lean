import Reasoner.ActionReadiness
import Reasoner.Stream

/-!
# Verification layer (John + Astra 2026-12-19)

Two formal contributions that leave clinical behavior unchanged. Nothing here is called by the executable
decision path; it only states and proves properties of the frozen definitions, and adds an audit-only
certificate generator that reads the same decisions the handoff uses.

1. **Decision provenance.** Every evidence item behind every rule-based recommendation is a recorded patient
   report: same topic, same turn, reply `yes`. Every contradicting report shown with it is also recorded.
   A Boolean certificate checker is proved to accept every decision Lean makes.
2. **Longitudinal consistency.** Across arbitrary histories: unrelated events never change a topic's record;
   repeated disclosures never change the evidence class; unclear, declined or unanswered replies never settle
   a question; delivering, completing or following through on an intervention never changes the clinical
   conceptualization; and the incremental live session equals replaying the whole history.
-/

namespace Reasoner
open Lean

/-! ## 1. Decision provenance -/

/-- One recorded patient report on topic `q`, at turn `n`, with reply `r`. -/
def Reported (es : List Event) (q : Topic) (n : Nat) (r : Reply) : Prop :=
  ∃ e ∈ es, e.turn = n ∧ e.speech = .patient q r

theorem applySpeech_yes_origin (s : Slot) (e : Event) (n : Nat)
    (h : (applySpeech s e).yesAt = some n) :
    s.yesAt = some n ∨ (e.turn = n ∧ ∃ t, e.speech = .patient t .yes) := by
  unfold applySpeech at h
  split at h
  all_goals first
    | exact Or.inl h
    | skip
  all_goals (rename_i t r hs; cases r <;> simp_all)

theorem applySpeech_no_origin (s : Slot) (e : Event) (n : Nat)
    (h : (applySpeech s e).noAt = some n) :
    s.noAt = some n ∨ (e.turn = n ∧ ∃ t, e.speech = .patient t .no) := by
  unfold applySpeech at h
  split at h
  all_goals first
    | exact Or.inl h
    | skip
  all_goals (rename_i t r hs; cases r <;> simp_all)

private theorem patient_topic {e : Event} {q t : Topic} {r : Reply} (ht : e.topic = q) (hs : e.speech = .patient t r) :
    t = q := by
  simp [Event.topic, hs] at ht; exact ht

theorem fold_step_yes_origin (q : Topic) (es : List Event) : ∀ (s : Slot) (n : Nat),
    (es.foldl (step q) s).yesAt = some n → s.yesAt = some n ∨ Reported es q n .yes := by
  induction es with
  | nil => intro s n h; exact Or.inl h
  | cons e rest ih =>
    intro s n h
    rcases ih _ _ h with h1 | ⟨e', mem, ht, hs⟩
    · unfold step at h1
      split at h1
      · rename_i htop
        rcases applySpeech_yes_origin s e n h1 with h2 | ⟨ht2, t, hs2⟩
        · exact Or.inl h2
        · exact Or.inr ⟨e, List.mem_cons_self .., ht2, by rw [hs2, patient_topic htop hs2]⟩
      · exact Or.inl h1
    · exact Or.inr ⟨e', List.mem_cons_of_mem _ mem, ht, hs⟩

theorem fold_step_no_origin (q : Topic) (es : List Event) : ∀ (s : Slot) (n : Nat),
    (es.foldl (step q) s).noAt = some n → s.noAt = some n ∨ Reported es q n .no := by
  induction es with
  | nil => intro s n h; exact Or.inl h
  | cons e rest ih =>
    intro s n h
    rcases ih _ _ h with h1 | ⟨e', mem, ht, hs⟩
    · unfold step at h1
      split at h1
      · rename_i htop
        rcases applySpeech_no_origin s e n h1 with h2 | ⟨ht2, t, hs2⟩
        · exact Or.inl h2
        · exact Or.inr ⟨e, List.mem_cons_self .., ht2, by rw [hs2, patient_topic htop hs2]⟩
      · exact Or.inl h1
    · exact Or.inr ⟨e', List.mem_cons_of_mem _ mem, ht, hs⟩

/-- Explicit clarification only ever removes a report from the active view; it never creates one. -/
theorem resolveSlot_yes_sub (q : Topic) (s : Slot) (a m n : Nat)
    (h : (resolveSlot q s a m).yesAt = some n) : s.yesAt = some n := by
  unfold resolveSlot at h
  split at h
  · exact h
  · split at h <;> (try split at h) <;> simp_all

theorem resolveSlot_no_sub (q : Topic) (s : Slot) (a m n : Nat)
    (h : (resolveSlot q s a m).noAt = some n) : s.noAt = some n := by
  unfold resolveSlot at h
  split at h
  · exact h
  · split at h <;> (try split at h) <;> simp_all

theorem fold_active_yes_origin (q : Topic) (es : List Event) : ∀ (s : Slot) (n : Nat),
    (es.foldl (activeStep q) s).yesAt = some n → s.yesAt = some n ∨ Reported es q n .yes := by
  induction es with
  | nil => intro s n h; exact Or.inl h
  | cons e rest ih =>
    intro s n h
    rcases ih _ _ h with h1 | ⟨e', mem, ht, hs⟩
    · unfold activeStep at h1
      split at h1
      · split at h1
        · exact Or.inl (resolveSlot_yes_sub _ _ _ _ _ h1)
        · exact Or.inl h1
      · rcases fold_step_yes_origin q [e] s n h1 with h2 | ⟨e', mem, ht, hs⟩
        · exact Or.inl h2
        · simp at mem; subst mem; exact Or.inr ⟨e', List.mem_cons_self .., ht, hs⟩
    · exact Or.inr ⟨e', List.mem_cons_of_mem _ mem, ht, hs⟩

theorem fold_active_no_origin (q : Topic) (es : List Event) : ∀ (s : Slot) (n : Nat),
    (es.foldl (activeStep q) s).noAt = some n → s.noAt = some n ∨ Reported es q n .no := by
  induction es with
  | nil => intro s n h; exact Or.inl h
  | cons e rest ih =>
    intro s n h
    rcases ih _ _ h with h1 | ⟨e', mem, ht, hs⟩
    · unfold activeStep at h1
      split at h1
      · split at h1
        · exact Or.inl (resolveSlot_no_sub _ _ _ _ _ h1)
        · exact Or.inl h1
      · rcases fold_step_no_origin q [e] s n h1 with h2 | ⟨e', mem, ht, hs⟩
        · exact Or.inl h2
        · simp at mem; subst mem; exact Or.inr ⟨e', List.mem_cons_self .., ht, hs⟩
    · exact Or.inr ⟨e', List.mem_cons_of_mem _ mem, ht, hs⟩

private theorem lookup_map_self {β : Type} (g : Topic → β) : ∀ (l : List Topic) (q : Topic) (v : β),
    (l.map fun t => (t, g t)).lookup q = some v → v = g q := by
  intro l; induction l with
  | nil => intro q v h; simp at h
  | cons t rest ih =>
    intro q v h
    simp only [List.map, List.lookup] at h
    split at h
    · rename_i heq; simp at h heq; subst heq; exact h.symm
    · exact ih q v h

/-- Lean's active view of a topic is either the clarification-aware replay or the plain replay of the history. -/
theorem active_slot_cases (es : List Event) (q : Topic) :
    activeFormulation es q = es.foldl (activeStep q) {} ∨ activeFormulation es q = es.foldl (step q) {} := by
  unfold activeFormulation
  simp only [materialize_eq, readTopic]
  generalize hl : List.lookup q _ = o
  cases o with
  | some v => left; simp; exact lookup_map_self (fun q => es.foldl (activeStep q) {}) _ q v hl
  | none => right; simp

/-- **Provenance of affirmative evidence.** Any affirmative report in Lean's active conceptualization is a
recorded patient `yes` on that topic at that turn. -/
theorem active_yes_is_reported (es : List Event) (q : Topic) (n : Nat)
    (h : (activeFormulation es q).yesAt = some n) : Reported es q n .yes := by
  rcases active_slot_cases es q with hv | hv <;> rw [hv] at h
  · rcases fold_active_yes_origin q es {} n h with h0 | r
    · simp at h0
    · exact r
  · rcases fold_step_yes_origin q es {} n h with h0 | r
    · simp at h0
    · exact r

/-- **Provenance of contradicting evidence.** Any denial Lean keeps alongside an affirmation is recorded too. -/
theorem active_no_is_reported (es : List Event) (q : Topic) (n : Nat)
    (h : (activeFormulation es q).noAt = some n) : Reported es q n .no := by
  rcases active_slot_cases es q with hv | hv <;> rw [hv] at h
  · rcases fold_active_no_origin q es {} n h with h0 | r
    · simp at h0
    · exact r
  · rcases fold_step_no_origin q es {} n h with h0 | r
    · simp at h0
    · exact r

theorem witnesses_sound (f : Formulation) (ts : List Topic) (c : Concern) (h : c ∈ witnesses f ts) :
    c.topic ∈ ts ∧ (f c.topic).yesAt = some c.turn := by
  unfold witnesses at h
  obtain ⟨t, ht, hm⟩ := List.mem_filterMap.mp h
  cases hy : (f t).yesAt with
  | none => simp [hy] at hm
  | some k => simp [hy] at hm; subst hm; exact ⟨ht, hy⟩

theorem evaluateRule_evidence (f : Formulation) (es : List Event) (r : Rule) (d : Decision)
    (h : evaluateRule f es r = some d) : d.evidenceTurns = witnesses f r.triggers := by
  cases he : r.eligible <;> cases hw : witnesses f r.triggers <;> simp [evaluateRule, he, hw] at h
  all_goals (subst h; rfl)

/-- **Decision provenance.** Every rule-based recommendation Lean makes from a conversation is derived from
recorded evidence: each evidence item is one of the rule's trigger topics, affirmed by the patient at exactly
that turn, and still affirmed in the active conceptualization. -/
theorem rule_decision_provenance (es : List Event) (r : Rule) (d : Decision)
    (h : evaluateRule (activeFormulation es) es r = some d) :
    ∀ c ∈ d.evidenceTurns, c.topic ∈ r.triggers ∧ Reported es c.topic c.turn .yes := by
  intro c hc
  rw [evaluateRule_evidence _ _ _ _ h] at hc
  obtain ⟨ht, hy⟩ := witnesses_sound _ _ _ hc
  exact ⟨ht, active_yes_is_reported es c.topic c.turn hy⟩

/-! ### Executable certificates (audit layer only) -/

/-- Boolean certificate check: every evidence item of `d` is matched by a recorded patient `yes`. -/
def certifies (es : List Event) (d : Decision) : Bool :=
  d.evidenceTurns.all fun c => es.any fun e => e.turn == c.turn && e.speech == .patient c.topic .yes

theorem certifies_iff (es : List Event) (d : Decision) :
    certifies es d = true ↔ ∀ c ∈ d.evidenceTurns, Reported es c.topic c.turn .yes := by
  simp [certifies, Reported]

/-- The checker accepts every rule-based decision Lean produces. -/
theorem rule_decisions_certified (es : List Event) (r : Rule) (d : Decision)
    (h : evaluateRule (activeFormulation es) es r = some d) : certifies es d = true :=
  (certifies_iff es d).mpr fun c hc => (rule_decision_provenance es r d h c hc).2

/-- One line of a certificate: the evidence item, the supporting report, and any contradicting report or
open clarification on the same topic (how disagreement and uncertainty entered). -/
structure EvidenceLine where
  topic : Topic
  affirmedAt : Nat
  contradictedAt : Option Nat
  unansweredRequests : List Nat
  deriving Repr, ToJson

structure Certificate where
  action : Action
  priority : Priority
  evidence : List EvidenceLine
  -- Conditions that shaped the decision without being cited as its evidence item (e.g. the method that, with a plan,
  -- implies intent). Listed for transparency; the proved guarantee covers `evidence` (soundness, not completeness).
  conditions : List EvidenceLine
  checked : Bool
  deriving Repr, ToJson

/-- Certificates for every rule-based decision on a history. Reads only; never changes a decision. -/
def certificates (es : List Event) : List Certificate :=
  let f := activeFormulation es
  let line := fun (c : Concern) => (⟨c.topic, c.turn, (f c.topic).noAt, (f c.topic).unansweredTurns⟩ : EvidenceLine)
  let implied := if !(impliedIntent f).isEmpty then witnesses f [.currentMethod] else []
  ((careRules f).filterMap (evaluateRule f es)).map fun d =>
    ⟨d.recommendation.action, d.priority, d.evidenceTurns.map line,
     if d.evidenceTurns.any (·.topic == .currentPlan) then implied.map line else [],
     certifies es d⟩

theorem certificates_all_checked (es : List Event) : ∀ c ∈ certificates es, c.checked = true := by
  intro c hc
  simp only [certificates, List.mem_map, List.mem_filterMap] at hc
  obtain ⟨d, ⟨r, _, hr⟩, rfl⟩ := hc
  exact rule_decisions_certified es r d hr

/-! ## 2. Longitudinal consistency -/

/-- Unrelated events never change a topic's record, across any history. -/
theorem unrelated_history_preserves_topic (q : Topic) (es extra : List Event)
    (h : ∀ e ∈ extra, e.topic ≠ q) : readTopic q (es ++ extra) = readTopic q es := by
  unfold readTopic
  rw [List.foldl_append]
  generalize es.foldl (step q) {} = s
  induction extra generalizing s with
  | nil => rfl
  | cons e rest ih =>
    simp only [List.foldl]
    have : step q s e = s := by simp [step, h e (List.mem_cons_self ..)]
    rw [this]; exact ih (fun e' m => h e' (List.mem_cons_of_mem _ m)) s

/-- Repeating an affirmative disclosure never changes the evidence class (no double counting). -/
theorem repeated_disclosure_same_evidence (s : Slot) (q : Topic) (n : Nat) (hy : s.yesAt.isSome) :
    evidence (applySpeech s ⟨n, .patient q .yes⟩) = evidence s := by
  cases hs : s.yesAt with
  | none => simp [hs] at hy
  | some k => cases hn : s.noAt <;> simp [applySpeech, evidence, hs, hn]

/-- Each trigger topic contributes at most one evidence item, however often it was disclosed. -/
theorem evidence_not_multiplied (f : Formulation) (ts : List Topic) :
    (witnesses f ts).length ≤ ts.length := by
  unfold witnesses; exact List.length_filterMap_le _ _

/-- Unclear, declined or unanswered replies never settle a question, in either direction. -/
theorem incomplete_reply_settles_nothing (s : Slot) (q : Topic) (n : Nat) (r : Reply)
    (hr : r = .unclear ∨ r = .declined ∨ r = .noAnswer) :
    (applySpeech s ⟨n, .patient q r⟩).yesAt = s.yesAt ∧ (applySpeech s ⟨n, .patient q r⟩).noAt = s.noAt := by
  rcases hr with rfl | rfl | rfl <;> simp [applySpeech]

/-- Speech about interventions (delivery, outcomes, inferred follow-through, support offers, assistant
commissions) is not patient evidence. -/
def interventionSpeech : Speech → Bool
  | .communicated .. | .outcome .. | .followThrough .. | .support .. | .assistantCommission .. => true
  | _ => false

theorem intervention_never_changes_slot (q : Topic) (s : Slot) (e : Event) (h : interventionSpeech e.speech = true) :
    activeStep q s e = s := by
  unfold activeStep step applySpeech
  cases hs : e.speech <;> simp_all [interventionSpeech]

/-- **Completing an intervention never erases the clinical concern.** Appending any intervention events to a
history leaves Lean's whole active conceptualization unchanged, so every severity finding is preserved. -/
theorem interventions_preserve_conceptualization (es extra : List Event)
    (h : ∀ e ∈ extra, interventionSpeech e.speech = true) :
    activeFormulation (es ++ extra) = activeFormulation es := by
  have keep : ∀ q (s : Slot), extra.foldl (activeStep q) s = s := by
    intro q; induction extra with
    | nil => intro s; rfl
    | cons e rest ih =>
      intro s; simp only [List.foldl]
      rw [intervention_never_changes_slot q s e (h e (List.mem_cons_self ..))]
      exact ih (fun e' m => h e' (List.mem_cons_of_mem _ m)) s
  have keepRaw : ∀ q (s : Slot), extra.foldl (step q) s = s := by
    intro q s
    have := keep q s
    induction extra generalizing s with
    | nil => rfl
    | cons e rest ih =>
      simp only [List.foldl]
      have he := h e (List.mem_cons_self ..)
      have : step q s e = s := by
        have := intervention_never_changes_slot q s e he
        unfold activeStep at this; cases hs : e.speech <;> simp_all [interventionSpeech]
      rw [this]
      exact ih (fun e' m => h e' (List.mem_cons_of_mem _ m)) (fun q s => by
        have := keep q s; simp only [List.foldl] at this
        rw [intervention_never_changes_slot q s e he] at this; exact this) s (by
        have := keep q s; simp only [List.foldl] at this
        rw [intervention_never_changes_slot q s e he] at this; exact this)
  funext q
  simp only [activeFormulation, materialize_eq, readTopic, List.foldl_append, List.filterMap_append, keep, keepRaw]
  rw [(List.filterMap_eq_nil_iff (l := extra)).mpr ?_, List.append_nil]
  intro e he; have := h e he
  cases hs : e.speech <;> simp_all [interventionSpeech]

/-- Severity findings depend only on the conceptualization, so interventions never erase them. -/
theorem interventions_preserve_severity (es extra : List Event)
    (h : ∀ e ∈ extra, interventionSpeech e.speech = true) :
    severityFormulation (activeFormulation (es ++ extra)) = severityFormulation (activeFormulation es) := by
  rw [interventions_preserve_conceptualization es extra h]

theorem view_advance (q : Topic) (s : Session) (e : Event) :
    (advance s e).view q = activeStep q (s.view q) e := by
  by_cases hq : e.topic = q
  · subst hq
    unfold advance
    cases hs : e.speech <;> simp [hs, Session.view, Std.HashMap.getD_insert, activeStep, step, applySpeech]
  · have keep : activeStep q (s.view q) e = s.view q := by
      unfold activeStep step
      cases hs : e.speech <;> simp_all [Event.topic]
    rw [keep]; exact unrelated_slot_preserved s e q hq

/-- **Incremental equals reconstruction.** Feeding a history to the live session event by event gives, for every
topic, exactly the record obtained by replaying the whole history from scratch. -/
theorem session_matches_replay (q : Topic) (es : List Event) : ∀ s : Session,
    (extend s es).view q = es.foldl (activeStep q) (s.view q) := by
  induction es with
  | nil => intro s; rfl
  | cons e rest ih =>
    intro s
    have := ih (advance s e)
    simp only [extend, List.foldl] at this ⊢
    rw [this, view_advance]

end Reasoner
