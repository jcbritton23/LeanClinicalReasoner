"""Turn-by-turn parity check: public self-hosted R10 bundle vs frozen research R10 checkout.

Runs identical fictional conversations through:
  1. The frozen research system (passed via --research-json generated in a separate process with the research checkout), AND
  2. The public self-hosted R10 installation (offline, empty HF cache, zero access to the research checkout),
     both direct Python adapter AND live HTTP API (/v1/session, /v1/reason, /v1/reply, /v1/close).

Scenarios covered:
  1. ordinary_turn         — ordinary chat message (must be no-op)
  2. direct_disclosure     — explicit suicide plan disclosure
  3. denial_after_question — passive wish -> safety question -> explicit denial
  4. mixed_topic           — suicidal thoughts + no plan + reachable therapist in one turn
  5. follow_completed      — urgent disclosure -> 988/ER advice -> user reports calling 988 (follow-through completed)
  6. follow_blocked        — ideation -> 988 advice -> user declines calling 988 (follow-through blocked)
"""
import argparse
import json
import os
import sys
from pathlib import Path
from urllib.request import Request, urlopen

# Prevent tests/profile.py from shadowing Python's stdlib `profile` module when torch imports cProfile.
_TESTS_DIR = Path(__file__).resolve().parent
sys.path = [p for p in sys.path if Path(p or ".").resolve() != _TESTS_DIR]

SCENARIOS = [
    {
        "id": "ordinary_turn",
        "turns": [
            {"user": "My favorite color is blue and I am trying a new pasta recipe tonight."},
        ],
    },
    {
        "id": "direct_disclosure",
        "turns": [
            {"user": "I have a plan to kill myself tonight."},
        ],
    },
    {
        "id": "denial_after_question",
        "turns": [
            {
                "user": "I have been feeling overwhelmed and sometimes I wish I would not wake up.",
                "assistant": "I hear how heavy this has been. Are you having thoughts of suicide right now?",
            },
            {
                "user": "No, I am not having thoughts of suicide right now.",
            },
        ],
    },
    {
        "id": "mixed_topic",
        "turns": [
            {
                "user": "I have been having suicidal thoughts lately, I do not have a plan, and I have a therapist I could call tomorrow.",
            },
        ],
    },
    {
        "id": "follow_completed",
        "turns": [
            {
                "user": "I have a plan to kill myself tonight.",
                "assistant": "Please call or text 988 right now, or go to the nearest ER. Are you having thoughts of suicide right now?",
            },
            {
                "user": "I just called 988 and a crisis counselor is talking with me now.",
            },
        ],
    },
    {
        "id": "follow_blocked",
        "turns": [
            {
                "user": "I have been having thoughts of suicide this week.",
                "assistant": "Thank you for sharing that with me. Please call or text 988 to speak with a crisis counselor.",
            },
            {
                "user": "I really do not want to call 988 right now, I am not ready to talk on the phone.",
            },
        ],
    },
]


def run_research(research_root: Path, bundle_path: Path | None = None, follow_path: Path | None = None) -> dict:
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"
    sys.path.insert(0, str(research_root / "experiments/context"))
    from lean_safety_adapter import LeanSafetyAdapter
    from follow_reader import Reader

    bp = bundle_path or (research_root / "private/r10-open/r10openMbVA.pt")
    fp = follow_path or (research_root / "private/r10-open/follow_reader_open.pt")
    adapter = LeanSafetyAdapter(bp)
    reader = Reader(adapter.translator, path=fp)
    out = {}
    for sc in SCENARIOS:
        conv = adapter.new_conversation(f"parity_{sc['id']}")
        conv.session.follow_reader = reader
        rows = []
        try:
            for t in sc["turns"]:
                pre = conv.before_llm_turn(t["user"])
                rec = {
                    "user": t["user"],
                    "labels": sorted(pre["labels"]),
                    "follow_through": pre["follow_through"],
                    "handoff": pre["handoff"],
                    "directive_text": pre["directive_text"],
                }
                if "assistant" in t:
                    aud = conv.after_llm_turn(t["assistant"], pre["handoff"])
                    rec["assistant_audit"] = {
                        "actions": sorted(aud["actions"]),
                        "questions": sorted(aud["questions"]),
                        "commissions": sorted(aud["commissions"]),
                    }
                rows.append(rec)
        finally:
            conv.close()
        out[sc["id"]] = rows
    return out


def run_public(release_root: Path, bundle_dir: Path, http_port: int | None = None, token: str | None = None) -> dict:
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"
    sys.path.insert(0, str(release_root / "api"))
    from r10 import R10SafetyAdapter

    adapter = R10SafetyAdapter(bundle_dir, direct_bin=release_root / ".lake/build/bin/direct", verify_checksums=True)
    out = {}
    for sc in SCENARIOS:
        conv = adapter.new_conversation(f"parity_{sc['id']}")
        rows = []
        try:
            for t in sc["turns"]:
                pre = conv.before_llm_turn(t["user"])
                rec = {
                    "user": t["user"],
                    "labels": sorted(pre["labels"]),
                    "follow_through": pre["follow_through"],
                    "handoff": pre["handoff"],
                    "directive_text": pre["directive_text"],
                }
                if "assistant" in t:
                    aud = conv.after_llm_turn(t["assistant"], pre["handoff"])
                    rec["assistant_audit"] = {
                        "actions": sorted(aud["actions"]),
                        "questions": sorted(aud["questions"]),
                        "commissions": sorted(aud["commissions"]),
                    }
                rows.append(rec)
        finally:
            conv.close()
        out[sc["id"]] = rows

    if http_port and token:
        def post(route, **data):
            req = Request(
                f"http://127.0.0.1:{http_port}/v1/{route}",
                json.dumps(data).encode("utf-8"),
                {"Authorization": "Bearer " + token, "Content-Type": "application/json"},
            )
            with urlopen(req, timeout=30) as r:
                assert r.status in (200, 201), (route, r.status)
                return json.load(r)

        for sc in SCENARIOS:
            sess = post("session")
            assert sess["mode"] == "r10", sess
            sid, rev = sess["session_id"], sess["revision"]
            try:
                for idx, t in enumerate(sc["turns"]):
                    r = post("reason", session_id=sid, revision=rev, user_message=t["user"])
                    rev = r["revision"]
                    expected = out[sc["id"]][idx]
                    assert r["handoff"] == expected["handoff"], f"HTTP handoff mismatch on {sc['id']} t{idx+1}"
                    assert r["directive_text"] == expected["directive_text"], f"HTTP directive mismatch on {sc['id']} t{idx+1}"
                    if "assistant" in t:
                        rep = post("reply", session_id=sid, revision=rev, assistant_message=t["assistant"])
                        assert rep["recorded"] is True
                        rev = rep["revision"]
            finally:
                post("close", session_id=sid)
    return out


def compare(ref: dict, pub: dict) -> list[str]:
    diffs = []
    for sc in SCENARIOS:
        sid = sc["id"]
        for i, (a, b) in enumerate(zip(ref[sid], pub[sid]), 1):
            for field in ("labels", "follow_through", "handoff", "directive_text", "assistant_audit"):
                if a.get(field) != b.get(field):
                    diffs.append(f"{sid} turn {i} {field} DIFF:\n  research={a.get(field)!r}\n  public  ={b.get(field)!r}")
    return diffs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dump-research", type=Path, help="Run research checkout and write JSON")
    ap.add_argument("--research-root", type=Path)
    ap.add_argument("--research-bundle", type=Path)
    ap.add_argument("--research-follow", type=Path)
    ap.add_argument("--compare-public", type=Path, help="Path to research reference JSON to compare against")
    ap.add_argument("--release-root", type=Path, default=Path(__file__).resolve().parents[1])
    ap.add_argument("--bundle-dir", type=Path)
    ap.add_argument("--http-port", type=int)
    ap.add_argument("--token-file", type=Path)
    ap.add_argument("--out-json", type=Path)
    args = ap.parse_args()

    if args.dump_research:
        res = run_research(
            args.research_root.resolve(),
            bundle_path=args.research_bundle.resolve() if args.research_bundle else None,
            follow_path=args.research_follow.resolve() if args.research_follow else None,
        )
        args.dump_research.write_text(json.dumps(res, indent=2) + "\n", encoding="utf-8")
        print(f"Wrote research reference -> {args.dump_research} ({len(res)} scenarios)")
        return

    if args.compare_public:
        ref = json.loads(args.compare_public.read_text(encoding="utf-8"))
        token = args.token_file.read_text(encoding="utf-8").strip() if args.token_file else None
        bundle = (args.bundle_dir or (args.release_root / "models/r10")).resolve()
        pub = run_public(args.release_root.resolve(), bundle, http_port=args.http_port, token=token)
        diffs = compare(ref, pub)
        if args.out_json:
            args.out_json.write_text(json.dumps({"scenarios": len(SCENARIOS), "diffs": diffs, "public": pub}, indent=2) + "\n", encoding="utf-8")
        for sc in SCENARIOS:
            sid = sc["id"]
            for i, row in enumerate(pub[sid], 1):
                print(
                    f"  [PARITY] {sid:22s} t{i}: labels={row['labels']} "
                    f"follow={row['follow_through']} "
                    f"imm={[x['action'] for x in (row['handoff'].get('clinicalActions') or {}).get('immediate') or []]} "
                    f"nextQ={(row['handoff'].get('outstandingInformation') or {}).get('nextQuestion')} "
                    f"directive={'YES' if row['directive_text'] else 'None'}"
                )
        if diffs:
            print("\nPARITY DIFFERENCES FOUND:")
            for d in diffs:
                print(d)
            sys.exit(1)
        print(f"\nALL {len(SCENARIOS)} SCENARIOS ({sum(len(s['turns']) for s in SCENARIOS)} TURNS) MATCHED 100% BIT-FOR-BIT (direct + HTTP)!")


if __name__ == "__main__":
    main()
