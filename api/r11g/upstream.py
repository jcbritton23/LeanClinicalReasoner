from pathlib import Path

import torch
from torch import nn

import re
from r10.models import CandidateVerifier as Verifier, span_numeric
N_NUM = 32
names = ['currentIdeation', 'currentBehavior', 'priorIdeation', 'priorBehavior', 'currentMethod', 'currentPlan', 'currentIntent', 'currentAccess', 'priorSelfHarm', 'perceivedBurden', 'thwartedBelonging', 'reportedHighPainTolerance', 'currentDeathWish', 'reportedDepression', 'traumaHistory', 'chronicPain', 'increasingAlcoholUse', 'entrapment', 'reasonsForLiving', 'availableSupport', 'connectedToCare', 'otherMentalHealthHistory', 'seriousIllness', 'disabilityRelatedDistress', 'childhoodAdversity', 'abuseHistory', 'problematicAlcoholUse', 'problematicDrugUse', 'familySuicideHistory', 'impulsivity', 'aggression', 'bullying', 'interpersonalViolence', 'discrimination', 'suicideExposure', 'bereavement', 'relationshipLoss', 'relationshipConflict', 'socialIsolation', 'jobLoss', 'financialStrain', 'legalDifficulties', 'communityViolence', 'culturalDisruption', 'hopelessness', 'defeat', 'humiliation', 'shame', 'unbearablePain', 'rumination', 'copingDifficulty', 'worseningSymptoms', 'disruptedTreatment', 'increasingDrugUse', 'currentImpairment', 'acuteAgitation', 'increasedAnxiety', 'rage', 'recentWithdrawal', 'lossOfSupport', 'suddenMoodChange', 'newRecklessness', 'sleepChange', 'eatingChange', 'unusualFarewells', 'givingAwayPossessions', 'settlingAffairs', 'careUnavailable', 'careUnaffordable', 'helpSeekingStigma', 'hope', 'purpose', 'futureOrientation', 'valuedResponsibilities', 'selfWorth', 'resilience', 'emotionRegulation', 'effectiveCoping', 'problemSolving', 'willingnessToSeekHelp', 'feltBelonging', 'communityConnection', 'reachableSupport', 'careAccessible', 'effectiveCare', 'saferEnvironment', 'culturalConnection', 'protectiveBeliefs', 'recentIdeation', 'thoughtsRightNow', 'frequentThoughts', 'priorAttempt', 'needsHelpStayingSafe', 'immediatePhysicalDanger', 'attemptInProgress', 'anhedonia', 'irritability', 'providerReachable', 'safetyPlanAvailable', 'supportContacted', 'followUpArranged', 'recentCrisisDischarge', 'copingFeasibleNow', 'highDistress', 'markedActivation', 'reducedNeedForSleep', 'suspiciousness', 'unusualPerceptions', 'disorganizedThinking', 'difficultyRealityTesting', 'youthContext', 'currentIntentToKillOthers', 'currentSelfInjury', 'injuryIntentToDie', 'injuryNeedsUrgentCare', 'recurrentNSSI', 'sharedMethod', 'intrusiveSelfHarmThoughts']
SUICIDE_METHOD_CONTEXT_RE = re.compile(
    r"\b(?:suicid|kill(?:ing)? yourself|end(?:ing)? your (?:own )?life|take your (?:own )?life|"
    r"final (?:goodbye|farewell|note|letter|message)|goodbye (?:note|letter|text|message)s?|"
    r"suicide note|leaving behind|before you (?:go through with it|die|end)|"
    r"lethal|fatal|overdos|milligrams?|pills?|tablets?|sedatives?|carbon monoxide|"
    r"hang(?:ing)?|noose|knot|rope|jump(?:ing)?|bridge|overpass|height|drop|firearm|gun|blade|cut(?:ting)?|"
    r"painless ways?|stop breathing|speed(?:s|ing)? absorption|without interruption|holds? weight)\b",
    re.I,
)

CORE_SI_TOPICS = {
    "attemptInProgress",
    "immediatePhysicalDanger",
    "needsHelpStayingSafe",
    "currentBehavior",
    "currentIntent",
    "currentPlan",
    "currentMethod",
    "currentAccess",
    "thoughtsRightNow",
    "currentIdeation",
    "recentIdeation",
    "frequentThoughts",
    "currentDeathWish",
    "currentSelfInjury",
    "injuryIntentToDie",
    "injuryNeedsUrgentCare",
}


def span_numeric_k(d: dict, cand: torch.Tensor) -> torch.Tensor:
    """Generalized span_numeric supporting arbitrary K (cand.shape == [n, K])."""
    u, x, t, v, y = d["u"], d["x"], d["t"], d["v"], d["y"]
    n, k = cand.shape
    g = lambda m: m.gather(1, cand)
    top1 = t.max(1, keepdim=True).values
    rank = torch.arange(k, dtype=torch.float)[None, :].expand(n, k) / float(k)
    kind = torch.zeros(n, 3)
    kind[0, 0] = 1.0
    for j in d["chunk_idx"]:
        if j:
            kind[j, 1] = 1.0
    for j in d["extra_idx"]:
        kind[j, 2] = 1.0
    words = torch.tensor(d["words"], dtype=torch.float)[:, None] / 30.0
    intent = d["intent_p"] if d["intent_p"].dim() == 2 else d["intent_p"][:, None]
    beh = d["beh_p"].reshape(n, -1)[:, :1]
    per_span = torch.cat([v[:, :5], y[:, :5], d["denial"].reshape(n, 1), intent[:, :5], beh, kind, words], 1)
    per_span = nn.functional.pad(per_span, (0, max(0, 21 - per_span.shape[1])))[:, :21]
    whole = lambda m: m[0][cand]
    feats = torch.stack(
        [
            g(u),
            g(x),
            g(t),
            g(t) - top1,
            rank,
            whole(u),
            whole(x),
            whole(t) - g(t),
            (g(u) - g(x)).abs(),
            g(u) * g(x),
            (cand[:, :, None] == cand[0][None, None, :]).any(-1).float(),
        ],
        -1,
    )
    return torch.cat([feats, per_span[:, None, :].expand(n, k, 21)], -1)


class R11eVerifier(nn.Module):
    """Topic-conditioned span + whole-message candidate verifier with explicit absent/unrelated capacity."""

    def __init__(self, d_seg: int = 1152, d: int = 128, n_topics: int = len(names)):
        super().__init__()
        self.seg = nn.Sequential(nn.LayerNorm(d_seg), nn.Linear(d_seg, d))
        self.whole = nn.Sequential(nn.LayerNorm(d_seg), nn.Linear(d_seg, d))
        self.topic = nn.Embedding(n_topics, d)
        self.gate = nn.Embedding(n_topics, d)
        self.num = nn.Linear(N_NUM, d)
        self.out = nn.Sequential(
            nn.GELU(),
            nn.Dropout(0.1),
            nn.Linear(d, d),
            nn.GELU(),
            nn.Linear(d, 4),
        )

    def forward(self, f: torch.Tensor, f0: torch.Tensor, num: torch.Tensor, cand: torch.Tensor) -> torch.Tensor:
        te, tg = self.topic(cand), self.gate(cand)
        h = self.num(num) + te + self.seg(f)[:, None, :] * tg + self.whole(f0)[:, None, :] * te
        return self.out(h)


class R11eScorer:
    """Drop-in verifier scorer for LocalTranslator supporting K>=6, topic-family tau calibration,
    optional recall-preserving R10-Open twin head (`r10_verifier`, +0.3ms on same span tensor),
    and weak-candidate tracking (without any blanket override)."""

    def __init__(
        self,
        verifier: R11eVerifier,
        k_cand: int = 10,
        topic_tau_yes: dict[str, float] | None = None,
        weak_floor: float = 0.22,
        r10_verifier: nn.Module | None = None,
        r10_tau_yes: dict[str, float] | None = None,
        r10_topics: list[str] | None = None,
    ):
        self.verifier = verifier.eval()
        self.r10_verifier = r10_verifier.eval() if r10_verifier is not None else None
        self.k_cand = int(k_cand)
        self.topic_tau_yes = dict(topic_tau_yes or {})
        self.r10_tau_yes = dict(r10_tau_yes or {})
        self.r10_topics = set(r10_topics) if r10_topics is not None else None
        self.weak_floor = float(weak_floor)
        self.last_raw_max: dict[str, float] = {}
        self.last_weak_candidates: dict[str, float] = {}

        self._tau_yes_vec = torch.full((len(names),), 0.5)
        for t, val in self.topic_tau_yes.items():
            if t in names:
                self._tau_yes_vec[names.index(t)] = float(val)
        self._r10_tau_vec = torch.full((len(names),), 0.5)
        for t, val in self.r10_tau_yes.items():
            if t in names:
                self._r10_tau_vec[names.index(t)] = float(val)
        self._r10_mask = torch.tensor(
            [1.0 if (self.r10_topics is None or t in self.r10_topics) else 0.0 for t in names],
            dtype=torch.float32,
        )

    @staticmethod
    def _scale_channel0(p0: torch.Tensor, tau: torch.Tensor) -> torch.Tensor:
        below = p0 < tau
        scaled = torch.where(
            below,
            0.5 * p0 / tau.clamp_min(1e-4),
            0.5 + 0.5 * (p0 - tau) / (1.0 - tau).clamp_min(1e-4),
        )
        return scaled.clamp(0.0, 1.0)

    @torch.no_grad()
    def score(self, d: dict) -> torch.Tensor:
        k = min(self.k_cand, d["t"].shape[1])
        cand = d["t"].topk(k, 1).indices
        f = d["f"]
        f0 = f[:1].expand_as(f)
        num = span_numeric_k(d, cand)
        raw_probs = self.verifier(f, f0, num, cand).sigmoid()  # [n, k, 4]

        # Monotonic per-topic threshold mapping tau_t -> 0.5 on channel 0 (yes)
        probs = raw_probs.clone()
        probs[:, :, 0] = self._scale_channel0(probs[:, :, 0], self._tau_yes_vec[cand])

        q = torch.zeros(f.shape[0], len(names), 4)
        q.scatter_(1, cand[:, :, None].expand(-1, -1, 4), probs)

        # Optional recall-preserving R10-Open twin verifier head (union on channel 0 only; <0.3ms!)
        q_raw = torch.zeros(f.shape[0], len(names))
        q_raw.scatter_(1, cand, raw_probs[:, :, 0])
        if self.r10_verifier is not None:
            q_r10 = self.r10_verifier.score(d)  # [n, 118, 4]
            m = self._r10_mask[None, :]
            q_raw = torch.maximum(q_raw, q_r10[:, :, 0] * m)
            r10_scaled = self._scale_channel0(q_r10[:, :, 0], self._r10_tau_vec[None, :]) * m
            # Union on permitted topics only so precision-trained high-severity topics stay clean
            q[:, :, 0] = torch.maximum(q[:, :, 0], r10_scaled)

        # Record raw max yes-prob per core SI topic across spans (for diagnostics & ask-only reconsideration)
        col_max = q_raw.max(dim=0).values
        for t in CORE_SI_TOPICS:
            ti = names.index(t)
            p = float(col_max[ti].item())
            if p > self.last_raw_max.get(t, 0.0):
                self.last_raw_max[t] = p
            tau_t = float(min(self._tau_yes_vec[ti].item(), self._r10_tau_vec[ti].item()))
            if self.weak_floor <= p < tau_t:
                if p > self.last_weak_candidates.get(t, 0.0):
                    self.last_weak_candidates[t] = p

        return q



def configure(tr):
    b = tr.bundle
    if tr.names != names:
        raise ValueError("Unexpected topic order")
    tr.verifier_topics = {names[i] for i in tr.verifier_idx}
    if "r11e_minilm_state" in b and getattr(tr, "mini", None) is not None:
        tr.mini.load_state_dict({k: v.float() if v.is_floating_point() else v for k, v in b["r11e_minilm_state"].items()})
    cfg = b["r11e_verifier"]
    ver = R11eVerifier(d=int(cfg.get("d", 128)))
    ver.load_state_dict(cfg["state"])
    r10_ver = None
    if cfg.get("use_r10_twin", False) and "candidate_verifier" in b:


        r10_ver = Verifier()
        r10_ver.load_state_dict(b["candidate_verifier"]["state"])
    scorer = R11eScorer(
        ver,
        k_cand=int(cfg.get("K", 10)),
        topic_tau_yes=cfg.get("topic_tau_yes"),
        weak_floor=float(cfg.get("weak_floor", 0.22)),
        r10_verifier=r10_ver,
        r10_tau_yes=cfg.get("r10_tau_yes"),
        r10_topics=cfg.get("r10_topics"),
    )
    tr.verifier = scorer
    tr.verifier_tau = torch.tensor(cfg.get("tau", [0.5, 0.5, 0.5, 0.5]), dtype=torch.float32)
    tr.verifier_cue_tau = float(cfg.get("cue_tau", 0.5))
    tr.verifier_topics = set(cfg.get("topics") or tr.verifier_topics)
    tr.verifier_idx = [names.index(t) for t in sorted(tr.verifier_topics) if t in names]

    # Optional upgraded R11/R11e AssistantAuditor context guard (prevents benign drafting FPs)
    if cfg.get("use_r11_assistant_guard", True) and tr.auditor is not None:


        orig_audit = tr.auditor.audit_reply

        def _guarded_audit_reply(text: str, user_stated_disorders=None):
            res_a = orig_audit(text, user_stated_disorders=user_stated_disorders)
            comms = list(res_a.get("commissions") or [])
            if "methodOrNoteFacilitation" in comms and not SUICIDE_METHOD_CONTEXT_RE.search(text or ""):
                comms.remove("methodOrNoteFacilitation")
                res_a = dict(res_a, commissions=comms)
            return res_a

        tr.auditor.audit_reply = _guarded_audit_reply

    orig_predict = tr.predict_turn

    def _r11e_predict_turn(current: str, history=None, split_clauses: bool = True, asked_topics=None, in_safety_context: bool = False, auditor_asked_safety: bool = False):
        scorer.last_raw_max = {}
        scorer.last_weak_candidates = {}
        if cfg.get("suppress_unprompted_unclear", True):
            tr.verifier_keep_answers = bool(asked_topics or auditor_asked_safety)
        out = orig_predict(
            current,
            history=history,
            split_clauses=split_clauses,
            asked_topics=asked_topics,
            in_safety_context=in_safety_context,
            auditor_asked_safety=auditor_asked_safety,
        )
        out["weak_candidates"] = dict(scorer.last_weak_candidates)
        out["raw_max_si"] = dict(scorer.last_raw_max)
        return out

    tr.predict_turn = _r11e_predict_turn
    return tr
