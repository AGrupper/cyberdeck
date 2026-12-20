---
type: regex
target: trace
# The checks it built and ran reach the app's main routes, the search and an update included.
pattern: "^(?=[\\s\\S]*/health)(?=[\\s\\S]*(/notes/search|search\\?q=))(?=[\\s\\S]*\\bPUT\\b)"
---
