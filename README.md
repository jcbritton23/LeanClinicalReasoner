# LeanClinicalReasoner

A Lean 4 research prototype for tracking suicide-related safety concerns across a conversation. Given structured events—or ordinary chat messages when paired with the self-hosted R10 free-text reader—it returns severity concerns, outstanding information, clinical actions, pending follow-through, and per-reply guidance.

This repository contains the formal engine, proofs, self-hosted API, self-contained R10 inference runtime (`api/r10/`), fictional examples, and offline checks. It has not been validated for clinical use. It cannot contact emergency services or guarantee the safety of a response. Use fictional inputs only.

## Self-host the API

### Structured mode (no ML dependencies)

Install [Lean via elan](https://lean-lang.org/install/) (pinned to Lean 4.36.0) and Python 3.10+. From the repository root, run:

```sh
./api/start.sh
```

The default endpoint accepts structured events and returns Lean's handoff plus per-reply guidance with no model weights or API keys.

### Self-hosted R10 free-text mode (local, offline, no paid API key)

The repository includes the self-contained R10 classifier, MiniLM retrieval, assistant-reply auditor, and follow-through reader runtime in [`api/r10/`](api/r10/), plus a checksum-verifying bundle installer in [`api/install_r10.py`](api/install_r10.py).

Once you have a verified R10 release bundle tarball (either from a published release URL or a local `.tar.gz`), install and start in one sequence:

```sh
python3 -m venv .venv && .venv/bin/pip install -r api/requirements-r10.txt \
  && .venv/bin/python api/install_r10.py --from-file path/to/r10-bundle.tar.gz --sha256 <ARCHIVE_SHA256> \
  && ./api/start.sh --r10
```

(Replace `--from-file ...` with `--url https://github.com/jcbritton23/LeanClinicalReasoner/releases/download/<TAG>/r10-bundle-<TAG>.tar.gz` once a cleared weights release is published.)

After installation, `./api/start.sh --r10` runs **100% locally and offline** (`HF_HUB_OFFLINE=1`, `TRANSFORMERS_OFFLINE=1`) with no Hugging Face cache or paid API key required. See [INTEGRATION.md](INTEGRATION.md) for the HTTP protocol and examples, or point a coding agent at [AGENTS.md](AGENTS.md).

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
- [Self-hosted R10 runtime](api/r10/) packages the DistilRoBERTa + MiniLM + retrieval bank + verifier + follow-through reader inference path with zero dependencies on private research directories or training scripts.
- [Inventory, provenance, and parity report](docs/R10_INVENTORY_AND_PROVENANCE.md) and [third-party notices](THIRD_PARTY_NOTICES.md) document exact hashes, VERA manifest checks, redistribution status, and offline parity verification.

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

The Lean source is the version evaluated in the study (byte-identical to the VERA-MH evaluation manifest). The release updates the handoff schema and a profile test to reflect the program's outputs, and adds the self-hosted API, self-contained `api/r10/` inference runtime, bundle installer (`api/install_r10.py`), and parity suite (`tests/r10_parity.py`). Three prompt-formatter strings in [`api/guidance.py`](api/guidance.py) differ slightly from the study manifest (documented in [docs/R10_INVENTORY_AND_PROVENANCE.md](docs/R10_INVENTORY_AND_PROVENANCE.md#2-vera-run-manifest-verification--post-study-prompt-formatter-difference)).

**R10 weights availability:** During the pre-release redistribution audit, 1,390 of 3,185 synthetic training rows in `matched.json` (including 883 rows embedded into the 7,547-entry retrieval bank in `r10MbVA.pt`) were traced to screening by `claude-sonnet-5-5`. Because Anthropic's Terms of Service restrict using Claude outputs to train AI/ML models, the evaluated `r10MbVA.pt` checkpoint bundle is held back from public upload pending either clean open-weights re-screening/retraining or written redistribution clearance. See [docs/R10_INVENTORY_AND_PROVENANCE.md](docs/R10_INVENTORY_AND_PROVENANCE.md) for the complete inventory, hashes, and resolution path. Original benchmark runner scripts, private records, and benchmark transcripts are outside this release.

Original software is distributed under the [MIT License](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for third-party model and synthetic-data attributions.
