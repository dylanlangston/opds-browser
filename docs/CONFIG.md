# Settings file

Settings live on the card in the app's private storage as
`settings.txt` (`ctx.storage`). The format is one `key=value` per line,
percent-escaped (`%`, CR and LF), with the schema version in `v`.

## Current schema (v2)

```
v=2
active=1
folder=Downloads
lang=auto
theme=auto
log=off
s.1.name=Gutenberg
s.1.url=https://www.gutenberg.org/ebooks.opds/
s.1.user=
s.1.pass=
s.2.name=Calibre
s.2.url=https://calibre.example.com/opds/
```

- `active` is the 1-based source index. It resets to 1 on load when it is
  outside the source range.
- `folder`, `lang`, `theme` and `log` are global settings. `folder` is one of
  the writable public folders: `Downloads`, `Documents`, `Public`, `Pictures`
  or `Music`; any other value falls back to `Downloads`.
- Each source is `s.<n>.*`, numbered from 1 without gaps. Loading stops at the
  first missing URL. At most 64 sources are read.
- Credentials (`s.<n>.user` / `s.<n>.pass`) are XOR-obfuscated, not
  encrypted: the key ships in the app, so anyone with the card and the app can
  recover them. It only keeps them from being read at a glance. Legacy
  plain-text values still load.

## Versions

- **v1** had one catalog: `url`, `user`, `pass`.
- **v2** introduced multiple numbered sources (`s.<n>.*`).

The persisted field set and their defaults come from the `Settings` and `Source`
Caelum structs (`src/models/`), so adding a field there persists it without
touching the store.

A file without `v` is treated as v1. Every migration step lives in the
`MIGRATIONS` table in `src/store.lua` and is applied in order until the file
reaches `Store.VERSION`. Saving always writes the current version.

When the schema changes:

1. Add the new keys or meaning.
2. Increment `Store.VERSION`.
3. Add `MIGRATIONS[old_version]`. Never edit an existing step; old files must
   keep taking the same path.
4. Add a test in `tests/test_store.lua` that loads a file of the old version
   and checks the migrated result.
5. Update this file.

A file from a newer version loads best-effort: known keys are used, unknown
ones are ignored, and `future` is set on the result. Saving it rewrites the
current schema, so a downgraded app drops keys it does not know about.
