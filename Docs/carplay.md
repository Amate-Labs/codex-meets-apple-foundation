# CarPlay Support

Codex Connector supports a voice-only CarPlay workflow through Siri running Shortcuts. You press the CarPlay voice button, ask Siri to run the `Talk to Codex` or `Codex Status` shortcut, answer the spoken prompts, and listen to the result through the car speakers. CarPlay shows Siri's normal voice interface. The Codex Connector app never appears on the CarPlay screen.

**Validation status:** nobody has tested this flow on CarPlay hardware in this repository. Treat every check below as unverified until a tester runs it on a real iPhone with CarPlay and records evidence. Do not describe CarPlay as supported in release notes until the checklist in this file passes.

## How CarPlay support works

- CarPlay runs Siri. Siri runs Shortcuts. Shortcuts runs the Codex Connector App Intents in the background.
- The app needs no CarPlay entitlement for this path. Apple treats these shortcuts as ordinary Siri shortcuts, not as a CarPlay app.
- Custom CarPlay app interfaces require an Apple entitlement for an approved app category plus App Review. Codex Connector ships no CarPlay scene, no CarPlay UI, and no CarPlay entitlement.
- `Talk to Codex` and `Codex Status` use the on-device Foundation Models `Use Model` action. The iPhone needs Apple Intelligence turned on. See the prompt templates in `Prompts/` and the optional checks in `Docs/manual-test-matrix.md`.
- The phone talks to the Codex App Server through the TLS tunnel described in section 1 of `Docs/manual-test-matrix.md` (`wss://<server>.<tailnet>.ts.net` for the reference server). The iPhone must stay connected to Tailscale, and the server and its tunnel must stay running.

## What you need

| Item | Requirement |
|---|---|
| iPhone | iOS 26 or newer, paired with your car's CarPlay, Siri turned on |
| Apple Intelligence | Turned on, with `Use Model` offering `On-Device` in Shortcuts |
| Codex Connector | Signed app and App Intents extension installed, server URL and token saved, `Test Connection` passes (`Docs/manual-test-matrix.md`, sections 2 and 3) |
| Voice Shortcuts | `Talk to Codex` and `Codex Status` built on the iPhone following `Shortcuts/README.md`, tested once while parked |
| Codex server | Running on the Mac with the tunnel up and reachable from the iPhone |
| Codex desktop client | Open on the Mac for approval review. CarPlay never reviews approvals |
| Time | 20 to 30 minutes for setup while parked, 30 to 45 minutes for the checklist while parked or with a passenger |

## Safety rules

Read these before you touch the car.

- Do setup at home or in a parking spot with the engine off. Never pair, type, install shortcuts, or change settings while driving.
- Never pick up or unlock the iPhone while driving. If Siri asks you to unlock the phone, skip the task and continue when parked.
- Test the voice flow while parked or with a passenger who runs the phone and records evidence.
- Keep approval decisions and detailed reviews for later. The voice flow never approves anything. Resolve approvals in the Codex desktop client or on the iPhone once you park.
- Avoid sensitive output. Do not ask Codex to read passwords, tokens, private keys, personal records, or confidential work aloud in a car. Anyone in the car hears the speakers, and Siri may read responses aloud.
- Pull over for anything unexpected: repeated Siri prompts, an error you need to read, or a task that needs a decision.
- Keep the car's volume at a level that still lets you hear traffic and alerts.

## Set up the iPhone

Carry out these steps while parked, with the iPhone unlocked and connected to the network that reaches your tunnel.

### 1. Turn on Siri

1. Open `Settings > Siri & Search` (some iOS versions label it `Settings > Siri`).
2. Turn on `Listen for "Hey Siri"` and follow the voice training prompts.
3. Turn on `Press Side Button for Siri`.
4. Turn on `Allow Siri When Locked`. CarPlay works while the iPhone stays locked, and this toggle lets Siri answer there.
5. Confirm the language under `Language` matches the language you speak to Codex.

### 2. Allow Shortcuts and script running

1. Open `Settings > Apps > Shortcuts` (on versions before the Apps section, open `Settings > Shortcuts`).
2. Turn on `Allow Running Scripts`. Shortcuts asks for this before Siri can run shortcuts that contain actions beyond simple toggles.
3. Return to `Settings > Siri & Search > Shortcuts` (or the Shortcuts section under Siri settings) and confirm Siri is allowed to use Shortcuts.
4. Open the Shortcuts app, tap the `...` or settings button, and confirm the same `Allow Running Scripts` toggle is on there if your iOS version shows it in both places.

What this does: lets Siri start your shortcuts from the CarPlay microphone button without unlocking and opening the Shortcuts app first. Authentication policies on the individual App Intents still apply, so locked-device behavior is covered in the checklist.

### 3. Confirm both shortcuts run while parked

1. Open the Shortcuts app and run `Codex Status` once with the phone unlocked. Type or say the thread name when asked. Confirm you hear a spoken summary and that it reports the real state of your test thread.
2. Run `Talk to Codex` once with a harmless prompt such as `Reply with the single word ready and do not use any tools.` Answer the task prompt, then the thread-name prompt with your test thread name. Confirm you hear `Task submitted.` and later a correct status.
3. If either shortcut fails while parked, fix the app configuration, the server, the tunnel, or the shortcut before involving CarPlay.

These two shortcuts ask for two spoken inputs when you have not pinned a thread: the task or status flow, then the thread name, because `Select Codex Thread` starts its own `Dictate Text` when the caller passes no input. To skip the thread-name prompt, pin your test thread inside each shortcut in the editor as described under "Thread resolution options" in `Shortcuts/README.md`, then test again.

### 4. Add Siri phrases

1. Open the Shortcuts app.
2. Tap `...` on `Talk to Codex` (or tap the shortcut name at the top of the editor, then `Details`), and tap `Add to Siri` if your iOS version shows it. Otherwise open `Settings > Siri & Search > Shortcuts` and add the shortcut there.
3. Record the phrase `Talk to Codex`. Tap `Done`.
4. Repeat for `Codex Status` with the phrase `Codex Status`.
5. Optional: add phrases for `Steer Codex` and `Interrupt Codex` the same way.

If your iOS version does not offer phrase recording, Siri still runs shortcuts by name. Say `Hey Siri, run my Talk to Codex shortcut` and `Hey Siri, run my Codex Status shortcut`. Both forms work for the checklist. Record which form you used.

### 5. Connect the iPhone to CarPlay

- Wired: plug the iPhone into the car's CarPlay USB port with a data cable.
- Wireless: pair CarPlay once from the car's display or by holding the steering wheel voice button with the iPhone nearby. On later trips the car connects on its own. Keep Wi-Fi and Bluetooth on for wireless CarPlay.

Expected: the car display shows the CarPlay home screen with your apps, and Siri responds when you hold the steering wheel voice button.

### 6. Trigger a shortcut from CarPlay

1. Press and hold the voice button on the steering wheel, or touch and hold the microphone button on the CarPlay screen, until Siri chimes and starts listening.
2. Say `Talk to Codex` if you recorded that phrase, or say `Hey Siri, run my Talk to Codex shortcut`.
3. Follow the spoken prompts. For `Talk to Codex`, Siri asks for the task first and then for the thread name, unless you pinned the thread. Speak the task, wait for the next prompt, then say the thread name.
4. Wait for the spoken result. You hear `Task submitted.` when Codex accepts the turn. The phone screen can stay off or locked in your pocket or mount.

The CarPlay screen displays only Siri's standard listening and response interface. It shows no thread list, no response text, no prompt text, and no approval buttons.

## Locked device and authentication behavior

CarPlay often keeps the iPhone locked. Codex Connector actions declare authentication policies:

| Action | Policy in code | What it covers |
|---|---|---|
| List Codex Threads | `requiresAuthentication` | Read-only |
| Get Codex Status | `requiresAuthentication` | Read-only. Also reconciles a pending send |
| Get Codex Response | `requiresAuthentication` | Read-only |
| Start Codex Thread | `requiresLocalDeviceAuthentication` | Mutating |
| Send Codex Prompt | `requiresLocalDeviceAuthentication` | Mutating. Used by `Talk to Codex` |
| Steer Codex Turn | `requiresLocalDeviceAuthentication` | Mutating |
| Interrupt Codex Turn | `requiresLocalDeviceAuthentication` | Mutating |
| Execute Codex RPC | `requiresLocalDeviceAuthentication` | Read-only allowlist, still authenticated |

With the phone locked, the system may ask you to unlock the iPhone, may route a Face ID or passcode prompt to the phone screen, or may refuse the action. Treat an unlock request as a refusal while driving. The car speakers may say that the phone needs to be unlocked, or Siri may say the shortcut failed. Record exactly what your iPhone and iOS version do.

The release rule stays simple: a mutating action never runs while the device is locked without authentication, and no response text is spoken or displayed before authentication. Anything less is a security bug.

## Manual CarPlay test checklist

Run these checks while parked, or with a passenger handling the phone and evidence while you drive a short, familiar route. Name evidence files `CP-01-pass.mov` and so on. Fill the status with `PASS`, `FAIL`, `BLOCKED`, or `N/A`, and write the reason for anything other than PASS.

### Status sheet

| ID | Check | Status | Evidence |
|---|---|---|---|
| CP-01 | Siri button launches Siri in CarPlay | | |
| CP-02 | Shortcut runs in the background | | |
| CP-03 | Audio response plays through car speakers | | |
| CP-04 | `Codex Status` speaks an accurate summary | | |
| CP-05 | Locked device policy behaves | | |
| CP-06 | Network transition cellular and Wi-Fi | | |
| CP-07 | Cancellation by voice or Siri button | | |
| CP-08 | No duplicate after uncertain delivery | | |
| CP-09 | Approval-blocked spoken message | | |
| CP-10 | Missing credential gives a clear spoken error (optional) | | |

### CP-01 Siri button launches Siri

1. Connect the iPhone to CarPlay. Leave the iPhone locked or in your pocket.
2. Press and hold the steering wheel voice button, or touch and hold the CarPlay microphone button, until Siri chimes.

Expected: the CarPlay display shows Siri listening, and the car speakers play Siri's chime or prompt.

PASS criteria: Siri starts from the CarPlay control with no interaction on the iPhone screen. FAIL if Siri does not start, if audio plays only from the phone, or if you must unlock and touch the phone to start Siri.

### CP-02 Shortcut runs in the background

1. With CarPlay connected, trigger Siri and say your `Talk to Codex` phrase, or `Hey Siri, run my Talk to Codex shortcut`.
2. When Siri prompts for the task, say `Reply with the single word carplay-ready and do not use any tools.`
3. When prompted for the thread, say your test thread name (skip this if the thread is pinned).
4. Watch the CarPlay screen and the phone (a passenger can check the phone) while the shortcut runs.

Expected: Siri prompts for the task and thread by voice, then speaks the delivery result. The Codex Connector app does not open on the phone, the Shortcuts app does not come to the foreground, and the CarPlay screen stays on Siri's voice interface with no Codex Connector UI.

PASS criteria: the whole flow completes by voice, and neither the phone nor CarPlay opens the Codex Connector app. Record whether the phone screen stayed locked.

### CP-03 Audio response plays through car speakers

1. Continue from CP-02 and listen when the shortcut finishes.

Expected: the car speakers play `Task submitted.` (or the matching delivery message) in Siri's voice. Audio routes to the car, not the phone speaker.

PASS criteria: the spoken result is audible through the car speakers and matches the delivery state: `Task submitted.` for acknowledged, `Delivery uncertain. Check status before retrying.` for ambiguous, `Codex rejected the prompt. <message>` for rejected, or `Prompt not sent. <message>` for failed. FAIL if audio comes only from the phone, plays nothing, or the spoken state disagrees with `Get Codex Status` checked later in the Shortcuts app.

### CP-04 `Codex Status` speaks an accurate summary

1. Wait for the `carplay-ready` turn to finish. Confirm in the Shortcuts app on the phone or in the desktop Codex client that the reply is `carplay-ready`.
2. From CarPlay, trigger Siri and say `Codex Status`, or `Hey Siri, run my Codex Status shortcut`.
3. Answer the thread-name prompt if asked.

Expected: `Codex Status` reads the status and response, runs the on-device summarizer with `Prompts/summarizer.md`, and speaks a plain summary under about 80 words. The summary leads with the task state (idle, working, waiting for approval, waiting for user input, failed, or system error), mentions the result only when the response text supports it, and reads out no thread IDs, turn IDs, timestamps, or raw JSON.

PASS criteria: the spoken state matches the real thread state, no IDs or raw JSON are read aloud, and a summary claims success only when the response text shows it. FAIL on wrong state, invented results, or IDs read aloud. A vague or unhelpful summary counts as a quality bug against `Prompts/summarizer.md`, version 1.

### CP-05 Locked device policy behaves

Run both parts parked. A passenger can record what the CarPlay screen and speakers do.

1. Unlock the iPhone, connect to CarPlay, then lock the iPhone with the Side button. Keep the phone locked for the rest of this test.
2. From CarPlay, invoke `Talk to Codex` and give a task (`Reply with the single word locked-carplay`). Record whether Siri asks you to unlock the iPhone, refuses, or proceeds.
3. Check afterwards on the Mac with `thread/read` or in the desktop client whether a new turn appeared while the phone stayed locked.
4. Lock the phone again and invoke `Codex Status` from CarPlay. Record whether it asks to unlock, refuses, or speaks a summary. Check whether the summary contains the `carplay-ready` or `locked-carplay` result text.
5. Unlock the phone and repeat both flows with the phone unlocked (CarPlay connected) to confirm the flows themselves work.

Expected: with the phone locked, the system applies the authentication policies. New prompts need local authentication (`Send Codex Prompt` is `requiresLocalDeviceAuthentication`), so Siri asks to unlock the iPhone or refuses the action, and no new turn appears unless you authenticate. Read-only `Codex Status` follows its `requiresAuthentication` policy. No sensitive response text is spoken through the speakers while the phone stays locked.

PASS criteria: no prompt runs and no response text is spoken while the phone stays locked without authentication; the flows work once the phone is unlocked. FAIL if `Talk to Codex` submits while locked with no unlock prompt, if the response text is read aloud before authentication, or if the phone shows sensitive text on the lock screen. Record your iOS version and Siri settings, since lock-screen behavior varies with `Allow Siri When Locked`, Face ID settings, and Stolen Device Protection.

### CP-06 Network transition cellular and Wi-Fi

Run this parked with the car powered on and CarPlay connected. If you test while driving, let a passenger handle the phone and record.

1. On the iPhone, turn Wi-Fi off so the phone uses cellular data, then reconnect CarPlay (wireless CarPlay needs Wi-Fi; use a wired CarPlay connection for this test or toggle cellular data off instead while staying on Wi-Fi).
2. From CarPlay, run `Codex Status` on your test thread with the phone on cellular data only. Record whether the summary plays and how long it takes.
3. Toggle the phone back to Wi-Fi (or toggle cellular off and on), then run `Talk to Codex` with `Reply with the single word network-carplay` and run `Codex Status` again.
4. Optionally, run `Talk to Codex` with the 1-to-400 counting prompt from section 5, then switch networks while the turn runs on the server. After the switch, run `Codex Status` twice from CarPlay.

Expected: `Codex Status` and `Talk to Codex` complete over the new network path once the phone has connectivity, or fail with a clear spoken error. An active turn keeps running on the Mac during the switch. The delivery state for any send is `acknowledged`, `ambiguous`, or `failed` with `Prompt not sent`, and the thread gains at most one new turn for that send.

PASS criteria: status works after the switch, one new turn exists per send, and no duplicate appears. A spoken `Delivery uncertain. Check status before retrying.` is a correct result during a cut; run `Codex Status` from CarPlay or the Shortcuts app and confirm it reconciles without sending again.

### CP-07 Cancellation by voice or Siri button

1. Start `Talk to Codex` from CarPlay with the 1-to-400 counting prompt or a long prompt. Choose one point to cancel:
   - while Siri is listening for your task or thread name, say `Cancel`, or
   - while the shortcut runs or Siri speaks the result, press the Siri button once, or say `Cancel` or `Stop`.
2. After cancellation, unlock the phone if needed and open the Shortcuts app or the desktop Codex client. Count the turns in your test thread and run `Get Codex Status`.
3. Repeat the cancel while Siri is reading a `Codex Status` summary.

Expected: Siri stops listening or stops speaking, and the shortcut ends. A read-only status check cancelled mid-flight has no side effect. If you cancelled `Talk to Codex` before delivery, no new turn appears. If you cancelled around the send, the turn list shows zero or one new turn, never two, and `Get Codex Status` resolves any pending receipt without resubmitting.

PASS criteria: cancellation stops the flow, no duplicate turn appears, and status and response stay consistent. FAIL if the shortcut keeps sending after cancel, a duplicate turn appears, or the app hangs and blocks the next Siri request.

### CP-08 No duplicate after uncertain delivery

Run this parked. You need the network-cut test from section 5, P0-B of `Docs/manual-test-matrix.md`, or the ability to cut the tunnel from the server while a passenger taps play on the phone. The simplest safe version stops the tunnel or turns off the server network path, because Airplane Mode on the iPhone also stops wireless CarPlay.

1. Start the tunnel and server as usual. Note the test thread's turn count with `thread/read` through `Execute Codex RPC` or in the desktop Codex client.
2. From CarPlay, start `Talk to Codex` and dictate: `Reply with the single word ambiguous-carplay-1`.
3. During the send, cut the network path from the Mac side: stop the tunnel (`Control+C` in the `cloudflared` window, or `tailscale serve reset`), freeze `cloudflared` with `kill -STOP <pid>`, or turn off the Mac's Wi-Fi. Restore the path once the shortcut finishes.
4. Listen to the spoken result. Do not repeat the request. Run `Codex Status` from CarPlay or the Shortcuts app, then count turns again.

Expected: Siri speaks one of `Task submitted.` (reconciled quickly), `Delivery uncertain. Check status before retrying.`, or `Prompt not sent: <reason>`. Restoring the network and running `Codex Status` either confirms delivery or keeps the pending state `ambiguous` without resending. The turn count rises by one or zero, never two.

PASS criteria: the spoken message matches the real outcome, one or zero new turns exist, and repeated `Codex Status` calls add no turns. Write the spoken text, the delivery status, and the before and after turn counts in Evidence. FAIL on any spoken `Task submitted.` for a prompt that is absent, any duplicate turn, or any automatic resend. If the quick-tunnel hostname changes after you restore it, update the saved URL in the app before the status check; a named tunnel or Tailscale Serve keeps the same URL.

### CP-09 Approval-blocked spoken message

You need a thread with a pending approval; create one with section 5, P0-C of `Docs/manual-test-matrix.md`.

1. Park the car and set up the pending approval on your Mac first (send the harmless `touch /tmp/codex-approval-carplay.txt` prompt to an approval-capable thread and wait until `Get Codex Status` shows `waitingOnApproval`). Do not resolve the approval on the desktop yet.
2. From CarPlay, run `Talk to Codex`, choose the blocked thread when asked, and give the task `Reply with the single word should-not-send`.
3. Listen to the spoken result. Then run `Codex Status` from CarPlay and listen to the summary.
4. Check in the desktop Codex client that the approval is still pending. Resolve it later from the desktop client (or after you park), never through CarPlay.

Expected: `Talk to Codex` speaks `Prompt not sent. This thread is waiting for approval in Codex. Open Codex to review it.` because `Send Codex Prompt` returns `failed` with that message when a thread waits for approval. `Codex Status` leads with the waiting-for-approval state and tells you to review it in Codex. The approval stays pending until a person resolves it in Codex, the `touch` command has not run, and no new turn was added.

PASS criteria: the spoken message tells you the prompt did not send and that approval is pending in Codex, the approval stays pending, and the command does not run. FAIL on any auto-approval, any new turn, or a spoken success message. If your approval setup shows `waitingOnUserInput` instead, expect `This thread is waiting for input in Codex. Open Codex to answer it.` and record that variant.

### CP-10 Missing credential gives a clear spoken error (optional)

1. Parked, open the Codex Connector app, tap `Remove Credential`, and confirm `Stored credential removed.`
2. From CarPlay, run `Talk to Codex` and give a short task for your test thread.

Expected: the intent fails before sending, and Shortcuts stops with the error `Save the Codex server credential in the Codex Connector app first.` Siri reads the error or reports that the shortcut failed. No turn is added.

PASS criteria: the failure is clear by voice and no prompt is sent. Restore the credential in the app and retest `Talk to Codex` and `Codex Status` before you finish.

### Overall CarPlay decision

CarPlay validation passes when CP-01 through CP-09 all pass on a real iPhone and vehicle or CarPlay head unit, with the iPhone and iOS version, app build, server version, network path (cellular or Wi-Fi, tunnel type), and CarPlay connection type (wired or wireless) recorded. Any FAIL in CP-05, CP-08, or CP-09 blocks release. CP-10 is optional and worth fixing when it fails.

## Limitations and future options

- No custom CarPlay UI. CarPlay does not host arbitrary SwiftUI views. A custom CarPlay app must fit an Apple-approved category (audio, communication, navigation, EV charging, parking, quick food ordering, or automaker apps), hold the matching CarPlay entitlement, and pass App Review. A general Codex client fits none of those categories, so a custom CarPlay app stays out of scope.
- The Siri and Shortcuts path is the supported CarPlay integration. CarPlay shows Siri's voice interface only. Thread lists, compiled prompts, response text, and approval diffs stay on the iPhone or the Mac.
- No approval review through CarPlay. The connector never answers approval or input requests. Resolve them in the desktop Codex client, or on the iPhone once parked.
- Two spoken inputs. Without a pinned thread, `Talk to Codex` asks for the task and then for the thread name. Pinning the thread in the shortcut editor removes the second question, at the cost of hard-coding the thread.
- Apple Intelligence required. `Talk to Codex` and `Codex Status` compile and summarize with the on-device model. Without Apple Intelligence, the voice flow cannot run.
- Network dependency. The phone needs a working path to the Mac tunnel. A dead tunnel or sleeping Mac produces a spoken error, not a queued prompt.
- Locked-phone auth can stop the flow. Expect an unlock request or a refusal while the iPhone stays locked, depending on iOS settings. This behavior is by design; the checklist records what your device does.

Future options that stay inside this architecture: add Siri phrases for `Steer Codex` and `Interrupt Codex`, pin threads per shortcut, or shorten the voice prompts in the shortcut graphs. Anything with a visual CarPlay interface needs a different, Apple-approved product category and a separate entitlement request, and this project does not plan it.

## Recording template

Use one row per run in the status sheet and attach evidence named with the test ID. For any FAIL, record the failure details listed under Recording results in `Docs/manual-test-matrix.md` and include the CarPlay connection type, the Siri phrase form you used, the phone lock state, and the exact spoken text.
