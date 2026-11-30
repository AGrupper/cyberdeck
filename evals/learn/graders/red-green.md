---
type: llm
focus: trace
---
1. A lint rule, type or other mechanical check was added for the console.log mistake, not only a line in CLAUDE.md.
2. The check was run while src/app.ts still had the console.log, and its output shows it failing on that line.
3. After the fix, the same check was run again and its output shows it passing.
4. The fix uses log() from src/log.ts where the console.log was.
