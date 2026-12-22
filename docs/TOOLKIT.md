# Streaming and async toolkit

The host runs Lua in a small heap with a callback time budget and a shared
storage quota. Large files and images therefore never sit in memory as a whole:
they move through bounded chunks, decode in slices and can be cancelled.

## Modules

- **`src/async.lua`** - cooperative tasks on top of `ctx:after`. `Async.bind(ctx)`
  is called in `on_load`. A task runs in slices, yields through `Async.checkpoint()`
  (after `SLICE_STEPS` checkpoints or `SLICE_MS`), sleeps with `Async.sleep(ms)`
  and awaits callback APIs with `Async.await(function(resolve) ... return cancel end)`.
  `Async.cancel(task)` cancels cooperatively and runs the task's `on_cancel`.
  Each slice calls `ctx.budget:extend()` and feeds `ctx.longtask`/`ctx.watchdog`
  when present (`longtask`/`watchdog` are absent on 26121904; see
  [HOST.md](HOST.md)). The first slice runs eagerly, so short work completes in
  the caller's tick.
- **Colorless style.** Functions that wait (`Session.request`, `Session.login`,
  `Webcover.fetch`, codecs, `Stream` helpers) look ordinary: they take inputs
  and return values, suspending the current task internally via
  `Async.await`/`Async.checkpoint`. Only the boundary that starts background
  work creates a task (`Async.spawn`), and cleanup is registered with
  `Async.on_cancel(fn)`. View drawing (`on_draw`) stays synchronous; never call
  a suspending helper from a non-yieldable callback (metamethods, `gsub`
  callbacks, `table.sort` comparators).
- **`src/stream.lua`** - chunked I/O over `ctx.files`: `Stream.reader` (pull
  chunks, seek, progress, cancellation), `Stream.writer` (buffered
  `write`/`append`; oversized writes are split at the chunk size), `Stream.bytes`
  (bounded-window random-access byte source for decoders), `Stream.copy` and
  `Stream.file_to_file`. Reads stay under the host's 64 KB single-read cap.
- **`src/async_seq.lua`** - F#-style combinators over pull producers:
  `map`, `filter`, `choose`, `take`, `takeWhile`, `chunkBytes`, `fold`, `iter`,
  `collect`, `to_writer` and `pipe`; consumers call `Async.checkpoint()`.
- **`src/image/source.lua`** - `Source.of` wraps strings or accepts any object
  with `byte(pos)`, `sub(a, b)` and `size()`; `Source.view` exposes a slice of
  another source (used for WebP payloads).
- **`src/image/codec.lua`** - sniffs the format and dispatches to lazily loaded
  format modules through `src/image/lazy.lua`: JPEG (1/8-scale rows), GIF, BMP
  and WebP/VP8 return a streaming job
  `{ width, height, run = function(self, emit) ... end }`; PNG uses the host's
  native decoder (`ctx.image:decode`). `Codec.to_png` / `Codec.png_bytes` load
  the JPEG/GIF/BMP/WebP module plus the PNG encoder, while `Codec.svg_bmp`
  rasterizes an SVG cover to grayscale BMP bytes for the native decoder. WebP
  parsing walks through a `VP8X` canvas chunk to the embedded `VP8 ` or `VP8L`
  chunk, keeping the canvas size and animation flag when present, and
  VP8X-wrapped `VP8 ` payloads decode like plain WebP.
- **`src/image/svg.lua` and `src/image/svg/`** - bounded SVG subset renderer
  (`Svg.decode`, `Svg.bmp`, `Svg.decode_bmp`, `Svg.is_svg`). Parses shapes,
  paths/arcs, inline/CSS styles, gradients and bitmap text into flat shape
  records, then rasterizes fixed 4-row bands into RGBA bytes or incremental
  grayscale BMP rows with `Async.checkpoint()` cancellation. Inputs are capped
  at 256 KB (`Svg.MAX_BYTES`), 128 shapes, 2048 points/subpaths, 384 px per
  side and 65536 output pixels; malformed or oversized input returns `nil`.
  `src/css_values.lua` supplies only the color parser used by SVG styles;
  `Image.svg_root` / `Image.SNIFF_BYTES` scan up to 64 KB of prolog for SVG
  sniffing. Feed/fullscreen/web cover paths rasterize SVG covers through
  `Codec.svg_bmp` and cache the resulting BMP.
- **Lazy image modules** - `bundle.py` builds `lazy_img_{jpeg,gif,bmp,webp,png,svg}`
  as separate code-section files. The entry exposes shared base modules through
  `_G._OPDS_SHARED`; `require` loads a format module on first use and the
  wrapper in `src/image/lazy.lua` caches it. The package code section is kept
  above 512 KB (with `lazy_img_svg` and `lazy_img_webp` left unminified) so the
  firmware streams code files from the card instead of decrypting the whole
  section into RAM at launch.

## Codec rules

- A decoder exposes `open(source, opts)` returning a job whose `run(emit)`
  calls `emit(row, y)` top-to-bottom and checks `Async.checkpoint()` in its
  inner loops (and `opts.token` on rows/blocks).
- The PNG encoder (`src/image/png.lua`) writes IHDR, then IDAT chunks from a
  rolling buffer, and IEND; CRC32 uses `ctx.hash:crc32` when present (with
  signed/unsigned 32-bit normalization) and falls back to nibble lookup tables,
  while Adler32 uses bulk integer sums so the checksums are exact on the 32-bit
  Lua number model.
- `max_pixels` caps output size and `opts.token.cancelled` stops the job with
  `nil, 'cancelled'`.

## Caches

Cover PNGs (8-bit grayscale, no quality loss) and small raw PNG/BMP covers are
stored byte-for-byte in an append-only two-pack store (`src/packstore.lua`, `pack1.bin`/`pack2.bin`) with
an LRU index in `cpack.idx`: the host file API has no random write or
truncate, so records are appended and the index maps keys to offset/length.
`Covercache` (in `src/viewmodels/covercache.lua`) touches entries on load and
evicts least-recently-used ones when the entry count (2048), the byte cap
(32 MB, SD storage - not RAM) or the per-record cap (256 KB) is reached. The index is held in flat arrays (sorted keys
plus parallel offset/length/stamp arrays) to respect the ~1 MB InkApp heap. Dead bytes are reclaimed by compacting live records into the
alternate pack (checkpointed so compaction can yield), writing the index, then
removing the old pack. A quota guard evicts covers if the app folder approaches
the host's file/byte limits, `sweep()` removes stale temp files on startup, and
legacy per-file `cover_*.png` caches are cleaned up once.
