# Landing page

The GitHub Pages landing page and browser emulator live in this directory.

```sh
npm ci
npm run dev      # local dev server
npm run build    # static output in dist/
npm run preview  # preview the production build
```

## Stack

- Vite + TypeScript
- [EPaper Components](https://epaper-components.dev/) for the page chrome and
  emulator controls (`e-button`, `e-card`, `e-tag`, `e-input`, `e-statistic`).
- A light-DOM `<opds-emulator>` Web Component (`src/components/opds-emulator.ts`)
  that renders a 480×800 canvas and drives the bundle.
- [Fengari](https://fengari.io/) (Lua 5.3 in JavaScript) to run the actual
  minified InkApp bundle (`build/index.min.lua`).
- `src/emulator/` implements the host API: virtual `ctx.files`/`ctx.storage`
  with `localStorage` persistence for settings and credentials, live
  `fetch()` networking, an image header parser + HTMLImageElement renderer
  (with a cross-origin `<img>` fallback for cover hosts without CORS headers),
  Canvas 2D drawing, timers, input and the app download hooks.
- `scripts/prepare-app.mjs` runs `bundle.py`, minifies the bundle with
  `tools/minify.js`, and copies `opdsbrowser.lua`, the icon, screenshots, the
  demo GIF and the Open Graph banner into `public/` before dev/build.
- `og-banner.png` is the 1200×630 social card referenced by the meta tags in
  `index.html`; regenerate it with `.venv/bin/python tools/og_banner.py`.

## Behaviour notes

- **Real sources:** seeded catalogs are Project Gutenberg (OPDS 1.2) and Open
  Library (OPDS 2.0); added catalogs are fetched directly from the browser. The
  remote server must allow CORS (`Access-Control-Allow-Origin`) for OPDS feeds;
  Project Gutenberg and Open Library's OPDS endpoints do. Servers that block
  cross-origin reads show the app's normal "Could not reach the server" error.
  Cover images on servers without CORS are loaded as cross-origin `<img>`
  elements for display.
- **JSON decoding:** the emulator exposes a browser-backed `ctx.json` shim
  (`JSON.parse` + Lua table conversion) so OPDS 2.0 feeds decode without the
  Lua fallback's overhead; the app still keeps its fallback for hosts without
  the native API.
- **CORS preflight:** the browser shim drops the app's explicit `Accept`
  header from `fetch()` so the browser sends its CORS-safelisted default;
  Open Library allows only `Content-Type` and `Authorization` in
  `Access-Control-Allow-Headers`.
- **Open Library:** its OPDS 2.0 search results are often borrow-only or
  web-only, without a direct acquisition link; those rows are marked as having
  no downloadable file. Open-access results resolve their linked Internet
  Archive item and download its EPUB (or PDF) directly. Opening a borrow-only
  result still shows its cover, metadata and description (loading the work JSON
  when the feed has no description), with the Download button disabled.
  Archive.org borrowing is not supported in the emulator.
- **Color preferences:** the page has a light/dark/auto theme toggle in the
  top bar (`src/theme.ts`, persisted in `localStorage`). Auto follows
  `prefers-color-scheme`; an explicit choice overrides it for the whole page.
  The effective theme drives the emulator's `ctx.device:display().dark` (and
  reacts to live changes), so the app's own Settings → Theme still overrides
  it independently. The canvas renderer models host dark mode:
  foreground/background swap, inverted images unless `invert` is requested,
  and pattern/dither colors follow the requested ink/paper color.
- **Persistence:** the app's `ctx.storage` (`settings.txt`, including source
  addresses and XOR-obfuscated credentials) is mirrored to
  `localStorage['opds-browser-storage-v1']`. `Reset app` keeps saved
  sources; `Clear data` removes them.
- **Downloads:** when the app finishes writing a downloaded book into its
  folder, the host creates a Blob and triggers a real browser download
  (`<a download>`), and keeps a visible "save again" link in the emulator.
  When a source blocks CORS for the file itself (such as Project Gutenberg's
  EPUB downloads), the emulator falls back to a direct browser download in a
  hidden frame and keeps a "Direct download (browser)" link. The browser uses
  the server's filename for that fallback file.
- **Build:** the production bundle is not committed; `npm run build` regenerates
  `public/opdsbrowser.lua`. `site/dist` is deployed by
  `.github/workflows/pages.yml` to GitHub Pages.

Enable **Settings → Pages → Build and deployment → GitHub Actions** in the
repository settings once before the workflow can deploy.
