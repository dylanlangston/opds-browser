# Host limits

What is known about the InkApp host this app runs in. The official API
reference is not in this repository, so numbers below come from documentation
published by other InkApp developers, with its source, or from probe apps
verified in the emulated XTOS Licorice 26121904 firmware (API 2.43). Emulator
observations are marked as such; device timing and unprobed limits are
unverified.

## Memory

- **The app heap is about 1 MB.** A quoted datapoint from the firmware notes of
  [touch-licorice-apps](https://github.com/omer-faruq-xteink/touch-licorice-apps/blob/main/docs/firmware-notes.md):
  "Articles of 20 000 characters lay out fine within the 1 MB heap."
- The app calls `ctx.gc:collect()` at startup, after large feed scans and
  page turns, and when cover tasks finish. Feature-detected; hosts without
  `ctx.gc` keep relying on the Lua collector. This keeps parse and image
  decode garbage from peaking on the real device's tighter free heap: on the
  emulated 26121904 firmware with a 180-book Calibre-Web feed and WebP cover
  decoding, `ctx.gc:count()` peaked around 2.5 MB before explicit collection
  and stayed near 1.15 MB after it.
- **Storage** (`ctx.storage` / `ctx.files`, the SD sandbox) has a quota of
  `{max_bytes = 134217728, max_files = 512}` (same source).
- **Package sections** ([x4pro-emu](https://github.com/dylanlangston/x4pro-em/blob/x4pro-net/docs/licorice-apps.md)):
  code up to 512 KB in RAM, then streamed per file from the card up to the 1 MB
  single-file limit; assets up to 1 MB, data at most 128 files, assets at most
  2048 files. The current package is 536,096 B with a 533,860 B streamed code
  section in 7 files: 411,681 B entry plus lazy modules for JPEG (10,946 B),
  GIF (8,255 B), BMP (2,705 B), PNG (5,320 B), WebP/VP8 (42,240 B) and
  SVG/color parsing (51,969 B). Only the base dispatcher and a format's module
  are loaded for a given cover; the SVG and WebP lazy files stay unminified to
  keep the code section over the 512 KB streaming threshold.

## Sandbox paths

Verified in the emulated Licorice firmware (XTOS `26121904`) by printing
`ctx.files.path` on screen:

- **`ctx.files` is rooted at `/AppFiles/<app_id>`** (`/AppFiles/opdsbrowser`
  for this app) on the SD card, not at the package directory.
- `ctx.storage` is the package's own data directory,
  `/XTApps/<app_id>/files` - `settings.txt` written there is the one the app
  reads. Keep the two apart: `ctx.files:read(name)` never sees a file put in
  the package directory.
- **Public-folder names can be full UTF-8 titles.** The host contract allows
  1-128 byte UTF-8 names in `Downloads` and the other public folders, with no
  control characters or `/ \ : * ? " < > | ~`, no leading dot, no trailing dot
  or space, and no Windows reserved stem. Verified in emulated Licorice
  26121904: `/Downloads/Alice's Adventures in Wonderland.epub` round-trips
  through `write`, `exists`, `size`, `list` and `read` under its full name.
  Downloads use the full sanitized book title and full extension. Fixture
  feeds and app-private files keep short names (`c1.xml`, `opds.log`,
  `pack1.bin`/`pack2.bin`, `cpack.idx`).
- **The sandbox has no `collectgarbage`, `load`, `loadstring`, `os`, `io` or
  `package`.** Calling `collectgarbage` aborts the app; the host offers
  `ctx.gc:collect()` and `ctx.gc:count()` instead. The global `require` loads
  source modules from the package code section by name and caches the returned
  table permanently. `coroutine` (create/yield/resume/wrap/status), `table`,
  `string` (including `string.pack`), `math`, `utf8`, `select`, `string.format`
  and `pcall` are present.
- **`ctx.files:append`, `write`, `read`, `size`, `exists`, `remove`, `list` and
  `folder` exist.** Reads are capped at 64 KB per call; larger reads return nil
  instead of truncating. `write`/`append` accept up to 256 KB per call.
  `ctx.files:folder(name)` accepts only the nine fixed public folders; the
  writable ones are `Downloads`, `Documents`, `Public`, `Pictures` and `Music`.
  Settings only allow those five, and an unknown saved folder falls back to
  `Downloads`.
- **`ctx.net:request` allows one unfinished request at a time.** It returns
  `job, err`; while another request is in flight or a cancelled request is
  still aborting it returns `nil, 'busy'`. The response table carries `ok`,
  `err` (`timeout`, `io_error`, `limit_exceeded`, ...) and `saved`. A response
  body kept in Lua is capped at 131072 bytes; saved files can be up to 8 MB.
  `Net.get` retries busy starts with `ctx.after`, handles `ok`/`err`/`saved`,
  and only reads a saved file when the host reports it was written.
- **The native image decoder handles PNG/JPEG/BMP up to tested 281 KB input.**
  Verified in the emulated 26121904 firmware: `ctx.image:decode` decoded a
  281030-byte PNG and a 167168-byte JPEG, returning 480x360 images (the output
  long side is capped at 480 px without options). It rejected GIF and WebP
  with `invalid_argument`, and probes confirmed `max_w`/`max_h` scale the
  output (a 40x30 input with `max_w=20` returned 20x15). The app hands
  PNG/JPEG/BMP files up to 280000 bytes to the native decoder in both
  `covers.lua` and `coverfull.lua` (a conservative cap below the tested
  281030-byte input) and keeps the Lua codecs for WebP/GIF, the lazy SVG
  rasterizer for SVG covers, and larger or unsupported inputs. Inputs above
  the tested size are unverified; the earlier
  1400x2100 JPEG (662 KB) returned nil. The harness models the option and
  runtime-image limits. A session can hold at most 8 runtime images (524288
  bytes total), so Covers keeps 7 row thumbnails on the feed, retains at most
  5 covers plus the book cover when a book opens, and releases the fullscreen
  cover and old covers explicitly. On app leave it clears all cached covers,
  releases the book-frame image and cancels pending summary and book-link
  requests.
- **Folder handles** have been verified for `exists`, `write`, `append`, `size`
  and `remove`; `read`/`list` are used only when present (redownload staging
  falls back to direct writes otherwise). Whether `ctx.files:list()` and
  folder accounting recurse into subfolders is not verified yet; the cover
  quota guard works from the entries it can see and keeps its own pack files
  bounded independently.

## Native host helpers in XTOS Licorice 26121904

Verified with probe apps in the emulated XTOS Licorice 26121904 firmware
(`ctx.api` reports 2.43); device timing is unverified. On this build `ctx`
exposes:

- `ctx.json` with `decode`, `encode` and `null`. Objects and arrays decode to
  tables, `ctx.json.null` is a userdata sentinel, and invalid input returned
  `nil` plus an error string in the probe.
- `ctx.base64` with `encode` and `decode`, and `ctx.hex` with `encode` and
  `decode`. Both decoded and encoded strings round-trip in the probe; the book
  frame decoder uses `ctx.hex:decode` when present.
- `ctx.url` with `encode`, `decode` and `query`. The probe returned
  `ctx.url:encode('a b&c') == 'a%20b%26c'`,
  `ctx.url:decode('a%20b') == 'a b'` and
  `ctx.url:query({a='1', b='x y'}) == 'a=1&b=x%20y'`. Full reserved-character
  parity with the app's Lua `URL.urlencode` (used by OPDS search and login)
  was not probed, so `src/opds/url.lua` keeps its Lua implementation.
- `ctx.hash` with `crc32`, `hmac_sha256`, `md5`, `sha1` and `sha256`. The
  digest calls return binary strings; `ctx.hash:crc32('abc')` returned the
  number `891568578` (standard CRC32). The device Lua uses 32-bit numbers
  (`math.maxinteger == 2147483647`), so the PNG checksum adapter accepts
  either signed or unsigned 32-bit values and falls back to pure Lua on an
  error, non-integer or out-of-range result.
- `ctx.zlib:decompress` decompresses a zlib stream; invalid input returned
  `nil, 'invalid_argument'` in the probe.
- `ctx.crypto` with `aes_gcm_decrypt`, `aes_gcm_encrypt`, `p256_ecdh`,
  `p256_keypair`, `p256_public`, `rsa_sign`, `rsa_verify`, `x25519`,
  `x25519_keypair` and `x25519_public`. The app does not use these yet.
- `ctx.perf:info()` returns a table with `asset_hit`, `asset_miss`,
  `cmd_count`, `draw_frame`, `draw_us`, `image_count` and `tick_us`.
- `ctx.budget:extend()` exists and returned `true` with no argument; probes
  passing an argument also returned `true`, but no argument or period
  semantics are published. `ctx.gc:collect()` and `ctx.gc:count()` also exist.
- `ctx.longtask` and `ctx.watchdog` are **absent** from `ctx` on this build:
  the probe's key list has neither. The app's `longtask`/`watchdog` calls are
  feature-detected and become no-ops here; other firmware versions are
  unverified. `ctx.budget` is present, so long work extends it while still
  yielding in bounded slices.

## Dark mode and images

The firmware's dark mode (`fw/dark=1`, probed via `ctx.device:display().dark`)
inverts images drawn with `g:image` by default. Passing `{ invert = true }` in
the draw options cancels that inversion and keeps the image in its original
colors. `Canvas.proxy` adds `invert = true` for every image draw when the host
display is dark, so covers, thumbnails and the 3D book frame stay original
while the surrounding UI follows the selected theme. The test harness models
the same rule. In dark themes (`S.dark`) the book page uses the generated
`DARK_LTR`/`DARK_RTL` frame variant: same rendered book/spine shading, black
page background and inverted (light) drop shadow, with a black cover window.

## Measured cost in the emulated firmware

Guest-clock timings in the emulated firmware (instruction-scaled, same Lua
runtime as the device; device wall-clock timing is unverified) for cover
decoding:

| Input | Work | Time |
| --- | --- | --- |
| 64x64 WebP | Lua VP8 decode | 0.20 s |
| 170x255 WebP (`/cover/<id>/sm`) | Lua VP8 decode to BMP | 1.78 s |
| 340x510 WebP (fullscreen cover) | Lua VP8 decode to BMP | 6.4 s |
| 1400x2100 JPEG (`/cover/<id>/og`) | Lua JPEG parse, 1/8 scale | 10.8 s |
| 281030-byte PNG | native decode to 480x360 | 0.29 s |
| 167168-byte JPEG | native decode to 480x360 | 0.33 s |

The `/og` fallback also needs the login round-trips and a 662 KB download, so
the app tries `/sm` WebP first and keeps the streamed `/og` path as fallback.
Decoded thumbnails are stored as BMP in the packed cache; later feed loads and
fullscreen opens read the cached BMP without repeating the Lua decode. Servers
that return JPEG from `/opds/cover/<id>` (Calibre-Web Automated after PR #1721)
skip the Lua path entirely. High-resolution fullscreen covers load in the
background over the low-resolution preview and are cached separately with an
`f` suffix on the CWA cover key.

Cover requests from the queue, fullscreen loader and Calibre-Web `/sm`/`/og`
paths share `Image.ACCEPT`:
`image/png, image/jpeg, image/bmp, image/gif, image/svg+xml, */*;q=0.1`. Native-decoder
formats are preferred and WebP is not listed explicitly; it remains accepted
through the `*/*` fallback and Lua codec path. Explicitly advertising WebP can
make servers return lossless VP8L WebP, which the VP8 path does not decode.

## Long work, budget and watchdog

Verified in the emulated 26121904 firmware (API 2.43): `ctx.longtask` and
`ctx.watchdog` are absent, while `ctx.budget` exists and `ctx.budget:extend()`
returns `true`. Notes that describe `ctx.longtask`/`ctx.watchdog` with
`start`/`feed`/`stop` do not apply to this build; behavior on other firmware is
unverified. **No budget or watchdog period is published**, so the app does
not guess one:

- Work that can grow with the input is split into bounded steps
  (`src/opds/pages.lua`, at most 16 KB per step) and driven within a 500 ms
  budget per callback (`src/viewmodels/catalog.lua`), yielding through
  `ctx:after` so the event loop and the loader can run.
- `src/async.lua` calls `ctx.budget:extend()` at each slice and feeds
  `longtask`/`watchdog` only when the host exposes them; both are
  feature-detected and no-ops on 26121904. Catalog feed scanning also extends
  the budget as it steps (and feeds `longtask`/`watchdog` when present), and
  `Download` extends it between range requests.
- Image decoders have their own work caps: JPEG 1M output pixels and 4M
  blocks, GIF and VP8 262144 pixels, XML 64 levels and 4096 nodes.

## Back key and configured back gesture

The InkApp API 2.x contract (section 4) delivers every back action as a
`key` event (`key = 'back'`, `phase = 'down'` then `'up'`): a physical
Back key, a tap of the X4 Pro Home key when Settings -> Buttons -> Bottom
touch area -> Tap is Back, keyboard Esc or Backspace, and the user-configured
screen-edge back gesture. No `ctx` API reads or changes those gesture
settings, so the app does not implement its own edge-swipe detector;
`src/main.lua` handles `key = 'back'` and returns `Catalog.back()`, which
returns `false` on the home screen so the host can exit.

In emulator build 26121904 a left-edge swipe arrived at a probe app as
pointer events (`gesture = 'swipe_right'`) instead of a synthesized `back`
key; on-device behavior for that build is unverified.

## How this is kept honest

- `tests/test_opds.lua` drives the step machine and checks the scan is split.
- `tests/test_ui.py` checks an end-to-end huge-feed load calls `start`, more
  than one `feed`, and `stop`, so a scan that runs unwatched in one callback
  fails locally. The UI harness models `longtask` even though the emulated
  26121904 firmware does not expose it.
- `tests/test_checksum.lua` injects fake native `ctx.hash:crc32` results,
  including signed and unsigned high-bit values, and checks the PNG writer
  still matches its golden bytes. `tests/test_bookcover.lua` checks the
  native/fallback hex packing branches, and `tests/test_ui.py` checks the
  raised native cover input cap.
- The cap tests live in `tests/test_image.lua`, `tests/test_images.py`,
  `tests/test_xml.lua` and `tests/test_opds.lua`.

## Running the real firmware (optional)

[x4pro-emu](https://github.com/dylanlangston/x4pro-em) (a fork of
[kycube/x4pro-emu](https://github.com/kycube/x4pro-emu)) boots an unmodified
X4 Pro firmware under QEMU, including XTOS Licorice and its Lua host; it is
vendored as the `x4pro-emu/` submodule on its `x4pro-net` branch. It needs a
flash dump of your own reader (it holds your Wi-Fi credentials, so keep it
local) and a QEMU build; the devcontainer installs the build dependencies.

- Wi-Fi and Bluetooth radios are **not** emulated. The submodule's `x4pro-net`
  branch adds an opt-in wired path for XTOS Licorice 26121904: `tools/netpatch.py`
  patches a scratch flash copy with an lwIP Ethernet agent and `x4emu run --net`
  attaches QEMU user-mode networking, which reaches live HTTP/HTTPS OPDS
  catalogs. Without `--net` (or with an unpatched image), feeds can be served
  from the card with `tools/emu_bundle.py` for rendering, themes, fonts, image
  decoding and `ctx.state` behavior.
- Dump the firmware over the USB Serial/JTAG port (the reader shows
  `303a:1001` on USB; USB disk mode is only the SD card); keep the dump local
  because it contains Wi-Fi credentials.
- Our host's Lua names are visible in a dump: `save_state` and the
  `xtapp-save/v1` / `state.xtsv` strings are the state API.
