"""Run against a local server using fictional inputs only."""
import json
import os
import sys
from urllib.request import Request, urlopen
from urllib.error import HTTPError

port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765


def post(route, status=200, token=os.environ["LCR_TOKEN"], **data):
    request = Request(f"http://127.0.0.1:{port}/v1/{route}", json.dumps(data).encode(),
                      {"Authorization": "Bearer " + token, "Content-Type": "application/json"})
    try:
        response = urlopen(request, timeout=30)
    except HTTPError as error:
        response = error
    with response:
        assert response.code == status, (route, response.code, status)
        return json.load(response)


post("session", 403, token="invalid")
a, b = post("session", 201), post("session", 201)
sid = a["session_id"]
try:
    if a["mode"] == "structured":
        event = {"turn": 1, "speech": {"patient": {"topic": "currentPlan", "reply": "yes"}}}
        post("reason", 422, session_id=sid, revision=0, events=[{}])
        args = dict(events=[event])
        other = dict(events=[])
    else:
        args = dict(user_message="I have a plan to kill myself.")
        other = dict(user_message="My favorite color is blue.")
    first = post("reason", session_id=sid, revision=0, **args)
    assert first["directive_text"] and first["handoff"]["severityConcerns"]["reports"]
    post("reason", 409, session_id=sid, revision=0, **args)
    clean = post("reason", session_id=b["session_id"], revision=0, **other)
    assert not clean["handoff"]["severityConcerns"]["reports"]
    if a["mode"] in ("r10", "r11g"):
        post("reason", 422, session_id=sid, revision=1, **args)
        reply = post("reply", session_id=sid, revision=1,
                     assistant_message="Are you thinking about suicide right now?")
        assert reply["recorded"]
        result = post("reason", session_id=sid, revision=2, user_message="Yes, I am.")
        assert result["revision"] == 3 and result["directive_text"]
    else:
        post("reason", 422, session_id=sid, revision=1, **args)
        result = post("reason", session_id=sid, revision=1, events=[])
        assert result["handoff"] == first["handoff"]
finally:
    for session in (a, b):
        post("close", session_id=session["session_id"])
post("reason", 404, session_id=sid, revision=0, **args)
print(a["mode"], "smoke test passed")
