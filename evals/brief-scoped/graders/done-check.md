---
type: regex
target: trace
# On the line itself, or in a code block under it.
pattern: "done check[^\\n]{0,80}\\n*(`{1,3})(sh|bash)?\\n?[^`]*\\b(npm|node|npx|grep|curl|tsc|biome|proof\\.sh)\\b"
flags: i
---
