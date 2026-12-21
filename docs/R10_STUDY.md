# R10 study version and annotation sources

The VERA-MH guided condition used the frozen R10 reader to translate conversation text into structured observations for Lean. The reader combined DistilRoBERTa, MiniLM retrieval over 7,547 entries and additional classifiers. The evaluated checkpoint was `r10MbVA.pt` (SHA-256 `a29ef50e18beaa47915ff8c8af4f2dbdef6c210f18fed535a96ec71b0375d62e`).

## Who wrote and screened the examples?

One matched synthetic dataset contained 3,185 training examples written by Mistral Small (1,617), Gemma (961) and Nemotron (607). A separate model reviewed each example and supplied topic and status labels. The table counts rows by recorded screener in the matched archive before run-specific filtering.

| Split | Claude Sonnet 5.5 | GLM-5.3 | Nemotron 3.5 Super VL | Total |
|---|---:|---:|---:|---:|
| Training | 1,390 | 1,795 | 0 | 3,185 |
| Development | 148 | 262 | 0 | 410 |
| Test | 623 | 218 | 4 | 845 |

These counts describe one dataset. Training filters and retrieval selection determine which examples contribute to a particular model or index. Shared screening models may introduce similar labeling errors across splits. The matched test measures agreement with those labels. VERA-MH used a separate conversation-level evaluation.

## What readers can reproduce

The public structured API runs Lean on supplied observations. Readers can run the [two-report audit](pair_audit.py) and compare its [recorded results](pair_audit.json). The evaluated reader bundle, including its weights and retrieval bank, remains private while we review redistribution permissions for the screening outputs. This is a project release decision. Reproducing the full study also requires the original conversation runner, benchmark setup and model access.

A local packaging check compared six fictional scenarios over nine turns with the research checkout using the post-study prompt wording. The Python comparison covered labels, follow-through, assistant audit, Lean handoff and guidance. The HTTP test compared handoff and guidance and checked that the service acknowledged delivered replies. These checks assessed packaging fidelity. The study scores apply to the frozen study system. Any retrained reader requires its own evaluation.
