# Codex Connector Shortcuts

These five Shortcuts connect Siri dictation, the on-device Foundation Model, and speech to the Codex Connector App Intents. Shortcuts handles dictation, prompt compilation, orchestration, and speech. The signed app and its App Intents extension handle transport, protocol, and typed Codex actions.

| Shortcut | Role | Source manifest |
|---|---|---|
| Select Codex Thread | Resolves a name or keyword to one Codex Thread entity. The other four shortcuts call it. | `Shortcuts/source/select-codex-thread.shortcut.json` |
| Talk to Codex | Dictates a task, compiles the prompt on device, sends it, and speaks the delivery result. | `Shortcuts/source/talk-to-codex.shortcut.json` |
| Codex Status | Reads thread state and response text, summarizes them on device, and speaks the update. | `Shortcuts/source/codex-status.shortcut.json` |
| Steer Codex | Reads the Active Turn ID, dictates instructions, steers the turn, and speaks the acknowledgment. | `Shortcuts/source/steer-codex.shortcut.json` |
| Interrupt Codex | Reads the Active Turn ID, interrupts the turn, and speaks the acknowledgment. | `Shortcuts/source/interrupt-codex.shortcut.json` |

## Before you build

- Build the shortcuts in the Shortcuts app on an Apple Intelligence device. The JSON files under `Shortcuts/source/` are human-readable source manifests that describe the intended action graphs. The Shortcuts app produces the binary `.shortcut` files (`exportFileName` in each manifest) when you export on device; this repository cannot generate those binary exports.
- Apple Intelligence must be on and the device must offer the `Use Model` action with the `On-Device` model. Configure `Use Model` inside each shortcut in the Shortcuts app. The model setting and the pasted prompt template live in the shortcut, not in this repository.
- Install the signed Codex Connector app and its App Intents extension on the device. Save the server URL and credential in the app. The shortcuts show the intent error when configuration, credentials, or server reachability are missing.
- Keep the five shortcut names exact. `Run Shortcut` calls `Select Codex Thread` by name.
- Build `Select Codex Thread` first, then the four shortcuts that call it.
- Keep the shortcuts audio-only. Approval decisions and detailed reviews stay in Codex.
- For CarPlay, add Siri phrases for `Talk to Codex` and `Codex Status` and invoke them from the CarPlay voice button. See `Docs/carplay.md` for setup, safety rules, and the CarPlay checklist.
- No one has built or run these graphs on a device yet. Treat the steps as build instructions and validate each shortcut in Shortcuts against your iOS build, signed app, and Codex App Server version.

## Codex Connector actions in Shortcuts

Search for these titles in the Shortcuts action library. Parameter names below match the `@Parameter` titles in `Sources/Intents/CodexIntents.swift`.

| Action | Swift type | Parameters | Output |
|---|---|---|---|
| List Codex Threads | `ListCodexThreadsIntent` | `Project Filter` (optional) | List of Codex Thread entities |
| Start Codex Thread | `StartCodexThreadIntent` | `Working Directory`, `Model` (optional) | Codex Thread entity |
| Send Codex Prompt | `SendCodexPromptIntent` | `Thread`, `Prompt` | Codex Turn Submission entity |
| Get Codex Status | `GetCodexStatusIntent` | `Thread` | Codex Status entity |
| Get Codex Response | `GetCodexResponseIntent` | `Thread`, `Turn ID` (optional) | Response text (String) |
| Steer Codex Turn | `SteerCodexTurnIntent` | `Thread`, `Active Turn ID`, `Instructions` | Acknowledgment text (String) |
| Interrupt Codex Turn | `InterruptCodexTurnIntent` | `Thread`, `Active Turn ID` | Acknowledgment text (String) |
| Execute Codex RPC | `ExecuteCodexRPCIntent` | `Method`, `JSON Parameters` | JSON response text (String) |

`Start Codex Thread` and `Execute Codex RPC` stay outside these five graphs. Use `Start Codex Thread` with `Working Directory` and optional `Model` to create a thread before selecting it. `Execute Codex RPC` accepts an allowlisted read-only `Method` and a `JSON Parameters` string that parses as a JSON object.

### Entity properties

`CodexThreadEntity` comes from `Select Codex Thread`, `List Codex Threads`, or `Start Codex Thread`:

| Property | Meaning |
|---|---|
| `Thread ID` | Thread identifier on the configured server |
| `Name` | Display name |
| `Working Directory` | Repository or project path |
| `Preview` | Recent thread preview text |

An entity's identity includes the configured server URL. A thread from another server fails with a server mismatch error.

`CodexTurnSubmissionEntity` comes from `Send Codex Prompt`:

| Property | Meaning |
|---|---|
| `Thread ID` | Target thread |
| `Turn ID` | New turn ID when the server confirms one; empty otherwise |
| `Delivery Status` | `acknowledged`, `ambiguous`, `rejected`, or `failed` |
| `Message` | Server or client explanation |
| `Reconciled` | `true` when reconciliation confirmed a previously ambiguous delivery |

| `Delivery Status` | Meaning | Shortcut response |
|---|---|---|
| `acknowledged` | The server confirmed a new turn | Speak `Task submitted.` |
| `ambiguous` | The request may have reached the server; the outcome needs reconciliation | Speak `Delivery uncertain. Check status before retrying.` Add no automatic resubmit. |
| `rejected` | The server returned a definitive error | Speak the error from `Message` |
| `failed` | The intent stopped before the server accepted a turn, such as missing configuration, empty prompt, active turn, waiting for approval, or a pre-send transport failure | Speak the error from `Message` |

`CodexStatusEntity` comes from `Get Codex Status`:

| Property | Meaning |
|---|---|
| `Thread ID` | Thread identifier |
| `Thread Name` | Thread display name |
| `State` | `idle`, `active`, `waitingOnApproval`, `waitingOnUserInput`, or `systemError` |
| `Active Turn ID` | ID of the turn in progress; empty when no turn is active |
| `Latest Turn ID` | ID of the most recent turn |
| `Latest Turn Status` | `inProgress`, `completed`, `interrupted`, `failed`, or a server-provided value |
| `Waiting On Approval` | Boolean; the thread has a pending approval |
| `Waiting On User Input` | Boolean; the thread has a pending user-input request |
| `Error Message` | Turn error text when the server reports one |
| `Pending Operation State` | Reconciliation result for a stored pending send: `acknowledged`, `ambiguous`, `rejected`, `failed`, or empty |
| `Pending Operation Turn ID` | Turn ID from reconciliation when one exists |
| `Pending Operation Message` | Message from reconciliation |

`Get Codex Status` reconciles any stored pending operation before it reads thread state. The shortcut leaves approvals unanswered. When `Waiting On Approval` is true, the spoken update tells the user to review the approval in Codex.

## Build steps common to all shortcuts

1. Open Shortcuts and create a new shortcut. Set its name to the exact name in the table above.
2. Add each action from the manifest in order. The manifest's `actionType` gives the Shortcuts action name for `kind: builtin` steps and the Swift intent type for `kind: appIntent` steps. The `title` field gives the name to search for in the action library.
3. Fill App Intent parameters by their exact titles: `Thread`, `Prompt`, `Turn ID`, `Active Turn ID`, `Instructions`, `Working Directory`, `Model`, `Project Filter`, `Method`, `JSON Parameters`. Insert outputs from earlier steps as variables.
4. For a `Use Model` step, add the action, choose the `On-Device` model, tap the prompt field, paste the complete text of the referenced file in `Prompts/`, then insert variables where the manifest prompt shows `{{...}}` references. Leave `Follow Up` off.
5. Turn on `Wait Until Finished` on `Speak Text` steps so the shortcut does not end before speech plays.
6. Build branches as nested `If` blocks. Each `If` block in Shortcuts takes one condition, so nest the next check inside `Otherwise`. `Select Codex Thread` and the delivery branch use this pattern.
7. Save. Shortcuts saves the shortcut automatically.

### Thread resolution options

`Talk to Codex`, `Codex Status`, `Steer Codex`, and `Interrupt Codex` resolve their thread in one of two ways:

- Run `Select Codex Thread` with the `Run Shortcut` action. It returns a `Codex Thread` entity and feeds the `Thread` parameter. The source manifests use this default. With no input, `Select Codex Thread` starts `Dictate Text` for a thread name.
- Pin a thread at edit time. Skip the `Run Shortcut` step and set the `Thread` parameter of each intent to a `Codex Thread` entity picked in the editor.

To pass a thread name into `Talk to Codex` from another shortcut or Siri, set the `Input` field of its `Run Shortcut` step to `Shortcut Input`. `Select Codex Thread` uses nonempty input as the query and skips its own dictation.

## 1. Select Codex Thread

Manifest: `Shortcuts/source/select-codex-thread.shortcut.json`

1. Create a new shortcut named `Select Codex Thread`. Add an optional `Text` input named `Shortcut Input` in the shortcut details.
2. Add an `If` block: `If Shortcut Input has any value`, set variable `query` to `Shortcut Input`. In `Otherwise`, add `Dictate Text` and set variable `query` to `Dictated Text`. The shortcut asks for a thread name only when the caller passes no input.
3. Add `List Codex Threads`. Leave `Project Filter` blank to list every thread on the configured server, or enter a filter to narrow the list.
4. Add `Filter List` on the `List Codex Threads` result. Keep items where `Name` contains `query`. Add the same check for `Preview` and `Working Directory`, plus `Thread ID` equals `query`. Set the filter to match any condition. If your Shortcuts version offers one condition, keep `Name` contains `query` and accept name filtering.
5. Add an `If` block that compares the item count of the filtered list with 0. Use `Count` on the filtered list, then `If` the count equals 0. In that branch, speak `No Codex thread matches [query].` and add `Stop This Shortcut`.
6. In `Otherwise`, compare the count with 1. When the count equals 1, add `Get Item from List` (`First Item`) on the filtered list and set variable `selectedThread` to that item. In `Otherwise`, add `Choose from List` on the filtered list with `Select Multiple` off and prompt `Select a Codex thread`, then set variable `selectedThread` to `Chosen Item`. When several threads match, the shortcut asks the user to pick one.
7. Add `Stop and Output` with `selectedThread`.

`Select Codex Thread` returns one `Codex Thread` entity. The other four shortcuts use it as their `Thread` parameter.

## 2. Talk to Codex

Manifest: `Shortcuts/source/talk-to-codex.shortcut.json`
Prompt template: `Prompts/compiler.md`, version 1

1. Create a new shortcut named `Talk to Codex`.
2. Add `Dictate Text`. Keep the default language and stop behavior. The result is `Raw Transcript`.
3. Add `Run Shortcut` with `Select Codex Thread` and no input. Its output is `Thread`. See "Thread resolution options" to pin a thread instead.
4. Add `Use Model`. Choose the `On-Device` model. Paste the full text of `Prompts/compiler.md` into the prompt field. Add a blank line, then the label `Raw transcript:`, then the `Raw Transcript` variable from step 2. The output is `Compiled Prompt`.
5. Append the raw transcript when the compiled prompt is complex. Treat a prompt as complex when it runs past 280 characters or spans more than one line.
   - Add `Count` on `Compiled Prompt` with `Characters`. Add an `If` block: when the count is greater than 280, set variable `promptToSend` to `Compiled Prompt`, two line breaks, the label `Original transcript:`, a line break, and the `Raw Transcript` variable.
   - In `Otherwise`, add `Count` on `Compiled Prompt` with `Lines`. Add an `If` block: when the count is greater than 1, set variable `promptToSend` to the same combined text.
   - In the final `Otherwise`, set variable `promptToSend` to `Compiled Prompt`.

   The rule sends short single-line prompts as compiled and keeps the original transcript beside longer or structured prompts, matching the final line of `Prompts/compiler.md`.
6. Add `Send Codex Prompt`. Set `Thread` to the `Run Shortcut` output and `Prompt` to `promptToSend`. The output is `Submission`.
7. Branch on `Submission.Delivery Status` with nested `If` blocks:
   - `is acknowledged`: `Speak Text` `Task submitted.`
   - `is ambiguous`: `Speak Text` `Delivery uncertain. Check status before retrying.`
   - `is rejected`: `Speak Text` `Codex rejected the prompt. [Submission.Message]`
   - `is failed`: `Speak Text` `Prompt not sent. [Submission.Message]`
   - `Otherwise`: `Speak Text` `Delivery status unknown. Check status before retrying.`
8. Turn on `Wait Until Finished` on each `Speak Text` action.

Add no resubmit step in any branch. On ambiguous or failed delivery, the user runs `Codex Status` to reconcile the pending operation and confirms before sending again. When an intent throws, such as missing configuration or an unreachable server, Shortcuts stops and shows the intent error.

## 3. Codex Status

Manifest: `Shortcuts/source/codex-status.shortcut.json`
Prompt template: `Prompts/summarizer.md`, version 1

1. Create a new shortcut named `Codex Status`.
2. Add `Run Shortcut` with `Select Codex Thread` and no input. Its output is `Thread`. See "Thread resolution options" to pin a thread instead.
3. Add `Get Codex Status` with `Thread` set to the thread entity. The output is `Status`.
4. Add `Get Codex Response` with `Thread` set to the thread entity and `Turn ID` left blank. A blank `Turn ID` reads the latest turn. The output is `Response Text`. To read a specific turn, set `Turn ID` to an ID the thread contains, such as `Status.Latest Turn ID`; an unknown ID throws a turn-not-found error.
5. Add `Use Model`. Choose the `On-Device` model. Paste the full text of `Prompts/summarizer.md` into the prompt field, then add the status and response below it:

   ```text
   Status:
   Thread: [Status.Thread Name]
   State: [Status.State]
   Latest Turn Status: [Status.Latest Turn Status]
   Waiting On Approval: [Status.Waiting On Approval]
   Waiting On User Input: [Status.Waiting On User Input]
   Error Message: [Status.Error Message]
   Pending Operation State: [Status.Pending Operation State]
   Pending Operation Message: [Status.Pending Operation Message]

   Response:
   [Response Text]
   ```

   Replace each bracketed name with the matching variable from steps 3 and 4. The output is `Summary`.
6. Add `Speak Text` with `Summary` and turn on `Wait Until Finished`.

The summary leads with task state, reports blockers and decisions that need the user, marks unknown results, and claims success only when the response text supports it. On ambiguous pending operations, it tells the user to check status before retrying.

## 4. Steer Codex

Manifest: `Shortcuts/source/steer-codex.shortcut.json`

1. Create a new shortcut named `Steer Codex`.
2. Add `Run Shortcut` with `Select Codex Thread` and no input. Its output is `Thread`. See "Thread resolution options" to pin a thread instead.
3. Add `Get Codex Status` with `Thread` set to the thread entity. The output is `Status`.
4. Add an `If` block: `If Status.Active Turn ID has any value`.
   - In the `If` branch, add `Dictate Text` for the steering instructions. The output is `Instructions`.
   - Add `Steer Codex Turn`. Set `Thread` to the thread entity, `Active Turn ID` to `Status.Active Turn ID`, and `Instructions` to the dictated text. The output is `Acknowledgment`. The action returns `Steering instructions delivered.` when the server accepts the request.
   - Add `Speak Text` with `Acknowledgment` and turn on `Wait Until Finished`.
   - In `Otherwise`, add `Speak Text` with `Codex has no active turn to steer.` and turn on `Wait Until Finished`. Add `Stop This Shortcut`.
5. Save.

The shortcut checks for an active turn before it asks for instructions. The server validates `Active Turn ID`. If the turn ends or changes before the steer arrives, the request fails and Shortcuts shows the error. Run `Steer Codex` again to read the current ID. Empty dictation makes `Steer Codex Turn` throw a steering-instructions-empty error.

## 5. Interrupt Codex

Manifest: `Shortcuts/source/interrupt-codex.shortcut.json`

1. Create a new shortcut named `Interrupt Codex`.
2. Add `Run Shortcut` with `Select Codex Thread` and no input. Its output is `Thread`. See "Thread resolution options" to pin a thread instead.
3. Add `Get Codex Status` with `Thread` set to the thread entity. The output is `Status`.
4. Add an `If` block: `If Status.Active Turn ID has any value`.
   - In the `If` branch, add `Interrupt Codex Turn`. Set `Thread` to the thread entity and `Active Turn ID` to `Status.Active Turn ID`. The output is `Acknowledgment`. The action returns `Interrupt requested.` when the server accepts the request.
   - Add `Speak Text` with `Acknowledgment` and turn on `Wait Until Finished`.
   - In `Otherwise`, add `Speak Text` with `Codex has no active turn to interrupt.` and turn on `Wait Until Finished`. Add `Stop This Shortcut`.
5. Save.

`Interrupt Codex Turn` returns the server acknowledgment of the request. It does not confirm that the turn stopped. Run `Codex Status` to read the updated turn status.

## Export and versioning

1. In Shortcuts, open the shortcut, tap the share button, then choose `Export File`. Save the file under the `exportFileName` from the manifest, such as `Talk to Codex.shortcut`. On macOS, the Shortcuts menu has `File > Export`. Shortcuts writes this binary file on device; a script cannot produce it from the source manifests.
2. Commit each exported `.shortcut` file under `Shortcuts/` with the app code and prompt versions it calls.
3. `Prompts/VERSION` lists the current template versions: compiler 1 and summarizer 1. `Prompts/CHANGELOG.md` records changes.
4. `Use Model` embeds a copy of the template text inside the shortcut. After you edit `Prompts/compiler.md` or `Prompts/summarizer.md`, bump its version in `Prompts/VERSION`, add a changelog entry, paste the new text into each affected shortcut on device, and export again.

## Source manifest format

Every manifest uses the same schema. The `schema` block repeats the field definitions in each file.

- `shortcut`: name, export file name, summary, inputs, output, prompt templates, and the ordered `actions` list.
- `kind: builtin`: `actionType` is the Shortcuts action name.
- `kind: appIntent`: `actionType` is the Swift App Intent type name in `Sources/Intents/CodexIntents.swift` and `title` is the name to search for in Shortcuts. The intents declare no explicit static identifiers.
- `kind: branch`: `conditions`, `then`, and `else` describe an `If` block; `on`, `cases`, and `default` describe a chain of `If` blocks that compares one value.
- `kind: variable`: `Set Variable` with `Name` and `Value` parameters. Reference the value as `{{Name}}`.
- `{{name}}` reads a step output. `{{name.Property}}` reads an entity property. `{{input}}` reads `Shortcut Input`. `{{template:id}}` marks where to paste a prompt template during the on-device build; it is not a runtime variable.
- Empty string parameter values mean leave that field blank.
- `promptTemplates` links each `Use Model` step to its file in `Prompts/` and the version recorded in `Prompts/VERSION`.
