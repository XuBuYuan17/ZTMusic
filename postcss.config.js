import autoprefixer from 'autoprefixer'
import { colorMixFallback } from './scripts/postcss-color-mix-fallback.mjs'

export default {
  plugins: [colorMixFallback(), autoprefixer()],
}
