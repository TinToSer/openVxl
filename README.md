# openVxl

**Read, write, calculate and protect Excel (`.xlsx`) workbooks in pure V.**

openVxl is a pure V port that fuses the feature sets of two mature libraries:
[excelize](https://github.com/qax-os/excelize) (Go) and
[openpyxl](https://foss.heptapod.net/openpyxl/openpyxl) (Python). It has no C
dependencies at all: DEFLATE, ZIP, XML, number formatting, the formula engine,
AES/SHA encryption and the OLE2 container are all written in V.

```v
import openvxl

mut wb := openvxl.new_workbook()
mut ws := wb.sheet('Sheet1')!
ws.add_row('Product', 'Units', 'Price')!
ws.add_row('Widget', 120, 2.5)!
ws.set_formula('D2', 'B2*C2')!
ws.set_style('A1:D1', openvxl.Style{ font: openvxl.Font{ bold: true } })!
wb.calculate()!                       // fills in cached formula results
wb.save('book.xlsx')!
```

## Highlights

| Area | What you get |
|------|--------------|
| **Cells & sheets** | Typed values (`string`, ints, floats, `bool`, errors, dates, rich text), formulas, array formulas, sheets (create / copy / move / rename / delete / hide), merged cells, rows & columns (width, height, hide, outline), freeze panes, insert / remove rows & columns **with Excel's reference adjustment**, move ranges, duplicate rows |
| **Styles** | Fonts, fills (solid, pattern, gradient), borders, alignment, protection, number formats, named styles incl. Excel's built-ins (Good / Bad / Heading 1 …), conditional-format dxfs. Styles are de-duplicated; `update_style` edits styles in place |
| **Number formats** | A real format-code engine: sections, conditions, colours, `0 # ?`, thousands & scaling, `%`, scientific, fractions, dates, `[h]:mm:ss`, text, `General`, **multi-locale formatting** (`en-US`, `de-DE`, `fr-FR`, `es-ES`, `it-IT`, `pt-BR`, `ja-JP`, `zh-CN`), and Excel's 15-digit rounding (`2.675` → `2.68`) |
| **Formulas** | Tokenizer + translator, parser, evaluator and **400+ functions** (math, statistics & distributions `T.DIST`/`CHISQ`/`F`/`GAMMA`/`BETA`/`LINEST`/`AGGREGATE`, text & regex `REGEXMATCH`/`TEXTSPLIT`, logical, lookup incl. `XLOOKUP`, date/time, financial, engineering & complex numbers + `CONVERT`, matrix `MMULT`/`MDETERM`/`MINVERSE`, database `DSUM`/`DGET`…, Excel 365 **`LET`/`LAMBDA`/`MAP`/`REDUCE`/`SCAN`/`BYROW`/`BYCOL`/`MAKEARRAY`/`VSTACK`/`HSTACK`/`SORTBY`/`TAKE`/`DROP`**), **dynamic array spilling + `#SPILL!`**, **3-D sheet references** (`Q1:Q3!A1`), cross-sheet references, defined names, table structured references (`Sales[Qty]`, `[@Price]`), **custom UDFs**, **iterative calculation**, **formula auditing** (`formula_precedents`/`formula_dependents`/`detect_cycles`) |
| **Objects** | Charts (column, bar, line, area, pie, pie-of-pie, bar-of-pie, doughnut, radar, scatter, bubble, stock HLC/OHLC, surface; stacked / percent variants; 3-D column/bar/line/area/pie/surface; combo & configurable secondary axes `x2_axis`/`y2_axis`; data tables, data labels, trendlines, per-point colours), **Chart Sheets**, **Pivot Tables** (with caches & records), **Shapes & Text Boxes**, pictures (PNG / JPEG / GIF / BMP / WebP / TIFF) + **reading existing pictures & charts**, sheet backgrounds, sparklines, comments (notes), hyperlinks, tables, auto-filters |
| **Rules & protection** | Data validation (**plus live `validate()` rule checking**), conditional formatting (cell-is, expression, top-N, duplicates, colour scales, data bars, icon sets), sheet & workbook protection (legacy & **Office 2013+ SHA-512** + `verify_password`), protected ranges, ignored errors, **password encryption** (agile AES-256 with HMAC integrity check; also reads standard encryption) |
| **Page setup** | Orientation, paper, scale, fit-to-pages, margins, print area & titles, headers / footers, page breaks |
| **Scale** | `StreamWriter` (constant-memory writer: rows are compressed as they are produced) and `open_read_only` / `open_read_only_with` (forward-only row iterator with formatted display values) |
| **Fidelity** | Charts, drawings, pivot tables, slicers, VBA, custom XML, external links and other parts openVxl does not model are **preserved verbatim** on load → save; existing pictures and charts are exposed via `get_pictures()` / `get_charts()`, and new objects merge into existing drawings |
| **Beyond excelize & openpyxl** | **Auto-fit columns & rows** (font/bold/CJK aware), **active AutoFilter execution** (`apply_auto_filter` hides non-matching rows), **multi-key range sorting** (`sort_range`), `copy_range`, `set_border_outline`, `group_rows`/`group_cols`, **JSON / Markdown / styled HTML export**, JSON & CSV import, **workbook `diff()`**, workbook-wide search & replace, document/custom properties, 1900 / 1904 date systems |

## Install

```sh
v install --git https://github.com/TinToSer/openVxl
```

or clone it into `~/.vmodules/openvxl`. Then `import openvxl`.

Everything lives in sub-modules that can be used on their own:

| Module | Purpose |
|--------|---------|
| `openvxl` | workbook / worksheet model, reader, writer, streaming, charts, calculation |
| `openvxl.formula` | tokenizer, translator, reference adjustment, parser, evaluator, function library |
| `openvxl.numfmt` | Excel number-format engine |
| `openvxl.xdate` | serial ⇄ calendar conversion (1900 leap-year bug, 1904 epoch) |
| `openvxl.coord` | A1 references, ranges, multi-ranges, units |
| `openvxl.zip` | ZIP reader/writer (ZIP64, streaming entries) |
| `openvxl.flate` | DEFLATE inflate + streaming deflate (dynamic Huffman, lazy matching) |
| `openvxl.xml` | pull parser, DOM, writer |
| `openvxl.cfb` | OLE2 compound files (used for encrypted workbooks) |

## A tour of the API

**Open / save**

```v
wb := openvxl.open('in.xlsx')!                              // or open_with(path, OpenOptions{password: '…'})
wb.save('out.xlsx')!                                         // save(''): back to where it came from
bytes := wb.to_bytes()!                                      // in memory
wb.save_encrypted('locked.xlsx', 'secret')!
```

**Cells** — A1 strings (excelize style) or `(row, col)` numbers (openpyxl style); integer / float / string / bool literals convert implicitly:

```v
ws.set_value('B2', 3.14)!             ws.set(2, 2, 3.14)!
v := ws.get_value('B2')!              text := ws.display_ref('B2')!     // formatted like Excel shows it
ws.set_formula('C2', 'B2*2')!         ws.set_array_formula('D1:D3', 'A1:A3*2')!
ws.add_row('a', 1, 2.5, true)!        // append, like openpyxl's ws.append
for row in ws.iter_rows(1, 0, 1, 0) { … }                          // 2-D slice of values
```

A string that starts with `=` is stored as a formula (as in openpyxl); use `set_text` to store it literally.

**Styles**

```v
id := wb.new_style(openvxl.Style{
    font: openvxl.Font{ bold: true, color: openvxl.rgb('FFFFFF') },
    fill: openvxl.solid_fill('2F5597'),
    border: openvxl.box_border('thin', '000000'),
    alignment: openvxl.Alignment{ horizontal: 'center', wrap_text: true },
    num_fmt: '#,##0.00',
})
ws.apply_style_id('A1:D1', id)!
ws.update_style('B2:B9', fn (mut s openvxl.Style) { s.font.italic = true })!
ws.set_style_id('A1', wb.use_builtin_style('Good')!)!
```

**Formulas without Excel**

```v
n := wb.evaluate('Sheet1', 'D6')!                 // calculated now (recursively)
s := wb.calc_cell_value('Sheet1', 'D6')!          // …and rendered through its number format
wb.calculate()!                                   // store results for readers that don't calculate
v := wb.evaluate_formula('Sheet1', 'A1', 'XLOOKUP("k",G2:G9,H2:H9,"-")')!
```

**Structure** — references everywhere (formulas on every sheet, names, merges, validations, charts, tables…) are rewritten the way Excel does it, including `#REF!` when a referenced cell is deleted:

```v
ws.insert_rows(3, 2)!                 // two blank rows before row 3
ws.remove_cols(3, 1)!                // delete column C
ws.move_range('A1:B5', 2, 3, true)!  // move 2 rows down, 3 columns right, re-basing formulas
```

**Streaming**

```v
mut sw := wb.new_stream_writer('Sheet1')!
sw.write('id', 'name')!                          // rows are compressed immediately
for i in 0 .. 1_000_000 { sw.write(i, 'row ${i}')! }
wb.save('big.xlsx')!

mut ro := openvxl.open_read_only('big.xlsx')!
mut it := ro.rows('Sheet1')!
for { row := it.next() or { break }; … row.values() … }
```

More runnable programs are in [`examples/`](examples): `quickstart.v`, `report.v`
(table, validation, conditional formats, charts, sparkline, print setup),
`streaming.v`, `formulas.v`, `dump.v`, `roundtrip.v`.
Run one with `v -path "@vlib|@vmodules|<parent dir of this repo>" run examples/quickstart.v`
(not needed once the module is installed in `~/.vmodules`).

A function-by-function mapping from excelize and openpyxl is in
[`docs/COMPATIBILITY.md`](docs/COMPATIBILITY.md).

## Verified against the originals

Besides ~120 unit tests, openVxl is checked against the libraries it descends from
(see [`scripts/crosscheck`](scripts/crosscheck)):

* **openpyxl**: its `Tokenizer`/`Translator` produce the reference vectors for the formula tests
  (49 formulas × 9 offsets); the V reader and openpyxl's reader produce identical dumps (apart from two
  documented, intentional differences) for an openpyxl-written workbook and for a hand-built package
  with shared / array formulas, inline strings, ISO dates and the 1904 epoch; generated charts have openpyxl's child-element order.
* **excelize**: every workbook openVxl writes (styles, merges, tables, comments, validation,
  conditional formats, names, pictures, 200,000 streamed rows) opens in excelize; encrypted
  files decrypt in both directions.
* **msoffcrypto-tool**: decrypts openVxl's encrypted files *including the HMAC integrity check*, and
  its files decrypt in openVxl.
* **CPython zlib / zipfile**: DEFLATE streams and ZIP / ZIP64 archives interoperate in both directions.
* The formula engine reproduces the worked examples from Microsoft's documentation
  (`PMT`, `FV`, `PV`, `NPER`, `RATE`, `IRR`, `NPV`, `DB`, `DDB`, …).

**Not verified: opening in Microsoft Excel itself** (it was not available in the build environment).
Output follows the schema element order and matches what openpyxl / excelize emit, but please report
anything Excel complains about.

## Performance

Measured on a plain `v` build (the bundled *tcc*, unoptimised C — a `-prod` build with gcc/clang is
several times faster): 200,000 rows × 4 columns → streaming write 1.9 s, forward-only read 2.0 s,
full in-memory load 2.0 s. For comparison, excelize streams the same file in 3.4 s.

## Limits and honest gaps

* `.xlsx` / `.xlsm` / `.xltx` only — no legacy `.xls` or `.ods`.
* **Slicers, timelines, SmartArt, form controls, VBA** are preserved verbatim on round trip but cannot be created or edited through the API.
* Existing charts and pictures are readable via `get_charts()` / `get_pictures()` and preserved verbatim on save, though in-place mutation of preserved drawing XML is not modelled.
* Formula engine: **400+ functions** including `LET`/`LAMBDA`, dynamic array spilling, matrices, database functions, statistical distributions, complex numbers, and `CONVERT`. Still omitted: cube / web (`WEBSERVICE`, `CUBEVALUE`) and specialized bond/yield functions.
* Number formats support 8 built-in locales (`en-US`, `de-DE`, `fr-FR`, `es-ES`, `it-IT`, `pt-BR`, `ja-JP`, `zh-CN`) and custom `Locale` structs; East-Asian calendar eras (Japanese/Buddhist/Hijri) are not implemented.
* Encryption: writes agile (AES-256 / SHA-512 with HMAC) only; reads agile (verifying HMAC) and standard (AES), not legacy RC4.
* Top-level `mc:AlternateContent` blocks in worksheets and `calcChain` are dropped on save (Excel rebuilds the latter).

## Development

```sh
v test .                       # every module; tests live next to the code
v -check .                     # (project has no main: expect the "main module" note)
OPENVXL_TEST_OUT=out v test .  # also writes demo workbooks for scripts/crosscheck
```

Tests are internal `_test.v` files, so no setup is required to run them. Sub-modules are imported as
`openvxl.<name>`.

## License

BSD 3-Clause (see [`LICENSE`](LICENSE)). openVxl is derived from excelize (BSD 3-Clause) and openpyxl
(MIT); their copyright notices and licences are reproduced in [`NOTICE`](NOTICE).
