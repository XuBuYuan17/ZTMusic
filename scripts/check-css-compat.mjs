import { readdir, readFile } from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import browserslist from 'browserslist'
import doiuse from 'doiuse'
import postcss from 'postcss'
import postcssHtml from 'postcss-html'
import { colorMixFallback } from './postcss-color-mix-fallback.mjs'

const sourceRoots = [
  path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../src'),
  path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../apps/mobile/src'),
]
const projectRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const productionBrowsers = browserslist(undefined, { env: 'production' })
const riskBrowsers = browserslist(undefined, { env: 'android-webview-risk' })
const minProductionChrome = Math.min(...productionBrowsers
  .filter(browser => browser.startsWith('chrome '))
  .map(browser => Number(browser.slice('chrome '.length))))
const files = []

async function collect(directory) {
  for (const entry of await readdir(directory, { withFileTypes: true })) {
    const file = path.join(directory, entry.name)
    if (entry.isDirectory()) await collect(file)
    else if (/\.(?:css|svelte)$/.test(entry.name) && !/\.test\./.test(entry.name)) files.push(file)
  }
}

async function scan(browsers) {
  const findings = new Map()
  const add = (feature, title, file, line, column, message) => {
    const relativeFile = path.relative(projectRoot, file)
    const location = `${relativeFile}:${line ?? '?'}:${column ?? '?'}`
    const key = `${feature}|${location}`
    if (!findings.has(key)) findings.set(key, { feature, title, location, message })
  }

  for (const file of files) {
    const isSvelte = file.endsWith('.svelte')
    const result = await postcss([
      doiuse({
        browsers,
        onFeatureUsage: ({ feature, featureData, usage, message }) => {
          const { line, column } = usage.source?.start ?? {}
          add(feature, featureData.title, file, line, column, message)
        },
      }),
      colorMixFallback({ legacy: true }),
    ]).process(await readFile(file, 'utf8'), {
      from: file,
      ...(isSvelte ? { syntax: postcssHtml() } : {}),
    })

    if (result.warnings().some(warning => warning.plugin !== 'doiuse')) {
      throw new Error(`Unexpected PostCSS warning while checking ${file}`)
    }

    // DOIUSE has no color-mix() feature entry. Ordinary declarations are lowered to a
    // static fallback above; any color-mix left here is a custom property with no fallback.
    if (minProductionChrome < 111) {
      const guardedBySupports = declaration => {
        for (let node = declaration.parent; node; node = node.parent) {
          if (node.type === 'atrule' && node.name.toLowerCase() === 'supports' && /color-mix\s*\(/i.test(node.params)) return true
        }
        return false
      }
      result.root.walkDecls(declaration => {
        if (!/\bcolor-mix\s*\(/i.test(declaration.value) || guardedBySupports(declaration)) return
        const { line, column } = declaration.source?.start ?? {}
        add('color-mix', 'color-mix()', file, line, column, 'color-mix() requires Chrome 111 or newer')
      })
    }
  }
  return findings
}

for (const sourceRoot of sourceRoots) await collect(sourceRoot)
const productionFindings = await scan(productionBrowsers)
const riskFindings = await scan(riskBrowsers)
const unsupported = [...productionFindings.values()].filter(finding => finding.message.includes('not supported') || finding.feature === 'color-mix')
const partial = [...productionFindings.values()].filter(finding => !unsupported.includes(finding))
const riskOnly = [...riskFindings].filter(([key]) => !productionFindings.has(key)).map(([, finding]) => finding)
const summarize = findings => {
  const counts = new Map()
  for (const finding of findings) {
    const current = counts.get(finding.feature) ?? { title: finding.title, count: 0 }
    current.count++
    counts.set(finding.feature, current)
  }
  return [...counts.values()].sort((a, b) => b.count - a.count)
}
const productionSummary = summarize(unsupported)
const partialSummary = summarize(partial)
const riskSummary = summarize(riskOnly)

if (productionSummary.length > 0) {
  console.error(`CSS compatibility failed for ${productionBrowsers.join(', ')}: ${unsupported.length} unsupported usages in ${files.length} CSS/Svelte files.`)
  for (const { feature, title, count } of productionSummary) {
    const examples = unsupported.filter(finding => finding.feature === feature).slice(0, 3)
    console.error(`\n${title} (${count})`)
    for (const finding of examples) console.error(`  ${finding.location}`)
  }
} else {
  console.log(`CSS hard gate passed for ${productionBrowsers.join(', ')} across ${files.length} CSS/Svelte files.`)
}

if (partialSummary.length > 0) {
  console.warn(`\nChrome 100 partial-support warnings (${partial.length}): ${partialSummary.slice(0, 8).map(item => `${item.title}: ${item.count}`).join('; ')}`)
}
if (riskSummary.length > 0) {
  console.warn(`Chrome 80 risk-only warnings (${riskOnly.length}; informational): ${riskSummary.slice(0, 8).map(item => `${item.title}: ${item.count}`).join('; ')}`)
}

if (productionSummary.length > 0) process.exitCode = 1
