# Generated Schemas

`Schemas/codex/` was generated from the installed Codex CLI with:

```sh
codex app-server generate-json-schema --out ./Schemas/codex
```

Codex CLI version: `0.178.0-alpha.5` (bundled with ChatGPT 26.1212.21740).

Regenerate this directory after upgrading Codex and rerun the unit tests and live probes. Keep the generated schema bundle in source control so wire changes show up in review.

Wire details confirmed from the generated schemas and live probes:

- `turn/start` accepts `clientUserMessageId`, not `clientTurnId`.
- `turn/start` returns a `turn` object. `turn.status` values include `inProgress`, `completed`, `interrupted`, and `failed`.
- `thread/read` accepts `threadId` and `includeTurns`.
- `thread/resume` accepts `threadId` and `excludeTurns`.
- `turn/steer` requires `threadId`, `expectedTurnId`, and `input`.
- `turn/interrupt` requires `threadId` and `turnId`.
- `Thread.status` is an object with `type` and, for active threads, `activeFlags`.
- Server-initiated approval requests use numeric JSON-RPC IDs, including `0`.
