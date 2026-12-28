// Trusted test driver only. The content policy blocks all SVG scripts,
// and the context has no network access. Input is a real Playwright click.
const {chromium} = require('playwright')
const fs = require('node:fs')
const path = require('node:path')
const [input, out, pinnedVersion, pinnedPlaywright] = process.argv.slice(2)
const cases = JSON.parse(fs.readFileSync(input))
const playwright = require('playwright/package.json').version

async function run() {
  const browser = await chromium.launch({
    ...(process.env.GOLDEN_CHROME ? {executablePath: process.env.GOLDEN_CHROME} : {}),
    headless: true,
    args: ['--disable-gpu', '--force-color-profile=srgb', '--disable-background-networking', '--disable-extensions']
  })
  const results = {}
  try {
    if (browser.version() !== pinnedVersion || playwright !== pinnedPlaywright) throw Error('Browser build changed')
    for (const scale of [1, 2]) {
      const page = await browser.newPage({viewport: {width: 100, height: 100}, deviceScaleFactor: scale,
        colorScheme: 'light', serviceWorkers: 'block', reducedMotion: 'no-preference', offline: true})
      await page.route('**/*', route => route.abort())
      for (const fixture of cases) {
        const name = fixture.name
        if (!/^[a-z0-9-]+$/.test(name)) throw Error('Invalid fixture name')
        await page.setContent('<!doctype html><meta http-equiv="Content-Security-Policy" ' +
          'content="default-src \'none\'; style-src \'unsafe-inline\'"><style>body{margin:0}svg{display:block}</style>' +
          fixture.svg)
        await page.evaluate(() => {
          const svg = document.querySelector('svg')
          svg.pauseAnimations()
          svg.setCurrentTime(0)
          window.observed = []
          for (const type of ['mousedown', 'mouseup', 'click']) {
            svg.addEventListener(type, event => {
              window.observed.push({kind: type, target: event.target.id, time: svg.getCurrentTime(), trusted: event.isTrusted})
            }, true)
          }
        })
        for (const [index, step] of fixture.steps.entries()) {
          // A seek alone skips repeatEvent. Run the actual boundary, pause
          // from its trusted notification, then sample the requested time.
          if (step.crossRepeat) await page.evaluate(async ({time, crossRepeat}) => {
            const svg = document.querySelector('svg')
            const source = document.getElementById(crossRepeat)
            svg.setCurrentTime(time - 0.125)
            await new Promise((resolve, reject) => {
              const timer = setTimeout(() => reject(Error('Missing repeat event')), 5000)
              source.addEventListener('repeatEvent', event => {
                clearTimeout(timer)
                svg.pauseAnimations()
                if (!event.isTrusted || svg.getCurrentTime() + .001 < time) reject(Error('Bad repeat event'))
                else resolve()
              }, {once: true})
              svg.unpauseAnimations()
            })
          }, step)
          await page.evaluate(time => document.querySelector('svg').setCurrentTime(time), step.time)
          if (step.click != null) await page.mouse.click(step.click, 50)
          await page.screenshot({path: path.join(out, name + '-' + index + '@' + scale + 'x.png')})
        }
        results[name + '@' + scale + 'x'] = await page.evaluate(() => window.observed)
      }
      await page.close()
    }
    fs.writeFileSync(path.join(out, 'events.json'), JSON.stringify(results, null, 2))
  } finally { await browser.close() }
}
run().catch(error => { console.error(error); process.exitCode = 1 })

