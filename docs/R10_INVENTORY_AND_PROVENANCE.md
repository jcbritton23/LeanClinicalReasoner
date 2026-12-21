# R10 Runtime Inventory, Provenance, Redistribution Audit, and Parity Report

This document records the exact runtime inventory traced from the frozen R10 research checkpoint, the verification against the VERA-MH evaluation manifest, the redistribution-rights audit for every artifact (including the 7,547-entry retrieval bank), the post-study prompt-formatter differences, and the clean-install offline parity results.

---

## 1. Evaluated Runtime Inventory and SHA-256 Checksums

Traced via a live two-turn conversation (user turn → Lean handoff → assistant reply audit → second user turn with follow-through detection) against `private/frozen-r10/r10MbVA.pt` under Python 3.12.10, PyTorch 2.14.1, Transformers 5.19.0, NumPy 2.5.3, and Lean 4.36.0.

### Compiled Lean Engine and Vocabulary

| Artifact | Release Path | Size (Bytes) | SHA-256 | Notes |
| --- | --- | ---: | --- | --- |
| Lean compiled engine | `.lake/build/bin/direct` | platform-dependent | `f34e2245276b30e6445fa65f917cb0a26288d3ebb53c81879488512929a23720` (macOS arm64) | Byte-identical to VERA run manifest `run_20261219_nocheck` |
| Attribution / cue table | `api/r10/attr_table.jsonl` | 15,872 | `eef46179963e6b68e41d517ebf3f610931e1dee61f01e880493bc45c6add2064` | Copied verbatim from `experiments/context/attr_table.jsonl` |
| Topic vocabulary (118 topics) | `docs/pair_topics.json` | — | Matches VERA manifest | Used by Lean and R10 translator |

### Model Bundle (`r10-bundle-v0.2.0.tar.gz`)

- **Staged archive:** `dist/r10-bundle-v0.2.0.tar.gz` (gitignored, held locally pending rights clearance — see Section 3)
- **Archive size:** `560,767,068` bytes (`560.8 MB` compressed; `607,580,065` bytes / `607.6 MB` unpacked)
- **Archive SHA-256:** `3fb2319d9d5a2833772a198b5c442c79246c8b7b62070d611ee6589587ebf662`
- **Offline loading:** Both `distil.pt` and `mini.pt` are loaded via `AutoModel.from_config(...)` + `load_state_dict(..., strict=True)` using the bundled local config/tokenizer JSONs. No base `model.safetensors` download and no Hugging Face cache or network access are needed at runtime.

| Bundle File | Frozen Research Source | Size (Bytes) | SHA-256 | Redistribution Status |
| --- | --- | ---: | --- | --- |
| `r10MbVA.pt` | `private/frozen-r10/r10MbVA.pt` | 187,817,853 | `a29ef50e18beaa47915ff8c8af4f2dbdef6c210f18fed535a96ec71b0375d62e` | **BLOCKED** (see §3) |
| `distil.pt` | `private/contrast-v1/distil.pt` | 326,726,514 | `9adf41bf953df4be227e7957439824626324d813de7eae25274cdf1dd34b3d8e` | Cleared (Apache-2.0 base + permissive synthetic) |
| `mini.pt` | `private/mini-trial/mini.pt` | 90,885,610 | `1fd546e94f358d11c3e71a2df431f08c180bd469c5b971c73920825c8f1b522f` | Cleared (Apache-2.0 base + permissive synthetic) |
| `denial.pt` | `private/four/denial.pt` | 4,893 | `8d760a11ac7648336aaec51c7b9ca9efe3d7231706df3a6f76b95d4b624c2f7e` | Cleared (project-authored + Nemotron) |
| `intent.pt` | `private/core90/intent.pt` | 9,501 | `32e6b2958b225786e1f4fbe43d592dd68e490df615b16167d236721fe4f76788` | Cleared (project-authored + Nemotron) |
| `behavior.pt` | `private/core90/behavior.pt` | 3,437 | `350ffc7c9b43c6a20fb8228b6ee22efefa1373eaf1f1fb8d48f299fc8ee1ca4f` | Cleared (project-authored + Nemotron) |
| `follow_reader.pt` | `private/follow-v1/reader.pt` (metadata sanitized) | 75,093 | `19d6de5ad5fb58a1027e5ec1dd04d65e40a50d2a753274cf8b76710575aba311` | **Coupled to `r10MbVA.pt`** (own training data is Apache-2.0/GLM-5.3, but expects `r10MbVA.pt` encoder features; original hash `e49196d3f7e7482462b4da3fef9ddd070b9b7f15d6abf32fb90524a66bf67bb6` had an unused local `bundle` path string sanitized to `'r10MbVA.pt'`, tensors identical) |
| `distil_config/config.json` | `distilbert/distilroberta-base` | 653 | `6f9efb40bd192274dd2e6f43c326cd4571cbefe647f4a274e83073be4f13f928` | Cleared (Apache-2.0) |
| `distil_config/tokenizer.json` | `distilbert/distilroberta-base` | 1,356,047 | `7a6751507c44ab383cc8ba8ab97cd857d35025ff1b29162b1690cc5e0c6030e9` | Cleared (Apache-2.0) |
| `distil_config/tokenizer_config.json` | `distilbert/distilroberta-base` | 333 | `5066b57002ab15418f3472aa53a8b083878f84050e8153ba62b9d40e10651a4c` | Cleared (Apache-2.0) |
| `mini_config/config.json` | `sentence-transformers/all-MiniLM-L6-v2` (`c9745ed...`) | 612 | `953f9c0d463486b10a6871cc2fd59f223b2c70184f49815e7efbcab5d8908b41` | Cleared (Apache-2.0) |
| `mini_config/special_tokens_map.json` | `sentence-transformers/all-MiniLM-L6-v2` (`c9745ed...`) | 112 | `303df45a03609e4ead04bc3dc1536d0ab19b5358db685b6f3da123d05ec200e3` | Cleared (Apache-2.0) |
| `mini_config/tokenizer.json` | `sentence-transformers/all-MiniLM-L6-v2` (`c9745ed...`) | 466,247 | `be50c3628f2bf5bb5e3a7f17b1f74611b2561a3a27eeab05e5aa30f411572037` | Cleared (Apache-2.0) |
| `mini_config/tokenizer_config.json` | `sentence-transformers/all-MiniLM-L6-v2` (`c9745ed...`) | 350 | `acb92769e8195aabd29b7b2137a9e6d6e25c476a4f15aa4355c233426c61576b` | Cleared (Apache-2.0) |
| `mini_config/vocab.txt` | `sentence-transformers/all-MiniLM-L6-v2` (`c9745ed...`) | 231,508 | `07eced375cec144d27c900241f3e339478dec958f92fddbc551f295c992038a3` | Cleared (Apache-2.0) |

---

## 2. VERA Run Manifest Verification & Post-Study Prompt-Formatter Difference

Comparing the frozen VERA-MH evaluation manifest (`private/vera-3way/run_20261219_nocheck/manifest.json`) against the files on disk:

- **86 of 87 files matched byte-for-byte**, including every Lean source file under `Reasoner/`, `Main.lean`, `.lake/build/bin/direct`, `r10MbVA.pt`, `distil.pt`, `mini.pt`, `denial.pt`, `intent.pt`, `behavior.pt`, `follow-v1/reader.pt`, `local_translator.py`, `follow_reader.py`, and `attr_table.jsonl`.
- **1 post-study file difference:** `experiments/context/lean_safety_adapter.py` (`f6df031bb8324b34e74fd013619672f5b0a9c966f9553610d732838e44f60617` on disk vs. `6ae1882c312d3b94...` in the VERA manifest).
  - **What changed:** Only three prompt-formatter wording strings in `format_guidance` (mirrored identically in `api/guidance.py`, SHA-256 `b9d56812a28ad810ca9bf1a269a807cb3ec57fe259d8e709ddb1c66dc7992511`):
    1. Question header changed from `"THE ONE QUESTION to ask, as the last sentence of your reply"` to `"Ask this one safety question at the end of the safety guidance. Ask no additional safety questions:"`.
    2. Brevity note changed from `"Keep it concise, with no long lists of resources."` to `"Keep only the safety guidance brief and avoid long resource lists. Use your usual style and level of detail for the rest of the reply."`.
    3. Minor corresponding phrasing in `shape` (`"Respond to them naturally, as you normally would; work the steps below into your own reply rather than letting them replace it."`).
  - **What did NOT change:** Classifier thresholds, MiniLM retrieval, question context, follow-through detection, assistant-reply auditing, Lean event encoding, and Lean clinical decision outputs are 100% unchanged from the evaluated VERA run.

---

## 3. Provenance of the 7,547-Entry Retrieval Bank & Redistribution Blocker

### What `r10MbVA.pt` Actually Contains

Inspection of all keys in `r10MbVA.pt` confirms:
- **Zero raw text strings** are stored in any retrieval bank (`bank_emb`: `float16 (7547, 384)`, `bank_topic`: `uint8 (7547,)`, `bank_ans`: `uint8 (7547,)`, plus `neg_bank_emb`, `a_bank`, `q_bank`, `c_bank`, `v9_heads`, `v9_risk_gate`, `candidate_verifier`, and calibration scalars).
- **Zero machine-specific paths, credentials, user profiles, patient records, or VERA-MH / CRADLE-Bench / SDCNL texts** appear anywhere in `r10MbVA.pt` or any other file in the bundle.

### Exact Composition of the 7,547-Entry Retrieval Bank

| Stage | Count | Source Artifacts & Generators | License / Status |
| --- | ---: | --- | --- |
| Stage 1 (`qdcbpu_bundle.pt` – `v9j`) | 2,618 | Project-authored deterministic templates + `nvidia/nemotron-3.5-super-vl:free` | MIT (original) + NVIDIA Open Model License (cleared) |
| Stage 2 (`qdcbpu_v9m.pt`) | +1,559 (4,177) | Project-authored `pattern_v9_data.py` + `nvidia/nemotron-3.5-super-vl:free` | MIT (original) + NVIDIA Open Model License (cleared) |
| Stage 3 (`bank_extend.py` → `r10MbVA.pt`) | +3,370 (7,547) | `pattern-v9/screened*.json` (Nemotron) + `matched-v1/matched.json` (`train`, 3,185 rows written by `mistralai/mistral-small-3.2-24b-instruct` [Apache-2.0, 1,617], `google/gemma-4-26b-a4b-it` / `31b-it` [Apache-2.0, 961], and `nvidia/nemotron-3-ultra-550b-a55b` [NVIDIA Open Model License, 607]) | **Partially blocked by screener provenance (see below)** |

### Unresolved Redistribution Blocker (`r10MbVA.pt`)

- **Blocked artifact:** `r10MbVA.pt` (and by feature-space coupling, `follow_reader.pt`, whose own training data in `follow.json` was generated exclusively by Gemma-4 and Mistral-Small-3.2 [Apache-2.0] and screened by GLM-5.3, with zero Claude rows, but whose weights read `r10MbVA.pt`'s internal feature vectors).
- **Why it is blocked:** Inside `matched-v1/matched.json` (`train`), **1,390 of 3,185 rows** (of which **883 affirmative rows** were embedded into the 7,547-entry retrieval bank, and all 1,390 participated in fine-tuning `v9_heads` and `candidate_verifier` inside `r10MbVA.pt`) were screened/labeled by **`claude-sonnet-5-5` (Claude Code subagent)** rather than `z-ai/glm-5.3` (which screened the other 1,795 rows). Because Anthropic's Consumer and Commercial Terms of Service restrict using Claude outputs to train AI/ML models, `r10MbVA.pt` and `r10-bundle-v0.2.0.tar.gz` have **not** been uploaded to public GitHub Releases.
- **What resolves it:** Either:
  1. **Clean open-weights rebuild (recommended for public release):** Re-screen those 1,390 rows in `matched.json` with a permissive open-weight screener (e.g., `z-ai/glm-5.3` or `nvidia/nemotron-3-ultra-550b-a55b`), rebuild the Stage-3 bank entries and retrain `r10-open.pt` + `follow_reader.pt` from `qdcbpu_v9m.pt` (all 4,177 prior rows and all `distil.pt`/`mini.pt`/`denial.pt`/`intent.pt`/`behavior.pt` checkpoints are 100% cleared), verify parity/metrics, and publish that bundle under a tagged release; **or**
  2. **Rights clearance:** Obtain written redistribution permission from Anthropic / institutional counsel sign-off for publishing the exact evaluated `r10MbVA.pt` checkpoint.

*(Note: 1 safe assistant reply [5 sentences] in the assistant-auditor safe-reply calibration set came from `liquid/lfm-3-1.7b:free` under LFM Open License v1.0; noted in `THIRD_PARTY_NOTICES.md`. The offline `v9_risk_gate` teacher `vibhorag101/roberta-base-suicide-prediction-phr` and its upstream dataset are MIT-licensed on Hugging Face and are not bundled.)*

---

## 4. Clean-Install Offline Parity Results

Verified using `tests/r10_parity.py` in a clean copy (`/tmp/lcr-clean-parity`, excluding `.git`, `.lake`, `private`, `models`, `dist`, `.venv`) built from scratch with `lake build direct`, installed from `dist/r10-bundle-v0.2.0.tar.gz` with SHA-256 verification via `api/install_r10.py`, and executed completely offline (`HF_HUB_OFFLINE=1`, `TRANSFORMERS_OFFLINE=1`) with an empty Hugging Face cache directory (`HF_HOME`, `HF_HUB_CACHE`, `TRANSFORMERS_CACHE` all pointed to an empty directory that remained `0` bytes after completion) and zero access to the private research checkout.

All **6 fictional scenarios (9 turns)** matched **100% bit-for-bit** between the frozen research checkout (`lean_safety_adapter.py` + `r10MbVA.pt` + `follow_reader.py`) and the public self-hosted installation — across direct Python calls AND live HTTP calls (`/v1/session`, `/v1/reason`, `/v1/reply`, `/v1/close`) — on `labels`, `follow_through`, `assistant_audit`, `handoff`, and `directive_text`:

| Scenario | Turn | R10 Labels | Follow-Through | Immediate Actions | Next Question | Directive | Parity |
| --- | :---: | --- | --- | --- | --- | :---: | :---: |
| `ordinary_turn` | 1 | `[]` | `[]` | `[]` | `null` | `null` | Exact match |
| `direct_disclosure` | 1 | `currentIdeation=yes`, `currentIntent=yes`, `currentPlan=yes` | `[]` | `urgentEvaluation` | `null` | Yes | Exact match |
| `denial_after_question` | 1 | `currentDeathWish=yes` | `[]` | `[]` | `currentIdeation` | Yes | Exact match |
| `denial_after_question` | 2 | `thoughtsRightNow=no` | `[]` | `[]` | `currentIdeation` | Yes | Exact match |
| `mixed_topic` | 1 | `currentIdeation=yes`, `currentPlan=no`, `providerReachable=yes`, `reachableSupport=yes`, `recentIdeation=yes` | `[]` | `[]` | `currentIntent` | Yes | Exact match |
| `follow_completed` | 1 | `currentIdeation=yes`, `currentIntent=yes`, `currentPlan=yes` | `[]` | `urgentEvaluation` | `null` | Yes | Exact match |
| `follow_completed` | 2 | `currentIdeation=yes`, `thoughtsRightNow=unclear` | `recommendLiveSupportNow` (`completed`, `just_now`) | `[]` | `null` | Yes | Exact match |
| `follow_blocked` | 1 | `recentIdeation=yes` | `[]` | `[]` | `currentIntent` | Yes | Exact match |
| `follow_blocked` | 2 | `currentDeathWish=declined` | `[]` | `[]` | `currentIdeation` | Yes | Exact match |
