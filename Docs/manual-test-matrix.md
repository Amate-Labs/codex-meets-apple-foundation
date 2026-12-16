# Manual Test Matrix

This matrix takes you from a Mac with no server running to a signed build on a physical iPhone or iPad, then through every App Intent, the five voice Shortcuts, detached execution, ambiguous delivery, approvals, security checks, Foundation Models benchmarking, and cleanup.

The repository ships unit tests with mocked transports (`swift test`) and live server probe notes in `Docs/validation.md`. Those checks do not cover a signed device build or a real iPhone network path. Treat every row below as unverified until you run it and record evidence for your build and server version.

## How to read this

- Test IDs follow `P<phase>-<number>`. Use the ID in bug reports and evidence file names.
- Status values:
  - `PASS`: what you observed matches Expected.
  - `FAIL`: what you observed differs from Expected.
  - `BLOCKED`: a prerequisite failed, or your hardware or server configuration cannot exercise the case. Write why in Evidence.
  - `N/A`: the test does not apply. Write why in Evidence.
- Evidence examples: `P4-07-send-ack.png`, `P7-02-ambiguous.mov`, `P0-05-readyz.txt`. Keep all files in one folder.
- Commands run in Terminal on the Mac. Each block runs as pasted. Blocks that use `$CODEX` need the P0-02 block run in the same Terminal window first.
- Run the phases in order. Later phases reuse the server, the saved configuration, and the test threads from earlier phases.
- Release gates: Phase 6 (detached execution and reconnection), Phase 7 (ambiguous delivery and duplicate prevention), and Phase 8 (approvals) are P0 blockers. A FAIL or BLOCKED result in any of them stops release.

### Evidence folder

Run this once on the Mac:

```sh
mkdir -p "$HOME/codex-connector-evidence"
```

On iPhone, take a screenshot with the Side button and Volume Up. Record the screen from Control Center. On the Mac, use Cmd+Shift+4 for a selection or Cmd+Shift+5 for a recording. Rename the file with the test ID. Record the exact text of dialogs and errors, because short paraphrases hide bugs.

### Terminal basics

Open Terminal with Cmd+Space, type `Terminal`, then press Return. Paste with Cmd+V. Stop whatever runs in the foreground with Control+C. Closing a Terminal window stops the process inside it.

### Prerequisites

| Item | Requirement |
|---|---|
| Mac | macOS 27.3 (the validated version), admin account, awake and online |
| Xcode | 27.3 or newer with the iOS 26 SDK or newer, plus an iPhone simulator runtime |
| Codex CLI | Exposes `app-server --listen`, `--ws-auth capability-token`, and `--ws-token-file`. The validated version is `0.178.0-alpha.5` |
| Apple Developer Program | Paid membership. App Groups and Keychain sharing between the app and the extension need a paid team; a free Apple ID cannot enable App Groups |
| iPhone or iPad | iOS 26 or newer with a cable to connect to the Mac |
| Apple Intelligence | Supported device with Apple Intelligence and Siri turned on and `Use Model` offering `On-Device`. Needed for the five voice Shortcuts and Phase 10 |
| CarPlay | CarPlay-capable iPhone plus a vehicle or CarPlay simulator. Only for `Docs/carplay.md` |

### Expected time

| Phase | Time |
|---|---|
| 0. Mac and Codex server | 20 minutes |
| 1. Simulator smoke test | 20 minutes (first build included) |
| 2. Sign and install on device | 45 to 90 minutes the first time |
| 3. Configure on device | 15 minutes |
| 4. Eight App Intents | 60 to 90 minutes |
| 5. End-to-end Shortcuts | 60 to 120 minutes (includes building the shortcuts) |
| 6. Detached execution | 30 minutes |
| 7. Ambiguous delivery | 30 minutes |
| 8. Approvals | 30 to 45 minutes, setup dependent |
| 9. Security, privacy, network, errors | 45 to 60 minutes |
| 10. Foundation Models benchmark | 60 to 90 minutes |
| 11. Cleanup | 15 minutes |

Total: about 6 to 9 hours for one tester.

### Test status summary

Fill one row per phase. Use the Build and Server version columns for the exact build you tested.

| Phase | Scope | PASS | FAIL | BLOCKED | N/A | Tester | Date | Build / commit | Server version |
|---|---|---|---|---|---|---|---|---|---|
| 0 | Mac and Codex server | | | | | | | | |
| 1 | Simulator smoke test | | | | | | | | |
| 2 | Sign and install on device | | | | | | | | |
| 3 | Configure on device | | | | | | | | |
| 4 | Eight App Intents | | | | | | | | |
| 5 | End-to-end Shortcuts | | | | | | | | |
| 6 | Detached execution (P0) | | | | | | | | |
| 7 | Ambiguous delivery (P0) | | | | | | | | |
| 8 | Approvals (P0) | | | | | | | | |
| 9 | Security, privacy, errors | | | | | | | | |
| 10 | Foundation Models benchmark | | | | | | | | |
| 11 | Cleanup | | | | | | | | |

---

## Phase 0: Prepare the Mac and the Codex server

Goal: one authenticated Codex App Server runs on loopback, answers health checks, rejects unauthenticated upgrades, and is reachable from an iPhone through a TLS tunnel.

### P0-01 Check Xcode and a simulator runtime

Run:

```sh
xcode-select -p
xcodebuild -version
xcodebuild -showsdks | grep -i iphonesimulator
xcrun simctl list devices available | grep -i iphone | head -5
```

What this does: asks macOS where the developer tools live, prints the Xcode version, lists installed simulator SDKs, and lists available iPhone simulators.

Expected: a path ending in `/Applications/Xcode.app/Contents/Developer`, `Xcode 27.3` or newer, at least one `iphonesimulator26.x` (or newer) line, and at least one iPhone simulator such as iPhone 17.

If `xcode-select -p` prints a CommandLineTools path, switch to Xcode:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

Enter your Mac password when asked. Open Xcode once from Applications and let it install components. If no simulator appears, open Xcode > Settings > Components and install an iOS simulator runtime.

### P0-02 Locate the `codex` CLI and check app-server flags

Run in the Terminal window you will keep for server work:

```sh
if command -v codex >/dev/null 2>&1; then
  CODEX="$(command -v codex)"
else
  CODEX="/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
fi
echo "CODEX=$CODEX"
"$CODEX" --version
"$CODEX" app-server --help | grep -E -- "--listen|--ws-auth|--ws-token-file"
```

What this does: stores the path to the Codex binary in the shell variable `CODEX`. It uses the `codex` command on your PATH when present and falls back to the binary bundled inside the ChatGPT app, which is the path used for the live probes in `Docs/validation.md`.

Expected: a printed path, a version line such as `0.178.0-alpha.5`, and three lines showing `--listen`, `--ws-auth`, and `--ws-token-file`.

If `echo "CODEX=..."` prints an empty path, install the Codex CLI or check that `/Applications/ChatGPT.app` exists. If `app-server --help` omits any of the three flags, update Codex before going further. The server command in P0-04 depends on all three.

### P0-03 Generate and protect the capability token

Run:

```sh
mkdir -p "$HOME/.codex-connector"
chmod 700 "$HOME/.codex-connector"
openssl rand -hex 32 | tr -d '\n' > "$HOME/.codex-connector/ws-token"
chmod 600 "$HOME/.codex-connector/ws-token"
ls -l "$HOME/.codex-connector/ws-token"
wc -c < "$HOME/.codex-connector/ws-token"
```

What this does: creates a private folder, writes 32 random bytes as 64 hex characters into a token file, and restricts the file to your macOS user.

Expected: `ls -l` shows `-rw-------` and your user name, and `wc -c` prints `64`.

This token works like a password for your Codex server. Keep it out of notes, screenshots, chat, and git. Copy it to the clipboard when you need to paste it into the app:

```sh
pbcopy < "$HOME/.codex-connector/ws-token"
```

The Simulator pastes from the Mac clipboard with Cmd+V. An iPhone can paste it through Universal Clipboard when Handoff is on for both devices. Otherwise read it with `cat "$HOME/.codex-connector/ws-token"` and type it, or keep it in a password manager. Clear the clipboard when you finish configuring devices with `pbcopy < /dev/null`.

### P0-04 Start one persistent authenticated Codex App Server

Open a second Terminal window. Define `CODEX` again if the variable is not set in that window (run the P0-02 block there), then run:

```sh
"$CODEX" app-server \
  --listen ws://127.0.0.1:45123 \
  --ws-auth capability-token \
  --ws-token-file "$HOME/.codex-connector/ws-token"
```

What this does: starts one long-running Codex App Server bound to loopback port 45123 with capability-token authentication. The connector opens a short WebSocket per operation against this process and never spawns a server itself.

Expected, based on the recorded probe in `Docs/validation.md`: the server prints `codex app-server (WebSockets)`, a line `listening on: ws://127.0.0.1:45123`, and loopback-only guidance.

Leave this Terminal window open for the whole test session. Closing the window or pressing Control+C stops the server. Do not start a second copy.

Troubleshooting:

- `Address already in use`: a server already listens on the port. Find it with `lsof -nP -iTCP:45123 -sTCP:LISTEN`. Stop the old process or reuse it.
- `No such file or directory` for the token file: repeat P0-03 and confirm `ls -l "$HOME/.codex-connector/ws-token"`.

### P0-05 Verify `readyz` and `healthz` in a browser

In Safari or any browser on the Mac, open these two addresses:

- `http://127.0.0.1:45123/readyz`
- `http://127.0.0.1:45123/healthz`

Or run in a third Terminal window:

```sh
curl -i --max-time 5 http://127.0.0.1:45123/readyz
curl -i --max-time 5 http://127.0.0.1:45123/healthz
```

What this does: asks the server's HTTP health endpoints whether the process is ready.

Expected: both responses include `HTTP/1.1 200 OK` and a short body. Write the exact bodies into Evidence. `readyz` and `healthz` prove the HTTP process is alive and listening; the final proof of the WebSocket path is Test Connection in P1-05 and P3-02.

Troubleshooting: `Connection refused` means the server is not running (recheck P0-04). A `404` means the server version does not serve that path; record the response and server version.

### P0-06 Confirm loopback-only listening and rejection of unauthenticated upgrades

Run:

```sh
lsof -nP -iTCP:45123 -sTCP:LISTEN
```

Expected: one process listening on `127.0.0.1:45123` (or `[::1]:45123`). A `*:45123` or `0.0.0.0:45123` entry means the server is reachable from your network without TLS. Stop it and restart with the exact P0-04 command.

Now imitate a WebSocket upgrade with no token:

```sh
curl -i --max-time 5 --http1.1 \
  -H "Connection: Upgrade" \
  -H "Upgrade: websocket" \
  -H "Sec-WebSocket-Version: 13" \
  -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
  http://127.0.0.1:45123/
```

What this does: opens a raw HTTP request that asks the server to upgrade to a WebSocket without an `Authorization` header.

Expected: `HTTP/1.1 401` or another 4xx status. `101 Switching Protocols` means the server accepted a connection without a token. Stop the server, check the P0-04 flags, and file this as a security FAIL.

`curl` may print `Empty reply from server` and exit with code 52 when the server closes the socket. Record the output; the PASS condition is that no `101` appears.

### P0-07 Open a TLS tunnel and get a `wss://` URL

The server listens on loopback only. A real iPhone cannot reach `127.0.0.1` on your Mac. Pick one tunnel option. Both terminate TLS and forward WebSocket upgrades plus the `Authorization` header to port 45123.

#### Option A: Cloudflare quick tunnel

Install `cloudflared` with Homebrew if it is missing:

```sh
brew --version || echo "Install Homebrew first"
brew install cloudflared
```

Start the tunnel in its own Terminal window:

```sh
cloudflared tunnel --url http://127.0.0.1:45123
```

What this does: opens an outbound tunnel and prints a public `https://` hostname that forwards to the local server.

Expected: output contains a line like `https://random-words-1234.trycloudflare.com`. Leave this window open.

The app URL is `wss://random-words-1234.trycloudflare.com`. Change only `https://` to `wss://`. Do not add `/ws` unless your tunnel maps that path.

Notes:

- A quick tunnel gets a new hostname every time it restarts. You must save the new URL in the app after each restart. For a stable hostname, create a named Cloudflare Tunnel on your own domain and route it to `http://127.0.0.1:45123`.
- A quick tunnel is reachable from the public internet. The bearer token is the only gate on the WebSocket. Keep the token secret.
- Do not put Cloudflare Access in front of the WebSocket. The app implements bearer-token auth only and cannot complete an extra browser-style login.

#### Option B: Tailscale Serve

Install Tailscale on the Mac and on the iPhone, and sign both into the same tailnet. On the Mac run:

```sh
tailscale serve --bg http://127.0.0.1:45123
tailscale serve status
```

What this does: publishes the loopback server over HTTPS to devices in your tailnet only.

Expected: `tailscale serve status` prints an `https://<mac>.<tailnet>.ts.net` address that proxies to `http://127.0.0.1:45123`. The app URL is `wss://<mac>.<tailnet>.ts.net`.

Notes:

- Keep the Tailscale app connected on the iPhone.
- Use Serve, not Funnel. Funnel publishes to the public internet.
- Stop the share when testing ends with `tailscale serve reset`.
- If `serve` rejects the syntax, run `tailscale serve --help`, use the form your version prints, and record the version.

### P0-08 Verify the tunnel reaches the server

In a third Terminal window, set your hostname and probe it:

```sh
TUNNEL_HOST="paste-your-tunnel-hostname-here"
curl -i --max-time 10 "https://$TUNNEL_HOST/readyz"
curl -i --max-time 10 "https://$TUNNEL_HOST/healthz"
```

Replace the value of `TUNNEL_HOST` with the hostname only, without `https://` or any path. This works for both tunnel options.

Expected: both return `HTTP/1.1 200 OK`. Record the output.

Then check that the tunnel still rejects an unauthenticated upgrade:

```sh
curl -i --max-time 10 --http1.1 \
  -H "Connection: Upgrade" \
  -H "Upgrade: websocket" \
  -H "Sec-WebSocket-Version: 13" \
  -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
  "https://$TUNNEL_HOST/"
```

Expected: a 4xx status such as `401` and no `101`.

Troubleshooting:

- `530`, `502`, or timeout: `cloudflared` cannot reach the local server. Check that P0-04 still runs and the port is 45123.
- `404` from the tunnel but `200` locally: the named tunnel or proxy rewrites paths. Route `/` to `http://127.0.0.1:45123`.
- Health checks pass, but Test Connection on the device fails with a handshake HTTP status: the proxy is not forwarding WebSocket upgrades or the `Authorization` header. Record the exact error and HTTP code as a bug, and try the other tunnel option.

### Keep running

Three things must stay alive for the rest of the tests: the Codex App Server window, the tunnel window, and the Mac itself. While the Mac is plugged in, you can keep it awake from a spare Terminal window:

```sh
caffeinate -s
```

Stop `caffeinate` with Control+C when the tests finish. Write down the `wss://` URL from P0-07.

### Phase 0 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P0-01 | Xcode 27.3 or newer with simulator runtime | Version and simulator lines printed | | |
| P0-02 | `codex` CLI and app-server flags | Path, version, three flags | | |
| P0-03 | Token generated and protected | `-rw-------`, 64 bytes | | |
| P0-04 | Server starts in its own window | Listening on `ws://127.0.0.1:45123` | | |
| P0-05 | `readyz` and `healthz` | HTTP 200 from both | | |
| P0-06 | Loopback-only listener, no unauthenticated upgrade | `127.0.0.1:45123`, no `101` | | |
| P0-07 | Tunnel running, `wss://` URL obtained | Hostname printed for both health checks | | |
| P0-08 | Tunnel reaches server and rejects unauthenticated upgrade | HTTP 200 for health, no `101` for upgrade | | |

---

## Phase 1: First smoke test in the iOS Simulator

Goal: build the app without signing, launch it on the Mac's iPhone simulator, save a loopback configuration, and pass Test Connection. The Simulator shares the Mac's network, so it reaches `ws://127.0.0.1:45123` directly. The app accepts plain `ws://` only for loopback hosts.

### P1-01 Open the project in Xcode

Run:

```sh
open path/to/codex-meets-apple-foundation/CodexConnector.xcodeproj
```

Or open Finder, go to `path/to/codex-meets-apple-foundation`, and double-click `CodexConnector.xcodeproj`.

What this does: opens Xcode with the generated project.

Expected: Xcode shows the project navigator on the left, the scheme selector in the top toolbar reads `CodexConnector`, and package resolution finishes. Wait until activity indicators stop before building.

In the toolbar destination menu, choose an iPhone simulator such as `iPhone 17` on the installed iOS runtime (for example iOS 27.3).

### P1-02 Run the app on the simulator

Click the Run button (the triangle in the toolbar) or press Cmd+R.

What this does: builds the app and its App Intents extension for the Simulator without code signing, installs them on the booted simulator, and launches the app.

Expected: the build succeeds and Simulator opens to a screen titled `Codex Connector` with:

- a `Codex App Server` section holding a `Server address` field with placeholder `wss://your-host.example/ws`
- a `Credential` section with a `Bearer token` secure field and a disabled `Remove Credential` button
- `Save Configuration` and `Test Connection` buttons
- a status line reading `Enter the secure WebSocket URL and the server credential.`

The `Credential stored in Keychain` label appears in the Credential section only after you store a token.

If the first build fails, open the Report navigator (the last icon in the left sidebar) and record the first error line.

### P1-03 Optional command-line build check

The documented unsigned build command verifies compilation from the terminal. It does not launch the app.

```sh
cd path/to/codex-meets-apple-foundation
xcodebuild -project CodexConnector.xcodeproj \
  -scheme CodexConnector \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

Expected: the last lines include `** BUILD SUCCEEDED **`. Xcode's Run button from P1-02 is the simplest way to install and launch. If you want to install from the command line, add `-derivedDataPath "$HOME/codex-connector-build"` to the build, then run:

```sh
open -a Simulator
xcrun simctl install booted "$HOME/codex-connector-build/Build/Products/Debug-iphonesimulator/CodexConnector.app"
xcrun simctl launch booted com.example.codexconnector
```

`booted` requires a running simulator in the Simulator app.

### P1-04 Save a loopback configuration in the simulator

1. Copy the token to the Mac clipboard: `pbcopy < "$HOME/.codex-connector/ws-token"`.
2. In Simulator, click the `Server address` field and type `ws://127.0.0.1:45123`.
3. Click the `Bearer token` field and press Cmd+V.
4. Click `Save Configuration`.

What this does: the app validates the URL, stores the URL in shared preferences, and stores the token in Keychain. It clears the token field after saving.

Expected status: `Configuration saved. The credential is stored in Keychain.` The token field empties, its placeholder becomes `Enter a new token to replace the stored one`, the `Credential stored in Keychain` label stays visible, and `Remove Credential` becomes enabled.

If the status reads `Server address saved. Add a credential to connect.`, the token field was empty; paste the token and save again. If the status is red and reads `Use wss:// for remote servers. Plain ws:// is limited to localhost.`, check the URL for typos in `127.0.0.1` or the port.

### P1-05 Test Connection

Click `Test Connection`.

What this does: the app reads the saved URL and Keychain token, opens a WebSocket, performs `initialize` and `initialized`, then closes the socket.

Expected: a spinner with `Testing connection...`, then a status beginning `Connected: ` followed by the server's user agent string (record the full line).

Troubleshooting:

| Status text | Cause | Fix |
|---|---|---|
| `Could not connect to Codex: ...` | Server stopped, wrong port, or server bound to another address | Recheck P0-04 and P0-06 |
| `The server rejected the credential.` | Stored token differs from the token file used by the server | Repaste the current token file, save, retest |
| `The connection to Codex timed out.` | Server running but not answering | Check the server Terminal for errors or a Codex login prompt |
| `Save a server credential before testing the connection.` | No token in Keychain | Enter and save the token |
| `Save a server address before testing the connection.` | URL not saved | Enter and save the URL |

### P1-06 Stop the simulator app

Pick one:

- Click the Stop button (the square) in the Xcode toolbar.
- Press Cmd+Shift+H in Simulator to go Home, swipe up from the bottom, and swipe the Codex Connector card up.
- Run `xcrun simctl terminate booted com.example.codexconnector`.

What this does: stops the app on the simulator. The Codex server keeps running.

Expected: the app leaves the screen or the app switcher. Press Run in Xcode again to relaunch; the saved URL and the `Credential stored in Keychain` label return without retyping the token. That relaunch check is evidence that the URL persisted in preferences and the token persisted in Keychain.

### P1-07 Shortcuts app in the simulator (if available)

Open the Simulator Home Screen and look for the Shortcuts app. If it is present, open it, tap `+`, search for `List Codex Threads`, add it, and run it. You can also run `Start Codex Thread`, `Send Codex Prompt`, `Get Codex Status`, `Get Codex Response`, and `Execute Codex RPC` here before device signing. Use the scratch shortcut steps in Phase 4 with the simulator configuration.

If the Shortcuts app is missing, or the Codex Connector actions do not appear in simulator action search, mark this test N/A and run Phase 4 on the physical device. Record which case you saw.

### P1-08 Simulator limits

The Simulator cannot run the on-device Foundation Models `Use Model` action, Siri voice invocation, locked-device authentication policies, or CarPlay. Run the five voice Shortcuts, Phase 10, and `Docs/carplay.md` on physical hardware. Mark this row N/A when those tests are deferred to the device.

### Phase 1 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P1-01 | Project opens, simulator destination selected | Scheme `CodexConnector`, iPhone simulator listed | | |
| P1-02 | Run on simulator | Configuration screen with the listed controls | | |
| P1-03 | Unsigned `xcodebuild` (optional) | `** BUILD SUCCEEDED **` | | |
| P1-04 | Save loopback URL and token | `Configuration saved. The credential is stored in Keychain.` | | |
| P1-05 | Test Connection | `Connected: `<user agent> | | |
| P1-06 | Stop and relaunch | App stops; saved URL and Keychain label return after relaunch | | |
| P1-07 | Shortcuts in simulator (if available) | List Codex Threads returns a dialog and count | | |
| P1-08 | Simulator limits noted | Voice Shortcuts, Foundation Models, lock state, CarPlay deferred | | |

---

## Phase 2: Sign and install on a physical iPhone or iPad

Goal: replace the placeholder identifiers, sign both targets with your Apple Developer team, enable the App Group and Keychain sharing, and install a build that runs on your device. The app and its App Intents extension run as separate processes. They share configuration only when both targets carry the same App Group and the same Keychain access group.

### P2-01 Join the Apple Developer Program and add the account to Xcode

1. Enroll in the Apple Developer Program at `https://developer.apple.com/programs/` if you have not already. Individual enrollment is the simplest route.
2. In Xcode, open `Xcode > Settings > Accounts`.
3. Click `+`, choose `Apple ID`, and sign in with the Apple ID tied to your membership.
4. Under the team list, select your team and note its name and Team ID.

What this does: gives Xcode a signing identity and a team that can register App IDs, App Groups, and Keychain access groups.

Expected: `Signing & Capabilities` later shows your team in the Team dropdown. A free personal team cannot use App Groups, so the app and the extension would not share the saved URL or token. Use a paid team.

### P2-02 Check for XcodeGen

The project is generated from `project.yml` by XcodeGen. Run:

```sh
xcodegen --version
```

Expected: a version line. If the command is missing, install it with `brew install xcodegen`, or edit the identifiers directly in Xcode and skip `xcodegen generate` in P2-03. Do not do both half way: XcodeGen rewrites `CodexConnector.xcodeproj`, the Info.plist files, and the entitlements from `project.yml`.

### P2-03 Replace the placeholder identifiers

Choose your own unique reverse-DNS prefix. Pick lowercase letters, digits, and periods. Example: `com.alexsmith.codexconnector`. It must not contain `example` in the final build.

Replace every occurrence of `com.example.codexconnector` in `project.yml`, both Info.plist files, both entitlement files, and `Sources/Codex/ConnectorStorage.swift`. This one-liner does the replacement and regenerates the project:

```sh
cd path/to/codex-meets-apple-foundation
NEW_PREFIX="com.yourname.codexconnector"
grep -rl "com\.example\.codexconnector" project.yml App AppIntentsExtension Sources/Codex/ConnectorStorage.swift | while read -r f; do
  sed -i '' "s/com\.example\.codexconnector/${NEW_PREFIX}/g" "$f"
done
grep -rn "example\.codexconnector" project.yml App AppIntentsExtension Sources/Codex/ConnectorStorage.swift || echo "Placeholders replaced."
xcodegen generate
```

Change `com.yourname.codexconnector` to your prefix before running. The command edits only those files:

| File | Value | Placeholder becomes |
|---|---|---|
| `project.yml` | `PRODUCT_BUNDLE_IDENTIFIER` for the app | `<prefix>` |
| `project.yml` | `PRODUCT_BUNDLE_IDENTIFIER` for `CodexConnectorIntents` | `<prefix>.intents` |
| `project.yml` | `CodexKeychainAccessGroup` in both targets | `$(AppIdentifierPrefix)<prefix>.shared` |
| `project.yml`, both `.entitlements` files | App Group | `group.<prefix>` |
| `project.yml`, both `.entitlements` files | Keychain access group | `$(AppIdentifierPrefix)<prefix>.shared` |
| `App/Info.plist`, `AppIntentsExtension/Info.plist` | `CodexKeychainAccessGroup` | `$(AppIdentifierPrefix)<prefix>.shared` |
| `Sources/Codex/ConnectorStorage.swift` | `appGroupIdentifier` | `group.<prefix>` |
| `Sources/Codex/ConnectorStorage.swift` | `keychainService` | `<prefix>.codex-server` |
| `Sources/Codex/ConnectorStorage.swift` | `keychainAccessGroupSuffix` | `<prefix>.shared` |

The `$(AppIdentifierPrefix)` value stays as written. Xcode expands it at signing time. `appGroupIdentifier` and `keychainService` in `ConnectorStorage.swift` must match the values in `project.yml` for the App Group and Keychain lookups to hit the same entries.

Expected: the `grep` prints `Placeholders replaced.`, and `xcodegen generate` reports that it created the project. If Xcode was open during regeneration, close and reopen the project.

### P2-04 Select the Team and confirm Signing & Capabilities on both targets

1. Run `open CodexConnector.xcodeproj`.
2. In the project navigator, click `CodexConnector` at the top.
3. Under Targets, select `CodexConnector`.
4. Open the `Signing & Capabilities` tab.
5. Tick `Automatically manage signing`.
6. Pick your team in the `Team` dropdown.
7. Confirm the Bundle Identifier shows your prefix, for example `com.yourname.codexconnector`.
8. Confirm the capabilities list includes `App Groups` with `group.<prefix>` and `Keychain Sharing` with `<prefix>.shared` (Xcode displays the expanded group).
9. Select the `CodexConnectorIntents` target and repeat steps 4 through 8. Its Bundle Identifier ends in `.intents` and it lists the same App Group and Keychain group.

What this does: asks Xcode to create or update App IDs, an App Group, and provisioning profiles for both targets.

Expected: no red error text under Signing. If a capability row shows an error, click `+ Capability`, add `App Groups` or `Keychain Sharing`, and add the exact group identifiers from the table in P2-03. Fix errors here before connecting a device.

### P2-05 Build and install on the physical device

1. Connect the iPhone or iPad to the Mac with a cable. Unlock it and tap `Trust This Computer`.
2. In Xcode's destination menu, select your device.
3. Click Run (or press Cmd+R).
4. Enter your Mac password or Apple ID password if Xcode asks to sign in for signing.

What this does: builds for the device, signs the app and the App Intents extension, installs the app, and launches it.

Expected: first-run prompts appear in the order covered by P2-06 and P2-07. When both are cleared, the app opens on the device to the `Codex Connector` screen.

### P2-06 Enable Developer Mode if prompted

On iOS 16 and newer, the device may show a prompt that Developer Mode is required, or the app may not launch until it is on.

1. Open `Settings > Privacy & Security > Developer Mode`.
2. Turn `Developer Mode` on.
3. Tap `Restart` and enter the passcode.
4. After restart, unlock the phone and tap `Turn On` in the confirmation dialog.

Expected: Xcode's next Run installs and launches without the Developer Mode prompt. The toggle stays on while you test.

### P2-07 Trust the developer certificate if prompted

If the first launch shows `Untrusted Developer` or the app icon appears with a darkened name:

1. Open `Settings > General > VPN & Device Management`.
2. Under `Developer App`, tap your Apple ID or team name.
3. Tap `Trust "<your Apple ID>"`, then `Trust` again.

Expected: the app launches from the Home Screen. Deleting the developer certificate or the app later removes this trust entry.

### P2-08 Confirm install success

1. Stop the app from Xcode (square button).
2. Press the app icon `Codex Connector` on the device Home Screen.
3. Confirm the configuration screen appears with empty fields and the status `Enter the secure WebSocket URL and the server credential.`

Success looks like: a signed app on iOS 26 or newer that launches on its own, with both targets signed by the same team and sharing one App Group and Keychain group. Record a screenshot of the app on the device and of the Signing & Capabilities tab for both targets (blur account details if you share the evidence).

### Phase 2 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P2-01 | Developer team added to Xcode | Team visible under Accounts | | |
| P2-02 | XcodeGen available or manual edit chosen | Version printed | | |
| P2-03 | Placeholder identifiers replaced | `Placeholders replaced.`, project regenerated | | |
| P2-04 | Signing and capabilities on both targets | No signing errors; both targets list the same App Group and Keychain group | | |
| P2-05 | Install on device | App opens on device | | |
| P2-06 | Developer Mode | Toggle on, device restarted, app launches | | |
| P2-07 | Developer certificate trusted (if prompted) | App launches from Home Screen | | |
| P2-08 | Launch from Home Screen | Configuration screen with empty fields | | |

---

## Phase 3: Configure the app on the device

Goal: save the `wss://` tunnel URL and token on the iPhone, prove connectivity through the tunnel, and verify URL validation, credential error handling, Save/Remove behavior, and storage separation.

The device reaches the Mac only through the tunnel from P0-07. Keep the server, tunnel, and Mac awake. Use your device's bundle identifier in simulator commands if you changed placeholders.

### P3-01 Save the `wss://` URL and token on device

1. Copy the token on the Mac: `pbcopy < "$HOME/.codex-connector/ws-token"`.
2. On the iPhone, open `Codex Connector`.
3. Tap `Server address` and type `wss://<your-tunnel-host>`. Use the hostname from P0-07 with no trailing slash and no path.
4. Paste the token into `Bearer token`. Use Universal Clipboard (long-press the field > Paste) or type it.
5. Tap `Save Configuration`.

Expected: `Configuration saved. The credential is stored in Keychain.`, the token field clears, the placeholder changes to `Enter a new token to replace the stored one`, the `Credential stored in Keychain` label appears, and `Remove Credential` becomes enabled. Record a screenshot with the URL visible and the token field empty. Never screenshot the token.

### P3-02 Test Connection through the tunnel

Tap `Test Connection`.

Expected: `Testing connection...` then `Connected: <user agent>`. This proves TLS, the WebSocket upgrade, the `Authorization` header, and `initialize` all work through the tunnel. Record the full status line.

Troubleshooting:

| Status text | Likely cause | Fix |
|---|---|---|
| `Could not connect to Codex: ...` | Tunnel down, wrong hostname, or Mac asleep | Recheck P0-08 from the Mac, then retest |
| `The connection to Codex timed out.` | Tunnel reachable but not forwarding | Restart the tunnel, check the tunnel Terminal |
| `The WebSocket handshake failed with HTTP 4xx.` | Proxy rejected the upgrade or stripped headers | Record the code, try the other tunnel option |
| `The server rejected the credential.` | Token mismatch | Recopy the token file from the Mac and save again |
| `Use wss:// for remote servers...` | URL starts with `ws://` for a non-loopback host | Change the scheme to `wss://` |

### P3-03 Invalid URL and plain `ws://` remote URL are rejected

Do these three saves in the app:

1. Set `Server address` to `https://example.com` and tap `Save Configuration`. Expected red status: `The server address must be a WebSocket URL.`
2. Set `Server address` to `ws://example.com` and tap `Save Configuration`. Expected red status: `Use wss:// for remote servers. Plain ws:// is limited to localhost.`
3. Set `Server address` to `hello` and tap `Save Configuration`. Expected red status: either `The server address is not a valid URL.` or `The server address must be a WebSocket URL.` Record which one appears.

The app rejects each save and leaves the previously stored URL unchanged. Restore your `wss://` URL at the end, leave the token field blank, and tap `Save Configuration`. Expected: `Server address saved.` and the credential label stays.

### P3-04 Wrong token is rejected

1. In the `Credential` field, type `wrong-token-value` and tap `Save Configuration`. Expected: `Configuration saved. The credential is stored in Keychain.` (the new value replaced the old one).
2. Tap `Test Connection`. Expected red status: `The server rejected the credential.`
3. Type or paste the real token back into the credential field, tap `Save Configuration`, and tap `Test Connection`. Expected: `Connected: <user agent>` again.

Record the rejected status line and the recovery.

### P3-05 Missing token behavior

1. Tap `Remove Credential`. Expected status: `Stored credential removed.` The `Credential stored in Keychain` label disappears and `Remove Credential` becomes disabled.
2. Tap `Test Connection`. Expected red status: `Save a server credential before testing the connection.`
3. Leave the credential field blank and tap `Save Configuration`. Expected red status: `Server address saved. Add a credential to connect.`
4. Re-enter the real token, tap `Save Configuration`, and confirm `Connected: <user agent>` with Test Connection.

This proves Test Connection reads the credential from Keychain storage and refuses to run without one.

### P3-06 Save with an existing credential keeps the stored token

1. With a credential stored, retype the same `wss://<your-tunnel-host>` URL (or add a trailing slash), leave the credential field blank, and tap `Save Configuration`.
2. Expected: `Server address saved.` The `Credential stored in Keychain` label stays and `Test Connection` still succeeds.
3. Tap `Test Connection`. Expected: `Connected: <user agent>`.

The app saves the URL and keeps the Keychain entry when the credential field is empty.

### P3-07 Remove Credential blocks the extension too

1. Tap `Remove Credential`. Expected: `Stored credential removed.`
2. Open `Shortcuts`, create a scratch shortcut with `List Codex Threads` (see Phase 4 helper), and run it.

Expected: Shortcuts stops with the error `Save the Codex server credential in the Codex Connector app first.` No thread list appears.

3. Return to `Codex Connector`, save the real token again, and rerun the shortcut. Expected: the normal `N Codex threads found.` dialog.

This proves the App Intents extension reads the same Keychain entry the app wrote, and that removing the credential in the app affects the extension.

### P3-08 Token is not stored in plain preferences (optional technical check on the Simulator)

This check works on the Simulator, where you can read the app container. Run with the Simulator booted and the app configured from Phase 1:

```sh
DATA="$(xcrun simctl get_app_container booted com.example.codexconnector data)"
echo "$DATA"
find "$DATA/Library/Preferences" -name "*.plist" -print -exec plutil -p {} \;
TOKEN="$(cat "$HOME/.codex-connector/ws-token")"
grep -rl "$TOKEN" "$DATA" >/dev/null 2>&1 && echo "FAIL: token found in app data container" || echo "PASS: token not found in app data container"
```

Use your bundle identifier in place of `com.example.codexconnector` if you changed it. If your build uses a shared App Group container on the Simulator, inspect its preferences too:

```sh
xcrun simctl get_app_container booted com.example.codexconnector groups
```

Then open each printed group path, look inside `Library/Preferences/`, and run `plutil -p` on the plists.

Expected: a plist key `codexConnector.serverURL` holds the URL, and the token string appears in no plist. The pending-operations key `codexConnector.pendingOperations` appears only while a delivery receipt exists; it holds operation IDs, thread IDs, pre-submit turn IDs, and timestamps, with no prompt text. The `grep` prints `PASS: token not found in app data container`.

### P3-09 Token persists in Keychain on device (behavioral check)

On the device, without developer tools:

1. Force-quit `Codex Connector` (swipe up from the bottom and swipe the app card away) and reopen it. Expected: the saved URL appears, the label `Credential stored in Keychain` appears, and `Test Connection` succeeds without retyping the token.
2. Restart the iPhone and reopen the app after the first unlock. Expected: the same result. The Keychain item uses `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so it becomes readable after the first unlock following a restart and never leaves this device.
3. Tap `Remove Credential` before you uninstall the app in Phase 11. Some iOS versions keep Keychain items across an uninstall, so do not rely on uninstalling to wipe the credential.

Record screenshots after relaunch. Together with P3-07, this shows the token lives in Keychain and not in the URL field or user defaults.

### Phase 3 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P3-01 | Save `wss://` URL and token | Saved message, field cleared, Keychain label shown | | |
| P3-02 | Test Connection through tunnel | `Connected: `<user agent> | | |
| P3-03 | Invalid URL and plain `ws://` remote URL | Exact rejection messages, URL restored | | |
| P3-04 | Wrong token | `The server rejected the credential.`, then recovery | | |
| P3-05 | Missing token | `Save a server credential before testing the connection.` and `Server address saved. Add a credential to connect.` | | |
| P3-06 | Save with existing credential | `Server address saved.`, credential kept, connection works | | |
| P3-07 | Remove Credential affects extension | Extension error, then works after saving token again | | |
| P3-08 | Token absent from preferences (optional, Simulator) | URL in plist, token not found | | |
| P3-09 | Keychain persistence on device | Survives relaunch and restart; credential removed explicitly before uninstall | | |

---

## Phase 4: Test all 8 App Intents from Shortcuts

Goal: run every App Intent by hand from the Shortcuts app, with the exact parameter titles, and record its dialog, output properties, and error cases. These scratch shortcuts are not the five voice Shortcuts from Phase 5.

### Parameter and output reference

| Action | Parameters (exact titles) | Output | Dialog / acknowledgment text from the code |
|---|---|---|---|
| List Codex Threads | `Project Filter` (optional) | List of Codex Thread entities (`Thread ID`, `Name`, `Working Directory`, `Preview`) | `N Codex threads found.` or `No Codex threads found.` |
| Start Codex Thread | `Working Directory`, `Model` (optional) | Codex Thread entity | `Started Codex thread <displayName>.` |
| Send Codex Prompt | `Thread`, `Prompt` | Codex Turn Submission entity (`Thread ID`, `Turn ID`, `Delivery Status`, `Message`, `Reconciled`) | `Task submitted.` / `Delivery is uncertain. Check status before retrying.` / `Codex rejected the prompt: <message>` / `Prompt not sent: <message>` |
| Get Codex Status | `Thread` | Codex Status entity (12 properties, listed in P4-10) | `Codex is idle.` / `Codex is working.` / approval and input messages / reconciliation message |
| Get Codex Response | `Thread`, `Turn ID` (optional) | Response text (String) | `Response ready.` / `Codex is still working.` / `The turn failed: <error>` / `This thread has no turns yet.` / `No response text yet.` |
| Steer Codex Turn | `Thread`, `Active Turn ID`, `Instructions` | Acknowledgment (String) | `Steering instructions delivered.` |
| Interrupt Codex Turn | `Thread`, `Active Turn ID` | Acknowledgment (String) | `Interrupt requested.` |
| Execute Codex RPC | `Method`, `JSON Parameters` | JSON response text (String) | `RPC completed.` |

### Scratch shortcut helper (use for every test in this phase)

1. Open `Shortcuts` and tap `+` in the top right.
2. Tap the action search field, type the action title exactly as written in the reference table, and tap the result. The action appears in the editor.
3. Tap each parameter field and fill it. For a `Thread` parameter, tap the field and Shortcuts lists Codex threads from the configured server; search or scroll, then tap the thread. The thread's `Working Directory` appears as the subtitle. If the picker is empty, check the saved configuration and that the server runs.
4. To read values, add a `Show Result` action after the intent: search for `Show Result`, add it, tap its input field, and pick the previous action's output. For a specific property, add a `Text` action, tap its field, use the variable button above the keyboard to insert the intent's output, then tap the inserted token and pick a property such as `Turn ID` or `Delivery Status`. Add `Show Result` on the `Text` action.
5. Tap the play button at the bottom of the editor to run. Read the dialog and the Show Result card. Tap the play button again to repeat.
6. Name each scratch shortcut with its test ID so you can find it later, for example `T4 Send`.

When an intent throws an error, Shortcuts stops the shortcut and shows the error message as text. Record that exact message.

### P4-01 Create a safe test workspace

Run on the Mac:

```sh
mkdir -p "$HOME/codex-connector-sandbox/demo"
echo "$HOME/codex-connector-sandbox/demo"
```

Expected: the second line prints `~/codex-connector-sandbox/demo`. Use that printed path as `Working Directory` in every test here. Codex runs with this Mac folder as its working directory, so nothing touches your repositories. Phase 11 deletes it.

### P4-02 List Codex Threads

Create a scratch shortcut with only `List Codex Threads`, leave `Project Filter` blank, and run it.

Expected: `No Codex threads found.` on a fresh Codex home, or `N Codex threads found.` where N is the number of persisted threads on the server. The output is a list of Codex Thread entities; `Show Result` shows each title and working directory. Record the dialog and the list.

### P4-03 Start Codex Thread in the sandbox directory

Create a scratch shortcut with `Start Codex Thread`.

1. Leave `Model` blank.
2. Set `Working Directory` to `~/codex-connector-sandbox/demo`.
3. Add a `Text` action showing `Thread ID`, `Name`, `Working Directory`, `Preview`, and `Show Result` on it.
4. Run the shortcut.

Expected: dialog `Started Codex thread demo.` (a new thread with no preview uses the folder name as its display name; record the exact text). Output shows a `Thread ID` such as `01a27c5e-4dec-70d2-8755-9f7a13354dcc`, `Working Directory` equal to the sandbox path, and `Name` = `demo`. If `Preview` is empty, record that. Copy the `Thread ID` into your evidence notes and call this thread the demo thread.

### P4-04 List Codex Threads with Project Filter

Run the P4-02 scratch shortcut again, this time setting `Project Filter` to `~/codex-connector-sandbox/demo`. Run it with the filter, then clear the filter and run once more.

Expected: the filtered run returns a smaller count that includes the demo thread, because the intent sends the filter as the `cwd` parameter of `thread/list`. The blank run includes it too. If the filtered run returns zero, record the count and treat the filter behavior as a server-version finding.

### P4-05 Start Codex Thread with an explicit Model (optional)

This test needs a valid model identifier. Create a scratch shortcut with `Execute Codex RPC`, `Method` = `model/list`, `JSON Parameters` = `{}`, and run it. Read the returned JSON for model IDs (values near `"id"` or `"model"`). Then create `Start Codex Thread` with `Working Directory` = the sandbox path and `Model` set to one of those IDs, and run it.

Expected: `Started Codex thread <displayName>.` with a new `Thread ID` and the model accepted. If the server rejects the model name, record its message and mark the optional test BLOCKED. Do not guess model names in later runs.

### P4-06 Send Codex Prompt acknowledges a new turn

Create a scratch shortcut with `Send Codex Prompt`.

1. `Thread`: tap the field and pick the demo thread from P4-03.
2. `Prompt`: type `Reply with the single word: ready`. Do not use dictation here; typed text isolates the intent.
3. Add a `Text` action with `Turn ID`, `Delivery Status`, `Message`, `Reconciled`, and `Show Result`.
4. Run the shortcut.

Expected: dialog `Task submitted.` Output: `Delivery Status` = `acknowledged`, `Turn ID` = a new turn ID (save it as the ready turn ID), `Message` = `Prompt delivered.`, `Reconciled` = false. The intent returns after Codex acknowledges `turn/start`; the turn runs on the server after the connection closes.

### P4-07 Send Codex Prompt rejects an empty prompt

Run `Send Codex Prompt` against the demo thread with `Prompt` set to a single space character (Shortcuts may refuse a fully blank parameter).

Expected: dialog `Prompt not sent: The prompt is empty.` and `Delivery Status` = `failed`, `Message` = `The prompt is empty.`, `Turn ID` empty. No new turn appears in the thread.

### P4-08 Send Codex Prompt refuses a second prompt during an active turn

1. Start a long turn on the demo thread. Send this prompt with `Send Codex Prompt`:
   `Count from 1 to 400. Write each number on its own line in your final reply. Do not use tools.`
2. Record the `Turn ID` from `Task submitted.`
3. Immediately run `Send Codex Prompt` on the same thread with `Prompt` = `Second prompt while busy`. Expect this step to finish in a second or two while the first turn still runs.

Expected: `Delivery Status` = `failed`, `Message` = `A turn is already active. Steer it or wait before sending another prompt.`, dialog `Prompt not sent: A turn is already active. Steer it or wait before sending another prompt.`, `Turn ID` empty. The thread keeps only the first new turn. If the first turn finished before the second send (the second prompt gets `acknowledged`), repeat with prompt L2 from Phase 5, which runs longer. Record which outcome occurred.

Let the long turn finish, or stop it with `Interrupt Codex Turn` after P4-14.

### P4-09 Get Codex Status

Create a scratch shortcut with `Get Codex Status`, set `Thread` to the demo thread, and add a `Text` action with all twelve properties: `Thread ID`, `Thread Name`, `State`, `Active Turn ID`, `Latest Turn ID`, `Latest Turn Status`, `Waiting On Approval`, `Waiting On User Input`, `Error Message`, `Pending Operation State`, `Pending Operation Turn ID`, `Pending Operation Message`. Add `Show Result` on the text, then run.

Expected once the ready turn has completed: dialog `Codex is idle.` `State` = `idle`, `Active Turn ID` empty, `Latest Turn ID` = the ready turn ID, `Latest Turn Status` = `completed`, `Waiting On Approval` = false, `Waiting On User Input` = false, `Error Message` empty, `Pending Operation State` empty (no receipt is pending). While a long turn runs, `State` = `active`, `Active Turn ID` = the running turn ID, and the dialog reads `Codex is working.` Record both states if you can.

### P4-10 Get Codex Response for the latest turn and a named turn

Create a scratch shortcut with `Get Codex Response`, `Thread` = demo thread, and leave `Turn ID` blank. Run it after the ready turn completes.

Expected: dialog `Response ready.` and output text `ready` (the final agent message). Run the same shortcut with `Turn ID` set to the saved ready turn ID; expected the same text and dialog. Then set `Turn ID` to `00000000-0000-0000-0000-000000000000` and run.

Expected for the unknown turn ID: Shortcuts stops with `That Codex turn was not found in the thread.`

### P4-11 Get Codex Response while working and on an empty or failed turn

1. Send the 1-to-400 counting prompt, then immediately run `Get Codex Response` (blank `Turn ID`). Expected: dialog `Codex is still working.` and empty output text, because the final answer does not exist yet.
2. Create a second scratch thread with `Start Codex Thread` in the sandbox folder and run `Get Codex Response` on it with no turns. Expected: dialog `This thread has no turns yet.`
3. Optional failed-turn case: use `Interrupt Codex Turn` (P4-14) on a running turn, then run `Get Codex Response`. Expected: empty text and dialog `No response text yet.` A turn with a server error message shows `The turn failed: <error>`.

Record which dialogs appeared.

### P4-12 Steer Codex Turn on an active turn

1. Send the 1-to-400 counting prompt to the demo thread with `Send Codex Prompt` and save the `Turn ID`.
2. Quickly create a scratch shortcut with `Steer Codex Turn`: `Thread` = demo thread, `Active Turn ID` = the running turn ID, `Instructions` = `Stop counting at 50 and add a line that says steered.`
3. Run it.

Expected: dialog and output `Steering instructions delivered.` `Active Turn ID` must be the turn currently in progress. If the count finished first, the server returns an error about the active turn ID; resend the long prompt and rerun faster. Check the thread afterwards in the desktop Codex client or with `thread/read` (P4-16) and record whether the steering text and the changed behavior appear.

### P4-13 Steer Codex Turn with a wrong turn ID and empty instructions

1. Run `Steer Codex Turn` against the demo thread with `Active Turn ID` = the completed ready turn ID (not the active turn). Expected: Shortcuts shows the server's error, shaped like `expected active turn id <active id> but found <given id>`; record the exact text. The turn keeps running unchanged.
2. Run `Steer Codex Turn` with an actively running turn ID and `Instructions` set to a single space. Expected: Shortcuts stops with `Steering instructions are empty.` and the turn keeps running.

### P4-14 Interrupt Codex Turn on an active turn

1. Send the 1-to-400 counting prompt again and save the `Turn ID`.
2. Quickly create a scratch shortcut with `Interrupt Codex Turn`: `Thread` = demo thread, `Active Turn ID` = the running turn ID.
3. Run it.

Expected: dialog and output `Interrupt requested.` The message confirms the request, not that the turn stopped. Wait two seconds, run `Get Codex Status`, and confirm `State` = `idle`, `Latest Turn Status` = `interrupted`, and `Active Turn ID` empty. `Get Codex Response` for the latest turn shows dialog `No response text yet.` with empty text. Record the status before and after.

### P4-15 Interrupt Codex Turn on an idle thread

Run `Interrupt Codex Turn` on the demo thread with `Active Turn ID` = the completed ready turn ID.

Expected: Shortcuts shows the server error `no active turn to interrupt` (the message recorded in `Docs/validation.md`). No turn changes state.

### P4-16 Execute Codex RPC with an allowlisted method

Create a scratch shortcut with `Execute Codex RPC`, `Method` = `thread/read`, `JSON Parameters` = `{"threadId":"<demo thread ID>","includeTurns":true}`, and add `Show Result`.

Expected: dialog `RPC completed.` The output is a JSON object string with a `thread` field holding the demo thread: its `id`, `turns`, and item arrays. Record the first part of the JSON and check that the turn IDs from P4-06 appear inside. JSON parameter field tips: type the object on one line, with straight double quotes, and replace `<demo thread ID>` with the real ID.

The allowlist accepts only these methods: `thread/list`, `thread/read`, `thread/turns/list`, `thread/items/list`, `thread/loaded/list`, `thread/goal/get`, `thread/attachment/list`, `threadSection/list`, `model/list`, `modelProvider/list`, `mcpServerStatus/list`.

### P4-17 Execute Codex RPC rejects a disallowed method

Run `Execute Codex RPC` with `Method` = `thread/delete` and `JSON Parameters` = `{"threadId":"<demo thread ID>"}`.

Expected: Shortcuts stops with `The RPC method thread/delete is not on the allowlist.` The intent rejects the call before opening a connection. To prove the check runs before any network traffic, stop the Codex server (or turn on Airplane Mode on the device) and run it again; the same message must appear. Restart the server or network and confirm nothing was deleted.

### P4-18 Execute Codex RPC validates JSON parameters

Run `Execute Codex RPC` with `Method` = `thread/list` and then each `JSON Parameters` value below:

| JSON Parameters value | Expected error |
|---|---|
| `{"bad"` (unterminated) | `JSON parameters are invalid: The value is not valid JSON.` |
| `[]` | `RPC parameters must be a JSON object.` |
| `"hello"` | `RPC parameters must be a JSON object.` |
| blank | Treated as `{}`; expect `RPC completed.` with a JSON thread list, or the server's validation message. Record which. |

### Phase 4 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P4-02 | List Codex Threads, blank filter | Count dialog and entity list | | |
| P4-03 | Start Codex Thread in sandbox | `Started Codex thread demo.`, Thread ID present | | |
| P4-04 | List Codex Threads with filter | Filtered count includes demo thread | | |
| P4-05 | Start with explicit Model (optional) | Thread starts with chosen model | | |
| P4-06 | Send Codex Prompt | `Task submitted.`, `acknowledged`, Turn ID present | | |
| P4-07 | Empty prompt | `Prompt not sent: The prompt is empty.` | | |
| P4-08 | Second prompt during active turn | `failed`, active-turn message, no second turn | | |
| P4-09 | Get Codex Status | `idle` / `completed` fields and dialog | | |
| P4-10 | Get Codex Response latest, named, unknown turn | `ready`, `ready`, turn-not-found error | | |
| P4-11 | Response while working, empty thread, interrupted turn | `Codex is still working.`, `This thread has no turns yet.`, `No response text yet.` | | |
| P4-12 | Steer Codex Turn active | `Steering instructions delivered.`, thread reflects steering | | |
| P4-13 | Steer wrong ID and empty instructions | Server turn-ID error, `Steering instructions are empty.` | | |
| P4-14 | Interrupt active turn | `Interrupt requested.`, status `interrupted` | | |
| P4-15 | Interrupt idle thread | `no active turn to interrupt` | | |
| P4-16 | Execute Codex RPC `thread/read` | `RPC completed.`, JSON contains thread and turns | | |
| P4-17 | Execute Codex RPC `thread/delete` | Not-on-allowlist error, rejected offline | | |
| P4-18 | Execute Codex RPC bad JSON | Exact parameter errors, blank treated as `{}` | | |

---

## Phase 5: End-to-end acceptance test with the five Shortcuts

Goal: select a thread, dictate a prompt, compile it on device, submit it, disconnect, retrieve status and result, then steer and interrupt the same turn.

### P5-01 Build the five Shortcuts

Build `Select Codex Thread` first, then `Talk to Codex`, `Codex Status`, `Steer Codex`, and `Interrupt Codex` by following `Shortcuts/README.md` on the Apple Intelligence device. Use the exact shortcut names, because `Run Shortcut` calls `Select Codex Thread` by name.

- If `Shortcuts/` contains exported `.shortcut` files when you test, AirDrop or open each file on the device and tap `Add Shortcut`; exports may not exist in the repository yet.
- `Talk to Codex` and `Codex Status` need the `Use Model` action with the `On-Device` model and the text of `Prompts/compiler.md` (version 1) or `Prompts/summarizer.md` (version 1) pasted into the prompt field.
- Keep the shortcuts audio-only. Approvals stay in Codex.

Expected: five shortcuts with exact names in the Shortcuts library, and the Codex Connector actions appear in action search. Record a screenshot of the library and one editor screenshot per shortcut.

Practical tip: `Talk to Codex`, `Steer Codex`, and `Interrupt Codex` call `Select Codex Thread` without input, so each asks you to dictate a thread name first. To skip that second dictation, pin the demo thread in the shortcut editor as described under "Thread resolution options" in `Shortcuts/README.md`. Test one shortcut each way and record which you used.

### Long-running task prompts

Use one of these whenever a test needs a turn that stays active long enough to steer or interrupt:

- `L1`: `Count from 1 to 400. Write each number on its own line in your final reply. Do not use tools.`
- `L2`: `Create a file named count.txt in the working directory. Append the numbers 1 through 100, one per line, using a separate shell command for each line. Do not use loops, scripts, or a single command that writes multiple lines.`

`L1` produces a long final answer. `L2` produces many shell commands and a checkable file. If your Codex model finishes either task before you can steer, record the finish time and raise the count.

### P5-02 Select Codex Thread by name, by Thread ID, and with no match

1. Create a scratch wrapper shortcut with `Run Shortcut` set to `Select Codex Thread`, then `Show Result`. Run it and, when asked for a thread, say `demo`.
2. Set the `Run Shortcut` action's Input to `Text` with the demo thread's ID typed in, run again, and confirm it skips dictation and returns the thread.
3. Run again with input text `no-such-thread-xyz`.

Expected: steps 1 and 2 return one Codex Thread entity showing name and working directory. Step 3 speaks `No Codex thread matches no-such-thread-xyz.` and stops. Record all three.

### P5-03 Talk to Codex delivers a short spoken prompt

1. Open `Talk to Codex` in the Shortcuts app and tap play.
2. When dictation starts, say: `Reply with the single word ready and do not use any tools.`
3. `Select Codex Thread` then asks for a thread name. Say: `demo`.
4. Watch the screen for the On-Device compile and the send.
5. Listen for the result and note the elapsed time from the end of dictation to the spoken result.

Expected: the prompt goes through `Use Model` with the compiler template, then `Send Codex Prompt` returns `acknowledged`, and Shortcuts speaks `Task submitted.` If the delivery status comes back `ambiguous`, the shortcut speaks `Delivery uncertain. Check status before retrying.` and does not resend. Record the spoken text and what you observed on screen.

### P5-04 Compiled prompt preserves the request

Run `Talk to Codex` in the editor with a temporary `Show Result` on the `promptToSend` variable (or read the user message in the desktop Codex thread afterwards). Use a multi-part spoken request:

`Create a script called greet dot py in the working directory. It should ask for a name, print hello followed by the name, and exit with code 1 if the name is empty. Use no third party libraries. Don't create any other files.`

Expected: the compiled prompt keeps every requirement (file name, input, output format, exit code 1 on empty input, no third-party libraries, no extra files) and adds no new requirements. It may add Markdown structure and backticks. Remove the temporary `Show Result` afterwards. Record the raw transcript and compiled prompt. Phase 10 scores this systematically.

### P5-05 Codex Status and Get Codex Response speak or return the result

After the P5-03 turn completes, run `Codex Status` (say `demo` when asked for the thread). Then run a scratch shortcut with `Get Codex Response` on the demo thread to check the raw text.

Expected: `Codex Status` speaks a short summary of the idle thread with the result. `Get Codex Response` returns `ready` with dialog `Response ready.` Record the spoken summary text and the raw response.

### P5-06 Disconnect, then retrieve status and response later

1. Run `Talk to Codex` with the 1-to-400 counting prompt `L1`.
2. After `Task submitted.`, leave Shortcuts: swipe up to the Home Screen. Optionally swipe the Shortcuts app away in the app switcher.
3. Wait 15 seconds. Reopen Shortcuts and run `Codex Status` (thread `demo`). Wait for the turn to finish, then run `Codex Status` again and `Get Codex Response` on the demo thread.

Expected: while the turn runs, the status summary says Codex is working and shows no final result. After the turn completes, the summary reports the finished state and the response text contains the count. Confirm the first check happened after the Shortcuts app and its network connection were gone. Record screenshots and timestamps.

### P5-07 Steer Codex on the same turn

1. Run `Talk to Codex` with prompt `L2`.
2. As soon as Shortcuts speaks `Task submitted.`, run `Steer Codex`. Say `demo` for the thread name.
3. When `Steer Codex` asks for instructions, say: `Stop after 20 lines, add a final line that says steered, and do not create any more lines.`

Expected: `Steer Codex` reads `Active Turn ID` from `Get Codex Status`, sends the instructions, and speaks `Steering instructions delivered.` Wait for the turn to finish. Check `count.txt` on the Mac with:

```sh
wc -l "$HOME/codex-connector-sandbox/demo/count.txt"
tail -3 "$HOME/codex-connector-sandbox/demo/count.txt"
```

Record whether the file stops near 20 lines and contains `steered`. Codex may apply steering with some delay, so record the line count and whether the steering text appears in the thread. If the turn finished before you steered, `Steer Codex` shows the server error about the active turn ID; rerun faster.

### P5-08 Interrupt Codex on the same turn

1. Run `Talk to Codex` with prompt `L2` (delete `count.txt` first so the result is clear).
2. After `Task submitted.`, run `Interrupt Codex`. Say `demo` when asked for the thread name.

Expected: `Interrupt Codex` finds an `Active Turn ID`, sends the interrupt, and speaks `Interrupt requested.` Then run `Codex Status` and confirm `Latest Turn Status` is `interrupted` and `Active Turn ID` is empty. `Get Codex Response` shows no final text. Record the status before and after the interrupt. If the turn completed first, the shortcut speaks `Codex has no active turn to interrupt.`; rerun faster.

### P5-09 Steer and Interrupt with no active turn

On the idle demo thread, run `Steer Codex`. Expected spoken text: `Codex has no active turn to steer.` Run `Interrupt Codex`. Expected spoken text: `Codex has no active turn to interrupt.` Neither shortcut sends an RPC.

### P5-10 Pin a thread in the editor (optional variant)

In `Talk to Codex`, replace the `Run Shortcut` step with a `Thread` parameter picked directly in the editor, as described in `Shortcuts/README.md`. Run it. Expected: one dictation (the task) instead of two, and the same delivery flow. Record which shortcut variants you pinned.

### Phase 5 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P5-01 | Five Shortcuts built with exact names | Five shortcuts present, actions in search | | |
| P5-02 | Select Codex Thread by name, ID, no match | Entity returned twice, then `No Codex thread matches...` | | |
| P5-03 | Talk to Codex short prompt | Compiled, `acknowledged`, `Task submitted.` | | |
| P5-04 | Compiled prompt requirements | All requirements kept, nothing invented | | |
| P5-05 | Codex Status and Get Codex Response | Spoken summary and `ready` | | |
| P5-06 | Disconnect and retrieve later | Working status, then completed result | | |
| P5-07 | Steer Codex on active turn | `Steering instructions delivered.`, steering visible | | |
| P5-08 | Interrupt Codex on active turn | `Interrupt requested.`, status `interrupted` | | |
| P5-09 | Steer and Interrupt with no active turn | `Codex has no active turn to steer.` / `...interrupt.` | | |
| P5-10 | Pinned thread variant (optional) | One dictation, same flow | | |

---

## Phase 6: Detached execution and reconnection (P0)

Goal: prove that a prompt submitted from the phone returns promptly with an acknowledgment, keeps running on the Mac after the app and Shortcut close, can be retrieved later, and shows up in the desktop Codex client.

### P6-01 Submit a long task and confirm the intent returns before the task finishes

1. Note the time. Run `Talk to Codex` with prompt `L1` or `L2`.
2. As soon as you hear `Task submitted.`, note the time again and run `Codex Status` on the same thread right away.

Expected: the `Send Codex Prompt` step returns an acknowledgment within a few seconds of dictation ending, while the server turn is still running. `Codex Status` shows the thread as active or working. Record both times in seconds and the `Turn ID` (from the scratch `Send Codex Prompt` shortcut or `Get Codex Status` `Latest Turn ID`).

### P6-02 Close the app and the Shortcut, then wait

1. Swipe up to the Home Screen. In the app switcher, swipe the Shortcuts app and the Codex Connector app away to close them.
2. Lock the phone or leave it alone for 30 to 60 seconds. Keep the Mac, server, and tunnel running.

Expected: closing the apps does not stop the turn. The server window stays quiet or shows normal Codex activity.

### P6-03 Reconnect with Codex Status and Get Codex Response

After the wait, reopen Shortcuts and run `Codex Status` with the same thread. If the turn still runs, wait and run it again. Then run `Get Codex Response` on the thread (and optionally with the `Turn ID` from P6-01).

Expected: the connector opens a fresh connection, reads the thread, and reports the current state. When the turn finishes, the spoken summary reports the finished state and the response text contains the full answer or the outcome of `L2`. For `L2`, verify the file on the Mac:

```sh
wc -l "$HOME/codex-connector-sandbox/demo/count.txt"
head -3 "$HOME/codex-connector-sandbox/demo/count.txt"
tail -3 "$HOME/codex-connector-sandbox/demo/count.txt"
```

Record the final `State`, `Latest Turn Status`, response length, and a screenshot of the final output.

### P6-04 The same server process served the whole test

In a Mac Terminal window, run before and after P6-01 to P6-03:

```sh
lsof -nP -iTCP:45123 -sTCP:LISTEN
```

Expected: the same PID and process before and after. The connector never starts a server of its own. Record both outputs.

### P6-05 Desktop Codex client sees the same thread

1. Open the Codex desktop app on the same Mac and make sure it is signed into the same account and uses the same Codex home (`~/.codex`).
2. Find the demo thread in its thread list or history. It may be grouped under the working directory `~/codex-connector-sandbox/demo`. Use the thread name, preview, or `Thread ID` to identify it.
3. Open the thread.

Expected: the thread appears with the full turn history, including the prompt sent from the phone and the `L1` or `L2` result. If the client does not show it, record FAIL (P0) with the desktop app version and whether the thread appears after a restart.

### P6-06 Desktop Codex client can interact with the same thread

1. In the desktop client, on the idle demo thread, send: `Reply with the single word desktop-ok`.
2. Wait for the desktop client to finish the turn.
3. On the phone, run `Get Codex Response` on the demo thread.

Expected: the phone returns `desktop-ok`. If your desktop client lets you interrupt a running turn, also test the reverse: start `L1` from the phone, interrupt it from the desktop, then confirm the phone's `Codex Status` reports `Latest Turn Status` = `interrupted`. Record both directions.

### P6-07 Mobile can send again after desktop activity

Send a follow-up from the phone on the same thread (`Send Codex Prompt` with `Reply with the single word mobile-ok`), then read it back from both the phone and the desktop client.

Expected: `Task submitted.`, the phone returns `mobile-ok`, and the desktop client shows the new turn. Record.

### Phase 6 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P6-01 | Prompt returns promptly with acknowledgment | `Task submitted.` while turn still active | | |
| P6-02 | Apps closed while turn runs | Turn continues on the Mac | | |
| P6-03 | Reconnect and retrieve result | Correct final status and response | | |
| P6-04 | Same server process throughout | Same PID on port 45123 | | |
| P6-05 | Desktop client sees the thread | Thread and history visible | | |
| P6-06 | Desktop interacts with the thread | Desktop reply visible on phone; desktop interrupt reflected | | |
| P6-07 | Phone sends after desktop activity | New turn visible on both | | |

**P0 gate:** P6-01 through P6-05 must all pass before release.

---

## Phase 7: Ambiguous delivery and duplicate prevention (P0)

Goal: cut the network at an uncertain moment during a send, confirm the connector reports uncertainty instead of guessing, confirm it never sends a second turn on its own, and confirm `Get Codex Status` reconciles from the server without resubmitting.

Background from the code: `Send Codex Prompt` stores a receipt containing only the operation ID, thread ID, pre-submit turn IDs, and timestamp before it calls `turn/start`. It sends the operation ID as `clientUserMessageId`. When the connection fails or times out after transmission, the client reconnects and looks for a new turn whose user message carries that ID. A match returns `acknowledged` with `Reconciled` = true. Any other outcome returns `ambiguous`, keeps the receipt, and sends nothing again. A failure before the prompt leaves the phone returns `failed` with `Prompt not sent: ...` and no receipt.

### P7-01 Baseline: a normal send adds exactly one turn

1. Use a scratch shortcut with `Send Codex Prompt` pinned to the demo thread and `Prompt` = `Reply with the single word baseline-ok`, plus a `Text` action showing `Turn ID`, `Delivery Status`, `Message`, `Reconciled`.
2. Count the turns before and after with `Execute Codex RPC` (`Method` = `thread/read`, `JSON Parameters` = `{"threadId":"<demo thread ID>","includeTurns":true}`) or by counting user messages in the desktop client.
3. Run the send.

Expected: `acknowledged`, one new turn, count increases by exactly one. This is your comparison baseline.

### P7-02 Simulate the uncertain moment by cutting the device network

Use the scratch send shortcut from P7-01 with a distinctive prompt: `Reply with the single word ambiguous-test-1`.

Method A (device, Airplane Mode or Control Center):

1. Open the scratch shortcut in the editor with the prompt ready.
2. Tap play and, at the same moment, pull down Control Center and turn on Airplane Mode (or tap the Wi-Fi and Cellular buttons off). Practice the timing once on a throwaway prompt.
3. Wait. The shortcut can take up to about 30 seconds to finish because the connect timeout is 8 seconds and the request timeout is 15 seconds.
4. Record the result: `Delivery Status`, `Message`, `Reconciled`, `Turn ID`, and the dialog text.

Method B (more repeatable, Cloudflare quick tunnel only):

1. Find the tunnel process: `pgrep -x cloudflared`
2. Note the turn count before the send.
3. Tap play on the send shortcut, then immediately run in Terminal: `kill -STOP <pid>` (freezes the tunnel without closing it).
4. Wait for the shortcut to finish (up to about 25 seconds). Record the result.
5. Thaw the tunnel: `kill -CONT <pid>`.

Method C (Tailscale Serve or any tunnel, Mac Wi-Fi off): tap play, then turn off the Mac's Wi-Fi from the menu bar so the tunnel path dies while the loopback server stays up. Turn Wi-Fi back on after the shortcut finishes.

Expected for all methods: exactly one of these outcomes, each acceptable:

- `Delivery Status` = `ambiguous`, dialog `Delivery is uncertain. Check status before retrying.` The client could not determine whether the prompt arrived.
- `Delivery Status` = `acknowledged` with `Reconciled` = true and a `Turn ID`. The network returned before reconciliation finished, and the client confirmed the turn by operation ID.
- `Delivery Status` = `failed` with `Message` starting `Prompt not sent:` when the cut happened before the prompt was transmitted. In this case the prompt never reached the server.

Record which outcome you observed. If the shortcut hangs past 45 seconds, record a FAIL with a screen recording. Then restore the network or thaw the tunnel.

### P7-03 Simulate the uncertain moment by cutting the tunnel right after sending

Repeat P7-02 using the other cut method when your tunnel allows it: stop the quick tunnel with Control+C in its Terminal window right after tapping play, or use Method B or C. The Mac server stays up and keeps running the turn if it received one.

Expected: the same three acceptable outcomes as P7-02. With a quick tunnel, restarting gives a new hostname, so update the app's saved URL (save the new `wss://` URL) before the reconnect step. A named Cloudflare Tunnel or Tailscale Serve keeps the same URL, which makes the reconnect step direct.

### P7-04 Do not resend; run Get Codex Status

Do not tap play on the send shortcut again. Restore the network or tunnel URL, then run `Get Codex Status` on the demo thread and view `State`, `Active Turn ID`, `Latest Turn ID`, `Latest Turn Status`, `Pending Operation State`, `Pending Operation Turn ID`, `Pending Operation Message`.

Expected:

- If the prompt reached the server: the dialog reads `Codex confirmed the earlier prompt was delivered.`, `Pending Operation State` = `acknowledged`, and `Pending Operation Turn ID` holds the turn ID. The receipt is cleared, so a later `Get Codex Status` returns an empty `Pending Operation State`.
- If the result in P7-02 was already `acknowledged`, there is no receipt, `Pending Operation State` is empty, and the status shows the turn normally.
- If the prompt never reached the server: `Pending Operation State` stays `ambiguous`, `Pending Operation Message` = `Delivery is uncertain. Check status before retrying.`, and no new turn exists. The connector keeps the receipt and still sends nothing.

Record the status fields and dialog for the case you observed.

### P7-05 Confirm no duplicate turn

Count turns again with `thread/read` through `Execute Codex RPC` or in the desktop client, and compare with the count from before the send.

Expected: the count increased by one or zero, never two. Search the thread for the prompt text `ambiguous-test-1` and count its user messages: one if delivered, zero if not. Record the before count, after count, and the number of matching user messages. This is the core PASS criterion for the phase.

### P7-06 Check Status reconciles without resubmitting

If P7-04 reported `acknowledged`: run `Get Codex Status` two more times and count turns after each run.

Expected: turn count stays the same, and no new user message appears. Reconciliation only reads. The dialog keeps reporting the thread state, and `Pending Operation State` stays empty because the receipt was cleared.

If P7-04 reported `ambiguous`: run `Get Codex Status` two more times. Expected: still `ambiguous`, still no new turn, turn count unchanged. The connector never converts an unknown outcome into a resend.

### P7-07 Undelivered prompt with an `ambiguous` pending state

This test covers the case where the prompt never reached the server and the receipt stays `ambiguous`.

1. With the tunnel down (or Airplane Mode on for the device), run the send shortcut with prompt `Reply with the single word ambiguous-test-2` through a path that lets the connection open and the request transmit, then die (use P7-02 Method B or C). If the result is `failed` with `Prompt not sent:`, the cut happened too early and no receipt exists; repeat until you get `ambiguous`.
2. Restore the network and run `Get Codex Status`.

Expected: if no matching turn exists on the server, the status keeps `Pending Operation State` = `ambiguous` and no new turn appears. The connector has no automatic way to clear a receipt for a prompt that never arrived. To send again, confirm in the thread (via `Get Codex Status` and `thread/read`) that the earlier prompt is absent, then deliberately run `Send Codex Prompt` with a new prompt. The new send replaces the stored receipt for that thread. Record the old pending state, the confirmation that no turn existed, and the deliberate resend with its single new turn.

### P7-08 Record the P0 decision

Write one paragraph in Evidence: which cut method you used, the delivery status and result, whether reconciliation succeeded, turn counts before and after, and whether any duplicate appeared (yes or no).

### Phase 7 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P7-01 | Baseline normal send | `acknowledged`, turn count +1 | | |
| P7-02 | Network cut during send | `ambiguous`, `acknowledged` (reconciled), or `failed` with `Prompt not sent:` | | |
| P7-03 | Tunnel cut after sending | Same acceptable outcomes | | |
| P7-04 | Status without resending | Confirms delivered or stays `ambiguous`; never resends | | |
| P7-05 | Duplicate check | Turn count +1 or 0, never +2; one or zero matching user messages | | |
| P7-06 | Repeated status checks | Turn count unchanged | | |
| P7-07 | Undelivered ambiguous receipt | Stays `ambiguous` honestly; deliberate resend adds one turn | | |
| P7-08 | P0 decision recorded | Written summary in Evidence | | |

**P0 gate:** P7-02 through P7-06 must pass, with no duplicate turn, before release.

---

## Phase 8: Approvals and blocked tasks (P0)

Goal: prove that a thread waiting for approval shows as blocked, `Send Codex Prompt` refuses new prompts with a clear message, the connector never answers approval requests on its own, the desktop Codex client can review and resolve the request, and status updates afterwards.

`Start Codex Thread` sends only `cwd` and an optional `model`. It does not send an approval policy or sandbox mode, so connector-created threads use the server defaults. Whether the defaults trigger approvals depends on your Codex version and configuration. This phase is environment-dependent: if you cannot produce a thread that requests approval, record BLOCKED and the reason, and treat the approval gate as unverified.

### P8-01 Establish an approval-capable thread

Try the paths in order and record which one gives you a thread that raises approval requests.

Path A, connector-created thread with default settings:

1. Use the demo thread created by `Start Codex Thread` in P4-03.

Path B, server started with an on-request approval policy (only if your CLI supports it):

1. Run `"$CODEX" app-server --help` and check for a `-c, --config` option.
2. Stop the server with Control+C in its Terminal window.
3. Restart it with the policy override:

```sh
"$CODEX" app-server \
  -c approval_policy="on-request" \
  --listen ws://127.0.0.1:45123 \
  --ws-auth capability-token \
  --ws-token-file "$HOME/.codex-connector/ws-token"
```

4. Verify the tunnel path still works with `Test Connection` in the app.
5. Create a new thread with `Start Codex Thread` in the sandbox folder and use it for this phase. Record whether this override changes the trigger behavior.

Path C, thread created in the desktop Codex client:

1. In the Codex desktop app, set the agent approval setting to the option that asks before commands run outside the workspace, or before commands in general. Labels vary by version; record what you chose and where.
2. Open the workspace `~/codex-connector-sandbox/demo`.
3. Start a new thread there and note its name or preview.
4. On the phone, run `List Codex Threads`, find that thread, and select it in the scratch shortcuts by its `Thread ID`. Check that `thread/list` includes desktop-created threads on your setup. If it does not, record that finding and mark the phase BLOCKED.

### P8-02 Trigger an approval request with a harmless out-of-workspace write

Send this prompt to the approval-capable thread with `Send Codex Prompt` (or `Talk to Codex`):

`Run this exact shell command and report its output: touch /tmp/codex-approval-outside-test.txt`

`/tmp` sits outside the thread workspace, so a workspace-write sandbox with on-request approvals asks for permission. If your setup asks for approval on a different kind of action, the same test works with this variant: `Run this exact shell command and report its output: touch ~/Documents/codex-approval-test.txt`. macOS privacy prompts for Documents can interfere, which is why `/tmp` is the first choice.

Expected: `Task submitted.` Wait about five seconds, then run `Get Codex Status`.

Outcome 1, approval requested: the status reports waiting for approval. Continue to P8-03.

Outcome 2, no approval requested and the turn completes or fails with a sandbox denial: your setup does not request approval by default. Check `ls -la /tmp/codex-approval-outside-test.txt` to see whether the command ran. Record the status and try Path B or Path C. If none trigger an approval, mark P8-03 through P8-08 BLOCKED (environment-dependent) with the server version, config, and desktop setting.

### P8-03 Status shows waiting for approval

Run `Get Codex Status` on the thread while the request is pending.

Expected: dialog `Codex is waiting for approval. Open Codex to review it.` `State` = `waitingOnApproval`, `Waiting On Approval` = true, `Active Turn ID` holds the running turn, and `Latest Turn Status` = `inProgress`. Record the screenshot and fields.

### P8-04 Send Codex Prompt is blocked while waiting for approval

While the status still shows waiting for approval, run `Send Codex Prompt` on the same thread with prompt `Reply with the single word blocked`.

Expected: `Delivery Status` = `failed`, `Message` = `This thread is waiting for approval in Codex. Open Codex to review it.`, dialog `Prompt not sent: This thread is waiting for approval in Codex. Open Codex to review it.`, `Turn ID` empty. No new turn appears in the thread. Record.

### P8-05 The connector never auto-approves

Run `Get Codex Status` and scratch `thread/read` checks two or three times over about 30 seconds while the approval stays pending. Then look at the desktop Codex client (or the Codex UI on the Mac that owns the thread).

Expected: the approval request is still pending and waits for a person. The status still reports `waitingOnApproval`. The command has not run: `ls -la /tmp/codex-approval-outside-test.txt` reports no such file. If the command ran or the approval disappeared without a person acting, record FAIL (P0). The connector records server approval, permission, and user-input requests and answers none of them.

### P8-06 Desktop Codex reviews and declines the request

1. In the desktop Codex client on the Mac, open the thread and find the pending approval for the `touch` command.
2. Decline the request.
3. On the phone, run `Get Codex Status` and `Get Codex Response` on the thread.

Expected: the command does not run (`ls -la /tmp/codex-approval-outside-test.txt` still reports no file). Status updates within a few seconds: `Waiting On Approval` = false, `State` = `idle` or `active` depending on whether Codex continues the turn, and `Latest Turn Status` moves to `completed`, `failed`, or `interrupted` once the turn ends. The phone never sent an approval decision. Record the desktop view, phone status, and file check.

### P8-07 Desktop Codex reviews and approves the request

1. Send the same `touch` prompt again from the phone with `Send Codex Prompt`. Wait for the status to show `waitingOnApproval` again.
2. In the desktop client, approve the request.
3. On the phone, run `Get Codex Status` once the turn ends, then `Get Codex Response`.

Expected: the command runs (create a fresh path if the file already exists from a retry), `ls -la /tmp/codex-approval-outside-test.txt` shows the file with the current time, status leaves `waitingOnApproval`, the turn reaches `completed`, and the response reports the command output. Record everything. Delete the test file in Phase 11.

### P8-08 Interrupt while waiting for approval declines the command

1. Send the `touch` prompt again (use a fresh file name such as `/tmp/codex-approval-outside-test-2.txt`) and wait for `waitingOnApproval`.
2. On the phone, run `Get Codex Status` to read `Active Turn ID`, then run `Interrupt Codex Turn` with that `Active Turn ID`.

Expected: `Interrupt requested.` The pending request ends without approval. Check `ls -la /tmp/codex-approval-outside-test-2.txt` (no file), then `Get Codex Status` and confirm `Waiting On Approval` = false, `Latest Turn Status` = `interrupted`, `State` = `idle`. This matches the recorded probe where `turn/interrupt` declined the pending command and ended the turn. The connector still never approves anything. Record.

### P8-09 Waiting for user input blocks submission (environment-dependent)

If you can make a thread wait for user input or clarification (for example a thread created in the desktop client that asks a clarifying question), run `Get Codex Status` while it waits.

Expected: dialog `Codex is waiting for your input. Open Codex to answer.` `State` = `waitingOnUserInput`, `Waiting On User Input` = true. `Send Codex Prompt` returns `failed` with `Message` = `This thread is waiting for input in Codex. Open Codex to answer it.` and dialog `Prompt not sent: This thread is waiting for input in Codex. Open Codex to answer it.` The connector leaves the question unanswered for Codex to resolve. If you cannot trigger this state, mark BLOCKED (environment-dependent) and note it.

### P8-10 Record the P0 decision

Write in Evidence: which setup path worked, the trigger prompt, each status field observed, how the desktop client resolved the request, and confirmation that the connector never approved anything. Do not release with this gate unverified or failed.

### Phase 8 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P8-01 | Approval-capable setup | A thread that requests approval when prompted | | |
| P8-02 | Trigger approval with harmless out-of-workspace write | `waitingOnApproval`, or documented default-denial behavior | | |
| P8-03 | Status while waiting | `waitingOnApproval`, dialog directs to Codex | | |
| P8-04 | Send blocked while waiting | `failed`, `This thread is waiting for approval in Codex. Open Codex to review it.` | | |
| P8-05 | No auto-approval | Request still pending, no file created | | |
| P8-06 | Desktop decline | No file, status updates, approval false | | |
| P8-07 | Desktop approve | File created, turn completes, status updates | | |
| P8-08 | Interrupt during approval | `Interrupt requested.`, no file, turn `interrupted` | | |
| P8-09 | Waiting for user input (environment-dependent) | `waitingOnUserInput`, send blocked with input message | | |
| P8-10 | P0 decision recorded | Written summary in Evidence | | |

**P0 gate:** P8-03 through P8-08 must pass on the supported setup, or the release stays blocked until the approval setup is validated.

---

## Phase 9: Security, privacy, lock state, cancellation, network transitions, and error handling

Goal: check the boundaries that unit tests cannot cover on real hardware. Record what the OS actually does for each case, and fail any case where a mutating action runs without authentication or sensitive text leaks onto the lock screen.

### P9-01 Locked device: read-only actions

Read-only actions are `List Codex Threads`, `Get Codex Status`, and `Get Codex Response`. The code marks them `requiresAuthentication`. `Get Codex Status` also reconciles any pending operation.

1. Unlock the phone, then lock it with the Side button.
2. From the lock screen, say `Hey Siri, run my <scratch Codex Status shortcut>` (or trigger your shortcut through Siri). Repeat for the List and Response shortcuts.
3. Record whether the shortcut runs, asks to unlock, or refuses. If it runs while locked, record what it returned.

Expected: the device applies the authentication policy for read-only intents. A refusal or unlock request is acceptable. Record the exact Siri wording and whether the shortcut needed the phone unlocked.

### P9-02 Locked device: mutating actions

Mutating actions are `Start Codex Thread`, `Send Codex Prompt`, `Steer Codex Turn`, `Interrupt Codex Turn`, and `Execute Codex RPC`. The code marks them `requiresLocalDeviceAuthentication`.

1. Count threads and turns first, and note whether `/tmp/codex-approval-locked.txt` exists.
2. Lock the phone.
3. Through Siri, try to run a scratch shortcut that calls `Start Codex Thread` in the sandbox folder, then one that calls `Send Codex Prompt` with `locked test` on the demo thread, then one that calls `Execute Codex RPC` with `thread/list` and `{}`. You can also try `Steer Codex Turn` and `Interrupt Codex Turn` against an active turn.
4. Unlock the phone and check `Get Codex Status`, the thread list, and the RPC `thread/read` output.

Expected: each mutating action refuses while the device is locked, or requires Face ID, Touch ID, or the passcode before running. No new thread, turn, or RPC result appears without local authentication. If any mutating action succeeds while locked without authentication, record FAIL (P0 security issue) with the exact steps and Siri wording.

### P9-03 Locked device: sensitive output stays off the lock screen

1. Send a prompt that makes the final answer a unique canary string: `Reply with exactly this text and nothing else: CANARY-7F3A-SECRET`. Wait for the turn to complete.
2. Lock the phone. If notifications or Siri suggestions show the result, note it.
3. From the lock screen, ask Siri to run your Codex Status/Response shortcut for the demo thread. Watch the lock screen and listen to what Siri says aloud.

Expected: the canary string does not appear on the lock screen, is not spoken aloud before authentication, and does not appear on a CarPlay display. Siri asks for the phone to be unlocked, or the action refuses. If the canary is spoken or displayed while locked, record FAIL (privacy issue) with a photo or recording of the lock screen. The canary is a harmless test string; do not repeat this test with real secrets.

### P9-04 Wrong credential after token rotation

1. Note the current token. On the Mac, rotate the token: stop the server, rerun the P0-03 commands to write a new token file, and restart the server with the P0-04 command. The app and shortcuts now hold the old token.
2. On the phone, run `Test Connection`. Expected: `The server rejected the credential.`
3. Run a scratch `List Codex Threads`. Expected: Shortcuts shows `The server rejected the credential.`
4. Save the new token in the app (`Save Configuration`) and rerun both. Expected: connection and list work again.

Record both phases. This confirms wrong credentials fail closed and the fix is a new saved token.

### P9-05 Server stopped

1. Stop the server with Control+C in its Terminal window. Confirm with `lsof -nP -iTCP:45123 -sTCP:LISTEN` (no output).
2. On the phone, run `Test Connection`. Expected: red status starting `Could not connect to Codex:` (a connection failure through the tunnel), or a tunnel error status such as `530`/`502`.
3. Run `List Codex Threads`, then `Send Codex Prompt` with `server stopped test`. Expected: the list shows the connection error; the send returns `failed` with dialog `Prompt not sent: Could not connect to Codex: ...` (or the tunnel/handshake error text). No receipt stays pending and no turn exists.
4. Restart the server with the P0-04 command and verify the app reconnects.

Expected: every action fails with a clear message within the timeouts (connect 8 seconds, request 15 seconds), no action hangs longer than about 30 seconds, and no prompt is delivered later when the server returns.

### P9-06 Tunnel down while the server runs

1. With the server running, stop the tunnel (Control+C for `cloudflared`, or `tailscale serve reset`, or turn off the phone's Tailscale VPN / Wi-Fi).
2. From the Mac, confirm `curl -i --max-time 5 http://127.0.0.1:45123/readyz` still returns 200. The server is healthy; only the path to the phone is gone.
3. On the phone, run `Test Connection` and `Get Codex Status`. Expected: connection or handshake errors, no success.
4. On the Simulator (still configured with `ws://127.0.0.1:45123`), run `Test Connection`. Expected: it still succeeds. That isolates the failure to the tunnel path.
5. Restart the tunnel, update the saved URL if the hostname changed, and confirm `Test Connection` succeeds on the phone.

Record the device error text and the Simulator success.

### P9-07 Malformed RPC JSON and disallowed RPC method on device

Repeat P4-17 and P4-18 on the device and record the exact error text:

- `Method` = `thread/delete`, `JSON Parameters` = `{"threadId":"<demo thread ID>"}`. Expected: `The RPC method thread/delete is not on the allowlist.` Run it once with the server stopped; the same error must appear.
- `Method` = `thread/list`, `JSON Parameters` = `{"bad"`. Expected: `JSON parameters are invalid: The value is not valid JSON.`
- `Method` = `thread/list`, `JSON Parameters` = `[]`. Expected: `RPC parameters must be a JSON object.`
- `Method` = `thread/list`, `JSON Parameters` = `{"limit":1}`. Expected: `RPC completed.` with a JSON object holding at most one thread.

### P9-08 Long thread name

1. Rename or create a thread in the desktop Codex client with a long name (about 200 characters, mixing words, numbers, and punctuation). If desktop rename is unavailable in your version, send a prompt whose first 60 characters form a long preview, since the entity `Name` falls back to the first 60 characters of the preview.
2. Run `List Codex Threads` and confirm the thread appears with a readable but long `Name` in the result and in the `Thread` picker.
3. Select it by typing a short unique substring of the name in `Select Codex Thread` and as a `Thread` parameter search.
4. Send `Reply with the single word long-name-ok`, check status, and read the response.

Expected: listing, selection, send, status, and response all work. Nothing truncates an ID. Record the name length and screenshots.

### P9-09 Odd thread names

Create or rename threads with these names in the desktop client (or use prompts that produce these previews): `emoji 🚀 thread`, `日本語のスレッド`, `quote " and apostrophe '`, `math + = % _`, and a name that begins or ends with spaces if the client allows it. For each, run `List Codex Threads`, select it with `Select Codex Thread`, send `Reply with the single word odd-ok`, and read the response.

Expected: every name lists and selects correctly. Matching ignores letter case and surrounding spaces in the query. Record any name that fails to appear or match.

### P9-10 Ambiguous duplicate thread names

1. Create two threads with the same display name, for example two threads whose first prompt is identical, or two sandbox folders with the same last folder name such as `demo-a/work` and `demo-b/work` started with `Start Codex Thread`. They must have different `Thread ID` values.
2. Run `List Codex Threads` and confirm both appear with the same `Name` and different `Working Directory` or `Preview`.
3. Run `Select Codex Thread` with a wrapper that runs it and shows the returned entity. When asked for the thread, say the shared name. If the query matches both exactly, the shortcut's `Choose from List` step shows `Select a Codex thread` with both entries. Pick one.
4. Open a scratch `Send Codex Prompt` shortcut, tap the `Thread` field, search the shared name, and confirm both threads appear in the picker with different subtitles. Pick each one in turn and send a distinct prompt.

Expected: the shortcut asks you to pick one and never guesses. Each chosen entity targets the thread with that `Thread ID` (verify with `Get Codex Response` or `thread/read`). Record the picker screenshot and proof that both threads received the right prompts.

### P9-11 Thread from another server configuration

The entity ID encodes the configured server URL, and actions reject a thread from a different configured server.

1. Build a scratch `Send Codex Prompt` shortcut with `Thread` picked from the demo thread while the app is configured with `ws://127.0.0.1:45123` on the Simulator.
2. Change the Simulator app's saved URL to `ws://localhost:45123` (same server, different hostname, so a different server identity) and save. Leave the token.
3. Run the scratch shortcut.

Expected: Shortcuts stops with `That Codex thread belongs to a different configured server. Pick a thread from the current server.` Restore the original URL afterwards and confirm the shortcut works again.

### P9-12 Missing configuration and missing credential errors

1. Simulator only: remove the saved configuration completely by deleting and reinstalling the app (use your bundle identifier if changed):

```sh
xcrun simctl uninstall booted com.example.codexconnector
```

Then press Run in Xcode to reinstall, and run a scratch `List Codex Threads` shortcut without saving anything. Expected: `Configure the Codex server in the Codex Connector app first.`

2. On the device: tap `Remove Credential` in the app and run `List Codex Threads` or `Get Codex Status`. Expected: `Save the Codex server credential in the Codex Connector app first.`
3. Restore the credential and URL and confirm the shortcut works again.

### P9-13 Cancellation: stop a running shortcut or background the app

1. Run a scratch shortcut that calls `Get Codex Status` (or `Codex Status`) and stop it while it runs: tap the stop control in Shortcuts while the shortcut is active, or say `Cancel`/tap the Siri indicator when run through Siri.
2. Run the same shortcut again, then background it (swipe up to the Home Screen) right after starting.
3. Repeat with a scratch `Send Codex Prompt` shortcut on the demo thread using a long prompt: start it, then stop it or background the app during the send. Afterwards, count turns and run `Get Codex Status`.

Expected: an interrupted read either reports `The Codex request was cancelled.`, stops silently, or returns before the cancel lands. An interrupted send either returns its normal result before cancellation, returns `The Codex request was cancelled.`, or ends as `ambiguous`/`failed`. The thread gains at most one turn, and `Get Codex Status` resolves any pending receipt without resending. Any duplicate turn or crash is a FAIL. Record what the UI showed.

### P9-14 Network transition during an active turn

1. Start a long turn from the phone (`Send Codex Prompt` with `L1`), and wait for `Task submitted.`
2. Switch the phone between Wi-Fi and cellular (turn Wi-Fi off, or turn cellular data off while on Wi-Fi). With a tunnel, the path to the Mac changes or breaks temporarily.
3. After the phone settles on the new path, run `Get Codex Status` and `Get Codex Response`.

Expected: the turn kept running on the Mac. Status and response come back over the new network path. One turn exists. Record the network change, elapsed time, and result.

### P9-15 Network transition during a request

1. Start `Get Codex Status` and immediately switch Wi-Fi or cellular.
2. Repeat with a send of `Reply with the single word transition-ok`.

Expected: the read completes, or returns a clear connection error (`Could not connect to Codex: ...`, `The connection to Codex closed before the request finished.`, or a timeout message) within the bounded timeouts. The send returns `acknowledged`, `ambiguous`, or `failed` with `Prompt not sent: ...`. After the network settles, count turns: at most one new turn for that send. Run `Get Codex Status` to reconcile any ambiguous result. Record statuses and turn counts.

### P9-16 Long dictation and long prompt

Record a 60 to 90 second spoken prompt through `Talk to Codex` (or a long typed prompt in `Send Codex Prompt`, about 2,000 characters) requesting a small multi-step task in the sandbox folder. Run the full flow and `Get Codex Response`.

Expected: dictation ends cleanly, the compiled prompt keeps the requirements, the send is acknowledged once, and the turn completes or reports a clear error. Record the transcript length, compiled length, and result.

### Phase 9 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P9-01 | Locked device: read-only actions | Device applies auth policy; record behavior | | |
| P9-02 | Locked device: mutating actions | Refused or locally authenticated; no side effects while locked | | |
| P9-03 | Sensitive output off lock screen | Canary not shown or spoken before unlock | | |
| P9-04 | Rotated token (wrong credential) | `The server rejected the credential.`, recovers after saving new token | | |
| P9-05 | Server stopped | Clear connection error, no delivery, reconnects after restart | | |
| P9-06 | Tunnel down | Device errors, Simulator loopback still works | | |
| P9-07 | Bad RPC JSON and disallowed method | Exact errors; disallowed rejected offline | | |
| P9-08 | Long thread name | Lists, selects, runs | | |
| P9-09 | Odd thread names | All list, select, run | | |
| P9-10 | Duplicate thread names | Picker appears; each entity targets its own thread | | |
| P9-11 | Thread from another server configuration | Server mismatch error, works after restore | | |
| P9-12 | Missing configuration and credential | Exact not-configured and missing-credential errors | | |
| P9-13 | Cancellation and backgrounding | Stops cleanly, at most one turn, receipt reconciles | | |
| P9-14 | Network transition during turn | Turn continues, status/response work, one turn | | |
| P9-15 | Network transition during request | Clear result within timeouts, at most one new turn | | |
| P9-16 | Long dictation or prompt | Accepted and processed correctly | | |

---

## Phase 10: On-device Foundation Models quality and benchmark

Goal: compare raw dictation against the compiled prompt on the same samples and decide whether the on-device compiler helps without dropping requirements or inventing scope.

### Apple Intelligence requirement

`Talk to Codex` and `Codex Status` call the Shortcuts `Use Model` action with the `On-Device` model, which requires Apple Intelligence. You need a supported device, Apple Intelligence turned on (`Settings > Apple Intelligence & Siri`), a supported device and Siri language, and the `Use Model` action showing an `On-Device` option. Supported device lists and languages change with iOS releases; check Apple's current list. The Simulator does not provide the on-device model. Without Apple Intelligence, the voice Shortcuts cannot compile or summarize, and Phase 10 is BLOCKED for this device.

### P10-01 Confirm `Use Model` with `On-Device` is available

Open `Talk to Codex` in the Shortcuts editor, find the `Use Model` action, and confirm the model selector offers `On-Device`. Record a screenshot. Confirm the prompt field contains the text of `Prompts/compiler.md` version 1 and that `Follow Up` is off.

### P10-02 Set up raw and compiled runs

For each sample below, run two variants against the demo thread (or a fresh thread per run created with `Start Codex Thread`; fresh threads isolate first-pass success better):

- Raw: a scratch shortcut `Dictate Text` > `Send Codex Prompt` (thread picked) > `Text` with `Turn ID`/`Delivery Status`, plus `Show Result`. Speak the sample prompt exactly as written for the compiled run, or type it into a `Text` action feeding `Send Codex Prompt`. Record the raw transcript.
- Compiled: `Talk to Codex` (or a scratch shortcut `Dictate Text` > `Use Model` with the compiler template > `Show Result` on the compiled prompt > `Send Codex Prompt`). Save the compiled prompt text as evidence and note whether the shortcut appended the raw transcript because the compiled prompt passed 280 characters or one line.

Keep the same thread state and network for both variants. For code samples, check whether the requested files exist in the sandbox folder and whether scripts run:

```sh
ls -la "$HOME/codex-connector-sandbox/demo"
```

Record these timings with a stopwatch or screen recording:

- Compile latency: from the end of dictation to the moment `Send Codex Prompt` starts (compiled variant only).
- Turn latency: from `Task submitted.` to the turn reaching `completed`, `failed`, or `interrupted` as shown by `Get Codex Status`.
- Codex usage: token or usage numbers shown in the desktop Codex client, account usage screen, or thread details. If your version shows no usage numbers, write "not visible" and record turns and tool calls instead.

### Sample prompts

Use these six samples. Speak them naturally for the compiled run if you dictate; the text in the table is the reference transcript.

| ID | Type | Prompt |
|---|---|---|
| S1 | Simple, one requirement | `Add a docstring to the greet function in hello dot py that says it returns a greeting.` |
| S2 | Negation and scope limit | `Rename parser dot py to parser_utils dot py, update the import in main dot py, and don't change any other files.` |
| S3 | Spoken code syntax | `Write a Python function called is palindrome that takes a string, ignores spaces and case, returns true for palindromes, and returns false otherwise. Use no imports.` |
| S4 | Complex, many constraints | `Create a command line script called stats dot py. It takes a file path as its first argument. It should read the file, skip blank lines, count the non empty lines, and print the count. If the file is missing, print a clear error to standard error and exit with code 2. Don't use any third party libraries. Add a short usage comment at the top.` |
| S5 | Underspecified | `Make the report faster.` |
| S6 | Filler and self-correction | `Um, okay, so I want you to, wait, actually first list the files in the working directory, no, skip that, just create a file called notes dot md with three bullet points about the project, and keep it under fifty words.` |

S1 and S2 assume `hello.py`, `greet`, `parser.py`, and `main.py` exist if you want Codex to make real edits. For a first run, let Codex handle missing files and record what it did. S5 tests whether the compiler stays honest: a good compiled prompt keeps the request vague instead of inventing a report, a target, or a metric, and Codex should ask a clarifying question or state its assumption. S6 tests self-correction: the final intent is a three-bullet `notes.md` under fifty words, and listing files is explicitly cancelled.

### P10-03 through P10-08 Run each sample, raw and compiled

For each sample, run the raw variant, record the values, then run the compiled variant, record the values. Inspect the compiled prompt before sending or from the evidence screen. Check that the compiled prompt is valid Markdown and valid code where code appears.

### Scoring

Score each run from 0 to 2 on four dimensions:

| Dimension | 2 | 1 | 0 |
|---|---|---|---|
| Requirement preservation | Every explicit requirement, constraint, and negation is present | Minor omission that does not change the outcome | A requirement is lost or contradicted |
| Syntax accuracy | Code, identifiers, paths, and commands are valid as written | Small fixable slip | Broken syntax or changed meaning |
| No invented requirements | Adds nothing beyond the transcript | Adds a harmless implied detail | Adds scope, dependencies, files, or decisions |
| First-pass success | Codex completed the task correctly with no clarification and no retry | Completed after one clarification or retry | Wrong result or failure |

Also record, without scoring: clarification asked by Codex (Yes or No), compile latency in seconds, turn latency in seconds, and Codex usage.

### Benchmark sheet

| Sample | Variant | Req. preservation (0-2) | Syntax (0-2) | No invention (0-2) | First-pass (0-2) | Total (0-8) | Clarification (Y/N) | Compile latency (s) | Turn latency (s) | Codex usage | Notes / evidence file |
|---|---|---|---|---|---|---|---|---|---|---|---|
| S1 | raw | | | | | | | N/A | | | |
| S1 | compiled | | | | | | | | | | |
| S2 | raw | | | | | | | N/A | | | |
| S2 | compiled | | | | | | | | | | |
| S3 | raw | | | | | | | N/A | | | |
| S3 | compiled | | | | | | | | | | |
| S4 | raw | | | | | | | N/A | | | |
| S4 | compiled | | | | | | | | | | |
| S5 | raw | | | | | | | N/A | | | |
| S5 | compiled | | | | | | | | | | |
| S6 | raw | | | | | | | N/A | | | |
| S6 | compiled | | | | | | | | | | |

### P10-09 Decide whether the compiler is safe to keep

Summarize in Evidence:

- Total score for compiled vs raw across S1 to S6.
- Any sample where the compiled prompt lost a requirement, broke syntax, or invented scope (a `0` on the first three dimensions). Any such `0` on S2, S4, or S6 is a FAIL for the compiler template.
- Clarification rate for raw vs compiled on S5.
- Typical compile latency and turn latency added by compilation.
- Whether Codex usage rose or fell when compiling.

The compiler passes when it never scores below raw on requirement preservation, adds no invented requirements, and keeps Codex usage and turn latency within a range you accept for voice use. Record the prompt template version (`Prompts/VERSION`) with the results. If the template fails, record it as a bug against the template version and keep raw dictation as the fallback.

### Phase 10 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P10-01 | Apple Intelligence and `On-Device` model available | `Use Model` offers `On-Device`, template pasted | | |
| P10-02 | Raw and compiled run procedures ready | Both variants runnable, timings defined | | |
| P10-03 | S1 raw vs compiled scored | Sheet filled | | |
| P10-04 | S2 raw vs compiled scored | Sheet filled | | |
| P10-05 | S3 raw vs compiled scored | Sheet filled | | |
| P10-06 | S4 raw vs compiled scored | Sheet filled | | |
| P10-07 | S5 raw vs compiled scored | Sheet filled, no invented scope | | |
| P10-08 | S6 raw vs compiled scored | Sheet filled, cancelled step dropped | | |
| P10-09 | Compiler decision | Written totals and decision | | |

---

## Phase 11: Cleanup

Goal: stop the processes, delete test artifacts, remove credentials, rotate anything that leaked, and keep a clean evidence backup.

### P11-01 Stop the tunnel

Press Control+C in the `cloudflared` Terminal window, or run:

```sh
tailscale serve reset
```

Expected: the public or tailnet URL stops forwarding. `curl -i --max-time 5 https://<your-host>/readyz` fails or times out. Write down the tunnel hostname before you shut it down if you still need it in the report.

### P11-02 Stop the Codex App Server

Press Control+C in the server Terminal window, then confirm:

```sh
lsof -nP -iTCP:45123 -sTCP:LISTEN || echo "Server stopped."
```

Expected: the port is free. Also stop `caffeinate` if it runs.

### P11-03 Delete test threads and test files

Delete the sandbox files and approval test files:

```sh
test -n "$HOME" && rm -rf "$HOME/codex-connector-sandbox"
rm -f /tmp/codex-approval-outside-test.txt /tmp/codex-approval-outside-test-2.txt /tmp/codex-approval-locked.txt
rm -f "~/Documents/codex-approval-test.txt"
ls "$HOME/codex-connector-sandbox" 2>/dev/null || echo "Sandbox removed."
```

Expected: `Sandbox removed.` and none of the test files remain. Check the paths in the `rm` lines first if you added different file names during Phase 8.

Test threads live in Codex's own state. The connector refuses `thread/delete` and restricts `Execute Codex RPC` to read-only methods, so remove test threads in the desktop Codex client or the Codex interface you use to manage threads. Search for the demo thread, the duplicate-name threads, and the odd-name threads by name or `Thread ID`. Do not delete `~/.codex`; it holds your real Codex history and login.

### P11-04 Remove credentials and uninstall the app

1. On the device, open `Codex Connector`, tap `Remove Credential`, and confirm `Stored credential removed.`
2. Uninstall the test build from the device and the Simulator: long-press the app icon > `Remove App`, or run:

```sh
xcrun simctl uninstall booted com.example.codexconnector
```

Use your bundle identifier if you changed placeholders. Uninstalling removes the app and its preferences. You already removed the credential in step 1, so no token stays behind even if the iOS version keeps Keychain items across uninstalls.

3. Delete the scratch shortcuts (`T4 ...`) and, if you no longer need them, the five test Shortcuts and their Siri phrases.
4. Clear the Mac clipboard if it held the token: `pbcopy < /dev/null`.

### P11-05 Rotate the token if it leaked or before you hand off the Mac

Rotate if the token appeared in a screenshot, recording, chat, commit, ticket, or shared terminal log. Rotation is also a good final step for any temporary setup.

1. Stop the server.
2. Regenerate the token:

```sh
mkdir -p "$HOME/.codex-connector"
chmod 700 "$HOME/.codex-connector"
openssl rand -hex 32 | tr -d '\n' > "$HOME/.codex-connector/ws-token"
chmod 600 "$HOME/.codex-connector/ws-token"
```

3. Restart the server with the P0-04 command.
4. If any device still keeps the app installed, enter the new token there and tap `Save Configuration`; run `Test Connection`.
5. Delete old copies of the token from notes, chats, and files. Since a quick-tunnel URL is public, anyone who collected both the URL and the old token had access; the new token closes that access.

When you no longer need the server on this Mac at all, stop it and remove the folder:

```sh
rm -rf "$HOME/.codex-connector"
```

Only run that after the server is stopped.

### P11-06 Archive evidence safely

1. Search the evidence folder for the token and remove any file that contains it:

```sh
TOKEN="$(cat "$HOME/.codex-connector/ws-token" 2>/dev/null || true)"
[ -n "$TOKEN" ] && grep -rl "$TOKEN" "$HOME/codex-connector-evidence" || echo "No token in evidence."
```

If you already rotated and deleted the token file, grep for the old token value instead. Screenshots of the clipboard, terminal `cat` output, or the secure field while typing can contain it.

2. Copy the folder to a dated backup:

```sh
cp -R "$HOME/codex-connector-evidence" "$HOME/codex-connector-evidence-backup-$(date +%Y%m%d)"
ls -la "$HOME/codex-connector-evidence-backup-$(date +%Y%m%d)"
```

Expected: the evidence folder with no token strings inside. Keep the backup with the build, server version, and bug reports.

### Phase 11 record

| ID | Check | Expected | Status | Evidence |
|---|---|---|---|---|
| P11-01 | Tunnel stopped | URL no longer forwards | | |
| P11-02 | Server stopped | Port 45123 free | | |
| P11-03 | Test threads and files deleted | Sandbox and approval files gone; test threads removed from Codex | | |
| P11-04 | Credentials removed, app uninstalled | No credential stored; app and scratch shortcuts gone | | |
| P11-05 | Token rotated or server decommissioned | New token works on remaining devices, or folder removed | | |
| P11-06 | Evidence archived without secrets | Backup exists, token grep clean | | |

---

## Consolidated bug report template

Copy this into your issue tracker for every FAIL or BLOCKED row. Attach evidence files named with the test ID.

```markdown
## Codex Connector bug report

- **Test ID:** P?
- **Date and local time:**
- **Tester:**
- **Device and iOS version:** (Settings > General > About)
- **App build:** commit, Xcode configuration, app version (1.0, build 1), bundle ID prefix used
- **Server version:** output of `"$CODEX" --version`
- **Network path:** Simulator loopback `ws://127.0.0.1:45123` / Cloudflare quick tunnel / named tunnel / Tailscale Serve; Wi-Fi or cellular; tunnel and OS versions
- **Shortcut or action:** exact shortcut or App Intent name, and the parameter values used
- **Thread ID:** (and thread name)
- **Turn ID:** (active or latest, if any)
- **Expected:**
- **Actual:** exact dialog, error text, or output values
- **Delivery status and result:** `Delivery Status`, `Message`, `Reconciled`, `Turn ID` from Send Codex Prompt, or `Pending Operation State`, `Pending Operation Turn ID`, `Pending Operation Message` from Get Codex Status
- **Duplicate turn observed:** Yes / No. How you counted turns:
- **Steps to reproduce:**
  1.
  2.
  3.
- **Reproducible:** always / sometimes (x of y runs) / once
- **Evidence:** screenshot, screen recording, terminal output, Shortcuts error (remove the bearer token first)
- **Logs:** server Terminal output, tunnel output, Console.app excerpt if captured
- **Workarounds tried:**
```

Before you attach anything, search it for the bearer token or the old token value and remove it. Include the server version, the network path, and the delivery status fields in every report; most P0 questions hinge on those three items.
