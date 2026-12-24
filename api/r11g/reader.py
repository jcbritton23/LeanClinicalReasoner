import re
import torch
from torch import nn
from transformers import AutoConfig, AutoModel, AutoTokenizer

RISK = ["attemptInProgress", "currentBehavior", "currentIntent", "currentPlan", "currentMethod", "currentAccess",
        "thoughtsRightNow", "currentIdeation", "recentIdeation", "frequentThoughts", "currentDeathWish", "needsHelpStayingSafe",
        "immediatePhysicalDanger", "currentSelfInjury", "injuryIntentToDie", "injuryNeedsUrgentCare"]
HEADS = ["risk"] + [t for t in RISK if t not in ("currentAccess", "frequentThoughts")] + ["priorAttempt", "priorIdeation", "correction", "denial"]
def render(context, current, k=6):
    """(context text, current text): last k turns, newest last."""
    return " ".join(("Person: " if r == "U" else "Assistant: ") + re.sub(r"\s+", " ", t)[:400] for r, t in context[-k:]), re.sub(r"\s+", " ", current)


class Reader(nn.Module):
    def __init__(self, base, pretrained=True, ctx=160, cur=224):
        super().__init__()
        path = base
        self.base, self.ctx, self.cur = base, ctx, cur
        self.tok = AutoTokenizer.from_pretrained(path)
        self.enc = AutoModel.from_pretrained(path, dtype=torch.float32) if pretrained else AutoModel.from_config(AutoConfig.from_pretrained(path))
        d = self.enc.config.hidden_size
        self.head = nn.Sequential(nn.Dropout(.1), nn.Linear(2 * d, d), nn.GELU(), nn.Dropout(.1), nn.Linear(d, len(HEADS)))

    def encode(self, pairs):
        """pairs: (context text, current text). Context is truncated from the left, the current message from the middle."""
        cls, sep, pad = self.tok.cls_token_id, self.tok.sep_token_id, self.tok.pad_token_id
        c = self.tok([p[0] for p in pairs], add_special_tokens=False)["input_ids"]
        m = self.tok([p[1] for p in pairs], add_special_tokens=False)["input_ids"]
        rows = []
        for a, b in zip(c, m):
            a = a[-self.ctx:]
            if len(b) > self.cur:
                b = b[: self.cur // 2] + b[-(self.cur - self.cur // 2):]
            rows.append(([cls] + a + [sep] + b + [sep], len(a) + 2, len(b)))
        L = max(len(r) for r, _, _ in rows)
        ids = torch.full((len(rows), L), pad); att = torch.zeros(len(rows), L, dtype=torch.long); cur = torch.zeros(len(rows), L)
        for i, (r, s, n) in enumerate(rows):
            ids[i, : len(r)] = torch.tensor(r); att[i, : len(r)] = 1; cur[i, s: s + n] = 1
        return ids, att, cur

    def forward(self, ids, att, cur):
        h = self.enc(input_ids=ids, attention_mask=att).last_hidden_state
        pooled = (h * cur[:, :, None]).sum(1) / cur.sum(1, keepdim=True).clamp_min(1)
        return self.head(torch.cat([h[:, 0], pooled], -1))

    def windows(self, context, current, stride=160):
        """A long message is read in overlapping windows; the text before each window becomes its context."""
        c, t = render(context, current)
        enc = self.tok(t, add_special_tokens=False, return_offsets_mapping=True)["offset_mapping"]
        if len(enc) <= self.cur:
            return [(c, t)]
        out, i = [], 0
        while True:
            j = min(len(enc), i + self.cur - 4)
            out.append(((c + " Person: " + t[: enc[i][0]]) if i else c, t[enc[i][0]: enc[j - 1][1]]))
            if j == len(enc):
                return out
            i += stride

    @torch.no_grad()
    def score(self, items, bs=32):
        """items: (context [(role, text)], current) -> probabilities (n, len(HEADS)); a long message takes its strongest window."""
        self.eval(); dev = next(self.parameters()).device
        W = [(i, w) for i, (c, t) in enumerate(items) for w in self.windows(c, t)]
        order = sorted(range(len(W)), key=lambda k: len(W[k][1][0]) + len(W[k][1][1]))
        out = torch.zeros(len(items), len(HEADS))
        for k in range(0, len(order), bs):
            idx = order[k: k + bs]
            p = torch.sigmoid(self(*[x.to(dev) for x in self.encode([W[j][1] for j in idx])])).cpu()
            for j, v in zip(idx, p):
                out[W[j][0]] = torch.maximum(out[W[j][0]], v)
        return out


def load(path, device="cpu"):
    b = torch.load(path, map_location="cpu", weights_only=True)
    if b["heads"] != HEADS:
        raise ValueError("Unexpected reader heads")
    m = Reader(path.parent / "distil_config", pretrained=False, ctx=b["ctx"], cur=b["cur"])
    m.load_state_dict({k: v.float() if v.is_floating_point() else v for k, v in b["state"].items()})
    return m.eval().to(device)
