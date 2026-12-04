# AGENTS.md

> For AI agents working on this repo. Not user-facing documentation.

## Definition of Done

**A change is done when `make ci` passes.** That is the acceptance criterion,
it runs every validation GitHub CI runs except publishing, so a green run means
the push is expected to be green. Before that:

- [ ] Added or updated tests covering what you touched
- [ ] `make ci` passes (or `make ci-staged` before committing)
- [ ] Checked whether your change invalidates anything in `docs/` (the guides and `docs/project/architecture.md`), the iOS README, or this file, and updated it

`make ci` is safe to run while your own stack is up: it validates a clean
snapshot of committed source in pinned containers, and its end-to-end stack runs
under its own project name on an off-default port, so none of your volumes are
reachable from it. It builds the api, engine and web images once (tagged `ci-local`, never
over a live stack's `latest`), starts the e2e stack from them, and removes them at the end,
keeping at most 2 GB of build cache. It refuses to start with under 8 GB free on the host
(`OC_CI_MIN_FREE_GB` changes that): on Docker Desktop the disk file only grows, and a full host
fails mid-build with a misleading "read-only file system". Free space first, never retry through it. The GPU image is the slowest build and only what
the publish job pushes, so it is built when `apps/api/Dockerfile`, `pyproject.toml` or
`uv.lock` differ from `origin/main`; `scripts/ci-local.sh --gpu` builds it regardless.

| Command | Use |
|---------|-----|
| `make ci` | Acceptance gate. Full local CI against committed `HEAD`. |
| `make ci-staged` | Same, but validates `HEAD` + staged changes (pre-commit). |
| `make ci-static` | Fast subset: skips the sites, image builds and e2e. |

**CI is defined once.** Each check is a Makefile target that runs in its pinned container
(`scripts/ci-shell.sh`, `scripts/engine-shell.sh`, `scripts/e2e.sh`), and `CI_CHECKS` in the Makefile
lists them. `make ci` runs that list from a clean snapshot, and `.github/workflows/ci.yml` runs the same
list, one job each (`make ci-list`). To add a check, write its target and name it in `CI_CHECKS`: nothing
else is edited. Publishing jobs are the only thing that lives in the workflow alone.

## Verification Commands

`make ci` runs all of these. Reach for an individual one only to iterate quickly.

```bash
make ci-checks        # the list: every target below is one of them
make lint-backend     # ruff + mypy (api)
make lint-frontend    # biome (web)
make lint-agent       # biome, tsc and the build (the agent package)
make test-agent       # the agent package: against a stand-in API, and on its own with FFmpeg
make lint-engine      # rustfmt + clippy (server, WebAssembly, iOS)
make lint-actions     # actionlint on the workflows
make test-backend     # pytest
make test-web         # the web's unit tests (node --test)
make test-engine      # the engine's Rust tests
make test-engine-wasm # the WebAssembly build draws the same bytes as the native one
make typecheck        # tsc -b project references (web)
make typegen-check    # regenerate API types and fail if the committed file is stale
make check-repo       # manifest versions, compose fallbacks, iOS purpose strings
make build-web        # the production build of the web app
make build-docs       # build the documentation site (a broken link or anchor fails it)
make build-demo       # build the public demo site
make e2e              # the images, then Playwright against a disposable stack
```

iOS needs macOS with full Xcode, and is **not** part of `make ci` (it has its own
workflow, `.github/workflows/ios.yml`); nobody without a Mac is blocked:

```bash
make ios-engine    # the engine as an xcframework (needs Rust 1.85+ and the Apple targets)
make ios-test      # OpenCaptionsKit's tests, on the Mac
make ios-build     # the app for the simulator
make mac-build     # the same app, for the Mac
```

Two things that are easy to get wrong:

- **`npx tsc --noEmit` is not a valid web typecheck.** The web project
  references a composite Node config, so a clean checkout fails `TS6305`. Use
  `make typecheck`, which runs `tsc -b`.
- **Backend tooling runs through `uv run`** from `apps/api/` (what CI and the
  Makefile use). There is no host virtualenv to source.

**Stack up:** `docker compose up -d --build` (`make up`); `docker compose watch`
(`make watch`) for live reload. Plain `up` without `--build` pulls the published
images, which is what an end user does.

## Non-Obvious Invariants

1. **Migrations run automatically on API boot** (in the FastAPI lifespan hook via Alembic `upgrade head`). Never add a manual migration step or tell users to run one. The lifespan handles it.

2. **`apps/web/src/types/api.generated.ts` is generated, never hand-edit it.** After changing `apps/api/app/models/schemas.py`, regenerate with `bash scripts/generate-api-types.sh` from the repo root. CI runs `git diff --exit-code` on this file. The hand-written types in `apps/web/src/types/index.ts` deliberately derive from the generated file so `tsc` catches API drift at compile time, and every call in `apps/web/src/lib/api.ts` goes through `openapi-fetch` over the generated `paths`, so `tsc` checks each path, method, parameter, body and response against the API too (a call to a route that does not exist, or with the wrong body, does not compile).

3. **The preview and the export are the same code.** `apps/engine` builds natively for the render server and to WebAssembly for the editor preview. Never draw captions anywhere else (CSS, a second canvas implementation): a second renderer is how preview and export drift. Caption edits live there too (`edit.rs`: lines, retiming, editing a word), called by the web through WASM and by the iOS app through `include/opencaptions_engine.h`; editors only draw and handle gestures. The engine is deterministic, integer blur, no platform maths, so every build produces byte-identical frames: `apps/engine/testdata/frames.json` holds the scenes and their fingerprints, and the native test, `make test-engine-wasm` and the Kit's `FramesTests` all draw them. See `docs/project/architecture.md`.

4. **Rendered-output cache is content-addressed.** A sha256 hash of (transcript + timing offset + style + format and its encoder settings + dimensions + fps + green screen + the engine's render revision) names the S3 object (`apps/api/app/services/render_formats.py::compute_render_hash`). Readiness is answered by a storage existence check. Do not reintroduce render-state columns on the projects table.

5. **Per-codec encoding facts live only in `apps/api/app/services/render_formats.json`** (read by `render_formats.py`, and by the agent package through its generated copy). Never hardcode a CRF at a call site. CRFs differ per codec (H.264=15, H.265=20, VP9=24; there is no quality choice), and ProRes accepts no CRF at all (uses a profile). Codec and container are coupled: VP9→.webm, ProRes→.mov. The engine maps each codec to its encoder and audio codec.

6. **"Rendering" is not a user-facing concept.** The UI has a single Download button. No user-visible string may mention rendering. `render` remains correct in backend code and logs.

7. **Containers must not invoke `uv`**: it exists only in the builder stage of `apps/api/Dockerfile`. The runtime image has the locked runtime dependencies and no dev tools (no pytest, ruff or mypy: tests run on the host with `uv run`), and its commands are the `/app/.venv/bin/` binaries directly (`uvicorn`, `celery`). If you break this, the stack fails at runtime.

8. **`POST /projects` accepts a user-supplied `video_url`, the SSRF guard in `apps/api/app/services/video_fetch.py` is load-bearing.** It validates scheme, resolves DNS, blocks private/link-local IPs, and re-validates on every redirect hop. Do not weaken it to simplify a test.

9. **Editor autosaves on debounce.** There is no Save button. Do not reintroduce one.

10. **There is no env file, and reintroducing one is a regression.** Application
    defaults live in `apps/api/app/core/config.py`; the compose files name only
    the credentials two services must agree on, the service topology, and
    per-service overrides. Compose auto-loads a `.env` on top of anything, so an
    env file lets an untracked copy silently pin settings. `check-compose.sh`
    holds every copy of a fallback equal to the others and to the code default.

11. **`docker-compose.yml` is the only compose file, and alone it runs the
    product.** An end user copies it and nothing else. Repository paths may
    appear only under `build:` and `develop:`, which Compose reads solely when
    building or watching. Never add a volume or config that needs a checkout.

12. **Exactly one host port is published: the web UI, on `0.0.0.0:5173`.**
    nginx proxies `/api`, `/ws` and the OpenAPI docs, so no other service needs a
    host port, do not add one back for convenience. Reach a service with
    `docker compose exec`, and the API through the web origin
    (`localhost:5173/api/v1/...`). The bind address is a documented security
    property (docs/self-hosting/security.md, SECURITY.md); changing it is an edit to that line, not a variable.

13. **Transcription between OpenCaptions components uses the transcription API and
    the shared `Transcript` schema** (`app/api/transcriptions.py`; the `opencaptions`
    provider and the iOS `ServerTranscriber` are its clients). Never a second format.
    The sample responses in `apps/ios/OpenCaptionsKit/Tests/OpenCaptionsKitTests/Fixtures/`
    are read by both the API and the Swift tests: change the contract in both.

14. **What was measured of each speech model lives only in `apps/api/app/services/speech_model_facts.json`**
    (served with the models as `facts`, and read by the agent package's `speech_models` tool through its
    generated copy), and `apps/api/tests/test_model_facts.py` holds it to the tables of
    `docs/project/speech-model-benchmarks.md`: a new measurement goes in both, and a newly offered model needs its
    entry.

## Layout

| Path | Owns |
|------|------|
| `apps/api/` | FastAPI + Celery workers. Pydantic models, Alembic migrations, services, tasks. |
| `apps/web/` | Vite + React frontend. The preview is the engine's WebAssembly build drawing over a `<video>`. Zustand state. A second entry (`demo.html`, `src/demo/`) is the static public demo site (see `docs/project/architecture.md`). |
| `apps/engine/` | Rust caption engine. The library draws frames and makes caption edits behind one C ABI (`include/`); the binary serves `POST /render` (FFmpeg decode, composite, encode, presigned upload). Fonts in `fonts/` are discovered, not listed. `transcript/` is its own crate in the same workspace: the transcript types, pauses and sentence ends, a speech model's pieces made into words, subtitle files read; it knows nothing of drawing and ships in the same library. |
| `apps/agent/` | The `opencaptions` npm package: an MCP server (`opencaptions mcp`) and a command line, over the API (typed against copies of the generated types in `src/generated/`, written by `scripts/generate-api-types.sh`) or, with no server set, on the computer (`src/local/`: sherpa-onnx, the engine's WebAssembly and `encode::plan` run by FFmpeg). Word edits go through the engine's WebAssembly (`make agent-engine`), never a reimplementation. `.claude-plugin/` at the root lists its Claude Code plugin (`apps/agent/plugin/`); `server.json` is its MCP Registry entry; `mcpb/` holds the Claude Desktop extension's manifest (`make agent-mcpb` builds the `.mcpb`). |
| `apps/ios/` | The iPhone/iPad/Mac app (one multiplatform target): SwiftUI views (`OpenCaptions/`) over the `OpenCaptionsKit` Swift package (models, engine actor, storage, editor logic, export). XcodeGen builds the project. macOS only, and outside `make ci`. |
| `docker-compose.yml` | The whole stack (invariant 11). The GPU worker is a `gpu` profile in it; the acceptance gate adds a small inline override. |
| `scripts/` | `ci-local.sh` (acceptance gate), `ci-shell.sh` and `engine-shell.sh` (a check's pinned container), `e2e.sh`, `check-compose.sh`, `check-version-sync.sh`, `generate-api-types.sh`, `release.sh`, plus `reset_password.py` (recovery without SMTP) `asc.py` (App Store Connect from the command line; the key stays outside the repository) and `weekly.py` (the store, crashes, the repository and the speech models on one page; it only reads). |
| `docs/` | The documentation, plain Markdown (guides, self-hosting, reference), built into the site in `apps/docs/`. `docs/project/architecture.md` is the design (the engine's detail is `docs/project/engine.md`): services, the job flow, the engine, data, security, configuration, the iOS app. Keep it current. |
| `apps/docs/` | The documentation site (Starlight). It owns no content: the pages are `docs/`. A broken link fails its build, which `make ci` runs. |
| `apps/blog/` | The blog at opencaptions.app/blog/ (Astro, posts are MDX in `src/content/posts/`). The web Dockerfile builds it into the demo site (`make build-demo`); its figures draw with the site's engine (`/engine/`) and read `apps/engine/testdata/` and the app's presets. |
| `Makefile` | All lifecycle targets (`up`, `watch`, `test`, `lint`, `generate-types`, etc). |

## Conventions

- **Commits:** Conventional Commits (`feat:`, `fix:`, `docs:`, `refactor:`, `chore:`).
- **Python:** ruff, 100-char line length, target py312, strict mypy, and an enforced mccabe complexity budget (`max-complexity = 10`). See `apps/api/pyproject.toml [tool.ruff]`.
- **TypeScript/JS:** biome (formatter + linter), 100-char line width, 2-space indent, double quotes, semicolons. See `apps/web/biome.json`.
- **Swift:** Swift 6 language mode (strict concurrency); logic goes in `OpenCaptionsKit` with tests, views stay thin. The engine is only called through the `CaptionEngine` actor.
- **Rust:** `cargo fmt`, `clippy -D warnings` for the server (the `server` feature: the render server's HTTP stack is not part of the library), `wasm32-unknown-unknown` and `aarch64-apple-ios`, edition 2024.
- **Strict TypeScript:** `tsconfig.json` sets `"strict": true`. No `as any`, `@ts-ignore`, or `@ts-expect-error`.
- **Words on screen are translated.** Web: `t("English text")` from `lib/i18n.ts` (or `msg(...)` for a text shown later through a variable), with the translations added to every `src/locales/*.json`; iOS: SwiftUI literals, `String(localized:)`, and the catalogs. The tests fail on a missing translation.
- **License:** AGPL-3.0-only, and contributors accept `CLA.md`.
