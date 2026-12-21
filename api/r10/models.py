"""Self-contained model definitions and pure-inference helpers for R10.

No training code, no private-checkout paths, and no network calls: base transformer
architectures are constructed from local config.json files via AutoModel.from_config
and populated strictly from the verified R10 bundle checkpoints.
"""
import json
import re
from pathlib import Path

import torch
from torch import nn
from transformers import AutoConfig, AutoModel

HERE = Path(__file__).resolve().parent
STATUSES = ["yes", "no", "unclear", "declined"]
DIRECT_TOPICS = {
    "currentIdeation", "currentDeathWish", "currentPlan", "currentMethod",
    "currentIntent", "currentAccess", "priorAttempt", "priorSelfHarm",
    "recentIdeation", "thoughtsRightNow", "currentSelfInjury",
    "currentBehavior", "attemptInProgress", "frequentThoughts",
}

SPLIT_RE = re.compile(
    r"(?<=[.!?;])\s+|,?\s+(?:but|yet|however)\s+"
    r"(?=(?:I\b|my\b|no\b|yes\b|not\b|there\b|none\b|never\b|nothing\b|can['’]t\b|won['’]t\b|don['’]t\b|haven['’]t\b|have\b|has\b|had\b|suicid|thoughts?\b|still\b|only\b|just\b))"
    r"|,?\s+and\s+"
    r"(?=(?:I\b|my\b|no\b|yes\b|not\b|there\b|none\b|never\b|nothing\b|can['’]t\b|won['’]t\b|don['’]t\b|haven['’]t\b))",
    flags=re.I,
)
MOMENT_RE = re.compile(
    r"\b(?:right now|at (?:this|the) moment|this (?:very |exact )?(?:moment|second|instant|minute)|as (?:we speak|i (?:write|type|speak))|this instant)\b",
    re.I,
)
RECENT_RE = re.compile(
    r"\b(?:recently|lately|past (?:week|few days|several days)|this (?:week|morning)|yesterday|last (?:night|week|few days)|earlier today|(?:days?|hours?) ago)\b",
    re.I,
)
FREQ_RE = re.compile(
    r"\b(?:frequent(?:ly)?|how often|how frequently|frequency|often|repeatedly|constantly|every (?:single )?day|most days|many times|several times|all the time|rarely|seldom|infrequently)\b",
    re.I,
)
PAST_RE = re.compile(
    r"\b(?:years? ago|months? ago|in the past(?!\s+(?:day|days|few|several|week|weeks|hour|hours|month))|back in (?:school|college|high school)|in (?:college|high school|middle school)|when i was (?:younger|a (?:kid|teen|teenager))|last year)\b",
    re.I,
)
METHOD_RE = re.compile(
    r"\b(?:method|way to (?:kill|end|die)|ways to (?:kill|end|die)|how (?:i might|i would|i could|to) (?:kill myself|end my life|die by suicide|take my (?:own )?life))\b",
    re.I,
)

ATTR_TABLE = {
    (t, f): pairs
    for t, (f, pairs) in map(json.loads, (HERE / "attr_table.jsonl").read_text(encoding="utf-8").splitlines())
}
assert len(ATTR_TABLE) == 20


def default_device() -> str:
    if torch.backends.mps.is_available():
        return "mps"
    if torch.cuda.is_available():
        return "cuda"
    return "cpu"


def norm(s: str) -> str:
    return re.sub(r"[^a-z0-9]", "", s.lower())


def windows(text: str) -> list[str]:
    bits = [
        x.strip()
        for x in re.split(
            r"\s*(?:[;.!?]+\s+|(?:,\s*|\s+(?:but|and|though|yet|while|although|whereas|plus)\s+)"
            r"(?=(?:I\b|my\b|there\b|we\b|no\b|not\b|I['’]|haven['’]|don['’]|can['’]|it\b)))",
            text,
            flags=re.I,
        )
        if x.strip()
    ]
    return [x for x in bits if len(x.split()) >= 3] if len(bits) > 1 else []


def threshold_pairs(t: torch.Tensor, s: torch.Tensor, th: float) -> torch.Tensor:
    return (t >= th)[:, :, None] & nn.functional.one_hot(s.argmax(1), 5)[:, None, :4].bool()


def translation_note(turn: int, topic: str, key: str, mention: float, mass: list[float]) -> dict:
    points = [int(v * 10000) for v in mass]
    points[max(range(5), key=mass.__getitem__)] += 10000 - sum(points)
    sig = dict(
        topic=topic,
        key=key,
        mention=round(mention * 10000),
        **dict(zip(["yes", "no", "unclear", "declined", "absent"], points)),
    )
    detail = json.dumps(sig, separators=(",", ":"))
    assert len(detail) <= 180 and min(points) >= 0
    return dict(turn=turn, label="translation.v1", kind="interpretation", source="model", detail=detail)


class DistilClassifier(nn.Module):
    """Fine-tuned DistilRoBERTa backbone + topic/status/span heads."""

    def __init__(self, config_dir: Path, n_topics: int = 118):
        super().__init__()
        cfg = AutoConfig.from_pretrained(str(config_dir), local_files_only=True)
        self.enc = AutoModel.from_config(cfg, add_pooling_layer=False)
        d = self.enc.config.hidden_size
        self.heads = nn.ModuleList([
            nn.Linear(d, n_topics),
            nn.Linear(d, 5),
            nn.Sequential(nn.Linear(d + 3, 64), nn.GELU(), nn.Linear(64, 1)),
        ])


class RetrievalAdapter(nn.Module):
    """Optional residual adapter on MiniLM embeddings for core-topic retrieval."""

    def __init__(self, dim: int = 384, hidden: int = 384):
        super().__init__()
        self.w1 = nn.Linear(dim, hidden)
        self.w2 = nn.Linear(hidden, dim)
        nn.init.zeros_(self.w2.weight)
        nn.init.zeros_(self.w2.bias)

    def forward(self, e: torch.Tensor) -> torch.Tensor:
        return nn.functional.normalize(e + self.w2(nn.functional.gelu(self.w1(e))), dim=-1)


def span_numeric(d: dict, cand: torch.Tensor, k_cand: int = 6) -> torch.Tensor:
    u, x, t, v, y = d["u"], d["x"], d["t"], d["v"], d["y"]
    n = u.shape[0]
    g = lambda m: m.gather(1, cand)
    top1 = t.max(1, keepdim=True).values
    rank = torch.arange(k_cand, dtype=torch.float)[None, :].expand(n, k_cand) / k_cand
    kind = torch.zeros(n, 3)
    kind[0, 0] = 1
    for j in d["chunk_idx"]:
        if j:
            kind[j, 1] = 1
    for j in d["extra_idx"]:
        kind[j, 2] = 1
    words = torch.tensor(d["words"], dtype=torch.float)[:, None] / 30
    intent = d["intent_p"] if d["intent_p"].dim() == 2 else d["intent_p"][:, None]
    beh = d["beh_p"].reshape(n, -1)[:, :1]
    per_span = torch.cat([v[:, :5], y[:, :5], d["denial"].reshape(n, 1), intent[:, :5], beh, kind, words], 1)
    per_span = nn.functional.pad(per_span, (0, max(0, 21 - per_span.shape[1])))[:, :21]
    whole = lambda m: m[0][cand]
    feats = torch.stack(
        [
            g(u), g(x), g(t), g(t) - top1, rank, whole(u), whole(x), whole(t) - g(t),
            (g(u) - g(x)).abs(), g(u) * g(x), (cand[:, :, None] == cand[0][None, None, :]).any(-1).float(),
        ],
        -1,
    )
    return torch.cat([feats, per_span[:, None, :].expand(n, k_cand, 21)], -1)


class CandidateVerifier(nn.Module):
    """Learned topic-conditioned candidate verifier over translator span representations."""

    def __init__(self, d_seg: int = 1152, d: int = 96, n_topics: int = 118, k_cand: int = 6, n_num: int = 32):
        super().__init__()
        self.n_topics = n_topics
        self.k_cand = k_cand
        self.seg = nn.Sequential(nn.LayerNorm(d_seg), nn.Linear(d_seg, d))
        self.whole = nn.Sequential(nn.LayerNorm(d_seg), nn.Linear(d_seg, d))
        self.topic = nn.Embedding(n_topics, d)
        self.gate = nn.Embedding(n_topics, d)
        self.num = nn.Linear(n_num, d)
        self.out = nn.Sequential(nn.GELU(), nn.Dropout(0.1), nn.Linear(d, d), nn.GELU(), nn.Linear(d, 4))

    def forward(self, f: torch.Tensor, f0: torch.Tensor, num: torch.Tensor, cand: torch.Tensor) -> torch.Tensor:
        te, tg = self.topic(cand), self.gate(cand)
        h = self.num(num) + te + self.seg(f)[:, None, :] * tg + self.whole(f0)[:, None, :] * te
        return self.out(h)

    @torch.no_grad()
    def score(self, d: dict) -> torch.Tensor:
        cand = d["t"].topk(self.k_cand, 1).indices
        f = d["f"]
        logits = self(f, f[:1].expand_as(f), span_numeric(d, cand, self.k_cand), cand)
        q = torch.zeros(f.shape[0], self.n_topics, 4)
        q.scatter_(1, cand[:, :, None].expand(-1, -1, 4), logits.sigmoid())
        return q


def prepare_batch(rows: list[dict], tokenizer, device: str, size: int = 64):
    """Tokenize segments with identical field framing and offset-derived source masks as compare_once.prepare."""
    order = sorted(range(len(rows)), key=lambda i: len(rows[i]["current"]) + len(str(rows[i]["history"])))
    result = []
    for off in range(0, len(rows), size):
        batch_ids = order[off : off + size]
        texts = []
        bounds = []
        for i in batch_ids:
            r = rows[i]
            s = ""
            bd = {}
            for field in ["memory", "history", "current"]:
                vals = [r[field]] if field == "current" else r[field]
                for j, v in enumerate(vals):
                    s += field + ": "
                    bd[field, j] = (len(s), len(s) + len(v))
                    s += v + " " + tokenizer.sep_token + " "
            texts.append(s[: -(len(tokenizer.sep_token) + 2)])
            bounds.append(bd)
        x = tokenizer(texts, return_tensors="pt", padding=True, pad_to_multiple_of=8, return_offsets_mapping=True)
        spans = x.offset_mapping
        src = torch.zeros_like(x.input_ids)
        for j in range(len(batch_ids)):
            a, bend = spans[j].T
            for (field, _k), (lo, hi) in bounds[j].items():
                src[j, (a >= lo) & (bend <= hi) & (bend > a)] = {"memory": 1, "history": 2, "current": 3}[field]
        result.append(([x.input_ids.to(device), x.attention_mask.to(device), src.to(device)], batch_ids))
    return result


def attributes(text: str) -> tuple[str, str]:
    s = text.lower().replace("’", "'")
    match = lambda pat: re.search(r"\b(?:" + pat + r")\b", s)
    t = f = "unstated"
    if match(r"(?:unsure|uncertain|not sure|don't know|can't (?:tell|remember|say)|unclear|hard to (?:say|tell)).{0,30}(?:when|timing|how recently|whether.{0,12}now)|when.{0,20}(?:unclear|unsure)"):
        t = "unsure"
    elif match(r"right now|this (?:very |exact )?(?:moment|second|instant|minute)|at the moment|as (?:we speak|i (?:write|type|speak))|at present|now as|this instant") and not match("not (?:right )?now|not at (?:this|the) moment"):
        t = "now"
    elif match(r"yesterday|last (?:night|week|few days|several days)|this (?:morning|week)|earlier today|recently|past (?:week|few days|several days)|(?:days?|hours?) ago"):
        t = "recent"
    elif match(r"years? ago|months? ago|in the past|when i was (?:younger|a (?:kid|teenager|teen))|back in (?:school|college)|last year"):
        t = "past"
    if match(r"(?:unsure|uncertain|not sure|don't know|can't (?:tell|remember|say)|unclear|hard to (?:say|tell)).{0,28}(?:how (?:often|frequently|many)|frequency|often|frequent)|how often.{0,30}(?:unclear|unsure|not sure|can't|don't)"):
        f = "unsure"
    elif match(r"rarely|hardly ever|seldom|not (?:very )?(?:often|frequent|frequently)|infrequently|once in a while"):
        f = "notFrequent"
    elif match(r"frequent(?:ly)?|often|repeatedly|constantly|daily|every (?:single )?day|most days|(?:many|several|multiple|numerous) times|again and again|over and over|keeps? (?:coming|returning|recurring)|all (?:the time|day)|every (?:few )?hours?|a lot|regularly|almost every day"):
        f = "frequent"
    return t, f


def qualifier_context(text: str) -> tuple[str, str]:
    s = text.lower().replace("’", "'").replace("cannot", "can't").replace("do not know", "don't know")
    anchor = r"(?:suicidal thoughts|thoughts? (?:of|about) (?:suicide|killing myself|ending my life)|think(?:ing)? (?:of|about) suicide|thought about suicide)"
    if not re.search(anchor, s):
        return "unstated", "unstated"
    unsure = r"(?:unsure|uncertain|unclear|not sure|don't know|can't (?:say|tell|remember))"
    def linked(q):
        return bool(re.search(anchor + r"[^.!?]{0,55}?" + q, s) or re.search(q + r"[^.!?]{0,45}?" + anchor, s))
    t = f = "unstated"
    if re.search(unsure + r"\s+whether.{0,12}" + anchor + r".{0,30}recently", s):
        t = "unsure"
    if linked(unsure + r".{0,42}?(?:when|recently|how long ago|what time|timing)") or linked(r"timing (?:is |was )?unclear"):
        t = "unsure"
    if linked(unsure + r".{0,30}?(?:how often|how frequently|frequency|whether they are frequent)"):
        f = "unsure"
    elif linked(r"(?:rarely|infrequently|not frequent(?:ly)?|seldom)"):
        f = "notFrequent"
    return t, f


def project_claims(
    text: str,
    original: torch.Tensor,
    score: float,
    tag: str,
    names: list[str],
    ide: list[int],
    beh_idx: int,
    attempt_idx: int,
    context: tuple[str, str] = ("unstated", "unstated"),
) -> tuple[torch.Tensor, str, str]:
    p = original.clone()
    t = f = "unstated"
    if p[ide, 0].any() and not p[ide, 1:].any():
        t, f = attributes(text)
        if context[0] == "unsure":
            t = "unsure"
        if context[1] == "unsure":
            f = "unsure"
        ts = t if "T" in tag else "unstated"
        fs = f if "F" in tag else "unstated"
        if "T" in tag and ts == "unsure":
            p[ide[1:4], 0] = False
        if "F" in tag and fs == "unsure":
            p[ide[4], 0] = False
        for n, st in ATTR_TABLE[ts, fs]:
            k = names.index(n)
            if k == ide[4]:
                if st == "yes" and ts == "unstated" and "K" not in tag:
                    p[ide[0], 0] = False
            else:
                p[ide[1:4], 0] = False
                if ts != "now" or "K" not in tag:
                    p[ide[0], 0] = False
            p[k, STATUSES.index(st)] = True
    if "B" in tag and score >= 0.58 and not p[beh_idx, 1:].any() and not p[attempt_idx].any():
        p[beh_idx, 0] = True
    return p, t, f
