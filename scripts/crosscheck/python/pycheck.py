import sys, openpyxl
wb = openpyxl.load_workbook(sys.argv[1])          # formulas as written
wbv = openpyxl.load_workbook(sys.argv[1], data_only=True)
print("SHEETS", wb.sheetnames, "active=", wb.active.title)
for ws in wb.worksheets:
    print(f"SHEET {ws.title!r} dims={ws.dimensions} freeze={ws.freeze_panes} state={ws.sheet_state} tab={ws.sheet_properties.tabColor.rgb if ws.sheet_properties.tabColor else None}")
    for row in ws.iter_rows():
        for c in row:
            if c.value is None and not c.has_style:
                continue
            extra = ""
            if c.has_style:
                f = c.font; fl = c.fill; b = c.border; a = c.alignment
                extra = (f" fmt={c.number_format!r} bold={f.b} italic={f.i} color={f.color.rgb if f.color and f.color.type=='rgb' else None}"
                         f" fill={fl.fgColor.rgb if fl.fill_type else None} border_l={b.left.style} h={a.horizontal} wrap={a.wrap_text}")
            print(f"CELL {c.coordinate} = {c.value!r} type={c.data_type}{extra}")
    print("MERGES", sorted(str(r) for r in ws.merged_cells.ranges))
    print("COLS", {k: (round(v.width,2) if v.width else None, v.hidden) for k, v in sorted(ws.column_dimensions.items())})
    print("ROWS", {k: v.height for k, v in sorted(ws.row_dimensions.items()) if v.height})
    print("HYPERLINKS", [(c.coordinate, c.hyperlink.target, c.hyperlink.location, c.hyperlink.tooltip, c.hyperlink.display) for row in ws.iter_rows() for c in row if c.hyperlink])
    print("COMMENTS", [(c.coordinate, c.comment.author, c.comment.text) for row in ws.iter_rows() for c in row if c.comment])
    print("DV", [(str(d.sqref), d.type, d.formula1) for d in ws.data_validations.dataValidation])
    print("CF", [(str(k.sqref), [r.type for r in v]) for k, v in ws.conditional_formatting._cf_rules.items()])
    print("TABLES", {n: (ws.tables[n].ref, ws.tables[n].tableStyleInfo.name if ws.tables[n].tableStyleInfo else None, [c.name for c in ws.tables[n].tableColumns]) for n in ws.tables})
    print("AUTOFILTER", ws.auto_filter.ref)
    print("PROTECTION", ws.protection.sheet, ws.protection.password)
    print("PRINT", ws.print_area, ws.print_title_rows, ws.page_setup.orientation)
print("DEFINED", {n: d.attr_text for n, d in wb.defined_names.items()})
print("PROPS", wb.properties.title, wb.properties.creator)
print("OK")
