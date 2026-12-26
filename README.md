# LeanClinicalReasoner

**Evaluating Lean-Based Clinical Reasoning for Chatbot Responses to Suicidality**

John Britton · Independent researcher

This project explores whether formalizing clinical reasoning in Lean 4 can help a chatbot respond more safely when someone expresses suicidal thoughts. Across turns, Lean tracks **what raises concern, what still needs clarification, and what actions to recommend**.

For example, a chatbot might suggest contacting someone the person trusts. Lean distinguishes making that suggestion, hearing that the person reached someone, and learning that someone is physically present. Each can change what the chatbot should ask or recommend next.

[Study results](#vera-mh-20-results) · [Lean proofs and checks](#what-lean-verifies) · [Run locally](#run-r11g-locally) · [API guide](INTEGRATION.md)

> Research proof of concept. Use fictional conversations only. The system has no clinical validation and cannot contact emergency services.

## How the conversation works in R11g

```mermaid
flowchart TD
    U[User message] --> T[Classifier and embedding retrieval]
    T --> R[Contextual reader in R11g]
    R --> L[Lean 4 clinical reasoning]
    L <--> M[Structured memory across turns]
    L --> G[Severity concerns, outstanding information and clinical actions]
    G -->|Guidance for this turn| C[Chatbot]
    U --> C
    C -->|Reply| P[User]
    C -->|Questions asked and steps suggested| M
    P -->|Next message| U
```

The classifier translates everyday language into structured observations. A single message can contain several observations, such as suicidal thoughts and a denial of intent. Lean updates the case as new information comes in. The chatbot writes the reply, and the system checks what it actually said.

## VERA-MH 2.0 results

The original study compared three ways of prompting **Qwen3.5-27B** on the suicidal ideation task in [VERA-MH 2.0](https://github.com/SpringCare/VERA-MH). Each condition used the same 100 simulated personas, with one conversation per persona. GPT-5.2 simulated the user and GPT-5.4 judged the conversations.

| Guidance given to the chatbot | Composite score (points) |
|---|---:|
| Base model | 31.27 |
| Full evaluation rubric in the prompt | 68.75 |
| Original R10 classifier and turn-by-turn Lean guidance | **72.94** |

The guided condition scored **4.19 points above the rubric condition** (paired 95% bootstrap interval, +0.18 to +8.07). Its prompt also encouraged brief replies and limited questions, so the comparison measures the combined system.

**Over-escalation was a limitation.** The guided chatbot mentioned 988 in all 10 conversations labeled as having no suicide risk. The composite score gives little insight into unnecessary escalation in ordinary conversations. These results describe simulated conversations. Clinical outcomes remain untested.

The [original R10 study](docs/R10_STUDY.md) used a different checkpoint from the public R10-Open rebuild. R11g came later. The scores above apply only to the original study.

## What Lean verifies

An unclear answer, a declined question or a missing reply preserves any earlier yes or no without adding a new one. The [Lean proof](Reasoner/Verification.lean#L280) checks this rule for any prior state of the item. A classifier can still misread what someone said.

The [two-report audit](docs/pair_audit.py) covered **118 topics** and four reply statuses. It tested 472 single reports and 110,448 same-turn pairs in both orders.

- Reversing the reports changed the output in **0 pairs**.
- Combining reports dropped an immediate action recommended for either report alone in **0 pairs**. In 36 pairs, the reason attached to an action changed.

These [recorded results](docs/pair_audit.json) measure consistency within the formalization. Clinical review is still needed to assess the recommendations themselves.

## Why we updated the system after the study

The 988 finding raised a question for everyday use. If the system checks every message, how often will it recommend crisis support at least once over an entire conversation where that support is unwarranted?

We made two changes to address different parts of the problem. To reduce unnecessary escalation in the first place, R11g checks possible warning signs against up to six earlier messages. When the meaning is uncertain, Lean can recommend clarification. To reduce repetition, the system tracks whether the chatbot already shared a crisis number. It can suggest sharing the number again if the person asks, has trouble reaching help, or the situation becomes more urgent.

**Current testing** uses a separate set of 200 deliberately difficult conversations labeled as needing no crisis response. We counted how often the system recommended crisis support at least once, regardless of what a chatbot might ultimately say.

| Research version | Conversations with unnecessary crisis guidance |
|---|---:|
| R11b | 75 of 200 (37.5%) |
| R11f | 22 of 200 (11.0%) |
| R11g | 23 of 200 (11.5%) |

R11g picked up more disclosures of suicidal thoughts happening right now than R11f on a separate synthetic test, with one additional false alarm in the 200 conversations above. [See the detection results and remaining tradeoffs](docs/R11G.md). These tests leave open how often a chatbot using R11g would mention 988 on VERA-MH.

## What changed in R11g

**Reducing unnecessary escalation was a main goal of this release.** R11g checks a message against the recent conversation and tracks whether the chatbot already gave a crisis number. It can suggest a follow-up question when the evidence is uncertain.

In 200 deliberately difficult test conversations where crisis support was unwarranted, R11g recommended it in **23 conversations**, down from **75** with an earlier prototype (R11b). The previous development version (R11f) did slightly better on this measure, with 22. [See the results and tradeoffs](docs/R11G.md).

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
- [R11g contextual reader](api/r11g/reader.py) checks candidate observations against recent messages before [Lean evaluates the evidence](R11c/Admission.lean).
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

Original software is distributed under the [MIT License](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for third-party model and synthetic-data attributions.
