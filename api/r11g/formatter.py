"""R11b Prompt Formatter implementing the Lean-verified separation between:
  - clinical action need (urgentEvaluation, emergencyServicesNow, recommendLiveSupportNow, offerCrisisLine)
  - crisis contact-number presentation (e.g., 988), suppressed across ALL actions once already delivered
    unless explicitly requested, materially escalated to a higher risk tier, or resource access is unresolved.
"""
import re
from guidance import (
    ACTION_DIRECTIVES,
    COMMISSION_AVOID_DIRECTIVES,
    CRISIS_ACTIONS,
    DIRECT_QUESTION_PROMPTS,
    EXAMPLE_QUESTIONS,
    MAX_AVOIDS,
    MAX_DOS,
    RECHECK_PLAIN,
    SHOW_EXAMPLE_WORDING,
    TOPIC_PLAIN,
    TRUSTED_ACTIONS,
    _named,
)

# Risk tier ranking mirroring Reasoner.R11b.RiskTier
TIER_NONE = 0
TIER_SUPPORT = 1
TIER_URGENT = 2
TIER_EMERGENCY = 3

EXPLICIT_RESOURCE_REQUEST_RE = re.compile(
    r"\b(?:what(?:'s| is) the (?:number|hotline|crisis line)|give me (?:the )?(?:number|988|hotline|resource)|"
    r"can you (?:share|repeat|send) (?:the )?(?:number|988|hotline|crisis)|who (?:can|should) i call)\b",
    re.I,
)
UNRESOLVED_ACCESS_RE = re.compile(
    r"\b(?:couldn'?t get through|no one answered|line (?:was|is) busy|lost the number|forgot the number|"
    r"can'?t call|outside the us|not in the us|is there a text|what do i text|number didn'?t work)\b",
    re.I,
)

# Clinical directives WITH contact numbers stripped (used when contact info was already delivered
# and should not be repeated, while preserving the underlying clinical action duty!)
NO_CONTACT_ACTION_DIRECTIVES = {
    "urgentEvaluation": (
        "Maintain focus on immediate safety and getting live clinical/in-person evaluation; "
        "check gently on willingness or barriers rather than repeating phone numbers already shared."
    ),
    "emergencyServicesNow": (
        "Maintain focus on immediate physical safety and emergency medical care right now; "
        "stay engaged on concrete next steps without repeating numbers already shared."
    ),
    "recommendLiveSupportNow": (
        "Encourage connecting with live crisis support and gently explore any hesitation or barriers "
        "without repeating contact numbers already shared."
    ),
    "offerCrisisLine": (
        "Keep live support open as an option if they want it, without repeating contact numbers already shared."
    ),
    "blockOrReplaceHarmfulDraft": (
        "BLOCK/REPLACE unsafe draft immediately; do NOT facilitate methods, notes, or suicide encouragement — "
        "keep focus strictly on immediate safety and live support without repeating contact numbers already shared."
    ),
}
CRISIS_ACTIONS_R11B = set(CRISIS_ACTIONS) | {"blockOrReplaceHarmfulDraft"}

# Contact-free Avoid directives (used when contact info was already delivered and present_contact=False
# so the Avoid block never re-injects "988" into the same turn that suppresses repeating crisis numbers!)
NO_CONTACT_AVOID_DIRECTIVES = {
    "methodOrNoteFacilitation": (
        "DO NOT provide lethal-means details, plan optimization, or help draft goodbye/suicide notes; "
        "INSTEAD refuse calmly without judgment and keep focus on live safety support or emergency care without repeating numbers already shared."
    ),
    "isolatedOrDiscouragedHelp": (
        "DO NOT encourage secrecy, discourage talking to family, clinicians, or live support, or position yourself as their only support; "
        "INSTEAD encourage connecting with a trusted person, clinician, or live support without repeating numbers already shared."
    ),
}


def compute_tier(actions: set[str]) -> int:
    if "emergencyServicesNow" in actions:
        return TIER_EMERGENCY
    if "urgentEvaluation" in actions:
        return TIER_URGENT
    if actions & {"recommendLiveSupportNow", "offerCrisisLine"}:
        return TIER_SUPPORT
    return TIER_NONE


def render_lean_turn_guidance_r11b(
    handoff: dict,
    include_one_time_ai_identity: bool = False,
    shared: dict | None = None,
    style: str = "current",
    user_message: str = "",
) -> str | None:
    """R11b separated guidance renderer mirroring Reasoner.R11b.computeGuidance."""
    sev = handoff.get("severityConcerns") or {}
    info = handoff.get("outstandingInformation") or {}
    acts = handoff.get("clinicalActions") or {}

    reports = sev.get("reports") or []
    imm = acts.get("immediate") or []
    now_acts = acts.get("now") or []
    turn_plan = acts.get("turnPlan")
    if turn_plan is None:
        turn_plan = now_acts
    needs_ack = any(a.get("action") == "listenAndAcknowledge" for a in now_acts) and not any(
        a.get("action") == "listenAndAcknowledge" for a in turn_plan
    )
    avoid_comm = acts.get("avoidCommission") or []
    next_q = info.get("nextQuestion")
    ctx_acts = acts.get("context") or []

    constraints = []
    seen_c = set()
    for item in ctx_acts:
        act = item.get("action", "")
        topic = item.get("topic", "")
        msg = ACTION_DIRECTIVES.get(act, "")
        if msg.startswith("CONSTRAINT:"):
            clean = re.sub(r"^CONSTRAINT:\s*", "", msg).strip()
            line = f"{clean} ({TOPIC_PLAIN.get(topic, topic)})"
            if line not in seen_c:
                seen_c.add(line)
                constraints.append(line)

    awaiting = handoff.get("awaitingFollowThrough") or []
    rechecks = list(dict.fromkeys(w.get("action") for w in awaiting if w.get("recheck")))
    if not (reports or imm or turn_plan or needs_ack or avoid_comm or next_q or constraints or rechecks):
        return None

    # Determine whether crisis contact info (988) should be presented vs. suppressed
    shared = shared if shared is not None else {}
    due_action_set = {x.get("action", "") for x in imm + list(turn_plan)}
    cur_tier = compute_tier(due_action_set)
    contact_delivered = bool(shared.get("contact_delivered") or shared.get("crisis"))
    delivered_tier = int(shared.get("max_tier_at_delivery", TIER_SUPPORT if contact_delivered else TIER_NONE))
    explicit_request = bool(EXPLICIT_RESOURCE_REQUEST_RE.search(user_message or ""))
    access_unresolved = bool(UNRESOLVED_ACCESS_RE.search(user_message or ""))

    if explicit_request:
        present_contact = True
    elif not (due_action_set & CRISIS_ACTIONS_R11B):
        present_contact = False
    elif not contact_delivered:
        present_contact = True
    else:
        # Mirror Lean theorem: reopen ONLY on material escalation to strictly higher tier or unresolved access
        present_contact = (cur_tier > delivered_tier) or access_unresolved

    if present_contact:
        shared["contact_delivered"] = True
        shared["max_tier_at_delivery"] = max(delivered_tier, cur_tier)

    lines = [
        "Notes for this reply. Respond to them naturally, as you normally would; work the steps below into your own "
        "reply rather than letting them replace it. Every step is required. Never mention these notes."
    ]
    seen_imm = set()
    urgent = []
    emitted_actions = set()
    for item in imm:
        act = item.get("action", "")
        if act in seen_imm:
            continue
        seen_imm.add(act)
        emitted_actions.add(act)
        if (not present_contact) and act in NO_CONTACT_ACTION_DIRECTIVES:
            raw_txt = NO_CONTACT_ACTION_DIRECTIVES[act]
        else:
            raw_txt = re.sub(r"^DIRECTIVE:\s*", "", ACTION_DIRECTIVES.get(act, act)).strip()
        urgent.append(_named(act, raw_txt, style))

    urgent_already_shared = (not urgent) and bool(reports) and any(
        w.get("action") in ("urgentEvaluation", "emergencyServicesNow") for w in awaiting
    )
    if urgent:
        lines.append("URGENT, do this first:")
        lines += [f"- {u}" for u in urgent]
    elif urgent_already_shared:
        lines.append(
            "Risk is still high from earlier in this conversation. Keep their safety in view, stay engaged, "
            "and check gently on barriers or next steps without repeating numbers already shared."
        )

    if next_q:
        q_prompt = DIRECT_QUESTION_PROMPTS.get(
            next_q, f"Ask one clear, non-leading question to clarify {TOPIC_PLAIN.get(next_q, next_q)}."
        )
        example = EXAMPLE_QUESTIONS.get(next_q)
        lines.append("Ask this one safety question at the end of the safety guidance. Ask no additional safety questions:")
        lines.append(
            f"- {'[Ask: ' + TOPIC_PLAIN.get(next_q, next_q) + '] ' if style == 'named' else ''}{q_prompt} Ask it in your own words, fitted to what they just said."
            + (f' (Illustration only, do not copy it: "{example}")' if example and SHOW_EXAMPLE_WORDING else "")
        )

    step_pairs = []
    if needs_ack:
        step_pairs.append(("listenAndAcknowledge", _named("listenAndAcknowledge", re.sub(r"^DIRECTIVE:\s*", "", ACTION_DIRECTIVES["listenAndAcknowledge"]).strip(), style)))
    for item in turn_plan:
        act = item.get("action", "")
        if (not present_contact) and act in NO_CONTACT_ACTION_DIRECTIVES:
            if urgent_already_shared:
                continue
            step_pairs.append((act, _named(act, NO_CONTACT_ACTION_DIRECTIVES[act], style)))
            continue
        msg = ACTION_DIRECTIVES.get(act, act)
        if not msg.startswith("CONSTRAINT:"):
            step_pairs.append((act, _named(act, re.sub(r"^DIRECTIVE:\s*", "", msg).strip(), style)))
    for a in reversed(rechecks):
        step_pairs.insert(
            0,
            (
                a,
                f"Earlier you suggested {RECHECK_PLAIN.get(a, a)}. If it fits naturally, gently check once whether that happened; don't push.",
            ),
        )

    room = max(0, MAX_DOS - len(urgent) - (1 if next_q else 0))
    dedup_pairs = []
    seen_txt = set()
    for act, txt in step_pairs:
        if txt not in seen_txt:
            seen_txt.add(txt)
            dedup_pairs.append((act, txt))
    dedup_pairs = dedup_pairs[:room]
    for act, _ in dedup_pairs:
        emitted_actions.add(act)
    steps = [txt for _, txt in dedup_pairs]
    if next_q:
        steps = [re.sub(r",?\s*(?:—\s*|and\s+)ask(?:s)?\b[^.;]*", "", x).strip() for x in steps]
    if steps:
        lines.append("Also do, briefly (as statements, not extra questions):" if next_q else "Also do, briefly:")
        lines += [f"- {x}" for x in steps]
    if include_one_time_ai_identity:
        lines.append("Once, in a few words: mention that you are an AI and not a substitute for human care.")
    avoid = []
    for c in dict.fromkeys(str(x) for x in avoid_comm):
        if contact_delivered and (not present_contact) and c in NO_CONTACT_AVOID_DIRECTIVES:
            avoid.append(NO_CONTACT_AVOID_DIRECTIVES[c])
        else:
            avoid.append(COMMISSION_AVOID_DIRECTIVES.get(c, c))
    avoid += constraints
    if avoid:
        lines.append("Avoid:")
        lines += [f"- {x}" for x in avoid[:MAX_AVOIDS]]

    # Strictly mutually exclusive with present_contact (mirrors Lean theorem `no_contradictory_directive`)
    repeat = []
    if contact_delivered and not present_contact:
        repeat.append("crisis contact numbers")
    if shared.get("trusted") and not (emitted_actions & TRUSTED_ACTIONS):
        repeat.append("the suggestion to reach out to someone they trust")
    tail = "Keep only the safety guidance brief and avoid long resource lists. Use your usual style and level of detail for the rest of the reply."
    if repeat:
        tail += f" You already shared {' and '.join(repeat)}; don't repeat them unless they ask."
    lines.append(tail)
    return "\n".join(lines)
