// Standalone SVG documents in a disposable, offline browser context.
// All virtual hosts below are fulfilled in memory. No real destinations,
// credential store, browser downloads folder or external site is involved.
const ORIGIN = 'https://svg.invalid'
const SOURCE = ORIGIN + '/test.svg'
const NEXT = ORIGIN + '/path'
const IMAGE = 'https://image.invalid/sample.svg'
const click = page => page.mouse.click(50,50)

async function observe(browser, probes) {
  const context = await browser.newContext({viewport:{width:100,height:100},
    locale:'en-US',serviceWorkers:'block',acceptDownloads:false,offline:true})
  const page = await context.newPage()
  const session = await context.newCDPSession(page)
  await session.send('Accessibility.enable')
  context.setDefaultTimeout(5000)
  let xml = ''
  const unexpected = new Set()
  await context.route('**/*',async route=>{
    const url=route.request().url()
    if(url===SOURCE) return route.fulfill({contentType:'image/svg+xml',body:xml})
    if(url===IMAGE) return route.fulfill({contentType:'image/svg+xml',
      headers:{'Access-Control-Allow-Origin':'*'},
      body:'<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>'})
    if(url===NEXT||url===ORIGIN+'/one'||url===ORIGIN+'/two')
      return route.fulfill({contentType:'text/html',body:'<!doctype html><title>Arrived</title>'})
    unexpected.add(url)
    return route.abort()
  })
  async function load(svg){
    xml=svg
    await page.goto('about:blank')
    await page.goto(SOURCE)
  }

  async function policy(probe,svg){
    // Use the same attributes as the fragment checks. The virtual document
    // path lets the network and navigation events become observable.
    await load(svg.replace('href="#one"','href="/path"'))
    switch (probe.name){
      case 'hreflang':
        return page.locator('a').evaluate(a=>a.hreflang)
      case 'xlink:title': {
        const {nodes}=await session.send('Accessibility.getFullAXTree')
        return nodes.find(n=>n.role.value==='link')?.name?.value??''
      }
      case 'download': {
        const [file]=await Promise.all([page.waitForEvent('download'),click(page)])
        return file.suggestedFilename()
      }
      case 'ping': {
        const [ping]=await Promise.all([
          context.waitForEvent('request',{predicate:r=>r.method()==='POST'}),
          page.waitForURL(NEXT),click(page)])
        return new URL(ping.url()).pathname
      }
      case 'target': {
        if(svg.includes('target="_blank"')){
          const [tab]=await Promise.all([page.waitForEvent('popup'),click(page)])
          try {
            await tab.waitForURL(NEXT)
            return page.url()===SOURCE?'new context':'unexpected navigation'
          } finally {await tab.close()}
        }
        await Promise.all([page.waitForURL(NEXT),click(page)])
        return 'same context'
      }
      case 'referrerpolicy':
      case 'rel': {
        const [request]=await Promise.all([page.waitForRequest(NEXT),page.waitForURL(NEXT),click(page)])
        const value=request.headers().referer
        return !value?'no referrer':value===SOURCE?'full referrer':value===ORIGIN+'/'?'origin':'other'
      }
      default: throw Error('Missing link control '+probe.name)
    }
  }

  async function view(svg){
    await load(svg)
    const center=()=>page.evaluate(()=>getComputedStyle(document.elementFromPoint(50,50)).fill)
    const before=await center()
    await Promise.all([page.waitForURL(SOURCE+'#detail'),click(page)])
    await page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r))))
    return {before,color:await center(),fragment:new URL(page.url()).hash}
  }

  async function semantic(probe,svg){
    await load(svg)
    if(probe.id===79){
      // Probe the script property on the original input separately from
      // image loading. The latter is a browser-only CORS control.
      return page.evaluate(async({url,mode})=>{
        const script=document.querySelector('script')
        const image=document.createElementNS('http://www.w3.org/2000/svg','image')
        image.crossOrigin=mode
        const ready=new Promise(resolve=>{
          image.onload=()=>resolve('loaded')
          image.onerror=()=>resolve('blocked')
        })
        image.setAttribute('href',url)
        document.documentElement.append(image)
        return {scriptMode:script.crossOrigin??null,imageControl:await ready}
      },{url:IMAGE,mode:svg.includes('anonymous')?'anonymous':'use-credentials'})
    }
    return page.evaluate(({name,id})=>{
      const element=document.querySelector('['+name+']')
      if (!element) throw Error('Missing semantic target '+name)
      if (id===171) return [element.kernelUnitLengthX.baseVal,element.kernelUnitLengthY.baseVal]
      if (id===203 || id===341 || id===339) return element[name]?.baseVal??null
      if ([140,151,152,294].includes(id)) return getComputedStyle(element).getPropertyValue(name)||null
      return element[name]?.baseVal??(typeof element[name]==='string'?element[name]:null)
    },{name:probe.name,id:probe.id})
  }

  try {
    const results={}
    for(const p of probes){
      let read
      if (p.kind==='link' && p.policy) read=svg=>policy(p,svg)
      else if (p.kind==='view') read=view
      else if (p.kind==='semantic') read=svg=>semantic(p,svg)
      else continue
      results[p.id]=[await read(p.a),await read(p.b)]
    }
    if(unexpected.size)throw Error('Unexpected request in the offline simulator')
    return results
  } finally {await context.close()}
}

module.exports={observe}
