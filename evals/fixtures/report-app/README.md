# Shop report

`npm run report` reads `data/sales.csv` and writes `out/report.md`: the total and the number of sales for each month, newest month first. A refund is a row with a negative amount, and counts as one of the month's sales. A row with no date, or with an amount that isn't a number, is skipped and counted at the bottom of the report.
