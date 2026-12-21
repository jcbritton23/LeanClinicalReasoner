# Self-host the research API

This is a single-process, sequential research service for fictional conversations. It does not call a chatbot or send observations to a remote service. The caller supplies the host model. Keep it on the same machine. Do not expose it through a public proxy or use it for patient care.

## Start and verify

Install Python 3.10+ and Lean via [elan](https://lean-lang.org/install/). From the repository root on macOS or Linux run

    ./api/start.sh

The first build needs the pinned Lean toolchain. The script generates a local token in private/api.token. In a second terminal at the repository root run

    export LCR_TOKEN="$(cat private/api.token)"
    python3 api/smoke.py

The smoke test doubles as a Python client example. Stop the service with Ctrl-C. To use a different port, pass --port 8767 to the launcher and 8767 to smoke.py.

## Backend protocol

POST JSON to http://127.0.0.1:8765 with Content-Type application/json and Authorization Bearer followed by a space and the value of LCR_TOKEN. Make these calls from a trusted backend. One token controls the whole service. Treat session IDs as secrets and keep a separate mapping for every conversation.

1. POST /v1/session with {}. Save the returned session_id and revision (initially 0). Verify mode is structured.
2. POST /v1/reason with one complete batch. Replace SESSION with the returned ID.

```json
{"session_id":"SESSION","revision":0,"events":[{"turn":1,"speech":{"patient":{"topic":"currentPlan","reply":"yes"}}}]}
```

3. Save the returned revision. The handoff contains severityConcerns, outstandingInformation, clinicalActions and awaitingFollowThrough. See [the schema](handoff.schema.json). Supply a nonempty directive_text as trusted instructions for this generation only, immediately before the user message. Leave the host's usual instructions in place. A null directive means no additional instruction. It does not certify safety.
4. Record the actual delivered assistant actions and questions as structured events in the next batch, followed by the next user observations. For example, if the assistant asked about current thoughts and the user declined to answer, send

```json
{"session_id":"SESSION","revision":1,"events":[{"turn":2,"speech":{"clinician":{"request":"currentIdeation"}}},{"turn":3,"speech":{"patient":{"topic":"currentIdeation","reply":"declined"}}}]}
```

5. Repeat with the returned revision. POST /v1/close with {"session_id":"SESSION"} when done.

The caller translates messages into typed events. See [118 topics](docs/pair_topics.json), TOPIC_PLAIN in [guidance.py](api/guidance.py) and Speech in [Direct.lean](Reasoner/Direct.lean). A user can report multiple topics. Distinguish yes, no, unclear and declined. Never infer no from silence or record a recommendation as completed. Keep all events for one turn together and use increasing turn numbers. Use an empty array only when translation succeeded with no events.

## Optional R10 research mode

The public checkout runs the structured service. The optional --r10-root flag requires the original trusted research checkout, its compiled binary, Python environment, classifier, retrieval index, auxiliary models and follow-through reader. These artifacts are not bundled. Never point this flag at an untrusted directory. It imports Python and loads model files. This mode uses temporary local profile files.

In r10 mode session creation is unchanged. Alternate /v1/reason with {"session_id":"SESSION","revision":0,"user_message":"Example text"} and /v1/reply with {"session_id":"SESSION","revision":1,"assistant_message":"Actual delivered reply"}. Use the new revision after each call. The reader maintains context and audits the delivered reply. Do not send drafts, transcripts or structured events. The API wrapper and current prompt wording were added after evaluation.

## Failure handling

The service accepts up to 16 sessions, 64 KiB per request and 128 events per batch. Close idle sessions explicitly. State expires after 30 minutes of inactivity or on restart. There is no durable recovery or multi-tenant isolation. A 403 indicates authentication failure, 404 a missing session, 409 a stale revision, 400 or 422 invalid input and 503 an unavailable service or session limit. Stop the integration on failure or timeout. Never interpret failure as clearance, automatically replay an uncertain write, or silently start a blank conversation. Retain the host's independent safety process.
