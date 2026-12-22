# <img src="icon.png" width="36" height="36" alt=""> OPDS Browser

An OPDS catalog reader for the Xteink X4 Pro e-reader. Bring your libraries
with you: browse, search, preview a book and download it straight to the reader.
Source, releases and issues live on
[GitHub](https://github.com/dylanlangston/opds-browser).

| Sources | Catalog | Book |
|---|---|---|
| <img src="screenshots/01-home.png" width="160" alt="Source list"> | <img src="screenshots/03-shelf.png" width="160" alt="Catalog feed"> | <img src="screenshots/05-book-detail.png" width="160" alt="Book details"> |

<img src="screenshots/flows/00-demo.gif" width="320" alt="A tour: catalogs, covers, the book page, downloads, search, settings, dark mode and RTL">

## Features

- **All your libraries in one place.** Add any OPDS catalog as a source. Each
  one keeps its own address and login.
- **Browse and search.** Walk a catalog's shelves the same way you would on the
  server, or search any catalog that offers it. Cover images include lazy
  JPEG/GIF/BMP/WebP codecs and a bounded SVG renderer.
- **Downloads you can trust.** Files are checked as they arrive and saved to
  the folder you choose.
- **Dark mode**, following the reader or forced on and off.
- **24 languages**, with a genuinely mirrored right-to-left layout for Arabic.
- **Made for e-ink.** Halftones instead of large black areas and calm,
  few-frame animations.

## More screens

|  |  |  |
|---|---|---|
| <img src="screenshots/02-catalog.png" width="160" alt="Catalog"><br>Catalog | <img src="screenshots/04-book-page.png" width="160" alt="Book page"><br>Book page | <img src="screenshots/06-downloaded.png" width="160" alt="Downloaded"><br>Downloaded |
| <img src="screenshots/07-search-results.png" width="160" alt="Search"><br>Search | <img src="screenshots/10-list-covers.png" width="160" alt="Library with covers"><br>Library with covers | <img src="screenshots/16-cover-formats.png" width="160" alt="Cover formats"><br>Cover formats |
| <img src="screenshots/08-settings.png" width="160" alt="Settings"><br>Settings | <img src="screenshots/12-turkish.png" width="160" alt="Turkish"><br>Turkish | <img src="screenshots/15-arabic.png" width="160" alt="Arabic"><br>Arabic (RTL) |
| <img src="screenshots/11-dark-mode.png" width="160" alt="Dark mode"><br>Dark mode | <img src="screenshots/13-marquee-a.png" width="78" alt="Marquee start"> <img src="screenshots/14-marquee-b.png" width="78" alt="Marquee later"><br>Marquee | <img src="screenshots/09-source-editor.png" width="160" alt="Source editor"><br>Source editor |

## Install

1. Build or download
   [`opdsbrowser.xtapp`](https://github.com/dylanlangston/opds-browser/releases).
2. Copy it to the root of the SD card.
3. On the reader open **All Files** (with the **All** filter), tap the package
   and choose **Install**.
4. Open **InkApp** from the side drawer, then tap **OPDS Browser**.

Works with Calibre-Web, Project Gutenberg, Wolne Lektury and other standard
OPDS catalogs, with basic auth, relative links and pagination.

## Releases

Versions are date-based, `YEAR.MONTH.DDHHMM` in UTC (for example
`2026.12.191927`). Releases are cut by running the **release** workflow
manually; it runs the quality gates, packs the app, syncs the version into
`inkapp.json` for the Touch Licorice listing and publishes the GitHub release.

## Development

```sh
make setup     # toolchain for the current machine or devcontainer
make check     # format, lint, tests
make package   # dist/opdsbrowser.xtapp
```

Try the app in your browser on the [live demo](https://dylanlangston.github.io/opds-browser/)
or read [CONTRIBUTING.md](CONTRIBUTING.md) for the full workflow and
[docs/](docs/) for the code style, settings format and localization guide.
`make shots` and `make flows` refresh the screenshots and GIFs.

## License

MIT. See [LICENSE](LICENSE).
