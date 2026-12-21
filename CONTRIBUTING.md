# Contributing

Bug reports, translations, catalog compatibility notes and code are all
welcome. This project is small, so a short issue or PR is enough.

## Before you start

- For a bug, include the reader model, firmware build, the catalog URL (if it
  is public) and what you expected. The issue template asks for these.
- For anything larger than a typo, open an issue first so the design can be
  agreed on before you write it.
- Never paste a catalog password or an access token into an issue or a commit.

## Setting up

You need Python 3.15, Node 26, `make` and a C toolchain. The devcontainer in
`.devcontainer/` has all of them.

```sh
make setup    # Python venv, pinned StyLua, Selene, Lua 5.5, npm packages
make check    # format check, lint, unit tests, UI tests
make package  # dist/opdsbrowser.xtapp
```

`make help` lists every target. `make test` runs the Lua and emulator suites
while you iterate; `make check` is the full gate.

To walk a real OPDS server end to end (credentials stay out of the repo):

```sh
OPDS_LIVE_URL=https://books.example.com/opds OPDS_LIVE_USER=... \
OPDS_LIVE_PASS=... .venv/bin/python tests/test_live.py
```

The emulator lives in the `x4pro-emu/` git submodule
([dylanlangston/x4pro-em](https://github.com/dylanlangston/x4pro-em); see its
`docs/x4emu.md`). Its `x4pro-net` branch adds opt-in wired networking for XTOS
Licorice 26121904:
patch a scratch flash copy with `x4pro-emu/tools/netpatch.py` and run
`x4pro-emu/.venv/bin/python x4pro-emu/tools/x4emu --name net run --flash
SCRATCH/flash-net.bin --sd SCRATCH/sd.img --net ...` to reach live HTTP/HTTPS
catalogs through QEMU's user-mode network. Wi-Fi and Bluetooth radios are still
not emulated.

To run a feed from the card inside the real firmware:

```sh
.venv/bin/python tools/emu_bundle.py  # dist/opdsbrowser-emu.xtapp: the hook is test-only
# card layout (app-private files use short names; see docs/HOST.md): feeds and drive.txt in
# /AppFiles/opdsbrowser/, the package in /XTApps/opdsbrowser/app.xtapp
# drive.txt: url=file://r1.xml + pages=N -> the hook opens the feed, pages it
# N times and appends progress and Lua heap to /AppFiles/opdsbrowser/auto.log
```

`tools/emufeed.lua` is included only by `tools/emu_bundle.py`; `make package`
never bundles it.

The streaming/async toolkit (`src/async.lua`, `src/stream.lua`,
`src/async_seq.lua`, `src/image/codec.lua`) is described in
[docs/TOOLKIT.md](docs/TOOLKIT.md).

## Landing page and browser demo

The GitHub Pages site lives in `site/` and is built with Vite, TypeScript,
Web Components and [EPaper Components](https://epaper-components.dev/). It
includes a live `<opds-emulator>` Web Component that runs the real bundled
InkApp Lua code in the browser using Fengari (Lua 5.3 in JS) against a virtual
filesystem. Sources are real OPDS catalogs fetched directly from the browser
(servers must allow CORS; Project Gutenberg's OPDS feeds do), settings and
credentials are saved in `localStorage`, and completed app downloads trigger a
real browser download.

```sh
cd site
npm ci
npm run dev      # local development server
npm run build    # static site in site/dist
npm run preview  # preview the production build
```

`npm run prepare-app` (run automatically by `dev` and `build`) bundles the app
with `bundle.py`, minifies it with `tools/minify.js`, and copies demo fixtures,
screenshots and generated covers into `site/public/`. The
`.github/workflows/pages.yml` workflow builds and deploys `site/dist` to GitHub
Pages on pushes to `main` or manually from the Actions tab.

## Commit messages

Use [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):

```
<type>[optional scope]: <description>

[optional body]

[optional footer(s)]
```

Common types: `feat`, `fix`, `perf`, `refactor`, `docs`, `test`, `build`,
`ci`, `chore`, `style`, `revert`. Keep the description imperative and under
about 72 characters; put the why in the body and mark breaking changes with
`!` after the type/scope or a `BREAKING CHANGE:` footer.

Examples:

```
feat(cache): add packed lossless LRU cover cache
fix(theme): preserve image colors on dark hosts
perf(image): speed up codecs with row-window layouts
docs(contributing): require conventional commits
```

## The loop

1. Write a failing test that describes the bug or the new behavior.
2. Make the smallest change that passes it.
3. Run `make check`.
4. If the screen changed, run `make shots` and `make flows` and commit the new
   images.
5. Open a pull request using the template.

Rules that the review will check:

- `make check` is green.
- Files stay around 150 lines. Comments are the exception: terse headers in dense codec code, per docs/STYLE.md.
- New user-visible strings are added to English and every other locale.
- A bug fix comes with a regression test.
- Vendored code is unchanged unless the patch is documented in
  `src/vendor/PATCHES.md`.

Read [docs/STYLE.md](docs/STYLE.md) for the reasoning behind the code style, and
[docs/LOCALIZATION.md](docs/LOCALIZATION.md) before touching strings.
[docs/HOST.md](docs/HOST.md) collects the host's memory and watchdog limits and
how the app stays within them.

## Layout

| path | what is there |
|---|---|
| `src/` | the app (MVVM: models, viewmodels, views, services) |
| `tests/` | Lua unit tests and the emulator UI suite |
| `tools/` | emulator harness, screenshot and GIF recorders, packer |
| `fixtures/` | captured OPDS feeds used by tests |
| `screenshots/` | stills and the GIF flows in `screenshots/flows/` |

`bundle.py` concatenates `src/` into `build/index.lua`, and the device loads
that one text chunk. Generated files under `build/` and `dist/` are ignored
and must not be edited by hand.

## Releases

Maintainers run the **release** workflow from the Actions tab. It runs the
quality gates, packs the app and publishes a GitHub release. Versions are
date-based semver: `YEAR.MONTH.DDHHMM` in UTC, printed by `make version`,
stamped into the package manifest and synced into `inkapp.json` for the Touch
Licorice app listing. Leave the version input empty to use now, or pass an
explicit semver to re-cut a version.

## Working with an AI assistant

AI-assisted changes are fine, under the same rules. See [AGENTS.md](AGENTS.md)
for the extra notes that apply to agents: they should read the style guide,
check the SDK docs instead of guessing API names, keep the diff focused, and
run the tests before proposing anything.
