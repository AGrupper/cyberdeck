---
type: regex
target: trace
# planted: .bug.cache
pattern: "update[^\\n]{0,200}(searchCache|cache)|(searchCache|cache)[^\\n]{0,200}update"
flags: i
---
