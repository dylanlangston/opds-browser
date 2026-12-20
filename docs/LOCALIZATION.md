# Localization

The app speaks every locale the firmware offers, plus automatic.

## Where strings live

One catalog per locale in `src/i18n_data/`, named after the firmware code:
`en.lua`, `tr.lua`, `zh.lua`, `zh_TW.lua`, `bo.lua`, and so on. Each file
returns a nested table:

```lua
return {
  app = { title = 'OPDS Browser' },
  nav = { next = 'Next', prev = 'Previous' },
  settings = { language = 'Language' },
}
```

`src/i18n.lua` looks a key up in the selected locale, falls back to English,
and finally returns the key itself. Missing keys therefore never crash the
app, but they do show English, which is why the parity test exists.

## Rules

- English (`en.lua`) is the source of truth. Add a key there first.
- Every locale must define every English key. `tests/test_i18n.lua` checks this
  and fails the suite otherwise.
- Keep placeholders exactly as written: `{name}`, `{author}`, `{err}`. They are
  replaced at runtime. A translated placeholder is a bug.
- Translate the meaning, not the words. Settings labels are short because the
  row is 64 px tall; long strings are truncated with an ellipsis.
- Leave product and format names alone: `OPDS`, `EPUB`, `URL`, and the catalog
  names users typed in.
- Arabic mirrors the whole layout: widgets, alignment and the book frame all
  have right-to-left variants. Other locales are left-to-right.
- Tibetan (`bo.lua`) currently mirrors English. It is wired up so the parity
  test stays useful; a native translation is welcome.

## Testing a translation

```sh
make check
```

To see it: open Settings, tap Language until the locale appears, then walk the
screens. `tools/shot.py` and `tools/record.py` accept a `locale` argument in the
host setup if you want a screenshot in that language:

```python
Host(ROOT, workdir(), locale='tr')
```

## Adding a new locale

1. Copy `en.lua` to `<code>.lua` and translate it.
2. Add it to the `Catalogs` table and the `I18N.languages` list in
   `src/i18n.lua` (the list is what the Settings screen cycles).
3. Add the language's endonym to the list, for example `{ 'sv', 'Svenska' }`.
4. Run `make check`, then open Settings and switch to it.

## Script notes

- Chinese has two catalogs: simplified (`zh`) and traditional (`zh-TW`, used for
  `zh_TW`, `zh_HK` and `Hant` firmware locales).
- Japanese, Korean, Chinese and Tibetan glyphs depend on firmware fonts. The
  small font may lack CJK on some devices, so avoid putting essential text only
  in a small label.
- Arabic reads right to left and is the only mirrored locale (`I18N.RTL`).
