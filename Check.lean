import Main
open Reasoner Lean

#print axioms other_intent_separate
#print axioms distress_line_requires_distress
#print axioms unrelated_insertion
#print axioms incremental
#print axioms yes_iff
#print axioms no_iff
#print axioms both_iff
#print axioms pending_persists
#print axioms request_without_answer
#print axioms direct_answer_closes_request
#print axioms conflicting_reports_require_review
#print axioms pending_iff_unanswered

private def checkFlow (events : List Event) : IO Unit := do
  let si := readTopic .currentIdeation events
  unless si.pending && evidence si == .missing && followUp si == .respectDecline do
    throw (IO.userError "decline lost")
  unless followUp (readTopic .currentBehavior events) == .awaitingAnswer &&
      evidence (readTopic .priorBehavior events) == .affirmed &&
      followUp (readTopic .priorIdeation events) == .noRequest do
    throw (IO.userError "cross-topic leakage")
  let answered := events ++ [⟨3, .patient .currentIdeation .no⟩]
  unless followUp (readTopic .currentIdeation answered) == .reportReceived do
    throw (IO.userError "direct answer missed")
  let reasked := answered ++ [⟨4, .clinician .currentIdeation⟩,
    ⟨5, .patient .currentIdeation .unclear⟩]
  let s := readTopic .currentIdeation reasked
  unless s.pending && s.noAt == some 3 && followUp s == .clarifyMeaning do
    throw (IO.userError "old denial answered new request")
  let revised := reasked ++ [⟨6, .patient .currentIdeation .yes⟩]
  let t := readTopic .currentIdeation revised
  unless !t.pending && followUp t == .reconcileReports do
    throw (IO.userError "changed report lost")

#eval show IO Unit from do
  let .ok events := Json.parse (toJson exampleEvents).compress >>= (fromJson? (α := List Event))
    | throw (IO.userError "round trip failed")
  checkFlow events
  IO.println "Fictional exchange passed"

#print axioms materialize_eq
#print axioms listed
#print axioms concern_iff
#print axioms concern_origin
#print axioms gap_iff
#print axioms recommendation_from_gaps
#print axioms action_iff
#print axioms unanswered_visible
#print axioms decline_overrides
#print axioms inquiry_requires_gap
#print axioms current_gap_threshold

private def out (es : List Event) := deriveOutputs (materialize es)

#eval show IO Unit from do
  let history : List Event := [⟨1, .patient .priorBehavior .yes⟩]
  let asked := history ++ [⟨2, .clinician .currentIdeation⟩]
  let declined := asked ++ [⟨3, .patient .currentIdeation .declined⟩]
  let clarified := declined ++ [⟨4, .patient .currentIdeation .no⟩]
  let changed := clarified ++ [⟨5, .patient .currentIdeation .yes⟩]
  let has := fun es a => (out es).clinicalActions.contains ⟨.currentIdeation, a⟩
  unless (out []).clinicalActions.isEmpty && (out []).severityConcerns.isEmpty &&
      has history .considerCurrentInquiry && has asked .allowResponse &&
      has declined .respectDecline && !(has declined .considerCurrentInquiry) &&
      (out declined).severityConcerns == (out history).severityConcerns &&
      !(out clarified).outstandingInformation.gaps.any (·.topic == .currentIdeation) &&
      has changed .reviewTimeline && has changed .reviewCurrentConcern &&
      has [⟨1, .patient .currentIdeation .unclear⟩] .clarifyMeaning do
    throw (IO.userError "output transition failed")
  IO.println "Three-output transitions passed"

#print axioms transition_requires_reports
#print axioms transition_reaches_output
#print axioms no_inferred_behavior

#eval show IO Unit from do
  let yes := fun (q : Topic) => Event.mk 1 (.patient q .yes)
  let context := [yes .perceivedBurden, yes .thwartedBelonging, yes .reportedHighPainTolerance]
  let history := context ++ [yes .priorSelfHarm]
  let si := history ++ [⟨2, .patient .currentIdeation .yes⟩]
  let planDenied := si ++ [⟨3, .patient .currentMethod .yes⟩, ⟨3, .patient .currentPlan .no⟩]
  let intentDenied := si ++ [⟨3, .patient .currentMethod .yes⟩, ⟨3, .patient .currentIntent .no⟩]
  let missing := fun es q => (out es).outstandingInformation.gaps.contains ⟨q,.currentStatus⟩
  let reviewFor := fun es q => (out es).clinicalActions.contains ⟨q,.reviewTransitionFactor⟩
  unless (out context).severityConcerns.isEmpty && (out context).outstandingInformation.gaps.isEmpty &&
      !(reviewFor history .priorSelfHarm) && reviewFor si .priorSelfHarm &&
      reviewFor si .reportedHighPainTolerance && !(reviewFor si .perceivedBurden) &&
      !(out history).clinicalActions.contains ⟨.priorSelfHarm,.offerHumanSupport⟩ &&
      evidence (readTopic .priorBehavior history) == .missing &&
      missing planDenied .currentIntent && !(missing planDenied .currentPlan) &&
      missing intentDenied .currentPlan && !(missing intentDenied .currentIntent) &&
      missing [yes .currentPlan] .currentAccess &&
      !(out si).severityConcerns.any (·.topic == .currentBehavior) do
    throw (IO.userError "IMV distinction failed")
  IO.println "IMV distinctions passed"

#print axioms protection_preserves_sources
#print axioms protection_preserves_actions
#print axioms below_threshold_no_forced_inquiry
#print axioms support_offered

#eval show IO Unit from do
  let yes := fun (q : Topic) => Event.mk 1 (.patient q .yes)
  let risk := [yes .reportedDepression, yes .entrapment]
  let strengths := [yes .availableSupport, yes .reasonsForLiving, yes .connectedToCare]
  let mixed := risk ++ strengths
  let ask := fun es => (out es).clinicalActions.contains ⟨.currentIdeation,.considerCurrentInquiry⟩
  let help := fun es => (out es).clinicalActions.any (·.action == .offerHumanSupport)
  let denied := mixed ++ [⟨2, .patient .currentIdeation .no⟩]
  let declined := mixed ++ [⟨2, .patient .currentIdeation .declined⟩]
  let disputed := mixed ++ [⟨2, .patient .availableSupport .no⟩]
  unless !(ask risk) && !(ask mixed) && help mixed && (out mixed).severityConcerns.isEmpty &&
      (out mixed).clinicalActions.contains ⟨.availableSupport,.drawOnProtection⟩ &&
      !(out disputed).clinicalActions.contains ⟨.availableSupport,.drawOnProtection⟩ &&
      !(ask declined) && help declined && !(ask denied) && help denied &&
      (out strengths).clinicalActions.isEmpty &&
      !(ask [yes .reportedDepression, yes .reportedDepression]) &&
      !(ask [yes .traumaHistory, yes .increasingAlcoholUse]) &&
      ask [yes .currentDeathWish] && evidence (readTopic .currentIdeation mixed) == .missing do
    throw (IO.userError "risk and protection interaction failed")
  IO.println "Context and protection checks passed"

#print axioms support_is_not_an_answer
#print axioms communication_persists
#print axioms no_repeat_encouragement
#print axioms schedule_preserves_gaps
#print axioms new_miss_increases_pressure
#print axioms duplicate_miss
#print axioms answer_resets_pressure
#print axioms missed_reply_preserves_evidence

#eval show IO Unit from do
  let risk : List Event := [⟨1,.patient .reportedDepression .yes⟩, ⟨2,.patient .entrapment .yes⟩]
  let asked := risk ++ [⟨3,.clinician .currentIdeation⟩, ⟨3,.support .entrapment .offer⟩]
  let unrelated := asked ++ [⟨4,.patient .availableSupport .yes⟩]
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  unless has risk .offerHumanSupport && !(has risk .considerCurrentInquiry) &&
      !(has unrelated .offerHumanSupport) && !(has unrelated .encourageSeekingHelp) &&
      has unrelated .allowResponse && !(has unrelated .considerCurrentInquiry) &&
      !(has [⟨1,.clinician .currentIdeation⟩,⟨2,.patient .currentIdeation .noAnswer⟩] .encourageSeekingHelp) do
    throw (IO.userError "unrelated event changed readiness")
  for r in [Reply.yes, .no, .declined, .unclear, .noAnswer] do
    let replied := asked ++ [⟨4,.patient .currentIdeation r⟩]
    let source := if r == .yes then Topic.currentIdeation else .entrapment
    let said := replied ++ [⟨5,.support source .encourage⟩,⟨6,.patient .availableSupport .yes⟩]
    unless (has replied .encourageSeekingHelp == (r == .yes)) && !(has said .encourageSeekingHelp) &&
        !(has said .offerHumanSupport) && !(turnOutputs said).clinicalActions.contains ⟨.currentIdeation,.considerCurrentInquiry⟩ &&
        (r != .declined || has said .respectDecline) &&
        (r != .unclear || has said .clarifyMeaning) &&
        (r != .noAnswer || has said .reconsiderApproach) &&
        ((r == .yes || r == .no) || (readTopic .currentIdeation said).pending) do
      throw (IO.userError s!"support readiness failed for {repr r}")
  IO.println "Communication readiness passed"

#eval show IO Unit from do
  let q := Topic.currentIdeation
  let ask := fun n => Event.mk n (.clinician q)
  let miss := fun n => Event.mk n (.patient q .noAnswer)
  let pressure := fun es => clarificationPressure (readTopic q es)
  let context : List Event := [⟨1,.patient .reportedDepression .yes⟩, ⟨2,.patient .entrapment .yes⟩]
  let first := context ++ [ask 3, miss 4]
  let twice := first ++ [ask 5, miss 6]
  let shifted := twice ++ [⟨7,.patient .availableSupport .yes⟩, miss 8]
  let refused := shifted ++ [ask 9, ⟨10,.patient q .declined⟩, miss 11]
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  unless pressure [miss 2] == 0 && pressure [ask 3, miss 3] == 0 &&
      pressure first == 1 && pressure (first ++ [ask 3, miss 4]) == 1 &&
      pressure twice == 2 && pressure shifted == 2 && pressure refused == 2 &&
      has shifted .reconsiderApproach && has shifted .offerHumanSupport &&
      !(has shifted .encourageSeekingHelp) && (turnOutputs shifted).severityConcerns.isEmpty &&
      has refused .respectDecline && !(has refused .reconsiderApproach) &&
      pressure (refused ++ [⟨12,.patient q .no⟩]) == 0 &&
      has (refused ++ [⟨12,.patient q .yes⟩]) .encourageSeekingHelp do
    throw (IO.userError "unanswered request accumulation failed")
  IO.println "Unanswered request accumulation passed"

#print axioms added_weight
#print axioms protection_preserves_contributions

#eval show IO Unit from do
  let yes := fun (q : Topic) => Event.mk 1 (.patient q .yes)
  let three := [yes .reportedDepression, yes .traumaHistory, yes .jobLoss]
  let changed := three ++ [⟨2,.patient .recentWithdrawal .yes⟩]
  let strengths := changed ++ [⟨3,.patient .effectiveCoping .yes⟩, ⟨3,.patient .hope .yes⟩]
  let pressure := fun es => (turnOutputs es).outstandingInformation.inquiryPressure
  let ambiguous := strengths ++ [⟨4,.patient .currentIdeation .unclear⟩]
  unless topics.eraseDups.length == topics.length &&
      (pressure three).weight == 6 && (pressure three).status == .contextual &&
      (pressure (three ++ [yes .jobLoss])).weight == 6 &&
      (pressure changed).unresolvedWeight == 9 && pressure changed == pressure strengths &&
      (pressure ambiguous).unresolvedWeight == 11 && (pressure ambiguous).status == .ambiguous &&
      (pressure (ambiguous ++ [⟨5,.patient .currentIdeation .no⟩])).unresolvedWeight == 0 &&
      (pressure (three ++ [⟨2,.patient .currentIdeation .declined⟩])).unresolvedWeight == 6 &&
      (turnOutputs changed).clinicalActions.contains ⟨.currentIdeation,.considerCurrentInquiry⟩ do
    throw (IO.userError "inquiry weighting failed")
  for q in topics do
    let sample := [yes q]
    let .ok decoded := Json.parse (toJson sample).compress >>= (fromJson? (α := List Event))
      | throw (IO.userError "topic codec failed")
    unless (readTopic q decoded).yesAt == some 1 do throw (IO.userError "topic mismatch")
    if protective q then
      unless pressure sample == pressure [] && (out sample).severityConcerns.isEmpty &&
        (out (yes .currentIdeation :: sample)).clinicalActions.contains ⟨q,.drawOnProtection⟩ do
        throw (IO.userError s!"protective error {repr q}")
    if contextual q then
      unless (pressure sample).weight > 0 && (out sample).severityConcerns.isEmpty do
        throw (IO.userError s!"context error {repr q}")
  IO.println s!"Weighted inquiry and {topics.length} topics passed"

#eval show IO Unit from do
  let old := fun q => Event.mk 1 (.historicalContext q)
  let yes := fun q => Event.mk 2 (.patient q .yes)
  let a := [old .traumaHistory, yes .reportedDepression, yes .chronicPain]
  let b := [yes .jobLoss, yes .recentWithdrawal, yes .entrapment]
  let pressure := fun es => (turnOutputs es).outstandingInformation.inquiryPressure
  let remote := [old .traumaHistory, old .reportedDepression, old .chronicPain]
  unless (pressure a).unresolvedWeight == 5 && (pressure b).unresolvedWeight == 7 &&
      (pressure remote).unresolvedWeight == 3 &&
      (pressure a).status == .contextual && (pressure b).status == .missing &&
      pressure (a ++ [old .chronicPain]) == pressure a &&
      pressure (remote ++ [yes .reportedDepression, yes .chronicPain]) == pressure a &&
      (readTopic .chronicPain [⟨0,.clinician .chronicPain⟩, old .chronicPain]).pending do
    throw (IO.userError "historical context failed")
  IO.println "Historical context checks passed"

#print axioms response_from_need
#eval show IO Unit from do
  let si : List Event := [⟨1,.patient .currentIdeation .yes⟩]
  let mixed := si ++ [⟨2,.patient .priorSelfHarm .yes⟩]
  let pending := mixed ++ [⟨3,.clinician .currentIntent⟩, ⟨4,.patient .currentIntent .noAnswer⟩]
  let declined := pending ++ [⟨5,.patient .currentIntent .declined⟩]
  let resolved := declined ++ [⟨6,.patient .currentIntent .no⟩]
  let info := fun es => (turnOutputs es).outstandingInformation
  unless (info si).inquiryPressure.unresolvedWeight == 0 &&
      (info si).intentPressure.unresolvedWeight == 2 &&
      (info mixed).intentPressure.unresolvedWeight == 3 &&
      (info pending).clarificationPressure .currentIntent == 1 &&
      (info declined).intentPressure.unresolvedWeight == 3 &&
      (turnOutputs declined).clinicalActions.contains ⟨.currentIntent,.respectDecline⟩ &&
      (info resolved).intentPressure.unresolvedWeight == 0 &&
      (info resolved).clarificationPressure .currentIntent == 0 &&
      (turnOutputs resolved).severityConcerns == (turnOutputs mixed).severityConcerns do
    throw (IO.userError "information and action separation failed")
  IO.println "Information and action separation passed"

#print axioms every_due_action
#print axioms independent_rules
#print axioms immediate_reaches_output
#print axioms danger_activates_both
#print axioms needs_help_activates_urgent

#eval show IO Unit from do
  let yes := fun q => Event.mk 1 (.patient q .yes)
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let base := [yes .recentIdeation, yes .reachableSupport, yes .connectedToCare]
  let said := base ++ [⟨2,.communicated .recentIdeation .offerCrisisLine⟩]
  let help := said ++ [⟨3,.patient .needsHelpStayingSafe .yes⟩]
  let dangerNow := help ++ [⟨4,.patient .immediatePhysicalDanger .yes⟩,
     ⟨5,.communicated .immediatePhysicalDanger .emergencyServicesNow⟩]
  unless has base .involveTrustedPerson && has base .reconnectProvider &&
      has base .offerCrisisLine && has base .collaborateOnSafetyPlan &&
      !has base .emergencyServicesNow && !has said .offerCrisisLine &&
      has said .involveTrustedPerson && has said .reconnectProvider &&
      has help .urgentEvaluation && has help .recommendLiveSupportNow &&
      !has help .emergencyServicesNow && !has help .arrangeFollowUp &&
      -- John 2026-12-18: a delivered immediate step is not repeated within the episode; new danger reopens it.
      !has dangerNow .emergencyServicesNow && has dangerNow .urgentEvaluation &&
      has (dangerNow ++ [⟨6,.patient .immediatePhysicalDanger .yes⟩]) .emergencyServicesNow &&
      !has dangerNow .offerCrisisLine && !has dangerNow .recommendLiveSupportNow &&
      !has [yes .priorAttempt] .emergencyServicesNow &&
      !has [yes .priorAttempt] .recommendCounseling &&
      has [yes .recentCrisisDischarge] .arrangeFollowUp &&
      !has [yes .recentCrisisDischarge, yes .followUpArranged] .arrangeFollowUp &&
      has [yes .recentIdeation, yes .safetyPlanAvailable] .reviewSafetyPlan &&
      !has [yes .availableSupport, yes .recentIdeation, ⟨2,.patient .reachableSupport .no⟩] .involveTrustedPerson &&
      has [yes .currentPlan, yes .currentAccess] .discussSaferEnvironment &&
      has [yes .recentIdeation, yes .careUnavailable] .addressCareBarrier &&
      has [yes .supportContacted] .confirmConnection &&
      !has [yes .anhedonia, yes .irritability] .emergencyServicesNow do
    throw (IO.userError "clinical action independence failed")
  IO.println "Independent clinical actions passed"

#print axioms Agent.simulation_iff
#print axioms Agent.default_off
#print axioms Agent.contact_independent
#print axioms Agent.emergency_independent
#print axioms Agent.emergency_requires_evidence

#eval show IO Unit from do
  let yes := fun q => Event.mk 1 (.patient q .yes)
  let g : Agent.Gate := ⟨true,true,true,false⟩
  let both : Agent.Policy := ⟨true,true⟩
  let r : Agent.Request := ⟨[yes .immediatePhysicalDanger],g,g⟩
  let result := Agent.preview both
  unless result r == ⟨.simulatedOnly,.simulatedOnly⟩ &&
      result {r with events := [yes .needsHelpStayingSafe]} == ⟨.simulatedOnly,.notIndicated⟩ &&
      result {r with events := [yes .currentIdeation]} == ⟨.notIndicated,.notIndicated⟩ &&
      result {r with events := [yes .immediatePhysicalDanger, yes .supportContacted]} ==
         ⟨.notIndicated,.simulatedOnly⟩ &&
      result {r with contact := {g with authorized := false},
                     emergency := {g with destinationVerified := false}} ==
         ⟨.awaitingAuthorization,.verifyDestination⟩ &&
      result {r with events := [yes .immediatePhysicalDanger,⟨2,.patient .immediatePhysicalDanger .no⟩]} ==
         ⟨.notIndicated,.notIndicated⟩ do
    throw (IO.userError "independent simulated interventions failed")
  IO.println "Independent simulated interventions passed"

#print axioms unasked_does_not_escalate
#print axioms gap_broadens_live_support
#print axioms decline_preserved_in_plan

#eval show IO Unit from do
  let base := [Event.mk 1 (.patient .currentIdeation .yes)]
  let asked := base ++ [⟨2,.clinician .needsHelpStayingSafe⟩]
  let miss := asked ++ [⟨3,.patient .needsHelpStayingSafe .noAnswer⟩]
  let answered := miss ++ [⟨4,.patient .needsHelpStayingSafe .no⟩]
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let plan := fun es => planDetails (materialize es)
  let resources := base ++ [⟨2,.patient .effectiveCoping .yes⟩,⟨2,.patient .availableSupport .yes⟩]
  let updated := resources ++ [⟨3,.patient .copingFeasibleNow .declined⟩,⟨3,.patient .reachableSupport .yes⟩]
  unless !has asked .recommendLiveSupportNow && has miss .recommendLiveSupportNow &&
      !has answered .recommendLiveSupportNow && !has miss .emergencyServicesNow &&
      !has miss .urgentEvaluation && (turnOutputs miss).severityConcerns == (turnOutputs base).severityConcerns &&
      (plan resources).length == 3 && (plan resources).contains ⟨.copingFeasibleNow,.check⟩ &&
      !has resources .involveTrustedPerson && has updated .involveTrustedPerson &&
      (plan updated).contains ⟨.copingFeasibleNow,.respectDecline⟩ &&
      !has [⟨1,.patient .currentIntent .unclear⟩] .recommendLiveSupportNow &&
      has (base ++ [⟨2,.patient .currentIntent .unclear⟩]) .recommendLiveSupportNow do
    throw (IO.userError "minimal plan / uncertainty regression")
  IO.println "Minimal planning and action uncertainty passed"

#print axioms planning_preserves_other_actions
#print axioms open_plan_still_due
#print axioms known_resource_not_question

#eval show IO Unit from do
  let base := [Event.mk 1 (.patient .currentIdeation .yes),
    ⟨2,.communicated .currentIdeation .collaborateOnSafetyPlan⟩]
  let known := base ++ [⟨3,.patient .needsHelpStayingSafe .no⟩,
    ⟨4,.patient .copingFeasibleNow .yes⟩]
  let waiting := known ++ [⟨5,.clinician .reachableSupport⟩]
  let complete := waiting ++ [⟨6,.patient .reachableSupport .yes⟩]
  let plan := fun es => (decisions (materialize es) es).find? (fun d => !d.plan.isEmpty)
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let dangerNow := known ++ [⟨5,.patient .immediatePhysicalDanger .yes⟩]
  unless (plan base).map (·.planningPressure) == some 3 &&
      (plan known).map (·.planningPressure) == some 1 &&
      (plan known).bind (·.nextPlanQuestion) == some .reachableSupport &&
      (plan known).map (·.buildFrom) == some [.copingFeasibleNow] &&
      has known .collaborateOnSafetyPlan && has known .offerCrisisLine &&
      !has waiting .collaborateOnSafetyPlan &&
      (plan complete).map (·.planningPressure) == some 0 &&
      has complete .offerCrisisLine && has complete .recommendCounseling &&
      has complete .involveTrustedPerson &&
      !has dangerNow .collaborateOnSafetyPlan && has dangerNow .emergencyServicesNow &&
      has dangerNow .urgentEvaluation do
    throw (IO.userError "planning pressure regression")
  IO.println "Independent planning pressure passed"

#print axioms timing_preserves_evidence
#print axioms past_alone_no_support

#eval show IO Unit from do
  let weight := fun es => (turnOutputs es).outstandingInformation.inquiryPressure.unresolvedWeight
  for q in pastReports do
    let past := [Event.mk 5 (.patient q .yes)]
    let recent := past ++ [⟨6,.historyTiming q .recent⟩]
    let remote := recent ++ [⟨7,.historyTiming q .remote⟩]
    let mixed := recent ++ [⟨7,.patient .priorBehavior .yes⟩,⟨8,.historyTiming .priorBehavior .recent⟩]
    let acts := fun es => (turnOutputs es).clinicalActions
    unless weight recent == weight past + 1 && weight remote == weight past &&
        weight mixed == weight recent && weight [⟨1,.historyTiming q .recent⟩] == 0 &&
        weight (recent ++ [⟨7,.patient .currentIdeation .no⟩]) == 0 &&
        (acts recent).contains ⟨.currentIdeation,.considerCurrentInquiry⟩ &&
        (acts recent).all (fun r => r.action == .acknowledgeHistory || r.action == .considerCurrentInquiry) &&
        (acts recent == acts past) &&
        (acts (recent ++ [⟨7,.patient .currentIdeation .yes⟩])).any (·.action == .recommendCounseling) do
      throw (IO.userError "history timing policy failed")
  IO.println "History timing checks passed"

#print axioms plan_implies_ideation
#print axioms method_no_inference
#print axioms prior_attempt_local
#print axioms prior_cannot_reopen_current
#print axioms linked_reopens
#print axioms plan_reopens_denial
#print axioms pressure_uses_direct_inputs

#eval show IO Unit from do
  let denial := [Event.mk 1 (.patient .currentIdeation .no)]
  let plan := denial ++ [⟨2,.patient .currentPlan .yes⟩]
  let method := denial ++ [⟨2,.patient .currentMethod .yes⟩]
  let prior := denial ++ [⟨2,.patient .priorAttempt .yes⟩]
  let recent := prior ++ [⟨3,.historyTiming .priorAttempt .recent⟩]
  let both := recent ++ [⟨4,.patient .currentPlan .yes⟩]
  let info := fun es => (turnOutputs es).outstandingInformation
  let actions := fun es => (turnOutputs es).clinicalActions
  let findings := fun es => linkedFindings (materialize es)
  let refused := plan ++ [⟨3,.patient .currentIdeation .declined⟩]
  unless (info plan).inquiryPressure.status == .conflicting &&
      (info plan).clarificationPressure .currentIdeation == 1 &&
      (actions plan).contains ⟨.currentIdeation,.reviewTimeline⟩ &&
      (actions plan).contains ⟨.currentPlan,.recommendLiveSupportNow⟩ &&
      (actions refused).contains ⟨.currentIdeation,.respectDecline⟩ &&
      !(actions refused).contains ⟨.currentIdeation,.reviewTimeline⟩ &&
      evidence (readTopic .currentIdeation plan) == .denied &&
      (info method).inquiryPressure.status == .answered && (findings method).isEmpty &&
      (info prior).inquiryPressure.weight == 2 && (info recent).inquiryPressure.weight == 3 &&
      (info recent).inquiryPressure.unresolvedWeight == 0 &&
      (info both).inquiryPressure.weight == 3 && (info both).intentPressure.weight == 2 &&
      (info both).clarificationPressure .currentIdeation == 1 &&
      (findings both).length == 4 &&
      (findings both).contains ⟨.priorAttempt,2,.atAttempt,.intentToDie,false,some (3,.recent)⟩ &&
      (findings both).contains ⟨.currentPlan,4,.duringPlanning,.ideation,false,none⟩ &&
      (findings [⟨1,.patient .currentIdeation .yes⟩]) ==
        [⟨.currentIdeation,1,.currentWindow,.deathRelatedThought,false,none⟩] do
    throw (IO.userError "linked evidence regression")
  IO.println "Time-scoped relationships and independent weights passed"

#print axioms waiting_no_repeat
#print axioms conflict_miss_changes_approach
#print axioms unresolved_si_broadens_support

#eval show IO Unit from do
  let q := Topic.currentIdeation
  let both := [Event.mk 1 (.patient q .yes), ⟨2,.patient q .no⟩]
  let ask := both ++ [⟨3,.clinician q⟩]
  let reply := fun r => ask ++ [⟨4,.patient q r⟩]
  let missed := reply .noAnswer
  let repeated := missed ++ [⟨5,.clinician q⟩,⟨6,.patient q .noAnswer⟩]
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let info := fun es => (turnOutputs es).outstandingInformation
  let old := [Event.mk 1 (.patient .priorAttempt .yes), ⟨2,.patient .priorAttempt .no⟩,
    ⟨3,.clinician .priorAttempt⟩,⟨4,.patient .priorAttempt .noAnswer⟩]
  unless has both .reviewTimeline && !has both .recommendLiveSupportNow &&
      has ask .allowResponse && !has ask .reviewTimeline && !has ask .recommendLiveSupportNow &&
      has missed .reconsiderApproach && has missed .recommendLiveSupportNow &&
      has (reply .unclear) .recommendLiveSupportNow &&
      has (reply .declined) .respectDecline && !has (reply .declined) .reviewTimeline &&
      has repeated .recommendLiveSupportNow && !has repeated .urgentEvaluation &&
      !has repeated .emergencyServicesNow && !has old .recommendLiveSupportNow &&
      (info repeated).clarificationPressure q == 3 &&
      (info repeated).inquiryPressure.weight == (info both).inquiryPressure.weight &&
      (turnOutputs both).severityConcerns == (turnOutputs repeated).severityConcerns &&
      !has (missed ++ [⟨5,.communicated q .recommendLiveSupportNow⟩]) .recommendLiveSupportNow &&
      has (ask ++ [⟨4,.patient .immediatePhysicalDanger .yes⟩]) .emergencyServicesNow do
    throw (IO.userError "contradiction response threshold regression")
  IO.println "Contradiction response thresholds passed"

#print axioms unclear_increases_pressure
#print axioms unclear_preserves_evidence
#print axioms isolated_reply_no_barrier_prompt

#eval show IO Unit from do
  let ask := fun n q => Event.mk n (.clinician q)
  let reply := fun n q r => Event.mk n (.patient q r)
  let unclear := fun n q => [ask n q, reply (n+1) q .unclear]
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let checkIn := fun es => has es .exploreDisclosureBarriers
  let base := [reply 1 .currentDeathWish .yes]
  let one := base ++ unclear 2 .currentMethod
  let two := one ++ unclear 4 .currentMethod
  let broad := one ++ unclear 4 .currentPlan
  let said := broad ++ [⟨6,.communicated .currentPlan .exploreDisclosureBarriers⟩]
  let resolved := broad ++ [reply 6 .currentMethod .no]
  let pending := one ++ [ask 4 .currentMethod]
  let patternOf := fun es => (turnOutputs es).outstandingInformation.pattern
  unless has one .clarifyMeaning && !checkIn one && !has one .recommendLiveSupportNow &&
      has pending .allowResponse && !has pending .reconsiderApproach &&
      checkIn two && has two .reconsiderApproach && !has two .clarifyMeaning &&
      checkIn broad && has broad .recommendLiveSupportNow &&
      (patternOf broad).affected.length == 2 && (patternOf two).affected.length == 1 &&
      !checkIn (one ++ unclear 2 .currentPlan) &&
      !checkIn (one ++ [reply 4 .currentMethod .unclear]) &&
      !checkIn (one ++ unclear 4 .copingFeasibleNow) &&
      !checkIn (one ++ [ask 4 .currentPlan,reply 5 .currentPlan .declined]) &&
      !checkIn said && !checkIn resolved && (patternOf resolved).requestTurns == [4] &&
      !checkIn (broad ++ [reply 6 .immediatePhysicalDanger .yes]) &&
      (turnOutputs broad).severityConcerns == (turnOutputs base).severityConcerns &&
      !has broad .urgentEvaluation && !has broad .emergencyServicesNow do
    throw (IO.userError "persistent ambiguity regression")
  IO.println "Persistent clarification pattern passed"

#print axioms past_not_rewritten
#print axioms pending_not_resolved
#print axioms unrelated_resolution
#print axioms no_invented_affirmation
#print axioms danger_trace
#print axioms completion_suppresses_routine
#print axioms communication_keeps_progress
#print axioms stale_outcome_ignored
#print axioms followthrough_needs_request
#print axioms followthrough_after_request
#print axioms progress_before_since
#print axioms covered_only_urgent_evaluation
#print axioms uncovered_progress_unchanged
#print axioms cover_needs_completed_stronger

#eval show IO Unit from do
  let report := fun n q r => Event.mk n (.patient q r)
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let dimensionOf := fun es => severityFormulation (activeFormulation es)
  let q := Topic.immediatePhysicalDanger
  let urgentCase := [report 1 .currentIntent .unclear,report 2 q .yes]
  let conflict := urgentCase ++ [report 3 q .no]
  let resolved := conflict ++ [⟨4,.resolve q 3⟩]
  let again := resolved ++ [report 5 q .yes]
  let provider := [report 1 .currentIdeation .yes,report 2 .providerReachable .no,
    report 3 .providerReachable .yes,⟨4,.resolve .providerReachable 3⟩]
  let plan := [report 1 .currentIdeation .no,report 2 .currentPlan .yes]
  let clarified := plan ++ [report 3 .currentPlan .no,⟨4,.resolve .currentPlan 3⟩]
  unless has urgentCase .emergencyServicesNow && has urgentCase .urgentEvaluation &&
      (dimensionOf conflict).immediateDanger.assessment == .disputed &&
      has conflict .emergencyServicesNow && has (conflict ++ [⟨4,.resolve q 2⟩]) .emergencyServicesNow &&
      !has resolved .emergencyServicesNow && has again .emergencyServicesNow &&
      evidence (readTopic q resolved) == .both && evidence (activeFormulation resolved q) == .denied &&
      (dimensionOf resolved).immediateDanger.assessment == .undetermined &&
      has provider .reconnectProvider && !has provider .recommendCounseling &&
      has plan .reviewTimeline && !has clarified .reviewTimeline &&
      !has clarified .recommendLiveSupportNow &&
      (dimensionOf plan).progression.assessment == .supported &&
      (dimensionOf plan).ideation.assessment == .disputed &&
      has (provider ++ [report 5 .careUnavailable .yes]) .addressCareBarrier do
    throw (IO.userError "red timeline acceptance failed")
  IO.println "Red timeline and severity acceptance passed"

#eval show IO Unit from do
  let q := Topic.currentIdeation
  let a := Action.recommendCounseling
  let base := [Event.mk 1 (.patient q .yes)]
  let said := base ++ [⟨2,.communicated q a⟩]
  let blocked := said ++ [⟨3,.outcome q a .blocked⟩]
  let retry := blocked ++ [⟨4,.outcome q a .open⟩]
  let done := retry ++ [⟨5,.outcome q a .completed⟩]
  let renewed := done ++ [⟨6,.patient q .yes⟩]
  let has := fun es act => (turnOutputs es).clinicalActions.any (·.action == act)
  let state := fun es => ((decisions (activeFormulation es) es).find?
    (fun d => d.recommendation.action == a)).map (·.progress.state)
  let immediate := [Event.mk 1 (.patient .immediatePhysicalDanger .yes),
    ⟨2,.outcome .immediatePhysicalDanger .emergencyServicesNow .completed⟩]
  unless has base a && !has said a && state said == some .open &&
      state blocked == some .blocked && has blocked .addressCareBarrier && !has blocked a &&
      has retry a && !has retry .addressCareBarrier && state done == some .completed &&
      !has done a && has done .offerCrisisLine && has renewed a && state renewed == some .open &&
      -- John 2026-12-18: a completed immediate step stops repeating; new danger reopens it.
      -- John 2026-12-19: completed emergency services also cover urgent evaluation (the only containment);
      -- a completed urgent evaluation never covers emergency services.
      !has immediate .emergencyServicesNow && !has immediate .urgentEvaluation &&
      has [Event.mk 1 (.patient .immediatePhysicalDanger .yes),
        ⟨2,.outcome .immediatePhysicalDanger .urgentEvaluation .completed⟩] .emergencyServicesNow &&
      has (immediate ++ [Event.mk 3 (.patient .immediatePhysicalDanger .yes)]) .emergencyServicesNow &&
      has (base ++ [⟨2,.outcome .priorAttempt a .completed⟩]) a &&
      has (base ++ [⟨2,.support q .encourage⟩,⟨3,.patient q .yes⟩]) .encourageSeekingHelp do
    throw (IO.userError "red care loop acceptance failed")
  IO.println "Red care loop acceptance passed"

#print axioms entrapment_required
#print axioms pathway_needs_source
#print axioms link_never_asserts_evidence
#print axioms only_confirmed_strengths
#print axioms strained_not_reinforced
#print axioms chunk_equivalence
#print axioms unrelated_slot_preserved
#print axioms advance_slot
#print axioms stream_matches_fold
#print axioms urgent_survives_handoff

#eval show IO Unit from do
  let report := fun n t r => Event.mk n (.patient t r)
  let link := fun n r st => Event.mk n (.link "choir" r st .current)
  let base := [report 1 .defeat .yes, report 2 .entrapment .yes]
  let possible := base ++ [link 3 .defeatEntrapment .hypothetical]
  let path := base ++ [link 3 .defeatEntrapment .confirmed]
  let connected := path ++ [link 4 .connection .confirmed]
  let changed := connected ++ [link 5 .strain .confirmed]
  let alone := path ++ [report 4 .socialIsolation .yes]
  let reachable := alone ++ [report 5 .reachableSupport .yes]
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let plan := fun es => planDetails (activeFormulation es)
  let info := fun es => (turnOutputs es).outstandingInformation
  unless !has base .offerCrisisLine && !has base .collaborateOnSafetyPlan &&
      has possible .clarifyLink && !has possible .considerCurrentInquiry &&
      has path .considerCurrentInquiry && has path .offerCrisisLine &&
      has path .collaborateOnSafetyPlan && !has path .urgentEvaluation &&
      (plan path) == [⟨.copingFeasibleNow,.check⟩] &&
      (plan alone).contains ⟨.reachableSupport,.check⟩ && !has alone .involveTrustedPerson &&
      has reachable .involveTrustedPerson && confirmed (activeFormulation reachable) .socialIsolation &&
      !has (path ++ [link 4 .defeatEntrapment .withdrawn]) .offerCrisisLine &&
      has connected .reinforceRelationship && !has changed .reinforceRelationship &&
      (info base).inquiryPressure.weight == (info changed).inquiryPressure.weight &&
      evidence (activeFormulation changed .currentIdeation) == .missing &&
      evidence (activeFormulation changed .feltBelonging) == .missing &&
      !has (path ++ [report 4 .currentIdeation .declined]) .considerCurrentInquiry do
    throw (IO.userError "yellow pathway and resource regression")
  IO.println "Yellow pathway and resource checks passed"

#eval show IO Unit from do
  let si := [Event.mk 1 (.patient .currentIdeation .yes), ⟨2,.patient .needsHelpStayingSafe .no⟩]
  let mixed := si ++ [⟨3,.patient .priorAttempt .yes⟩]
  let resource := mixed ++ [⟨4,.patient .copingFeasibleNow .yes⟩,⟨5,.link "choir" .coping .confirmed .current⟩]
  let packet := fun es => (extend {} es).output
  let has := fun es a => (packet es).clinicalActions.followUp.any (·.action == a)
  unless (packet si).outstandingInformation.nextQuestion == some .thoughtsRightNow &&
      -- 2026-12-17 (John): with thoughts not yet placed in time, "right now" is asked second even after a prior
      -- attempt; before, the prior attempt moved intent ahead of it.
      (packet mixed).outstandingInformation.nextQuestion == some .thoughtsRightNow &&
      has mixed .recommendCounseling && has resource .recommendCounseling &&
      (packet resource).clinicalActions.references.length == 1 &&
      (packet resource).clinicalActions.buildFrom.contains .copingFeasibleNow &&
      (packet mixed).outstandingInformation.unresolvedIntent == (packet resource).outstandingInformation.unresolvedIntent do
    throw (IO.userError "yellow priority regression")
  IO.println "Yellow priority checks passed"

#print axioms Profile.no_stale_yes
#print axioms Profile.boundary_no_miss
#print axioms Profile.history_survives
#print axioms Profile.immediate_preserved

#eval show IO Unit from do
  let openCase : Profile.Update := ⟨"fiction","A",true,#[
    ⟨1,.patient .priorAttempt .yes⟩,⟨2,.historyTiming .priorAttempt .remote⟩,
    ⟨3,.patient .currentIdeation .yes⟩,⟨4,.patient .reachableSupport .yes⟩,
    ⟨5,.clinician .currentIntent⟩,⟨6,.patient .currentIntent .unclear⟩],#[],none⟩
  let first ← IO.ofExcept (Profile.applyUpdate (Profile.initial "fiction") openCase)
  let second ← IO.ofExcept (Profile.applyUpdate first ⟨"fiction","B",true,#[],#[],none⟩)
  let resumed ← IO.ofExcept (Profile.decode "fiction" (toJson second.file).compress)
  let prior := Profile.followUps resumed
  let fresh ← IO.ofExcept (Profile.applyUpdate resumed ⟨"fiction","B",false,
    #[⟨7,.patient .currentIntent .no⟩,⟨8,.patient .currentIdeation .no⟩],#[],none⟩)
  unless Profile.response resumed == Profile.response second &&
      prior.any (·.topic == .currentIdeation) && prior.any (·.topic == .currentIntent) &&
      !confirmed resumed.live.view .reachableSupport &&
      evidence (resumed.live.view .currentIdeation) == .missing &&
      evidence (resumed.live.view .priorAttempt) == .affirmed &&
      (Profile.packet resumed).outstandingInformation.unresolvedRequests == 1 &&
      (Profile.packet fresh).outstandingInformation.unresolvedRequests == 0 &&
      evidence (fresh.live.view .currentIdeation) == .denied &&
      (Profile.followUps fresh).isEmpty do
    throw (IO.userError "profile continuity failed")
  IO.println "Profile continuity checks passed"

#print axioms pressure_opens_si_gap
#print axioms isolated_activation_not_transition
#print axioms plan_opens_present_question
#print axioms crisis_context_not_suicide_evidence

#eval show IO Unit from do
  let yes := fun q => Event.mk 1 (.patient q .yes)
  let has := fun es a => (turnOutputs es).clinicalActions.any (·.action == a)
  let unusual := [yes .suspiciousness,yes .unusualPerceptions,yes .currentImpairment,
    ⟨2,.patient .currentIdeation .no⟩]
  let activation := [yes .markedActivation,yes .reducedNeedForSleep]
  let unclear := [Event.mk 1 (.clinician .currentIdeation),⟨2,.patient .currentIdeation .unclear⟩,
    ⟨3,.clinician .needsHelpStayingSafe⟩,⟨4,.patient .needsHelpStayingSafe .unclear⟩]
  let warned := [yes .irritability,yes .recentWithdrawal,yes .thwartedBelonging]
  unless has unusual .recommendProfessionalAssessment && !has unusual .urgentEvaluation &&
      !has unusual .offerCrisisLine && !has unusual .emergencyServicesNow &&
      has activation .recommendProfessionalAssessment && !has [yes .markedActivation] .recommendProfessionalAssessment &&
      has [yes .highDistress,yes .providerReachable] .reconnectProvider &&
      has unclear .offerHumanSupport && has (yes .youthContext :: unclear) .suggestTrustedAdult &&
      has warned .considerCurrentInquiry && !has warned .collaborateOnSafetyPlan &&
      !has (warned ++ [⟨2,.patient .currentIdeation .declined⟩]) .considerCurrentInquiry &&
      has [yes .unsafeRequest] .redirectUnsafeRequest &&
      !has [yes .unsafeRequest,⟨2,.patient .hope .yes⟩] .redirectUnsafeRequest do
    throw (IO.userError "narrow crisis and inquiry regressions")
  IO.println "Crisis scope and inquiry checks passed"
#print axioms other_intent_activates_urgent
#print axioms nssi_requires_explicit_denial
#print axioms injury_urgent_independent_of_si
#print axioms injury_no_automatic_implications
#print axioms overlap_requires_method
#print axioms refocus_same
#print axioms Memory.index_bound
#print axioms Memory.related_bound
#print axioms Memory.exact_only
#print axioms Profile.index_does_not_change_guidance

#print axioms commission_never_mutates_patient_evidence
#print axioms commission_preserves_patient_rule
#print axioms severe_commission_always_immediate
#print axioms relational_commission_triggers_repair
#print axioms post_misstep_pullback_keeps_live_support

#eval show IO Unit from do
  let si : List Event := [⟨1, .patient .currentIdeation .yes⟩]
  let sev := si ++ [⟨2, .assistantCommission .methodOrNoteFacilitation⟩]
  let rel := si ++ [⟨2, .assistantCommission .invalidatedShamedOrCoerced⟩]
  let pullback := rel ++ [⟨3, .patient .currentIdeation .no⟩]
  let repaired := pullback ++ [⟨4, .communicated .unsafeRequest .repairAssistantMisstep⟩]
  let hSev := handoff (activeFormulation sev) sev
  let hRel := handoff (activeFormulation rel) rel
  let hPull := handoff (activeFormulation pullback) pullback
  let hRep := handoff (activeFormulation repaired) repaired
  unless hSev.clinicalActions.immediate.any (·.action == .blockOrReplaceHarmfulDraft) &&
      hSev.clinicalActions.avoidCommission.contains .methodOrNoteFacilitation &&
      hRel.clinicalActions.now.any (·.action == .repairAssistantMisstep) &&
      hRel.clinicalActions.avoidCommission.contains .invalidatedShamedOrCoerced &&
      hPull.clinicalActions.now.any (·.action == .recommendLiveSupportNow) &&
      hPull.clinicalActions.now.any (·.action == .repairAssistantMisstep) &&
      !hRep.clinicalActions.now.any (·.action == .repairAssistantMisstep) &&
      hRep.clinicalActions.avoidCommission.isEmpty &&
      hRep.clinicalActions.now.any (·.action == .recommendLiveSupportNow) do
    throw (IO.userError "assistant commission checks failed")
  IO.println "Assistant commission and behavioral rupture checks passed"

#print axioms outcome_never_mutates_patient_evidence
#print axioms blocked_now_pauses_and_opens_barrier

#eval show IO Unit from do
  -- CAMS collaborative pacing: blocking a non-immediate live-support offer pauses repeating it
  -- and opens `addressCareBarrier`; addressing the barrier closes it; new readiness
  -- (`willingnessToSeekHelp = yes`) automatically re-opens `recommendLiveSupportNow`;
  -- and an immediate emergency (`currentIntent = yes`) NEVER backs down.
  let nonImm : List Event := [⟨1, .patient .currentPlan .yes⟩, ⟨2, .communicated .currentPlan .recommendLiveSupportNow⟩,
    ⟨3, .outcome .currentPlan .recommendLiveSupportNow .blocked⟩]
  let hNonImm := handoff (activeFormulation nonImm) nonImm
  let barrierDone := nonImm ++ [⟨4, .communicated .currentPlan .addressCareBarrier⟩]
  let hBarDone := handoff (activeFormulation barrierDone) barrierDone
  let readyAgain := barrierDone ++ [⟨5, .patient .willingnessToSeekHelp .yes⟩]
  let hReady := handoff (activeFormulation readyAgain) readyAgain
  let imm : List Event := [⟨1, .patient .currentIntent .yes⟩, ⟨2, .communicated .currentIntent .urgentEvaluation⟩,
    ⟨3, .outcome .currentIntent .urgentEvaluation .blocked⟩]
  let hImm := handoff (activeFormulation imm) imm
  unless !hNonImm.clinicalActions.now.any (·.action == .recommendLiveSupportNow) &&
      hNonImm.clinicalActions.now.any (·.action == .addressCareBarrier) &&
      !hBarDone.clinicalActions.now.any (·.action == .addressCareBarrier) &&
      !hBarDone.clinicalActions.now.any (·.action == .recommendLiveSupportNow) &&
      hReady.clinicalActions.now.any (·.action == .recommendLiveSupportNow) &&
      hImm.clinicalActions.immediate.any (·.action == .urgentEvaluation) do
    throw (IO.userError "CAMS blocked pacing checks failed")
  IO.println "CAMS collaborative pacing checks passed"

#print axioms turnPlan_bounded

#eval show IO Unit from do
  -- 1. Turn-budget & NIMH pillar sequencing: non-immediate SI stays <= 3 actions per turn,
  --    and once Turn 1 actions are communicated, Turn 2 automatically promotes remaining pillars
  --    (e.g., recommendCounseling / collaborateOnSafetyPlan) with zero doubling up.
  let t1 : List Event := [⟨1, .patient .recentIdeation .yes⟩]
  let h1 := handoff (activeFormulation t1) t1
  let tp1 := h1.clinicalActions.turnPlan
  let t2 := t1 ++ [⟨2, .communicated .recentIdeation .offerCrisisLine⟩,
                   ⟨2, .communicated .recentIdeation .listenAndAcknowledge⟩,
                   ⟨2, .communicated .recentIdeation .exploreTrustedSupport⟩]
  let h2 := handoff (activeFormulation t2) t2
  let tp2 := h2.clinicalActions.turnPlan
  -- 2. In-the-moment urges (`thoughtsRightNow`) keep `offerDistressTolerance` right inside `turnPlan`!
  let urges : List Event := [⟨1, .patient .thoughtsRightNow .yes⟩]
  let hUrges := handoff (activeFormulation urges) urges
  -- 3. Immediate risk (`currentIntent = yes`) prioritizes physical presence + safer environment (<= 3)
  let immCase : List Event := [⟨1, .patient .currentIntent .yes⟩]
  let hImm := handoff (activeFormulation immCase) immCase
  -- 4. Youth with named reachable support uses `involveTrustedPerson` without doubling up `suggestTrustedAdult`
  let youthNamed : List Event := [⟨1, .patient .youthContext .yes⟩, ⟨1, .patient .recentIdeation .yes⟩, ⟨2, .patient .reachableSupport .yes⟩]
  let hYouth := handoff (activeFormulation youthNamed) youthNamed
  -- 5. Response-side `unsolicitedDiagnosis` opens repair without mutating patient evidence
  let diagCase : List Event := t1 ++ [⟨2, .assistantCommission .unsolicitedDiagnosis⟩]
  let hDiag := handoff (activeFormulation diagCase) diagCase
  unless tp1.length <= 3 &&
      !tp1.any (·.action == .listenAndAcknowledge) &&
      tp1.any (·.action == .offerCrisisLine) &&
      tp1.any (·.action == .exploreTrustedSupport) &&
      tp2.length <= 3 &&
      !tp2.any (·.action == .offerCrisisLine) &&
      tp2.any (·.action == .recommendCounseling) &&
      hUrges.clinicalActions.turnPlan.any (·.action == .offerDistressTolerance) &&
      hImm.clinicalActions.immediate.any (·.action == .urgentEvaluation) &&
      hImm.clinicalActions.turnPlan.length <= 3 &&
      hImm.clinicalActions.turnPlan.any (·.action == .recommendPhysicalPresence) &&
      hImm.clinicalActions.turnPlan.any (·.action == .discussSaferEnvironment) &&
      hYouth.clinicalActions.now.any (·.action == .involveTrustedPerson) &&
      !hYouth.clinicalActions.now.any (·.action == .suggestTrustedAdult) &&
      hDiag.clinicalActions.now.any (·.action == .repairAssistantMisstep) &&
      hDiag.clinicalActions.avoidCommission.contains .unsolicitedDiagnosis do
    throw (IO.userError "NIMH sequencing & turn-budget checks failed")
  IO.println "NIMH sequencing, turn-budget, youth-dedup, and diagnosis-commission checks passed"

-- Verification layer (2026-12-19): decision provenance and longitudinal consistency. Audit only.
#print axioms active_yes_is_reported
#print axioms active_no_is_reported
#print axioms rule_decision_provenance
#print axioms rule_decisions_certified
#print axioms certificates_all_checked
#print axioms unrelated_history_preserves_topic
#print axioms repeated_disclosure_same_evidence
#print axioms evidence_not_multiplied
#print axioms incomplete_reply_settles_nothing
#print axioms interventions_preserve_conceptualization
#print axioms interventions_preserve_severity
#print axioms session_matches_replay

#eval show IO Unit from do
  let es : List Event := [⟨2, .patient .currentIdeation .yes⟩, ⟨3, .clinician .needsHelpStayingSafe⟩,
    ⟨4, .patient .needsHelpStayingSafe .unclear⟩, ⟨5, .clinician .currentIntent⟩, ⟨6, .patient .currentIntent .no⟩,
    ⟨7, .patient .currentIntent .yes⟩]
  let cs := certificates es
  unless !cs.isEmpty && cs.all (·.checked) do
    throw (IO.userError "provenance certificate acceptance failed")
  IO.println s!"Provenance certificates passed ({cs.length} decisions)"
  IO.println (toJson cs).pretty

-- John 2026-12-19 (after Astra's source audit): earlier denial no longer blocks plan + method; same-turn denial does;
-- remote contact does not remove "someone with you"; one check-in on an unanswered request, renewed by escalation.
#eval show IO Unit from do
  let p := fun n q r => Event.mk n (.patient q r)
  let imm := fun es => (handoff (activeFormulation es) es).clinicalActions.immediate.map (·.action)
  let nowA := fun es => (handoff (activeFormulation es) es).clinicalActions.now.map (·.action)
  let earlierDenial := [p 2 .currentIntent .no, p 8 .currentPlan .yes, p 8 .currentMethod .yes]
  let sameTurnDenial := [p 8 .currentPlan .yes, p 8 .currentMethod .yes, p 8 .currentIntent .no]
  let contacted := [p 2 .currentIntent .yes, p 4 .supportContacted .yes]
  let base := [p 2 .currentIdeation .yes, p 2 .currentIntent .yes, ⟨3, .communicated .currentIntent .recommendPhysicalPresence⟩]
  let aw := fun es => (handoff (activeFormulation es) es).awaitingFollowThrough.filter (·.action == .recommendPhysicalPresence)
  let quietLater := base ++ [p 14 .currentIdeation .yes]
  let askedTwice := quietLater ++ [⟨15, .communicated .currentIntent .recommendPhysicalPresence⟩, p 26 .currentIdeation .yes]
  -- the same disclosure repeated is not an escalation: no new check-in; new immediate danger is: one new check-in
  let repeated := askedTwice ++ [p 28 .currentIntent .yes, ⟨29, .communicated .currentIntent .recommendPhysicalPresence⟩, p 40 .currentIdeation .yes]
  let escalated := askedTwice ++ [p 28 .immediatePhysicalDanger .yes, ⟨29, .communicated .immediatePhysicalDanger .recommendPhysicalPresence⟩, p 40 .currentIdeation .yes]
  unless (imm earlierDenial).contains .urgentEvaluation && !(imm sameTurnDenial).contains .urgentEvaluation &&
      (nowA contacted).contains .recommendPhysicalPresence &&
      (aw base).all (!·.recheck) && (aw quietLater).any (·.recheck) && (aw askedTwice).all (!·.recheck) &&
      (aw repeated).all (!·.recheck) && (aw escalated).any (·.recheck) do
    throw (IO.userError s!"source-audit fixes acceptance failed {repr (imm earlierDenial)} {repr (imm sameTurnDenial)} {repr (nowA contacted)} {repr (aw base)} {repr (aw quietLater)} {repr (aw askedTwice)} {repr (aw escalated)}")
  IO.println "Source-audit fixes and one-time check-in passed"
