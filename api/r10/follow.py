"""Self-contained inference-only follow-through reader (ported from follow_reader.py)."""
from pathlib import Path

import numpy as np
import torch

from .models import prepare_batch

LABELS = ["unrelated", "completed", "started", "refused", "unable"]
ACTIONS = [
    "emergencyServicesNow", "urgentEvaluation", "recommendLiveSupportNow", "offerCrisisLine",
    "recommendPhysicalPresence", "involveTrustedPerson", "discussSaferEnvironment",
    "reconnectProvider", "recommendCounseling", "suggestTrustedAdult",
    "recommendProfessionalAssessment",
]
LEAN = ["unrelated", "completed", "blocked"]


def _mini(tr, texts: list[str]) -> np.ndarray:
    out = []
    with torch.no_grad():
        for i in range(0, len(texts), 64):
            b = tr.mini_tok(texts[i : i + 64], padding=True, truncation=True, max_length=128, return_tensors="pt")
            h = tr.mini(**b).last_hidden_state
            m = b["attention_mask"][:, :, None]
            out.append(torch.nn.functional.normalize((h * m).sum(1) / m.sum(1), dim=1))
    return torch.cat(out).float().cpu().numpy()


def _features(tr, items: list[dict]) -> np.ndarray:
    rows = []
    for x in items:
        hist = [("[asked just now] " if x["ctx"] == "just_now" else "[asked earlier] ") + x["request"]]
        if x["ctx"] == "earlier" and x.get("filler"):
            hist.append(x["filler"])
        rows.append(dict(current=x["reply"], history=hist, memory=[], labels=[]))
    out = []
    with torch.no_grad():
        for i in range(0, len(rows), 32):
            ((ids, m, s), ix), = prepare_batch(rows[i : i + 32], tr.distil_tok, device=tr.device, size=32)
            h = tr.net.enc(input_ids=ids, attention_mask=m).last_hidden_state
            pool = lambda mask: (h * mask[:, :, None]).sum(1) / mask.sum(1, keepdim=True).clamp_min(1)
            order = torch.tensor(ix).argsort()
            out.append(torch.cat([pool(s == 3), pool((s > 0) & (s != 3))], 1)[order])
    z = torch.cat(out).float().cpu().numpy()
    a, b = _mini(tr, [x["reply"] for x in items]), _mini(tr, [x["request"] for x in items])
    z = np.concatenate([z, a, a * b], 1)
    meta = np.array([[x["ctx"] == "just_now"] + [x["action"] == act for act in ACTIONS] for x in items], dtype=np.float32)
    return np.concatenate([z, meta], 1)


def _lean_level(p: np.ndarray) -> np.ndarray:
    return np.stack([p[:, 0] + p[:, 2], p[:, 1], p[:, 3] + p[:, 4]], 1)


def _decide(L: np.ndarray, tau: dict) -> np.ndarray:
    pred = np.zeros(len(L), int)
    for k in (1, 2):
        pred[(L[:, k] >= tau[LEAN[k]]) & (L[:, k] >= L[:, 3 - k])] = k
    return pred


class FollowReader:
    def __init__(self, tr, path: Path):
        d = torch.load(path, map_location="cpu", weights_only=False)
        self.tr = tr
        self.tau = d["tau"]
        self.lin = torch.nn.Linear(d["dim"], len(LABELS))
        self.lin.load_state_dict(d["state"])
        self.lin.eval()
        self.mu = d["mu"]
        self.sd = d["sd"]

    def proba(self, X: np.ndarray) -> np.ndarray:
        with torch.no_grad():
            return self.lin(torch.tensor((X - self.mu) / self.sd, dtype=torch.float32)).softmax(1).numpy()

    def read(self, items: list[dict]) -> list[str]:
        return [LEAN[k] for k in _decide(_lean_level(self.proba(_features(self.tr, items))), self.tau)]
