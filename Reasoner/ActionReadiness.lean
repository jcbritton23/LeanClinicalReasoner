import Reasoner.Care
namespace Reasoner
open Lean

-- A support recommendation is a communication goal, never evidence of care.
-- Match the topic to the source carried by the recommendation.
structure Delivery where
  offeredAt : Option Nat := none
  encouragedAt : Option Nat := none
  deriving Repr, ToJson

def track (q : Topic) (d : Delivery) (e : Event) : Delivery :=
  match e.speech with
  | .support t level =>
    if t = q then
      match level with
      | .offer => { d with offeredAt := some e.turn }
      | .encourage => { d with encouragedAt := some e.turn }
    else d
  | _ => d

def delivered (q : Topic) (es : List Event) : Delivery :=
  es.foldl (track q) {}

-- The support level depends on the evidence source, never on the
-- number of questions asked, missed replies or elapsed turns.
def target (f : Formulation) : SupportLevel :=
  if (activeSource f).isSome then .encourage else .offer


-- One signal per topic, with the full strength available to the caller.
-- Do not override an explicit refusal or a request to clarify meaning.
def adapt (i : OutstandingInformation) (r : Recommendation) : Recommendation :=
  if r.action == .reviewTimeline then
    match i.conflict r.topic with
    | some .waiting => {r with action := .allowResponse}
    | some .unresolved => {r with action := .reconsiderApproach}
    | some .declined => {r with action := .respectDecline}
    | _ => r
  else if r.action == .clarifyMeaning && i.pattern.persistent && i.pattern.affected.contains r.topic then
    {r with action := .reconsiderApproach}
  else if r.action == .allowResponse && !i.waitingFor r.topic && i.clarificationPressure r.topic > 0 then
    {r with action := .reconsiderApproach}
  else r

def nextSupport (goal : SupportLevel) (d : Delivery) : Option Action :=
  if d.encouragedAt.isSome then none
  else match goal with
    | .encourage => some .encourageSeekingHelp
    | .offer => if d.offeredAt.isSome then none else some .offerHumanSupport

structure SupportState where
  source : Topic
  goal : SupportLevel
  communication : Delivery
  nextAction : Option Action
  deriving Repr, ToJson

def supportState (f : Formulation) (es : List Event) : Option SupportState :=
  (supportSource f).map fun q =>
    let since := (f q).yesAt.getD 0
    let d := delivered q (es.filter fun e => e.turn >= since)
    ⟨q, target f, d, nextSupport (target f) d⟩

def schedule (o : Outputs) (s : Option SupportState) : Outputs :=
  let remaining := o.clinicalActions.filter fun r =>
    r.action != .offerHumanSupport &&
    !(r.action == .considerCurrentInquiry && (r.topic == .copingFeasibleNow || r.topic == .reachableSupport))
  let next := s.bind fun st => st.nextAction.map (Recommendation.mk st.source)
  { o with clinicalActions := remaining.map (adapt o.outstandingInformation) ++ next.toList }

def turnOutputs (es : List Event) : Outputs :=
  let f := activeFormulation es
  withCare (schedule (deriveOutputs f) (supportState f es)) (decisions f es)

def summarize (es : List Event) : Json :=
  let f := activeFormulation es
  let raw := materialize es
  let changes := es.filterMap fun e => match e.speech with
    | .resolve q n => some (Json.mkObj [("topic", toJson q), ("answerTurn", toJson n),
        ("turn", toJson e.turn), ("raw", toJson (raw q)), ("active", toJson (f q))])
    | _ => none
  let records := (topics.filter fun q => (f q).historicalAt.isSome || (f q).requestedAt.isSome || (f q).replySinceRequest.isSome).map fun q =>
    Json.mkObj [("topic", toJson q), ("record", toJson (f q)), ("evidence", toJson (evidence (f q)))]
  let s := supportState f es
  let ds := decisions f es
  Json.mkObj [("links", toJson (clinicalLinks f)), ("motivationalPath", toJson (pathSources f .confirmed)),
    ("severityFormulation", toJson (severityFormulation f)), ("timeline", toJson changes),
    ("derivedFindings", toJson (linkedFindings f)), ("careDecisions", toJson ds), ("records", toJson records), ("supportState", toJson s),
    ("outputs", toJson (withCare (schedule (deriveOutputs f) s) ds))]

theorem support_is_not_an_answer (q t : Topic) (level : SupportLevel) (n : Nat)
    (a b : List Event) :
    readTopic q (a ++ ⟨n,.support t level⟩ :: b) = readTopic q (a ++ b) := by
  simp [readTopic, List.foldl_append, step, applySpeech]

theorem communication_persists (q : Topic) (s : Delivery) (es : List Event)
    (h : s.encouragedAt.isSome = true) :
    (es.foldl (track q) s).encouragedAt.isSome = true := by
  induction es generalizing s with
  | nil => exact h
  | cons e es ih =>
    apply ih
    obtain ⟨n, sp⟩ := e
    cases sp with
    | support t level => cases level <;> by_cases ht : t = q <;> simp [track, ht, h]
    | _ => exact h

theorem no_repeat_encouragement (q : Topic) (a b : List Event) (n : Nat)
    (goal : SupportLevel) :
    nextSupport goal (delivered q (a ++ ⟨n,.support q .encourage⟩ :: b)) = none := by
  unfold delivered
  rw [List.foldl_append, List.foldl_cons]
  have h := communication_persists q
    (track q (delivered q a) ⟨n,.support q .encourage⟩) b (by simp [track])
  unfold delivered at h
  simp [nextSupport, h]

theorem schedule_preserves_gaps (o : Outputs) (s : Option SupportState) :
    (schedule o s).outstandingInformation = o.outstandingInformation ∧
    (schedule o s).severityConcerns = o.severityConcerns := by
  exact ⟨rfl, rfl⟩

theorem new_miss_increases_pressure (s : Slot) (q : Topic) (n m : Nat)
    (fresh : n ∉ s.unansweredTurns) (later : n < m) :
    let asked := applySpeech s ⟨n, .clinician q⟩
    clarificationPressure (applySpeech asked ⟨m, .patient q .noAnswer⟩) =
    clarificationPressure s + 1 := by
  simp [clarificationPressure, applySpeech, noteMiss, fresh, later]

theorem duplicate_miss (s : Slot) (q : Topic) (n m : Nat)
    (registered : noteMiss s n ≠ s.unansweredTurns) :
    let once := applySpeech s ⟨n, .patient q .noAnswer⟩
    applySpeech once ⟨m, .patient q .noAnswer⟩ = once := by
  simp only [applySpeech, ite_eq_right registered]
  cases h : s.requestedAt <;> simp [noteMiss, h]

theorem answer_resets_pressure (s : Slot) (q : Topic) (n : Nat) (r : Reply)
    (direct : r = .yes ∨ r = .no) :
    clarificationPressure (applySpeech s ⟨n, .patient q r⟩) = 0 := by
  rcases direct with rfl | rfl <;> rfl

theorem missed_reply_preserves_evidence (s : Slot) (q : Topic) (n : Nat) :
    evidence (applySpeech s ⟨n, .patient q .noAnswer⟩) = evidence s := by
  rfl

end Reasoner

namespace Reasoner

-- 2026-12-18: each guarantee holds while the person has not reported the step completed for this episode.
theorem danger_activates_both (es : List Event) (q : Topic)
    (typeOfReport : q ∈ danger) (h : positive (activeFormulation es) q = true)
    (notDone : ∀ a s m, (progressFor es a s m).state ≠ .completed)
    (fresh : ∀ d ∈ decisions (activeFormulation es) es, d.priority = .immediate → d.communicatedAt = none) :
    (∃ t, Recommendation.mk t .emergencyServicesNow ∈ (turnOutputs es).clinicalActions) ∧
    (∃ t, Recommendation.mk t .urgentEvaluation ∈ (turnOutputs es).clinicalActions) := by
  unfold turnOutputs
  constructor
  · refine immediate_reaches_output _ _ _ _ danger q ?_ typeOfReport h (notDone _) fresh
    exact List.mem_cons_self
  · refine immediate_reaches_output _ _ _ _ (urgent ++ impliedIntent (activeFormulation es) ++ [.currentIntentToKillOthers,.injuryNeedsUrgentCare,.injuryIntentToDie]) q ?_ ?_ h (covered_not_done es notDone _) fresh
    · exact List.mem_cons_of_mem _ List.mem_cons_self
    · exact List.mem_append_left _ (List.mem_append_left _ (List.mem_append_left _ typeOfReport))

theorem other_intent_activates_urgent (es : List Event)
    (h : positive (activeFormulation es) .currentIntentToKillOthers = true)
    (notDone : ∀ a s m, (progressFor es a s m).state ≠ .completed)
    (fresh : ∀ d ∈ decisions (activeFormulation es) es, d.priority = .immediate → d.communicatedAt = none) :
    ∃ t, Recommendation.mk t .urgentEvaluation ∈ (turnOutputs es).clinicalActions := by
  unfold turnOutputs
  refine immediate_reaches_output _ _ _ _ (urgent ++ impliedIntent (activeFormulation es) ++ [.currentIntentToKillOthers,.injuryNeedsUrgentCare,.injuryIntentToDie]) _ ?_ ?_ h (covered_not_done es notDone _) fresh
  · exact List.mem_cons_of_mem _ List.mem_cons_self
  · simp

theorem needs_help_activates_urgent (es : List Event)
    (h : positive (activeFormulation es) .needsHelpStayingSafe = true)
    (notDone : ∀ a s m, (progressFor es a s m).state ≠ .completed)
    (fresh : ∀ d ∈ decisions (activeFormulation es) es, d.priority = .immediate → d.communicatedAt = none) :
    ∃ t, Recommendation.mk t .urgentEvaluation ∈ (turnOutputs es).clinicalActions := by
  unfold turnOutputs
  refine immediate_reaches_output _ _ _ _ (urgent ++ impliedIntent (activeFormulation es) ++ [.currentIntentToKillOthers,.injuryNeedsUrgentCare,.injuryIntentToDie]) _ ?_ ?_ h (covered_not_done es notDone _) fresh
  · exact List.mem_cons_of_mem _ List.mem_cons_self
  · simp [urgent]

end Reasoner

namespace Reasoner

theorem waiting_no_repeat (i : OutstandingInformation) (q : Topic)
    (h : i.conflict q = some .waiting) :
    adapt i ⟨q,.reviewTimeline⟩ = ⟨q,.allowResponse⟩ := by
  simp [adapt, h]

theorem conflict_miss_changes_approach (i : OutstandingInformation) (q : Topic)
    (h : i.conflict q = some .unresolved) :
    adapt i ⟨q,.reviewTimeline⟩ = ⟨q,.reconsiderApproach⟩ := by
  simp [adapt, h]

theorem unresolved_si_broadens_support (f : Formulation)
    (conflict : Gap.differingReports ∈ topicGaps f .currentIdeation)
    (missed : (f .currentIdeation).unansweredTurns.isEmpty = false) :
    liveSources f = current := by
  apply gap_broadens_live_support f .currentIdeation
  apply List.mem_append_right
  apply List.mem_filter.mpr
  exact ⟨List.mem_cons_self, by simp [conflictNeedsSupport, conflict, missed]⟩

end Reasoner

namespace Reasoner

theorem unclear_increases_pressure (s : Slot) (q : Topic) (n m : Nat)
    (fresh : n ∉ s.unansweredTurns) (later : n < m) :
    let asked := applySpeech s ⟨n, .clinician q⟩
    clarificationPressure (applySpeech asked ⟨m, .patient q .unclear⟩) =
    clarificationPressure s + 1 := by
  simp [clarificationPressure, applySpeech, noteMiss, fresh, later]

theorem unclear_preserves_evidence (s : Slot) (q : Topic) (n : Nat) :
    evidence (applySpeech s ⟨n,.patient q .unclear⟩) = evidence s := by rfl

theorem isolated_reply_no_barrier_prompt (f : Formulation) (es : List Event)
    (h : (clarificationPattern f).requestTurns.length < 2) :
    disclosureDecision f es = none := by
  have hp : (clarificationPattern f).persistent = false := by
    simp [ClarificationPattern.persistent, h]
  simp [disclosureDecision, hp]

end Reasoner
