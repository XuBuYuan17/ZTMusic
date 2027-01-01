import { defineConfig } from 'vite'
import { svelte } from '@sveltejs/vite-plugin-svelte'
import https from 'node:https'
import { fileURLToPath } from 'node:url'
import { createDevicePairingRelay } from '../../scripts/device-pairing-relay.mjs'
import { createBilibiliPreview } from '../../scripts/bilibili-preview.mjs'

const mobileRoot = fileURLToPath(new URL('.', import.meta.url))
const repoRoot = fileURLToPath(new URL('../../', import.meta.url))
const PROXY_TARGET = 'https://music.xubuyuan.top'
const httpsAgent = new https.Agent({
  keepAlive: true,
  maxSockets: 8,
  maxFreeSockets: 4,
  timeout: 25000,
  rejectUnauthorized: true,
})
process.env.NO_PROXY = '*'
process.env.no_proxy = '*'
process.env.HTTP_PROXY = ''
process.env.http_proxy = ''
process.env.HTTPS_PROXY = ''
process.env.https_proxy = ''

// Tauri 自定义协议下的 CORS 规避，与根 vite.config.js 保持一致。
const stripCrossorigin = () => ({
  name: 'strip-crossorigin',
  transformIndexHtml(html) {
    return html.replace(/\s+crossorigin(=(["'])[^"']*\2)?/gi, '')
  },
  generateBundle(_options, bundle) {
    for (const file of Object.values(bundle)) {
      if (file.type !== 'chunk') continue
      file.code = file.code.replace(/\.crossOrigin\s*=\s*(["'`])\1\s*(?=[,;\n)])/g, '.crossOrigin=null')
      file.code = file.code.replace(/setAttribute\s*\(\s*(["'`])crossorigin\1\s*,\s*(["'`])\2\s*\)/g, '')
    }
  },
})

export default defineConfig({
  root: mobileRoot,
  base: './',
  publicDir: `${repoRoot}public`,
  build: {
    outDir: `${mobileRoot}dist`,
    emptyOutDir: true,
    sourcemap: process.env.VITE_APP_CHANNEL === 'dev',
    target: 'chrome100',
    cssCodeSplit: false,
    modulePreload: false,
    assetsInlineLimit: 0,
    rollupOptions: {
      output: { assetFileNames: 'assets/[name]-[hash][extname]' },
    },
  },
  plugins: [
    svelte(),
    stripCrossorigin(),
    { name: 'device-pairing-dev', configureServer(server) { server.middlewares.use(createDevicePairingRelay()) } },
    { name: 'bilibili-preview-dev', configureServer(server) { server.middlewares.use(createBilibiliPreview()) } },
  ],
  server: {
    port: 5178,
    strictPort: true,
    hmr: { protocol: 'ws', host: 'localhost' },
    proxy: {
      '/__bili_preview': { target: 'http://127.0.0.1:5715', changeOrigin: false },
      '/ncm-api': {
        target: PROXY_TARGET,
        changeOrigin: true,
        secure: true,
        rewrite: (path) => path.replace(/^\/ncm-api/, ''),
        timeout: 25000,
        agent: httpsAgent,
        headers: { Connection: 'keep-alive' },
        followRedirects: true,
      },
      '/user': { target: PROXY_TARGET, changeOrigin: true, secure: true, timeout: 25000, agent: httpsAgent, headers: { Connection: 'keep-alive' } },
      '/api': { target: PROXY_TARGET, changeOrigin: true, secure: true, timeout: 25000, agent: httpsAgent, headers: { Connection: 'keep-alive' } },
    },
  },
  clearScreen: false,
})
