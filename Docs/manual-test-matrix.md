# Manual Test Matrix

This is the short manual verification path. It assumes the Codex App Server runs on another machine, not on your Mac. You only need the core checks below before using the connector. The longer release checks stay in `Docs/validation.md` and the device checklist there.

## What you need

| Item | Notes |
|---|---|
| Mac | With Xcode 27.3 or newer and an iPhone Simulator runtime |
| Codex App Server | Running on a server with an authorized WebSocket endpoint |
| Server access | SSH login to that server, if you are setting up the endpoint yourself |
| Server URL | `wss://<server>.<tailnet>.ts.net` on a tailnet, or another TLS-tunneled `wss://` URL |
| Bearer token | The capability token from the server's token file |
| iPhone or iPad | Optional for the simulator smoke test. Required for Siri, CarPlay, and lock-state checks |
| Apple Developer Program | Required for a physical device because App Groups and Keychain sharing need a paid team |

You need three things from whoever runs the app server:

1. The WebSocket URL (`wss://...`)
2. The bearer token
3. Confirmation that the endpoint is running and will stay running during tests

The examples below use `user@codex-server` and `wss://codex-server.<tailnet>.ts.net`. Replace `user`, `codex-server`, and `<tailnet>` with your own SSH login, server hostname, and tailnet name. Do not paste the token into notes, screenshots, or git.

## 1. Check the remote server

Everything in this section is server-owner setup. Do not change or restart a server you do not own.

The iOS connector speaks only to an official Codex App Server WebSocket endpoint protected by token authentication. It cannot use a Unix socket or stdio. Official Codex docs describe WebSocket transport as experimental and unsupported. They also state that non-loopback WebSocket listeners allow unauthenticated connections by default during rollout, so keep the listener on loopback and publish it through a TLS tunnel.

Check whether an authorized WebSocket endpoint is already running:

```sh
ssh user@codex-server '
  hostname
  ps -eo pid,args | grep -E "codex app-server" | grep -v grep
  (lsof -nP -iTCP:45123 -sTCP:LISTEN || true)
  tailscale serve status 2>&1
  ls -l "$HOME/.codex-connector/ws-token" 2>&1
'
```

Expected when ready: a `codex app-server` process with `--listen ws://127.0.0.1:45123 --ws-auth capability-token --ws-token-file ...`, a loopback listener on port 45123, a Tailscale Serve entry, and a token file with `600` permissions.

If your server only runs a stdio or Unix-socket daemon, leave it running and have the server owner add one persistent official WebSocket listener plus a TLS tunnel. Codex does not provide a token-generation command; the server owner creates the token file with a secret generator such as `openssl`.

On the server:

```sh
ssh user@codex-server

mkdir -p "$HOME/.codex-connector"
chmod 700 "$HOME/.codex-connector"
[ -f "$HOME/.codex-connector/ws-token" ] || openssl rand -hex 32 | tr -d '\n' > "$HOME/.codex-connector/ws-token"
chmod 600 "$HOME/.codex-connector/ws-token"

# Run in tmux, screen, or a user service so it survives SSH logout.
# If codex is not on this non-interactive PATH, use the full path to the binary.
codex app-server \
  --listen ws://127.0.0.1:45123 \
  --ws-auth capability-token \
  --ws-token-file "$HOME/.codex-connector/ws-token"
```

Official docs support these authentication options:

- `--ws-auth capability-token --ws-token-file /absolute/path`
- `--ws-auth capability-token --ws-token-sha256 HEX`
- `--ws-auth signed-bearer-token --ws-shared-secret-file /absolute/path`, with optional `--ws-issuer`, `--ws-audience`, and `--ws-max-clock-skew-seconds`

Prefer `--ws-token-file`. Use `--ws-token-sha256` only when the raw token stays in a separate secret store; the hash is a verifier, not a replacement for the client's token.

In a second SSH session on the same server, expose the loopback listener to tailnet devices through HTTPS:

```sh
tailscale serve --bg http://127.0.0.1:45123
tailscale serve status
```

Use the HTTPS address from `tailscale serve status` as the app URL, changing `https://` to `wss://`. It has the form `wss://<server>.<tailnet>.ts.net`. Keep the server endpoint and tunnel running.

Check the endpoint from the Mac or iPhone on the same tailnet:

```sh
curl -i --max-time 10 "https://<server>.<tailnet>.ts.net/readyz"
curl -i --max-time 10 "https://<server>.<tailnet>.ts.net/healthz"
```

Expected: `HTTP/1.1 200 OK` for health checks. An unauthenticated WebSocket upgrade must not return `101`.

Get the token from the server into your Mac clipboard without printing it:

```sh
ssh user@codex-server 'cat "$HOME/.codex-connector/ws-token"' | pbcopy
```

Clear the clipboard when finished with `pbcopy < /dev/null`.

## 2. Smoke test in the Simulator

You do not need signing for this step.

1. Open `CodexConnector.xcodeproj` in Xcode. Run this from the repository root if you are using the command line.
2. Pick an iPhone Simulator in the toolbar destination menu, then press Cmd+R.
3. In the app, enter your server's `wss://<server>.<tailnet>.ts.net` URL and paste the token. The Mac and Simulator must be connected to the same tailnet.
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

1. Check that XcodeGen is installed (`xcodegen --version`, or run `brew install xcodegen`). Choose a unique reverse-DNS prefix such as `com.yourname.codexconnector` and replace the placeholders, then regenerate the project:

   Run this from the repository root:

   ```sh
   NEW_PREFIX="com.yourname.codexconnector"
   grep -rl "com\.example\.codexconnector" project.yml App AppIntentsExtension Sources/Codex/ConnectorStorage.swift | while read -r f; do
     sed -i '' "s/com\.example\.codexconnector/${NEW_PREFIX}/g" "$f"
   done
   grep -rn "example\.codexconnector" project.yml App AppIntentsExtension Sources/Codex/ConnectorStorage.swift || echo "Placeholders replaced."
   xcodegen generate
   ```

   The command updates both bundle IDs, the App Group, the Keychain access group, and `ConnectorStorage.swift` consistently. Do not edit only one of them.

2. Open `CodexConnector.xcodeproj`, select both targets under Signing & Capabilities, choose your paid team, and confirm both targets list the same App Group and Keychain sharing group.
3. Connect the unlocked iPhone, trust the computer, select the device as the Xcode destination, and press Cmd+R.
4. If iOS asks for Developer Mode, enable it under `Settings > Privacy & Security > Developer Mode` and restart.
5. If iOS shows `Untrusted Developer`, trust the developer under `Settings > General > VPN & Device Management`.
6. In the app, enter your server's `wss://<server>.<tailnet>.ts.net` URL and the token. Save Configuration, then Test Connection. The iPhone must be connected to the same tailnet.

Success: the app launches from the Home Screen and Test Connection shows `Connected: ...`.

## 4. Do the core intent checks in Shortcuts

Open the Shortcuts app and create one scratch shortcut. Add the action named in each test, fill in the fields, run it, and read the dialog or result. You can delete the scratch shortcut afterwards.

First create a safe test thread:

1. On the server that runs Codex, create a safe temporary working directory, or ask the server owner for an existing safe directory and use that path instead:

   ```sh
   ssh user@codex-server 'mkdir -p /tmp/codex-manual-test'
   ```

   `Working Directory` is a path on the server, not on your Mac or iPhone.

2. Add `Start Codex Thread` with `Working Directory` set to `/tmp/codex-manual-test` and leave `Model` blank.
3. Run it. Expected: `Started Codex thread ...`.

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

1. Create or use a thread that will ask for command approval. In the Codex client or remote-control session that can see the server's threads, use a thread with workspace-write sandbox and on-request approvals, or use the server default where your setup asks for approval. Set this up through the Codex interface that owns the server. Do not change the server process for this test.
2. Run `Send Codex Prompt` with a harmless command outside the workspace, for example `Run this exact shell command: touch /tmp/codex-approval-test.txt`.
3. Wait a few seconds and run `Get Codex Status`.

Expected when approval triggers: `State` = `waitingOnApproval` and `Waiting On Approval` = true. Run `Send Codex Prompt` again with another prompt. Expected: `Delivery Status` = `failed` with a message that the thread is waiting for approval in Codex, and no new turn is added.

Check on the server that the `touch` file does not exist:

```sh
ssh user@codex-server 'ls -l /tmp/codex-approval-test.txt'
```

Resolve the approval or decline it in the Codex client or remote-control session that sees the server's threads. Confirm the status updates afterwards and the connector never approved anything itself.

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

- Delete the test file `/tmp/codex-approval-test.txt` on the server if it was created, and remove `/tmp/codex-manual-test` when finished.
- Delete any test threads you created in Codex.
- Tap Remove Credential in the app if you are done testing on that device.
- Stop the tunnel and server only if you started them.
- Clear the token from the clipboard with `pbcopy < /dev/null` if you copied it.
- If the token was exposed in a screenshot or log, rotate it on the server and update the app.
