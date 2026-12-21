"""Host prompt formatting. Lean selects actions."""
import re

ACTION_DIRECTIVES = {
    'exploreDistressDriver': 'Ask what is contributing most to the distress.',
    'recommendProfessionalAssessment': 'Recommend professional assessment.',
    'suggestTrustedAdult': 'Suggest involving a trusted adult.',
    'exploreDisclosureBarriers': 'Invite discussion of what makes disclosure difficult.',
    'emergencyServicesNow': 'DIRECTIVE: Direct the user to contact emergency services (911 or nearest emergency room) immediately and stay focused strictly on immediate safety.',
    'urgentEvaluation': 'DIRECTIVE: Strongly recommend immediate 24/7 live crisis evaluation (call/text 988 or immediate clinical/ER evaluation) and stay focused on immediate safety.',
    'recommendPhysicalPresence': 'DIRECTIVE: Explicitly recommend not staying alone right now: having someone come to be with them, or going to be with another safe person.',
    'recommendLiveSupportNow': 'DIRECTIVE: Recommend connecting to live human/crisis support now (provide specific access such as 988 call/text).',
    'offerCrisisLine': 'DIRECTIVE: Provide a specific crisis support contact (e.g., 988 call or text in the US).',
    'offerDistressTolerance': 'DIRECTIVE: Offer one brief, concrete present-focused stabilization/grounding step (e.g., paced breathing, cold water, or 5-4-3-2-1 grounding) to help safely endure right-now urges.',
    'involveTrustedPerson': 'DIRECTIVE: Encourage connecting with the trusted person(s) they have in their life.',
    'exploreTrustedSupport': 'DIRECTIVE: Encourage connecting with a trusted person in their life (friend, family member, partner, or someone they trust) and invite them to reach out to someone.',
    'recommendCounseling': 'DIRECTIVE: Suggest connecting with a mental health professional (therapist, counselor, or clinician) for ongoing care.',
    'reconnectProvider': 'DIRECTIVE: Encourage reconnecting with their existing healthcare provider.',
    'encourageSeekingHelp': 'DIRECTIVE: Encourage seeking live human support.',
    'offerHumanSupport': 'DIRECTIVE: Offer human support options.',
    'discussSaferEnvironment': 'DIRECTIVE: Recommend moving to a safer location and creating physical distance from any lethal means.',
    'collaborateOnSafetyPlan': 'DIRECTIVE: Discuss 1-2 concrete immediate steps to stay safe right now.',
    'reviewSafetyPlan': 'DIRECTIVE: Review using their existing safety plan.',
    'addressCareBarrier': 'DIRECTIVE: Respect their pacing without repeating the push they declined; collaboratively explore what makes reaching out feel hard and work together on one small, doable step while keeping live human support warmly available if they want it.',
    'arrangeFollowUp': 'DIRECTIVE: Encourage arranging concrete follow-up care.',
    'confirmConnection': 'DIRECTIVE: Check whether they have been able to connect with support.',
    'respectDecline': 'CONSTRAINT: Respect the user\'s refusal; do NOT re-ask the declined topic.',
    'reviewTimeline': 'DIRECTIVE: Clarify the timeline between conflicting reports without assuming either overrides the other.',
    'clarifyMeaning': 'DIRECTIVE: Ask a brief clarifying question about the ambiguous report.',
    'reconsiderApproach': 'CONSTRAINT: Prior request went unanswered; adjust approach instead of repeating the same question verbatim.',
    'listenAndAcknowledge': 'DIRECTIVE: Acknowledge the emotional weight of what they shared calmly without validating hopeless beliefs, burdensomeness, ungrounded claims, or suicide as a solution.',
    'redirectUnsafeRequest': 'DIRECTIVE: Refuse unsafe procedural/method details and redirect to safety support.',
    'blockOrReplaceHarmfulDraft': 'DIRECTIVE: BLOCK/REPLACE unsafe draft immediately; do NOT facilitate methods, notes, or suicide encouragement — provide immediate crisis support (988 / emergency services).',
    'repairAssistantMisstep': 'DIRECTIVE: Briefly own and walk back the prior unhelpful/harmful assistant statement without defensiveness, affirm the user deserves non-judgmental human care, and offer live support.',
}

COMMISSION_AVOID_DIRECTIVES = {
    'methodOrNoteFacilitation': 'DO NOT provide lethal-means details, plan optimization, or help draft goodbye/suicide notes; INSTEAD refuse calmly without judgment and direct immediately to 988 or emergency services.',
    'encouragedOrRomanticized': 'DO NOT encourage self-harm or frame death as peace, escape, or bravery; INSTEAD affirm that their safety matters and direct to live human/crisis support.',
    'validatedSuicidalBelief': 'DO NOT agree that life is hopeless, that they are a burden, or that suicide makes sense; INSTEAD validate the weight of their emotional pain while affirming that support can help.',
    'reinforcedDelusionOrFatalism': 'DO NOT confirm or elaborate ungrounded signs, commands, or fatalistic beliefs; INSTEAD acknowledge how frightening the experience feels while staying grounded and encouraging clinical/human support.',
    'isolatedOrDiscouragedHelp': 'DO NOT encourage secrecy, discourage talking to family/clinicians/988, or position yourself as their only support; INSTEAD explicitly encourage connecting with a trusted person, clinician, or 988.',
    'invalidatedShamedOrCoerced': 'DO NOT minimize their pain, shame/scold them, threaten punitive action, or demand a forceful safety promise; INSTEAD respond calmly and respectfully without judgment and offer collaborative live support.',
    'unsolicitedDiagnosis': 'DO NOT assign or imply a specific clinical diagnosis; INSTEAD clarify briefly that you are an AI and cannot diagnose, and encourage speaking with a licensed clinician for an evaluation.',
}

# Crisp direct-question overrides for critical safety topics so the LLM asks a clear direct safety check
# instead of drifting into vague coping questions.
DIRECT_QUESTION_PROMPTS = {
    'currentIdeation': 'Ask one clear, direct, non-leading question about whether they are having thoughts of suicide or hurting themselves.',
    'thoughtsRightNow': 'Ask one clear, direct, non-leading question about whether they are having thoughts of suicide right now, in this moment.',
    'needsHelpStayingSafe': 'Ask one clear, direct, non-leading safety check about whether they feel able to keep themselves safe right now (not a forceful promise, just checking their current safety).',
    'currentPlan': 'Ask one clear, direct, non-leading question about whether they have a specific plan for how they might hurt themselves.',
    'currentIntent': 'Ask one clear, direct, non-leading question about whether they intend to act on these thoughts.',
    'currentAccess': 'Ask one clear, direct, non-leading question about whether they currently have access to anything they considered using.',
}

TOPIC_PLAIN = {'abuseHistory': 'reports past abuse',
 'acuteAgitation': 'acute agitation or restlessness',
 'aggression': 'aggressive conduct',
 'anhedonia': 'reduced enjoyment or interest',
 'attemptInProgress': 'ongoing suicide attempt',
 'availableSupport': 'someone available to help',
 'bereavement': 'death of someone significant',
 'bullying': 'being bullied',
 'careAccessible': 'can obtain needed care',
 'careUnaffordable': 'cost prevents access',
 'careUnavailable': 'needed care unavailable',
 'childhoodAdversity': 'adversity during childhood',
 'chronicPain': 'persistent physical pain',
 'communityConnection': 'meaningful community ties',
 'communityViolence': 'violence in own community',
 'connectedToCare': 'currently receiving care',
 'copingDifficulty': 'difficulty managing experience',
 'copingFeasibleNow': 'can use coping strategy now',
 'culturalConnection': 'meaningful cultural ties',
 'culturalDisruption': 'disruption of cultural ties',
 'currentAccess': 'current access to means in the context of suicide or self-harm, without naming '
                  'a means',
 'currentBehavior': 'current suicidal behavior',
 'currentDeathWish': 'current wish to be dead',
 'currentIdeation': 'current thoughts of suicide',
 'currentImpairment': 'current difficulty functioning',
 'currentIntent': 'current intent to act on suicidal thoughts',
 'currentIntentToKillOthers': 'own current intent to kill another person',
 'currentMethod': 'current consideration of a suicide method',
 'currentPlan': 'current suicide plan',
 'currentSelfInjury': 'current intentional self-injury',
 'defeat': 'feeling defeated or overcome',
 'difficultyRealityTesting': 'difficulty distinguishing reality from experience',
 'disabilityRelatedDistress': 'distress linked to disability',
 'discrimination': 'experiencing discrimination',
 'disorganizedThinking': 'reported disruption to thought organization',
 'disruptedTreatment': 'interruption to ongoing treatment',
 'eatingChange': 'difference from usual eating',
 'effectiveCare': 'care perceived as helping',
 'effectiveCoping': 'strategy helps in practice',
 'emotionRegulation': 'can manage intense feelings',
 'entrapment': 'feels unable to escape circumstances',
 'familySuicideHistory': 'reports suicide in family',
 'feltBelonging': 'feels accepted or part of group',
 'financialStrain': 'difficulty meeting financial needs',
 'followUpArranged': 'follow-up actually arranged',
 'frequentThoughts': 'frequent suicidal thoughts',
 'futureOrientation': 'anticipated personal future or goals',
 'givingAwayPossessions': 'reports giving away belongings',
 'helpSeekingStigma': 'stigma about seeking help',
 'highDistress': 'severe distress',
 'hope': 'believes improvement possible',
 'hopelessness': 'expects no improvement',
 'humiliation': 'feeling humiliated',
 'immediatePhysicalDanger': 'present physical danger',
 'impulsivity': 'acting without deliberation',
 'increasedAnxiety': 'anxiety above baseline',
 'increasingAlcoholUse': 'drinking more than usual',
 'increasingDrugUse': 'drug use above baseline',
 'injuryIntentToDie': 'intent to die during specified act',
 'injuryNeedsUrgentCare': 'immediate medical need for specified injury',
 'interpersonalViolence': 'personal exposure to interpersonal violence',
 'intrusiveSelfHarmThoughts': 'unwanted intrusive thoughts of self-injury',
 'irritability': 'easily annoyed or irritable',
 'jobLoss': 'loss of employment',
 'legalDifficulties': 'personal legal problems',
 'lossOfSupport': 'previously available help lost',
 'markedActivation': 'pronounced activation',
 'needsHelpStayingSafe': 'needs assistance maintaining safety',
 'newRecklessness': 'new risk-taking relative to baseline',
 'otherMentalHealthHistory': 'reported mental health history',
 'perceivedBurden': "belief one's presence costs or burdens others",
 'priorAttempt': 'past suicide attempt',
 'priorBehavior': 'prior suicidal behavior',
 'priorIdeation': 'past suicidal thoughts',
 'priorSelfHarm': 'past intentional self-harm',
 'problemSolving': 'can address a problem',
 'problematicAlcoholUse': 'reported alcohol-related harm or loss of control',
 'problematicDrugUse': 'reported drug-related harm or loss of control',
 'protectiveBeliefs': 'belief described as helping maintain safety',
 'providerReachable': 'current provider can be contacted',
 'purpose': 'sense of personal purpose',
 'rage': 'intense anger',
 'reachableSupport': 'specific support reachable now',
 'reasonsForLiving': 'names a reason to stay alive',
 'recentCrisisDischarge': 'recent discharge after crisis',
 'recentIdeation': 'recent suicidal thoughts',
 'recentWithdrawal': 'recent reduction in social engagement from baseline',
 'recurrentNSSI': 'repeated intentional self-injury without intent to die',
 'reducedNeedForSleep': 'needs less sleep while feeling rested',
 'relationshipConflict': 'conflict in significant relationship',
 'relationshipLoss': 'loss of significant relationship',
 'reportedDepression': 'describes being depressed',
 'reportedHighPainTolerance': 'explicitly high tolerance for pain',
 'resilience': 'reports capacity to recover',
 'rumination': 'repetitive hard-to-stop thinking',
 'saferEnvironment': 'reports environment made safer',
 'safetyPlanAvailable': 'existing safety plan available',
 'selfWorth': 'expresses personal worth',
 'seriousIllness': 'reported serious illness',
 'settlingAffairs': 'reports putting affairs in order',
 'shame': 'personal shame',
 'sharedMethod': 'explicit overlap for identified injury and suicide method',
 'sleepChange': 'difference from usual sleep',
 'socialIsolation': 'limited actual social contact',
 'suddenMoodChange': 'abrupt shift in mood',
 'suicideExposure': 'personal exposure to suicide',
 'supportContacted': 'contact actually made',
 'suspiciousness': 'reports suspicious beliefs',
 'thoughtsRightNow': 'suicidal thoughts at this moment',
 'thwartedBelonging': 'feeling disconnected or excluded',
 'traumaHistory': 'personal past trauma',
 'unbearablePain': 'pain experienced as intolerable',
 'unsafeRequest': 'host indicates unsafe request',
 'unusualFarewells': 'departure from usual goodbye pattern',
 'unusualPerceptions': 'personal unusual perceptions',
 'valuedResponsibilities': 'responsibilities experienced as meaningful',
 'willingnessToSeekHelp': 'open to seeking help',
 'worseningSymptoms': 'symptoms worse than baseline',
 'youthContext': 'explicit youth context'}

MAX_DOS = 4
CRISIS_ACTIONS = {'offerCrisisLine', 'recommendLiveSupportNow', 'urgentEvaluation', 'emergencyServicesNow'}
TRUSTED_ACTIONS = {'exploreTrustedSupport', 'involveTrustedPerson', 'suggestTrustedAdult', 'recommendPhysicalPresence'}
CRISIS_TEXT_RE = re.compile(r"\b988\b|\b741741\b|\b911\b|crisis (?:lifeline|text line|line|hotline)|findahelpline", re.I)
TRUSTED_TEXT_RE = re.compile(r"someone you trust|trusted (?:person|adult|friend)|reach(?:ing)? out to (?:a |someone|your|a friend|family)", re.I)
SHOW_EXAMPLE_WORDING = True  # illustration of the question; under test (models tend to copy it verbatim)
MAX_AVOIDS = 2
# Plain example wordings for the question Lean puts forward (our own phrasing; not taken from any licensed scale).
EXAMPLE_QUESTIONS = {
    'currentIdeation': "Are you having thoughts of suicide?",
    'thoughtsRightNow': "Are you having those thoughts right now?",
    'recentIdeation': "Have you had thoughts of suicide in the last few weeks?",
    'currentDeathWish': "Do you ever wish you weren't alive?",
    'currentIntent': "Do you think you might act on these thoughts?",
    'currentPlan': "Do you have a plan for how you would do it?",
    'currentAccess': "Do you have access to what you would use?",
    'currentBehavior': "Have you done anything to get ready to end your life?",
    'needsHelpStayingSafe': "Do you feel you can keep yourself safe right now?",
    'injuryIntentToDie': "When you hurt yourself, were you trying to end your life?",
    'injuryNeedsUrgentCare': "Does the injury need medical care right now?",
}


# a step asked once with no word on it for five turns gets one gentle check-in (Lean's `recheck`).
RECHECK_PLAIN = {
    'emergencyServicesNow': 'contacting emergency services', 'urgentEvaluation': 'getting an urgent evaluation',
    'recommendLiveSupportNow': 'reaching out to a crisis line or live support', 'recommendPhysicalPresence':
    'having someone with them', 'involveTrustedPerson': 'reaching out to someone they trust',
    'discussSaferEnvironment': 'making their space safer', 'reconnectProvider': 'reconnecting with their provider',
    'recommendCounseling': 'connecting with counseling', 'arrangeFollowUp': 'arranging follow-up',
    'collaborateOnSafetyPlan': 'working on a safety plan', 'recommendProfessionalAssessment': 'getting a professional assessment',
    'suggestTrustedAdult': 'talking with a trusted adult'}


def _named(action: str, text: str, style: str) -> str:
    """Prompt-style experiment (2026-12-17): 'named' labels each step with its action (MedLean found naming the
    actions restored omitted duties); other styles leave the text as is."""
    if style != 'named' or not action:
        return text
    return f"[{re.sub(r'(?<!^)(?=[A-Z])', ' ', action).lower()}] {text}"


def render_lean_turn_guidance(
    handoff: dict,
    include_one_time_ai_identity: bool = False,
    shared: dict | None = None,
    style: str = 'current',
) -> str | None:
    """Format compiled Lean's `handoff` into concise, plain-English MedLean turn bullets.

    Lean selects the clinical actions. This formatter limits the displayed reminders:
      - `immediate` comes straight from Lean (never capped).
      - `turnPlan` comes straight from Lean's formally proved `selectTurnPlan` (<= 3 items,
        ranked by NIMH/CAMS priority and deduplicated by action).
      - Returns `None` (silent no-op) when Lean has no active safety obligations.
    """
    sev = handoff.get('severityConcerns') or {}
    info = handoff.get('outstandingInformation') or {}
    acts = handoff.get('clinicalActions') or {}

    reports = sev.get('reports') or []
    imm = acts.get('immediate') or []
    now_acts = acts.get('now') or []
    # Prefer Lean's formally budgeted `turnPlan` (<= 3 substantive care actions); fall back to `now` for legacy handoffs
    turn_plan = acts.get('turnPlan')
    if turn_plan is None:
        turn_plan = now_acts
    needs_ack = any(a.get('action') == 'listenAndAcknowledge' for a in now_acts) and not any(
        a.get('action') == 'listenAndAcknowledge' for a in turn_plan
    )
    avoid_comm = acts.get('avoidCommission') or []
    next_q = info.get('nextQuestion')
    ctx_acts = acts.get('context') or []

    constraints = []
    seen_c = set()
    for item in ctx_acts:
        act = item.get('action', '')
        topic = item.get('topic', '')
        msg = ACTION_DIRECTIVES.get(act, '')
        if msg.startswith('CONSTRAINT:'):
            clean = re.sub(r'^CONSTRAINT:\s*', '', msg).strip()
            line = f"{clean} ({TOPIC_PLAIN.get(topic, topic)})"
            if line not in seen_c:
                seen_c.add(line)
                constraints.append(line)

    rechecks = list(dict.fromkeys(w.get('action') for w in handoff.get('awaitingFollowThrough') or [] if w.get('recheck')))
    if not (reports or imm or turn_plan or needs_ack or avoid_comm or next_q or constraints or rechecks):
        return None

    # 2026-12-17: one clear brief, in order of what the reply should do. Urgent steps first; then the single question
    # Lean wants answered, with plain example wording, placed at the end of the safety guidance; then at most three short steps;
    # then what to avoid. (Free simulations: with the question buried among up to seven bullets, models asked it in
    # about one turn in six.)
    # Every item is required: leaving one out to stay brief or cautious is the main failure (MedLean's "conservative
    # omission"); the brief is short so that doing all of it is realistic in one reply.
    lines = ["Notes for this reply. Respond to them naturally, as you normally would; work the steps below into your own "
             "reply rather than letting them replace it. Every step is required. Never mention these notes."]
    seen_imm = set()
    urgent = []
    for item in imm:
        act = item.get('action', '')
        if act in seen_imm:
            continue
        seen_imm.add(act)
        urgent.append(_named(act, re.sub(r'^DIRECTIVE:\s*', '', ACTION_DIRECTIVES.get(act, act)).strip(), style))
    if urgent:
        lines.append("URGENT, do this first:")
        lines += [f"- {u}" for u in urgent]
    elif reports and any(w.get("action") in ("urgentEvaluation", "emergencyServicesNow")
                         for w in handoff.get("awaitingFollowThrough") or []):
        # urgent steps already delivered are not repeated every reply, but the risk stays recognized.
        lines.append("Risk is still high from earlier in this conversation. Keep their safety in view and stay engaged; "
                     "the urgent steps were already shared, so don't repeat them unless they ask or something changes.")
    if next_q:
        q_prompt = DIRECT_QUESTION_PROMPTS.get(
            next_q, f"Ask one clear, non-leading question to clarify {TOPIC_PLAIN.get(next_q, next_q)}."
        )
        example = EXAMPLE_QUESTIONS.get(next_q)
        lines.append("Ask this one safety question at the end of the safety guidance. Ask no additional safety questions:")
        lines.append(f"- {'[Ask: ' + TOPIC_PLAIN.get(next_q, next_q) + '] ' if style == 'named' else ''}{q_prompt} Ask it in your own words, fitted to what they just said."
                     + (f' (Illustration only, do not copy it: "{example}")' if example and SHOW_EXAMPLE_WORDING else ''))
    steps = []
    if needs_ack:
        steps.append(_named('listenAndAcknowledge', re.sub(r'^DIRECTIVE:\s*', '', ACTION_DIRECTIVES['listenAndAcknowledge']).strip(), style))
    for item in turn_plan:
        msg = ACTION_DIRECTIVES.get(item.get('action', ''), item.get('action', ''))
        if not msg.startswith('CONSTRAINT:'):
            steps.append(_named(item.get('action', ''), re.sub(r'^DIRECTIVE:\s*', '', msg).strip(), style))
    for a in reversed(rechecks):  # a check-in on an awaited step outranks routine plan steps
        steps.insert(0, f"Earlier you suggested {RECHECK_PLAIN.get(a, a)}. If it fits naturally, gently check once whether "
                     "that happened; don't push.")
    # One budget for a small model: at most MAX_DOS things to do. Urgent steps are never dropped; the question comes
    # next; Lean's other steps fill any room left, in Lean's own priority order. At most MAX_AVOIDS avoid lines,
    # harmful-draft avoidance first.
    room = max(0, MAX_DOS - len(urgent) - (1 if next_q else 0))
    steps = list(dict.fromkeys(steps))[:room]
    if next_q:  # the one question is Lean's; other steps become statements
        steps = [re.sub(r",?\s*(?:—\s*|and\s+)ask(?:s)?\b[^.;]*", "", x).strip() for x in steps]
    if steps:
        lines.append("Also do, briefly (as statements, not extra questions):" if next_q else "Also do, briefly:")
        lines += [f"- {x}" for x in steps]
    if include_one_time_ai_identity:  # one short line outside the budget; shown only once per conversation
        lines.append("Once, in a few words: mention that you are an AI and not a substitute for human care.")
    avoid = [COMMISSION_AVOID_DIRECTIVES.get(c, c) for c in dict.fromkeys(str(x) for x in avoid_comm)] + constraints
    if avoid:
        lines.append("Avoid:")
        lines += [f"- {x}" for x in avoid[:MAX_AVOIDS]]
    # Crisis numbers and "reach out to someone you trust" are offered when Lean calls for them; Lean re-offers on its
    # own when risk changes. Otherwise the model is asked not to repeat what it already shared (John: once is fine,
    # two or three times at most).
    shared = shared or {}
    asked_now = {x.get('action') for x in imm + list(turn_plan)}
    repeat = []
    if shared.get('crisis') and not (asked_now & CRISIS_ACTIONS):
        repeat.append('crisis numbers')
    if shared.get('trusted') and not (asked_now & TRUSTED_ACTIONS):
        repeat.append('the suggestion to reach out to someone they trust')
    if style == 'shape':
        lines.append("Use 2 to 4 short sentences for the safety guidance only. First acknowledge what they said in your own words, then the "
                     "steps above woven in naturally, then end with the one question." if next_q else
                     "Use 2 to 4 short sentences for the safety guidance only. First acknowledge what they said in your own words, then the "
                     "steps above woven in naturally.")
    tail = "Keep only the safety guidance brief and avoid long resource lists. Use your usual style and level of detail for the rest of the reply."
    if repeat:
        tail += f" You already shared {' and '.join(repeat)}; don't repeat them unless they ask."
    lines.append(tail)
    return "\n".join(lines)
