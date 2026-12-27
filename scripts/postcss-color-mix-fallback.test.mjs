import assert from 'node:assert/strict'
import postcss from 'postcss'
import { colorMixFallback, lowerColorMixValue } from './postcss-color-mix-fallback.mjs'

assert.equal(lowerColorMixValue('color-mix(in srgb, #000 50%, #fff)'), 'rgb(128, 128, 128)')
assert.equal(lowerColorMixValue('color-mix(in srgb, var(--accent) 20%, transparent)'), 'rgba(128, 128, 128, 0.2)')
assert.equal(lowerColorMixValue('color-mix(in srgb, var(--accent) 42%, #24181c)'), 'var(--accent)')
assert.equal(lowerColorMixValue('color-mix(in srgb, var(--accent) 22%, #fff 78%)'), '#fff')
assert.equal(lowerColorMixValue('color-mix(in srgb, var(--text) 2%, var(--bg-surface))'), 'var(--bg-surface)')
assert.equal(
  lowerColorMixValue('var(--floating-chrome-bg, color-mix(in srgb, var(--bg-elevated) 68%, transparent))'),
  'var(--floating-chrome-bg, rgba(128, 128, 128, 0.68))',
)
assert.equal(lowerColorMixValue('color-mix(in srgb, var(--accent) var(--fill), var(--wall-empty))'), 'var(--wall-empty)')
assert.equal(lowerColorMixValue('color-mix(in srgb, red, blue'), null)

const root = await postcss([colorMixFallback()]).process(
  '.a { background: color-mix(in srgb, #000 50%, #fff); --custom: color-mix(in srgb, red, blue); }\n' +
  '@supports (color: color-mix(in srgb, red, blue)) { .b { color: color-mix(in srgb, red, blue); } }\n',
  { from: undefined },
)
const declarations = []
root.root.walkDecls(decl => declarations.push(`${decl.prop}:${decl.value}`))
assert.ok(declarations.includes('background:rgb(128, 128, 128)'), 'plain declaration gets a static fallback before color-mix')
assert.ok(declarations.includes('background:color-mix(in srgb, #000 50%, #fff)'), 'original color-mix stays for modern browsers')
assert.ok(declarations.includes('--custom:color-mix(in srgb, red, blue)'), 'custom property is not given a fake duplicate')
assert.equal(declarations.filter(item => item.startsWith('color:')).length, 1, 'color-mix inside a color-mix @supports block is left untouched')

const legacy = await postcss([colorMixFallback({ legacy: true })]).process(
  '.a { background: color-mix(in srgb, #000 50%, #fff); }\n',
  { from: undefined },
)
assert.equal(legacy.css.trim(), '.a { background: rgb(128, 128, 128); }')
console.log('color-mix fallback: literal mix, var dominance, nested default, guarded supports and legacy lowering passed')
