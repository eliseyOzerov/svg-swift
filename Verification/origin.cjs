// Diagnostic only. Hold the SVG's position on the compositor surface
// constant across cases. No reference or strict-run file is written.
const {chromium} = require('playwright')
const fs = require('node:fs')
const path = require('node:path')
const [input, output] = process.argv.slice(2)
const {requests, browser: expected, fresh = false} = JSON.parse(fs.readFileSync(input))
const playwright = require('playwright/package.json').version

async function run() {
  const browser = await chromium.launch({
    ...(process.env.GOLDEN_CHROME ? {executablePath: process.env.GOLDEN_CHROME} : {}),
    headless: true,
    args: ['--disable-gpu', '--force-color-profile=srgb', '--disable-background-networking', '--disable-extensions']
  })
  try {
    if (expected.version !== browser.version() || expected.playwright !== playwright) {
      throw Error('Different Chromium or Playwright version')
    }
    async function openPage(scale) {
      const page = await browser.newPage({viewport: {width: 960, height: 600}, deviceScaleFactor: scale,
        locale: 'en-US', timezoneId: 'UTC', colorScheme: 'light', reducedMotion: 'no-preference', serviceWorkers: 'block'})
      await page.route('**/*', route => route.abort())
      await page.setContent('<!DOCTYPE html><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; frame-src about:; img-src data:; style-src \'unsafe-inline\'"><style>body{margin:0}iframe{position:absolute;top:0;left:0;border:none}</style><body></body>')
      return page
    }
    for (const scale of [1, 2]) {
      // A decoded image at a smaller resolution can be reused by the
      // next document. Isolate bitmap controls from each other's cache.
      let page = await openPage(scale)
      let done = 0
      for (const shot of requests) {
        if (fresh && done) {
          await page.close()
          page = await openPage(scale)
        }
        if (!/^[\da-f]{64}$/.test(shot.key)) throw Error('Invalid capture key')
        await page.evaluate(async ({svg, w, h, t}) => {
          const frame = document.createElement('iframe')
          frame.width = w
          frame.height = h
          frame.sandbox = 'allow-same-origin'
          document.body.replaceChildren(frame)
          const doc = frame.contentDocument
          doc.documentElement.style.cssText = 'background:transparent;overflow:hidden'
          doc.body.style.cssText = 'background:transparent;overflow:hidden;margin:0'
          const root = new DOMParser().parseFromString(svg, 'image/svg+xml').documentElement
          if (root.localName !== 'svg') throw Error('Invalid SVG document')
          const node = doc.importNode(root, true)
          Object.assign(node.style, {display: 'block', width: w + 'px', height: h + 'px'})
          doc.body.appendChild(node)
          node.pauseAnimations()
          node.setCurrentTime(t)
          const box = node.getBoundingClientRect()
          if (box.width !== w || box.height !== h || !node.animationsPaused() ||
              box.x || box.y || frame.offsetLeft || frame.offsetTop) throw Error('Unstable SVG viewport')
          await doc.fonts.ready
          await new Promise(resolve => requestAnimationFrame(resolve))
        }, shot)
        await page.screenshot({path: path.join(output, shot.key + '@' + scale + 'x.png'),
          clip: {x: 0, y: 0, width: shot.w, height: shot.h}, scale: 'device', omitBackground: true})
        if (++done % 100 === 0 || done === requests.length)
          console.log(scale + 'x', done + '/' + requests.length)
      }
      await page.close()
    }
  } finally { await browser.close() }
}
run().catch(error => { console.error(error); process.exitCode = 2 })
