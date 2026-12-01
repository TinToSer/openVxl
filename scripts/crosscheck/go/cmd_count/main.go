package main

import (
	"fmt"
	"os"
	"time"

	"github.com/xuri/excelize/v2"
)

func main() {
	t := time.Now()
	f, err := excelize.OpenFile(os.Args[1])
	if err != nil {
		fmt.Println("OPEN-ERROR:", err)
		os.Exit(1)
	}
	defer f.Close()
	rows, err := f.Rows(f.GetSheetList()[0])
	if err != nil {
		fmt.Println("ROWS-ERROR:", err)
		os.Exit(1)
	}
	n := 0
	var last []string
	for rows.Next() {
		cols, _ := rows.Columns()
		last = cols
		n++
	}
	fmt.Printf("excelize streamed %d rows, last=%v in %v\n", n, last, time.Since(t).Round(time.Millisecond))
}
