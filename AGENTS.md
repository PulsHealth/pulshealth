# AGENTS.md

Orientation for an automated contributor (Claude Code, Codex, Cursor, an
agentic CI job) working in this repository: what it is, where the
authoritative facts live, what must not be broken, and how to run each test
suite. It does not restate the rules it points at — read the file it names.

**[`CLAUDE.md`](CLAUDE.md) is the deep guide**: the component map, the
invariants in full, and the accumulated gotchas (HealthKit crashes, iOS
permission bugs, TimescaleDB compression traps). Read it before changing code.
**[`CONTRIBUTING.md`](CONTRIBUTING.md) is the process**: sign-off, style, what
a pull request has to carry. Its "Daily workflow" section defines task branches,
AI worktree ownership, scoped checks and temporary release branches. Follow it;
ordinary tasks target `main`, and merging does not itself ship a release.

## What this is

PulsHealth syncs Apple Health data from an iPhone to a backend you run.
An iOS app and the Swift package under it read HealthKit and stream every
sample as gzip NDJSON to an HTTP endpoint; a reference backend (PostgreSQL 17 +
TimescaleDB, a Go ingest server, a read-only Go product API, Grafana, a Next.js
viewer, an MCP server) stores and serves it. The sync protocol is specified
here, so anyone can write their own receiver. Apache-2.0. The iOS app is on
the App Store
([PulsHealth](https://apps.apple.com/us/app/pulshealth/id6757657354), free);
the self-hosted backend is pre-release.

| Path | What | Its own docs |
|---|---|---|
| `PulsHealthSync/` | Swift package: sync engine, transport, NDJSON encoding (iOS 17+, Swift 6 strict concurrency, no dependencies) | `PulsHealthSync/README.md` |
| `PulsHealth/` | SwiftUI app around the package. The Xcode project is **generated** — run `xcodegen` after adding or renaming a file | `PulsHealth/README.md` |
| `PulsHealth/Share/` | PulsHealth Share, a second app in the same Xcode project, for people a business or study invited. Compiles the main app's membership screens | `PulsHealth/README.md` |
| `server/ingest/` | Go ingest server: parses batches, writes Postgres | `server/README.md` |
| `server/api/` | Go product API: read-only JSON + `/v1/export`, OpenAPI at `/openapi.json`, HTML at `/docs` | `docs/api.md`, `server/README.md` |
| `server/mcp/` | Go MCP server, read-only, over the product API only | `server/mcp/README.md`, `docs/ai.md` |
| `server/db/` | `migrate.sh` and the numbered migrations it applies | `server/README.md` |
| `server/backup/` | The opt-in `backup` Compose profile: scheduled `pg_dump`s and the restore drill | `server/README.md` |
| `web/` | Next.js viewer, reads Postgres directly (in accounts mode as `web_app`, limited by the database to the signed-in person). **Not** `site/` | `web/README.md` |
| `site/` | Next.js static export behind **pulshealth.com**: marketing pages, blog, knowledge-base viewer. Built with **bun**, not npm | `site/README.md` |
| `knowledge-base/`, `blog/` | The site's content: 178 YAML HealthKit type files and the MDX posts with their images | `knowledge-base/README.md`, `blog/BLOG_SYSTEM.md` |
| `docs/protocol/` | The Puls Sync Protocol v1 spec, JSON Schemas, fixtures | `docs/protocol/README.md` |
| `tools/protocol-check/` | Validates a batch against the schemas | `docs/protocol/README.md` |
| `tools/puls-export/` | CLI for `GET /v1/export` | `docs/export.md` |
| `tools/simulator-seeder/` | Trying the app by hand in a simulator: made-up Health readings and local servers that show what arrived. Nothing depends on it | its `README.md` |
| `examples/receivers/python-sqlite/` | A complete third-party receiver | its `README.md` |
| `scripts/` | `bootstrap.sh` (first run), `check-public-tree.sh` (the public-tree gate), the knowledge-base JSON generator and its check, `deploy-site.sh` | root `README.md` |

## Where the authoritative facts live

Do not infer these from code you happen to be reading; go to the source.

| Question | Authority |
|---|---|
| What goes on the wire, and what a receiver must accept | [`docs/protocol/README.md`](docs/protocol/README.md) — Puls Sync Protocol v1, with JSON Schemas in `docs/protocol/schema/` and a fixture corpus in `docs/protocol/fixtures/` |
| Which HealthKit types exist, their `kind`, canonical `unit` and legal aggregate functions | [`docs/protocol/catalog.json`](docs/protocol/catalog.json) — **generated** from `PulsHealthSync/Sources/PulsHealthSync/Models/HealthTypeCatalog.swift`; `web/lib/catalog.generated.ts` is generated from it in turn. Never hand-edit either. `docs/protocol/catalog.md` documents the render chain |
| What each table and column means, and how to query it without misreading the data | [`docs/database-guide.md`](docs/database-guide.md) |
| What the product API serves and in what shape | The OpenAPI document `server/api/openapi.json`, embedded in the binary and served at `/openapi.json`, summarised as HTML at `/docs`, and rendered as the reference at pulshealth.com/docs/api-reference/. A test compares it against the router in both directions — adding a route without documenting it fails the build |
| What the schema is | `server/db/migrations/`, applied by `server/db/migrate.sh` |
| What a bulk export contains | [`docs/export.md`](docs/export.md) |

## Invariants

Stated in full, with the reasoning, under "Invariants — do not break" in
[`CLAUDE.md`](CLAUDE.md). Breaking one loses or silently corrupts data, or
breaks a promise the shipped app makes, so read the rule before touching its
subsystem. The list, so you know when to go and read it:

- **Anchor-after-ack** — a type's HealthKit anchor is persisted only after the
  server confirms the upload.
- **Export never shares sync state** — the on-device export runs on a
  throwaway engine and store, never the app's.
- **Every row belongs to a user** — `user_id` on every data table, sent in the
  `X-User-ID` header, never in the NDJSON body.
- **Canonical units** — one unit per type, converted before encoding; never
  send raw device units.
- **The bearer token's second home** — where the token may rest is part of the
  privacy claims.
- **One type vocabulary** — `HealthTypeCatalog.swift` is the only hand-written
  list of types; everything else is generated from it.
- **Epoch milliseconds everywhere** — not ISO 8601.
- **Wire-format changes touch both sides** — client, server, schema and the
  protocol spec, schemas and fixtures land in one pull request; deploy the
  server first.
- **Aggregates overwrite; raw samples never do.**
- **Activity rings upsert by date and are not samples.**
- **Account reporting calendars and recorded phone days are distinct.**
- **A locked device means HealthKit is unreadable** — background paths check
  and skip cleanly rather than report failure.
- **Limited history access (iOS 27)** — never overwrite history HealthKit
  reports as empty because it may not be read.
- **Incremental sync merges types into one batch; a page is never split
  across batches.**
- **Recent data first, on an anchor of its own.**
- **Work the app starts itself holds a background-task assertion** — and is
  cancelled, not frozen, when it expires.
- **The schema is applied by the `migrate` service, never by hand** — new DDL
  is a new numbered file; an applied file never changes.
- **Actors** — views reach the engine through the `@MainActor` `AppModel`.
- **iOS version gates** — `#available`, plus a compile guard for APIs only in
  a newer SDK.
- **The first run's Health page cannot be skipped**, and nothing is applied
  until its last page.
- **`site/` reads its content by relative path** — CI asserts the page counts.
- **The app is shipped software** — the bundle ID is fixed by the store
  record, and build numbers only go up.
- **The published privacy claims are load-bearing** — a new dependency,
  outbound request, permission or on-disk store changes the privacy documents
  in the same pull request.


## Task start and finish

- Inspect `python3 scripts/task-status.py --github` and fetch before relying on
  remote refs. Claim only your task checkout with `--claim <session-or-task>`;
  unknown ownership is not permission to clean up someone else's work.
- Use the relevant check entry points below; preserve evidence for unchanged
  inputs instead of repeating passing suites. Diagnose failures before retrying.
- At completion, verify committed/pushed/merged state separately from deployed,
  submitted and released state. A passing test or queued invalidation is not a
  release. Follow CONTRIBUTING.md for receipts and candidate evidence.
- Remove only your completed task worktree after preserving local configuration
  and uncommitted/untracked work. Never clean up an active or unknown owner.

## Running the tests

Run checks for the affected components and their dependencies, not every suite
for every edit; see `CONTRIBUTING.md` for selection and release gates.
Every command is run from the repository root unless a `cd` is shown.
`.github/workflows/ci.yml` is the authority; this is the same set.

**Go — every module** (`server/ingest`, `server/api`, `server/mcp`,
`tools/protocol-check`, `tools/puls-export`), for example:

```bash
cd server/api && go mod verify && go vet ./... && go test -race -count=1 ./...
```

Each of those directories is its own Go module; there is no module at
`server/` or at the repository root.

**Go integration tests** need a database and are skipped without one. Bring
one up with `cd server && docker compose up -d migrate` (that applies the
schema and starts nothing else), then, with `server/.env` sourced:

```bash
export DATABASE_URL="postgres://postgres:$POSTGRES_PASSWORD@localhost:5432/postgres"

# ingest
(cd server/ingest && go test -run Integration -count=1 ./...)

# product API — the fixture-writing ones also need this flag, and write
# through ADMIN_DATABASE_URL (which defaults to DATABASE_URL)
(cd server/api && PULS_API_WRITE_INTEGRATION_TESTS=1 go test -run Integration -count=1 ./...)
```

**Protocol corpus** — every fixture must validate, and the reference receiver
must accept the corpus:

```bash
cd tools/protocol-check && go test ./... && go run . ../../docs/protocol/fixtures/*.ndjson
python3 examples/receivers/python-sqlite/smoke_test.py
```

**Migrator and restore** — `migrate.sh`'s contract against a throwaway
TimescaleDB it starts (needs Docker only), and the restore drill, which
**destroys the stack's database** and so runs only on a scratch stack:

```bash
server/db/test-migrate.sh
scripts/bootstrap.sh --build && server/backup/test-restore.sh --scratch --build
```

**Exploration notebook** — every cell must execute against a seeded schema
(the test starts its own throwaway TimescaleDB; needs Docker and `psql`):

```bash
pip install -r notebooks/requirements.txt && python -m pytest tests/test_healthkit_notebook.py -rs
```

**Web:**

```bash
cd web && npm ci && npm run check:catalog && npm run lint && \
  npm run typecheck && npm test && npm run build
```

**Marketing site** (bun, not npm). CI also asserts the export's page counts
against their sources using the shared export checker, also run before
deployment. Draft articles and their images are excluded. `make blog-check`
runs the full authoring check; see `blog/BLOG_SYSTEM.md`:

```bash
cd site && bun install && bun run lint && bun run test && bun run build
```

**iOS** (macOS with the selected Xcode SDK):

```bash
# DEVELOPER_DIR selects Xcode without changing another session's global setting.
python3 scripts/test-ios.py --ios 27.0       # package + regenerated app
python3 scripts/test-ios.py --ios 26.5 --suite package
```

The runner builds first, then boots a simulator of its own, which it also
removes, and retains logs, result bundles and a receipt outside the source
tree. Missing
runtimes fail clearly; `--download-runtime` explicitly permits installation.
Use `--suite app --only-testing <identifier>` for focused checks, and
`--simulators 3` on a fast Mac to share the screen tests, most of a full run's
time, between three simulators. Assertion
failures are never retried automatically. See CONTRIBUTING.md for signing.

**Compose, shell, the bundled knowledge base and the public-tree gate:**

```bash
docker compose -f server/docker-compose.yml config --quiet
docker compose -f server/docker-compose.yml -f server/compose.build.yml config --quiet
docker compose -f server/docker-compose.yml --profile backup config --quiet
shellcheck server/db/*.sh server/db/migrations/*.sh server/backup/*.sh scripts/*.sh
scripts/check-knowledge-json.sh    # needs python3 with PyYAML
scripts/check-public-tree.sh
```

The `docker compose config` calls need the `${VAR:?}` secrets to be set;
CI passes `validation-only` placeholders and starts nothing.

`scripts/check-public-tree.sh` fails if a tracked file carries owner-specific
or private-infrastructure content (a tailnet hostname, a personal mailbox, a
home directory, an Apple Team ID). Run it before proposing a change; CI runs
it too.

## House rules for a change

- **Sign off every commit.** `git commit -s` adds the
  `Signed-off-by:` trailer the DCO requires. There is no CLA.
- **Commit subject:** short, imperative, with a component prefix — `ingest:`,
  `app:`, `sync:`, `web:`, `site:`, `db:`, `docs:`, `api:`, `mcp:`. The body
  says why.
- **Never edit a generated file.** `PulsHealth/PulsHealth.xcodeproj`
  (`xcodegen`), `docs/protocol/catalog.json` (the Swift catalog test),
  `web/lib/catalog.generated.ts` (`npm run gen:catalog`),
  `PulsHealth/Sources/Resources/knowledge.json`
  (`scripts/gen-knowledge-json.py`).
- **Never edit an applied migration.** Add a new numbered file.
- **Go:** `gofmt`, `go vet` and the race detector clean; think twice before
  adding a dependency. **TypeScript:** `eslint` with zero warnings,
  `tsc --noEmit` clean. **Shell:** `shellcheck` clean, `set -euo pipefail`.
  **SQL:** idempotent DDL, and a predicate against a compressed hypertable
  must include `start_ts`.
- **Secrets never enter the tree.** `server/.env` is generated by
  `scripts/bootstrap.sh` and is not tracked. Do not commit one.
- For anything larger than a bug fix, open an issue first.
  `docs/roadmap.md` is what is still outstanding; `docs/open-source-plan.md` is
  the requirements document behind it.

**Home Assistant** lives in [PulsHealth/home-assistant](https://github.com/PulsHealth/home-assistant), with its own tests and releases. This repository retains the public API/OAuth support it consumes.
