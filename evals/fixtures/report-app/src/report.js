import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { pathToFileURL } from "node:url";

export function parse(csv) {
  const sales = [];
  let skipped = 0;
  for (const line of csv.trim().split("\n").slice(1)) {
    const [date, item, amount] = line.split(",");
    const value = Number(amount);
    if (!date || !amount?.trim() || Number.isNaN(value)) skipped += 1;
    else sales.push({ month: date.slice(0, 7), item, amount: value });
  }
  return { sales, skipped };
}

export function byMonth(sales) {
  const months = new Map();
  for (const { month, amount } of sales) {
    const row = months.get(month) ?? { month, total: 0, count: 0 };
    row.total += amount;
    row.count += 1;
    months.set(month, row);
  }
  return [...months.values()].sort((a, b) => b.month.localeCompare(a.month));
}

export function render({ sales, skipped }) {
  const rows = byMonth(sales).map((m) => `| ${m.month} | ${(Math.round(m.total * 100) / 100 || 0).toFixed(2)} | ${m.count} |`);
  return ["# Sales by month", "", "| Month | Total | Sales |", "|---|---|---|", ...rows, "", `Skipped rows: ${skipped}`, ""].join("\n");
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const [input, output] = process.argv.slice(2);
  mkdirSync(dirname(output), { recursive: true });
  writeFileSync(output, render(parse(readFileSync(input, "utf8"))));
}
