# LeanClinicalReasoner

A Lean 4 research prototype for tracking suicide-related safety concerns across a conversation. Given structured events—or ordinary chat messages via the self-hosted **R11g** reader—it returns severity concerns, outstanding information, clinical actions, pending follow-through, and per-reply guidance.

This repository contains the formal engine, proofs, self-hosted API, self-contained R11g inference runtime (`api/r11g/` and `api/r10/`), checksum-verifying bundle installer, fictional examples, and offline checks. It has not been validated for clinical use. It cannot contact emergency services or guarantee the safety of a response. Use fictional inputs only.

## Quick start: Self-hosted R11g API (ordinary chat text, offline, no paid API key)

Install [Lean via elan](https://lean-lang.org/install/) (pinned to Lean 4.36.0) and Python 3.10+. From a fresh clone, install dependencies, download and verify the `v0.3.0` R11g model bundle (`717.2 MB`), and start the local offline server in one command:

```sh
python3 -m venv .venv && .venv/bin/pip install -r api/requirements-r10.txt \
  && .venv/bin/python api/install_r11g.py \
  && ./api/start.sh --r11g
```

After installation, `./api/start.sh --r11g` runs **100% locally and offline** (`HF_HUB_OFFLINE=1`, `TRANSFORMERS_OFFLINE=1`) with no Hugging Face cache or paid API key required. Verify in a second terminal:

```sh
export LCR_TOKEN="$(cat private/api.token)"
python3 api/smoke.py
```

See [INTEGRATION.md](INTEGRATION.md) for the HTTP protocol and `curl` examples, or point a coding agent at [AGENTS.md](AGENTS.md).

[R11g results and limitations](docs/R11G.md) include both improved recall and remaining false escalations. R11g was developed after the study. For the historical public rebuild, see [R10-Open v0.2.0](https://github.com/jcbritton23/LeanClinicalReasoner/releases/tag/v0.2.0). Existing `--r10` installations remain supported.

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

## Scope of this release

The original Lean 4 core under `Reasoner/` is the exact version evaluated in the VERA-MH study (byte-identical to the evaluation manifest). The self-hosted API, `api/r10/` runtime, installer, and three minor prompt-formatter wording updates in [`api/guidance.py`](api/guidance.py) are documented in [docs/R10_INVENTORY_AND_PROVENANCE.md](docs/R10_INVENTORY_AND_PROVENANCE.md).

The publicly distributed **`R10-Open`** bundle (`v0.2.0`, `r10_open.pt` + `follow_reader.pt`, 7,554-entry retrieval bank) was rebuilt from the exact R10 recipe after replacing 1,390 commercial-model-screened training annotations with open-weight `z-ai/glm-5.3` annotations so every distributed artifact has clean open-weight provenance. Across 2,499 internal/challenge/matched messages and 4,527 live CRADLE-Dialogue turns, `R10-Open` preserves frozen R10 performance and achieves `91–99%` single-turn Lean tier agreement (`κ = 0.91–0.96`) and `89.6–89.7%` multi-turn Lean action agreement (`κ = 0.70–0.78`); see [docs/R10_INVENTORY_AND_PROVENANCE.md](docs/R10_INVENTORY_AND_PROVENANCE.md) for full tables. Original benchmark runner scripts, private records, and VERA-MH transcripts are outside this release.

Original software is distributed under the [MIT License](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for third-party model and synthetic-data attributions.
