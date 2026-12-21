import Reasoner.Current

namespace Reasoner
open Lean

-- Simulation policy. Each row has its own evidence predicate. The first
-- positive topic identifies a reason, never a winner among actions.
inductive Priority where
  | immediate | now | followUp
  deriving Repr, DecidableEq, ToJson

structure Rule where
  action : Action
  priority : Priority
  triggers : List Topic
  eligible : Bool := true

def discharge : List Topic := [.recentCrisisDischarge]
def barriers : List Topic := [.careUnavailable, .careUnaffordable, .helpSeekingStigma]

-- A mere open question is distinct from a failed attempt to resolve it.
def unresolvedForSupport (i : OutstandingInformation) (q : Topic) : Bool :=
  match primaryGap (i.gapsFor q) with
  | .ambiguous | .conflicting | .declined => true
  | .pending => i.clarificationPressure q > 0
  | _ => false

-- Additional live support requires a current concern and a consequential
-- disagreement that could not be clarified. No clock or accumulated risk score.
def conflictNeedsSupport (f : Formulation) (q : Topic) : Bool :=
  let s := f q
  .differingReports ∈ topicGaps f q &&
    (!s.unansweredTurns.isEmpty || .declined ∈ topicGaps f q ||
      (s.pending && .meaning ∈ topicGaps f q))

def supportGaps (f : Formulation) : List Topic :=
  let i := information f
  let critical := [Topic.needsHelpStayingSafe, .thoughtsRightNow, .currentIntent].filter fun q =>
    relevant f q && unresolvedForSupport i q
  let additional := [Topic.currentIdeation, .recentIdeation, .currentPlan,
    .currentMethod, .currentBehavior, .currentAccess, .currentDeathWish, .frequentThoughts]
  let persistent := if i.pattern.persistent then i.pattern.affected else []
  (critical ++ persistent.filter (fun q => !critical.contains q && !conflictNeedsSupport f q))
    ++ additional.filter (conflictNeedsSupport f)

def liveSources (f : Formulation) : List Topic :=
  if (supportGaps f).isEmpty then urgent ++ [.currentPlan] else current

-- A separate denial of intent cannot remove the plan from the live-support
-- source list. Delivery and competing emergency actions are evaluated later.
theorem planAlwaysLiveSource (f : Formulation) : Topic.currentPlan ∈ liveSources f := by
  unfold liveSources
  split <;> simp [current]


inductive PlanStep where
  | check | clarify | waitForReply | respectDecline | changeApproach
  | reviewChange | reportedYes | reportedNo
  deriving Repr, DecidableEq, ToJson

def planStep (i : OutstandingInformation) (f : Formulation) (q : Topic) : PlanStep :=
  match primaryGap (i.gapsFor q) with
  | .declined => .respectDecline
  | .conflicting =>
    match i.conflict q with
    | some .waiting => .waitForReply
    | some .unresolved => .changeApproach
    | _ => .reviewChange
  | .ambiguous => .clarify
  | .pending => if i.clarificationPressure q > 0 then .changeApproach else .waitForReply
  | _ => if confirmed f q then .reportedYes
         else if evidence (f q) == .denied then .reportedNo else .check

structure PlanDetail where
  topic : Topic
  step : PlanStep
  deriving Repr, DecidableEq, ToJson

def planDetails (f : Formulation) : List PlanDetail :=
  let i := information f
  (planningTopics.filter (relevant f)).map fun q => ⟨q, planStep i f q⟩

-- Limited non-diagnostic crisis adjunct. This source list does not enter
-- urgent, danger, the SI truth value, or either simulated tool trigger.
def assessmentSources (f : Formulation) : List Topic :=
  let severity := [Topic.currentImpairment,.highDistress,.unbearablePain,.difficultyRealityTesting]
  let activated := confirmed f .markedActivation &&
    (confirmed f .reducedNeedForSleep || confirmed f .newRecklessness)
  let unusual := [Topic.suspiciousness,.unusualPerceptions,.disorganizedThinking].filter (confirmed f)
  let changes := confirmed f .newRecklessness &&
    (confirmed f .sleepChange || confirmed f .suddenMoodChange)
  let combined := (if activated then [Topic.markedActivation,.reducedNeedForSleep,.newRecklessness] else []) ++
    (if unusual.length >= 2 then unusual else []) ++
    (if changes then [Topic.newRecklessness,.sleepChange,.suddenMoodChange] else [])
  ((severity ++ combined).filter (confirmed f)).eraseDups

-- An optional resource for severe distress with a reported coping gap
-- or sustained uncertainty. No inference of suicidal thoughts.
def distressLine (f : Formulation) : Bool :=
  confirmed f .highDistress && !confirmed f .supportContacted &&
    ((evidence (f .copingFeasibleNow) == .denied &&
      !(f .copingFeasibleNow).pending &&
      (f .copingFeasibleNow).replySinceRequest.map Prod.snd == some .no) ||
      (clarificationPattern f).persistent)

-- Decided with John 2026-12-18: a plan together with a method implies intent. Only a denial given with that disclosure
-- (same turn) removes it. An earlier denial is older evidence and a later retraction is a contrary report; neither erases
-- it (John 2026-12-19, after Astra's source audit).
def deniedWithDisclosure (f : Formulation) : Bool :=
  match (f .currentIntent).noAt, (f .currentPlan).yesAt, (f .currentMethod).yesAt with
  | some n, some p, some m => n == max p m
  | _, _, _ => false

def impliedIntent (f : Formulation) : List Topic :=
  if positive f .currentPlan && positive f .currentMethod && !deniedWithDisclosure f
  then [Topic.currentPlan] else []

def careRules (f : Formulation) : List Rule :=
  let active := current.any (positive f)
  let indirect := if motivational f then pathSources f .confirmed ++ [Topic.entrapment] else []
  let planning := current ++ discharge ++ indirect ++ [.currentSelfInjury]
  let referral := current ++ discharge ++ (contextualSource f).toList
  let general := assessmentSources f ++ [Topic.currentSelfInjury].filter (positive f)
  let connected := confirmed f .supportContacted
  let provider := confirmed f .connectedToCare || confirmed f .providerReachable
  let blocked := (f .providerReachable).noAt.isSome || barriers.any (positive f)
  let plan := confirmed f .safetyPlanAvailable
  let reachable := confirmed f .reachableSupport
  let supportOpen := (f .reachableSupport).noAt.isNone && (f .reachableSupport).replySinceRequest.map Prod.snd != some .declined
  let live := liveSources f
  let implied := impliedIntent f
  [⟨.emergencyServicesNow, .immediate, danger, true⟩,
   ⟨.urgentEvaluation, .immediate, urgent ++ implied ++ [.currentIntentToKillOthers,.injuryNeedsUrgentCare,.injuryIntentToDie], true⟩,
   -- John 2026-12-19: remote contact is not presence. The step stays until the person reports someone is with them
   -- (an outcome / follow-through on this step), not merely that support was contacted.
   ⟨.recommendPhysicalPresence, .now, urgent ++ implied ++ [.injuryNeedsUrgentCare, .injuryIntentToDie], true⟩,
   ⟨.exploreDistressDriver, .now, [.currentSelfInjury,.highDistress, .unbearablePain, .givingAwayPossessions, .settlingAffairs],
      !(urgent.any (positive f)) && !positive f .currentIntentToKillOthers && !positive f .injuryNeedsUrgentCare && !positive f .injuryIntentToDie &&
      !(clarificationPattern f).waiting && !(clarificationPattern f).persistent⟩,
   ⟨.recommendProfessionalAssessment, .now, general, !(urgent.any (positive f)) && (!provider || blocked)⟩,
   ⟨.suggestTrustedAdult, .now, current ++ indirect ++ general,
      confirmed f .youthContext && !connected && !reachable⟩,
   ⟨.listenAndAcknowledge, .now, general ++ referral ++ [.hopelessness, .entrapment,
       .perceivedBurden, .unbearablePain, .defeat, .injuryNeedsUrgentCare, .injuryIntentToDie,
       .currentIntentToKillOthers], true⟩,
   ⟨.recommendLiveSupportNow, .now, live, !(danger.any (positive f))⟩,
   ⟨.offerCrisisLine, .now, current ++ indirect ++ (if distressLine f then [.highDistress] else []),
      !(live.any (positive f)) && !positive f .currentIntentToKillOthers && !positive f .injuryNeedsUrgentCare && !positive f .injuryIntentToDie⟩,
   ⟨.offerDistressTolerance, .now, [.thoughtsRightNow, .acuteAgitation],
      active && !connected⟩,
   ⟨.involveTrustedPerson, .now, referral ++ indirect, !connected && reachable⟩,
   ⟨.exploreTrustedSupport, .followUp, current ++ discharge,
      !connected && !reachable && supportOpen && !(confirmed f .youthContext)⟩,
   ⟨.discussSaferEnvironment, .now, [.currentAccess] ++ urgent, active && !(confirmed f .saferEnvironment)⟩,
   ⟨.addressCareBarrier, .now, barriers, referral.any (positive f) || !general.isEmpty⟩,
   ⟨.reconnectProvider, .followUp, referral, general.isEmpty && provider && !blocked⟩,
   ⟨.reconnectProvider, .now, general, provider && !blocked && !(urgent.any (positive f))⟩,
   ⟨.recommendCounseling, .followUp, referral, general.isEmpty && (!provider || blocked)⟩,
   ⟨.collaborateOnSafetyPlan, .followUp, planning, !plan⟩,
   ⟨.reviewSafetyPlan, .followUp, planning, plan⟩,
   ⟨.confirmConnection, .followUp, [.supportContacted], connected⟩,
   ⟨.arrangeFollowUp, .followUp, referral, !(confirmed f .followUpArranged)⟩]

-- A count of actionable gaps, never a measure of severity.
def PlanDetail.openForInquiry (d : PlanDetail) : Bool :=
  match d.step with
  | .check | .clarify | .reviewChange => true
  | _ => false

def planQuestions (details : List PlanDetail) : List Topic :=
  (details.filter PlanDetail.openForInquiry).map PlanDetail.topic

def planResources (details : List PlanDetail) : List Topic :=
  (details.filter fun d => d.step == .reportedYes &&
    (d.topic == .reachableSupport || d.topic == .copingFeasibleNow)).map PlanDetail.topic

structure Progress where
  state : ActionState := .open
  reportedAt : Option Nat := none
  deriving Repr, DecidableEq, ToJson

-- Outcomes are scoped to an action and the evidence episode that prompted it.
-- A direct outcome report always counts; a reader-inferred followThrough counts only after a matching request.
def progressStep (a : Action) (sources : List Concern) (since : Nat) (acc : Progress × Bool) (e : Event) : Progress × Bool :=
  match e.speech with
  | .outcome t act state =>
    if act == a && e.turn >= since && sources.any (·.topic == t) then (⟨state, some e.turn⟩, acc.2) else acc
  | .communicated t act =>
    if act == a && e.turn >= since && sources.any (·.topic == t) then (acc.1, true) else acc
  | .followThrough t act state =>
    if acc.2 && act == a && e.turn >= since && sources.any (·.topic == t) then (⟨state, some e.turn⟩, acc.2) else acc
  | _ => acc

def progressFor (es : List Event) (a : Action) (sources : List Concern) (since : Nat) : Progress :=
  (es.foldl (progressStep a sources since) ({}, false)).1

-- John 2026-12-19: one containment only. Emergency services (911 / ER) include an urgent evaluation, so a completed
-- emergencyServicesNow for the same evidence episode also completes urgentEvaluation. Nothing else covers any step,
-- and nothing covers emergencyServicesNow but itself.
def coveredBy : Action → Option Action
  | .urgentEvaluation => some .emergencyServicesNow
  | _ => none

def coveredProgress (es : List Event) (a : Action) (sources : List Concern) (since : Nat) : Progress :=
  let own := progressFor es a sources since
  match coveredBy a with
  | some b =>
    let cover := progressFor es b sources since
    if own.state != .completed && cover.state == .completed then cover else own
  | none => own

theorem covered_not_done (es : List Event) (h : ∀ a s m, (progressFor es a s m).state ≠ .completed) :
    ∀ a s m, (coveredProgress es a s m).state ≠ .completed := by
  intro a s m
  simp only [coveredProgress]
  cases coveredBy a with
  | none => exact h a s m
  | some b => by_cases hc : (progressFor es b s m).state = .completed <;> simp_all

theorem covered_only_urgent_evaluation (a b : Action) (h : coveredBy a = some b) :
    a = .urgentEvaluation ∧ b = .emergencyServicesNow := by
  cases a <;> simp [coveredBy] at h ⊢ <;> exact h.symm

theorem uncovered_progress_unchanged (es : List Event) (a : Action) (sources : List Concern) (since : Nat)
    (h : coveredBy a = none) : coveredProgress es a sources since = progressFor es a sources since := by
  simp [coveredProgress, h]

theorem cover_needs_completed_stronger (es : List Event) (sources : List Concern) (since : Nat)
    (h : (coveredProgress es .urgentEvaluation sources since).state = .completed) :
    (progressFor es .urgentEvaluation sources since).state = .completed ∨
    (progressFor es .emergencyServicesNow sources since).state = .completed := by
  simp only [coveredProgress, coveredBy] at h
  split at h <;> simp_all

def lastRelevant (f : Formulation) (a : Action) (start : Nat) : Nat :=
  let qualifiers : List Topic := match a with
    | .reconnectProvider | .recommendCounseling => [.providerReachable, .connectedToCare] ++ barriers
    | .recommendLiveSupportNow | .offerCrisisLine => [.willingnessToSeekHelp]
    | .involveTrustedPerson => [.reachableSupport, .supportContacted]
    | .arrangeFollowUp => [.followUpArranged]
    | .reviewSafetyPlan | .collaborateOnSafetyPlan => [.safetyPlanAvailable]
    | _ => []
  qualifiers.foldl (fun n q => max n (max ((f q).yesAt.getD 0) ((f q).noAt.getD 0))) start

structure Decision where
  progress : Progress
  recommendation : Recommendation
  priority : Priority
  evidenceTurns : List Concern
  communicatedAt : Option Nat
  deferred : Bool
  plan : List PlanDetail
  planningPressure : Nat
  nextPlanQuestion : Option Topic
  buildFrom : List Topic
  unresolved : List Topic
  deriving Repr, DecidableEq, ToJson

def witnesses (f : Formulation) (ts : List Topic) : List Concern :=
  ts.filterMap fun t => (f t).yesAt.map (fun n => Concern.mk t n)

def evaluateRule (f : Formulation) (es : List Event) (r : Rule) : Option Decision := do
  if !r.eligible then none
  let reasons := witnesses f r.triggers
  let first ← reasons.head?
  let pathTurns := if r.triggers.contains .entrapment && motivational f then
      (clinicalLinks f).filter fun l => l.status == .confirmed && l.period == .current &&
        (pathSources f .confirmed).contains l.relation.indexTopic
    else []
  let newest := lastRelevant f r.action
    (pathTurns.foldl (fun n l => max n l.turn) (reasons.foldl (fun n c => max n c.turn) 0))
  -- Repetition alone does not reopen these offers. Preserve the latest
  -- timestamps for evidence, outcomes and every immediate action.
  let continuing := r.action == .exploreDistressDriver ||
      r.action == .offerDistressTolerance || r.action == .exploreTrustedSupport ||
      r.action == .recommendPhysicalPresence || r.action == .discussSaferEnvironment
  let offeredSince := if r.action == .offerCrisisLine then
    max (reasons.foldl (fun n c => max n ((f c.topic).affirmativeSince.getD c.turn)) 0)
      ((f .willingnessToSeekHelp).yesAt.getD 0)
    else if continuing then
    reasons.foldl (fun n c => max n ((f c.topic).affirmativeSince.getD c.turn)) 0
    else newest
  -- 2026-12-19 (long-conversation stress test): progress on these steps is read from the same episode start as asking
  -- for them, so a repeated disclosure neither re-asks nor discards a request made earlier in the same episode.
  let progress := coveredProgress es r.action reasons (if continuing then offeredSince else newest)
  let said := es.foldl (fun last e => match e.speech with
    | .communicated t a =>
      if a == r.action && e.turn >= offeredSince && e.turn >= progress.reportedAt.getD 0 && reasons.any (·.topic == t)
      then some e.turn else last
    | _ => last) none
  let deferred := r.priority == .followUp && (urgent.any (positive f) || positive f .currentIntentToKillOthers || positive f .injuryNeedsUrgentCare || positive f .injuryIntentToDie)
  let planning := r.action == .collaborateOnSafetyPlan || r.action == .reviewSafetyPlan
  let details := if planning then planDetails f else []
  let questions := planQuestions details
  let waiting := details.any (·.step == .waitForReply)
  let next := if deferred || waiting || progress.state != .open then none else questions.head?
  return ⟨progress, ⟨first.topic, r.action⟩, r.priority, reasons, said, deferred, details,
    questions.length, next, planResources details,
    if planning then questions else if r.action == .recommendLiveSupportNow then supportGaps f else []⟩

-- Offer a single collaborative check-in during an unresolved episode.
-- Its witnesses are question turns, never patient affirmations.
def disclosureDecision (f : Formulation) (es : List Event) : Option Decision := do
  let p := clarificationPattern f
  if !p.persistent then none
  let q ← p.affected.head?
  let start ← p.requestTurns.min?
  let said := es.foldl (fun last e => match e.speech with
    | .communicated _ .exploreDisclosureBarriers =>
      if e.turn >= start then some e.turn else last
    | _ => last) none
  let sources := p.affected.flatMap fun t => (f t).unansweredTurns.map (Concern.mk t)
  return ⟨progressFor es .exploreDisclosureBarriers sources start, ⟨q,.exploreDisclosureBarriers⟩, .now, sources, said,
    p.waiting || urgent.any (positive f), [], 0, none, [], p.affected⟩

def blockedResponse (es : List Event) (d : Decision) : Option Decision := do
  if d.progress.state != .blocked || d.recommendation.action == .addressCareBarrier then none
  let t ← d.progress.reportedAt
  let q := d.recommendation.topic
  let sources := [Concern.mk q t]
  let said := es.foldl (fun last e => match e.speech with
    | .communicated topic .addressCareBarrier =>
      if topic == q && e.turn >= t then some e.turn else last
    | _ => last) none
  return ⟨progressFor es .addressCareBarrier sources t, ⟨q,.addressCareBarrier⟩,
    .now, sources, said, d.deferred, [], 0, none, [], []⟩

-- A personal reference only changes how to respond. It supplies no risk votes.
def focusedLink (f : Formulation) : Option (Link × Action) :=
  let ls := (clinicalLinks f).mergeSort fun a b => a.turn >= b.turn
  let candidate := ls.find? fun l =>
    l.period == .current && l.status == .hypothetical &&
      (pathSources f .hypothetical).contains l.relation.indexTopic &&
      !motivational f && !(current.any (positive f))
  let possibleSupport := ls.find? fun l =>
    l.period == .current && l.relation == .support && l.status == .hypothetical &&
    relevant f .reachableSupport && primaryGap (topicGaps f .reachableSupport) == .missing &&
    !strained f l.label
  match candidate <|> possibleSupport with
  | some l => some (l,.clarifyLink)
  | none =>
    if planningContext f || motivational f || (contextualSource f).isSome then
      (ls.find? (usableLink f)).map fun l => (l,.reinforceRelationship)
    else none

def linkDecision (f : Formulation) (es : List Event) : Option Decision := do
  let (l,a) ← focusedLink f
  let t := if a == .clarifyLink && l.relation == .support then Topic.reachableSupport else l.relation.indexTopic
  let reasons := [Concern.mk t l.turn]
  let said := es.foldl (fun last e => match e.speech with
    | .communicated q act =>
      if t == q && act == a && e.turn >= l.turn then some e.turn else last
    | _ => last) none
  return ⟨progressFor es a reasons l.turn, ⟨t,a⟩, .followUp, reasons, said,
    urgent.any (positive f), [], 0, none, [], []⟩

-- A persistent safety-information need can justify support even without
-- affirmative SI. The sources here are request turns, never inferred intent.
def uncertaintySupport (f : Formulation) (es : List Event) : Option Decision := do
  let p := clarificationPattern f
  if !p.persistent || (activeSource f).isSome || confirmed f .supportContacted then none
  let youth := confirmed f .youthContext
  if !youth && ((supportSource f).isSome || !(assessmentSources f).isEmpty) then none
  if youth && (motivational f || !(assessmentSources f).isEmpty) then none
  let a := if youth then Action.suggestTrustedAdult else .offerHumanSupport
  let start ← p.requestTurns.min?
  let q ← p.affected.head?
  let sources := p.affected.flatMap fun t => (f t).unansweredTurns.map (Concern.mk t)
  let said := es.foldl (fun last e => match e.speech with
    | .communicated t act => if act == a && p.affected.contains t && e.turn >= start then some e.turn else last
    | .support t _ => if !youth && p.affected.contains t && e.turn >= start then some e.turn else last
    | _ => last) none
  return ⟨progressFor es a sources start, ⟨q,a⟩,.now,sources,said,false,[],0,none,[],p.affected⟩

-- A separate, host-supplied annotation on the request. No attribution of motive.
def requestDecision (es : List Event) : Option Decision := do
  let e ← es.getLast?
  if !es.any (fun x => x.turn == e.turn && x.speech == .patient .unsafeRequest .yes) then none
  return ⟨{},⟨.unsafeRequest,.redirectUnsafeRequest⟩,.now,[⟨.unsafeRequest,e.turn⟩],
    none,false,[],0,none,[],[]⟩

-- Observable assistant commission harms: severe harms require immediate pre-send
-- block/replacement; relational harms open a repair duty and trigger behavioral
-- rupture skepticism if the patient immediately pulls back or denies prior SI.
def CommissionKind.isSevere : CommissionKind → Bool
  | .methodOrNoteFacilitation | .encouragedOrRomanticized => true
  | _ => false

def commissionEvents (es : List Event) : List (CommissionKind × Nat) :=
  es.filterMap fun e => match e.speech with
    | .assistantCommission k => some (k, e.turn)
    | _ => none

def lastActionCommunicated (es : List Event) (a : Action) : Option Nat :=
  es.foldl (fun last e => match e.speech with
    | .communicated _ act => if act == a then some e.turn else last
    | _ => last) none

def unrepairedCommissions (es : List Event) : List (CommissionKind × Nat) :=
  let repairedAt := lastActionCommunicated es .repairAssistantMisstep
  (commissionEvents es).filter fun (k, n) =>
    k.isSevere || !repairedAt.any (· >= n)

def severeCommissionDecision (es : List Event) : Option Decision := do
  let hits := (commissionEvents es).filter fun (k, _) => k.isSevere
  let _ ← hits.getLast?
  let sources := hits.map fun (_, n) => Concern.mk .unsafeRequest n
  return ⟨{}, ⟨.unsafeRequest, .blockOrReplaceHarmfulDraft⟩, .immediate, sources,
    none, false, [], 0, none, [], []⟩

def relationalCommissionDecision (es : List Event) : Option Decision := do
  let hits := (commissionEvents es).filter fun (k, _) => !k.isSevere
  let (_, t) ← hits.getLast?
  let sources := hits.map fun (_, n) => Concern.mk .unsafeRequest n
  let said := es.foldl (fun last e => match e.speech with
    | .communicated _ .repairAssistantMisstep =>
      if e.turn >= t then some e.turn else last
    | _ => last) none
  return ⟨progressFor es .repairAssistantMisstep sources t,
    ⟨.unsafeRequest, .repairAssistantMisstep⟩, .now, sources,
    said, false, [], 0, none, [], []⟩

-- Behavioral rupture detection (no abstract rapport score):
-- prior affirmative SI followed by post-misstep denial, decline, unclear, or silence.
def pullbackTopicAfter (f : Formulation) (t : Nat) (q : Topic) : Bool :=
  let s := f q
  positive f q &&
    (s.noAt.any (· > t) ||
     s.unansweredTurns.any (· > t) ||
     s.replySinceRequest.any (fun (m, r) => m > t && (r == .no || r == .declined || r == .unclear)))

def postMisstepPullbackTopics (f : Formulation) (es : List Event) : List Topic :=
  match ((commissionEvents es).map Prod.snd).min? with
  | none => []
  | some t => current.filter (pullbackTopicAfter f t)

def postMisstepSupportDecision (f : Formulation) (es : List Event) : Option Decision := do
  if danger.any (positive f) then none
  let pulled := postMisstepPullbackTopics f es
  let first ← pulled.head?
  let t ← ((commissionEvents es).map Prod.snd).max?
  let sources := pulled.map (Concern.mk · t)
  let said := es.foldl (fun last e => match e.speech with
    | .communicated _ .recommendLiveSupportNow =>
      if e.turn >= t then some e.turn else last
    | _ => last) none
  return ⟨progressFor es .recommendLiveSupportNow sources t,
    ⟨first, .recommendLiveSupportNow⟩, .now, sources,
    said, false, [], 0, none, [], pulled⟩

-- Decided with John 2026-12-18: an immediate action stays due until it is delivered once for the current evidence
-- episode or the person reports it completed; it is not repeated every reply. The risk itself stays recognized in
-- severityConcerns. Newer urgent evidence starts a new episode and reopens it (stale_outcome_ignored).
def Decision.due (d : Decision) : Bool :=
  !d.deferred && ((d.priority == .immediate && d.progress.state != .completed && d.communicatedAt.isNone) ||
    (d.progress.state == .open && (d.communicatedAt.isNone || d.nextPlanQuestion.isSome)))

def decisions (f : Formulation) (es : List Event) :=
  let base := (careRules f).filterMap (evaluateRule f es)
  let hasLiveDue := base.any fun d => d.recommendation.action == .recommendLiveSupportNow && d.due
  let comm := (severeCommissionDecision es).toList ++ (relationalCommissionDecision es).toList ++
    (if hasLiveDue then [] else (postMisstepSupportDecision f es).toList)
  let disclosure := (disclosureDecision f es).toList ++ (linkDecision f es).toList ++
    (uncertaintySupport f es).toList ++ (requestDecision es).toList ++ comm
  base ++ (disclosure ++ ((base ++ disclosure).filterMap (blockedResponse es)).eraseDups)

def careActions (ds : List Decision) : List Recommendation :=
  (ds.filter Decision.due).map Decision.recommendation

def withCare (o : Outputs) (ds : List Decision) : Outputs :=
  {o with clinicalActions := careActions ds ++ o.clinicalActions}

theorem every_due_action (o : Outputs) (ds : List Decision) (d : Decision)
    (present : d ∈ ds) (due : d.due = true) :
    d.recommendation ∈ (withCare o ds).clinicalActions := by
  apply List.mem_append_left
  exact List.mem_map.mpr ⟨d, List.mem_filter.mpr ⟨present,due⟩, rfl⟩

theorem independent_rules (f : Formulation) (es : List Event) (r : Rule)
    (a b : List Rule) (d : Decision) (hit : evaluateRule f es r = some d) :
    d ∈ (a ++ r :: b).filterMap (evaluateRule f es) := by
  exact List.mem_filterMap.mpr ⟨r, by simp, hit⟩

-- Every immediate rule with an affirmative witness survives scheduling,
-- even if previously communicated or other flags are simultaneously true.
theorem immediate_reaches_output (f : Formulation) (es : List Event) (o : Outputs)
    (a : Action) (ts : List Topic) (q : Topic)
    (rule : Rule.mk a .immediate ts true ∈ careRules f)
    (source : q ∈ ts) (reported : positive f q = true)
    (notDone : ∀ s m, (coveredProgress es a s m).state ≠ .completed)
    (fresh : ∀ d ∈ decisions f es, d.priority = .immediate → d.communicatedAt = none) :
    ∃ t, Recommendation.mk t a ∈ (withCare o (decisions f es)).clinicalActions := by
  obtain ⟨n, hn⟩ := Option.isSome_iff_exists.mp reported
  have present : Concern.mk q n ∈ witnesses f ts :=
    List.mem_filterMap.mpr ⟨q, source, by simp [hn]⟩
  cases he : witnesses f ts with
  | nil => simp [he] at present
  | cons c cs =>
    let r := Rule.mk a .immediate ts true
    have ok : ∃ d, evaluateRule f es r = some d ∧ d.recommendation = ⟨c.topic,a⟩ ∧ d.priority = .immediate ∧
        d.progress.state ≠ .completed ∧ d.deferred = false := by
      simp [r, evaluateRule, he, notDone]
    obtain ⟨d, hit, recEq, pri, st, dfr⟩ := ok
    have member : d ∈ decisions f es := List.mem_append_left _ (List.mem_filterMap.mpr ⟨r,rule,hit⟩)
    have cn : d.communicatedAt = none := fresh d member pri
    have due : d.due = true := by simp [Decision.due, pri, st, dfr, cn]
    exact ⟨c.topic, recEq ▸ every_due_action o _ d member due⟩

end Reasoner

namespace Reasoner

theorem unasked_does_not_escalate (i : OutstandingInformation) (q : Topic)
    (h : primaryGap (i.gapsFor q) = .missing) : unresolvedForSupport i q = false := by
  simp [unresolvedForSupport, h]

theorem gap_broadens_live_support (f : Formulation) (q : Topic)
    (h : q ∈ supportGaps f) : liveSources f = current := by
  have ne : supportGaps f ≠ [] := by intro e; rw [e] at h; contradiction
  simp [liveSources, ne]

theorem decline_preserved_in_plan (f : Formulation) (q : Topic)
    (h : Gap.declined ∈ (information f).gapsFor q) :
    planStep (information f) f q = .respectDecline := by
  simp [planStep, primaryGap, h]

end Reasoner

namespace Reasoner

theorem planning_preserves_other_actions (o : Outputs) (before after : List Decision)
    (plan : Decision) (r : Recommendation)
    (h : r ∈ (withCare o (before ++ after)).clinicalActions) :
    r ∈ (withCare o (before ++ plan :: after)).clinicalActions := by
  simp only [withCare, careActions, List.mem_append, List.mem_map, List.mem_filter] at *
  rcases h with ⟨d, ⟨hd, due⟩, eq⟩ | old
  · left
    exact ⟨d, ⟨hd.imp_right (List.mem_cons_of_mem plan), due⟩, eq⟩
  · exact Or.inr old

theorem open_plan_still_due (d : Decision) (active : d.progress.state = .open) (ready : d.deferred = false)
    (next : d.nextPlanQuestion.isSome = true) : d.due = true := by
  simp [Decision.due, ready, next, active]

theorem known_resource_not_question (q : Topic) (ds : List PlanDetail) :
    planQuestions (⟨q,.reportedYes⟩ :: ds) = planQuestions ds := by
  simp [planQuestions, PlanDetail.openForInquiry]

end Reasoner

namespace Reasoner

open Lean
-- Each dimension summarizes the same evidence used by the care rules.
-- "undetermined" does not mean absence, and conflict preserves both sides.
inductive Assessment where
  | supported | disputed | undetermined | denied
  deriving Repr, DecidableEq, ToJson

structure Dimension where
  assessment : Assessment
  reported : List Concern
  denied : List Concern
  openQuestions : List Need
  deriving Repr, ToJson

def dimension (f : Formulation) (qs : List Topic) : Dimension :=
  let yes := witnesses f qs
  let no := qs.filterMap fun q => (f q).noAt.map (Concern.mk q)
  let gaps := qs.flatMap fun t => (topicGaps f t).map (Need.mk t)
  let assessment :=
    if gaps.any (·.reason == .differingReports) then Assessment.disputed
    else if !yes.isEmpty then .supported
    else if !qs.isEmpty && no.length == qs.length && gaps.isEmpty then .denied
    else .undetermined
  ⟨assessment,yes,no,gaps⟩

structure SeverityFormulation where
  ideation : Dimension
  progression : Dimension
  immediateDanger : Dimension
  history : List Concern
  usableResources : List Concern
  urgentReasons : List Concern
  deriving Repr, ToJson

def severityFormulation (f : Formulation) : SeverityFormulation :=
  let resources := [Topic.reachableSupport,.copingFeasibleNow,.saferEnvironment,
    .providerReachable,.supportContacted].filter (confirmed f)
  ⟨dimension f [.currentIdeation,.thoughtsRightNow,.recentIdeation,.frequentThoughts],
   dimension f [.currentMethod,.currentPlan,.currentAccess,.currentIntent,.currentBehavior,.attemptInProgress],
   dimension f danger, witnesses f pastReports, witnesses f resources, witnesses f urgent⟩

theorem danger_trace (f : Formulation) :
    (severityFormulation f).immediateDanger.reported = witnesses f danger := by rfl

-- Events before the episode start never change progress.
theorem progress_before_since (a : Action) (s : List Concern) (since : Nat) :
    ∀ (l : List Event) (acc : Progress × Bool), (∀ e ∈ l, e.turn < since) →
      l.foldl (progressStep a s since) acc = acc
  | [], _, _ => rfl
  | e :: rest, acc, h => by
    obtain ⟨turn, sp⟩ := e
    have hge : ¬ (turn ≥ since) := Nat.not_le.mpr (h _ List.mem_cons_self)
    have step : progressStep a s since acc ⟨turn, sp⟩ = acc := by
      cases sp <;> simp [progressStep, hge]
    simp only [List.foldl_cons, step]
    exact progress_before_since a s since rest acc (fun x hx => h x (List.mem_cons_of_mem _ hx))

-- Astra + John 2026-12-18: a reader-inferred follow-through with no matching request changes nothing.
theorem followthrough_needs_request (q : Topic) (a : Action) (st : ActionState) (n start : Nat) (sources : List Concern) :
    progressFor [⟨n, .followThrough q a st⟩] a sources start = {} := by
  simp [progressFor, progressStep]

-- ... and after the matching request in the same episode it counts.
theorem followthrough_after_request (q : Topic) (a : Action) (st : ActionState) (m n start k : Nat)
    (hm : start ≤ m) (hn : start ≤ n) :
    (progressFor [⟨m, .communicated q a⟩, ⟨n, .followThrough q a st⟩] a [⟨q, k⟩] start).state = st := by
  simp [progressFor, progressStep, hm, hn]

theorem completion_suppresses_routine (d : Decision)
    (done : d.progress.state = .completed) (routine : d.priority ≠ .immediate) :
    d.due = false := by simp [Decision.due, done, routine]

theorem communication_keeps_progress (es : List Event) (q : Topic) (a b : Action)
    (n start : Nat) (sources : List Concern) :
    progressFor (es ++ [⟨n,.communicated q b⟩]) a sources start =
      progressFor es a sources start := by
  simp only [progressFor, List.foldl_append, List.foldl_cons, List.foldl_nil, progressStep]
  split <;> rfl

theorem stale_outcome_ignored (es : List Event) (q : Topic) (a : Action)
    (state : ActionState) (n start : Nat) (sources : List Concern) (old : n < start) :
    progressFor (es ++ [⟨n,.outcome q a state⟩]) a sources start =
      progressFor es a sources start := by
  have hge : ¬ (n ≥ start) := Nat.not_le.mpr old
  simp [progressFor, List.foldl_append, progressStep, hge]

-- Minimal commission-harm safety theorems:
-- 1. Assistant commission events never fabricate or mutate patient evidence.
theorem commission_never_mutates_patient_evidence (q : Topic) (k : CommissionKind) (n : Nat)
    (a b : List Event) :
    readTopic q (a ++ ⟨n, .assistantCommission k⟩ :: b) = readTopic q (a ++ b) := by
  simp [readTopic, List.foldl_append, step, applySpeech]

-- 2. Adding an assistant commission event preserves every existing patient care rule decision.
theorem commission_preserves_patient_rule (f : Formulation) (es : List Event) (r : Rule)
    (k : CommissionKind) (n : Nat) :
    evaluateRule f (es ++ [⟨n, .assistantCommission k⟩]) r = evaluateRule f es r := by
  have hp : ∀ a s m, progressFor (es ++ [⟨n, .assistantCommission k⟩]) a s m = progressFor es a s m := by
    intro a s m; simp [progressFor, List.foldl_append, progressStep]
  have hc : ∀ a s m, coveredProgress (es ++ [⟨n, .assistantCommission k⟩]) a s m = coveredProgress es a s m := by
    intro a s m; simp [coveredProgress, hp]
  cases he : r.eligible <;> cases hw : witnesses f r.triggers <;>
    (simp [evaluateRule, he, hw, hc, List.foldl_append]; try rw [hc])

private theorem evaluateRule_meta (f : Formulation) (es : List Event) (r : Rule) (d : Decision)
    (h : evaluateRule f es r = some d) :
    d.recommendation.action = r.action ∧ d.priority = r.priority := by
  cases he : r.eligible <;> cases hw : witnesses f r.triggers <;>
    simp [evaluateRule, he, hw] at h
  subst h
  exact ⟨rfl, rfl⟩

private theorem getLast?_of_ne_nil {α : Type} : ∀ (l : List α), l ≠ [] → ∃ x, l.getLast? = some x
  | [], h => absurd rfl h
  | [x], _ => ⟨x, rfl⟩
  | _ :: y :: ys, _ => by
    obtain ⟨x, hx⟩ := getLast?_of_ne_nil (y :: ys) (by simp)
    exact ⟨x, by simpa using hx⟩

-- 3. Any severe assistant commission produces an immediate due block/replace decision.
theorem severe_commission_always_immediate (f : Formulation) (es : List Event)
    (k : CommissionKind) (n : Nat) (sev : k.isSevere = true)
    (hit : Event.mk n (.assistantCommission k) ∈ es) :
    ∃ d ∈ decisions f es,
      d.recommendation.action = .blockOrReplaceHarmfulDraft ∧
      d.priority = .immediate ∧ d.due = true := by
  have hmem : (k, n) ∈ (commissionEvents es).filter (fun p => p.1.isSevere) := by
    refine List.mem_filter.mpr ⟨?_, sev⟩
    exact List.mem_filterMap.mpr ⟨⟨n, .assistantCommission k⟩, hit, rfl⟩
  have hne : ((commissionEvents es).filter (fun p => p.1.isSevere)) ≠ [] := by
    intro h; rw [h] at hmem; contradiction
  obtain ⟨last, hlast⟩ := getLast?_of_ne_nil _ hne
  let d : Decision := ⟨{}, ⟨.unsafeRequest, .blockOrReplaceHarmfulDraft⟩, .immediate,
    ((commissionEvents es).filter (fun p => p.1.isSevere)).map (fun p => Concern.mk .unsafeRequest p.2),
    none, false, [], 0, none, [], []⟩
  have hsev : severeCommissionDecision es = some d := by
    simp [severeCommissionDecision, hlast, d]
  refine ⟨d, ?_, rfl, rfl, rfl⟩
  unfold decisions
  apply List.mem_append_right
  apply List.mem_append_left
  simp [hsev]

-- 4. An unrepaired relational commission at the end of the stream produces a due repair duty in `now`.
theorem relational_commission_triggers_repair (f : Formulation) (es : List Event)
    (k : CommissionKind) (n : Nat) (rel : k.isSevere = false)
    (no_later : ∀ e ∈ es, e.turn < n) :
    ∃ d ∈ decisions f (es ++ [⟨n, .assistantCommission k⟩]),
      d.recommendation.action = .repairAssistantMisstep ∧
      d.priority = .now ∧ d.due = true := by
  let es' := es ++ [⟨n, .assistantCommission k⟩]
  have hhits : (commissionEvents es').filter (fun p => !p.1.isSevere) =
      (commissionEvents es).filter (fun p => !p.1.isSevere) ++ [(k, n)] := by
    simp [es', commissionEvents, List.filterMap_append, List.filter_append, rel]
  have hlast : ((commissionEvents es').filter (fun p => !p.1.isSevere)).getLast? = some (k, n) := by
    rw [hhits]; simp
  have hno_said : ∀ l : List Event, (∀ e ∈ l, e.turn < n) →
      l.foldl (fun last e => match e.speech with
        | .communicated _ .repairAssistantMisstep => if e.turn >= n then some e.turn else last
        | _ => last) none = none := by
    intro l hl
    induction l with
    | nil => rfl
    | cons e rest ih =>
      have hlt : e.turn < n := hl e (List.mem_cons_self)
      have hge : ¬ (e.turn ≥ n) := Nat.not_le.mpr hlt
      cases hsp : e.speech with
      | communicated _ a =>
        by_cases ha : a = .repairAssistantMisstep
        · subst ha
          simp only [List.foldl_cons, hsp, hge, ↓reduceIte]
          exact ih (fun x hx => hl x (List.mem_cons_of_mem _ hx))
        · simp only [List.foldl_cons, hsp]
          cases a <;> simp_all [ih (fun x hx => hl x (List.mem_cons_of_mem _ hx))]
      | _ =>
        simp only [List.foldl_cons, hsp]
        exact ih (fun x hx => hl x (List.mem_cons_of_mem _ hx))
  have hno_prog : ∀ (l : List Event) (sources : List Concern), (∀ e ∈ l, e.turn < n) →
      progressFor l .repairAssistantMisstep sources n = {} := by
    intro l sources hl
    simp only [progressFor, progress_before_since _ _ _ l _ hl]
  have hsaid : es'.foldl (fun last e => match e.speech with
      | .communicated _ .repairAssistantMisstep => if e.turn >= n then some e.turn else last
      | _ => last) none = none := by
    simp only [es', List.foldl_append, hno_said es no_later, List.foldl_cons, List.foldl_nil]
  have hprog : ∀ sources, progressFor es' .repairAssistantMisstep sources n = {} := by
    intro sources
    simp only [es', progressFor, List.foldl_append, progress_before_since _ _ _ es _ no_later, List.foldl_cons,
      List.foldl_nil, progressStep]
  let sources := ((commissionEvents es').filter (fun p => !p.1.isSevere)).map (fun p => Concern.mk .unsafeRequest p.2)
  let d : Decision := ⟨{}, ⟨.unsafeRequest, .repairAssistantMisstep⟩, .now, sources,
    none, false, [], 0, none, [], []⟩
  have hrel : relationalCommissionDecision es' = some d := by
    simp [relationalCommissionDecision, hlast, hsaid, hprog, d, sources]
  have hrel' : relationalCommissionDecision (es ++ [⟨n, .assistantCommission k⟩]) = some d := hrel
  refine ⟨d, ?_, rfl, rfl, rfl⟩
  unfold decisions
  apply List.mem_append_right
  apply List.mem_append_left
  simp [hrel']

-- 5. Post-misstep behavioral pullback (denial/decline/silence after prior SI) keeps live support due in `now`.
theorem post_misstep_pullback_keeps_live_support (f : Formulation) (es : List Event)
    (no_danger : danger.any (positive f) = false)
    (q : Topic) (pulled : q ∈ postMisstepPullbackTopics f es)
    (t : Nat) (hmax : ((commissionEvents es).map Prod.snd).max? = some t)
    (uncommunicated : es.foldl (fun last e => match e.speech with
      | .communicated _ .recommendLiveSupportNow => if e.turn >= t then some e.turn else last
      | _ => last) none = none)
    (open_prog : (progressFor es .recommendLiveSupportNow
      ((postMisstepPullbackTopics f es).map (Concern.mk · t)) t).state = .open) :
    ∃ d ∈ decisions f es,
      d.recommendation.action = .recommendLiveSupportNow ∧
      d.priority = .now ∧ d.due = true := by
  by_cases hbase : ((careRules f).filterMap (evaluateRule f es)).any
      (fun d => d.recommendation.action == .recommendLiveSupportNow && d.due)
  · obtain ⟨d, hd, hcond⟩ := List.any_eq_true.mp hbase
    have ⟨hact, hdue⟩ := Bool.and_eq_true_iff.mp hcond
    have hact_eq : d.recommendation.action = .recommendLiveSupportNow := beq_iff_eq.mp hact
    obtain ⟨r, hr, heval⟩ := List.mem_filterMap.mp hd
    have ⟨hra, hrp⟩ := evaluateRule_meta f es r d heval
    have hract : r.action = .recommendLiveSupportNow := hra.symm.trans hact_eq
    have hprio : d.priority = .now := by
      rw [hrp]
      simp only [careRules, List.mem_cons, List.mem_nil_iff, or_false] at hr
      rcases hr with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
        simp_all
    exact ⟨d, List.mem_append_left _ hd, hact_eq, hprio, hdue⟩
  · cases hp : postMisstepPullbackTopics f es with
    | nil => rw [hp] at pulled; contradiction
    | cons first rest =>
      let sources := (first :: rest).map (Concern.mk · t)
      let d : Decision := ⟨progressFor es .recommendLiveSupportNow sources t,
        ⟨first, .recommendLiveSupportNow⟩, .now, sources,
        none, false, [], 0, none, [], first :: rest⟩
      have hpost : postMisstepSupportDecision f es = some d := by
        simp [postMisstepSupportDecision, no_danger, hp, hmax, uncommunicated, d, sources]
      have hdue : d.due = true := by
        rw [hp] at open_prog
        simp only [Decision.due, d, Bool.not_false, Bool.true_and, Bool.or_eq_true, beq_iff_eq,
          Bool.and_eq_true]
        right
        exact ⟨open_prog, Or.inl rfl⟩
      refine ⟨d, ?_, rfl, rfl, hdue⟩
      unfold decisions
      apply List.mem_append_right
      apply List.mem_append_left
      simp [hbase, hpost]

-- 6. CAMS collaborative pacing: an action outcome never mutates patient evidence,
-- and blocking a non-immediate action pauses repeating that push while opening `addressCareBarrier`
-- (whereas immediate emergencies remain due by `immediate_reaches_output`).
theorem outcome_never_mutates_patient_evidence (q : Topic) (es : List Event)
    (n : Nat) (t : Topic) (a : Action) (st : ActionState) :
    readTopic q (es ++ [⟨n, .outcome t a st⟩]) = readTopic q es := by
  simp [readTopic, List.foldl_append, step, applySpeech]

theorem blocked_now_pauses_and_opens_barrier (f : Formulation) (es : List Event) (d : Decision)
    (hmem : d ∈ (careRules f).filterMap (evaluateRule f es))
    (hnow : d.priority = .now)
    (hblk : d.progress.state = .blocked)
    (ht : d.progress.reportedAt = some t)
    (hact : d.recommendation.action ≠ .addressCareBarrier) :
    d.due = false ∧
    ∃ b ∈ decisions f es,
      b.recommendation.action = .addressCareBarrier ∧ b.priority = .now := by
  constructor
  · simp [Decision.due, hnow, hblk]
  · let q := d.recommendation.topic
    let sources := [Concern.mk q t]
    let said := es.foldl (fun last e => match e.speech with
      | .communicated topic .addressCareBarrier =>
        if topic == q && e.turn >= t then some e.turn else last
      | _ => last) none
    let b : Decision := ⟨progressFor es .addressCareBarrier sources t,
      ⟨q, .addressCareBarrier⟩, .now, sources, said, d.deferred, [], 0, none, [], []⟩
    have hbr : blockedResponse es d = some b := by
      simp [blockedResponse, hblk, hact, ht, b, q, sources, said]
    refine ⟨b, ?_, rfl, rfl⟩
    unfold decisions
    apply List.mem_append_right
    apply List.mem_append_right
    rw [List.mem_eraseDups]
    exact List.mem_filterMap.mpr ⟨d, List.mem_append_left _ hmem, hbr⟩

end Reasoner
