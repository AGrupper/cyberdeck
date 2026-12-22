import assert from "node:assert/strict";
import { test } from "node:test";
import { parse } from "../src/report.js";

test("parse reads a sale", () => {
  assert.equal(parse("date,item,amount\n2026-10-02,mug,12.50").sales.length, 1);
});
