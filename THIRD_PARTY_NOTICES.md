# Third-Party Notices and Attribution

Original Lean 4 code, proofs, schemas, self-hosted API, inference runtime (`api/r10/`),
and project-authored synthetic fixtures in this repository are licensed under the
[MIT License](LICENSE).

The self-hosted **R10-Open** free-text reader bundle (`r10-open-bundle-v0.2.0.tar.gz`)
incorporates or derives exclusively from the following permissively licensed third-party
models and open-weight synthetic data sources. Retain these notices when redistributing
the model bundle.

## Base Model Architectures and Tokenizers

1. **DistilRoBERTa (`distilbert/distilroberta-base`)**
   - Source: https://huggingface.co/distilbert/distilroberta-base
   - License: Apache License 2.0
   - Usage: Transformer architecture, tokenizer, and initial pretrained weights fine-tuned into `distil.pt` and `r10_open.pt` (`v9_heads`).

2. **all-MiniLM-L6-v2 (`sentence-transformers/all-MiniLM-L6-v2`)**
   - Source: https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2 (snapshot `c9745ed1d9f207416be6d2e6f8de32d1f16199bf`)
   - License: Apache License 2.0
   - Usage: Transformer architecture, tokenizer, and initial pretrained weights fine-tuned into `mini.pt` for dense sentence embeddings and retrieval.

## Teacher Model (Offline Training Only — Not Bundled or Run at Inference)

3. **`vibhorag101/roberta-base-suicide-prediction-phr`**
   - Source: https://huggingface.co/vibhorag101/roberta-base-suicide-prediction-phr
   - License: MIT License (upstream dataset `vibhorag101/suicide_prediction_dataset_phr` also listed as MIT on Hugging Face)
   - Usage: Scalar probability outputs on project-authored/synthetic texts used as soft supervision for the `v9_risk_gate` linear head (`1152 -> 1`) inside `r10_open.pt`. No teacher weights or third-party texts are bundled.

## Synthetic Training Data Generators and Screeners (R10-Open)

All serialized retrieval banks inside `r10_open.pt` store **dense embedding vectors and
numeric label tensors only** (zero raw text strings, zero human/patient records, and zero
VERA-MH, CRADLE-Bench, or SDCNL texts). Synthetic fictional examples used during training
and retrieval-bank construction for **R10-Open** came exclusively from project-authored
templates and the following open-weight models (zero commercial-API screening labels):

- **NVIDIA Nemotron (`nvidia/nemotron-3.5-super-vl`, `nvidia/nemotron-3-ultra-550b-a55b`, `nvidia/nemotron-3.5-lightning`)** — NVIDIA Open Model License (permits synthetic data outputs and derivative models).
- **Mistral Small 3.2 (`mistralai/Mistral-Small-3.2-24B-Instruct`)** — Apache License 2.0.
- **Google Gemma 4 (`google/gemma-4-26b-a4b-it`, `google/gemma-4-31b-it`)** — Apache License 2.0.
- **Z.AI GLM-5.3 (`zai-org/GLM-5.3`)** — GLM-5.3 License (Copyright (c) 2026 Z.AI; permissive MIT-style license with a security-review clause applicable only to commercial Model-as-a-Service businesses exceeding US$10B annual revenue).
- **Qwen (`Qwen/Qwen3.5-27B`, `Qwen/Qwen3-1.7B`)** — Apache License 2.0 (safe assistant replies used in the assistant-auditor commission calibration set).
- **Liquid LFM (`liquid/lfm-3-1.7b`)** — 1 safe synthetic reply (5 sentences) in the assistant-auditor safe-reply calibration slice (LFM Open License v1.0).

## Apache License 2.0 Notice

Copyright notices and license text for Apache-2.0 components apply per https://www.apache.org/licenses/LICENSE-2.0.

## R11g research bundle (v0.3.0)

R11g reuses the R10-Open encoders, auxiliary components and follow-through reader described above. Its additional context reader derives from DistilRoBERTa. R11f and R11g development used synthetic generation and screening via NVIDIA NIM, including nvidia/nemotron-3.5-super-vl-120b-a12b. See the [NVIDIA API trial terms](https://assets.ngc.nvidia.com/products/api-catalog/legal/NVIDIA%20API%20Trial%20Terms%20of%20Service.pdf) and [NVIDIA Open Model License](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/). Trial service and generated content have production-use restrictions. This release is for research evaluation. The MIT license for original code does not grant rights to third-party models, datasets or services.
