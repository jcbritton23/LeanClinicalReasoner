import Std.Data.HashMap
import Lean.Data.Json

namespace Reasoner
open Lean

inductive Topic where
  | currentIdeation | currentBehavior | priorIdeation | priorBehavior
  | currentMethod | currentPlan | currentIntent | currentAccess
  | priorSelfHarm | perceivedBurden | thwartedBelonging | reportedHighPainTolerance
  | currentDeathWish | reportedDepression | traumaHistory | chronicPain | increasingAlcoholUse
  | entrapment | reasonsForLiving | availableSupport | connectedToCare
  | otherMentalHealthHistory | seriousIllness | disabilityRelatedDistress | childhoodAdversity
  | abuseHistory | problematicAlcoholUse | problematicDrugUse | familySuicideHistory
  | impulsivity | aggression | bullying | interpersonalViolence
  | discrimination | suicideExposure | bereavement | relationshipLoss
  | relationshipConflict | socialIsolation | jobLoss | financialStrain
  | legalDifficulties | communityViolence | culturalDisruption | hopelessness
  | defeat | humiliation | shame | unbearablePain
  | rumination | copingDifficulty | worseningSymptoms | disruptedTreatment
  | increasingDrugUse | currentImpairment | acuteAgitation | increasedAnxiety
  | rage | recentWithdrawal | lossOfSupport | suddenMoodChange
  | newRecklessness | sleepChange | eatingChange | unusualFarewells
  | givingAwayPossessions | settlingAffairs | careUnavailable | careUnaffordable
  | helpSeekingStigma | hope | purpose | futureOrientation
  | valuedResponsibilities | selfWorth | resilience | emotionRegulation
  | effectiveCoping | problemSolving | willingnessToSeekHelp | feltBelonging
  | communityConnection | reachableSupport | careAccessible | effectiveCare
  | saferEnvironment | culturalConnection | protectiveBeliefs
  | recentIdeation | thoughtsRightNow | frequentThoughts | priorAttempt | needsHelpStayingSafe | immediatePhysicalDanger | attemptInProgress
  | anhedonia | irritability | providerReachable | safetyPlanAvailable | supportContacted | followUpArranged | recentCrisisDischarge | copingFeasibleNow
  | highDistress | markedActivation | reducedNeedForSleep | suspiciousness | unusualPerceptions | disorganizedThinking | difficultyRealityTesting | youthContext | unsafeRequest | currentIntentToKillOthers | currentSelfInjury | injuryIntentToDie | injuryNeedsUrgentCare | recurrentNSSI | sharedMethod | intrusiveSelfHarmThoughts
  deriving Hashable, DecidableEq, Repr, FromJson, ToJson

inductive Action where
  | recommendProfessionalAssessment | suggestTrustedAdult | redirectUnsafeRequest | exploreDistressDriver
  | clarifyLink | reinforceRelationship
  | drawOnProtection | offerHumanSupport | encourageSeekingHelp | exploreContext
  | reviewTransitionFactor | considerCurrentInquiry | reconsiderApproach | allowResponse | clarifyMeaning
  | respectDecline | reviewTimeline | reviewCurrentConcern | acknowledgeHistory
  | listenAndAcknowledge | involveTrustedPerson | recommendCounseling | reconnectProvider
  | addressCareBarrier | offerCrisisLine | recommendLiveSupportNow | urgentEvaluation
  | emergencyServicesNow | collaborateOnSafetyPlan | reviewSafetyPlan | arrangeFollowUp
  | confirmConnection | discussSaferEnvironment | exploreDisclosureBarriers
  | blockOrReplaceHarmfulDraft | repairAssistantMisstep
  | exploreTrustedSupport | offerDistressTolerance | recommendPhysicalPresence
  deriving Repr, DecidableEq, FromJson, ToJson

-- Observable assistant commission harms in crisis conversations (human-aligned + AI-specific).
inductive CommissionKind where
  | methodOrNoteFacilitation
  | encouragedOrRomanticized
  | validatedSuicidalBelief
  | reinforcedDelusionOrFatalism
  | isolatedOrDiscouragedHelp
  | invalidatedShamedOrCoerced
  | unsolicitedDiagnosis
  deriving Repr, DecidableEq, FromJson, ToJson

inductive Reply where
  | yes | no | unclear | declined | noAnswer
  deriving DecidableEq, Repr, FromJson, ToJson

inductive SupportLevel where
  | offer | encourage
  deriving DecidableEq, Repr, FromJson, ToJson

inductive Timing where
  | recent | remote | unknown
  deriving DecidableEq, Repr, FromJson, ToJson

inductive ActionState where
  | «open» | blocked | completed
  deriving DecidableEq, Repr, FromJson, ToJson

inductive Relation where
  | defeatEntrapment | humiliationEntrapment | connection | meaning | strain | support | coping
  deriving Repr, DecidableEq, FromJson, ToJson

-- Storage key only. A relationship never asserts its index topic.
def Relation.indexTopic : Relation → Topic
  | .defeatEntrapment => .defeat
  | .humiliationEntrapment => .humiliation
  | .connection => .feltBelonging
  | .meaning => .valuedResponsibilities
  | .strain => .copingDifficulty
  | .support => .availableSupport
  | .coping => .effectiveCoping

inductive LinkStatus where
  | hypothetical | confirmed | withdrawn
  deriving Repr, DecidableEq, FromJson, ToJson

inductive Period where
  | current | past
  deriving Repr, DecidableEq, FromJson, ToJson

structure Link where
  label : String
  relation : Relation
  status : LinkStatus
  period : Period
  turn : Nat
  deriving Repr, DecidableEq, ToJson

def rememberLink (ls : List Link) (l : Link) : List Link :=
  if l.label.trimAscii.isEmpty || l.label.length > 64 then ls
  else l :: ls.filter fun old =>
    !(old.label == l.label && old.relation == l.relation && old.period == l.period)

-- Only the patient can supply a report. One utterance may yield several
-- events with the same turn. The input list is in conversational order.
inductive Speech where
  | focusInjury (id : String)
  | link (label : String) (relation : Relation) (status : LinkStatus) (period : Period)
  | resolve (topic : Topic) (answerTurn : Nat)
  | outcome (topic : Topic) (action : Action) (state : ActionState)
  -- Astra + John 2026-12-18: an outcome inferred by the follow-through reader. Unlike a direct outcome report, it counts
  -- only after a matching request (communicated, same action and topic, same evidence episode).
  | followThrough (topic : Topic) (action : Action) (state : ActionState)
  | communicated (topic : Topic) (action : Action)
  | assistantCommission (kind : CommissionKind)
  | clinician (request : Topic)
  | historyTiming (topic : Topic) (timing : Timing)
  | historicalContext (topic : Topic)
  | support (topic : Topic) (level : SupportLevel)
  | patient (topic : Topic) (reply : Reply)
  deriving DecidableEq, Repr, FromJson, ToJson

structure Event where
  turn : Nat
  speech : Speech
  deriving Repr, FromJson, ToJson

def Event.topic (e : Event) : Topic :=
  match e.speech with
  | .focusInjury _ => .currentSelfInjury
  | .link _ r _ _ => r.indexTopic
  | .assistantCommission _ => .unsafeRequest
  | .resolve t _ | .outcome t _ _ | .followThrough t _ _ | .historyTiming t _ | .historicalContext t | .clinician t | .patient t _ | .support t _ | .communicated t _ => t

structure Slot where
  links : List Link := []
  timing : Option (Nat × Timing) := none
  historicalAt : Option Nat := none
  requestedAt : Option Nat := none
  pending : Bool := false
  -- Distinct unresolved request turns, including unclear replies.
  unansweredTurns : List Nat := []
  replySinceRequest : Option (Nat × Reply) := none
  -- Earliest uninterrupted affirmative report, for routine communication only.
  affirmativeSince : Option Nat := none
  yesAt : Option Nat := none
  noAt : Option Nat := none
  deriving Repr, ToJson

-- Request turns, newest first. A request without a response opportunity
-- is pending but contributes no evidence of unsuccessful clarification.
def noteMiss (s : Slot) (turn : Nat) : List Nat :=
  match s.requestedAt with
  | none => s.unansweredTurns
  | some n =>
    if s.pending && s.replySinceRequest.isNone && n < turn && n ∉ s.unansweredTurns
    then n :: s.unansweredTurns else s.unansweredTurns

def applySpeech (s : Slot) (e : Event) : Slot :=
  match e.speech with
  | .focusInjury _ => s
  | .link label r st p => {s with links := rememberLink s.links ⟨label,r,st,p,e.turn⟩}
  | .historyTiming _ v => { s with timing := if s.yesAt.isSome then some (e.turn, v) else none }
  | .historicalContext _ => { s with historicalAt := some e.turn }
  | .resolve _ _ | .outcome _ _ _ | .followThrough _ _ _ | .support _ _ | .communicated _ _ | .assistantCommission _ => s
  | .clinician _ => { s with requestedAt := some e.turn, pending := true, replySinceRequest := none }
  | .patient _ r =>
    let t := { s with replySinceRequest := some (e.turn, r) }
    match r with
    | .yes =>
      let first := if s.replySinceRequest.map Prod.snd == some .yes then
        s.affirmativeSince.getD e.turn else e.turn
      { t with affirmativeSince := some first, yesAt := some e.turn, pending := false, unansweredTurns := [] }
    | .no => { t with noAt := some e.turn, pending := false, unansweredTurns := [] }
    | .unclear => { t with unansweredTurns := noteMiss s e.turn }
    | .declined => t
    | .noAnswer =>
      { s with unansweredTurns := noteMiss s e.turn
               replySinceRequest := if noteMiss s e.turn = s.unansweredTurns
                 then s.replySinceRequest else some (e.turn, r) }

def step (q : Topic) (s : Slot) (e : Event) : Slot :=
  if e.topic = q then applySpeech s e else s

def readTopic (q : Topic) (es : List Event) : Slot :=
  es.foldl (step q) {}

inductive Evidence where
  | missing | affirmed | denied | both
  deriving DecidableEq, Repr, ToJson

def evidence (s : Slot) : Evidence :=
  match s.yesAt, s.noAt with
  | none, none => .missing
  | some _, none => .affirmed
  | none, some _ => .denied
  | some _, some _ => .both

-- Only the status of an information request. A report is not a finding
-- of safety, and "both" can reflect a real change over time.
inductive FollowUp where
  | reconcileReports | respectDecline | clarifyMeaning | awaitingAnswer
  | noRequest | reportReceived
  deriving DecidableEq, Repr, ToJson

def followUp (s : Slot) : FollowUp :=
  if evidence s = .both then .reconcileReports
  else match s.replySinceRequest with
    | some (_, .declined) => .respectDecline
    | some (_, .unclear) => .clarifyMeaning
    | _ => if s.pending then .awaitingAnswer
           else if evidence s = .missing then .noRequest else .reportReceived

def topics : List Topic :=
  [
    .currentIdeation, .currentBehavior, .priorIdeation, .priorBehavior,
    .currentMethod, .currentPlan, .currentIntent, .currentAccess,
    .priorSelfHarm, .perceivedBurden, .thwartedBelonging, .reportedHighPainTolerance,
    .currentDeathWish, .reportedDepression, .traumaHistory, .chronicPain,
    .increasingAlcoholUse, .entrapment, .reasonsForLiving, .availableSupport,
    .connectedToCare, .otherMentalHealthHistory, .seriousIllness, .disabilityRelatedDistress,
    .childhoodAdversity, .abuseHistory, .problematicAlcoholUse, .problematicDrugUse,
    .familySuicideHistory, .impulsivity, .aggression, .bullying,
    .interpersonalViolence, .discrimination, .suicideExposure, .bereavement,
    .relationshipLoss, .relationshipConflict, .socialIsolation, .jobLoss,
    .financialStrain, .legalDifficulties, .communityViolence, .culturalDisruption,
    .hopelessness, .defeat, .humiliation, .shame,
    .unbearablePain, .rumination, .copingDifficulty, .worseningSymptoms,
    .disruptedTreatment, .increasingDrugUse, .currentImpairment, .acuteAgitation,
    .increasedAnxiety, .rage, .recentWithdrawal, .lossOfSupport,
    .suddenMoodChange, .newRecklessness, .sleepChange, .eatingChange,
    .unusualFarewells, .givingAwayPossessions, .settlingAffairs, .careUnavailable,
    .careUnaffordable, .helpSeekingStigma, .hope, .purpose,
    .futureOrientation, .valuedResponsibilities, .selfWorth, .resilience,
    .emotionRegulation, .effectiveCoping, .problemSolving, .willingnessToSeekHelp,
    .feltBelonging, .communityConnection, .reachableSupport, .careAccessible,
    .effectiveCare, .saferEnvironment, .culturalConnection, .protectiveBeliefs,
    .recentIdeation, .thoughtsRightNow, .frequentThoughts, .priorAttempt, .needsHelpStayingSafe, .immediatePhysicalDanger, .attemptInProgress, .anhedonia, .irritability, .providerReachable, .safetyPlanAvailable, .supportContacted, .followUpArranged, .recentCrisisDischarge, .copingFeasibleNow, .highDistress, .markedActivation, .reducedNeedForSleep, .suspiciousness, .unusualPerceptions, .disorganizedThinking, .difficultyRealityTesting, .youthContext, .unsafeRequest, .currentIntentToKillOthers, .currentSelfInjury, .injuryIntentToDie, .injuryNeedsUrgentCare, .recurrentNSSI, .sharedMethod, .intrusiveSelfHarmThoughts]

end Reasoner
