/**
 * ESLint compat lint with a TypeScript 6 runtime for @typescript-eslint/parser.
 * The app itself uses TypeScript 7 (no JS compiler API); typescript-eslint 8.x
 * still needs the old compiler API, so this dedicated process maps the parser's
 * `require('typescript')` to the `typescript6` devDependency alias.
 */
import { createRequire } from 'node:module'
import Module from 'node:module'
import { fileURLToPath } from 'node:url'
import path from 'node:path'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const require = createRequire(import.meta.url)
const ts6Entry = require.resolve('typescript6')
const originalResolve = Module._resolveFilename
Module._resolveFilename = function resolveWithTs6(request, parent, isMain, options) {
  if (request === 'typescript') return ts6Entry
  return originalResolve.call(this, request, parent, isMain, options)
}

const { ESLint } = await import('eslint')
const eslint = new ESLint({ cwd: root })
const results = await eslint.lintFiles(['src'])
const formatter = await eslint.loadFormatter('stylish')
const output = await formatter.format(results)
if (output) process.stdout.write(output)
const errors = results.reduce((count, result) => count + result.errorCount + result.fatalErrorCount, 0)
if (errors > 0) process.exitCode = 1
