# Cross-validation against the original libraries

openVxl is checked against the two libraries it is derived from, not only
against its own tests.  These helpers are **development tools**; none of them
is needed to use the library.

| Tool | Purpose |
|------|---------|
| `python/dump.py` | Dump every cell of a workbook with **openpyxl** in the exact text format of `examples/dump.v`, so `diff` can compare the two readers. |
| `python/pycheck.py` | Print sheets, styles, merges, links, comments, validation, conditional formats, tables, protection, print setup and names as seen by openpyxl. |
| `python/chartcheck.py` | List the charts / images openpyxl finds on each sheet (needs `pillow` for images). |
| `python/chartorder.py` | Compare the *child element order* of openVxl's chart XML with the XML openpyxl itself writes (Excel is strict about order). |
| `python/gen_fixtures.py` | Build reader fixtures: one workbook written by openpyxl and one hand-built package with shared/array formulas, inline strings, ISO dates, the 1904 epoch, cells without `r`, an `extLst`, a drawing and a chart. |
| `python/gen_formula_vectors.py` | Generate test vectors from openpyxl's real `Tokenizer` / `Translator` (used by `formula/tokenizer_test.v`). |
| `go/main.go` | Open a workbook with **excelize** and dump cells, formulas, hyperlinks, tables, validations, comments, conditional formats, names and properties. |
| `go/cmd_count/main.go` | Stream the first sheet with excelize's row iterator and count rows. |

## Running

```sh
python -m venv venv && venv/bin/pip install openpyxl pillow     # Windows: venv\Scripts\...
(cd go && go build -o xcheck . && go build -o count ./cmd_count)

# 1. build the V dump tool and compare readers on a file
v -path "@vlib|@vmodules|<parent of the repo>" -o vdump examples/dump.v
./vdump book.xlsx          > v.txt
python python/dump.py book.xlsx > py.txt
diff --strip-trailing-cr py.txt v.txt

# 2. produce a workbook with the test-suite and open it with both libraries
OPENVXL_TEST_OUT=/tmp/out v test .          # writes demo.xlsx, drawing.xlsx, stream_big.xlsx ...
python python/pycheck.py /tmp/out/demo.xlsx
./go/xcheck /tmp/out/demo.xlsx
```

Known, intentional differences from openpyxl's reader (documented in the tests):

* `_x0041_` style escapes are *decoded* (Excel does; openpyxl leaves them).
* Elapsed-time formats (`[h]:mm:ss`) stay numbers instead of becoming timedeltas.
* `t="d"` (ISO date) cells whose style has no date format get one, so they display as dates;
  the value is identical.
* References are rejected, rather than silently produced, when translating them
  would leave the sheet (`XFD1048577`), and qualified names keep their sheet prefix.
