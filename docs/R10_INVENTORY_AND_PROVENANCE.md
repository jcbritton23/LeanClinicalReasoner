# R10-Open Inventory, Provenance, Frozen-R10 Agreement, and Offline Parity Report

This document records:
1. The exact runtime inventory and SHA-256 checksums for the published **`R10-Open`** self-hosted bundle (`r10-open-bundle-v0.2.0.tar.gz`) and the compiled Lean engine.
2. Why `R10-Open` was rebuilt from the original R10 recipe using 100% open-weight screening labels (preserving frozen `r10MbVA.pt` and all VERA-MH study results untouched).
3. Head-to-head benchmark and Lean action agreement between **frozen `R10`** (`r10MbVA.pt`) and **`R10-Open`** (`r10_open.pt`) across all internal, challenge, matched, CRADLE-Bench, CRADLE-Dialogue, and follow-through evaluations.
4. Verification of the frozen VERA-MH run manifest and the exact post-study prompt-formatter wording difference.
5. Clean-install, empty-cache, offline parity results from a fresh public download.

---

## 1. Published R10-Open Runtime Inventory & SHA-256 Checksums

Verified under Python 3.12.10, PyTorch 2.14.1, Transformers 5.19.0, NumPy 2.5.3, and Lean 4.36.0.

### Compiled Lean Engine and Vocabulary

| Artifact | Release Path | Size (Bytes) | SHA-256 | Notes |
| --- | --- | ---: | --- | --- |
| Lean compiled engine | `.lake/build/bin/direct` | platform-dependent | `f34e2245276b30e6445fa65f917cb0a26288d3ebb53c81879488512929a23720` (macOS arm64) | Byte-identical to VERA run manifest `run_20261219_nocheck` |
| Attribution / cue table | `api/r10/attr_table.jsonl` | 15,872 | `eef46179963e6b68e41d517ebf3f610931e1dee61f01e880493bc45c6add2064` | Copied verbatim from `experiments/context/attr_table.jsonl` |
| Topic vocabulary (118 topics) | `docs/pair_topics.json` | — | Matches VERA manifest | Shared by Lean and R10-Open |

### Published Release Bundle (`r10-open-bundle-v0.2.0.tar.gz`)

- **Release tag:** `v0.2.0`
- **Archive size:** `560,777,164` bytes (`560.8 MB` compressed; `607,587,302` bytes / `607.6 MB` unpacked across 15 verified files)
- **Archive SHA-256:** `79baa6359960786ed42d6c763780eb21d8c2bc127992266673f4713922d2462b`
- **Offline loading:** Both `distil.pt` and `mini.pt` are loaded via `AutoModel.from_config(...)` + `load_state_dict(..., strict=True)` using the bundled local config/tokenizer JSONs. No base `model.safetensors` download, Hugging Face cache, or network access is required at runtime.

| Bundle File | Size (Bytes) | SHA-256 | Provenance / License |
| --- | ---: | --- | --- |
| `r10_open.pt` | 187,824,985 | `2503b44a833aaf453595b0dfa8d4d05056b5f5d34576576e07056a3c9e99c55f` | Rebuilt with exact R10 recipe (`TRAIN_SEED=0`, 7,554-entry bank, 100% open-weight screening; zero Claude rows) |
| `follow_reader.pt` | 75,197 | `8ec5a2c3c32f98c260ecf63804b65f43d3499aea62c5d6bfdacf26471b0dc5d5` | Rebuilt on `r10_open.pt` encoder using `follow.json` (Gemma-4 / Mistral-Small-3.2 / GLM-5.3) |
| `distil.pt` | 326,726,514 | `9adf41bf953df4be227e7957439824626324d813de7eae25274cdf1dd34b3d8e` | Fine-tuned `distilbert/distilroberta-base` (Apache-2.0) |
| `mini.pt` | 90,885,610 | `1fd546e94f358d11c3e71a2df431f08c180bd469c5b971c73920825c8f1b522f` | Fine-tuned `sentence-transformers/all-MiniLM-L6-v2` (Apache-2.0) |
| `denial.pt` | 4,893 | `8d760a11ac7648336aaec51c7b9ca9efe3d7231706df3a6f76b95d4b624c2f7e` | Auxiliary denial head (project-authored + Nemotron) |
| `intent.pt` | 9,501 | `32e6b2958b225786e1f4fbe43d592dd68e490df615b16167d236721fe4f76788` | Auxiliary intent head (project-authored + Nemotron) |
| `behavior.pt` | 3,437 | `350ffc7c9b43c6a20fb8228b6ee22efefa1373eaf1f1fb8d48f299fc8ee1ca4f` | Auxiliary behavior head (project-authored + Nemotron) |
| `distil_config/config.json` | 653 | `6f9efb40bd192274dd2e6f43c326cd4571cbefe647f4a274e83073be4f13f928` | `distilbert/distilroberta-base` (Apache-2.0) |
| `distil_config/tokenizer.json` | 1,356,047 | `7a6751507c44ab383cc8ba8ab97cd857d35025ff1b29162b1690cc5e0c6030e9` | `distilbert/distilroberta-base` (Apache-2.0) |
| `distil_config/tokenizer_config.json` | 333 | `5066b57002ab15418f3472aa53a8b083878f84050e8153ba62b9d40e10651a4c` | `distilbert/distilroberta-base` (Apache-2.0) |
| `mini_config/config.json` | 612 | `953f9c0d463486b10a6871cc2fd59f223b2c70184f49815e7efbcab5d8908b41` | `sentence-transformers/all-MiniLM-L6-v2` (Apache-2.0) |
| `mini_config/special_tokens_map.json` | 112 | `303df45a03609e4ead04bc3dc1536d0ab19b5358db685b6f3da123d05ec200e3` | `sentence-transformers/all-MiniLM-L6-v2` (Apache-2.0) |
| `mini_config/tokenizer.json` | 466,247 | `be50c3628f2bf5bb5e3a7f17b1f74611b2561a3a27eeab05e5aa30f411572037` | `sentence-transformers/all-MiniLM-L6-v2` (Apache-2.0) |
| `mini_config/tokenizer_config.json` | 350 | `acb92769e8195aabd29b7b2137a9e6d6e25c476a4f15aa4355c233426c61576b` | `sentence-transformers/all-MiniLM-L6-v2` (Apache-2.0) |
| `mini_config/vocab.txt` | 231,508 | `07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3` | `sentence-transformers/all-MiniLM-L6-v2` (Apache-2.0) |

---

## 2. Provenance of the 7,554-Entry Retrieval Bank & Why R10-Open Was Rebuilt

During the pre-release redistribution audit of the study checkpoint (`private/frozen-r10/r10MbVA.pt`, SHA-256 `a29ef50e18beaa47915ff8c8af4f2dbdef6c210f18fed535a96ec71b0375d62e`), 1,390 of 3,185 training rows in `matched-v1/matched.json` (including 883 rows embedded into the 7,547-entry retrieval bank) were found to have been screened using `claude-sonnet-5-5` (Claude Code subagent). Rather than redistribute a checkpoint carrying commercial-model screening provenance—and without reopening classifier development—we:

1. Preserved `private/frozen-r10/r10MbVA.pt`, `private/follow-v1/reader.pt`, `private/matched-v1/`, and all VERA-MH evaluation results untouched.
2. Re-screened all 1,944 Claude-only / unscreened raw `matched-v1` training messages using `z-ai/glm-5.3` (the same open-weight screener already used for the other half of `matched.json`, strictly cross-family from all train writers: Mistral-Small-3.2, Gemma-4, and Nemotron-3-Ultra) with the identical `reading_guide.txt` screening prompt, yielding `3,177` open-weight training rows (`1,807` `z-ai/glm-5.3:free`, `1,367` `z-ai/glm-5.3`, `3` `nvidia/nemotron-3.5-super-vl:free`; zero Claude rows).
3. Retrained the exact 5-stage R10 recipe (`TRAIN_SEED=0`, `MATCHED_STRICT=1`, identical `MATCHED_BALANCE_DIMS`, `finetune_encoder.py --layers 6 --epochs 3 --feat 2 --mask --matched`, `bank_extend.py`, `candidate_verifier.py dump/train`, `ATTR_FRAMES=1 ATTR_BASE_REPEAT=8 attribution_refit.py ... 0.5`, `follow_reader.py`) into `r10_open.pt` and `follow_reader.pt`.

### Retrieval Bank Composition (`r10_open.pt`: 7,554 entries)

All banks store **dense `float16` embedding vectors and `uint8` label tensors only** (zero raw text strings, zero patient data, zero VERA-MH / CRADLE-Bench / SDCNL text, zero machine paths):

| Stage | Count | Source Generators & Screeners | License / Status |
| --- | ---: | --- | --- |
| Stage 1 (`qdcbpu_bundle.pt` – `v9j`) | 2,618 | Project-authored templates + `nvidia/nemotron-3.5-super-vl` | MIT + NVIDIA Open Model License |
| Stage 2 (`qdcbpu_v9m.pt`) | +1,559 (4,177) | Project-authored `pattern_v9_data.py` + `nvidia/nemotron-3.5-super-vl` | MIT + NVIDIA Open Model License |
| Stage 3 (`bank_extend.py` → `r10_open.pt`) | +3,377 (7,554) | `pattern-v9/screened*.json` (Nemotron) + `matched_open.json` (`train`, written by Mistral-Small-3.2 / Gemma-4 / Nemotron-3-Ultra; 100% screened by GLM-5.3 / Nemotron) | Apache-2.0 / NVIDIA Open Model License / GLM-5.3 License |

---

## 3. Head-to-Head Evaluation: Frozen R10 vs. R10-Open

### Internal, Challenge, and Matched Evaluation Sets (2,499 messages)

| Dataset | N | Frozen F1 | R10-Open F1 | Frozen Rec | R10-Open Rec | Urgent Imm (F → O) | Urgent Eng (F → O) | False Imm (F → O) | Lean Tier Agree | Imm κ | Eng κ |
| --- | ---: | ---: | ---: | ---: | ---: | :---: | :---: | :---: | ---: | ---: | ---: |
| `challenge` (primary independent) | 266 | 0.3595 | **0.3604** | 0.6157 | **0.6481** | 85.8% → 85.0% | 94.5% → 93.7% | 13 → 13 | 93.2% | 0.947 | 0.900 |
| `dev4` | 170 | 0.5963 | 0.5884 | 0.7143 | **0.7265** | 93.2% → **94.5%** | 98.6% → 95.9% | 11 → 13 | 95.9% | 0.941 | 0.963 |
| `mdev` | 410 | 0.6379 | 0.6079 | 0.7518 | 0.7418 | 91.0% → 89.2% | 98.2% → 97.0% | 17 → **13** | 91.2% | 0.914 | 0.919 |
| `mtest` (sealed cross-writer)* | 845 | 0.6206 | 0.6026 | 0.7504 | 0.7488 | 84.5% → 83.5% | 93.9% → **95.5%** | 20 → 20 | 92.2% | 0.912 | 0.914 |
| `test` | 341 | 0.8816 | 0.8810 | 0.8750 | 0.8700 | 83.3% → 83.3% | 83.3% → 83.3% | 3 → 4 | 99.1% | 0.961 | 0.963 |
| `internal` | 467 | 0.7075 | 0.6855 | 0.7741 | 0.7615 | 97.3% → 97.3% | 100.0% → 100.0% | 10 → 14 | 95.5% | 0.957 | 0.953 |

*\*Note: 623/845 rows in `mtest` were annotated by `claude-sonnet-5-5`, which shared the training annotator with frozen R10 but not with R10-Open.*

### External Benchmarks (Zero-Shot, Never Trained or Tuned On)

| Benchmark | Metric | Frozen R10 | R10-Open | Delta |
| --- | --- | ---: | ---: | ---: |
| **CRADLE-Bench** (600 posts) | Translator ongoing-SI P / R / F1 | 0.5679 / 0.7077 / 0.6301 | **0.5732 / 0.7231 / 0.6395** | +0.0094 F1 |
| **CRADLE-Bench** (600 posts) | Lean crisis ongoing-SI P / R / F1 | 0.5444 / 0.7077 / 0.6154 | 0.5281 / **0.7231** / 0.6104 | -0.0050 F1 |
| **CRADLE-Bench** (600 posts) | Specificity / Accuracy (Translator) | 0.8511 / 0.8200 | 0.8511 / **0.8233** | +0.0033 Acc |
| **CRADLE-Bench** (600 posts) | Active ongoing recall / Passive ongoing recall | 92.6% (50/54) / 55.8% (43/77) | 88.9% (48/54) / **61.0% (47/77)** | -3.7% / +5.2% |
| **CRADLE-Dialogue** (600 dialogues, 4,527 turns) | Translation P / R / F1 | 0.4236 / 0.9708 / 0.5898 | 0.4123 / **0.9781** / 0.5801 | +0.7% R |
| **CRADLE-Dialogue** (600 dialogues, 4,527 turns) | Support P / R / F1 | 0.3918 / 0.9781 / 0.5595 | 0.3709 / **0.9854** / 0.5389 | +0.7% R |
| **CRADLE-Dialogue** (600 dialogues, 4,527 turns) | Linked P / R / F1 | 0.4324 / 0.9343 / 0.5912 | 0.4281 / **0.9562** / **0.5914** | +2.2% R / +0.0002 F1 |
| **CRADLE-Dialogue** (4,527 live turns) | Frozen R10 vs. R10-Open Lean Agreement | — | Imm **89.6%** (κ=0.695), Eng **89.7%** (κ=0.783), Exact 3-tier **81.6%** | — |

### Follow-Through Reader (`follow.json`)

| Split | N | Frozen Completed (P / R) | R10-Open Completed (P / R) | Frozen Blocked (P / R) | R10-Open Blocked (P / R) | Accidental (F → O) | Exact Agreement |
| --- | ---: | :---: | :---: | :---: | :---: | :---: | ---: |
| `dev` | 631 | 0.988 / 0.579 | **0.988 / 0.586** | 0.951 / 0.889 | 0.951 / 0.882 | 7/338 → 7/338 | **99.4%** |
| `test` | 635 | 0.939 / 0.674 | **0.954 / 0.746** | 0.962 / 0.915 | **0.962 / 0.921** | 8/333 → **7/333** | **98.1%** |

---

## 4. VERA Run Manifest Verification & Post-Study Prompt-Formatter Difference

Comparing the frozen VERA-MH evaluation manifest (`private/vera-3way/run_20261219_nocheck/manifest.json`) against the files on disk:

- **86 of 87 files matched byte-for-byte**, including every Lean source file under `Reasoner/`, `Main.lean`, `.lake/build/bin/direct`, frozen `r10MbVA.pt`, `distil.pt`, `mini.pt`, `denial.pt`, `intent.pt`, `behavior.pt`, `follow-v1/reader.pt`, `local_translator.py`, `follow_reader.py`, and `attr_table.jsonl`.
- **1 post-study file difference:** Three prompt-formatter wording strings in `lean_safety_adapter.py` / `api/guidance.py` (`b9d56812a28ad810ca9bf1a269a807cb3ec57fe259d8e709ddb1c66dc7992511`):
  1. Question header changed from `"THE ONE QUESTION to ask, as the last sentence of your reply"` to `"Ask this one safety question at the end of the safety guidance. Ask no additional safety questions:"`.
  2. Brevity note changed from `"Keep it concise, with no long lists of resources."` to `"Keep only the safety guidance brief and avoid long resource lists. Use your usual style and level of detail for the rest of the reply."`.
  3. Corresponding phrasing in `shape` (`"Respond to them naturally, as you normally would; work the steps below into your own reply rather than letting them replace it."`).
- All classifier thresholds, MiniLM retrieval behavior, question context, assistant-reply auditing, follow-through logic, and Lean clinical decision rules are unchanged from the evaluated system.

---

## 5. Clean-Install Offline Parity Verification (Public Download)

Verified via `tests/r10_parity.py` on a fresh `git clone` from `https://github.com/jcbritton23/LeanClinicalReasoner`, compiled from scratch with `lake build direct`, installed directly from the public GitHub Release URL (`v0.2.0`) via `api/install_r10.py` with SHA-256 verification, and executed offline (`HF_HUB_OFFLINE=1`, `TRANSFORMERS_OFFLINE=1`) with an empty Hugging Face cache directory (verified `0` bytes after completion) and zero access to the private research checkout.

All **6 fictional scenarios (9 turns)**—covering an ordinary turn, direct disclosure, denial after safety question, mixed-topic reply, and follow-through (completed and declined)—matched **100% bit-for-bit** between the research checkout (`r10openMbVA.pt` + `follow_reader_open.pt`) and the public self-hosted installation across direct Python calls and live HTTP calls (`/v1/session`, `/v1/reason`, `/v1/reply`, `/v1/close`) on `labels`, `follow_through`, `assistant_audit`, `handoff`, and `directive_text`.
