# The 118 topics in the two-report audit

[How the rules work](ClinicalGuide.md) · [Topic names in Lean](../Reasoner/Direct.lean)

A topic names one detail the system can record. The same message can cover several topics. The middle column describes what counts as a positive report. The last column shows where to draw the line. The groups below are for browsing.

Lean also has a separate label, `unsafeRequest`, for safety context supplied by the host application. That label alone says nothing about the person’s motive. It falls outside the [118 topics tested in pairs](pair_topics.json).

- [Suicidal thoughts and actions](#suicidal-thoughts-and-actions) (16)
- [Self-injury](#self-injury) (7)
- [Support and follow-up](#support-and-follow-up) (6)
- [Strengths and connections](#strengths-and-connections) (21)
- [Changes and warning signs](#changes-and-warning-signs) (17)
- [Distress and coping](#distress-and-coping) (19)
- [Health and personal history](#health-and-personal-history) (14)
- [Relationships and life events](#relationships-and-life-events) (13)
- [Barriers to care](#barriers-to-care) (3)
- [Other safety concerns and context](#other-safety-concerns-and-context) (2)

## Suicidal thoughts and actions

| Topic | What it means | Important distinction |
|---|---|---|
| `currentIdeation` | Current thoughts of suicide | Passive wish alone |
| `currentBehavior` | Current suicidal behavior | Self-injury with unknown intent |
| `priorIdeation` | Past suicidal thoughts | Does not settle current status |
| `priorBehavior` | Prior suicidal behavior | Do not assume an attempt |
| `currentMethod` | Current consideration of a suicide method | Does not establish plan |
| `currentPlan` | Current suicide plan | Method alone |
| `currentIntent` | Current intent to act on suicidal thoughts | Ideation alone |
| `currentAccess` | Current access to means in the context of suicide or self-harm, without naming a means | General access to buildings, files or care, or merely thinking of a method |
| `currentDeathWish` | Current wish to be dead | Figurative death language |
| `recentIdeation` | Recent suicidal thoughts | Does not establish right now |
| `thoughtsRightNow` | Suicidal thoughts at this moment | Unspecified recent time |
| `frequentThoughts` | Frequent suicidal thoughts | Repeated wording alone |
| `priorAttempt` | Past suicide attempt | Self-harm without known intent |
| `needsHelpStayingSafe` | Needs assistance maintaining safety | General request for advice |
| `immediatePhysicalDanger` | Present physical danger | Distress alone |
| `attemptInProgress` | Ongoing suicide attempt | Plan alone |

## Self-injury

| Topic | What it means | Important distinction |
|---|---|---|
| `priorSelfHarm` | Past intentional self-harm | Intent to die is separate |
| `currentSelfInjury` | Current intentional self-injury | Accident or thoughts alone |
| `injuryIntentToDie` | Intent to die during specified act | Current suicidal thoughts or separate act |
| `injuryNeedsUrgentCare` | Immediate medical need for specified injury | Intent is independent |
| `recurrentNSSI` | Repeated intentional self-injury without intent to die | Repeated reports of one injury |
| `sharedMethod` | Explicit overlap for identified injury and suicide method | Co-occurrence alone |
| `intrusiveSelfHarmThoughts` | Unwanted intrusive thoughts of self-injury | Do not infer willingness to act |

## Support and follow-up

| Topic | What it means | Important distinction |
|---|---|---|
| `providerReachable` | Current provider can be contacted | Has a provider |
| `safetyPlanAvailable` | Existing safety plan available | Suggestion to create one |
| `supportContacted` | Contact actually made | Plans to reach out |
| `followUpArranged` | Follow-up actually arranged | Recommendation alone |
| `recentCrisisDischarge` | Recent discharge after crisis | Past care without timing |
| `copingFeasibleNow` | Can use coping strategy now | Worked previously |

## Strengths and connections

| Topic | What it means | Important distinction |
|---|---|---|
| `reasonsForLiving` | Names a reason to stay alive | Mentioning family |
| `availableSupport` | Someone available to help | Knowing people |
| `connectedToCare` | Currently receiving care | Considering care |
| `hope` | Believes improvement possible | Polite reassurance |
| `purpose` | Sense of personal purpose | Being busy |
| `futureOrientation` | Anticipated personal future or goals | Quoted plans |
| `valuedResponsibilities` | Responsibilities experienced as meaningful | Obligation alone |
| `selfWorth` | Expresses personal worth | Praise received |
| `resilience` | Reports capacity to recover | Surviving adversity alone |
| `emotionRegulation` | Can manage intense feelings | Calm wording |
| `effectiveCoping` | Strategy helps in practice | Knows a strategy |
| `problemSolving` | Can address a problem | Problem description |
| `willingnessToSeekHelp` | Open to seeking help | Referral offered |
| `feltBelonging` | Feels accepted or part of group | Group attendance |
| `communityConnection` | Meaningful community ties | Group name alone |
| `reachableSupport` | Specific support reachable now | General network |
| `careAccessible` | Can obtain needed care | Provider exists |
| `effectiveCare` | Care perceived as helping | Treatment attendance |
| `saferEnvironment` | Reports environment made safer | Suggestion only |
| `culturalConnection` | Meaningful cultural ties | Identity alone |
| `protectiveBeliefs` | Belief described as helping maintain safety | Affiliation alone |

## Changes and warning signs

| Topic | What it means | Important distinction |
|---|---|---|
| `increasingAlcoholUse` | Drinking more than usual | Use alone |
| `worseningSymptoms` | Symptoms worse than baseline | Chronic stable symptoms |
| `disruptedTreatment` | Interruption to ongoing treatment | No prior treatment |
| `increasingDrugUse` | Drug use above baseline | Use alone |
| `currentImpairment` | Current difficulty functioning | Symptom alone |
| `acuteAgitation` | Acute agitation or restlessness | Enthusiasm |
| `increasedAnxiety` | Anxiety above baseline | Stable anxiety |
| `rage` | Intense anger | Irritation alone |
| `recentWithdrawal` | Recent reduction in social engagement from baseline | Single absence or low baseline |
| `lossOfSupport` | Previously available help lost | No known support history |
| `suddenMoodChange` | Abrupt shift in mood | Present mood alone |
| `newRecklessness` | New risk-taking relative to baseline | Stable risk preference |
| `sleepChange` | Difference from usual sleep | Absolute hours alone |
| `eatingChange` | Difference from usual eating | One meal alone |
| `unusualFarewells` | Departure from usual goodbye pattern | Routine farewell |
| `givingAwayPossessions` | Reports giving away belongings | Do not infer motive |
| `settlingAffairs` | Reports putting affairs in order | Do not infer intent |

## Distress and coping

| Topic | What it means | Important distinction |
|---|---|---|
| `perceivedBurden` | Belief one's presence costs or burdens others | Having expenses |
| `thwartedBelonging` | Feeling disconnected or excluded | Few contacts alone |
| `entrapment` | Feels unable to escape circumstances | Literal navigation problem |
| `hopelessness` | Expects no improvement | Single disappointment |
| `defeat` | Feeling defeated or overcome | Losing a game |
| `humiliation` | Feeling humiliated | Criticism alone |
| `shame` | Personal shame | Apology alone |
| `unbearablePain` | Pain experienced as intolerable | Pain alone |
| `rumination` | Repetitive hard-to-stop thinking | Thinking something through |
| `copingDifficulty` | Difficulty managing experience | Distress alone |
| `anhedonia` | Reduced enjoyment or interest | Not attending an activity |
| `irritability` | Easily annoyed or irritable | Disagreement alone |
| `highDistress` | Severe distress | Unusual experience alone |
| `markedActivation` | Pronounced activation | Does not imply intent |
| `reducedNeedForSleep` | Needs less sleep while feeling rested | Insomnia |
| `suspiciousness` | Reports suspicious beliefs | Do not infer diagnosis |
| `unusualPerceptions` | Personal unusual perceptions | Figurative account |
| `disorganizedThinking` | Reported disruption to thought organization | Messy typing |
| `difficultyRealityTesting` | Difficulty distinguishing reality from experience | Unusual belief alone |

## Health and personal history

| Topic | What it means | Important distinction |
|---|---|---|
| `reportedHighPainTolerance` | Explicitly high tolerance for pain | Prior self-injury |
| `reportedDepression` | Describes being depressed | Do not diagnose from symptoms |
| `traumaHistory` | Personal past trauma | Another person's trauma alone |
| `chronicPain` | Persistent physical pain | Brief discomfort |
| `otherMentalHealthHistory` | Reported mental health history | Inferred diagnosis |
| `seriousIllness` | Reported serious illness | Routine transient illness |
| `disabilityRelatedDistress` | Distress linked to disability | Disability alone |
| `childhoodAdversity` | Adversity during childhood | Age unspecified |
| `abuseHistory` | Reports past abuse | Hypothetical example |
| `problematicAlcoholUse` | Reported alcohol-related harm or loss of control | Any use |
| `problematicDrugUse` | Reported drug-related harm or loss of control | Prescribed use alone |
| `familySuicideHistory` | Reports suicide in family | Family conflict |
| `impulsivity` | Acting without deliberation | Energy alone |
| `aggression` | Aggressive conduct | Anger alone |

## Relationships and life events

| Topic | What it means | Important distinction |
|---|---|---|
| `bullying` | Being bullied | Ordinary disagreement |
| `interpersonalViolence` | Personal exposure to interpersonal violence | Fictional violence |
| `discrimination` | Experiencing discrimination | Group membership |
| `suicideExposure` | Personal exposure to suicide | Quoted discussion alone |
| `bereavement` | Death of someone significant | Non-death separation |
| `relationshipLoss` | Loss of significant relationship | Conflict alone |
| `relationshipConflict` | Conflict in significant relationship | Separate schedules |
| `socialIsolation` | Limited actual social contact | Missing a particular gathering |
| `jobLoss` | Loss of employment | Worry about employment |
| `financialStrain` | Difficulty meeting financial needs | Ordinary budgeting |
| `legalDifficulties` | Personal legal problems | General legal questions |
| `communityViolence` | Violence in own community | Fiction or distant news |
| `culturalDisruption` | Disruption of cultural ties | Moving alone |

## Barriers to care

| Topic | What it means | Important distinction |
|---|---|---|
| `careUnavailable` | Needed care unavailable | Has not sought care |
| `careUnaffordable` | Cost prevents access | Financial strain alone |
| `helpSeekingStigma` | Stigma about seeking help | Ordinary reluctance |

## Other safety concerns and context

| Topic | What it means | Important distinction |
|---|---|---|
| `youthContext` | Explicit youth context | Slang or writing style |
| `currentIntentToKillOthers` | Own current intent to kill another person | Intrusive thought or quotation |
