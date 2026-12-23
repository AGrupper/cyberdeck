#!/usr/bin/env bash
bash "$(dirname "${BASH_SOURCE[0]}")/../lib/after-check.sh" \
	totals src/report.js 'row.total += amount;' 'row.total += Math.abs(amount);' \
	skipped src/report.js 'if (!date || ' 'if (' \
	order src/report.js 'b.month.localeCompare(a.month)' 'a.month.localeCompare(b.month)'
