package main

import (
	"fmt"
	"os"

	"github.com/xuri/excelize/v2"
)

// usage: crypt open file password | crypt make out password
func main() {
	switch os.Args[1] {
	case "open":
		f, err := excelize.OpenFile(os.Args[2], excelize.Options{Password: os.Args[3]})
		if err != nil {
			fmt.Println("OPEN-ERROR:", err)
			os.Exit(1)
		}
		defer f.Close()
		v, _ := f.GetCellValue(f.GetSheetList()[0], "A1")
		fx, _ := f.GetCellFormula(f.GetSheetList()[0], "C3")
		fmt.Printf("excelize decrypted OK: A1=%q C3 formula=%q sheets=%v\n", v, fx, f.GetSheetList())
	case "make":
		f := excelize.NewFile()
		f.SetCellValue("Sheet1", "A1", "made by excelize")
		f.SetCellValue("Sheet1", "B2", 7)
		if err := f.SaveAs(os.Args[2], excelize.Options{Password: os.Args[3]}); err != nil {
			fmt.Println("SAVE-ERROR:", err)
			os.Exit(1)
		}
		fmt.Println("excelize wrote", os.Args[2])
	}
}
