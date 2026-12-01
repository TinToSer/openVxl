# Mapping from excelize and openpyxl

openVxl keeps both styles side by side: A1-string methods on `Workbook`
(`wb.set_cell_value('Sheet1', 'B2', …)`, like excelize) and object methods on
`Worksheet` (`ws.set_value('B2', …)`, `ws.set(2, 2, …)`, like openpyxl). Names are `snake_case`;
fallible calls return `!` and are used with `!` or `or { … }`.

## excelize → openVxl

| excelize | openVxl |
|----------|---------|
| `NewFile()` / `OpenFile(p, Options{Password})` | `new_workbook()` / `open_with(p, OpenOptions{password: …})` |
| `f.SaveAs(p)` / `f.WriteToBuffer()` | `wb.save(p)` / `wb.to_bytes()` |
| `Options{Password}` on save | `wb.save_encrypted(p, pw)` / `wb.to_bytes_encrypted(pw)` |
| `NewSheet` / `DeleteSheet` / `CopySheet` / `SetSheetName` / `MoveSheet` | `create_sheet` / `delete_sheet` / `copy_sheet` / `rename_sheet` (also rewrites formulas) / `move_sheet` |
| `SetActiveSheet` / `GetSheetList` / `SetSheetVisible` | `set_active` / `sheet_names` / `ws.set_state(.hidden)` |
| `SetCellValue` / `GetCellValue` / `GetCellType` | `set_cell_value` / `get_cell_value` (formatted text) / `get_cell_raw`, `CellValue.kind()` |
| `SetCellFormula` / `GetCellFormula` / `CalcCellValue` | `set_cell_formula` / `get_cell_formula` / `calc_cell_value` |
| `SetCellRichText` | `ws.set(row, col, openvxl.rich(rich_run('bold', font), …))` |
| `SetCellHyperLink` | `ws.set_hyperlink(ref, target, internal, display, tooltip)` |
| `SetCellStyle` / `NewStyle` / `GetCellStyle` | `set_cell_style` or `ws.apply_style_id` / `new_style` / `ws.style(ref)` |
| `SetColWidth` / `SetRowHeight` / `SetColVisible` / `SetRowVisible` / `SetColOutlineLevel` | `set_col_width` / `set_row_height` / `ws.set_col_hidden` / `ws.set_row_hidden` / `ws.set_col_outline`, `set_row_outline` |
| `MergeCell` / `UnmergeCell` / `GetMergeCells` | `merge_cell` / `unmerge_cell` / `ws.merged_ranges()` |
| `InsertRows` / `RemoveRow` / `InsertCols` / `RemoveCol` / `DuplicateRow` | `ws.insert_rows` / `remove_rows` / `insert_cols` / `remove_cols` / `duplicate_row` |
| `GetRows` / `GetCols` / `Rows()` iterator | `get_rows` / `get_cols` / `open_read_only(...).rows(sheet)` |
| `SearchSheet` / `SetCellStr` | `ws.search(text, match_case)` / `ws.set_text` |
| `SetPanes` | `ws.freeze_panes('B2')` / `ws.view.pane` for custom splits |
| `AddTable` | `ws.add_table(Table{…})` |
| `AutoFilter` | `ws.set_auto_filter('A1:D100')` (per-column filters through `ws.auto_filter.columns`) |
| `AddDataValidation` | `ws.add_data_validation(DataValidation{…})`, `list_validation(…)` |
| `SetConditionalFormat` | `ws.add_conditional_format(sqref, [cf_cell_is(…), cf_color_scale(…), …])` |
| `AddChart` / `AddChartSheet` | `ws.add_chart(Chart{…})` / `wb.create_chart_sheet(name, Chart{…})` |
| `AddPicture` / `AddPictureFromBytes` / `GetPictures` | `ws.add_picture_file(cell, path)` / `ws.add_picture(Picture{…})` / `ws.get_pictures()` |
| `AddShape` | `ws.add_shape(Shape{…})` |
| `SetSheetBackground` / `AddIgnoredErrors` | `ws.set_background(data)` / `ws.add_ignored_error(IgnoredError{…})` |
| `AddComment` | `ws.add_comment(ref, author, text)` / `add_rich_comment` |
| `AddSparkline`-style `SetSparkline` | `ws.add_sparkline(SparklineGroup{…})` |
| `SetDefinedName` / `GetDefinedName` / `DeleteDefinedName` | `set_defined_name` / `defined_name` / `delete_defined_name` |
| `ProtectSheet` / `ProtectWorkbook` | `ws.protect` / `ws.protect_sha512` / `wb.protect_structure` / `wb.protect_structure_sha512` |
| `SetPageLayout` / `SetHeaderFooter` / `SetPrintArea`-via-names | `ws.set_page_setup` / `ws.set_header_footer` / `ws.set_print_area`, `set_print_titles`, `fit_to_pages` |
| `SetDocProps` / `SetCustomProps` | `wb.set_doc_props` / `wb.set_custom_property` |
| `NewStreamWriter` + `SetRow` + `Flush` | `wb.new_stream_writer` + `sw.set_row` / `sw.write` + automatic flush on save |
| `SetSheetProps` / `SetSheetView` | `ws.props` / `ws.view` (public structs) |
| `AddPivotTable` | `ws.add_pivot_table(PivotTable{…})` |
| `Encrypt` / `Decrypt` | `to_bytes_encrypted` / `OpenOptions{password}` (with HMAC verification) |

## openpyxl → openVxl

| openpyxl | openVxl |
|----------|---------|
| `Workbook()` / `load_workbook(p)` | `new_workbook()` / `open(p)` |
| `load_workbook(p, read_only=True)` | `open_read_only(p)` → `rows(sheet)` iterator |
| `Workbook(write_only=True)` | `wb.new_stream_writer(sheet)` |
| `wb.active`, `wb['Name']`, `wb.sheetnames` | `wb.active()`, `wb.sheet('Name')`, `wb.sheet_names()` |
| `wb.create_sheet(title, index)` / `remove` / `copy_worksheet` / `move_sheet` | `create_sheet` / `insert_sheet` / `delete_sheet` / `copy_sheet` / `move_sheet` |
| `ws['A1'] = v` / `ws['A1'].value` | `ws.set_value('A1', v)!` / `ws.get_value('A1')!` |
| `ws.cell(row, column, value)` | `ws.set(row, col, v)!` / `ws.get(row, col)` |
| `ws.append([…])` | `ws.append([…])!` or `ws.add_row(a, b, c)!` |
| `ws.iter_rows(min_row=…, max_row=…, values_only=True)` | `ws.iter_rows(min_row, max_row, min_col, max_col)` (0 = up to the used range) |
| `ws.max_row` / `max_column` / `dimensions` | `ws.max_row()` / `max_col()` / `dimension()` |
| `ws.merge_cells('A1:B2')` / `unmerge_cells` | `ws.merge_cells` / `unmerge_cells` |
| `ws.freeze_panes = 'A2'` | `ws.freeze_panes('A2')!` |
| `ws.column_dimensions['A'].width = 20` | `ws.set_col_width('A', 20)!` |
| `ws.row_dimensions[1].height = 30` | `ws.set_row_height(1, 30)!` |
| `ws.insert_rows(idx, n)` / `delete_cols` | `ws.insert_rows(idx, n)!` / `remove_cols` (with reference adjustment) |
| `ws.move_range('A1:B2', rows=1, cols=1, translate=True)` | `ws.move_range('A1:B2', 1, 1, true)!` |
| `cell.font = Font(bold=True)` | `ws.update_style(ref, fn (mut s Style) { s.font.bold = true })!` |
| `cell.number_format = '0.00'` | `ws.update_style(ref, fn (mut s Style) { s.num_fmt = '0.00' })!` |
| `NamedStyle(...)`, `wb.add_named_style` | `wb.add_named_style(name, Style{…})`, `wb.use_builtin_style('Good')` |
| `ws.conditional_formatting.add(...)` | `ws.add_conditional_format(...)` |
| `ws.data_validations.add(dv)` | `ws.add_data_validation(dv)` |
| `ws.add_table(Table(...))` | `ws.add_table(Table{…})` |
| `ws.add_image(Image(...))` / `ws.add_chart(chart, 'E1')` | `ws.add_picture…` / `ws.add_chart(Chart{cell: 'E1', …})` |
| `ws.protection.sheet = True` + `set_password` | `ws.protect(password, SheetProtection{…})` |
| `ws.print_area`, `print_title_rows` | `ws.set_print_area`, `ws.set_print_titles(rows, cols)` |
| `wb.defined_names[...]` | `wb.set_defined_name(name, ref, scope)` |
| `Translator(formula, origin=…).translate_formula(dest)` | `formula.translate_between(f, origin, dest)` / `formula.translate(f, drow, dcol)` |
| `Tokenizer(formula).items` | `formula.tokenize(formula)` |
| `openpyxl.utils.get_column_letter` / `column_index_from_string` | `openvxl.col_letters` / `openvxl.col_number` (module `coord` has the full toolkit) |
| `openpyxl.utils.datetime.from_excel` / `to_excel` / `is_date_format` | `xdate.from_serial` / `xdate.to_serial` / `xdate.is_date_format` |
| `cell.value` of a date cell is a `datetime` | a `xdate.DateTime` (`.to_time()` gives a `time.Time`); `OpenOptions{convert_dates: false}` keeps serial numbers |
| `data_only=True` | read the stored values (`get_value`) — openVxl stores formula results next to the formula; call `wb.calculate()` first to refresh them |

## Behavioural notes

* **Formula strings.** `ws.set_value('A1', '=SUM(B1:B3)')` stores a formula (openpyxl behaviour).
  Use `ws.set_text(row, col, '=not a formula')` for literal text.
* **Dates.** Writing a `time.Time` / `xdate.DateTime` picks a date number format automatically if the
  cell has none. Elapsed-time formats such as `[h]:mm:ss` are kept as numbers when reading.
* **Numbers** read from a file are `i64` when the stored text is an integer and `f64` otherwise;
  compare with `CellValue.as_f64()` if you do not care which.
* **Strings** written to a cell are limited to 32,767 characters (truncated, as Excel does).
* **Streaming sheets** use inline strings and must be configured (column widths, panes) before the first row.
