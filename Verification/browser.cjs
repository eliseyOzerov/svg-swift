// Only the locally generated, network-isolated controls from behavior.py run here.
// The original screenshot suite continues to run with scripting disabled.
const { chromium } = require('playwright')
const fs = require('node:fs')
const { observe } = require('./observations.cjs')
const [input, output] = process.argv.slice(2)
const probes = JSON.parse(fs.readFileSync(input))

async function read(page, session, probe, svg, methods) {
  // Isolate window handlers, focus state and pointer history between A/B.
  await page.goto('about:blank')
  if (page.viewportSize().width !== 100) await page.setViewportSize({width:100,height:100})
  await page.setContent('<!doctype html><meta http-equiv="Content-Security-Policy" ' +
    'content="default-src \'none\'; script-src \'unsafe-inline\'; style-src \'unsafe-inline\'; form-action \'none\'">' +
    '<style>body{margin:0}svg{width:100px;height:100px}</style>' + svg)
  await page.evaluate(() => {
    const root = document.querySelector('svg')
    root.pauseAnimations()
    root.setCurrentTime(.6)
    window.presses = []
    document.addEventListener('click', event => {
      event.preventDefault()
      const a = event.target.closest('a')
      if (a) window.presses.push(a.getAttribute('href') || a.getAttribute('xlink:href'))
    }, {capture:true})
  })
  if (probe.kind === 'accessibility') {
    if(probe.name==='aria-activedescendant') await page.locator('#target').focus()
    const { nodes } = await session.send('Accessibility.getFullAXTree')
    // Exclude renderer-generated backend identifiers.
    return nodes.filter(n => !n.ignored && !['RootWebArea','InlineTextBox'].includes(n.role.value))
      .map(n => [n.role.value,n.name?.value||'',n.description?.value||'',n.value?.value||'',
        (n.properties||[]).map(p=>[p.name,p.value.value??'',
          (p.value.relatedNodes||[]).map(e=>[e.idref??'',e.text??''])])])
  }
  if (probe.kind === 'link' || probe.kind === 'hit') {
    await page.mouse.click(50,50)
    const center = await page.evaluate(() => window.presses.splice(0))
    await page.mouse.click(5,5)
    const outside = await page.evaluate(() => window.presses.splice(0))
    return {center,outside}
  }
  if (probe.kind === 'focus') {
    if (probe.name === 'tabindex') await page.keyboard.press('Tab')
    await page.evaluate(() => new Promise(resolve=>requestAnimationFrame(()=>resolve())))
    return page.evaluate(() => document.activeElement?.id || '')
  }
  if (probe.kind === 'cursor') {
    await page.mouse.move(50,50)
    return page.evaluate(() => getComputedStyle(document.elementFromPoint(50,50)).cursor)
  }
  if (probe.kind === 'event') {
    const type = probe.name.slice(2)
    let method = 'Playwright pointer'
    if (probe.scope === 'timeline') {
      method = 'SVG animation clock'
      await page.evaluate(async type => {
        const svg = document.querySelector('svg')
        const anim = svg.querySelector('animate')
        const boundary = {begin:1,repeat:2,end:3}[type]
        // A seek alone can suppress repeat events. Play across the boundary
        // and pause in the real callback. No elapsed time enters the verdict.
        svg.setCurrentTime(boundary - .15)
        await new Promise((resolve,reject) => {
          const timer = setTimeout(()=>reject(Error('Missing animation event '+type)),5000)
          anim.addEventListener(type+'Event', e => {
            clearTimeout(timer)
            svg.pauseAnimations()
            if (!e.isTrusted || svg.getCurrentTime() + .001 < boundary)
              reject(Error('Unexpected animation event '+type))
            else resolve()
          },{once:true})
          svg.unpauseAnimations()
        })
      },type)
    } else if (probe.scope === 'drag') {
      method = 'Playwright drag'
      await page.evaluate(type => {
        const handle = document.createElement('div')
        handle.style.cssText = 'position:absolute;left:1px;top:1px;width:10px;height:10px'
        handle.draggable = true
        handle.textContent = 'x'
        document.body.append(handle)
        document.addEventListener('dragstart',e=>e.dataTransfer.setData('text/plain','local'))
        for(const name of ['dragover','drop'])document.addEventListener(name,e=>e.preventDefault())
        window.delivered = false
        document.querySelector('#target').addEventListener(type,e=>{if(e.isTrusted)window.delivered=true})
      },type)
      const source = ['dragstart','dragend','drag'].includes(type)
      const [start,end] = source ? [50,5] : [5,50]
      await page.mouse.move(start,start)
      await page.mouse.down()
      await page.mouse.move(end,end,{steps:10})
      await page.mouse.move(end+2,end+2)
      if (type==='dragleave') await page.mouse.move(start,start,{steps:10})
      await page.mouse.up()
      await page.waitForFunction(()=>window.delivered,null,{timeout:3000})
    } else if (probe.scope === 'mount') {
      method = 'Document load'
      await page.waitForLoadState('load')
    } else if (type === 'resize') {
      method = 'Viewport resize'
      await page.evaluate(() => {
        window.resized = new Promise(resolve => window.addEventListener('resize',
          () => resolve(window.innerWidth === 120), {once:true}))
      })
      await page.setViewportSize({width:120,height:120})
      await page.waitForFunction(() => window.resized, null, {timeout:3000})
    } else if (probe.scope === 'window') {
      method = 'Synthetic window event'
      await page.evaluate(type => window.dispatchEvent(new Event(type)), type)
    } else if (type === 'click') await page.mouse.click(50,50)
    else if (type === 'dblclick') await page.mouse.dblclick(50,50)
    else if (type === 'wheel') {
      await page.mouse.move(50,50)
      await page.evaluate(() => {
        window.wheelReceived = new Promise(resolve => document.querySelector('#target')
          .addEventListener('wheel', () => resolve(true), {once:true}))
      })
      await page.mouse.wheel(0,20)
      await page.waitForFunction(() => window.wheelReceived, null, {timeout:3000})
    } else if (['mousedown','mouseup','mousemove','mouseenter','mouseleave','mouseover','mouseout'].includes(type)) {
      await page.mouse.move(2,2)
      await page.mouse.move(50,50)
      if (type === 'mousedown' || type === 'mouseup') await page.mouse.click(50,50)
      if (type === 'mouseleave' || type === 'mouseout') await page.mouse.move(2,2)
    }
    else if (type === 'focus') {
      method = 'Element focus'
      await page.locator('#target').focus()
    }
    else if (['keydown','keyup','keypress'].includes(type)) {
      method = 'Playwright keyboard'
      await page.locator('#target').focus()
      await page.keyboard.press('x')
    } else {
      method = 'Synthetic DOM event'
      await page.evaluate(type => {
        const node = document.querySelector('#target')
        const eventName = type
        let delivered = false
        node.addEventListener(eventName, () => { delivered=true }, {once:true})
        node.dispatchEvent(new Event(eventName,{bubbles:true,cancelable:true}))
        if (!delivered) throw Error('Event never reached its target')
      },type)
    }
    methods[probe.id] = method
  }
  return page.locator('#target').evaluate(node => getComputedStyle(node).fill)
}

async function main() {
  const browser = await chromium.launch({executablePath:process.env.GOLDEN_CHROME,headless:true,
    args:['--disable-gpu','--force-color-profile=srgb','--disable-background-networking','--disable-extensions']})
  try {
    const page = await browser.newPage({viewport:{width:100,height:100},locale:'en-US',serviceWorkers:'block'})
    await page.route('**/*',route=>route.abort())
    const session = await page.context().newCDPSession(page)
    await session.send('Accessibility.enable')
    const result = {version:browser.version(),methods:{}}
    for (const p of probes) {
      if (['view','semantic'].includes(p.kind)) continue
      result[p.id] = []
      for (const svg of [p.a,p.b]) result[p.id].push(await read(page,session,p,svg,result.methods))
    }
    const observed = await observe(browser,probes)
    for(const [id,pair] of Object.entries(observed)){
      if (id in result) result[id].forEach((side,i)=>{side.policy=pair[i]})
      else result[id]=pair
    }
    fs.writeFileSync(output,JSON.stringify(result,null,2))
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=2})
