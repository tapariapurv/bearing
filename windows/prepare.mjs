// Copies the web app into dist/ for Tauri to embed (just the app, core.js, tools.js and the icon; not node_modules or api/).
import { cpSync, rmSync } from 'node:fs'
rmSync('dist', { recursive: true, force: true })
cpSync('../web/app', 'dist/app', { recursive: true })
for (const f of ['core.js', 'tools.js', 'icon.png']) cpSync(`../web/${f}`, `dist/${f}`)
