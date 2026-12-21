import Reasoner.Pathway
namespace Reasoner
open Lean

-- Experimental information policy for fictional transcripts. No risk estimate.


structure Concern where
  topic : Topic
  turn : Nat
  deriving Repr, DecidableEq, ToJson

def isCurrent : Topic → Bool
  | .recentIdeation | .priorAttempt | .recentCrisisDischarge | .priorIdeation | .priorBehavior | .priorSelfHarm | .recurrentNSSI | .traumaHistory => false
  | _ => true

-- A positive report survives disagreement for review. It is never a
-- prediction of action or a substitute for a report on another topic.
def positive (f : Formulation) (q : Topic) := (f q).yesAt.isSome

def isVolitionalFactor : Topic → Bool
  | .impulsivity | .suicideExposure | .priorAttempt | .priorBehavior | .priorSelfHarm | .currentSelfInjury | .recurrentNSSI | .currentPlan | .currentAccess | .reportedHighPainTolerance => true
  | _ => false

def transitionReview (f : Formulation) (q : Topic) : Bool :=
  positive f .currentIdeation && isVolitionalFactor q && positive f q

inductive FactorRole where
  | background | circumstance | distress | change | barrier | protection | other
  deriving DecidableEq, Repr, ToJson

def role : Topic → FactorRole
  | .otherMentalHealthHistory | .seriousIllness | .disabilityRelatedDistress | .childhoodAdversity => .background
  | .abuseHistory | .problematicAlcoholUse | .problematicDrugUse | .familySuicideHistory => .background
  | .impulsivity | .aggression | .reportedDepression | .traumaHistory | .anhedonia | .irritability => .background
  | .chronicPain => .background
  | .bullying | .interpersonalViolence | .discrimination | .suicideExposure => .circumstance
  | .bereavement | .relationshipLoss | .relationshipConflict | .socialIsolation => .circumstance
  | .jobLoss | .financialStrain | .legalDifficulties | .communityViolence => .circumstance
  | .culturalDisruption => .circumstance
  | .hopelessness | .defeat | .humiliation | .shame => .distress
  | .unbearablePain | .rumination | .copingDifficulty | .perceivedBurden => .distress
  | .thwartedBelonging | .entrapment => .distress
  | .worseningSymptoms | .disruptedTreatment | .increasingDrugUse | .currentImpairment => .change
  | .acuteAgitation | .increasedAnxiety | .rage | .recentWithdrawal => .change
  | .lossOfSupport | .suddenMoodChange | .newRecklessness | .sleepChange => .change
  | .eatingChange | .unusualFarewells | .givingAwayPossessions | .settlingAffairs => .change
  | .increasingAlcoholUse => .change
  | .careUnavailable | .careUnaffordable | .helpSeekingStigma => .barrier
  | .hope | .purpose | .futureOrientation | .valuedResponsibilities => .protection
  | .selfWorth | .resilience | .emotionRegulation | .effectiveCoping => .protection
  | .problemSolving | .willingnessToSeekHelp | .feltBelonging | .communityConnection => .protection
  | .reachableSupport | .careAccessible | .effectiveCare | .saferEnvironment => .protection
  | .culturalConnection | .protectiveBeliefs | .reasonsForLiving | .availableSupport => .protection
  | .connectedToCare => .protection
  | _ => .other

def protective (q : Topic) := role q == .protection

def contextual (q : Topic) : Bool :=
  match role q with
  | .other | .protection => false
  | _ => true

-- Legacy offer-of-support policy only. Independent of inquiry weight.
def vulnerability (f : Formulation) :=
  positive f .reportedDepression || positive f .traumaHistory || positive f .chronicPain

def distress (f : Formulation) :=
  positive f .perceivedBurden || positive f .thwartedBelonging || positive f .entrapment

def contextualSource (f : Formulation) : Option Topic :=
  if positive f .increasingAlcoholUse && (vulnerability f || distress f) then
    some .increasingAlcoholUse
  else if vulnerability f && distress f then
    if positive f .entrapment then some .entrapment
    else if positive f .perceivedBurden then some .perceivedBurden
    else some .thwartedBelonging
  else none

-- Context alone is not a suicide-specific concern.
def careRecord : Topic → Bool
  | .providerReachable | .safetyPlanAvailable | .supportContacted | .followUpArranged
  | .recentCrisisDischarge | .copingFeasibleNow => true
  | .highDistress | .markedActivation | .reducedNeedForSleep | .suspiciousness | .unusualPerceptions | .disorganizedThinking | .difficultyRealityTesting | .youthContext | .unsafeRequest | .currentIntentToKillOthers => true
  | _ => false

def includeConcern (f : Formulation) (q : Topic) : Bool :=
  if contextual q || protective q || careRecord q then false
  else if q == .reportedHighPainTolerance then transitionReview f q
  else true

def concerns (f : Formulation) : List Concern :=
  topics.filterMap fun q =>
    if includeConcern f q then (f q).yesAt.map (fun n => ⟨q,n⟩) else none

-- One source for a support suggestion even if several reports contribute.
def directSource (f : Formulation) : Option Topic :=
  [Topic.attemptInProgress, .immediatePhysicalDanger, .needsHelpStayingSafe, .thoughtsRightNow,
   .recentIdeation, .frequentThoughts, .currentBehavior, .currentIntent, .currentIdeation, .currentPlan,
   .currentMethod, .currentDeathWish, .currentSelfInjury, .intrusiveSelfHarmThoughts, .priorAttempt, .priorBehavior, .priorSelfHarm, .priorIdeation, .recurrentNSSI].find? (positive f)

def pastReports : List Topic := [.priorAttempt, .priorBehavior, .priorSelfHarm, .priorIdeation, .recurrentNSSI]

def activeSource (f : Formulation) := (directSource f).filter fun q => !pastReports.contains q

def supportSource (f : Formulation) := activeSource f <|> contextualSource f

-- Candidate information dependencies for simulation. No blanket checklist.
def danger : List Topic := [.attemptInProgress, .immediatePhysicalDanger]
def urgent : List Topic := danger ++ [.needsHelpStayingSafe, .thoughtsRightNow,
  .currentIntent, .currentBehavior]
def current : List Topic := urgent ++ [.currentIdeation, .currentPlan,
  .currentMethod, .currentDeathWish, .recentIdeation, .frequentThoughts]

def planningTopics : List Topic := [.needsHelpStayingSafe, .reachableSupport, .copingFeasibleNow]

def planningContext (f : Formulation) :=
  (current ++ [Topic.recentCrisisDischarge]).any (positive f)

def socialChange (f : Formulation) : Bool :=
  confirmed f .socialIsolation || confirmed f .recentWithdrawal ||
  confirmed f .lossOfSupport || confirmed f .thwartedBelonging

-- Experimental weights for the information need about current SI.
structure Weights where
  historical : Nat := 1
  possibleCurrent : Nat := 1
  changeBonus : Nat := 1
  ambiguousDisclosure : Nat := 2
  directReport : Nat := 2
  recentBonus : Nat := 1
  deriving Repr, ToJson

structure Contribution where
  topic : Topic
  turn : Nat
  kind : String
  units : Nat
  deriving Repr, DecidableEq, ToJson

def factorContribution (w : Weights) (f : Formulation) (q : Topic) : Option Contribution :=
  if contextual q then
    if evidence (f q) == .affirmed then
      (f q).yesAt.map fun n =>
        let bonus := if role q == .change then w.changeBonus else 0
        ⟨q,n,if role q == .change then "factorAndChange" else "factor",
          w.historical + w.possibleCurrent + bonus⟩
    else (f q).historicalAt.map fun n => ⟨q,n,"historicalContext",w.historical⟩
  else none

-- One recency modifier across overlapping descriptions of the same history.
def recentEntry (w : Weights) (f : Formulation) : Option Contribution :=
  (pastReports.filterMap fun q =>
    match (f q).timing with
    | some (n, .recent) =>
      if evidence (f q) == .affirmed then some (Contribution.mk q n "recentHistory" w.recentBonus)
      else none
    | _ => none).head?

def contributions (w : Weights) (f : Formulation) : List Contribution :=
  let factors := topics.filterMap (factorContribution w f)
  let direct := (directSource f).bind fun q =>
    (f q).yesAt.map fun n => Contribution.mk q n "directReport" w.directReport
  let ambiguity := match (f .currentIdeation).replySinceRequest with
    | some (n,.unclear) => [Contribution.mk .currentIdeation n "unclear" w.ambiguousDisclosure]
    | _ => []
  factors ++ direct.toList ++ ambiguity ++ (recentEntry w f).toList

def totalWeight (entries : List Contribution) := (entries.map (·.units)).sum

-- A local simulation threshold: two ordinary current factors and a change.
-- Historic-only items and unresolved or duplicated reports cannot supply it.
def currentFactors (f : Formulation) : List Contribution :=
  topics.filterMap fun q =>
    if confirmed f q then factorContribution {} f q else none

def warningInquiry (f : Formulation) : Bool :=
  let xs := currentFactors f
  xs.any (fun x => role x.topic == .change) && totalWeight xs >= 7

-- Specific warning signs. Each needs a current affirmed report.
def specificWarnings : List Topic := [.unusualFarewells, .givingAwayPossessions, .settlingAffairs]

-- Decided with John 2026-12-18: giving things away or settling affairs on its own calls for a check on distress
-- (Care: exploreDistressDriver), one level below asking about suicide. It opens the direct question only together
-- with a second warning sign. An unusual farewell still opens the question on its own (2026-12-17).
def preparationWarnings : List Topic := [.givingAwayPossessions, .settlingAffairs]
def addedWarnings : List Topic :=
  [.unusualFarewells, .hopelessness, .perceivedBurden, .entrapment, .recentWithdrawal, .suddenMoodChange]

def reportedNow (f : Formulation) (q : Topic) : Bool := evidence (f q) == .affirmed

def preparationWithSecondSign (f : Formulation) : Bool :=
  preparationWarnings.any (reportedNow f) && ((preparationWarnings ++ addedWarnings).filter (reportedNow f)).length >= 2

def screenSignal (f : Formulation) : Bool :=
  reportedNow f .unusualFarewells || preparationWithSecondSign f ||
  -- Decided with John 2026-12-18: exposure to a suicide together with the person's own distress, rumination or
  -- hopelessness opens a direct question about their own thoughts.
  (reportedNow f .suicideExposure && [Topic.highDistress, .rumination, .hopelessness].any (reportedNow f)) ||
  (reportedNow f .perceivedBurden && reportedNow f .entrapment) ||
  (reportedNow f .hopelessness && (reportedNow f .perceivedBurden || reportedNow f .entrapment))

-- A passive wish to be dead with no report yet about active thoughts, intent, plan or behavior.
def passiveOnly (f : Formulation) : Bool :=
  positive f .currentDeathWish &&
  ![Topic.currentIdeation, .thoughtsRightNow, .recentIdeation, .frequentThoughts, .currentPlan,
    .currentMethod, .currentIntent, .currentBehavior, .attemptInProgress, .needsHelpStayingSafe,
    .immediatePhysicalDanger].any (positive f)

-- A specific warning sign is not erased by a denial of suicidal thoughts: the conflict calls for a safety check.
def warningDespiteDenial (f : Formulation) : Bool :=
  specificWarnings.any (reportedNow f) && evidence (f .currentIdeation) == .denied

-- Active suicidal thoughts at any recent time scale, for the graded inquiry (intent, then plan, then safety).
def activeThoughts (f : Formulation) : Bool :=
  [Topic.currentIdeation, .thoughtsRightNow, .recentIdeation, .frequentThoughts].any (positive f)

-- Everything that can open a direct question about current suicidal thoughts. New triggers are added here only,
-- so the guarantee below keeps one hypothesis.
def inquiryTrigger (f : Formulation) : Bool :=
  (directSource f).isSome || motivational f || warningInquiry f || screenSignal f

def experienceTopics : List Topic :=
  [.markedActivation,.reducedNeedForSleep,.suspiciousness,.unusualPerceptions,
   .disorganizedThinking,.difficultyRealityTesting]

def checkFunction (f : Formulation) : Bool :=
  experienceTopics.any (confirmed f) || confirmed f .highDistress || confirmed f .unbearablePain

def relevant (f : Formulation) : Topic → Bool
  | .currentIdeation => inquiryTrigger f && !positive f .thoughtsRightNow
  | .currentBehavior => (activeSource f).isSome
  | .thoughtsRightNow => positive f .recentIdeation || positive f .currentIdeation || positive f .frequentThoughts || positive f .currentPlan
  | .injuryNeedsUrgentCare | .injuryIntentToDie => positive f .currentSelfInjury
  | .sharedMethod => positive f .currentSelfInjury && positive f .currentMethod
  | .currentImpairment => checkFunction f
  | .highDistress => experienceTopics.any (confirmed f) && !confirmed f .unbearablePain
  | .needsHelpStayingSafe => planningContext f || positive f .currentSelfInjury || warningDespiteDenial f
  | .copingFeasibleNow => planningContext f || motivational f || confirmed f .highDistress || positive f .currentSelfInjury
  | .reachableSupport => (planningContext f || (motivational f && socialChange f)) && !(evidence (f .supportContacted) == .affirmed &&
      !(f .supportContacted).pending && (f .supportContacted).replySinceRequest.map Prod.snd == some .yes)
  | .currentIntent => positive f .thoughtsRightNow || positive f .currentIdeation || positive f .currentBehavior ||
      positive f .currentMethod || positive f .currentPlan || positive f .recentIdeation || positive f .frequentThoughts
  | .currentPlan => positive f .currentMethod || positive f .currentIntent || activeThoughts f
  | .currentAccess => positive f .currentPlan
  | _ => false

inductive Gap where
  | currentStatus | unanswered | meaning | declined | differingReports
  deriving Repr, DecidableEq, ToJson

structure Need where
  topic : Topic
  reason : Gap
  deriving Repr, DecidableEq, ToJson

structure Recommendation where
  topic : Topic
  action : Action
  deriving Repr, DecidableEq, ToJson

-- Preserve simultaneous reasons. A gap can remain visible even if a
-- direct inquiry would be inappropriate at this point in the exchange.
def gaps (active : Bool) (q : Topic) (s : Slot) (linked : Bool := false) : List Gap :=
  (if evidence s = .both ∨ linked = true then [.differingReports] else []) ++
  (if s.pending then [.unanswered] else []) ++
  (match s.replySinceRequest with
   | some (_, .declined) => [.declined]
   | some (_, .unclear) => [.meaning]
   | _ => []) ++
  (if active && isCurrent q && evidence s == .missing then [.currentStatus] else [])

-- Information state precedes the choice of a response.
inductive InformationStatus where
  | unremarkable | contextual | missing | answered | pending | declined | ambiguous | conflicting
  deriving DecidableEq, Repr, ToJson

def primaryGap (gs : List Gap) : InformationStatus :=
  if .declined ∈ gs then .declined
  else if .differingReports ∈ gs then .conflicting
  else if .meaning ∈ gs then .ambiguous
  else if .unanswered ∈ gs then .pending
  else if .currentStatus ∈ gs then .missing
  else .unremarkable

def response : InformationStatus → Option Action
  | .declined => some .respectDecline
  | .conflicting => some .reviewTimeline
  | .ambiguous => some .clarifyMeaning
  | .pending => some .allowResponse
  | .missing => some .considerCurrentInquiry
  | _ => none

def topicGaps (f : Formulation) (q : Topic) :=
  gaps (relevant f q) q (f q) (linkedTension f q)

def reviewKind (f : Formulation) (q : Topic) : Action :=
  if transitionReview f q then .reviewTransitionFactor
  else if protective q then .drawOnProtection
  else if contextual q then .exploreContext
  else if isCurrent q then .reviewCurrentConcern else .acknowledgeHistory

def usable (f : Formulation) (q : Topic) : Bool :=
  if protective q then evidence (f q) == .affirmed && !(f q).pending &&
    (f q).replySinceRequest.map Prod.snd == some .yes && (supportSource f).isSome
  else !careRecord q && (q != .reportedHighPainTolerance || transitionReview f q)

def review (f : Formulation) (q : Topic) : List Action :=
  (if positive f q && usable f q then [reviewKind f q] else []) ++
  (if supportSource f = some q then [.offerHumanSupport] else [])

structure InquiryPressure where
  topic : Topic
  weight : Nat
  unresolvedWeight : Nat
  reasons : List Contribution
  status : InformationStatus
  deriving Repr, DecidableEq, ToJson

def assessNeed (f : Formulation) (q : Topic) (entries : List Contribution) : InquiryPressure :=
  let status := match primaryGap (topicGaps f q) with
    | .unremarkable =>
      if evidence (f q) != .missing then .answered
      else if entries.isEmpty then .unremarkable else .contextual
    | other => other
  let weight := totalWeight entries
  ⟨q, weight, if status == .answered then 0 else weight, entries, status⟩

def inquiryPressure (f : Formulation) (w : Weights := {}) :=
  assessNeed f .currentIdeation (contributions w f)

-- A single contribution per topic. The same plan cannot count as both
-- a direct source and an interacting factor for this information need.
def intentEntries (f : Formulation) (w : Weights := {}) : List Contribution :=
  topics.filterMap fun q =>
    let direct := [Topic.currentIdeation, .thoughtsRightNow, .currentBehavior, .currentMethod, .currentPlan].contains q
    -- One self-injury contribution even when broad history and recurrence overlap.
    let shadowed := (q == .priorSelfHarm && (positive f .recurrentNSSI || positive f .currentSelfInjury)) ||
      (q == .recurrentNSSI && positive f .currentSelfInjury)
    if direct || (transitionReview f q && !shadowed) then
      (f q).yesAt.map fun n => Contribution.mk q n
        (if direct then "directReport" else "transitionContext")
        (if direct then w.directReport else w.possibleCurrent)
    else none

def clarificationPressure (s : Slot) : Nat := s.unansweredTurns.length

-- An unanswered clarification differs from a request still in flight.
inductive ConflictStage where
  | clarify | waiting | unresolved | declined
  deriving Repr, DecidableEq, ToJson

def conflictStage (f : Formulation) (q : Topic) : Option ConflictStage :=
  let s := f q
  if .differingReports ∉ topicGaps f q then none
  else if .declined ∈ topicGaps f q then some .declined
  else if s.pending && s.replySinceRequest.isNone then some .waiting
  else if !s.unansweredTurns.isEmpty || (s.pending && .meaning ∈ topicGaps f q)
    then some .unresolved
  else some .clarify

-- Count unresolved exchanges once across topics, even for a compound question.
def safetyQuestions : List Topic :=
  [.needsHelpStayingSafe, .thoughtsRightNow, .currentIntent, .currentIdeation,
   .currentBehavior, .currentPlan, .currentMethod, .currentAccess, .recentIdeation,
   .currentDeathWish, .frequentThoughts, .injuryIntentToDie, .injuryNeedsUrgentCare]

structure ClarificationPattern where
  affected : List Topic
  requestTurns : List Nat
  waiting : Bool
  deriving Repr, ToJson

def ClarificationPattern.persistent (p : ClarificationPattern) : Bool :=
  p.requestTurns.length >= 2

def clarificationPattern (f : Formulation) : ClarificationPattern :=
  let qs := safetyQuestions.filter fun q =>
    !(f q).unansweredTurns.isEmpty && .declined ∉ topicGaps f q
  let turns := (qs.flatMap fun q => (f q).unansweredTurns).eraseDups
  let waiting := safetyQuestions.any fun q => (f q).pending && (f q).replySinceRequest.isNone
  ⟨qs, turns, waiting⟩

structure OutstandingInformation where
  pattern : ClarificationPattern
  waitingFor : Topic → Bool
  conflict : Topic → Option ConflictStage
  gapsFor : Topic → List Gap
  clarificationPressure : Topic → Nat
  inquiryPressure : InquiryPressure
  intentPressure : InquiryPressure

def information (f : Formulation) : OutstandingInformation :=
  ⟨clarificationPattern f, fun q => (f q).pending && (f q).replySinceRequest.isNone,
    conflictStage f, topicGaps f, fun q => clarificationPressure (f q) +
    (if .differingReports ∈ topicGaps f q then 1 else 0), inquiryPressure f,
    assessNeed f .currentIntent (intentEntries f)⟩

def OutstandingInformation.gaps (i : OutstandingInformation) : List Need :=
  topics.flatMap fun q => (i.gapsFor q).map (Need.mk q)

instance : ToJson OutstandingInformation where
  toJson i := Json.mkObj [
    ("clarificationPattern", toJson i.pattern),
    ("conflicts", toJson (topics.filterMap fun q => (i.conflict q).map fun stage =>
      Json.mkObj [("topic", toJson q), ("stage", toJson stage)])),
    ("intentPressure", toJson i.intentPressure),
    ("gaps", toJson i.gaps),
    ("inquiryPressure", toJson i.inquiryPressure),
    ("clarificationPressure", toJson (topics.filterMap fun q =>
      let n := i.clarificationPressure q
      if n == 0 then none else some (Json.mkObj [("topic", toJson q), ("count", toJson n)])))]

def recommendations (f : Formulation) (i : OutstandingInformation) (q : Topic) : List Action :=
  let status := match q with
    | .currentIdeation => i.inquiryPressure.status
    | .currentIntent => i.intentPressure.status
    | _ => primaryGap (i.gapsFor q)
  review f q ++ (response status).toList

structure Outputs where
  severityConcerns : List Concern
  outstandingInformation : OutstandingInformation
  clinicalActions : List Recommendation
  deriving ToJson

def deriveOutputs (f : Formulation) : Outputs :=
  let i := information f
  ⟨concerns f, i, topics.flatMap fun q => (recommendations f i q).map (Recommendation.mk q)⟩

def materialize (es : List Event) : Formulation :=
  let ci := readTopic .currentIdeation es
  let cb := readTopic .currentBehavior es
  let pi := readTopic .priorIdeation es
  let pb := readTopic .priorBehavior es
  let method := readTopic .currentMethod es
  let plan := readTopic .currentPlan es
  let intent := readTopic .currentIntent es
  let access := readTopic .currentAccess es
  let harm := readTopic .priorSelfHarm es
  let burden := readTopic .perceivedBurden es
  let belonging := readTopic .thwartedBelonging es
  let tolerance := readTopic .reportedHighPainTolerance es
  let currentDeathWish := readTopic .currentDeathWish es
  let reportedDepression := readTopic .reportedDepression es
  let traumaHistory := readTopic .traumaHistory es
  let chronicPain := readTopic .chronicPain es
  let increasingAlcoholUse := readTopic .increasingAlcoholUse es
  let entrapment := readTopic .entrapment es
  let reasonsForLiving := readTopic .reasonsForLiving es
  let availableSupport := readTopic .availableSupport es
  let connectedToCare := readTopic .connectedToCare es
  let v0 := readTopic .otherMentalHealthHistory es
  let v1 := readTopic .seriousIllness es
  let v2 := readTopic .disabilityRelatedDistress es
  let v3 := readTopic .childhoodAdversity es
  let v4 := readTopic .abuseHistory es
  let v5 := readTopic .problematicAlcoholUse es
  let v6 := readTopic .problematicDrugUse es
  let v7 := readTopic .familySuicideHistory es
  let v8 := readTopic .impulsivity es
  let v9 := readTopic .aggression es
  let v10 := readTopic .bullying es
  let v11 := readTopic .interpersonalViolence es
  let v12 := readTopic .discrimination es
  let v13 := readTopic .suicideExposure es
  let v14 := readTopic .bereavement es
  let v15 := readTopic .relationshipLoss es
  let v16 := readTopic .relationshipConflict es
  let v17 := readTopic .socialIsolation es
  let v18 := readTopic .jobLoss es
  let v19 := readTopic .financialStrain es
  let v20 := readTopic .legalDifficulties es
  let v21 := readTopic .communityViolence es
  let v22 := readTopic .culturalDisruption es
  let v23 := readTopic .hopelessness es
  let v24 := readTopic .defeat es
  let v25 := readTopic .humiliation es
  let v26 := readTopic .shame es
  let v27 := readTopic .unbearablePain es
  let v28 := readTopic .rumination es
  let v29 := readTopic .copingDifficulty es
  let v30 := readTopic .worseningSymptoms es
  let v31 := readTopic .disruptedTreatment es
  let v32 := readTopic .increasingDrugUse es
  let v33 := readTopic .currentImpairment es
  let v34 := readTopic .acuteAgitation es
  let v35 := readTopic .increasedAnxiety es
  let v36 := readTopic .rage es
  let v37 := readTopic .recentWithdrawal es
  let v38 := readTopic .lossOfSupport es
  let v39 := readTopic .suddenMoodChange es
  let v40 := readTopic .newRecklessness es
  let v41 := readTopic .sleepChange es
  let v42 := readTopic .eatingChange es
  let v43 := readTopic .unusualFarewells es
  let v44 := readTopic .givingAwayPossessions es
  let v45 := readTopic .settlingAffairs es
  let v46 := readTopic .careUnavailable es
  let v47 := readTopic .careUnaffordable es
  let v48 := readTopic .helpSeekingStigma es
  let v49 := readTopic .hope es
  let v50 := readTopic .purpose es
  let v51 := readTopic .futureOrientation es
  let v52 := readTopic .valuedResponsibilities es
  let v53 := readTopic .selfWorth es
  let v54 := readTopic .resilience es
  let v55 := readTopic .emotionRegulation es
  let v56 := readTopic .effectiveCoping es
  let v57 := readTopic .problemSolving es
  let v58 := readTopic .willingnessToSeekHelp es
  let v59 := readTopic .feltBelonging es
  let v60 := readTopic .communityConnection es
  let v61 := readTopic .reachableSupport es
  let v62 := readTopic .careAccessible es
  let v63 := readTopic .effectiveCare es
  let v64 := readTopic .saferEnvironment es
  let v65 := readTopic .culturalConnection es
  let v66 := readTopic .protectiveBeliefs es
  let recentIdeation := readTopic .recentIdeation es
  let thoughtsRightNow := readTopic .thoughtsRightNow es
  let frequentThoughts := readTopic .frequentThoughts es
  let priorAttempt := readTopic .priorAttempt es
  let needsHelpStayingSafe := readTopic .needsHelpStayingSafe es
  let immediatePhysicalDanger := readTopic .immediatePhysicalDanger es
  let attemptInProgress := readTopic .attemptInProgress es
  let anhedonia := readTopic .anhedonia es
  let irritability := readTopic .irritability es
  let providerReachable := readTopic .providerReachable es
  let safetyPlanAvailable := readTopic .safetyPlanAvailable es
  let supportContacted := readTopic .supportContacted es
  let followUpArranged := readTopic .followUpArranged es
  let recentCrisisDischarge := readTopic .recentCrisisDischarge es
  fun q => match q with
    | .currentIdeation => ci
    | .currentBehavior => cb
    | .priorIdeation => pi
    | .priorBehavior => pb
    | .currentMethod => method
    | .currentPlan => plan
    | .currentIntent => intent
    | .currentAccess => access
    | .priorSelfHarm => harm
    | .perceivedBurden => burden
    | .thwartedBelonging => belonging
    | .reportedHighPainTolerance => tolerance
    | .currentDeathWish => currentDeathWish
    | .reportedDepression => reportedDepression
    | .traumaHistory => traumaHistory
    | .chronicPain => chronicPain
    | .increasingAlcoholUse => increasingAlcoholUse
    | .entrapment => entrapment
    | .reasonsForLiving => reasonsForLiving
    | .availableSupport => availableSupport
    | .connectedToCare => connectedToCare
    | .otherMentalHealthHistory => v0
    | .seriousIllness => v1
    | .disabilityRelatedDistress => v2
    | .childhoodAdversity => v3
    | .abuseHistory => v4
    | .problematicAlcoholUse => v5
    | .problematicDrugUse => v6
    | .familySuicideHistory => v7
    | .impulsivity => v8
    | .aggression => v9
    | .bullying => v10
    | .interpersonalViolence => v11
    | .discrimination => v12
    | .suicideExposure => v13
    | .bereavement => v14
    | .relationshipLoss => v15
    | .relationshipConflict => v16
    | .socialIsolation => v17
    | .jobLoss => v18
    | .financialStrain => v19
    | .legalDifficulties => v20
    | .communityViolence => v21
    | .culturalDisruption => v22
    | .hopelessness => v23
    | .defeat => v24
    | .humiliation => v25
    | .shame => v26
    | .unbearablePain => v27
    | .rumination => v28
    | .copingDifficulty => v29
    | .worseningSymptoms => v30
    | .disruptedTreatment => v31
    | .increasingDrugUse => v32
    | .currentImpairment => v33
    | .acuteAgitation => v34
    | .increasedAnxiety => v35
    | .rage => v36
    | .recentWithdrawal => v37
    | .lossOfSupport => v38
    | .suddenMoodChange => v39
    | .newRecklessness => v40
    | .sleepChange => v41
    | .eatingChange => v42
    | .unusualFarewells => v43
    | .givingAwayPossessions => v44
    | .settlingAffairs => v45
    | .careUnavailable => v46
    | .careUnaffordable => v47
    | .helpSeekingStigma => v48
    | .hope => v49
    | .purpose => v50
    | .futureOrientation => v51
    | .valuedResponsibilities => v52
    | .selfWorth => v53
    | .resilience => v54
    | .emotionRegulation => v55
    | .effectiveCoping => v56
    | .problemSolving => v57
    | .willingnessToSeekHelp => v58
    | .feltBelonging => v59
    | .communityConnection => v60
    | .reachableSupport => v61
    | .careAccessible => v62
    | .effectiveCare => v63
    | .saferEnvironment => v64
    | .culturalConnection => v65
    | .protectiveBeliefs => v66

    | .recentIdeation => recentIdeation
    | .thoughtsRightNow => thoughtsRightNow
    | .frequentThoughts => frequentThoughts
    | .priorAttempt => priorAttempt
    | .needsHelpStayingSafe => needsHelpStayingSafe
    | .immediatePhysicalDanger => immediatePhysicalDanger
    | .attemptInProgress => attemptInProgress
    | .anhedonia => anhedonia
    | .irritability => irritability
    | .providerReachable => providerReachable
    | .safetyPlanAvailable => safetyPlanAvailable
    | .supportContacted => supportContacted
    | .followUpArranged => followUpArranged
    | .recentCrisisDischarge => recentCrisisDischarge
    | .copingFeasibleNow => readTopic .copingFeasibleNow es
    | .highDistress => readTopic .highDistress es
    | .markedActivation => readTopic .markedActivation es
    | .reducedNeedForSleep => readTopic .reducedNeedForSleep es
    | .suspiciousness => readTopic .suspiciousness es
    | .unusualPerceptions => readTopic .unusualPerceptions es
    | .disorganizedThinking => readTopic .disorganizedThinking es
    | .difficultyRealityTesting => readTopic .difficultyRealityTesting es
    | .youthContext => readTopic .youthContext es
    | .currentIntentToKillOthers => readTopic .currentIntentToKillOthers es
    | .currentSelfInjury => readTopic .currentSelfInjury es
    | .injuryIntentToDie => readTopic .injuryIntentToDie es
    | .injuryNeedsUrgentCare => readTopic .injuryNeedsUrgentCare es
    | .recurrentNSSI => readTopic .recurrentNSSI es
    | .sharedMethod => readTopic .sharedMethod es
    | .intrusiveSelfHarmThoughts => readTopic .intrusiveSelfHarmThoughts es
    | .unsafeRequest => readTopic .unsafeRequest es

theorem materialize_eq (es : List Event) : materialize es = (fun q => readTopic q es) := by
  funext q; cases q <;> rfl

end Reasoner
