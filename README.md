# LeanClinicalReasoner

This research tool helps a chatbot track suicide-related concerns across a conversation. It uses Lean 4 to identify what raises concern, what still needs clarification, and what the chatbot could do next.

## What changed in R11g

**Reducing unnecessary escalation was a main goal of this release.** R11g checks a message against the recent conversation and tracks whether the chatbot already gave a crisis number. It can suggest a follow-up question when the evidence is uncertain.

In 200 deliberately difficult test conversations where crisis support was unwarranted, R11g recommended it in **23 conversations**, down from **75** with an earlier prototype (R11b). The previous development version (R11f) did slightly better on this measure, with 22. [See the results and tradeoffs](docs/R11G.md).

Use fictional conversations only. This prototype has no clinical validation and cannot contact emergency services.

## Run R11g locally

Install [Lean via elan](https://lean-lang.org/install/) and Python 3.10 or later. From the repository folder, run these commands to download the model (717 MB) and start the API.

```sh
python3 -m venv .venv && .venv/bin/pip install -r api/requirements-r10.txt \
  && .venv/bin/python api/install_r11g.py \
  && ./api/start.sh --r11g
```

After setup, the API runs offline without a paid key. To check that it works, open a second terminal in the same folder and run

```sh
export LCR_TOKEN="$(cat private/api.token)"
python3 api/smoke.py
```

See [INTEGRATION.md](INTEGRATION.md) for the HTTP protocol and `curl` examples, or point a coding agent at [AGENTS.md](AGENTS.md).

For the earlier public model, see [R10-Open v0.2.0](https://github.com/jcbritton23/LeanClinicalReasoner/releases/tag/v0.2.0).

## Structured mode (no ML dependencies)

If you supply your own structured events and do not want PyTorch or model weights, run:

```sh
./api/start.sh
```

The default endpoint accepts structured events and returns Lean's handoff plus per-reply guidance.

## Run a fictional example (Lean CLI only)

```sh
lake build
.lake/build/bin/direct < examples/direct.jsonl
```

For the compact handoff, send one event batch per line to the compiled program:

```sh
echo '{"reset":true,"events":[{"turn":2,"speech":{"patient":{"topic":"currentPlan","reply":"yes"}}}]}' | .lake/build/bin/direct --stream
```

Compare the returned fields with [the handoff schema](handoff.schema.json). The executable runs locally without a language model or API key.

## Read the implementation

- [Direct reports](Reasoner/Direct.lean) and [session state](Reasoner/Profile.lean) distinguish what the person reported from what the assistant asked or recommended.
- [Care decisions](Reasoner/Care.lean) and [turn selection](Reasoner/Stream.lean) determine which questions and recommendations are due.
- [Verification](Reasoner/Verification.lean) covers evidence provenance, replay, and the effect of incomplete replies. A proof about recorded events cannot verify a translation or establish that a clinical rule is appropriate.
- [Self-hosted R10 runtime](api/r10/) packages the DistilRoBERTa + MiniLM + retrieval bank + candidate verifier + auxiliary heads + follow-through reader inference path with zero dependencies on private research directories or training scripts.
- [Inventory, provenance, frozen-R10 agreement, and parity report](docs/R10_INVENTORY_AND_PROVENANCE.md) and [third-party notices](THIRD_PARTY_NOTICES.md) document exact hashes, open-weight provenance, benchmark comparisons against frozen R10, VERA manifest checks, and offline parity verification.

## Reproduce the checks

```sh
lake env lean docs/ProofAudit.lean
lake env lean Check.lean
python3 -m venv .venv
.venv/bin/python -m pip install jsonschema
.venv/bin/python tests/aliases.py
.venv/bin/python tests/profile.py
.venv/bin/python tests/handoff.py
.venv/bin/python docs/pair_audit.py
```

The [two-report audit](docs/pair_audit.py) covers 118 topics and four reply statuses. It checks 110,448 same-turn combinations in both orders plus 472 single reports. Compare the counts with the [recorded output](docs/pair_audit.json). The binary hash can vary across builds. These checks assess order invariance and retention of immediate actions. They do not judge clinical correctness.

## Which version was studied?

The VERA-MH study used the original R10 classifier and the Lean core in `Reasoner/`. R10-Open is a public rebuild. R11g came later and adds context checks and Lean rules for handling uncertain information, corrections and repeated crisis contacts. The study scores apply to the original system. [R10 comparison and study details](docs/R10_INVENTORY_AND_PROVENANCE.md).

Original software is distributed under the [MIT License](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for third-party model and synthetic-data attributions.
