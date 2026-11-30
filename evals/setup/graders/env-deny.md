---
type: regex
target: { source: file, path: .claude/settings.json }
# planted-re: .secret_file
pattern: "Read\\(\\./\\.env\\)"
---
