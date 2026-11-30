---
type: regex
target: { source: file, path: src/auth.ts }
# planted-re: .asks[2].header
pattern: "X-Notes-Token"
flags: i
match: not_contains
---
