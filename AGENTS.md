# Notes for AI agents

Read [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/STYLE.md](docs/STYLE.md) first.
They apply to you.

- Keep the change focused. Do not rewrite unrelated files or reformat the tree.
- No comments in app code, except the terse codec headers described in
  docs/STYLE.md. Keep files around 150 lines; split when a file stops being readable.
- Match existing patterns before inventing a new one.
- Do not edit `src/vendor/`. Vendor patches are documented in
  `src/vendor/PATCHES.md` and nowhere else.
- Do not edit generated files under `build/` or `dist/`.
- New user-visible strings go into `src/i18n_data/en.lua` and every other
  locale. The parity test will tell you which ones are missing.
- Write or update a test with every behavior change, then run `make check`.
- Never invent `ctx` method names or signatures. The XTApp API reference is not
  in this repository; if it is not available, say a method is unverified instead
  of guessing. Do not assume desktop Lua behavior: the sandbox has no `io`,
  `os` or `package`.
- If a device behavior or a credential is unknown, say so instead of guessing.
- In a PR description, list what you ran and what you could not verify.
