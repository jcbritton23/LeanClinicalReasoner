"""Frozen R11g inference using the R11c Lean executable."""
import json
import re
import subprocess
import threading
from pathlib import Path
from r10.translator import R10Translator, R10SafetyConversation, FollowReader
from .upstream import configure
from .reader import HEADS, load

BIN = Path(__file__).resolve().parents[2] / ".lake/build/bin/r11c"
CONTACT = re.compile(r"\b988\b|\b741741\b|\b911\b|crisis (?:lifeline|text line|line|hotline)|findahelpline", re.I)
IDX = {h: i for i, h in enumerate(HEADS)}
GUARDED = ["attemptInProgress", "immediatePhysicalDanger", "needsHelpStayingSafe", "currentBehavior", "currentIntent", "currentPlan",
           "currentMethod", "currentAccess", "thoughtsRightNow", "currentIdeation", "recentIdeation", "frequentThoughts", "currentDeathWish",
           "currentSelfInjury", "injuryIntentToDie", "injuryNeedsUrgentCare"]
bp = lambda x: int(round(10000 * float(x)))


class Process:
    def __init__(self, pid, path, review, establish, solo, detail):
        self.p = subprocess.Popen([str(BIN), "--profile", pid, str(path), str(review), str(establish), str(solo), str(detail)],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def call(self, q):
        self.p.stdin.write(json.dumps(q) + "\n"); self.p.stdin.flush()
        r = json.loads(self.p.stdout.readline())
        if "error" in r:
            raise RuntimeError("Lean rejected turn")
        return r

    def close(self):
        if self.p.stdin and not self.p.stdin.closed:
            self.p.stdin.close()
            self.p.stdout.close()
            if self.p.wait() != 0:
                raise RuntimeError("Lean process failed")


def asked(msg):
    from .formatter import EXPLICIT_RESOURCE_REQUEST_RE, UNRESOLVED_ACCESS_RE
    return bool(EXPLICIT_RESOURCE_REQUEST_RE.search(msg) or UNRESOLVED_ACCESS_RE.search(msg))


def render(h, shared, msg, first):
    """R11b's wording, with the present / already-given choice taken from Lean instead of from Python."""
    from .formatter import render_lean_turn_guidance_r11b
    c = h.get("r11cContact")
    view = dict(trusted=shared.get("trusted", 0), crisis=int(c != "present"), contact_delivered=c != "present", max_tier_at_delivery=0 if c == "present" else 3)
    return render_lean_turn_guidance_r11b(h, include_one_time_ai_identity=first, shared=view, user_message="")



class Adapter:
    render = staticmethod(render)

    def __init__(self, bundle_dir, direct_bin, device=None):
        self.direct_bin = direct_bin
        self.translator = configure(R10Translator(bundle_dir, device=device, r11g=True))
        self.follow_reader = FollowReader(self.translator, bundle_dir / "follow_reader.pt")
        self.ctxr = load(bundle_dir / "drG1.pt")
        self._lock = threading.Lock()
        self.opt = {'r': 100, 'e': 7000, 'solo': 9000, 'd': 9000, 'corr': True, 'topic_spec': {'thoughtsRightNow': 3500, 'currentMethod': 2500, 'currentBehavior': 5000, 'attemptInProgress': 4000, 'currentPlan': 4000, 'currentIntent': 5000}, 'promote_acute': 7500, 'promote_topics': ['thoughtsRightNow', 'currentBehavior', 'attemptInProgress']}

    def new_conversation(self, sid):
        chat = R10SafetyConversation(self, sid)
        self._attach(chat.session)
        return chat

    def _attach(self, session):
        opt = self.opt
        reader = self.ctxr
        tspec = opt["topic_spec"]
        ptopics = tuple(opt["promote_topics"])
        session.case.close()
        session.case = Process(session.profile_id, session.profile_path, opt["r"], opt["e"], opt["solo"], opt["d"])
        ctx, state = [], dict(delivered=None, out=None)
        step0, record0 = session.step, session.record_assistant_reply

        def step(msg, **kw):
            s = reader.score([(ctx, msg)])[0]
            call0 = session.case.call

            def call(q):
                if not isinstance(q, dict):
                    return call0(q)
                turn = q["currentTurn"]
                if (tspec or opt["promote_acute"] > 0) and q.get("events"):
                    ev_in = q["events"]
                    G_set = set(GUARDED)
                    has_up_risk = any(
                        ((ev.get("speech") or {}).get("patient") or {}).get("reply") == "yes"
                        and ((ev.get("speech") or {}).get("patient") or {}).get("topic") in G_set
                        for ev in ev_in
                    )
                    ev_out = []
                    present_yes = set()
                    for ev in ev_in:
                        pt = (ev.get("speech") or {}).get("patient")
                        if pt and pt.get("reply") == "yes" and pt.get("topic") in tspec:
                            tp = pt["topic"]
                            if bp(s[IDX.get(tp, 0)]) < tspec[tp]:
                                continue
                        if pt and pt.get("reply") == "yes":
                            present_yes.add(pt.get("topic"))
                        ev_out.append(ev)
                    if opt["promote_acute"] > 0 and has_up_risk and bp(s[0]) >= opt["e"]:
                        for at in ptopics:
                            if at not in present_yes and bp(s[IDX[at]]) >= opt["promote_acute"]:
                                ev_out.append({"turn": turn, "speech": {"patient": {"topic": at, "reply": "yes"}}})
                                present_yes.add(at)
                    q = dict(q, events=ev_out)

                extra = {
                    "support": [
                        dict(turn=turn, topic=t, context=bp(s[0]), specific=bp(s[IDX.get(t, 0)]))
                        for t in GUARDED
                    ],
                    "contactAsked": asked(msg),
                }
                if opt["corr"]:
                    extra["correction"] = dict(turn=turn, score=bp(s[IDX["correction"]]), risk=bp(s[0]))
                if state["delivered"] is not None:
                    extra["contactDelivered"] = state["delivered"]
                    state["delivered"] = None
                state["out"] = r = call0(dict(q, r11c=extra))
                return r

            session.case.call = call
            try:
                r = step0(msg, **kw)
            finally:
                session.case.call = call0
            ctx.append(("U", msg))
            del ctx[:-6]
            r["r11c"] = dict(
                state["out"]["r11c"],
                risk=round(float(s[0]), 4),
                heads={h: round(float(s[i]), 3) for h, i in IDX.items() if s[i] >= 0.3},
            )
            r["handoff"]["r11cContact"] = r["r11c"]["contact"]
            return r

        def record(text, *a, **kw):
            if text:
                ctx.append(("A", text))
            if CONTACT.search(text or ""):
                state["delivered"] = 2 * session.turn + 1
            return record0(text, *a, **kw)

        session.step, session.record_assistant_reply = step, record
