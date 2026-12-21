# LeanClinicalReasoner

A Lean 4 research prototype for tracking suicide-related safety concerns across a conversation. Given structured events, it returns severity concerns, outstanding information, clinical actions and pending follow-through.

This repository contains the formal engine, proofs, fictional examples and offline checks. It has not been validated for clinical use. It cannot assess a person from free text, contact emergency services or guarantee the safety of a response. Use fictional inputs only.

## Self-host the API

Run `./api/start.sh` after installing Lean and Python 3.10+. The public endpoint accepts structured events and returns Lean’s handoff plus per-reply guidance. Bring your own translator for free text. See [integration instructions](INTEGRATION.md) or point a coding agent at [AGENTS.md](AGENTS.md).

The [R10 study notes](docs/R10_STUDY.md) identify the evaluated checkpoint, who generated and screened the synthetic examples, and which results readers can reproduce. The trained reader bundle remains private pending redistribution review.

## Run a fictional example

Install [Lean via elan](https://lean-lang.org/install/). The project pins Lean 4.36.0. From the repository root, run

```sh
lake build
.lake/build/bin/direct < examples/direct.jsonl
```

For the compact handoff, send one event batch per line to the compiled program.

```sh
echo '{"reset":true,"events":[{"turn":2,"speech":{"patient":{"topic":"currentPlan","reply":"yes"}}}]}' | .lake/build/bin/direct --stream
```

Compare the returned fields with [the handoff schema](handoff.schema.json). The executable runs locally without a language model or API key.

## Read the implementation

- [Direct reports](Reasoner/Direct.lean) and [session state](Reasoner/Profile.lean) distinguish what the person reported from what the assistant asked or recommended.
- [Care decisions](Reasoner/Care.lean) and [turn selection](Reasoner/Stream.lean) determine which questions and recommendations are due.
- [Verification](Reasoner/Verification.lean) covers evidence provenance, replay and the effect of incomplete replies. A proof about recorded events cannot verify a translation or establish that a clinical rule is appropriate.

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

## Scope of this release

The Lean source is the version evaluated in the study. The release updates the handoff schema and a profile test to reflect the program’s outputs. The audit reports the local executable hash without requiring a platform-specific binary match. The API and prompt formatter are post-study additions. The R10 classifier, weights, retrieval bank, original benchmark runner, private records and benchmark transcripts are outside this release. The repository alone cannot reproduce the end-to-end VERA-MH scores.

Original software is distributed under the [MIT License](LICENSE).
