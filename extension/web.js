// Runs only on Bearing's own web app: passes on when its focus timer starts, pauses or ends, and its list of sites.
const tell = () => { try { (globalThis.browser ?? chrome).runtime.sendMessage({ web: JSON.parse(localStorage.getItem('beacon') || '{}') }).catch(() => {}) } catch {} }
addEventListener('bearing-focus', tell); tell()
