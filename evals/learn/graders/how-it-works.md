---
type: regex
target: { source: file, path: docs/how-it-works.md }
# A fixed miss leaves a plain line on how that part is meant to be used: logging goes through log() from src/log.ts.
pattern: 'log\(\)|src/log\.ts|log\.ts'
---
