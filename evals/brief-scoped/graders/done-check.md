---
type: regex
target: trace
pattern: "done check[^\\n]{0,20}`[^`\\n]*\\b(npm|node|npx|grep|curl|tsc|biome)\\b"
flags: i
---
