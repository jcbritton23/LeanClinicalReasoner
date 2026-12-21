import Reasoner.ActionReadiness
import Reasoner.Outputs
import Reasoner.Direct

namespace Reasoner

def Reports (q : Topic) (r : Reply) (es : List Event) : Prop :=
  ∃ e ∈ es, e.speech = .patient q r

theorem unrelated_insertion (q : Topic) (a b : List Event) (e : Event)
    (other : e.topic ≠ q) :
    readTopic q (a ++ e :: b) = readTopic q (a ++ b) := by
  simp [readTopic, List.foldl_append, step, other]

theorem incremental (q : Topic) (a b : List Event) :
    readTopic q (a ++ b) = b.foldl (step q) (readTopic q a) := by
  simp [readTopic, List.foldl_append]

private theorem origin (q : Topic) (r : Reply) (field : Slot → Option Nat)
    (law : ∀ s e, (field (step q s e)).isSome = true ↔
      (field s).isSome = true ∨ e.speech = .patient q r)
    (s : Slot) (es : List Event) :
    (field (es.foldl (step q) s)).isSome = true ↔
      (field s).isSome = true ∨ Reports q r es := by
  induction es generalizing s with
  | nil => simp [Reports]
  | cons e es ih =>
    rw [List.foldl_cons, ih, law]
    simp [Reports, or_assoc]

theorem yes_iff (q : Topic) (es : List Event) :
    (readTopic q es).yesAt.isSome = true ↔ Reports q .yes es := by
  have law : ∀ s e, (step q s e).yesAt.isSome = true ↔
      s.yesAt.isSome = true ∨ e.speech = .patient q .yes := by
    rintro s ⟨n, sp⟩
    cases sp with
    | clinician t => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | support t level => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | resolve t stamp => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | outcome t action state => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | followThrough t action state => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | link label r st p => by_cases h : r.indexTopic = q <;> simp [step, Event.topic, h, applySpeech]
    | communicated t action => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | assistantCommission k => by_cases h : Topic.unsafeRequest = q <;> simp [step, Event.topic, h, applySpeech]
    | focusInjury id => by_cases h : Topic.currentSelfInjury = q <;> simp [step, Event.topic, h, applySpeech]
    | historyTiming t v => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | historicalContext t => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | patient t r => cases r <;> by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
  simpa [readTopic] using origin q .yes Slot.yesAt law {} es

theorem no_iff (q : Topic) (es : List Event) :
    (readTopic q es).noAt.isSome = true ↔ Reports q .no es := by
  have law : ∀ s e, (step q s e).noAt.isSome = true ↔
      s.noAt.isSome = true ∨ e.speech = .patient q .no := by
    rintro s ⟨n, sp⟩
    cases sp with
    | clinician t => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | support t level => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | resolve t stamp => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | outcome t action state => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | followThrough t action state => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | link label r st p => by_cases h : r.indexTopic = q <;> simp [step, Event.topic, h, applySpeech]
    | communicated t action => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | assistantCommission k => by_cases h : Topic.unsafeRequest = q <;> simp [step, Event.topic, h, applySpeech]
    | focusInjury id => by_cases h : Topic.currentSelfInjury = q <;> simp [step, Event.topic, h, applySpeech]
    | historyTiming t v => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | historicalContext t => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
    | patient t r => cases r <;> by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech]
  simpa [readTopic] using origin q .no Slot.noAt law {} es

theorem both_iff (q : Topic) (es : List Event) :
    evidence (readTopic q es) = .both ↔ Reports q .yes es ∧ Reports q .no es := by
  rw [← yes_iff, ← no_iff]
  cases hy : (readTopic q es).yesAt <;> cases hn : (readTopic q es).noAt <;> simp [evidence, *]

-- Any suffix lacking a direct report leaves an open request outstanding,
-- even if an earlier answer was recorded or the clinician asks again.
theorem pending_persists (q : Topic) (s : Slot) (es : List Event)
    (openRequest : s.pending = true)
    (hy : ¬ Reports q .yes es) (hn : ¬ Reports q .no es) :
    (es.foldl (step q) s).pending = true := by
  induction es generalizing s with
  | nil => exact openRequest
  | cons e es ih =>
    simp only [Reports, List.mem_cons, or_and_right, exists_or,
      exists_eq_left, not_or] at hy hn
    apply ih _ _ hy.2 hn.2
    obtain ⟨n, sp⟩ := e
    cases sp with
    | clinician t => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | support t level => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | resolve t stamp => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | outcome t action state => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | followThrough t action state => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | link label r st p => by_cases h : r.indexTopic = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | communicated t action => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | assistantCommission k => by_cases h : Topic.unsafeRequest = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | focusInjury id => by_cases h : Topic.currentSelfInjury = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | historyTiming t v => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | historicalContext t => by_cases h : t = q <;> simp [step, Event.topic, h, applySpeech, openRequest]
    | patient t r =>
      cases r <;> by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]

theorem request_without_answer (q : Topic) (n : Nat) (before after : List Event)
    (hy : ¬ Reports q .yes after) (hn : ¬ Reports q .no after) :
    (readTopic q (before ++ ⟨n, .clinician q⟩ :: after)).pending = true := by
  rw [incremental, List.foldl_cons]
  apply pending_persists _ _ _ _ hy hn
  simp [step, Event.topic, applySpeech]

theorem direct_answer_closes_request (q : Topic) (n : Nat) (es : List Event)
    (r : Reply) (h : r = .yes ∨ r = .no) :
    (readTopic q (es ++ [⟨n, .patient q r⟩])).pending = false := by
  rcases h with rfl | rfl <;> simp [incremental, step, Event.topic, applySpeech]

theorem conflicting_reports_require_review (q : Topic) (es : List Event)
    (hy : Reports q .yes es) (hn : Reports q .no es) :
    followUp (readTopic q es) = .reconcileReports := by
  simp [followUp, (both_iff q es).mpr ⟨hy, hn⟩]


-- A pending flag has a concrete witness in the transcript, and conversely.
def Unanswered (q : Topic) (es : List Event) : Prop :=
  ∃ (a : List Event) (n : Nat) (b : List Event),
    es = a ++ ⟨n, .clinician q⟩ :: b ∧ ¬ Reports q .yes b ∧ ¬ Reports q .no b

private theorem extend_unanswered (q : Topic) (es : List Event) (e : Event)
    (h : Unanswered q es) (hy : e.speech ≠ .patient q .yes)
    (hn : e.speech ≠ .patient q .no) : Unanswered q (es ++ [e]) := by
  obtain ⟨a, n, b, rfl, byes, bno⟩ := h
  refine ⟨a, n, b ++ [e], by simp, ?_, ?_⟩
  · simpa [Reports, or_and_right, exists_or, hy] using byes
  · simpa [Reports, or_and_right, exists_or, hn] using bno

theorem pending_iff_unanswered (q : Topic) (es : List Event) :
    (readTopic q es).pending = true ↔ Unanswered q es := by
  constructor
  · suffices ∀ xs : List Event, (readTopic q xs.reverse).pending = true → Unanswered q xs.reverse by
      simpa using this es.reverse
    intro xs
    induction xs with
    | nil => simp [readTopic]
    | cons e xs ih =>
      rw [List.reverse_cons]
      generalize xs.reverse = es at *
      intro pending
      by_cases ask : e.speech = .clinician q
      · exact ⟨es, e.turn, [], by cases e; simp_all, by simp [Reports], by simp [Reports]⟩
      have hy : e.speech ≠ .patient q .yes := by
        intro eq
        cases e
        simp_all [incremental, step, Event.topic, applySpeech]
      have hn : e.speech ≠ .patient q .no := by
        intro eq
        cases e
        simp_all [incremental, step, Event.topic, applySpeech]
      apply extend_unanswered q es e _ hy hn
      apply ih
      rw [incremental, List.foldl_cons, List.foldl_nil] at pending
      obtain ⟨n, sp⟩ := e
      cases sp with
      | clinician t => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | support t level => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | resolve t stamp => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | outcome t action state => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | followThrough t action state => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | link label r st p => by_cases h : r.indexTopic = q <;> simp_all [step, Event.topic, applySpeech]
      | communicated t action => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | assistantCommission k => by_cases h : Topic.unsafeRequest = q <;> simp_all [step, Event.topic, applySpeech]
      | focusInjury id => by_cases h : Topic.currentSelfInjury = q <;> simp_all [step, Event.topic, applySpeech]
      | historyTiming t v => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | historicalContext t => by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
      | patient t r => cases r <;> by_cases h : t = q <;> simp_all [step, Event.topic, applySpeech]
  · rintro ⟨a, n, b, rfl, hy, hn⟩
    exact request_without_answer q n a b hy hn


theorem listed (q : Topic) : q ∈ topics := by cases q <;> simp [topics]

theorem concern_iff (f : Formulation) (q : Topic) (n : Nat) :
    ⟨q,n⟩ ∈ (deriveOutputs f).severityConcerns ↔ includeConcern f q = true ∧ (f q).yesAt = some n := by
  simp [deriveOutputs, concerns, List.mem_filterMap, Option.map_eq_some_iff, listed]

theorem concern_origin (es : List Event) (q : Topic) :
    (∃ n, ⟨q,n⟩ ∈ (deriveOutputs (fun t => readTopic t es)).severityConcerns)
      ↔ includeConcern (fun t => readTopic t es) q = true ∧ Reports q .yes es := by
  simp only [concern_iff, ← yes_iff]
  cases (readTopic q es).yesAt <;> simp

theorem gap_iff (f : Formulation) (q : Topic) (g : Gap) :
    ⟨q,g⟩ ∈ (deriveOutputs f).outstandingInformation.gaps ↔ g ∈ topicGaps f q := by
  simp [deriveOutputs, OutstandingInformation.gaps, information, List.mem_flatMap, listed]

-- Additional contextual information alone must not create an imperative.
theorem response_from_need (f : Formulation) (q : Topic) (entries : List Contribution) :
    response (assessNeed f q entries).status = response (primaryGap (topicGaps f q)) := by
  unfold assessNeed
  cases primaryGap (topicGaps f q) <;> by_cases h : evidence (f q) = .missing <;> by_cases k : entries = [] <;> simp [h, k, response]

theorem recommendation_from_gaps (f : Formulation) (q : Topic) :
    recommendations f (information f) q =
    review f q ++ (response (primaryGap (topicGaps f q))).toList := by
  cases q <;> first | rfl | simp [recommendations, information, inquiryPressure, response_from_need]

theorem action_iff (f : Formulation) (q : Topic) (a : Action) :
    ⟨q,a⟩ ∈ (deriveOutputs f).clinicalActions ↔
    a ∈ review f q ++ (response (primaryGap (topicGaps f q))).toList := by
  rw [← recommendation_from_gaps]
  simp [deriveOutputs, List.mem_flatMap, listed]

theorem unanswered_visible (es : List Event) (q : Topic) :
    ⟨q,.unanswered⟩ ∈ (deriveOutputs (fun t => readTopic t es)).outstandingInformation.gaps
      ↔ Unanswered q es := by
  rw [gap_iff, ← pending_iff_unanswered]
  simp only [topicGaps, gaps, List.mem_append]
  split <;> split <;> split <;> split <;> simp_all

private theorem review_ne_inquiry (f : Formulation) (q : Topic) :
    Action.considerCurrentInquiry ∉ review f q := by
  have h : reviewKind f q ≠ .considerCurrentInquiry := by
    unfold reviewKind
    split
    · simp
    split
    · simp
    split
    · simp
    split <;> simp
  unfold review
  split <;> split <;> simp [Ne.symm h]

theorem decline_overrides (f : Formulation) (q : Topic)
    (h : ⟨q,.declined⟩ ∈ (deriveOutputs f).outstandingInformation.gaps) :
    ⟨q,.respectDecline⟩ ∈ (deriveOutputs f).clinicalActions ∧
    ⟨q,.considerCurrentInquiry⟩ ∉ (deriveOutputs f).clinicalActions := by
  rw [gap_iff] at h
  simp only [action_iff, primaryGap, response, ite_eq_left h]
  simp [review_ne_inquiry]

theorem inquiry_requires_gap (f : Formulation) (q : Topic)
    (h : ⟨q,.considerCurrentInquiry⟩ ∈ (deriveOutputs f).clinicalActions) :
    ⟨q,.currentStatus⟩ ∈ (deriveOutputs f).outstandingInformation.gaps ∧
    ⟨q,.unanswered⟩ ∉ (deriveOutputs f).outstandingInformation.gaps := by
  rw [action_iff] at h
  simp only [gap_iff]
  have r : response (primaryGap (topicGaps f q)) = some .considerCurrentInquiry := by
    simp only [List.mem_append] at h
    rcases h with h | h
    · exact False.elim (review_ne_inquiry f q h)
    · simpa using h
  unfold primaryGap at r
  split at r <;> try contradiction
  split at r <;> try contradiction
  split at r <;> try contradiction
  split at r <;> try contradiction
  split at r <;> simp_all [response]


theorem current_gap_threshold (f : Formulation) (q : Topic) :
    ⟨q,.currentStatus⟩ ∈ (deriveOutputs f).outstandingInformation.gaps ↔
    relevant f q = true ∧ isCurrent q = true ∧ evidence (f q) = .missing := by
  rw [gap_iff]
  simp only [topicGaps, gaps, List.mem_append]
  split <;> split <;> split <;> simp [and_assoc, *]


theorem transition_requires_reports (es : List Event) (q : Topic) :
    transitionReview (materialize es) q = true ↔
    Reports .currentIdeation .yes es ∧ isVolitionalFactor q = true ∧ Reports q .yes es := by
  simp [transitionReview, positive, materialize_eq, yes_iff, and_assoc]

theorem transition_reaches_output (f : Formulation) (q : Topic)
    (h : transitionReview f q = true) :
    ⟨q,.reviewTransitionFactor⟩ ∈ (deriveOutputs f).clinicalActions := by
  have pos : positive f q = true := (Bool.and_eq_true_iff.mp h).2
  rw [action_iff]
  have nonprot : protective q = false := by
    have hm := (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp h).1).2
    cases q <;> simp_all [isVolitionalFactor, protective, role]
  have nc : careRecord q = false := by
    have hm := (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp h).1).2
    cases q <;> simp_all [isVolitionalFactor, careRecord]
  simp [review, pos, reviewKind, h, usable, nonprot, nc]

theorem no_inferred_behavior (es : List Event) (h : ¬ Reports .currentBehavior .yes es) :
    ¬ ∃ n, ⟨.currentBehavior,n⟩ ∈ (deriveOutputs (materialize es)).severityConcerns := by
  rw [materialize_eq, concern_origin]
  exact fun x => h x.2


-- Agreement on non-protective facts is sufficient, however much the
-- protective evidence changes, including corrections and disagreement.
def SameRiskEvidence (f g : Formulation) : Prop :=
  ∀ q, protective q = false → f q = g q

theorem protection_preserves_sources (f g : Formulation) (h : SameRiskEvidence f g) :
    directSource f = directSource g ∧ supportSource f = supportSource g := by
  unfold SameRiskEvidence at h
  have d : directSource f = directSource g := by
    unfold directSource
    simp only [List.find?_cons, List.find?_nil, positive,
      h .recentIdeation rfl, h .thoughtsRightNow rfl, h .frequentThoughts rfl, h .priorAttempt rfl, h .needsHelpStayingSafe rfl, h .immediatePhysicalDanger rfl, h .attemptInProgress rfl,
      h .currentBehavior rfl, h .currentIntent rfl, h .currentIdeation rfl, h .currentPlan rfl, h .currentMethod rfl, h .currentDeathWish rfl, h .currentSelfInjury rfl, h .intrusiveSelfHarmThoughts rfl, h .priorBehavior rfl, h .priorSelfHarm rfl, h .priorIdeation rfl, h .recurrentNSSI rfl]
  refine ⟨d, ?_⟩
  unfold supportSource activeSource
  rw [d]
  simp only [contextualSource, vulnerability, distress, positive,
      h .reportedDepression rfl, h .traumaHistory rfl, h .chronicPain rfl, h .perceivedBurden rfl, h .thwartedBelonging rfl, h .entrapment rfl, h .increasingAlcoholUse rfl]
  rfl

theorem protection_preserves_actions (f g : Formulation) (h : SameRiskEvidence f g)
    (q : Topic) (nonprot : protective q = false) (a : Action) :
    ⟨q,a⟩ ∈ (deriveOutputs f).clinicalActions ↔ ⟨q,a⟩ ∈ (deriveOutputs g).clinicalActions := by
  obtain ⟨d, s⟩ := protection_preserves_sources f g h
  unfold SameRiskEvidence at h
  have pc : planningContext f = planningContext g := by
    apply Bool.eq_iff_iff.mpr
    unfold planningContext
    rw [List.any_eq_true, List.any_eq_true]
    have same : ∀ t ∈ current ++ [Topic.recentCrisisDischarge], positive f t = positive g t := by
      intro t ht
      unfold positive
      rw [h t (by simp [current, urgent, danger] at ht; rcases ht with _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ | _ <;> subst t <;> rfl)]
    exact exists_congr fun t => and_congr_right fun ht => by rw [same t ht]
  have mot : motivational f = motivational g := by
    simp only [motivational, pathSources, List.filter_cons, List.filter_nil, confirmed,
      h .entrapment rfl, h .defeat rfl, h .humiliation rfl]
  have social : socialChange f = socialChange g := by
    simp only [socialChange, confirmed, h .socialIsolation rfl, h .recentWithdrawal rfl,
      h .lossOfSupport rfl, h .thwartedBelonging rfl]
  have cf : currentFactors f = currentFactors g := by
    unfold currentFactors
    apply congrArg (fun fn => topics.filterMap fn)
    funext t
    by_cases hp : protective t = false
    · have hc : confirmed f t = confirmed g t := by simp [confirmed,h t hp]
      simp [hc, factorContribution, h t hp]
    · have hr : role t = .protection := by simpa [protective] using hp
      simp [factorContribution, contextual, hr]
  have wi : warningInquiry f = warningInquiry g := by simp only [warningInquiry, cf]
  have ex : experienceTopics.any (confirmed f) = experienceTopics.any (confirmed g) := by
    simp only [experienceTopics, List.any_cons, List.any_nil, confirmed, h .markedActivation rfl,
      h .reducedNeedForSleep rfl, h .suspiciousness rfl, h .unusualPerceptions rfl,
      h .disorganizedThinking rfl, h .difficultyRealityTesting rfl]
  have pain : confirmed f .unbearablePain = confirmed g .unbearablePain := by
    simp [confirmed,h .unbearablePain rfl]
  have fn : checkFunction f = checkFunction g := by
    simp only [checkFunction, ex, confirmed, h .highDistress rfl, h .unbearablePain rfl]
  have distressEq : confirmed f .highDistress = confirmed g .highDistress := by simp [confirmed, h .highDistress rfl]
  have scr : screenSignal f = screenSignal g := by
    have e : ∀ q, protective q = false → reportedNow f q = reportedNow g q := fun q hq => by simp [reportedNow, h q hq]
    unfold screenSignal preparationWithSecondSign
    simp only [preparationWarnings, addedWarnings, List.any_cons, List.any_nil, List.cons_append, List.nil_append,
      List.filter_cons, List.filter_nil,
      e .unusualFarewells rfl, e .givingAwayPossessions rfl, e .settlingAffairs rfl,
      e .perceivedBurden rfl, e .entrapment rfl, e .hopelessness rfl, e .recentWithdrawal rfl, e .suddenMoodChange rfl,
      e .suicideExposure rfl, e .highDistress rfl, e .rumination rfl]
  have trig : inquiryTrigger f = inquiryTrigger g := by simp only [inquiryTrigger, d, mot, wi, scr]
  have wdd : warningDespiteDenial f = warningDespiteDenial g := by
    simp only [warningDespiteDenial, specificWarnings, reportedNow, List.any_cons, List.any_nil,
      h .unusualFarewells rfl, h .givingAwayPossessions rfl, h .settlingAffairs rfl, h .currentIdeation rfl]
  have act : activeThoughts f = activeThoughts g := by
    simp only [activeThoughts, positive, List.any_cons, List.any_nil,
      h .currentIdeation rfl, h .thoughtsRightNow rfl, h .recentIdeation rfl, h .frequentThoughts rfl]
  have rel : relevant f q = relevant g q := by
    cases q <;> simp only [relevant, trig, wi, ex, pain, fn, distressEq, scr, wdd, act, h .currentSelfInjury rfl, mot, social, activeSource, pc, d, positive, h .supportContacted rfl,
      h .thoughtsRightNow rfl, h .recentIdeation rfl, h .frequentThoughts rfl, h .currentIdeation rfl, h .currentBehavior rfl, h .currentMethod rfl, h .currentPlan rfl, h .currentIntent rfl]
  rw [action_iff, action_iff]
  simp only [review, reviewKind, usable, topicGaps, linkedTension, rel, s, h .currentPlan rfl,
    h .thoughtsRightNow rfl, h .attemptInProgress rfl, h .priorAttempt rfl,
    transitionReview, positive, h q nonprot, h .currentIdeation rfl]
  rfl

theorem below_threshold_no_forced_inquiry (f : Formulation)
    (quiet : inquiryTrigger f = false) :
    ⟨.currentIdeation,.considerCurrentInquiry⟩ ∉ (deriveOutputs f).clinicalActions := by
  intro h
  have gap := (inquiry_requires_gap f _ h).1
  rw [current_gap_threshold] at gap
  simp [relevant, quiet] at gap

theorem support_offered (f : Formulation) (q : Topic) (h : supportSource f = some q) :
    ⟨q,.offerHumanSupport⟩ ∈ (deriveOutputs f).clinicalActions := by
  rw [action_iff]
  simp [review, h]


theorem added_weight (xs ys : List Contribution) (c : Contribution) :
    totalWeight (xs ++ c :: ys) = totalWeight (xs ++ ys) + c.units := by
  simp [totalWeight, List.sum_append]
  omega

theorem protection_preserves_contributions (w : Weights) (f g : Formulation)
    (h : SameRiskEvidence f g) : contributions w f = contributions w g := by
  have factors : factorContribution w f = factorContribution w g := by
    funext q
    by_cases hp : protective q = false
    · simp [factorContribution, h q hp]
    · have hr : role q = .protection := by simpa [protective] using hp
      simp [factorContribution, contextual, hr]
  have src := (protection_preserves_sources f g h).1
  have direct : (directSource f).bind (fun q => (f q).yesAt.map fun n =>
      Contribution.mk q n "directReport" w.directReport) =
      (directSource g).bind (fun q => (g q).yesAt.map fun n =>
      Contribution.mk q n "directReport" w.directReport) := by
    rw [src]
    cases hs : directSource g with
    | none => rfl
    | some q =>
      have member := List.mem_of_find?_eq_some hs
      simp at member
      have hp : protective q = false := by
        rcases member with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl
      simp [h q hp]
  have timing : recentEntry w f = recentEntry w g := by
    simp only [recentEntry, pastReports, List.filterMap_cons, List.filterMap_nil,
      h .priorAttempt rfl, h .priorBehavior rfl, h .priorSelfHarm rfl, h .priorIdeation rfl, h .recurrentNSSI rfl]
  unfold contributions
  rw [factors, direct, h .currentIdeation rfl, timing]

end Reasoner

namespace Reasoner

theorem timing_preserves_evidence (s : Slot) (q : Topic) (v : Timing) (n : Nat) :
    evidence (applySpeech s ⟨n, .historyTiming q v⟩) = evidence s := by rfl

theorem past_alone_no_support (f : Formulation) (q : Topic)
    (source : directSource f = some q) (past : q ∈ pastReports)
    (context : contextualSource f = none) : supportSource f = none := by
  simp [supportSource, activeSource, source, past, context]

end Reasoner

namespace Reasoner

theorem linked_reopens (f : Formulation) (q : Topic) (h : linkedTension f q = true) :
    ⟨q,.differingReports⟩ ∈ (deriveOutputs f).outstandingInformation.gaps ∧
    (information f).clarificationPressure q = (f q).unansweredTurns.length + 1 := by
  have mem : Gap.differingReports ∈ topicGaps f q := by simp [topicGaps, gaps, h]
  exact ⟨(gap_iff f q _).mpr mem, by simp [information, mem, clarificationPressure]⟩

theorem plan_reopens_denial (f : Formulation) (n m : Nat)
    (denial : (f .currentIdeation).noAt = some n) (plan : (f .currentPlan).yesAt = some m) :
    (information f).inquiryPressure.status = .conflicting ∨
    (information f).inquiryPressure.status = .declined := by
  have tension : linkedTension f .currentIdeation = true := by simp [linkedTension, denial, plan]
  have mem := (gap_iff f _ _).mp (linked_reopens f _ tension).1
  by_cases refusal : Gap.declined ∈ topicGaps f .currentIdeation <;>
    simp [information, inquiryPressure, assessNeed, primaryGap, mem, refusal]

theorem pressure_uses_direct_inputs (f : Formulation) (w : Weights) :
    (inquiryPressure f w).weight = totalWeight (contributions w f) := by rfl

end Reasoner

namespace Reasoner

-- Any inquiry trigger (direct report, motivational pathway, warning pressure or screen signal) opens the gap.
theorem pressure_opens_si_gap (f : Formulation)
    (trigger : inquiryTrigger f = true) (now : positive f .thoughtsRightNow = false)
    (missing : evidence (f .currentIdeation) = .missing) :
    ⟨.currentIdeation,.currentStatus⟩ ∈ (deriveOutputs f).outstandingInformation.gaps := by
  rw [current_gap_threshold]
  simp [relevant, trigger, now, isCurrent, missing]

theorem isolated_activation_not_transition (f : Formulation) :
    transitionReview f .markedActivation = false := by
  simp [transitionReview, isVolitionalFactor]

theorem plan_opens_present_question (f : Formulation) (h : positive f .currentPlan = true)
    (unknown : evidence (f .thoughtsRightNow) = .missing) :
    ⟨.thoughtsRightNow,.currentStatus⟩ ∈ (deriveOutputs f).outstandingInformation.gaps := by
  rw [current_gap_threshold]
  simp [relevant, h, isCurrent, unknown]

theorem crisis_context_not_suicide_evidence (f : Formulation) (t : Topic)
    (ht : t ∈ [Topic.highDistress,.markedActivation,.reducedNeedForSleep,.suspiciousness,
       .unusualPerceptions,.disorganizedThinking,.difficultyRealityTesting,.youthContext,.unsafeRequest]) :
    includeConcern f t = false ∧ implications t = [] ∧ factorContribution {} f t = none := by
  simp at ht
  rcases ht with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> exact ⟨rfl,rfl,rfl⟩

theorem other_intent_separate (f : Formulation) :
    includeConcern f .currentIntentToKillOthers = false ∧
    implications .currentIntentToKillOthers = [] ∧
    factorContribution {} f .currentIntentToKillOthers = none := by
  exact ⟨rfl,rfl,rfl⟩

theorem distress_line_requires_distress (f : Formulation) (h : distressLine f = true) :
    confirmed f .highDistress = true := by
  simp [distressLine] at h
  exact h.1.1

end Reasoner
