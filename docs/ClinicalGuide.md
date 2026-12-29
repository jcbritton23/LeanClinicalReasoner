# How Lean follows a conversation

[Browse the 118 topics](Topics.md) · [Study results](../README.md#vera-mh-20-results) · [Run the project](../README.md#run-r11g-locally)

“I called my sister” and “My sister is here with me” answer different questions. If the chatbot suggested having someone nearby, the first reply tells us the person reached out. The second tells us someone is there. That difference matters when deciding what to ask next.

The classifier reads the conversation and labels what it thinks happened. Lean keeps track of those reports, the questions the chatbot asked and the steps it suggested. The examples below assume the labels are accurate. This is a research prototype for fictional conversations.

## Three things Lean works out

- **What raises concern?** Someone can describe suicidal thoughts and deny intending to act. Lean keeps both pieces of information.
- **What still needs clarification?** “I’ve been thinking about suicide lately” leaves open whether the person is thinking about it at this moment. Lean keeps a separate question for that, called `thoughtsRightNow`.
- **What should the chatbot do?** Several steps can apply together. Lean can recommend listening, asking a specific question and helping the person connect with support.

Lean also tracks what the chatbot has already said and what the person reports doing. That helps it decide when to follow up on an earlier suggestion.

[How Lean tracks reports](../Reasoner/Direct.lean) · [Concerns and questions](../Reasoner/Outputs.lean) · [Actions](../Reasoner/Care.lean)

## How a conversation changes the picture

“I sing in a choir” gives us a detail worth remembering. It tells us very little about how the person feels about going.

| What the person adds | What changes |
|---|---|
| “I missed rehearsal last week.” | One absence leaves the reason open. |
| “I used to go every week. Now I avoid everyone, even at choir.” | The change from their usual routine supports recording social withdrawal. |
| “I still talk to a friend from choir. I can call her tonight.” | That friend may be a source of support even while the person is withdrawing. |

The [memory code](../Reasoner/Memory.lean) can keep a short name for an activity, an earlier description and a later one. The language model reading the message still has to connect “I haven’t gone” to the right activity. A missed connection can change the recommendation.

## Where the clinical ideas show up

These are selected ideas the project adapted for a chatbot. The exact rules and point values are project decisions.

| Source | How the project uses it |
|---|---|
| [NIMH suicide safety assessment](https://www.nimh.nih.gov/research/research-conducted-at-nimh/asq-toolkit-materials/adult-outpatient/adult-outpatient-brief-suicide-safety-assessment-guide) | [Separate questions](../Reasoner/Outputs.lean) cover recent thoughts, thoughts right now, a plan, access and past attempts. |
| [SAFE-T](https://library.samhsa.gov/sites/default/files/safet-flyer-pep24-01-036.pdf) | Lean records [risk and protective factors](../Reasoner/Outputs.lean) together. A trusted friend can help shape a safety plan while the original concern stays on record. |
| [Integrated Motivational–Volitional model (IMV)](https://pmc.ncbi.nlm.nih.gov/articles/PMC6053985/) | Feeling trapped is one part of the picture. When someone reports suicidal thoughts, Lean also [checks factors related to acting on them](../Reasoner/Outputs.lean#L21-L26), including access and a past attempt. |
| [Collaborative Assessment and Management of Suicidality (CAMS)](https://www.frontiersin.org/journals/psychiatry/articles/10.3389/fpsyt.2024.1354430/full) | If safety questions remain unanswered across two or more distinct turns, Lean can suggest [one check-in about what makes it hard to answer](../Reasoner/Care.lean#L301-L314). That gives the chatbot a way to address the conversation itself. |

## When does a recommendation change?

A **method** means the person has considered how. A **plan** means they report a plan. **Intent** concerns whether they intend to act. Here is what changes in a new conversation with only the information shown.

| What Lean receives | What the rules add |
|---|---|
| A method alone | Ask about a plan and intent if those questions are open. |
| A plan alone | Ask about access, intent and whether the thoughts are present right now. |
| Both a plan and a method, with intent unanswered | The combination also triggers urgent evaluation and a recommendation to have someone physically present. |
| Both, with a denial of intent on the same turn | The denial blocks that particular route to urgent evaluation. Other urgent information can still trigger it. |

These are selected effects. The [question rules](../Reasoner/Outputs.lean#L235-L248) and [action rules](../Reasoner/Care.lean#L109-L136) run separately. A recommendation can become due while questions are still open.

### How much weight does a warning sign carry?

One [rule for asking about suicide](../Reasoner/Outputs.lean#L126-L180) gives two points to each confirmed current factor it counts and one extra point for a change. It requires at least seven points and at least one change. For example, financial strain (2), relationship conflict (2) and recent withdrawal (3) reach seven. Repeating the same report adds no points.

Seven is a threshold for asking a question. It says nothing about the probability of an attempt. A direct disclosure can prompt a question on its own. Protective factors help identify resources the person can use and do not subtract points from this total.

## What happens when an answer is unclear?

Suppose the person first says yes and later answers “I don’t know.” Lean preserves the earlier answer and records the uncertainty. A refusal or a missing answer also leaves the question unsettled. A later explicit denial can create a conflict worth clarifying. The classifier’s uncertainty about what it heard is a [separate decision about which reports to accept](../R11c/Admission.lean).

## What did we check?

The [Lean proofs](../Reasoner/Verification.lean) cover rules across conversations of any length. For example, recording the chatbot’s recommendations alone preserves the person’s reported evidence. For decisions produced by the care rules, each supporting report cited by the rule must match a trigger and a recorded yes on that turn. Other conditions can also affect the decision.

The [two-report test](pair_audit.json) asked whether combining reports could accidentally erase an immediate action. It tested **110,448 pairs** across 118 topics, with both reports given on the same turn. **No pair lost an immediate action** that either report produced alone. In 36 pairs the reason attached to an action changed. Reversing the order changed the output in zero pairs.

Those checks tell us how faithfully the software follows its rules. Deciding whether the rules lead to appropriate care requires clinical evaluation. The [study results and follow-up work](../README.md#why-we-updated-the-system-after-the-study) describe one practical problem the checks leave open, recommending crisis support too often.
