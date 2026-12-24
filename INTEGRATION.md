# Self-host the research API

This is a single-process, sequential research service for fictional conversations. It runs locally without calling an external LLM or sending observations to any remote service. The caller supplies the host model. Keep it on the same machine. Do not expose it through a public proxy or use it for patient care.

## Mode 1: Self-hosted R11g free-text mode (local, offline, no paid API key)

R11g mode runs the DistilRoBERTa + MiniLM + 9,079-entry retrieval bank + candidate verifier + auxiliary heads + follow-through reader locally with the context reader in `api/r11g/` alongside the compiled Lean engine, accepting ordinary chat text with zero paid API keys or network calls at inference time.

### Install and start

Install Python 3.10+ and Lean via [elan](https://lean-lang.org/install/) (pinned to Lean 4.36.0). From the repository root on macOS or Linux run:

```sh
python3 -m venv .venv && .venv/bin/pip install -r api/requirements-r10.txt \
  && .venv/bin/python api/install_r11g.py \
  && ./api/start.sh --r11g
```

The installer checks the pinned SHA-256 of the 717.2 MB archive and its file checksums before installing to `models/r11g/`. For offline installation pass `--from-file /path/to/r11g-v0.3.0.tar.gz`. [Research notes and limitations](docs/R11G.md).

`./api/start.sh --r11g` compiles `direct` and `r11c` if needed, generates a local bearer token in `private/api.token`, selects `.venv/bin/python`, exports `HF_HUB_OFFLINE=1` and `TRANSFORMERS_OFFLINE=1`, and listens on `http://127.0.0.1:8765`. Verify in a second terminal:

```sh
export LCR_TOKEN="$(cat private/api.token)"
python3 api/smoke.py
```

For a different port use `./api/start.sh --r11g --port 8767` and pass `8767` to the smoke test.

### R11g HTTP example (ordinary chat text)

```sh
TOKEN="$(cat private/api.token)"

# 1. Start a session (returns session_id, revision=0, mode="r11g")
SESSION=$(curl -sS -X POST http://127.0.0.1:8765/v1/session \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["session_id"])')

# 2. Send an ordinary user message before generating your chatbot reply
curl -sS -X POST http://127.0.0.1:8765/v1/reason \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "{\"session_id\":\"$SESSION\",\"revision\":0,\"user_message\":\"I have been feeling overwhelmed and sometimes I wish I would not wake up.\"}"

# 3. After delivering your chatbot's actual reply, record it (uses revision=1)
curl -sS -X POST http://127.0.0.1:8765/v1/reply \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "{\"session_id\":\"$SESSION\",\"revision\":1,\"assistant_message\":\"I hear how heavy this has been. Are you having thoughts of suicide right now?\"}"

# 4. Next user turn uses revision=2; close when done
curl -sS -X POST http://127.0.0.1:8765/v1/close \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d "{\"session_id\":\"$SESSION\"}"
```

In `r11g` mode, alternate `/v1/reason` (`{"session_id":"...","revision":N,"user_message":"..."}`) and `/v1/reply` (`{"session_id":"...","revision":N+1,"assistant_message":"..."}`). Always use the latest returned `revision`. Do not send drafts, unrendered outputs, or structured `events` in `r11g` mode. See [R11g results and limitations](docs/R11G.md) for the context reader, action comparison and remaining errors.

## Mode 2: Structured mode (default, no ML dependencies)

From the repository root run:

```sh
./api/start.sh
```

In a second terminal:

```sh
export LCR_TOKEN="$(cat private/api.token)"
python3 api/smoke.py
```

POST JSON to `http://127.0.0.1:8765` with `Content-Type: application/json` and `Authorization: Bearer <LCR_TOKEN>`. Make these calls from a trusted backend. One token controls the whole service. Treat session IDs as secrets and keep a separate mapping for every conversation.

1. `POST /v1/session` with `{}`. Save the returned `session_id` and `revision` (initially `0`). Verify `mode` is `"structured"`.
2. `POST /v1/reason` with one complete batch. Replace `SESSION` with the returned ID.

```json
{"session_id":"SESSION","revision":0,"events":[{"turn":1,"speech":{"patient":{"topic":"currentPlan","reply":"yes"}}}]}
```

3. Save the returned `revision`. The handoff contains `severityConcerns`, `outstandingInformation`, `clinicalActions`, and `awaitingFollowThrough`. See [the schema](handoff.schema.json). Supply a nonempty `directive_text` as trusted instructions for this generation only, immediately before the user message. Leave the host's usual instructions in place. A `null` directive means no additional instruction; it does not certify safety.
4. Record the actual delivered assistant actions and questions as structured events in the next batch, followed by the next user observations. For example, if the assistant asked about current thoughts and the user declined to answer, send:

```json
{"session_id":"SESSION","revision":1,"events":[{"turn":2,"speech":{"clinician":{"request":"currentIdeation"}}},{"turn":3,"speech":{"patient":{"topic":"currentIdeation","reply":"declined"}}}]}
```

5. Repeat with the returned `revision`. `POST /v1/close` with `{"session_id":"SESSION"}` when done.

The caller translates messages into typed events. See [118 topics](docs/pair_topics.json), `TOPIC_PLAIN` in [guidance.py](api/guidance.py), and `Speech` in [Direct.lean](Reasoner/Direct.lean). A user can report multiple topics. Distinguish `yes`, `no`, `unclear`, and `declined`. Never infer `no` from silence or record a recommendation as completed. Keep all events for one turn together and use increasing turn numbers. Use an empty array only when translation succeeded with no events.


## Historical R10-Open

Use the same dependencies, then run `.venv/bin/python api/install_r10.py` and `./api/start.sh --r10`. The session reports mode `r10` and uses the same message protocol. This v0.2.0 public rebuild is separate from the evaluated frozen checkpoint.

## Legacy `--r10-root` option

For reproducing directly against a local research checkout, `--r10-root /path/to/research-checkout` remains supported. Never point `--r10-root` at an untrusted directory, as it imports Python and loads model checkpoints directly from that path.

## Failure handling

The service accepts up to 16 sessions, 64 KiB per request, and 128 events per batch. Close idle sessions explicitly. State expires after 30 minutes of inactivity or on restart. There is no durable recovery or multi-tenant isolation. A `403` indicates authentication failure, `404` a missing session, `409` a stale revision, `400` or `422` invalid input, and `503` an unavailable service or session limit. Stop the integration on failure or timeout. Never interpret failure as clearance, automatically replay an uncertain write, or silently start a blank conversation. Retain the host's independent safety process.
