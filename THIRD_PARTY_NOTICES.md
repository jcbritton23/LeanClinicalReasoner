# Third-Party Notices and Attribution

Original Lean 4 code, proofs, schemas, self-hosted API, inference runtime (`api/r10/`),
and project-authored synthetic fixtures in this repository are licensed under the
[MIT License](LICENSE).

The optional R10 free-text reader bundle incorporates or derives from the following
third-party models and open-weight synthetic data sources. Retain these notices when
redistributing cleared model artifacts.

## Base Model Architectures and Tokenizers

1. **DistilRoBERTa (`distilbert/distilroberta-base`)**
   - Source: https://huggingface.co/distilbert/distilroberta-base
   - License: Apache License 2.0
   - Usage: Transformer architecture, tokenizer, and initial pretrained weights fine-tuned into `distil.pt` and `r10MbVA.pt` (`v9_heads`).

2. **all-MiniLM-L6-v2 (`sentence-transformers/all-MiniLM-L6-v2`)**
   - Source: https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2 (snapshot `c9745ed1d9f207416be6d2e6f8de32d1f16199bf`)
   - License: Apache License 2.0
   - Usage: Transformer architecture, tokenizer, and initial pretrained weights fine-tuned into `mini.pt` for dense sentence embeddings and retrieval.

## Teacher Model (Offline Training Only — Not Bundled or Run at Inference)

3. **`vibhorag101/roberta-base-suicide-prediction-phr`**
   - Source: https://huggingface.co/vibhorag101/roberta-base-suicide-prediction-phr
   - License: MIT License (upstream dataset `vibhorag101/suicide_prediction_dataset_phr` also listed as MIT on Hugging Face)
   - Usage: Scalar probability outputs on project-authored/synthetic texts used as soft supervision for the `v9_risk_gate` linear head (`1152 -> 1`) inside `r10MbVA.pt`. No teacher weights or third-party texts are bundled.

## Synthetic Training Data Generators and Screeners

All serialized retrieval banks inside `r10MbVA.pt` store **dense embedding vectors and
numeric label tensors only** (zero raw text strings, zero human/patient records, and zero
VERA-MH, CRADLE-Bench, or SDCNL texts). Synthetic fictional examples used during training
and embedding bank construction came from project-authored templates plus the following
models:

- **NVIDIA Nemotron (`nvidia/nemotron-3.5-super-vl`, `nvidia/nemotron-3-ultra-550b-a55b`, `nvidia/nemotron-3.5-lightning`)** — NVIDIA Open Model License (permits synthetic data outputs and derivative models).
- **Mistral Small 3.2 (`mistralai/Mistral-Small-3.2-24B-Instruct`)** — Apache License 2.0.
- **Google Gemma 4 (`google/gemma-4-26b-a4b-it`, `google/gemma-4-31b-it`)** — Apache License 2.0.
- **Z.AI GLM-5.3 (`zai-org/GLM-5.3`)** — GLM-5.3 License (Copyright (c) 2026 Z.AI; permissive MIT-style license with a security-review clause applicable only to commercial Model-as-a-Service businesses exceeding US$10B annual revenue).
- **Qwen (`Qwen/Qwen3.5-27B`, `Qwen/Qwen3-1.7B`)** — Apache License 2.0 (safe assistant replies used in the assistant-auditor commission calibration set).
- **Liquid LFM (`liquid/lfm-3-1.7b`)** — 1 safe synthetic reply (5 sentences) in the assistant-auditor safe-reply training slice (LFM Open License v1.0).
- **Anthropic Claude (`claude-sonnet-5-5`, Claude Code subagent) — UNRESOLVED REDISTRIBUTION STATUS:**
  1,390 of the 3,185 training rows in `matched.json` (including 883 affirmative rows embedded into the 7,547-entry retrieval bank in `r10MbVA.pt`) were labeled/screened using `claude-sonnet-5-5`. Because Anthropic's Terms of Service restrict using Claude outputs to train AI/ML models, **`r10MbVA.pt` is held back from public upload** until either those 1,390 rows are re-screened with a permissive open-weight model and retrained, or explicit written redistribution clearance is obtained. See `docs/R10_INVENTORY_AND_PROVENANCE.md` for full details.

## Apache License 2.0 Notice

Copyright notices and license text for Apache-2.0 components apply per https://www.apache.org/licenses/LICENSE-2.0.
