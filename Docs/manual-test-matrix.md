# Manual Test Matrix

This is the short manual verification path. It assumes the Codex App Server runs on another machine, not on your Mac. You only need the core checks below before using the connector. The longer release checks stay in `Docs/validation.md` and the device checklist there.

## What you need

| Item | Notes |
|---|---|
| Mac | With Xcode 27.3 or newer and an iPhone Simulator runtime |
| Codex App Server | Running as one persistent process on the other server |
| Server URL | A `wss://` URL that reaches that server through TLS |
| Bearer token | The capability token from the server's token file |
| iPhone or iPad | Optional for the simulator smoke test. Required for Siri, CarPlay, and lock-state checks |
| Apple Developer Program | Required for a physical device because App Groups and Keychain sharing need a paid team |

Get these three things from whoever runs the app server:

1. The secure WebSocket URL (`wss://...`)
2. The bearer token
3. Confirmation that the server is already running and will stay running during tests

Do not paste the token into notes, screenshots, or git.

## 1. Check the remote server

You only do this if you run the server yourself. If someone else runs it, skip to section 2.

On the server, start one long-running authenticated Codex App Server. The connector never starts a server itself.

```sh
openssl rand -hex 32 | tr -d '\n' > "$HOME/.codex-connector/ws-token"
chmod 700 "$HOME/.codex-connector"
chmod 600 "$HOME/.codex-connector/ws-token"

codex app-server \
  --listen ws://127.0.0.1:45123 \
  --ws-auth capability-token \
  --ws-token-file "$HOME/.codex-connector/ws-token"
```

Keep that process and its terminal open. The server binds loopback only, so expose it to your phone through a trusted TLS tunnel on that same server:

```sh
# Option A: quick public TLS tunnel
cloudflared tunnel --url http://127.0.0.1:45123

# Option B: tailnet-only HTTPS tunnel with Tailscale
tailscale serve --bg http://127.0.0.1:45123
```

For Option A, open the printed `https://...` address and change `https://` to `wss://` in the app. For Option B, use `wss://<server>.<tailnet>.ts.net`. Keep the tunnel running for the whole session.

For a quick Simulator-only test, you can skip the public tunnel and forward the port over SSH from your Mac instead:

```sh
ssh -N -L 45123:127.0.0.1:45123 user@your-server
```

Then use `ws://127.0.0.1:45123` in the Simulator. Plain `ws://` only works for loopback, so a physical iPhone needs the `wss://` tunnel.

## 2. Smoke test in the Simulator

You do not need signing for this step.

1. Open `path/to/codex-meets-apple-foundation/CodexConnector.xcodeproj` in Xcode.
2. Pick an iPhone Simulator in the toolbar destination menu, then press Cmd+R.
3. In the app, enter the server URL (`wss://...` from your remote server, or `ws://127.0.0.1:45123` if using the SSH forward) and paste the token.
4. Tap Save Configuration, then Test Connection.

Expected status: `Connected: ...` followed by the server user agent.

Quick failure checks:

| Status | Meaning |
|---|---|
| `The server rejected the credential.` | Token changed or does not match the server token file |
| `Could not connect to Codex: ...` | Server or tunnel is down, or the URL is wrong |
| `Use wss:// for remote servers...` | A remote `ws://` URL was entered. Use the TLS tunnel URL |
| `The connection to Codex timed out.` | Tunnel reaches nothing, or the server is not answering |

Stop the Simulator app with the square Stop button in Xcode when done.

## 3. Install on a physical iPhone or iPad

Do this when you need Siri, CarPlay, or lock-state behavior. Follow the identifier and signing steps in `README.md` if needed.

1. Replace the placeholder bundle IDs, App Group, and Keychain group as described in `README.md`.
2. Open `CodexConnector.xcodeproj`, select both targets under Signing & Capabilities, choose your paid team, and confirm both targets list the same App Group and Keychain sharing group.
3. Connect the unlocked iPhone, trust the computer, select the device as the Xcode destination, and press Cmd+R.
4. If iOS asks for Developer Mode, enable it under `Settings > Privacy & Security > Developer Mode` and restart.
5. If iOS shows `Untrusted Developer`, trust the developer under `Settings > General > VPN & Device Management`.
6. In the app, enter the remote `wss://` URL and token. Save Configuration, then Test Connection.

Success: the app launches from the Home Screen and Test Connection shows `Connected: ...`.

## 4. Do the core intent checks in Shortcuts

Open the Shortcuts app and create one scratch shortcut. Add the action named in each test, fill in the fields, run it, and read the dialog or result. You can delete the scratch shortcut afterwards.

First create a safe test thread:

1. Add `Start Codex Thread` with `Working Directory` set to `/tmp/codex-manual-test` and leave `Model` blank.
2. Run it. Expected: `Started Codex thread ...`.

Now test the basics against that thread:

| ID | Action and inputs | Expected result |
|---|---|---|
| T1 | `Send Codex Prompt` with `Prompt` = `Reply with the single word ready` | Dialog `Task submitted.` Output properties include `Delivery Status` = `acknowledged` and a `Turn ID` |
| T2 | `Get Codex Response` with blank `Turn ID` after the turn finishes | Output text `ready` and dialog `Response ready.` |
| T3 | `Get Codex Status` on the idle thread | `State` = `idle`, latest turn status `completed` |
| T4 | `Send Codex Prompt` with an empty or space-only prompt | `Delivery Status` = `failed`, `Message` = `The prompt is empty.` |
| T5 | `Execute Codex RPC` with `Method` = `thread/delete` and `JSON Parameters` = `{"threadId":"anything"}` | Error `The RPC method thread/delete is not on the allowlist.` |
| T6 | `Execute Codex RPC` with `Method` = `thread/list` and `JSON Parameters` = `{}` | Dialog `RPC completed.` and a JSON response |

Expected failure messages should stop the shortcut with a concise error, not a crash.

## 5. Test the P0 safety behaviors

These three checks matter most. Do not skip them.

### P0-A: detached execution

1. With the demo thread, run `Send Codex Prompt` with a long prompt such as `Count from 1 to 400. Write each number on its own line. Do not use tools.`
2. Record the `Turn ID`. The shortcut should return in a second or two with `Task submitted.`
3. Close the Shortcuts app, or stop the connector app. Wait ten seconds.
4. Open Shortcuts again and run `Get Codex Status`, then `Get Codex Response` with the saved `Turn ID`.

Expected: the turn continued while the phone was disconnected. Status eventually shows `Latest Turn Status` = `completed`, and the response contains the result. The server process stays the same the whole time.

### P0-B: ambiguous delivery and no duplicate

1. Count the turns in the demo thread first using `Execute Codex RPC` with `Method` = `thread/read` and `JSON Parameters` = `{"threadId":"<thread id>","includeTurns":true}`, or count them in the Codex desktop client.
2. Start `Send Codex Prompt` with `Reply with the single word ambiguous-test-1`.
3. While it is sending, kill the network path on the phone or tunnel, for example turn on Airplane Mode, turn off Wi-Fi and cellular, or stop the tunnel on the server.
4. Read the result. Do not press Send again.
5. Restore the network or tunnel, then run `Get Codex Status` two or three times.

Accepted results: `acknowledged`, `ambiguous` with `Delivery uncertain. Check status before retrying.`, or `failed` with `Prompt not sent: ...` if the cut happened before anything left the phone.

Expected: the turn count increases by one or zero, never two. `Get Codex Status` confirms delivery or keeps the prompt uncertain. It never resubmits. If `Pending Operation State` is `acknowledged`, the receipt clears on the next status check.

### P0-C: approval requests stay blocked

1. Create or use a thread that will ask for command approval. In the Codex desktop client, use a thread with workspace-write sandbox and on-request approvals, or use the project default where your setup asks for approval.
2. Run `Send Codex Prompt` with a harmless command outside the workspace, for example `Run this exact shell command: touch /tmp/codex-approval-test.txt`.
3. Wait a few seconds and run `Get Codex Status`.

Expected when approval triggers: `State` = `waitingOnApproval` and `Waiting On Approval` = true. Run `Send Codex Prompt` again with another prompt. Expected: `Delivery Status` = `failed` with a message that the thread is waiting for approval in Codex, and no new turn is added.

Check that the `touch` file does not exist. Resolve the approval or decline it in the Codex desktop client. Confirm the status updates afterwards and the connector never approved anything itself.

If your setup never raises an approval request, record BLOCKED and why. Do not treat this gate as passed without seeing it.

## 6. Test the voice Shortcuts

Build the five Shortcuts from `Shortcuts/README.md`, or start with `Talk to Codex` and `Codex Status`.

1. `Talk to Codex`: say a short prompt such as `Reply with the single word voice-ok`. Expected speech: `Task submitted.` Later `Codex Status` speaks a short update and mentions the result.
2. `Select Codex Thread`: create two threads with similar names, say the shared name, and confirm Shortcuts asks you to pick one instead of guessing.
3. `Steer Codex`: start a long turn, run Steer Codex while it is active, and confirm it asks for instructions and speaks `Steering instructions delivered.`
4. `Interrupt Codex`: start a long turn, run Interrupt Codex, and confirm it speaks `Interrupt requested.` Then check status shows `interrupted` or `idle`.
5. If you use CarPlay, follow the setup and checklist in `Docs/carplay.md` while parked.

## 7. Quick security checks

| ID | Test | Expected |
|---|---|---|
| S1 | Change the token in the app to a wrong value and run Test Connection | `The server rejected the credential.` |
| S2 | Remove the credential, then run `Talk to Codex` | Clear error asking you to save the credential; nothing is sent |
| S3 | Lock the iPhone, then trigger `Talk to Codex` or `Codex Status` through Siri | The action refuses or asks to unlock. No prompt runs and no sensitive result is spoken while locked |
| S4 | Stop the remote server or tunnel and run Test Connection | Concise connection error; no crash |

## Optional checks

Only run these when you want more confidence or before a wider release:

- Duplicate thread names and name matching by working directory or preview
- `List Codex Threads` with a project filter
- `Start Codex Thread` with an explicit model
- Wi-Fi and cellular transitions during a send
- CarPlay checklist in `Docs/carplay.md`
- Prompt compiler and summarizer quality comparison from `Prompts/`
- Full release validation in `Docs/validation.md`

## Recording results

Keep one short table:

| ID | PASS / FAIL / BLOCKED | Evidence or note |
|---|---|---|
| T1 | | |
| T2 | | |
| T3 | | |
| T4 | | |
| T5 | | |
| T6 | | |
| P0-A | | |
| P0-B | | |
| P0-C | | |
| Voice 1 | | |
| Voice 2 | | |
| S1 to S4 | | |

For a failure, record the test ID, device and iOS version, app commit, server command or version, network path, exact dialog or error, and whether a duplicate turn appeared. Remove the bearer token from every screenshot and log before sharing.

## Cleanup

- Delete the test file `/tmp/codex-approval-test.txt` if it was created.
- Delete any test threads you created in Codex.
- Tap Remove Credential in the app if you are done testing on that device.
- Stop the tunnel and server only if you started them.
- Clear the token from the clipboard with `pbcopy < /dev/null` if you copied it.
- If the token was exposed in a screenshot or log, rotate it on the server and update the app.
