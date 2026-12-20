# VP8 luma decoder

Decodes still WebP images that carry a `VP8 ` lossy payload into 8-bit luma.

- Keyframes only, no inter frames and no loop filter. That is what a still
  WebP contains.
- Luma only. Chroma tokens are still parsed to keep the arithmetic stream in
  sync, but chroma is not reconstructed.
- The 340x510 CWA cover decodes in about 0.25 s on desktop Lua 5.5. It is the
  slow fallback: the app prefers the original JPEG from a Calibre-Web session
  when it can get one.

`decoder.lua` is the entry point (`decode(webp_bytes)` returns
`{ width, height, pixels }`). `tests/test_vp8.lua` pins a 64x64 reference
decode, `tests/test_vp8_modes.lua` checks the 4x4 predictors, and
`tests/test_images.py` covers the JPEG/PNG/GIF codecs.
