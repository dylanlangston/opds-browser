# Style guide

This is how the code is written and why. The hardware sets the constraints: a
480x800 e-ink screen, a small heap, Lua 5.5, and a sandbox without `io`, `os` or
`package`. Most rules below exist because of that.

## Architecture

The app follows MVVM:

- **Models** (`src/models/`) are data. They are Caelum typed structs
  (`Source`, `Book`, `Download`, `Settings`) or small data modules (`Mime`),
  not behavior-heavy classes.
- **ViewModels** (`src/viewmodels/`) own state and decisions. `state.lua` is the
  single state table; the others are functions over it (`catalog.lua`,
  `download.lua`, `search.lua`, `preferences.lua`, `covers.lua`, `pulse.lua`,
  `marquee.lua`, `host.lua`, `nav.lua`, `anim.lua`, `covercache.lua`,
  `session.lua`, `webcover.lua`).
- **Views** (`src/views/`, `src/ui/`) draw and register hit regions. They do not
  fetch, parse or persist.
- **Services** (`src/opds.lua`, `src/net.lua`, `src/store.lua`, `src/i18n.lua`)
  know nothing about screens.

Data goes one way: an input calls a viewmodel, the viewmodel updates state and
calls `ctx.invalidate()`, and the view draws from state.

## Functional and object-oriented, together

Use a function when there is no identity to keep. `opds/stream.lua`,
`opds/pages.lua`, `opds/url.lua` and the views are tables of functions; state is
passed in and results are returned.

Use an object when something has identity and configuration: Caelum structs for
records, the `Host` object in the emulator, the XML parser instance. Do not build
class hierarchies for their own sake.

Prefer returning `nil, reason` over raising. The view maps reasons to localized
messages.

## Data-oriented design

The reader has little RAM and the network is untrusted, so data is kept small and
flat:

- Stream XML with a SAX handler; never build a DOM of a catalog.
- Keep byte offsets instead of copies. `opds/pages.lua` scans a saved feed once,
  records where each page starts, and materializes only the page on screen.
- Use arrays of plain records and fixed caps (`MAX_ENTRIES`, `MAX_PAGES`,
  `MAX_PAGE_BYTES`) so a hostile feed cannot grow the heap without bound.
- Read files in 64 KB chunks. `ctx.files:read(name)` returns at most 64 KB even
  when the file is larger.
- Avoid per-frame allocation. Reuse tables, and release decoded cover images
  when the cache evicts them (the host allows 8 images per session).
- Guard every host call that can fail with `pcall`, and clean up partial files
  when a download fails.

## Files and naming

- One concern per file, around 150 lines. The limit is a readability guide, not a hard cap: split when a file stops fitting in your head.
- `snake_case` for functions and locals, `PascalCase` for module tables.
- Short names only in short scopes (`g`, `f`, `S`, `H`).
- Comments are the exception, not the default. A name that needs a comment
  needs a better name, or the logic needs to be split. The exception is dense,
  performance-shaped code (image codecs, bit readers, arithmetic decoders):
  there a short file header explains the purpose and the odd-looking shape, and
  a rare inline note explains a non-obvious bit trick. Terse, Torvalds style,
  never decorative.
- Returns are explicit (`return true`), and empty branches are written out
  rather than hidden.

## Tests

- Write the failing test first, then the fix (TDD).
- Lua unit tests (`tests/test_*.lua`) cover parsing, networking, storage,
  models, theme, i18n, the image codecs, the VP8 predictors, Caelum, the guard,
  logging, placeholders and the book cover.
- Emulator UI tests (`tests/test_ui.py`) drive the real app through the XTApp
  host stubs and assert on what is drawn and what is requested.
- Every bug gets a regression test. Fixtures are real captures from real
  catalogs when possible.
- `make check` is the gate: StyLua, Selene, unit tests on Lua 5.4, Lua 5.5 and
  the 32-bit `LUA_32BITS` number model, and the UI suite. `make package`
  repeats the UI suite against the minified bundle.

## Dependencies

Prefer a well-tested LuaRocks library over hand-rolled code, but vendor it with
its license and record every patch in `src/vendor/PATCHES.md`. The sandbox has no
`package`, so vendored code must not require a loader.

## Formatting and linting

- StyLua formats; Selene lints against the Lua 5.1 standard library, which keeps
  the vendor code and the app inside the same compatible subset.
- Do not fight the formatter. If output is ugly, rename or restructure.
