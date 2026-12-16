# AGENTS.md

Codex Connector for Apple Shortcuts: a minimal signed iOS/iPadOS app, an App
Intents extension, and a Swift package that talks to the Codex App Server over an
authenticated WebSocket. Read `../ideation/codex-connector-handoff.md` before
changing architecture or behavior; it holds the requirements, risks, and
acceptance gates.

## Code contributions

- Apply `@stop-slop` to all prose: docs, prompts, comments, commit messages, and
  user-facing strings.
- Add type hints where applicable. Give public APIs, protocol boundaries, and
  RPC payloads explicit types, and prefer typed models over `Any` or raw
  dictionaries.
- Follow SOLID. Keep transport, JSON-RPC, Codex API, and App Intents behind
  separate protocols and modules.
- Use TDD. Write a failing test first, then implement. Cover JSON-RPC request
  correlation, error decoding, entity matching, and the ambiguous-delivery state
  machine with a mocked transport; unit tests never hit a live server.
- Keep it DRY. Every intent shares one Codex client, and shared behavior lives in
  one place.
- Write idiomatic, non-cryptic code that reads like plain English. Name things for
  what they do and avoid clever shortcuts.

## Project rules

- Use native Swift concurrency, Foundation networking, App Intents, and Keychain.
  Keep dependencies minimal and justify any new package.
- Connect every operation to the same long-running Codex App Server. Never spawn a
  server per invocation.
- Complete one logical transaction per short-lived connection: connect,
  initialize, perform the operation, close. Do not rely on an iOS background
  daemon.
- Keep the server URL and nonsecret preferences in local configuration and
  credentials in Keychain. Never commit secrets.
- Keep sandboxing and approval safeguards enabled. Never auto-approve commands or
  bypass policies. Require authentication for mutating operations, and restrict
  read-only actions on a locked device.
- Never automatically retry an ambiguous delivery. Capture pre-submit state,
  reconcile against authoritative server state, and ask the user before
  resubmitting when the outcome stays unknown.
- Restrict the generic RPC action to an explicit method allowlist with
  authentication enforced.
- Generate schemas from the installed server with
  `codex app-server generate-json-schema --out ./Schemas/codex`. Confirm the
  command, parameters, and notification semantics against that version before
  assuming wire formats. Commit the generated schemas.
- When a thread name matches several threads, make the Shortcut ask the user to
  pick one. Entity IDs must identify both the configured server and the thread.
- Treat detached execution, ambiguous delivery, and pending approvals as P0
  blockers. Validate them on real devices before expanding scope.
- Keep prompt templates versioned independently of the Swift package, and commit
  Shortcut artifacts with the code they call.

## Layout

```text
Package.swift
Sources/
  JSONRPC/         # Client, messages, errors
  Transport/       # WebSocket transport
  Codex/           # Typed threads and turns
  Intents/         # App Intents actions, entities, queries
App/               # Minimal configuration UI
AppIntentsExtension/
Tests/
Schemas/codex/
Shortcuts/
Prompts/           # compiler.md, summarizer.md
```

Run package checks with `swift test`. Build and test the signed app and extension
targets in Xcode, and verify extension execution, lock state, Siri invocation,
and network transitions on physical devices.
