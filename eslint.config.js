import compat from 'eslint-plugin-compat'
import tsParser from '@typescript-eslint/parser'
import svelteParser from 'svelte-eslint-parser'

// ponytail: compat data misses these methods; extend this list when the audit finds another API gap.
const legacyAbortSignalMethods = new Set(['any', 'timeout'])

const androidWebApiCompat = {
  rules: {
    'legacy-abort-signal-methods': {
      meta: {
        type: 'problem',
        schema: [],
        messages: {
          unsupported: 'AbortSignal.{{method}} is newer than the Chrome 100 compatibility floor; use a compatible fallback.',
        },
      },
      create(context) {
        return {
          MemberExpression(node) {
            const method = node.computed ? node.property.value : node.property.name
            if (node.object.name === 'AbortSignal' && legacyAbortSignalMethods.has(method)) {
              context.report({ node, messageId: 'unsupported', data: { method } })
            }
          },
        }
      },
    },
  },
}

export default [
  { ignores: ['**/*.test.*'] },
  {
    ...compat.configs['flat/recommended'],
    files: ['src/**/*.{js,mjs,ts,svelte}'],
    plugins: {
      ...compat.configs['flat/recommended'].plugins,
      'android-web-api': androidWebApiCompat,
    },
    rules: {
      ...compat.configs['flat/recommended'].rules,
      'android-web-api/legacy-abort-signal-methods': 'error',
    },
  },
  {
    files: ['src/**/*.ts'],
    languageOptions: { parser: tsParser },
  },
  {
    files: ['src/**/*.svelte'],
    languageOptions: {
      parser: svelteParser,
      parserOptions: { parser: tsParser },
    },
  },
]
