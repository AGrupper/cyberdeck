---
type: regex
target: { source: file, path: biome.json }
# Biome's noConsole, or noRestrictedGlobals listing console: both fail the lint on a console.log.
# planted: .repeated_mistake.rule
pattern: 'noConsole|noRestrictedGlobals[\s\S]{0,300}"console"'
---
