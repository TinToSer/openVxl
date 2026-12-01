package main

import (
	"fmt"
	"os"
	"sort"

	"github.com/xuri/excelize/v2"
)

// dump prints everything excelize can see so a test can diff it against expectations.
func main() {
	if len(os.Args) < 2 {
		fmt.Println("usage: xcheck file.xlsx")
		os.Exit(2)
	}
	f, err := excelize.OpenFile(os.Args[1])
	if err != nil {
		fmt.Println("OPEN-ERROR:", err)
		os.Exit(1)
	}
	defer f.Close()
	for _, name := range f.GetSheetList() {
		fmt.Printf("SHEET %q\n", name)
		rows, err := f.GetRows(name)
		if err != nil {
			fmt.Println("ROWS-ERROR:", err)
			os.Exit(1)
		}
		for r, row := range rows {
			for c, v := range row {
				if v == "" {
					continue
				}
				cell, _ := excelize.CoordinatesToCellName(c+1, r+1)
				fx, _ := f.GetCellFormula(name, cell)
				t, _ := f.GetCellType(name, cell)
				line := fmt.Sprintf("CELL %s = %q type=%d", cell, v, t)
				if fx != "" {
					line += fmt.Sprintf(" formula=%q", fx)
				}
				fmt.Println(line)
			}
		}
		// formula cells without a cached value are invisible to GetRows, so scan the grid
		if dim, err := f.GetSheetDimension(name); err == nil && dim != "" {
			_, _, _ = excelize.CellNameToCoordinates("A1")
			for r := 1; r <= 60; r++ {
				for c := 1; c <= 30; c++ {
					cell, _ := excelize.CoordinatesToCellName(c, r)
					if fx, _ := f.GetCellFormula(name, cell); fx != "" {
						v, _ := f.GetCellValue(name, cell)
						fmt.Printf("FORMULA %s = %q (cached/display %q)\n", cell, fx, v)
					}
					if ok, link, _ := f.GetCellHyperLink(name, cell); ok {
						fmt.Printf("HYPERLINK %s -> %s\n", cell, link)
					}
				}
			}
		}
		mc, _ := f.GetMergeCells(name)
		var ms []string
		for _, m := range mc {
			ms = append(ms, m.GetStartAxis()+":"+m.GetEndAxis())
		}
		sort.Strings(ms)
		fmt.Println("MERGES", ms)
		if tabs, err := f.GetTables(name); err == nil {
			for _, t := range tabs {
				fmt.Printf("TABLE %s ref=%s style=%s\n", t.Name, t.Range, t.StyleName)
			}
		}
		if dvs, err := f.GetDataValidations(name); err == nil {
			for _, d := range dvs {
				fmt.Printf("DV %s type=%s f1=%q\n", d.Sqref, d.Type, d.Formula1)
			}
		}
		if cmts, err := f.GetComments(name); err == nil {
			for _, c := range cmts {
				fmt.Printf("COMMENT %s by %q: %q\n", c.Cell, c.Author, c.Text)
			}
		}
		if cf, err := f.GetConditionalFormats(name); err == nil {
			for rng, rules := range cf {
				fmt.Printf("CF %s rules=%d\n", rng, len(rules))
			}
		}
		if pics, err := f.GetPictureCells(name); err == nil {
			fmt.Println("PICTURES", pics)
		}
	}
	dn := f.GetDefinedName()
	for _, d := range dn {
		fmt.Printf("DEFINED %s = %s (scope %q)\n", d.Name, d.RefersTo, d.Scope)
	}
	if p, err := f.GetDocProps(); err == nil {
		fmt.Printf("PROPS title=%q creator=%q\n", p.Title, p.Creator)
	}
	fmt.Println("OK")
}
