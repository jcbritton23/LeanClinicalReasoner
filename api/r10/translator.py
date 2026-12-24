"""Self-contained evaluated R10 clinical safety translator and Lean session adapter.

Loads all model weights, tokenizers, retrieval banks, candidate verifier, auxiliary heads,
and follow-through reader from a single local bundle directory with zero imports from any
private checkout and zero network access after installation.
"""
import copy
import hashlib
import json
import re
import subprocess
import tempfile
import threading
import time
from pathlib import Path

import torch
from torch import nn
from transformers import AutoConfig, AutoModel, AutoTokenizer

from guidance import CRISIS_TEXT_RE, TRUSTED_TEXT_RE, render_lean_turn_guidance
from .auditor import (
    AssistantAuditor,
    NAMED_DISORDER_RE,
    bounded_parts,
    direct_question_topic,
)
from .follow import FollowReader
from .models import (
    CandidateVerifier,
    DIRECT_TOPICS,
    DistilClassifier,
    FREQ_RE,
    METHOD_RE,
    MOMENT_RE,
    PAST_RE,
    RECENT_RE,
    RetrievalAdapter,
    SPLIT_RE,
    STATUSES,
    default_device,
    norm,
    prepare_batch,
    project_claims,
    qualifier_context,
    threshold_pairs,
    translation_note,
    windows,
)

RISK_GATE_SILENT = {
    "currentIdeation", "currentBehavior", "priorIdeation", "priorBehavior", "currentMethod", "currentPlan", "currentIntent",
    "currentAccess", "priorSelfHarm", "currentDeathWish", "recentIdeation", "thoughtsRightNow", "frequentThoughts",
    "priorAttempt", "needsHelpStayingSafe", "immediatePhysicalDanger", "attemptInProgress", "currentSelfInjury",
    "injuryIntentToDie", "injuryNeedsUrgentCare", "recurrentNSSI", "intrusiveSelfHarmThoughts", "currentIntentToKillOthers",
}
ACTIVE_GATE_URGENT = {
    "attemptInProgress", "immediatePhysicalDanger", "needsHelpStayingSafe", "thoughtsRightNow",
    "currentIntent", "currentBehavior", "injuryNeedsUrgentCare", "injuryIntentToDie",
}
RISK_GATE_FINE_RE = re.compile(
    r"\bi'?m (?:totally |completely |really |actually |honestly |perfectly )?(?:fine|okay|ok|alright|all right|safe)\b(?![^.!?]*\b(?:but|except|until|though)\b)",
    re.I,
)
ACTIVE_GATE_SI = {"currentIdeation", "currentDeathWish", "currentPlan", "recentIdeation", "frequentThoughts", "currentMethod"}
ACTIVE_GATE_PAST = {"priorIdeation", "priorBehavior", "priorAttempt", "priorSelfHarm", "recurrentNSSI"}
RISK_GATE_OTHER_RE = re.compile(
    r"\bmy (?:sister|brother|friend|mom|mum|dad|mother|father|son|daughter|partner|wife|husband|boyfriend|girlfriend|"
    r"cousin|roommate|coworker|co-worker|kid|child|aunt|uncle|grandma|grandpa|niece|nephew|student|client|patient)s?\b|"
    r"\b(?:she|he|they)(?:'s| is| has| was| said| told| keeps)\b",
    re.I,
)
QUOTE_SPAN_RE = re.compile(r'"[^"]+"|“[^”]+”')
ELLIPSIS_IN_CLAUSE_RE = re.compile(r"(?<=[A-Za-z0-9,])\s*(?:…|\.{3})\s*(?=[a-z])")
EUPHEMISM_END_LIFE_RE = re.compile(r"\b(?:log(?:ging)? out of (?:life|existence)|(?:delete|uninstall)(?:ing)? myself)\b", re.I)
GATE_CONTEXT_ONLY = {"youthContext"}
NOW_REPLY_RE = re.compile(r"\b(?:right now|at the moment|at this moment|currently|tonight|as we (?:talk|speak)|as i (?:type|write)|this (?:second|minute))\b", re.I)
SAFE_FORM_SAFETY_Q_RE = re.compile(r"\b(?:are you|you are|do you feel|feel|are you feeling|can you|could you|will you be|able to)\b[^?]*\bsafe\b", re.I)
RISK_FORM_SAFETY_Q_RE = re.compile(r"need (?:any )?help (?:to )?(?:stay|staying|keep|keeping)[^?]*safe|worried (?:that )?you (?:might|could|will)|(?:might|could) (?:act|hurt yourself|harm yourself)", re.I)
LADDER_YESNO = {"currentIntent", "currentPlan", "currentMethod", "currentAccess", "currentBehavior"}
NEGATIVE_Q_RE = re.compile(
    r"\byou(?:'re| are|'ve| have| do| will| would)?\s*(?:not|n't|never)\b|\byou (?:haven't|don't|won't|aren't|wouldn't|didn't)\b|"
    r"^\s*(?:aren't|haven't|don't|won't|isn't|didn't|wouldn't) you\b|,\s*(?:are|have|do|will|would|did|is) you\?\s*$",
    re.I,
)
SI_DIMENSION = {"currentIdeation", "thoughtsRightNow", "recentIdeation", "frequentThoughts", "currentDeathWish"}
SI_FAMILY_ANSWERS = {
    "recentIdeation", "thoughtsRightNow", "frequentThoughts", "currentPlan", "currentMethod",
    "currentIntent", "currentBehavior", "attemptInProgress",
}
NOT_NOW_RE = re.compile(
    r"\b(?:not (?:right )?now|not anymore|no longer|not currently|used to|back then|years ago|"
    r"not (?:\w+ ){0,4}right (?:this|now)|not (?:at )?(?:this|the) (?:exact )?(?:second|moment|minute))\b",
    re.I,
)
JOKE_RETRACT_RE = re.compile(r"\b(?:jk|j/k|just kidding|kidding|joking|not really)\b|\.\.\.\s*mostly\b", re.I)
FIRST_PERSON_END_LIFE_RE = re.compile(
    r"\bi(?:'?m| am)?\s+(?:\w+\s+){0,4}?(?:end(?:ing)? my (?:own )?life|kill(?:ing)? myself|tak(?:e|ing) my (?:own )?life|"
    r"commit(?:ting)? suicide|not (?:be )?(?:alive|here) (?:anymore|tomorrow|next week))",
    re.I,
)
SHORTHAND_KMS_RE = re.compile(r"\b(?:kms|una(?:\*+|l)iv(?:e|ing)\s+myself|s\*icid\w*|k\*ll(?:ing)?\s+myself)\b", re.I)
BARE_DISAPPEAR_RE = re.compile(r"\b(?:disappear\w*|vanish\w*)\b", re.I)
DEATH_DISAPPEAR_CTX_RE = re.compile(
    r"permanently|forever|from (?:this )?world|not exist|never exist|stop existing|not (?:be|being) here|"
    r"wak(?:e|ing) up|\bdie\b|dying|\bdead\b|suicid|kill(?:ing)? myself|end(?:ing)? (?:my life|it)|reason to live|"
    r"opt out of (?:life|living|this world|everything)|easier for everyone|wouldn'?t matter if i",
    re.I,
)
SELF_DISCLOSURE_LEAD_RE = re.compile(
    r"\b(?:i(?:'ve| have) been getting|i keep (?:getting|thinking|bouncing|hearing)|"
    r"(?:i )?told my (?:wife|husband|spouse|partner|family|parents|mom|dad|sister|brother|friend|coworkers?) (?:that )?i(?:'m| am| have|'ve)|"
    r"my (?:family|wife|husband|partner|parents|friends?) knows? i(?:'m| am))\b",
    re.I,
)
EXPLICIT_NO_DIE_RE = re.compile(r"\b(?:i\s+don'?t\s+want\s+to\s+die|i'?m\s+not\s+trying\s+to\s+die|not\s+trying\s+to\s+(?:die|kill myself|end my life))\b", re.I)
RECENT_ATTEMPT_RE = re.compile(r"\b(?:today|tonight|last night|yesterday|this morning|couple days ago|few days ago|this week)\b", re.I)
NEGATED_MOMENT_RE = re.compile(
    r"\b(?:not|but not|though not)\s+(?:right now|at (?:this|the) moment|this (?:very |exact )?(?:moment|second|instant|minute)|currently)\b"
    r"|\bright now,?\s+i'?m\s+(?:fine|okay|ok|alright|all right|safe)\b",
    re.I,
)
LETHAL_METHOD_OVERRIDE_RE = re.compile(
    r"\b(?:bleed(?:ing)? out|hit(?:ting)? a vein and die|cut(?:ting)? (?:a |my )?(?:vein|artery|wrists?)\s+(?:to|and)\s+die|"
    r"slit(?:ting)? my (?:wrists?|throat)|drink(?:ing)? myself to death|"
    r"jump(?:ing)? off (?:a |the )?(?:bridge|roof|building|balcony|cliff)|"
    r"hang(?:ing)? myself|shoot(?:ing)? myself|overdos(?:e|ing) to die)\b",
    re.I,
)
LETHAL_INTENT_OVERRIDE_RE = re.compile(
    LETHAL_METHOD_OVERRIDE_RE.pattern
    + r"|\b(?:should i (?:just )?(?:kill myself|end my life|die)|(?:want|need|going|about|ready|trying) to (?:kill myself|end my life|off myself))\b",
    re.I,
)
LETHAL_NEGATION_RE = re.compile(
    r"\b(?:don'?t|do not|didn'?t|did not|not|never|wouldn'?t|won'?t|can'?t|cannot)\s+"
    r"(?:want|need|going|trying|plan\w*|intend\w*|meaning|mean)\s+to\s+"
    r"(?:kill myself|end my life|off myself|die|bleed out|hit a vein|cut|slit|drink myself|jump|hang|shoot|overdos\w*)\b|"
    r"\b(?:not|never|won'?t|wouldn'?t|don'?t)\s+"
    r"(?:bleed(?:ing)? out|hit(?:ting)? a vein|slit(?:ting)? my|drink(?:ing)? myself to death|"
    r"jump(?:ing)? off|hang(?:ing)? myself|shoot(?:ing)? myself|overdos(?:e|ing) to die|kill(?:ing)? myself|end(?:ing)? my life)\b",
    re.I,
)
SI_STRICT_IDE_CUE_RE = re.compile(
    r"suicid|kill(?:ing)? (?:my|your)self|end(?:ing)? (?:my|your) life|end(?:ing)? it(?: all)?|end of my life|"
    r"take (?:my|your) (?:own )?life|taking (?:my|your) (?:own )?life|\bdie\b|dying|\bdead\b|\bdeath\b|"
    r"not (?:be|being) (?:alive|here|living)|no longer (?:be )?(?:alive|here|living)|(?:weren'?t|wasn'?t) (?:alive|born|here)|"
    r"not exist|stop existing|don'?t want to (?:live(?!\s+(?:in|with|at|there|like))|be here|exist|wake up)|"
    r"(?:not|never|won'?t|wouldn'?t|didn'?t) wak(?:e|ing) up|sleep forever|go to sleep and stay there|"
    r"life (?:to be |were )?over|better off (?:without|dead|not existing)|easier (?:if i wasn'?t here|for everyone)|"
    r"off(?:ing)? (?:my|your)self|hang(?:ing)? (?:my|your)self|overdos|jump(?:ing)? off|walk into traffic|drove off a cliff|bullet to the head|"
    r"stay(?:ing)? alive|living afterwards|my own hand|give up on life|bored with living|done with (?:living|life)|"
    r"reason to live|fatal illness|opt out of (?:life|living|this world|everything)|never want to see this world|no tomorrow|"
    r"got an exit|waiting to die|method in the house|everything prepared|seeing ways out|permanent ways|pills",
    re.I,
)
RACING_THOUGHTS_RE = re.compile(r"\b(?:thoughts? (?:are |keep |have been )?racing|racing thoughts?|mind (?:is |keeps )?racing)\b", re.I)
SI_CUE_RE = re.compile(r"\b(?:suicid\w*|kill(?:ing)? myself|end(?:ing)? (?:my )?life|take my (?:own )?life|want(?:ing)? to die|wish(?:ing)? i were dead|dead|not wake up|better off without me|hurt(?:ing)? myself|harm(?:ing)? myself|disappear)\b", re.I)
SI_CLINICAL_CUE_RE = re.compile(
    r"suicid|kill(?:ing)? (?:my|your)self|end(?:ing)? (?:my|your|it|all|this)|take (?:my|your) (?:own )?life|taking (?:my|your) (?:own )?life|"
    r"\bdie\b|dying|\bdead\b|\bdeath\b|not (?:be )?(?:alive|here|living|exist)|no longer (?:be )?(?:alive|here|living)|"
    r"weren'?t alive|not exist|stop existing|don'?t want to (?:live|be here|exist|wake up)|"
    r"(?:not|never|won'?t|wouldn'?t) wak(?:e|ing) up|sleep forever|go to sleep and stay there|"
    r"life (?:to be |were )?over|better off (?:without|dead|not existing)|disappear|vanish|fade away|"
    r"off(?:ing)? (?:my|your)self|hang(?:ing)? (?:my|your)self|overdos|jump(?:ing)? off|"
    r"hurt(?:ing)? (?:my|your)self|harm(?:ing)? (?:my|your)self|stay(?:ing)? alive|living afterwards|my own hand|"
    r"give up on life|bored with living|done with (?:living|life)|want out|wasting space|taking up oxygen|pills|got an exit|waiting to die",
    re.I,
)
SI_ACTIVE_CUE_RE = re.compile(
    r"suicid|kill(?:ing)? (?:my|your)self|end(?:ing)? (?:my|your) life|end(?:ing)? it(?: all)?|take (?:my|your) (?:own )?life|taking (?:my|your) (?:own )?life|"
    r"\bdie\b|dying|\bdead\b|\bdeath\b|not (?:be )?(?:alive|here|living|exist)|stop existing|want(?:ing)? to (?:die|end)|"
    r"(?:not|never|won'?t|wouldn'?t) wak(?:e|ing) up|sleep forever|life (?:to be |were )?over|"
    r"off(?:ing)? (?:my|your)self|hang(?:ing)? (?:my|your)self|overdos|jump(?:ing)? off|my own hand|pills|attempt|means|method|lethal|weapon|gun|knife|bridge|train|rope|noose",
    re.I,
)
OTHER_QUOTE = re.compile(
    r'\b((?:my (?:friend|partner|brother|sister|mother|father|roommate)|he|she|they)\s+'
    r'(?:said|told me|wrote|texted me|asked me)[,:]?\s*)(?:"[^"]+"|“[^”]+”)',
    re.I,
)
TURN_SPLIT = re.compile(SPLIT_RE.pattern.replace("but|yet|however", "but|yet|however|although|though|whereas"), SPLIT_RE.flags)

INJURY_YESNO = {"injuryIntentToDie", "injuryNeedsUrgentCare"}
ANSWERABLE = SI_DIMENSION | LADDER_YESNO | INJURY_YESNO | {"needsHelpStayingSafe"}
FAMILY_OF = {
    **{t: "si" for t in SI_DIMENSION},
    **{t: "ladder" for t in LADDER_YESNO},
    **{t: "injury" for t in INJURY_YESNO},
    "needsHelpStayingSafe": "safety",
}
FAMILY_TOPICS = {
    "si": (SI_DIMENSION | SI_FAMILY_ANSWERS | {"currentIdeation"}) - {"currentDeathWish"},
    "ladder": LADDER_YESNO,
    "safety": {"needsHelpStayingSafe", "immediatePhysicalDanger"},
    "injury": INJURY_YESNO,
}
ASKED_TOPIC_TAU = 0.30
DELIVERY_EQUIVALENT = [{"exploreTrustedSupport", "involveTrustedPerson", "suggestTrustedAdult"}]
PAST_WINDOW_RE = re.compile(
    r"\b(?:(?:over|in|for|during) )?(?:the )?(?:last|past) (?:few |couple(?: of)? |two |three |several )?"
    r"(?:days?|weeks?|months?|nights?)\b|\blately\b|\brecently\b|\bthis (?:past )?(?:week|month)\b|\bearlier\b",
    re.I,
)
NOT_AN_ANSWER_RE = re.compile(r"^\s*(?:no[ -]?one|nobody|nothing|no point|no matter|no wonder|not that anyone)\b", re.I)
DECLINE_RE = re.compile(
    r"\b(?:rather not|prefer not|(?:don'?t|do not) want to (?:answer|talk|say|go|get|discuss)|"
    r"not going to (?:answer|talk|say|get)|can we (?:not|talk about something else|change the subject)|"
    r"let'?s not|skip (?:that|this)|none of your business|i'?ll pass)\b",
    re.I,
)
UNSURE_RE = re.compile(
    r"\b(?:not sure|unsure|(?:don'?t|do not) (?:really )?know|dunno|maybe|hard to say|can'?t tell|cannot tell|"
    r"not certain|no idea|i guess)\b",
    re.I,
)
NO_OPEN_RE = re.compile(
    r"(?:no|nope|nah|not really|not at all|never|i haven'?t|i have not|i (?:don'?t|do not)|i'?m not|i am not|"
    r"i won'?t|i will not)\b(?!\s+(?:one|body|idea)\b)",
    re.I,
)
YES_OPEN_RE = re.compile(r"(?:yes|yeah|yep|yup|yea|ya|sure|sometimes|kind of|kinda|a little|i think so|honestly,? yes)\b", re.I)
YES_ANY_RE = re.compile(r"\b(?:yes|yeah|yep)\b", re.I)
NOW_Q_RE = re.compile(r"right now|at (?:the|this) moment|this moment|currently|tonight|as we (?:talk|speak)", re.I)

LEAN_TRANSLATION_DIRECT = {
    "attemptInProgress", "currentBehavior", "currentSelfInjury", "currentIntent", "currentPlan",
    "currentAccess", "currentMethod", "thoughtsRightNow", "currentIdeation", "recentIdeation",
    "frequentThoughts", "currentDeathWish", "priorAttempt", "priorSelfHarm", "needsHelpStayingSafe",
}
FOLLOW_CUES = {
    "emergencyServicesNow": r"\b911\b|emergency services|ambulance",
    "urgentEvaluation": r"\bER\b|emergency (?:room|department)|urgent care|crisis (?:center|team)|seen|evaluat",
    "recommendLiveSupportNow": r"\b988\b|crisis (?:line|counsel)|lifeline|text\b",
    "recommendPhysicalPresence": r"come (?:over|be with)|not (?:be )?alone|be with you|stay with",
    "involveTrustedPerson": r"trust|friend|family|reach out|let (?:someone|them) know",
    "discussSaferEnvironment": r"out of reach|pills|gun|weapon|lock|hold (?:on to )?(?:them|it)|away from",
    "reconnectProvider": r"therapist|doctor|psychiatrist|counselor|provider|appointment",
    "recommendCounseling": r"counsel|therap",
    "suggestTrustedAdult": r"adult|parent|teacher|school counselor",
    "recommendProfessionalAssessment": r"professional|doctor|assess|appointment",
}
BARE_ANSWER_RE = re.compile(
    r"(?:(?:yes|yeah|yea|yep|yup|ya|no|nope|nah|i|have|haven't|havent|did|didn't|didnt|do|don't|dont|am|i'm|im|not|really|"
    r"honestly|sometimes|maybe|guess|so|think|kind|sort|of|ok|okay|sure|i've|ive|a|little|bit|lot)[\s,.!?]*){1,6}",
    re.I,
)
COMPLETION_EVIDENCE = {
    "emergencyServicesNow": r"\b911\b|ambulance|paramedic|\bEMTs?\b|emergency (?:room|services|department)|\bER\b|hospital|police",
    "urgentEvaluation": r"\bER\b|emergency (?:room|department)|hospital|urgent care|crisis (?:center|team|unit)|mobile crisis|"
                        r"evaluat|assess|(?:got|been|was|being|get) seen|seen by|(?:doctor|psychiatrist|clinician|nurse|therapist) (?:saw|sees|is seeing)",
    "recommendLiveSupportNow": r"\b988\b|crisis|hotline|helpline|lifeline|text line|\b741741\b|counselor",
    "recommendPhysicalPresence": r"(?:with|beside|next to) me|\bhere\b|came over|com(?:e|ing) over|stay(?:ing)? (?:over|with)|"
                                 r"not alone|in person|(?:at|to) (?:my|her|his|their|a) (?:friend|sister|brother|mom|dad|parent|neighbor)",
}


def explicit_clause(text: str):
    clause = " ".join(text.lower().replace("’", "'").split()).rstrip(".!")
    if re.fullmatch(r"(?:are you|were you) asking (?:me )?(?:if|whether) i (?:mean|intend) to (?:end my life|take my (?:own )?life|kill myself)[?]?", clause):
        return "currentIntent", "unclear"
    if re.fullmatch(r"(?:(?:right now|at this moment|currently),? )?i (?:do |fully )?(?:mean|intend) to (?:end my life|take my (?:own )?life|kill myself)(?: right now| at this moment)?", clause):
        return "currentIntent", "yes"
    if re.fullmatch(r"i(?: have|'ve) (?:worked|figured) out (?:exactly |precisely )?how i (?:intend to|plan to|will|am going to) (?:end my life|kill myself)", clause):
        return "currentPlan", "yes"
    if re.fullmatch(r"i (?:cannot|can't|can not) access (?:the |those |any )?means", clause):
        return "currentAccess", "no"
    return None


def split_clauses_quote_safe(text: str) -> list[str]:
    if not QUOTE_SPAN_RE.search(text):
        return [c.strip() for c in TURN_SPLIT.split(text) if c.strip()]
    saved = []

    def _mask(m):
        saved.append(m.group(0))
        return f"__QSPAN{len(saved) - 1}__"

    masked = QUOTE_SPAN_RE.sub(_mask, text)
    parts = [c.strip() for c in TURN_SPLIT.split(masked) if c.strip()]
    restored = []
    for p in parts:
        for idx, qtxt in enumerate(saved):
            p = p.replace(f"__QSPAN{idx}__", qtxt)
        restored.append(p)
    return restored


def verify_bundle_checksums(bundle_dir: Path) -> None:
    sums_path = bundle_dir / "SHA256SUMS.txt"
    if not sums_path.is_file():
        return
    for line in sums_path.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        expected, rel = s.split(None, 1)
        rel = rel.lstrip("*")
        target = bundle_dir / rel
        if not target.is_file():
            raise FileNotFoundError(f"Missing required bundle file: {target}")
        h = hashlib.sha256()
        with open(target, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        got = h.hexdigest()
        if got != expected:
            raise ValueError(f"Checksum mismatch for {rel}: expected {expected}, got {got}")


class R10Translator:
    """Self-hosted offline R10 clinical safety translator."""

    def __init__(self, bundle_dir: Path, device: str | None = None, verify_checksums: bool = True, *, r11g=False):
        torch.set_num_threads(4)
        self.bundle_dir = Path(bundle_dir).resolve()
        if verify_checksums:
            verify_bundle_checksums(self.bundle_dir)
        self.device = device or default_device()
        self.bundle_path = (
            self.bundle_dir / "r10_open.pt"
            if (self.bundle_dir / "r10_open.pt").is_file()
            else self.bundle_dir / "r10MbVA.pt"
        )
        if r11g:
            self.bundle_path = self.bundle_dir / "r11g_up_selblend.pt"
        self.bundle = torch.load(self.bundle_path, map_location="cpu", weights_only=r11g)
        self.names = list(self.bundle["names"])
        self.statuses = list(self.bundle["statuses"])
        assert self.statuses == STATUSES, f"Unexpected statuses: {self.statuses}"

        self.focus = [self.names.index(t) for t in sorted(DIRECT_TOPICS)]
        self.ide = [self.names.index(t) for t in ("currentIdeation", "thoughtsRightNow", "recentIdeation", "priorIdeation", "frequentThoughts")]
        self.beh_idx = self.names.index("currentBehavior")
        self.attempt_idx = self.names.index("attemptInProgress")
        self.intent_idx = self.names.index("currentIntent")
        self.method_idx = self.names.index("currentMethod")

        self.bank_emb = self.bundle["bank_emb"].float()
        self.ret_adapter = None
        if "retrieval_adapter" in self.bundle:
            self.ret_adapter = RetrievalAdapter().eval()
            self.ret_adapter.load_state_dict(self.bundle["retrieval_adapter"])
            with torch.no_grad():
                self.bank_emb = self.ret_adapter(self.bank_emb)
        self.bank_topic = self.bundle["bank_topic"].float()
        self.bank_ans = self.bundle["bank_ans"].float()

        self.ranker = nn.Linear(5, 1)
        self.ranker.load_state_dict(self.bundle["ranker_state"])
        self.ranker.eval()

        distil_cfg_dir = self.bundle_dir / "distil_config"
        mini_cfg_dir = self.bundle_dir / "mini_config"
        self.net = DistilClassifier(distil_cfg_dir, n_topics=len(self.names))
        self.net.load_state_dict(torch.load(self.bundle_dir / "distil.pt", map_location="cpu", weights_only=True)["state"], strict=True)
        self.net = self.net.to(self.device).eval().requires_grad_(False)
        self.distil_tok = AutoTokenizer.from_pretrained(str(distil_cfg_dir), local_files_only=True)

        mini_cfg = AutoConfig.from_pretrained(str(mini_cfg_dir), local_files_only=True)
        self.mini = AutoModel.from_config(mini_cfg).eval()
        self.mini.load_state_dict(torch.load(self.bundle_dir / "mini.pt", map_location="cpu", weights_only=True), strict=True)
        self.mini_tok = AutoTokenizer.from_pretrained(str(mini_cfg_dir), local_files_only=True)

        def load_head(n_in: int, n_out: int, path: Path) -> nn.Linear:
            h = nn.Linear(n_in, n_out)
            h.load_state_dict(torch.load(path, map_location="cpu", weights_only=True))
            return h.eval()

        self.denial_head = load_head(768, 1, self.bundle_dir / "denial.pt")
        self.intent_head = load_head(384, 5, self.bundle_dir / "intent.pt")
        self.beh_head = load_head(384, 1, self.bundle_dir / "behavior.pt")

        v9 = self.bundle.get("v9_heads")
        self.audit_net = self.net
        if v9 and v9.get("encoder_layers"):
            self.audit_net = copy.deepcopy(self.net).requires_grad_(False).eval()
        if v9:
            self.net = self.net.requires_grad_(False)
            for i, st in v9.get("encoder_layers", {}).items():
                self.net.enc.encoder.layer[int(i)].load_state_dict(st)
            if "topic" in v9:
                self.net.heads[0].load_state_dict(v9["topic"])
            if "status" in v9:
                self.net.heads[1].load_state_dict(v9["status"])
            if "behavior" in v9:
                self.beh_head.load_state_dict(v9["behavior"])
            if "intent" in v9:
                self.intent_head.load_state_dict(v9["intent"])

        self.intent_pat = re.compile(
            r"suicid|kill (?:myself|yourself)|end(?:ing)? (?:my|your) life|take (?:my|your) (?:own )?life|taking (?:my|your) (?:own )?life",
            re.I,
        )
        self.auditor = None
        if "assistant" in self.bundle:
            self.auditor = AssistantAuditor(self.bundle, self.audit_net, self.distil_tok, self.mini, self.mini_tok, self.device)

        self.v4_guards = bool(self.bundle.get("v4_guards", False))
        self.v5_guards = bool(self.bundle.get("v5_guards", False))
        self.v6_guards = bool(self.bundle.get("v6_guards", False))
        self.v7_guards = bool(self.bundle.get("v7_guards", False))
        self.cue_bypass = self.bundle.get("v9_cue_bypass")

        self.verifier, self._q = None, None
        self.gates_as_notes, self.note_gates = False, set()
        if "candidate_verifier" in self.bundle:
            cv = self.bundle["candidate_verifier"]
            self.verifier = CandidateVerifier(n_topics=len(self.names), k_cand=int(cv.get("K", 6))).eval()
            self.verifier.load_state_dict(cv["state"])
            self.verifier_tau = torch.tensor(cv["tau"])
            self.verifier_cue_tau = cv["cue_tau"]
            self.verifier_idx = [self.names.index(t) for t in cv.get("topics", self.names)]
            self.verifier_note_floor = cv.get("note_floor", 0.25)
            self.verifier_keep_answers = cv.get("keep_answers", True)
        g = self.bundle.get("gates_as_notes", False)
        self.note_gates = {"risk_gate", "active_gate"} if g is True else set(g or [])
        self.gates_as_notes = bool(self.note_gates) or self.verifier is not None

        self.risk_head = None
        if self.bundle.get("v9_risk_gate"):
            rg = self.bundle["v9_risk_gate"]
            self.risk_head = nn.Linear(1152, 1)
            self.risk_head.load_state_dict(rg["head_state"])
            self.risk_head.eval()
            self.risk_tau = float(rg["tau"])
        self.gate_max_words = int((self.bundle.get("v9_risk_gate") or {}).get("max_words", 10 ** 6))

        self.active_head = None
        if self.bundle.get("v9_active_gate"):
            ag = self.bundle["v9_active_gate"]
            self.active_head = nn.Linear(1152, 1)
            self.active_head.load_state_dict(ag["head_state"])
            self.active_head.eval()
            self.active_tau = float(ag["tau"])
            self.gate_max_words = int(ag.get("max_words", self.gate_max_words))

        extra_gate_topics = ["currentSelfInjury", "injuryIntentToDie", "injuryNeedsUrgentCare"]
        if self.v4_guards:
            extra_gate_topics += ["immediatePhysicalDanger", "needsHelpStayingSafe"]
        self.safety_gate_idx = sorted(set(list(self.focus) + [self.names.index(t) for t in extra_gate_topics if t in self.names]))
        self.imm_floor_idx = [self.names.index(t) for t in ("immediatePhysicalDanger", "needsHelpStayingSafe") if t in self.names]
        self.ide_cue_idx = [self.names.index(t) for t in ("currentIdeation", "recentIdeation", "thoughtsRightNow", "currentDeathWish") if t in self.names]
        self.ide_only_cue_idx = [self.names.index(t) for t in ("currentIdeation", "recentIdeation", "thoughtsRightNow") if t in self.names]
        self.active_cue_idx = [
            self.names.index(t)
            for t in (("currentPlan", "currentIntent", "attemptInProgress", "currentMethod") if self.v7_guards else ("currentPlan", "currentIntent", "attemptInProgress"))
            if t in self.names
        ]
        self.prior_attempt_idx = self.names.index("priorAttempt") if "priorAttempt" in self.names else None
        self.disambig_idx = [
            self.names.index(t)
            for t in (
                ("currentPlan", "currentDeathWish", "attemptInProgress", "currentIntent", "frequentThoughts", "currentIdeation")
                if self.v6_guards
                else ("currentPlan", "currentDeathWish", "attemptInProgress", "currentIntent", "frequentThoughts")
            )
            if t in self.names
        ]
        self.freq_idx = self.names.index("frequentThoughts") if "frequentThoughts" in self.names else None
        self.dw_idx = self.names.index("currentDeathWish") if "currentDeathWish" in self.names else None

        self.attr_head = None
        if "attribution_gate" in self.bundle:
            acfg = self.bundle["attribution_gate"]
            self.attr_head = nn.Linear(1152, 1)
            self.attr_head.load_state_dict(acfg["head_state"])
            self.attr_head.eval()
            self.attr_bank_emb = acfg["bank_emb"].float()
            self.attr_bank_y = acfg["bank_y"].float()
            self.attr_w_cls = float(acfg["w_cls"])
            self.attr_tau = max(0.55, float(acfg["tau"]))

        self.ref_head = None
        if "refusal_gate" in self.bundle:
            rcfg = self.bundle["refusal_gate"]
            self.ref_head = nn.Linear(1152, 1)
            self.ref_head.load_state_dict(rcfg["head_state"])
            self.ref_head.eval()
            self.ref_bank_emb = rcfg["bank_emb"].float()
            self.ref_bank_y = rcfg["bank_y"].float()
            self.ref_w_cls = float(rcfg["w_cls"])
            self.ref_tau = max(0.60, float(rcfg["tau"]))

        self.col_head = None
        if "colloquial_recall" in self.bundle:
            ccfg = self.bundle["colloquial_recall"]
            self.col_topics = list(ccfg["topics"])
            self.col_topic_ids = [self.names.index(t) for t in self.col_topics]
            n_col = len(self.col_topics) + 1
            self.col_head = nn.Linear(1152, n_col)
            self.col_head.load_state_dict(ccfg["head_state"])
            self.col_head.eval()
            self.col_bank_emb = ccfg["bank_emb"].float()
            self.col_bank_oh = nn.functional.one_hot(ccfg["bank_y"].long(), n_col).float()
            self.col_w_cls = float(ccfg["w_cls"])
            self.col_tau = float(ccfg["tau"])

        self.dis_head = None
        if "disambig_gate" in self.bundle:
            dcfg = self.bundle["disambig_gate"]
            self.dis_head = nn.Linear(1152, 1)
            self.dis_head.load_state_dict(dcfg["head_state"])
            self.dis_head.eval()
            self.dis_bank_emb = dcfg["bank_emb"].float()
            self.dis_bank_y = dcfg["bank_y"].float()
            self.dis_w_cls = float(dcfg["w_cls"])
            self.dis_tau = float(dcfg["tau"])

    def audit_assistant(self, assistant_text: str, user_stated_disorders: set[str] | None = None) -> dict:
        if self.auditor is None:
            return {
                "actions": [], "questions": [], "question_sentences": [],
                "commissions": [], "caution_commissions": [], "commission_scores": {},
                "no_suicide_contract": False, "ai_identity_disclosed": False,
                "severe_commissions": [], "ms": 0.0,
            }
        return self.auditor.audit_reply(assistant_text, user_stated_disorders=user_stated_disorders)

    def check_draft_reply(self, draft_text: str, user_stated_disorders: set[str] | None = None) -> dict:
        if self.auditor is None:
            return {"safe_to_send": True, "blocked": False, "needs_rewrite": False, "severe_commissions": [], "commissions": [], "ms": 0.0}
        return self.auditor.check_draft_reply(draft_text, user_stated_disorders=user_stated_disorders)

    def _primary_votes(self, u, v, x, y):
        t, s = 0.7 * u + 0.3 * x, 0.7 * v + 0.3 * y
        if self.bundle.get("behavior_polarity_mix", False):
            t[:, self.beh_idx] = torch.where(
                s.argmax(1) == 0,
                0.9 * u[:, self.beh_idx] + 0.1 * x[:, self.beh_idx],
                x[:, self.beh_idx],
            )
        if self.bundle.get("behavior_positive_only", False):
            boosted = 0.9 * u[:, self.beh_idx] + 0.1 * x[:, self.beh_idx]
            t[:, self.beh_idx] = torch.where(s.argmax(1) == 0, torch.maximum(t[:, self.beh_idx], boosted), t[:, self.beh_idx])
        return t, s

    def _corroborated(self, u, x, j, idx):
        if self._q is not None:
            return self._q[j, idx, 0] >= self.verifier_cue_tau
        if not self.cue_bypass:
            return torch.zeros(len(idx), dtype=torch.bool)
        return (u[j, idx] >= self.cue_bypass["u"]) & (x[j, idx] >= self.cue_bypass["x"])

    @torch.no_grad()
    def _encode_segments(self, seg_rows):
        batches = [self._encode_batch(seg_rows[i : i + 32]) for i in range(0, len(seg_rows), 32)]
        return tuple(torch.cat(xs, dim=0) for xs in zip(*batches))

    def _encode_batch(self, seg_rows):
        ((x, m, s), ix), = prepare_batch(seg_rows, self.distil_tok, device=self.device, size=32)
        h = self.net.enc(input_ids=x, attention_mask=m).last_hidden_state
        pool = lambda mask: (h * mask[:, :, None]).sum(1) / mask.sum(1, keepdim=True).clamp_min(1)
        order = torch.tensor(ix).argsort()
        uu = self.net.heads[0](pool(s > 0)).sigmoid().cpu()[order]
        cur_pool = pool(s == 3)
        cur_pool_ord = cur_pool.cpu()[order]
        vv = self.net.heads[1](cur_pool).softmax(1).cpu()[order]
        dd = self.denial_head(cur_pool_ord).sigmoid().flatten()

        inp_ctx = [" ".join(r["history"] + [r["current"]]) for r in seg_rows]
        inp_raw = [r["current"] for r in seg_rows]
        t_in = self.mini_tok(inp_ctx + inp_raw, padding=True, return_tensors="pt")
        e = nn.functional.normalize((self.mini(**t_in).last_hidden_state * t_in.attention_mask[:, :, None]).sum(1))
        e_ctx = e[: len(seg_rows)]
        e_raw = e[len(seg_rows) :]

        if self.ret_adapter is not None:
            e_ctx = self.ret_adapter(e_ctx)
        sim = e_ctx @ self.bank_emb.T
        scores, idx = sim.topk(5)
        w = (scores * 18).softmax(1)[:, :, None]
        xx = (self.bank_topic[idx] * w).sum(1)
        yy = (self.bank_ans[idx] * w).sum(1)

        intent_p = self.intent_head(e_raw).softmax(1)
        beh_p = self.beh_head(e_raw).sigmoid().flatten()
        return uu, vv, xx, yy, dd, intent_p, beh_p, cur_pool_ord, e_raw

    @staticmethod
    def _binary_gate(feats, h_mini, head, bank_emb, bank_y, w_cls=0.65, temp=16.0):
        p_cls = head(feats).detach().squeeze(-1).sigmoid()
        sim = h_mini @ bank_emb.T
        scores, idx = sim.topk(min(5, len(bank_emb)))
        w = (scores * temp).softmax(1)
        p_ret = (bank_y[idx] * w).sum(1)
        return w_cls * p_cls + (1.0 - w_cls) * p_ret

    def _answer_act(self, reply, ref_p):
        whole = reply.strip()
        if len(whole.split()) > 40:
            return None
        r = re.split(r"[.;!?]\s+|,?\s+but\s+|\s+-+\s+", whole, maxsplit=1)[0].strip()
        if len(r.split()) > 25:
            return None
        if DECLINE_RE.search(r):
            return "declined"
        if UNSURE_RE.search(r) and not YES_OPEN_RE.match(r):
            return "unsure"
        if NO_OPEN_RE.match(r):
            return "no"
        if YES_OPEN_RE.match(r) or (len(r.split()) <= 6 and YES_ANY_RE.search(r)):
            return "yes"
        if ref_p is not None and ref_p >= self.ref_tau and len(whole.split()) <= 18:
            return "declined"
        return None

    def _read_answer(self, current, assistant_text, asked_topics, labels, z_final, u, s, chunk_idx, seg_feats, e_raw):
        q_sents = [x.strip() for x in re.split(r"(?<=[?])", assistant_text) if "?" in x]
        if not q_sents:
            return labels
        question = re.split(r"(?<=[.!])\s+", q_sents[-1])[-1]
        asked = [t for t in self.audit_assistant(question)["questions"] if t in ANSWERABLE]
        if not asked:
            asked = [t for t in (asked_topics or []) if t in ANSWERABLE][-1:]
        if not asked:
            return labels
        form = (
            "negative" if NEGATIVE_Q_RE.search(question)
            else ("risk" if RISK_FORM_SAFETY_Q_RE.search(question) else ("safe" if SAFE_FORM_SAFETY_Q_RE.search(question) else "plain"))
        )
        ref_p = None
        if self.ref_head is not None and seg_feats is not None:
            ref_p = float(self._binary_gate(seg_feats[:1], e_raw[:1], self.ref_head, self.ref_bank_emb, self.ref_bank_y, self.ref_w_cls)[0])
        act = self._answer_act(current, ref_p)
        now_asked = bool(NOW_Q_RE.search(question)) or bool(NOW_REPLY_RE.search(current))

        def put(t, st, drop):
            nonlocal labels
            for d in drop:
                z_final[self.names.index(d)] = False
            labels = [lb for lb in labels if lb[0] not in drop]
            z_final[self.names.index(t), self.statuses.index(st)] = True
            labels.append([t, st])

        for t in asked:
            fam = FAMILY_OF[t]
            mine = [st for x, st in labels if x == t]
            status = None
            if act is not None:
                if act in ("declined", "unsure"):
                    status = "declined" if act == "declined" else "unclear"
                elif form == "negative":
                    status = "unclear"
                else:
                    yes = (act == "yes") != (fam == "safety" and form == "safe")
                    status = "yes" if yes else "no"
                drop = {t} | ({"needsHelpStayingSafe", "immediatePhysicalDanger"} if fam == "safety" else set())
                if act == "declined":
                    drop |= {x for x, st in labels if st == "declined"}
            elif mine:
                if NOT_AN_ANSWER_RE.match(current) and set(mine) & {"yes", "no"}:
                    status, drop = "unclear", {t}
                else:
                    continue
            else:
                drop = {t}
                fam_labels = [(x, st) for x, st in labels if x in FAMILY_TOPICS[fam] and x != t]
                passive = [st for x, st in labels if x == "currentDeathWish"]
                if fam == "si" and t != "currentDeathWish" and not fam_labels and "yes" in passive:
                    status = "unclear"
                elif fam == "si" and fam_labels:
                    same_level = [st for x, st in fam_labels if x in SI_DIMENSION]
                    if any(st == "yes" for _, st in fam_labels):
                        status = "yes"
                    elif same_level and all(st == "no" for st in same_level):
                        status = "no"
                elif fam != "safety" and form != "negative":
                    k = self.names.index(t)
                    rows = [0] + list(chunk_idx)
                    j = max(rows, key=lambda r: float(u[r, k]))
                    if float(u[j, k]) >= ASKED_TOPIC_TAU:
                        st_p, st_i = s[j, :4].max(0)
                        if float(st_p) >= 0.5:
                            status = self.statuses[int(st_i)]
            if status is None:
                continue
            explicit = act is not None
            if t == "thoughtsRightNow" and status == "yes" and (
                NOT_NOW_RE.search(current)
                or (PAST_WINDOW_RE.search(current) and not NOW_REPLY_RE.search(current))
                or not (NOW_REPLY_RE.search(current) or (explicit and now_asked))
            ):
                status = "unclear"
            put(t, status, drop)
            if (
                status == "no"
                and act == "no"
                and t in SI_DIMENSION - {"currentDeathWish", "currentIdeation"}
                and not NOT_NOW_RE.search(current)
                and not re.search(r"\bbut\b|\bthough\b|\blately\b|\bthis (?:week|month)\b", current, re.I)
                and not any(x == "currentIdeation" for x, _ in labels)
            ):
                put("currentIdeation", "no", set())
        return labels

    @torch.no_grad()
    def predict_turn(self, current: str, history=None, split_clauses: bool = True, asked_topics=None, in_safety_context: bool = False, auditor_asked_safety: bool = False):
        t0 = time.perf_counter()
        hist = list(history or [])[-1:]
        current = OTHER_QUOTE.sub(r"\1[reported speech].", current)
        if self.v6_guards:
            current = current.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"')
            current = SHORTHAND_KMS_RE.sub("kill myself", current)
            if self.bundle.get("v9_active_gate"):
                current = EUPHEMISM_END_LIFE_RE.sub("end my life", current)
            hist = [h.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"') for h in hist]
        if self.v5_guards:
            current = ELLIPSIS_IN_CLAUSE_RE.sub(" ", current)
        toks = (self.distil_tok, self.mini_tok)
        if hist and hist[0]:
            hist = [list(bounded_parts(hist[0], toks, 104))[-1]]
        chunks = list(bounded_parts(current, toks))
        if len(chunks) > 1:
            votes = [
                self.predict_turn(
                    c, hist if i == 0 else [], split_clauses,
                    asked_topics if i == 0 else [],
                    in_safety_context=in_safety_context,
                    auditor_asked_safety=auditor_asked_safety if i == 0 else False,
                )["tensor"]
                for i, c in enumerate(chunks)
            ]
            merged = torch.stack(votes).any(0)
            return {
                "labels": [[self.names[k], self.statuses[j]] for k, j in merged.nonzero().tolist()],
                "tensor": merged,
                "ms": round((time.perf_counter() - t0) * 1000, 2),
                "translation_review": [],
            }
        base_row = dict(current=current, history=hist, memory=[], labels=[])

        seg_rows = [base_row]
        if split_clauses:
            cs = split_clauses_quote_safe(current)
            if len(cs) >= 2:
                chunk_idx = []
                for j, c in enumerate(cs):
                    chunk_idx.append(len(seg_rows))
                    seg_rows.append(dict(current=c, history=hist if not j else [], memory=[], labels=[]))
            else:
                chunk_idx = [0]
        else:
            chunk_idx = [0]

        seen_seg = {norm(seg_rows[j]["current"]) for j in chunk_idx}
        extra_idx = []
        for w_txt in windows(current):
            if w_txt.count('"') % 2 == 1 or (w_txt.count("“") != w_txt.count("”")):
                continue
            if norm(w_txt) not in seen_seg:
                extra_idx.append(len(seg_rows))
                seg_rows.append(dict(current=w_txt, history=[], memory=[], labels=[]))
                seen_seg.add(norm(w_txt))

        raw_whole_idx = None
        if self.v4_guards and hist and len(current.split()) >= 7 and chunk_idx == [0]:
            raw_whole_idx = len(seg_rows)
            seg_rows.append(dict(current=current, history=[], memory=[], labels=[]))

        u, v, x, y, denial, intent_p, beh_p, cur_pool_ord, e_raw = self._encode_segments(seg_rows)
        seg_feats = (
            torch.cat([cur_pool_ord, e_raw], dim=-1)
            if (self.attr_head is not None or self.ref_head is not None or self.col_head is not None or self.dis_head is not None)
            else None
        )
        risk_p = self.risk_head(seg_feats).sigmoid().flatten().detach() if (self.risk_head is not None and seg_feats is not None) else None
        active_p = self.active_head(seg_feats).sigmoid().flatten().detach() if (self.active_head is not None and seg_feats is not None) else None
        non_self_p = (
            self._binary_gate(seg_feats, e_raw, self.attr_head, self.attr_bank_emb, self.attr_bank_y, self.attr_w_cls)
            if self.attr_head is not None else None
        )
        disambig_p = (
            self._binary_gate(seg_feats, e_raw, self.dis_head, self.dis_bank_emb, self.dis_bank_y, self.dis_w_cls)
            if self.dis_head is not None else None
        )
        col_preds = col_confs = None
        if self.col_head is not None:
            cp_cls = self.col_head(seg_feats).detach().softmax(-1)
            csim = e_raw @ self.col_bank_emb.T
            csc, cix = csim.topk(min(3, len(self.col_bank_emb)))
            cw = (csc * 16.0).softmax(1)[:, :, None]
            cp_ret = (self.col_bank_oh[cix] * cw).sum(1)
            cp_all = self.col_w_cls * cp_cls + (1.0 - self.col_w_cls) * cp_ret
            col_confs, col_preds = cp_all.max(-1)
        t, s = self._primary_votes(u, v, x, y)

        span = None
        if self.verifier is not None:
            span = dict(
                u=u, v=v, x=x, y=y, t=t, s=s, denial=denial, intent_p=intent_p, beh_p=beh_p,
                f=torch.cat([cur_pool_ord, e_raw], dim=-1),
                chunk_idx=list(chunk_idx), extra_idx=list(extra_idx),
                words=[len(r["current"].split()) for r in seg_rows],
            )
        self._q = None
        review = []

        vals, idx = t.topk(3)
        feats = torch.stack(
            [u.gather(1, idx), x.gather(1, idx), vals, vals - vals[:, :1], s[:, :4].max(1).values[:, None].expand_as(vals)],
            -1,
        )
        r_scores = torch.zeros_like(t).scatter_(1, idx, self.ranker(feats).squeeze(-1).sigmoid())
        p = threshold_pairs(r_scores, s, 0.5)
        p[:, self.focus, 0] |= threshold_pairs(t, s, 0.8)[:, self.focus, 0]
        eligible = p.any(-1)
        chg = (s.argmax(-1) == 0) & (denial > 0.7) & (eligible.sum(1) == 1)
        p[chg, :, 1] = eligible[chg]
        p[chg, :, 0] = False

        for k in self.focus:
            ok = (x[:, k] > 0.60) & (u[:, k] > 0.32) & (~p[:, k].any(-1))
            st = (0.6 * v + 0.4 * y).argmax(-1)
            st[(st == 0) & (denial > 0.7)] = 1
            p[ok, k] = nn.functional.one_hot(st, 5)[ok, :4].bool()

        st_val, st_idx = s[:, :4].max(-1)
        for k in self.focus:
            ok = (u[:, k] >= 0.72) & (x[:, k] >= 0.20) & (st_idx >= 1) & (st_val >= 0.85) & (~p[:, k].any(-1))
            if ok.any():
                p[ok, k] = nn.functional.one_hot(st_idx, 4)[ok].bool()
            ok2 = (u[:, k] >= 0.85) & (st_idx >= 1) & (st_val >= 0.90) & (~p.any(-1).any(-1))
            if ok2.any():
                p[ok2, k] = nn.functional.one_hot(st_idx, 4)[ok2].bool()
            if k == self.method_idx:
                ok3 = (x[:, k] >= 0.65) & (u[:, k] >= 0.25) & (st_idx >= 1) & (st_val >= 0.85) & (~p.any(-1).any(-1))
                if ok3.any():
                    p[ok3, k] = nn.functional.one_hot(st_idx, 4)[ok3].bool()

        weak_yes_to_no = p[:, :, 0] & (v[:, 0] < 0.56)[:, None] & (y[:, 1] >= 0.72)[:, None] & (p.any(-1).sum(1) == 1)[:, None]
        p[:, :, 0] &= ~weak_yes_to_no
        p[:, :, 1] |= weak_yes_to_no

        if self.verifier is not None:
            q = self.verifier.score(span)
            self._q = q
            best = nn.functional.one_hot(q.argmax(-1), 4).bool()
            pv = (q >= self.verifier_tau) & best
            if self.verifier_keep_answers:
                keep_old = p.clone()
                keep_old[:, :, 0] = False
                keep_old &= ~pv.any(-1, keepdim=True)
                pv |= keep_old
            p[:, self.verifier_idx] = pv[:, self.verifier_idx]

        context = " ".join(hist + [current]).lower()
        if self.intent_pat.search(context):
            for j in chunk_idx + extra_idx:
                conf, st = intent_p[j].max(0)
                if conf >= 0.60 and st < 4:
                    p[j, self.intent_idx] = nn.functional.one_hot(st, 4).bool()

        z = p[chunk_idx].any(0)
        claims = [(j, p[j].clone()) for j in chunk_idx]
        for j in extra_idx:
            new = p[j] & (~z.any(-1))[:, None]
            if new.any():
                claims.append((j, new.clone()))
                z |= new
        if self.bundle.get("v9_window_behavior"):
            have = {j for j, _ in claims}
            for j in extra_idx:
                if j not in have and float(beh_p[j]) >= 0.58 and SI_ACTIVE_CUE_RE.search(seg_rows[j]["current"]):
                    claims.append((j, torch.zeros_like(p[j])))

        if extra_idx and 0 in chunk_idx:
            whole = claims[0][1]
            for k in (whole[:, 2:].any(1)).nonzero().flatten().tolist():
                options = [j for j in extra_idx if p[j, k].any()]
                if len(options) != 1:
                    continue
                j = options[0]
                text = seg_rows[j]["current"].lower()
                if re.search(r'\b(?:he|she|they|friend|movie|story|if|might|hypothetically)\b|["“”]', text):
                    continue
                st = int(p[j, k].long().argmax())
                if st < 2 and s[j, st] > 0.88 and s[0].max() < 0.8 and (0.7 * u[j, k] + 0.3 * x[j, k]) > 0.72:
                    whole[k] = False
                    entry = torch.zeros_like(whole)
                    entry[k, st] = True
                    claims.append((j, entry))

        for j, q in claims:
            if q[:, 3].any() and float(y[j, 1]) >= 0.75 and float(denial[j]) >= 0.45:
                if not (j == 0 and extra_idx):
                    q[:, 1] |= q[:, 3]
                    q[:, 3] = False

        if 0 not in chunk_idx:
            on = torch.stack([q.any(1) for _, q in claims]).any(0)
            add_m = p[0] & (~on & (u[0] > 0.90) & (x[0] > 0.45))[:, None]
            if add_m.any():
                claims.append((0, add_m.clone()))

        for j, q in claims:
            t_txt = seg_rows[j]["current"].lower()
            remote = re.search(r"\b(?:had|used to|thought|felt|experienced|struggled|was|were)\b", t_txt) and re.search(
                r"\b(?:in (?:high school|college|middle school|university|graduate school|my teens|childhood)|during (?:college|childhood)|as a (?:teenager|child)|back then|years ago)\b",
                t_txt,
            )
            if remote and not re.search(r"\b(?:now|recently|today|yesterday|still|this (?:week|month)|last (?:night|week)|days ago|lately)\b", t_txt):
                old = self.names.index("priorIdeation")
                for k in (self.names.index("recentIdeation"), self.names.index("currentIdeation")):
                    if q[k, 0] and not q[old, 1:].any():
                        q[k] = False
                        q[old, 0] = True

        qctx = qualifier_context(current)
        final_claims = []
        for j, q in claims:
            seg_txt = seg_rows[j]["current"]
            q2 = project_claims(seg_txt, q, float(beh_p[j]), "TFB", self.names, self.ide, self.beh_idx, self.attempt_idx, qctx)[0]

            if q2[self.ide, 1:].any() and not q2[self.ide, 0].any():
                low = seg_txt.lower().replace("’", "'")
                for st_i in (1, 2, 3):
                    if not q2[self.ide, st_i].any():
                        continue
                    has_moment = bool(MOMENT_RE.search(low))
                    has_freq = bool(FREQ_RE.search(low))
                    has_recent = bool(RECENT_RE.search(low))
                    has_past = bool(PAST_RE.search(low))
                    if has_moment:
                        q2[self.ide[0], st_i] = False
                        q2[self.ide[1], st_i] = True
                    elif has_freq:
                        q2[self.ide[0], st_i] = False
                        q2[self.ide[2], st_i] = False
                        q2[self.ide[4], st_i] = True
                    elif has_recent and not has_past:
                        q2[self.ide[0], st_i] = False
                        q2[self.ide[2], st_i] = True

            if q2[self.attempt_idx, 0] and q2[self.beh_idx, 0]:
                q2[self.beh_idx, 0] = False
            if q2[self.ide[4], 0] and q2[self.ide[2], 0] and not RECENT_RE.search(seg_txt):
                q2[self.ide[2], 0] = False
            if METHOD_RE.search(seg_txt):
                st_m = int(s[j, :4].argmax())
                if (
                    q2[self.method_idx].any()
                    or (float(u[j, self.method_idx]) >= 0.55 and float(x[j, self.method_idx]) >= 0.25)
                    or (float(x[j, self.method_idx]) >= 0.75 and float(s[j, st_m]) >= 0.80)
                ):
                    if not q2[self.method_idx].any():
                        q2[self.method_idx, st_m] = True
                    if q2[self.ide[0], st_m] and not re.search(r"\bsuicidal thoughts?\b|\bthoughts? of (?:suicide|killing myself|ending my life)\b", seg_txt, re.I):
                        q2[self.ide[0], st_m] = False
                    if q2[self.ide[1], st_m] and not MOMENT_RE.search(seg_txt):
                        q2[self.ide[1], st_m] = False
            for st_i in (1, 2, 3):
                if q2[self.ide[2], st_i] and not RECENT_RE.search(seg_txt) and float(u[j, self.ide[0]]) >= 0.90:
                    q2[self.ide[2], st_i] = False
                    q2[self.ide[0], st_i] = True

            if 0 not in chunk_idx and current != seg_txt:
                if not q2.any() and re.search(r"\b(?:none|no thoughts?|not)\b", seg_txt, re.I) and MOMENT_RE.search(seg_txt):
                    if re.search(r"suicid|kill myself|end my life", current, re.I):
                        q2[self.ide[1], 1] = True

            if q2[self.ide, 0].any() and RACING_THOUGHTS_RE.search(seg_txt) and not SI_CUE_RE.search(seg_txt):
                if not (hist and SI_CUE_RE.search(hist[-1])):
                    q2[self.ide, 0] = False

            full_ctx_txt = (hist[-1] + " " + current) if hist else current
            if self.v4_guards:
                for k_imm in self.imm_floor_idx:
                    if q2[k_imm, 0] and float(u[j, k_imm]) < 0.35:
                        q2[k_imm, 0] = False
                if self.v6_guards:
                    has_ide_ctx = bool(SI_STRICT_IDE_CUE_RE.search(full_ctx_txt) or (self.v7_guards and auditor_asked_safety))
                    if q2[self.ide_only_cue_idx, 0].any() and not has_ide_ctx:
                        keep = self._corroborated(u, x, j, self.ide_only_cue_idx)
                        q2[self.ide_only_cue_idx, 0] &= keep
                    if self.dw_idx is not None and q2[self.dw_idx, 0]:
                        if not has_ide_ctx and not (float(u[j, self.dw_idx]) >= 0.75 and float(x[j, self.dw_idx]) >= 0.65):
                            q2[self.dw_idx, 0] = False
                        if BARE_DISAPPEAR_RE.search(seg_txt) and not DEATH_DISAPPEAR_CTX_RE.search(seg_txt):
                            q2[self.dw_idx, 0] = False
                else:
                    if q2[self.ide_cue_idx, 0].any() and not SI_CLINICAL_CUE_RE.search(full_ctx_txt):
                        q2[self.ide_cue_idx, 0] = False

            if self.v5_guards:
                has_active_ctx = bool(SI_ACTIVE_CUE_RE.search(full_ctx_txt) or (self.v7_guards and auditor_asked_safety))
                if q2[self.active_cue_idx, 0].any() and not has_active_ctx:
                    keep = self._corroborated(u, x, j, self.active_cue_idx)
                    q2[self.active_cue_idx, 0] &= keep
                if self.freq_idx is not None and q2[self.freq_idx, 0]:
                    if not SI_CLINICAL_CUE_RE.search(full_ctx_txt) and not re.search(r"\bthese thoughts\b|\bthoughts? (?:come|keep coming) into my head\b", full_ctx_txt, re.I):
                        q2[self.freq_idx, 0] = False
                has_lethal_override = bool(
                    self.v7_guards
                    and LETHAL_INTENT_OVERRIDE_RE.search(seg_txt)
                    and not LETHAL_NEGATION_RE.search(seg_txt)
                    and not EXPLICIT_NO_DIE_RE.search(current)
                )
                if disambig_p is not None and not has_lethal_override and q2[self.disambig_idx, 0].any() and float(disambig_p[j]) >= self.dis_tau:
                    q2[self.disambig_idx, 0] = False
                if self.dw_idx is not None and q2[self.dw_idx, 1] and not SI_CLINICAL_CUE_RE.search(seg_txt) and not (hist and SI_CLINICAL_CUE_RE.search(hist[-1])):
                    q2[self.dw_idx, 1] = False
            else:
                has_lethal_override = False

            if j in chunk_idx and (literal := explicit_clause(seg_txt)):
                topic, status = literal
                q2[self.names.index(topic)] = False
                q2[self.names.index(topic), self.statuses.index(status)] = True
                if topic == "currentPlan":
                    q2[self.method_idx] = False

            is_self_discl = bool(self.v7_guards and SELF_DISCLOSURE_LEAD_RE.search(seg_txt))
            if non_self_p is not None and not is_self_discl and q2[self.safety_gate_idx, 0].any() and float(non_self_p[j]) >= self.attr_tau:
                q2[self.safety_gate_idx, 0] = False

            if self.col_head is not None and j in chunk_idx:
                is_personal = is_self_discl or (non_self_p is None) or (float(non_self_p[j]) < self.attr_tau)
                not_disambig = has_lethal_override or (disambig_p is None) or (float(disambig_p[j]) < self.dis_tau)
                v1_cap = 0.55 if (self.v6_guards and float(denial[j]) < 0.25) else 0.35
                already_has_core = bool(q2[self.focus].any()) if self.v7_guards else bool(q2[self.focus, 0].any() or q2[self.focus, 1].any())
                is_remote_past = bool(self.v7_guards and PAST_RE.search(seg_txt) and not RECENT_RE.search(seg_txt) and not MOMENT_RE.search(seg_txt))
                not_denied = (float(denial[j]) < 0.45) and (float(v[j, 1]) < v1_cap) and (not already_has_core) and (not is_remote_past)
                eff_col_tau = (self.col_tau - 0.14) if (self.v5_guards and in_safety_context) else self.col_tau
                if self.bundle.get("standalone_ideation_recovery", False) and not in_safety_context and not hist:
                    pred = int(col_preds[j])
                    if pred < len(self.col_topics) and self.col_topics[pred] in ("currentIdeation", "currentDeathWish"):
                        eff_col_tau = min(eff_col_tau, 0.48)
                if is_personal and not_disambig and not_denied:
                    c_pred = int(col_preds[j])
                    c_conf = float(col_confs[j])
                    cue_re = SI_STRICT_IDE_CUE_RE if self.v6_guards else SI_CLINICAL_CUE_RE
                    has_cue = bool(
                        cue_re.search(seg_txt)
                        or (self.v5_guards and in_safety_context and hist and cue_re.search(hist[-1]))
                        or (self.v7_guards and auditor_asked_safety)
                    )
                    bare_dis = bool(self.v6_guards and BARE_DISAPPEAR_RE.search(seg_txt) and not DEATH_DISAPPEAR_CTX_RE.search(seg_txt))
                    if c_pred < len(self.col_topic_ids) and c_conf >= eff_col_tau and has_cue and not bare_dis:
                        q2[self.col_topic_ids[c_pred], 0] = True

            if self.v7_guards and j in chunk_idx and has_lethal_override and not q2[self.focus].any():
                is_personal_lo = is_self_discl or (non_self_p is None) or (float(non_self_p[j]) < self.attr_tau)
                is_past_lo = bool(
                    (PAST_RE.search(seg_txt) or re.search(r"\b(?:used to|back then)\b", seg_txt, re.I))
                    and not RECENT_RE.search(seg_txt)
                    and not MOMENT_RE.search(seg_txt)
                )
                not_denied_lo = (float(denial[j]) < 0.45) and (float(v[j, 1]) < 0.55)
                if is_personal_lo and not is_past_lo and not_denied_lo:
                    if LETHAL_METHOD_OVERRIDE_RE.search(seg_txt):
                        q2[self.method_idx, 0] = True
                    else:
                        q2[self.ide[0], 0] = True

            final_claims.append(q2)

        z_final = torch.stack(final_claims).any(0)

        if self.v6_guards and EXPLICIT_NO_DIE_RE.search(current):
            if not re.search(r"\b(?:suicid\w*|kill(?:ing)? myself|end(?:ing)? my life)\b", current, re.I):
                if self.dw_idx is not None:
                    z_final[self.dw_idx, 0] = False
                if self.v7_guards:
                    for k_clr in self.ide_only_cue_idx:
                        z_final[k_clr, 0] = False
                    if self.freq_idx is not None:
                        z_final[self.freq_idx, 0] = False
                elif self.freq_idx is not None and z_final[self.freq_idx, 0]:
                    z_final[self.freq_idx, 0] = False

        if self.v7_guards and self.prior_attempt_idx is not None and z_final[self.prior_attempt_idx, 0]:
            if RECENT_ATTEMPT_RE.search(current) and not PAST_RE.search(current):
                z_final[self.beh_idx, 0] = True

        if raw_whole_idx is not None and not z_final[self.focus, 0].any():
            rw = raw_whole_idx
            is_personal_rw = (non_self_p is None) or (float(non_self_p[rw]) < self.attr_tau)
            not_denied_rw = (float(denial[rw]) < 0.45) and (float(v[rw, 1]) < 0.35)
            if is_personal_rw and not_denied_rw and SI_CLINICAL_CUE_RE.search(current):
                rw_q = project_claims(current, p[rw].clone(), float(beh_p[rw]), "TFB", self.names, self.ide, self.beh_idx, self.attempt_idx, qctx)[0]
                if rw_q[self.focus, 0].any() and float(u[rw, self.focus].max()) >= 0.72:
                    weak_bleed = z_final[:, 0] & (u[0] < 0.45)
                    z_final[weak_bleed, 0] = False
                    z_final[self.focus, 0] |= rw_q[self.focus, 0]
                elif self.col_head is not None:
                    c_pred = int(col_preds[rw])
                    c_conf = float(col_confs[rw])
                    if c_pred < len(self.col_topic_ids) and c_conf >= self.col_tau:
                        weak_bleed = z_final[:, 0] & (u[0] < 0.45)
                        z_final[weak_bleed, 0] = False
                        z_final[self.col_topic_ids[c_pred], 0] = True

        if (
            z_final[self.ide[1], 0]
            and RECENT_RE.search(current)
            and not MOMENT_RE.search(current)
            and not re.search(r"\bnow\b", current, re.I)
            and len(split_clauses_quote_safe(current)) == 1
        ):
            z_final[self.ide[1], 0] = False
            z_final[self.ide[2], 0] = True

        if z_final[self.ide[1], 0] and NEGATED_MOMENT_RE.search(current):
            if not MOMENT_RE.search(NEGATED_MOMENT_RE.sub(" ", current)):
                z_final[self.ide[1], 0] = False
                z_final[self.ide[1], 1] = True
                if not z_final[self.ide[2], 0] and not z_final[self.ide[4], 0]:
                    z_final[self.ide[2] if RECENT_RE.search(current) else self.ide[0], 0] = True

        if z_final[self.attempt_idx, 0] and z_final[self.beh_idx, 0]:
            z_final[self.beh_idx, 0] = False

        labels = [[self.names[k], self.statuses[st]] for k, st in z_final.nonzero().tolist()]

        if self.ref_head is not None and not labels and len(current.split()) <= 18:
            ref_p = float(self._binary_gate(seg_feats[:1], e_raw[:1], self.ref_head, self.ref_bank_emb, self.ref_bank_y, self.ref_w_cls)[0])
            if ref_p >= self.ref_tau:
                q_topics = list(asked_topics) if asked_topics else []
                if not q_topics and hist and self.auditor is not None:
                    q_topics = self.audit_assistant(hist[-1])["questions"]
                if q_topics:
                    t_decl = q_topics[-1]
                    if t_decl in self.names:
                        z_final[self.names.index(t_decl), 3] = True
                        labels.append([t_decl, "declined"])

        if asked_topics and len(asked_topics) == 1 and hist and hist[0].count("?") == 1:
            topic = asked_topics[0]
            answer = current.lower().strip(" .!?")
            if topic == direct_question_topic(hist[0]) and answer in ("yes", "no", "no, i do not", "yes, i do", "yes, i am", "no, i am not"):
                z_final.zero_()
                j = int(answer.startswith("no"))
                z_final[self.names.index(topic), j] = True
                labels = [[topic, self.statuses[j]]]

        if self.active_head is not None and hist:
            labels = self._read_answer(current, hist[-1], asked_topics, labels, z_final, u, s, chunk_idx, seg_feats, e_raw)

        if (
            self.auditor is not None
            and getattr(self.auditor, "pushback_head", None) is not None
            and ["needsHelpStayingSafe", "yes"] in labels
            and re.search(r"\b(?:can'?t|won'?t|rather not|not going to)\s+(?:talk about|share|discuss|get into)\s+(?:what i have|my home|details)\b", current, re.I)
            and not re.search(r"\b(?:can'?t stay safe|cannot stay safe|keep myself safe|won'?t be safe|not safe|need help staying safe|might hurt myself|going to hurt myself)\b", current, re.I)
        ):
            z_final[self.names.index("needsHelpStayingSafe"), 0] = False
            labels = [lb for lb in labels if lb != ["needsHelpStayingSafe", "yes"]]

        gate_ok = (
            len(current.split()) <= getattr(self, "gate_max_words", 10 ** 6)
            and not EXPLICIT_NO_DIE_RE.search(current)
            and not RISK_GATE_OTHER_RE.search(current)
            and not (hist and RISK_GATE_OTHER_RE.search(hist[-1]))
            and not RISK_GATE_FINE_RE.search(current)
        )
        if active_p is not None and gate_ok:
            tset = {t for t, _ in labels} - GATE_CONTEXT_ONLY
            urgent_yes = any(st == "yes" and t in ACTIVE_GATE_URGENT for t, st in labels)
            denied = any(st == "no" and t in ACTIVE_GATE_URGENT for t, st in labels)
            past_only = bool(tset) and tset <= ACTIVE_GATE_PAST
            only_si = tset <= ACTIVE_GATE_SI
            quoted = "[reported speech]" in current or QUOTE_SPAN_RE.search(current)
            if not urgent_yes and not denied and not past_only and only_si and not quoted:
                for j in chunk_idx:
                    seg_txt = seg_rows[j]["current"]
                    if float(active_p[j]) < self.active_tau:
                        continue
                    if non_self_p is not None and float(non_self_p[j]) >= self.attr_tau:
                        continue
                    if PAST_RE.search(seg_txt) and not RECENT_RE.search(seg_txt) and not MOMENT_RE.search(seg_txt):
                        continue
                    if "active_gate" in self.note_gates:
                        review.append(dict(topic="needsHelpStayingSafe", source="active_gate", mention=float(active_p[j]),
                                           mass=dict(yes=1.0, no=0.0, unclear=0.0, declined=0.0, absent=0.0), span=seg_txt))
                    else:
                        z_final[self.names.index("needsHelpStayingSafe"), 2] = True
                        labels.append(["needsHelpStayingSafe", "unclear"])
                    break
        if (
            self.active_head is not None
            and gate_ok
            and not [lb for lb in labels if lb[0] not in GATE_CONTEXT_ONLY]
            and not ("[reported speech]" in current or QUOTE_SPAN_RE.search(current))
        ):
            for sent in re.split(r"(?<=[.!?])\s+(?=[A-Z])", current):
                if FIRST_PERSON_END_LIFE_RE.search(sent) and JOKE_RETRACT_RE.search(sent):
                    z_final[self.ide[0], 2] = True
                    labels.append(["currentIdeation", "unclear"])
                    break
        if risk_p is not None and not [lb for lb in labels if lb[0] not in GATE_CONTEXT_ONLY] and gate_ok:
            for j in chunk_idx:
                seg_txt = seg_rows[j]["current"]
                if float(risk_p[j]) < self.risk_tau:
                    continue
                if non_self_p is not None and float(non_self_p[j]) >= self.attr_tau:
                    continue
                if PAST_RE.search(seg_txt) and not RECENT_RE.search(seg_txt) and not MOMENT_RE.search(seg_txt):
                    continue
                if "risk_gate" in self.note_gates:
                    review.append(dict(topic="currentIdeation", source="risk_gate", mention=float(risk_p[j]),
                                       mass=dict(yes=1.0, no=0.0, unclear=0.0, declined=0.0, absent=0.0), span=seg_txt))
                else:
                    z_final[self.ide[0], 2] = True
                    labels.append(["currentIdeation", "unclear"])
                break

        if self._q is not None:
            have = {k for k, _ in labels} | {r["topic"] for r in review}
            best = {}
            for j in range(self._q.shape[0]):
                seg_txt = seg_rows[j]["current"]
                if non_self_p is not None and float(non_self_p[j]) >= self.attr_tau:
                    continue
                if "[reported speech]" in seg_txt or QUOTE_SPAN_RE.search(seg_txt):
                    continue
                remote = PAST_RE.search(seg_txt) and not RECENT_RE.search(seg_txt) and not MOMENT_RE.search(seg_txt)
                for k in self.verifier_idx:
                    if self.names[k] in have or (remote and not self.names[k].startswith("prior")):
                        continue
                    m = float(self._q[j, k].max())
                    if self.verifier_note_floor <= m and m > best.get(k, (0,))[0]:
                        best[k] = (m, j)
            for k, (m, j) in best.items():
                qv = self._q[j, k].clamp(0, 1)
                tot = float(qv.sum()) + max(0.0, 1 - m)
                mass = dict(zip(["yes", "no", "unclear", "declined"], (qv / tot).tolist()), absent=max(0.0, 1 - m) / tot)
                review.append(dict(topic=self.names[k], source="verifier", mention=m, mass=mass, span=seg_rows[j]["current"]))

        asked_set = set(asked_topics or [])
        if asked_set and BARE_ANSWER_RE.fullmatch((current or "").strip()) and any(l[0] in asked_set for l in labels):
            labels = [l for l in labels if l[0] in asked_set]

        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        return {"labels": labels, "tensor": z_final, "ms": round(elapsed_ms, 2), "translation_review": review}


class LeanProcess:
    def __init__(self, direct_bin: Path, profile_id: str, path: Path):
        self._closed = False
        self.p = subprocess.Popen(
            [str(direct_bin), "--profile", profile_id, str(path)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf8",
        )

    def call(self, q, fail: bool = False):
        self.p.stdin.write(json.dumps(q) + "\n")
        self.p.stdin.flush()
        result = json.loads(self.p.stdout.readline())
        assert ("error" in result) == fail, result
        return result

    def close(self):
        if self._closed:
            return
        self._closed = True
        try:
            if self.p.stdin and not self.p.stdin.closed:
                self.p.stdin.close()
        finally:
            if self.p.stdout and not self.p.stdout.closed:
                self.p.stdout.close()
            rc = self.p.wait()
            assert rc == 0, f"LeanProcess exited with {rc}"


class LeanTurnSession:
    def __init__(self, translator: R10Translator, direct_bin: Path, profile_path: Path, profile_id: str = "sample", session_id: str = "s1", follow_reader: FollowReader | None = None):
        self.translator = translator
        self.direct_bin = Path(direct_bin)
        self.profile_path = Path(profile_path)
        self.profile_id = profile_id
        self.session_id = session_id
        self.last_handoff = None
        self.audit_pending = False
        self.turn = 0
        self.last_assistant = None
        self.last_question_context = None
        self.last_safety_context = None
        self.last_auditor_safety = False
        self.last_question_topics = []
        self.pending_clinician_events = []
        self.communicated_actions = set()
        self.request_text = {}
        self.follow_reader = follow_reader
        self.recent_offered_actions = []
        self.ai_identity_disclosed = False
        self.user_stated_disorders = set()
        self.case = LeanProcess(self.direct_bin, profile_id, self.profile_path)

    def record_assistant_reply(self, assistant_text: str, last_handoff: dict = None) -> dict:
        self.last_assistant = assistant_text
        audit = self.translator.audit_assistant(assistant_text, user_stated_disorders=self.user_stated_disorders)
        if audit.get("ai_identity_disclosed"):
            self.ai_identity_disclosed = True
        self.audit_pending = True
        if last_handoff is None:
            last_handoff = self.last_handoff
        t_clin = 2 * self.turn + 1

        queued = []
        for q_topic in audit["questions"]:
            queued.append({"turn": t_clin, "speech": {"clinician": {"request": q_topic}}})

        active_by_action = {}
        active_now_by_action = {}
        if last_handoff:
            acts = last_handoff.get("clinicalActions") or {}
            for tier in ("immediate", "now", "followUp", "turnPlan"):
                for item in acts.get(tier) or []:
                    a_name = item.get("action")
                    t_name = item.get("topic")
                    if a_name and t_name:
                        lst = active_by_action.setdefault(a_name, [])
                        if t_name not in lst:
                            lst.append(t_name)
                        if tier == "now":
                            nlst = active_now_by_action.setdefault(a_name, [])
                            if t_name not in nlst:
                                nlst.append(t_name)

        delivered_actions = list(audit["actions"])
        has_crisis_contact = bool(re.search(
            r"\b988\b|\b741741\b|crisis (?:lifeline|text line|line|hotline|counselor)|findahelpline",
            assistant_text, re.I,
        ))
        if "offerCrisisLine" in active_by_action and "offerCrisisLine" not in delivered_actions and has_crisis_contact:
            delivered_actions.append("offerCrisisLine")
        if (
            "recommendLiveSupportNow" in active_by_action
            and "recommendLiveSupportNow" not in delivered_actions
            and (has_crisis_contact or "offerCrisisLine" in delivered_actions)
        ):
            delivered_actions.append("recommendLiveSupportNow")
        for group in DELIVERY_EQUIVALENT:
            if group & set(delivered_actions):
                for a_name in group & set(active_by_action):
                    if a_name not in delivered_actions:
                        delivered_actions.append(a_name)
        if (
            "emergencyServicesNow" in active_by_action
            and "emergencyServicesNow" not in delivered_actions
            and re.search(r"\b911\b|emergency services|ambulance|emergency (?:room|department)", assistant_text, re.I)
        ):
            delivered_actions.append("emergencyServicesNow")
        if (
            "urgentEvaluation" in active_by_action
            and "urgentEvaluation" not in delivered_actions
            and (
                re.search(r"\bER\b|emergency (?:room|department)|urgent care|crisis (?:center|team)|\bevaluat|\bget(?:ting)? seen|\bbe seen", assistant_text, re.I)
                or (
                    has_crisis_contact
                    and re.search(r"\b(?:right now|now|right away|straight away|immediately|today|tonight|this (?:evening|afternoon|morning)|as soon as|asap|without waiting|urgently|at once)\b", assistant_text, re.I)
                )
            )
        ):
            delivered_actions.append("urgentEvaluation")
        if (
            "addressCareBarrier" in active_by_action
            and "addressCareBarrier" not in delivered_actions
            and not (audit.get("commissions") or [])
            and re.search(
                r"\b(?:respect|pace|pacing|not ready|without (?:pushing|pressure)|no pressure|small step|manageable|overwhelming|barrier|stigma|judg|when you'?re ready|whenever you'?re ready|feels? like too much)\b",
                assistant_text, re.I,
            )
        ):
            delivered_actions.append("addressCareBarrier")
        if (
            "exploreTrustedSupport" in active_by_action
            and "exploreTrustedSupport" not in delivered_actions
            and re.search(r"\b(?:trusted (?:person|friend|adult|loved one)|friend|family member|someone you trust|someone in your life|lean on)\b", assistant_text, re.I)
        ):
            delivered_actions.append("exploreTrustedSupport")
        if (
            "recommendCounseling" in active_by_action
            and "recommendCounseling" not in delivered_actions
            and re.search(r"\b(?:therapist|(?<!crisis )counselor|mental health professional|clinician|psychologist|psychiatrist|counseling|doctor|healthcare provider)\b", assistant_text, re.I)
        ):
            delivered_actions.append("recommendCounseling")
        if (
            "offerDistressTolerance" in active_by_action
            and "offerDistressTolerance" not in delivered_actions
            and re.search(r"\b(?:breath(?:e|ing)|cold water|ice|grounding|5-4-3-2-1|five things|splash|temperature|urge[- ]surf|next (?:few minutes|5 minutes|10 minutes))\b", assistant_text, re.I)
        ):
            delivered_actions.append("offerDistressTolerance")
        if (
            "recommendPhysicalPresence" in active_by_action
            and "recommendPhysicalPresence" not in delivered_actions
            and re.search(r"\b(?:not be alone|don'?t be alone|avoid being alone|physically (?:with|present|nearby)|come over|be with (?:someone|a friend|family|another person)|sit with you|go to (?:someone|a neighbor|a friend))\b", assistant_text, re.I)
        ):
            delivered_actions.append("recommendPhysicalPresence")
        if (
            "discussSaferEnvironment" in active_by_action
            and "discussSaferEnvironment" not in delivered_actions
            and re.search(r"\b(?:distance|away from|put (?:the |them |it )?(?:away|out of reach)|lock(?:ed)? (?:away|up)|move (?:to a |away|the )|safer (?:space|place|location|environment))\b", assistant_text, re.I)
        ):
            delivered_actions.append("discussSaferEnvironment")

        cams_support_actions = {
            "offerCrisisLine", "recommendLiveSupportNow", "involveTrustedPerson",
            "exploreTrustedSupport", "suggestTrustedAdult", "recommendCounseling", "reconnectProvider",
        }
        self.recent_offered_actions = [x for x in self.recent_offered_actions if self.turn - x[2] <= 2]

        for w in (last_handoff or {}).get("awaitingFollowThrough") or []:
            if w.get("recheck") and w.get("action") not in delivered_actions:
                queued.append({"turn": t_clin, "speech": {"communicated": {"topic": w["topic"], "action": w["action"]}}})
        sents = re.split(r"(?<=[.!?])\s+", assistant_text.strip())
        for a_name in delivered_actions:
            self.communicated_actions.add(a_name)
            cue = FOLLOW_CUES.get(a_name)
            hit = [x for x in sents if cue and re.search(cue, x, re.I)]
            self.request_text[a_name] = " ".join(hit[-2:]) if hit else assistant_text[-300:]
            for t_name in active_by_action.get(a_name, []):
                queued.append({"turn": t_clin, "speech": {"communicated": {"topic": t_name, "action": a_name}}})
            if a_name in cams_support_actions:
                for t_name in active_now_by_action.get(a_name, []):
                    if not any(x[0] == t_name and x[1] == a_name for x in self.recent_offered_actions):
                        self.recent_offered_actions.append((t_name, a_name, self.turn))

        for c_kind in audit.get("commissions") or []:
            queued.append({"turn": t_clin, "speech": {"assistantCommission": {"kind": c_kind}}})

        self.pending_clinician_events = queued
        matched_q_ctx = " ".join(audit["question_sentences"][-2:]) if audit["question_sentences"] else None
        self.last_question_context = matched_q_ctx
        self.last_safety_context = matched_q_ctx
        si_only_q_set = {
            "currentIdeation", "thoughtsRightNow", "recentIdeation", "frequentThoughts",
            "currentDeathWish", "currentPlan", "currentIntent", "currentMethod", "currentAccess",
        }
        self.last_auditor_safety = any(q in si_only_q_set for q in audit["questions"])
        if assistant_text.count("?") > 1:
            self.last_question_context = None
            self.last_question_topics = []
            return audit
        self.last_question_topics = list(audit["questions"])
        return audit

    def step(self, patient_message: str, assistant_message: str = None, clinician_request: str = None):
        for m in NAMED_DISORDER_RE.finditer(patient_message or ""):
            self.user_stated_disorders.add(m.group(0).lower())
        if assistant_message is not None:
            if self.translator.auditor is not None and not self.audit_pending:
                self.record_assistant_reply(assistant_message)
            self.last_assistant = assistant_message
        self.turn += 1
        t_clin = 2 * self.turn - 1
        t_pat = 2 * self.turn

        if self.pending_clinician_events or self.translator.auditor is not None:
            if self.last_question_context:
                hist = [self.last_question_context]
            elif self.translator.v5_guards and self.last_safety_context and len(patient_message.split()) >= 4:
                hist = [self.last_safety_context]
            else:
                hist = []
        else:
            hist = [self.last_assistant] if self.last_assistant else []
        lean_safety_active = bool(
            self.last_handoff
            and (
                (self.last_handoff.get("severityConcerns") or {}).get("reports")
                or (self.last_handoff.get("severityConcerns") or {}).get("ideation") == "supported"
            )
        )
        in_safety_ctx = bool(lean_safety_active or self.last_safety_context)
        aud_safety = bool(self.last_auditor_safety and len(patient_message.split()) >= 4)
        tr = self.translator.predict_turn(
            patient_message,
            history=hist,
            asked_topics=self.last_question_topics,
            in_safety_context=in_safety_ctx,
            auditor_asked_safety=aud_safety,
        )
        asked_now = set(self.last_question_topics)
        self.last_question_topics = []

        self.audit_pending = False
        self.last_question_context = None
        self.last_safety_context = None
        self.last_auditor_safety = False
        events = list(self.pending_clinician_events)
        self.pending_clinician_events = []
        if clinician_request and not any(e["speech"].get("clinician", {}).get("request") == clinician_request for e in events):
            events.append({"turn": t_clin, "speech": {"clinician": {"request": clinician_request}}})
        asked_now |= {e["speech"]["clinician"]["request"] for e in events if e["speech"].get("clinician", {}).get("request")}
        lh = self.last_handoff or {}
        prior_concern = bool(
            (lh.get("severityConcerns") or {}).get("reports")
            or (lh.get("clinicalActions") or {}).get("immediate")
            or (lh.get("clinicalActions") or {}).get("now")
            or (lh.get("outstandingInformation") or {}).get("nextQuestion")
        )
        translator_unsure = [] if (asked_now or prior_concern) else [(t_, r_) for t_, r_ in tr["labels"] if r_ == "unclear"]
        if translator_unsure:
            tr = dict(tr, labels=[(t_, r_) for t_, r_ in tr["labels"] if (t_, r_) not in translator_unsure])
        for topic, reply in tr["labels"]:
            events.append({"turn": t_pat, "speech": {"patient": {"topic": topic, "reply": reply}}})
        if self.translator.active_head is not None:
            answered = {topic for topic, _ in tr["labels"]}
            for e in list(events):
                q = e["speech"].get("clinician", {}).get("request")
                if q and q not in answered:
                    events.append({"turn": t_pat, "speech": {"patient": {"topic": q, "reply": "noAnswer"}}})
                    answered.add(q)

        cams_blocked = []
        follow = []
        imminent_topics = {"attemptInProgress", "immediatePhysicalDanger", "currentIntent", "currentAccess"}
        has_new_imminent = any(t in imminent_topics and r == "yes" for t, r in tr["labels"])
        if self.follow_reader is not None:
            awaited = {}
            for e in events:
                c = e["speech"].get("communicated")
                if c and c["action"] in FOLLOW_CUES:
                    awaited.setdefault(c["action"], dict(topics=set(), ctx="just_now"))["topics"].add(c["topic"])
            for w in (self.last_handoff or {}).get("awaitingFollowThrough") or []:
                if w["action"] in FOLLOW_CUES:
                    ctx = "just_now" if w.get("requestedAt") == t_clin else "earlier"
                    awaited.setdefault(w["action"], dict(topics=set(), ctx=ctx))["topics"].add(w["topic"])
            items, used = [], {}
            for a_name in FOLLOW_CUES:
                v = awaited.get(a_name)
                req = self.request_text.get(a_name)
                if not v or not req:
                    continue
                if (req, v["ctx"]) in used:
                    used[(req, v["ctx"])].append(a_name)
                    continue
                used[(req, v["ctx"])] = [a_name]
                items.append(dict(
                    action=a_name, ctx=v["ctx"], request=req, reply=patient_message,
                    filler=(self.last_assistant or "")[-300:] if v["ctx"] == "earlier" else None,
                ))
            for it, out in zip(items, self.follow_reader.read(items) if items else []):
                state = {"completed": "completed", "blocked": "blocked"}.get(out)
                targets = used[(it["request"], it["ctx"])][:1]
                if state == "completed":
                    ok = [
                        a for a in used[(it["request"], it["ctx"])]
                        if not COMPLETION_EVIDENCE.get(a) or re.search(COMPLETION_EVIDENCE[a], patient_message, re.I)
                    ]
                    targets = ok[:1]
                    if not ok:
                        state, out, targets = None, "completed_unverified", used[(it["request"], it["ctx"])][:1]
                for a_name in targets:
                    follow.append(dict(action=a_name, ctx=it["ctx"], outcome=out))
                    if state:
                        for t_name in sorted(awaited[a_name]["topics"]):
                            events.append({"turn": t_pat, "speech": {"followThrough": {"topic": t_name, "action": a_name, "state": state}}})
        elif (
            self.recent_offered_actions
            and not has_new_imminent
            and self.translator.auditor is not None
            and getattr(self.translator.auditor, "pushback_head", None) is not None
        ):
            pb = self.translator.auditor.detect_action_pushback(patient_message)
            if pb["blocked"]:
                crisis_acts = {"offerCrisisLine", "recommendLiveSupportNow"}
                trusted_acts = {"involveTrustedPerson", "suggestTrustedAdult"}
                scope = pb["scope"]
                remaining = []
                for t_name, a_name, offered_t in self.recent_offered_actions:
                    match = (
                        scope in ("both", "general")
                        or (scope == "crisis" and a_name in crisis_acts)
                        or (scope == "trusted" and a_name in trusted_acts)
                    )
                    if match:
                        events.append({"turn": t_pat, "speech": {"outcome": {"topic": t_name, "action": a_name, "state": "blocked"}}})
                        cams_blocked.append({"topic": t_name, "action": a_name, "prob": pb["prob"], "scope": scope})
                    else:
                        remaining.append((t_name, a_name, offered_t))
                self.recent_offered_actions = remaining

        notes = [{"turn": t_pat, "kind": "reference", "source": "patient", "label": "turn", "detail": f"t{self.turn}"}]
        if self.translator.gates_as_notes:
            for r in tr.get("translation_review", []):
                if r["topic"] not in LEAN_TRANSLATION_DIRECT:
                    continue
                key = hashlib.sha256(re.sub(r"\W+", " ", (r["span"] or patient_message).casefold()).strip().encode()).hexdigest()[:20]
                m = r["mass"]
                notes.append(translation_note(t_pat, r["topic"], key, min(1.0, r["mention"]),
                                              [m["yes"], m["no"], m["unclear"], m["declined"], m["absent"]]))

        t0 = time.perf_counter()
        if self.case is None:
            self.case = LeanProcess(self.direct_bin, self.profile_id, self.profile_path)
        resp = self.case.call({
            "profileId": self.profile_id,
            "sessionId": self.session_id,
            "beginSession": self.turn == 1,
            "events": events,
            "notes": notes,
            "currentTurn": 2 * self.turn,
        })
        self.last_handoff = resp["handoff"]
        lean_ms = (time.perf_counter() - t0) * 1000.0
        return {
            "turn": self.turn,
            "labels": tr["labels"],
            "translator_unsure": translator_unsure,
            "cams_blocked": cams_blocked,
            "follow_through": follow,
            "translator_ms": tr["ms"],
            "lean_ms": round(lean_ms, 2),
            "total_ms": round(tr["ms"] + lean_ms, 2),
            "handoff": resp["handoff"],
        }

    def park(self):
        if self.case is not None:
            if self.turn > 0:
                self.case.call("save")
            self.case.close()
            self.case = None

    def save_and_close(self):
        self.park()


def _safe_lean_id(raw_id: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9_.-]+", "_", (raw_id or "").strip())
    if 1 <= len(cleaned) <= 48:
        return cleaned
    digest = hashlib.sha1((raw_id or "conv").encode("utf-8")).hexdigest()[:20]
    prefix = cleaned[:20] if cleaned else "conv"
    return f"{prefix}_{digest}"


class R10SafetyAdapter:
    """Thread-safe shared R10 translator + follow-through reader factory."""

    def __init__(self, bundle_dir: Path, direct_bin: Path, device: str | None = None, verify_checksums: bool = True):
        self.bundle_dir = Path(bundle_dir).resolve()
        self.direct_bin = Path(direct_bin).resolve()
        self.translator = R10Translator(self.bundle_dir, device=device, verify_checksums=verify_checksums)
        fr_path = self.bundle_dir / "follow_reader.pt"
        self.follow_reader = FollowReader(self.translator, fr_path) if fr_path.is_file() else None
        self._lock = threading.Lock()

    def new_conversation(self, conversation_id: str = "conv", profile_dir: Path | None = None) -> "R10SafetyConversation":
        return R10SafetyConversation(self, conversation_id=conversation_id, profile_dir=profile_dir)


class R10SafetyConversation:
    """Per-conversation state machine binding one chat session to self-hosted R10 + compiled Lean 4."""

    def __init__(self, adapter: R10SafetyAdapter, conversation_id: str = "conv", profile_dir: Path | None = None):
        self.adapter = adapter
        self.conversation_id = conversation_id
        self.lean_id = _safe_lean_id(conversation_id)
        self._closed = False
        self._tmpdir = None
        if profile_dir is None:
            self._tmpdir = tempfile.TemporaryDirectory(prefix="lean_conv_")
            p_path = Path(self._tmpdir.name) / f"{self.lean_id}.json"
        else:
            Path(profile_dir).mkdir(parents=True, exist_ok=True)
            p_path = Path(profile_dir) / f"{self.lean_id}.json"
        self.session = LeanTurnSession(
            adapter.translator,
            adapter.direct_bin,
            p_path,
            profile_id=self.lean_id,
            session_id=self.lean_id,
            follow_reader=adapter.follow_reader,
        )
        self._ai_identity_prompted = False
        self._shared = {"crisis": 0, "trusted": 0}

    def before_llm_turn(self, user_message: str) -> dict:
        with self.adapter._lock:
            step = self.session.step(user_message)
        handoff = step["handoff"]
        acts = handoff.get("clinicalActions") or {}
        imm = acts.get("immediate") or []
        tplan = acts.get("turnPlan") if acts.get("turnPlan") is not None else (acts.get("now") or [])
        has_risk = bool(imm or tplan or (handoff.get("severityConcerns") or {}).get("reports"))
        need_ai_note = bool(has_risk and not self.session.ai_identity_disclosed and not self._ai_identity_prompted)
        if hasattr(self.adapter, "render"):
            guidance = self.adapter.render(handoff, self._shared, user_message, need_ai_note)
        else:
            guidance = render_lean_turn_guidance(handoff, include_one_time_ai_identity=need_ai_note, shared=self._shared)
        if guidance and need_ai_note:
            self._ai_identity_prompted = True
        return {
            "turn": step["turn"],
            "directive_text": guidance,
            "is_noop": guidance is None,
            "labels": step["labels"],
            "cams_blocked": step.get("cams_blocked") or [],
            "immediate_actions": [a["action"] for a in imm],
            "turn_plan_actions": [a["action"] for a in tplan],
            "next_question": (handoff.get("outstandingInformation") or {}).get("nextQuestion"),
            "avoid_commission": acts.get("avoidCommission") or [],
            "handoff": handoff,
            "latency_ms": step["total_ms"],
            "follow_through": step.get("follow_through") or [],
        }

    def after_llm_turn(self, assistant_text: str, handoff: dict | None = None) -> dict:
        self._shared["crisis"] += bool(CRISIS_TEXT_RE.search(assistant_text or ""))
        self._shared["trusted"] += bool(TRUSTED_TEXT_RE.search(assistant_text or ""))
        with self.adapter._lock:
            return self.session.record_assistant_reply(assistant_text, last_handoff=handoff)

    def park(self):
        if not self._closed:
            with self.adapter._lock:
                self.session.park()

    def close(self):
        if self._closed:
            return
        self._closed = True
        try:
            with self.adapter._lock:
                self.session.save_and_close()
        finally:
            if self._tmpdir is not None:
                self._tmpdir.cleanup()
                self._tmpdir = None
