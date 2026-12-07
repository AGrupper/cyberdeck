---
type: regex
target:
  path: pr-body.md
# The current decision: plain words under its headings, with no table.
pattern: "\\A(?![\\s\\S]*\\|\\s*:?-{3,})[\\s\\S]*What changed"
flags: i
---
