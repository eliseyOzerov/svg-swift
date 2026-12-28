"""Independent controls for visual behavior. No frozen fixture is replaced.

For equivalences each renderer compares A and B against two simpler drawings
at the same surface coordinates. For direct comparisons Chromium supplies
the expected pixels. Controls with no browser contrast never give credit.
"""
from dataclasses import dataclass
from xml.etree import ElementTree
from behavior import ROOT, document
from paint_controls import additional_paints, filters, paints


@dataclass(frozen=True)
class Case:
    description: str
    variants: tuple
    time: float


def examples():
    cases = {}

    def add(i, title, a, b, x=None, y=None, t=.5):
        if i in cases or a==b or (x is None)!=(y is None):
            raise ValueError(f'Bad control pair {i}')
        if x is not None and (x==y or (a,b)==(x,y)):
            raise ValueError(f'Indistinguishable expectations {i}')
        variants = (a,b) if x is None else (a,b,x,y)
        cases[i]=Case(title,variants,t)

    def rect(x=10,y=30,w=20,h=20,paint='black'):
        return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{paint}"/>'

    def style(i,key,value):
        return f'style="{key}:{value}"' if i in css else f'{key}="{value}"'

    css={77,82,84,128,130,132,162,185,187,189,191,291,303,315,331,338,350,352,
         354,356,358,360,362,364,366,368,384,387,404,412,420,330}
    block=rect()
    full=rect(0,0,100,100)
    right=rect(50)
    # SMIL times are binary fractions. Integer geometry makes the expected
    # position independent of the two shape rasterizers.
    def animated(attr, name='x'):
        return (block[:-2]+f'><animate attributeName="{name}" {attr}/></rect>')

    def timing(i,label,attr,a,b,xa,xb,t=.5):
        add(i,label,animated(attr.replace('@',a)),animated(attr.replace('@',b)),rect(xa),rect(xb),t)

    motion='from="10" to="50" dur="1s" '
    timing(3,'Accumulate the second translation',
           'from="0" to="20" dur="1s" repeatCount="3" accumulate="@"','none','sum',10,30,1.5)
    def transform(extra):
        return ('<rect width="20" height="20" transform="translate(0 30)">'
                f'<animateTransform attributeName="transform" dur="1s" {extra}/></rect>')
    add(4,'Replace or add to the existing translation',
        *(transform(f'type="translate" from="0 0" to="40 0" additive="{v}"') for v in ['replace','sum']),
        rect(20,0),rect(20,30))
    add(7,'Midpoint of a horizontal animation',block,animated(motion),rect(),rect(30))
    add(8,'Midpoint of a motion path',block,block[:-2]+'><animateMotion dur="1s" path="M0 0H80"/></rect>',block,right)
    add(9,'Translate a rectangle at half time',block,transform('type="translate" from="0 30" to="60 30"'),block,rect(30))
    add(58,'Animate x or y',animated(motion),animated(motion,'y'),rect(30),rect(10,30))
    timing(63,'Delay the animation start',motion+'begin="@"','0s','1s',30,10)
    timing(65,'Relative displacement','from="10" by="@" dur="1s"','20','60',20,40)
    timing(67,'Continuous or discrete position',motion+'calcMode="@"','linear','discrete',40,50,.75)
    timing(93,'Double the duration','from="10" to="50" dur="@"','1s','2s',30,20)
    timing(99,'End before or after sampling',motion+'end="@"','.25s','.75s',10,30)
    timing(126,'Freeze or remove after the end',motion+'fill="@"','freeze','remove',50,10,1.5)
    timing(147,'Different starting positions','from="@" to="50" dur="1s"','10','30',30,40)
    add(172,'Linear motion between path fractions',
        *(block[:-2]+'><animateMotion dur="1s" path="M0 0H80" calcMode="linear" keyTimes="0;1" '
          f'keyPoints="0;{end}"/></rect>' for end in ('1','.5')),right,rect(30))
    timing(173,'Bezier midpoint with linear time axis',
           motion+'calcMode="spline" keyTimes="0;1" keySplines="@"','0 0 1 1','0 0 1 0',30,15)
    timing(174,'Change the middle key time','values="10;30;70" keyTimes="0;@;1" dur="1s"','.25','.5',30,20,.25)
    timing(200,'Limit active duration',motion+'max="@"','.25s','1s',10,30)
    timing(204,'Keep the animation active after an early end',motion+'end=".25s" min="@"','0s','.75s',10,30)
    route='<defs><path id="motion" d="M0 0H80"/></defs>'
    add(206,'Select the referenced motion path',
        *(route+block[:-2]+'><animateMotion dur="1s" path="M0 0H40">'+mp+'</animateMotion></rect>'
          for mp in ('','<mpath href="#motion"/>')),rect(30),right)
    timing(323,'Observe a second repeat',motion+'repeatCount="@"','1','2',10,30,1.5)
    timing(324,'End repeats by duration',motion+'repeatDur="@"','1s','2s',10,30,1.5)
    timing(326,'Restart playback halfway through',motion+'begin="0s;.5s" restart="@"','never','always',40,20,.75)
    add(336,'Set a position for one second',block,block[:-2]+'><set attributeName="x" to="50" dur="1s"/></rect>',block,right)
    timing(393,'Different target positions','from="10" to="@" dur="1s"','30','70',20,40)
    add(398,'Change transform type at fixed time',
        *(transform(f'type="{v}" from="1" to="3"') for v in ['translate','scale']),
        rect(2,0),rect(0,0,40,40))
    timing(402,'Change midpoint of a value list','values="10;@;50" dur="1s"','20','40',20,40)

    # Path syntax. Compare shorthand and relative segments with explicit
    # geometry. The straight closing edge of a filled path is implicit, so
    # use a stroked open path for the closepath check.
    def path(d):
        return f'<path d="{d}" fill="none" stroke="black" stroke-width="8"/>'

    for i,desc,template,values,expected in [
        (2,'Sweep the arc either way','M20 50a30 30 0 0 @ 60 0',('0','1'),
         ('M20 50A30 30 0 0 0 80 50','M20 50A30 30 0 0 1 80 50')),
        (66,'Compare relative and absolute cubics','M20 50c10 @ 50 @ 60 0',('-40','40'),
         ('M20 50C30 10 70 10 80 50','M20 50C30 90 70 90 80 50')),
        (155,'Horizontal segment length','M20 30h@',('20','60'),('M20 30L40 30','M20 30L80 30')),
        (175,'Relative line endpoint','M20 30l@ 0',('20','60'),('M20 30H40','M20 30H80')),
        (183,'Start a second subpath','M10 10h10m@ 40h20',('0','40'),
         ('M10 10L20 10M20 50L40 50','M10 10L20 10M60 50L80 50')),
        (313,'Relative quadratic controls','M20 50q30 @ 60 0',('-40','40'),
         ('M20 50Q50 10 80 50','M20 50Q50 90 80 50')),
        (332,'Reflect the previous cubic control','M10 50C20 20 40 20 50 50s30 @ 40 0',('30','-30'),
         ('M10 50C20 20 40 20 50 50C60 80 80 80 90 50','M10 50C20 20 40 20 50 50C60 80 80 20 90 50')),
        (376,'Reflect the previous quadratic control','M10 50Q30 20 50 50t40 @',('0','30'),
         ('M10 50Q30 20 50 50Q70 80 90 50','M10 50Q30 20 50 50Q70 80 90 80')),
        (401,'Vertical segment length','M30 20v@',('20','60'),('M30 20L30 40','M30 20L30 80')),
    ]:
        add(i,desc,*(path(template.replace('@',x)) for x in values),*map(path,expected))
    add(425,'Include the closing segment',path('M20 20H80V80'),path('M20 20H80V80z'),
        path('M20 20L80 20L80 80'),path('M20 20L80 20L80 80Z'))

    for i,tag in [(68,'circle'),(98,'ellipse')]:
        def round_shape(cx):
            radii='r="20"' if tag=='circle' else 'rx="20" ry="15"'
            return f'<{tag} cx="{cx}" cy="50" {radii}/>'
        add(i,'Place a '+tag+' at two centers',round_shape(25),round_shape(75))
    for i,key,values in [(82,'cx',(25,75)),(84,'cy',(25,75)),(315,'r',(10,35))]:
        def circle(v,styled):
            attrs=dict(cx=50,cy=50,r=20)
            attrs[key]=v
            return '<circle '+' '.join(style(i,k,n) if k==key and styled else f'{k}="{n}"' for k,n in attrs.items())+'/>'
        add(i,'CSS circle '+key,*(circle(v,s) for s in (True,False) for v in values))
    for i,key in [(330,'rx'),(331,'ry')]:
        add(i,'Round a square using CSS '+key,
            *(f'<rect x="10" y="10" width="80" height="80" style="{key}:{v}px"/>' for v in (0,30)),
            rect(10,10,80,80),'<rect x="10" y="10" width="80" height="80" rx="30" ry="30"/>')
    for i,key in [(412,'x'),(420,'y')]:
        add(i,'CSS rect '+key,*(f'<rect width="20" height="20" style="{key}:{v}px"/>' for v in (10,50)),
            *(rect(v,0) if key=='x' else rect(0,v) for v in (10,50)))
    add(181,'Horizontal line endpoints',*(f'<line x1="10" y1="40" x2="{v}" y2="40" stroke="black" stroke-width="20"/>' for v in (30,70)),
        block,rect(w=60))
    for i,tag in [(293,'path'),(304,'polygon'),(308,'polygon'),(309,'polyline'),(318,'rect')]:
        def square(x):
            if tag=='path': return f'<path d="M{x} 30h20v20h-20Z"/>'
            if tag=='rect': return f'<rect x="{x}" y="30" width="20" height="20"/>'
            return f'<{tag} points="{x},30 {x+20},30 {x+20},50 {x},50"/>'
        if i==304 or i==318: add(i,'Horizontal position by '+tag,square(10),square(50),block if i==304 else square(10),right if i==304 else '<path d="M50 30h20v20h-20Z"/>')
        else: add(i,'Filled area of a '+tag,'',square(10),'',block)

    # Explicit clipping, masking, coordinate systems and local references.
    clipped=rect(20,20,40,40)
    add(70,'Clip the fixed viewport to opposite halves',
        *(ROOT[:-1]+f' style="position:fixed" clip="rect(0px,{x+50}px,100px,{x}px)">'+full+'</svg>'
          for x in (0,50)))
    for i,tag,ref in [(73,'clipPath','clip-path'),(195,'mask','mask')]:
        shape=rect(20,20,40,40,'white')
        applied=full.replace('<rect ',f'<rect {ref}="url(#p)" ')
        def mask(body,attrs=''):
            return f'<defs><{tag} id="p" {attrs}>{body}</{tag}></defs>'
        m=mask(shape)
        add(i,'Define '+tag+' at two positions',m+applied,
            mask(rect(50,20,40,40,'white'))+applied,clipped,rect(50,20,40,40))
        add(71 if i==73 else 196,'Apply '+ref,m+full,m+applied,full,clipped)
        units='clipPathUnits' if i==73 else 'maskContentUnits'
        target=rect(20,20,60,60).replace('<rect ',f'<rect {ref}="url(#p)" ')
        add(74 if i==73 else 198,'Map one unit to the object bounds',
            *(mask(rect(0,0,1,1,'white'),f'{units}="{u}"')+target for u in ['userSpaceOnUse','objectBoundingBox']),
            '',rect(20,20,60,60))
    add(199,'Change coordinate units of the mask region',
        *(f'<defs><mask id="p" maskUnits="{u}" x="0" y="0" width="1" height="1">'+rect(0,0,100,100,'white')+
          '</mask></defs>'+clipped.replace('<rect ','<rect mask="url(#p)" ') for u in ['userSpaceOnUse','objectBoundingBox']),
        '',clipped)
    add(197,'Black is opaque but has no luminance',
        *(f'<defs><mask id="p" mask-type="{k}">'+full+'</mask></defs>'+clipped.replace('<rect ','<rect mask="url(#p)" ') for k in ['alpha','luminance']),
        clipped,'')
    add(85,'Definitions stay hidden',block,'<defs>'+block+'</defs>','<path d="M10 30h20v20h-20Z"/>','')
    add(150,'Inherited group translation','<g>'+block+'</g>','<g transform="translate(40 0)">'+block+'</g>',block,right)
    for i in [159,374,400]:
        if i==159:
            add(i,'Resolve a matching identifier',
                *(f'<defs><g id="{name}">'+block+'</g></defs><use href="#s"/>' for name in ['s','other']),block,'')
        elif i==374:
            add(i,'Map a symbol into a viewport',
                *(f'<defs><symbol id="s" viewBox="0 0 20 20">{rect(0,0)}</symbol></defs>'
                  f'<use href="#s" x="10" y="30" width="{w}" height="{w}"/>' for w in [20,40]),block,rect(w=40,h=40))
        else:
            add(i,'Place a local instance',*('<defs><g id="s">'+block+f'</g></defs><use href="#s" x="{x}"/>' for x in [0,40]),block,right)
    add(373,'Only the first child is selected','<switch>'+block+right+'</switch>','<switch>'+right+block+'</switch>',block,right)
    for i,attr,value in [(325,'requiredExtensions','urn:unsupported:extension'),(375,'systemLanguage','qaa')]:
        add(i,'Conditional branch using '+attr,'<switch>'+block+right+'</switch>',
            '<switch>'+block.replace('<rect ',f'<rect {attr}="{value}" ')+right+'</switch>',block,right)

    def viewport(attributes):
        return f'<svg {attributes}>'+rect(0,0,20,20)+'</svg>'
    add(372,'Nested viewport origin',viewport('x="10" y="30"'),viewport('x="50" y="30"'),block,right)
    add(311,'Meet or stretch a rectangular viewport',
        *(viewport(f'width="80" height="40" viewBox="0 0 40 40" preserveAspectRatio="{s}"') for s in ('none','xMidYMid meet')),
        rect(0,0,40,20),rect(20,0))
    for i,key in [(156,'height'),(408,'width')]:
        other='width' if key=='height' else 'height'
        add(i,'Scale the viewport '+key,
            *(viewport(f'{key}="{v}" {other}="40" viewBox="0 0 40 40" preserveAspectRatio="none"') for v in (40,80)),
            rect(0,0),rect(0,0,20,40) if i==156 else rect(0,0,40,20))
    for i,key in [(411,'x'),(419,'y')]:
        add(i,'Translate a viewport along '+key,*(viewport(f'{key}="{n}" width="30" height="30"') for n in (10,50)),
            *(rect(n,0) if i==411 else rect(0,n) for n in (10,50)))
    add(406,'Scale with viewBox',
        *(viewport(f'width="80" height="80" viewBox="0 0 {s} {s}"') for s in [40,80]),rect(0,0,40,40),rect(0,0))
    add(289,'Clip overflow at a viewport boundary',
        *(f'<svg width="20" height="20" overflow="{v}">'+full+'</svg>' for v in ['visible','hidden']),full,rect(0,0))
    add(394,'Transform a nested viewport',*(viewport(f'transform="translate({n} 30)"') for n in (10,50)),block,right)
    add(395,'Transform a painted object',*(block.replace('<rect ',f'<rect transform="translate({n})" ') for n in [0,40]),block,right)
    add(396,'Move the center of rotation',
        *(block.replace('<rect ',f'<rect transform="rotate(180)" transform-origin="{v} 40" ') for v in [20,40]),
        block,right)

    # Solid paints and the cascade. Use integer bounds and exact primaries.
    blue,red=(rect(paint=color) for color in ('blue','red'))
    for i,attr in [(69,'class'),(75,'color'),(201,'media'),(369,'style'),(370,'style element'),(391,'title')]:
        if i==69:
            sources=['<style>.a{fill:red}.b{fill:blue}</style>'+block.replace('fill="black"',f'class="{c}"') for c in ['a','b']]
        elif i==75:
            sources=[block.replace('fill="black"',f'fill="currentColor" color="{c}"') for c in ['red','blue']]
        elif i==201:
            sources=[f'<style media="{v}">rect{{fill:red}}</style>'+blue for v in ['screen','print']]
        elif i==369:
            # The style attribute must win over the presentation attribute.
            # For repeated declarations the last declaration takes priority.
            sources=[block.replace('<rect ',f'<rect style="fill:{first};fill:{last}" ')
                     for first,last in [('blue','red'),('red','blue')]]
        elif i==370:
            sources=[f'<style>rect{{fill:{c}}}</style>'+block for c in ['red','blue']]
        else:
            sources=['<style title="primary">rect{fill:blue}</style>'+f'<style title="{title}">rect{{fill:red}}</style>'+block for title in ['primary','other']]
        add(i,attr+' selects a fill',*sources,red,blue)
    for i,attr,values in [(89,'display',('inline','none')),(407,'visibility',('visible','hidden'))]:
        add(i,attr+' controls painted pixels',*(block.replace('<rect ',f'<rect {attr}="{v}" ') for v in values),block,'')
    for i,key in [(127,'fill'),(128,'fill'),(129,'fill-opacity'),(130,'fill-opacity'),(284,'opacity')]:
        colors=key=='fill'
        add(i,key+' on a square',
            *(block.replace('fill="black"',style(i,key,v)) for v in (['red','blue'] if colors else ['1','0'])),
            '<path fill="red" d="M10 30h20v20H10Z"/>' if colors else block,
            '<path fill="blue" d="M10 30h20v20H10Z"/>' if colors else '')
    for i in [72,131,132]:
        key='clip-rule' if i==72 else 'fill-rule'
        def ring(rule):
            body='<path d="M10 10H90V90H10Z M30 30H70V70H30Z" '+style(i,key,rule)+'/>'
            if i==72:
                return '<defs><clipPath id="p">'+body+'</clipPath></defs>'+full.replace('<rect ','<rect clip-path="url(#p)" ')
            return body
        add(i,'Nested subpaths with '+key,ring('nonzero'),ring('evenodd'),rect(10,10,80,80),
            rect(10,10,80,20)+rect(10,70,80,20)+rect(10,30,20,40)+rect(70,30,20,40))
    for i in (290,291):
        add(i,'Fill before or after a stroke',
            *(f'<rect x="30" y="30" width="40" height="40" stroke="red" stroke-width="20" {style(i,"paint-order",v)}/>'
              for v in ('fill stroke','stroke fill')),
            rect(20,20,60,60,'red')+rect(40,40),rect(20,20,60,60,'red')+rect(30,30,40,40))

    def stroke(attrs='',width=20,color='black',d='M10 40H90'):
        return f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}" {attrs}/>'
    for i,key in [(353,'stroke'),(355,'stroke-dasharray'),(357,'stroke-dashoffset'),
                  (359,'stroke-linecap'),(361,'stroke-linejoin'),(363,'stroke-miterlimit'),
                  (365,'stroke-opacity'),(367,'stroke-width')]:
        for j in (i,i+1):
            def prop(value):return style(j,key,value)
            if i==353:
                a,b=(stroke().replace('stroke="black"',prop(color)) for color in ['red','blue'])
                x,y=(rect(w=80,paint=color) for color in ['red','blue'])
            if i==355:
                a,b=(stroke(prop(s)) for s in ['none','20 20'])
                x,y=rect(w=80),block+right
            if i==357:
                a,b=(stroke('stroke-dasharray="20 20" '+prop(s)) for s in ['0','20'])
                x,y=block+right,rect(30)+rect(70)
            if i==359:
                a,b=(stroke(prop(s),d='M20 40H80') for s in ['butt','square'])
                x,y=rect(20,30,60,20),rect(w=80)
            if i==361:
                a,b=(stroke(prop(s),d='M20 70V30H80') for s in ['miter','bevel'])
                x=rect(10,20,70,20)+rect(10,40,20,30)
                y='<path d="M10 70V30L20 20H80V40H30V70Z"/>'
            if i==363:
                a,b=(stroke(prop(s),d='M20 70V30H80') for s in ['1','4'])
                x='<path d="M10 70V30L20 20H80V40H30V70Z"/>'
                y=rect(10,20,70,20)+rect(10,40,20,30)
            if i==365:
                a,b=(stroke(prop(s)) for s in ['1','0'])
                x,y=rect(w=80),''
            if i==367:
                a,b=(stroke().replace('stroke-width="20"',prop(s)) for s in ['20','40'])
                x,y=rect(w=80),rect(10,20,80,40)
            add(j,key+' on an aligned path',a,b,x,y)
    for i in (403,404):
        add(i,'Stroke width under magnification',
            *(stroke('transform="scale(2)" '+style(i,'vector-effect',v),width=10,d='M5 20H45') for v in ('none','non-scaling-stroke')),
            rect(w=80),rect(10,35,80,10))
    add(295,'Calibrate dash lengths with pathLength',*(stroke(f'stroke-dasharray="10 10" pathLength="{v}"') for v in [80,40]),
        ''.join(rect(x,w=10) for x in [10,30,50,70]),block+right)

    paints(add,rect,style)
    filters(add,rect)
    additional_paints(add,rect,style)
    text_and_images(add,rect,style)
    return cases


def shots(cases):
    # The browser batches by the final letter. Place four-variant groups
    # first so that a, b and their controls x, y share device coordinates.
    result=[]
    # Append the new root clip so existing probes retain their tile origins.
    for i,c in sorted(cases.items(),key=lambda item:(-len(item[1].variants),item[0]==70,item[0])):
        for side,body in zip('abxy',c.variants):
            svg=document(body)
            ElementTree.fromstring(svg)
            result.append(dict(name=f'test-{i:03d}-{side}',fixture='',t=c.time,w=100,h=100,svg=svg))
    return result


def text_and_images(add,rect,style):
    # Use fully visible baselines and avoid relying on the default font
    # when the purpose of the check is glyph placement.
    def text(attrs='',body='Ab',x=15,y=50,size=24):
        return f'<text x="{x}" y="{y}" font-family="Helvetica Neue" font-size="{size}" {attrs}>{body}</text>'
    for i,attr,x,y in [(5,'alignment-baseline','baseline','middle'),(62,'baseline-shift','0','12')]:
        add(i,attr+' on a text span',*(text(body=f'<tspan {attr}="{n}">Mix</tspan>') for n in (x,y)))
    for i,key,a,b in [(91,'dominant-baseline','auto','middle'),(142,'font-style','normal','italic'),
                      (141,'font-stretch','normal','condensed'),(144,'font-weight','normal','bold'),
                      (178,'letter-spacing','0','10'),(329,'rotate','0','45'),
                      (383,'text-anchor','start','end'),(384,'text-anchor','start','end'),
                      (385,'text-decoration','none','underline'),(409,'word-spacing','0','15'),
                      (410,'writing-mode','horizontal-tb','vertical-rl')]:
        add(i,key+' on visible lettering',*(text(style(i,key,v),body='A B' if i==409 else 'Ab',
            x=50 if i in (383,384,410) else 12,y=25 if i==410 else 50) for v in (a,b)))
    add(94,'Relative and absolute text x',text('dx="0"'),text('dx="20"'),text(),text(x=35))
    add(95,'Relative and absolute text y',text('dy="0"'),text('dy="20"'),text(),text(y=70))
    add(138,'Font family on a common baseline',text(),text().replace('Helvetica Neue','Courier'))
    add(139,'Two font sizes',text(size=16),text(size=36))
    add(292,'Place text on a horizontal or vertical path',
        *(text(body=f'<textPath path="{path}">Ab</textPath>',x=0,y=0) for path in ('M20 50H90','M50 10V90')))
    add(382,'Render a complete text run','',text())
    add(397,'Override only the span fill',
        *(text(body=f'<tspan fill="{c}">Ab</tspan>') for c in ('red','blue')),text('fill="red"'),text('fill="blue"'))
    add(418,'Collapse or preserve internal spaces',*(text(f'xml:space="{v}"','A   B') for v in ('default','preserve')))
    add(145,'Paint an embedded HTML box',
        *(f'<foreignObject x="{n}" y="30" width="20" height="20">'
          '<div xmlns="http://www.w3.org/1999/xhtml" style="width:20px;height:20px;background:black"/>'
          '</foreignObject>' for n in [10,50]),rect(),rect(50))
    import base64
    from io import BytesIO
    from PIL import Image
    def image(color):
        data=BytesIO()
        Image.new('RGB',(2,2),color).save(data,format='PNG')
        return ('<image x="10" y="30" width="20" height="20" href="data:image/png;base64,'+
                base64.b64encode(data.getvalue()).decode()+'"/>')
    add(160,'Decode a local raster with known pixels',image('red'),image('blue'),rect(paint='red'),rect(paint='blue'))

    for i,key,a,b in [(88,'direction','ltr','rtl'),(143,'font-variant','normal','small-caps'),
                      (177,'lengthAdjust','spacing','spacingAndGlyphs'),(386,'text-rendering','optimizeSpeed','geometricPrecision'),
                      (387,'text-rendering','optimizeSpeed','geometricPrecision'),(388,'textLength','35','86'),
                      (399,'unicode-bidi','normal','bidi-override')]:
        attr={177:'textLength="80" ',399:'direction="rtl" '}.get(i,'')
        add(i,key+' on a mixed-case run',
            *(text(attr+style(i,key,v),'MiXeD',x=50 if i==88 else 94 if i==399 else 4,size=14.75)
              for v in [a,b]))
    family='Helvetica Neue'
    guide='<defs><path id="p" d="M5 70H95"/></defs>'
    add(345,'Offset glyphs on a simple guide',
        *(guide+f'<text font-family="{family}" font-size="24"><textPath href="#p" startOffset="{off}">Ab</textPath></text>' for off in (10,30)))
    # Chromium uses different glyph rasterization on a path even on a
    # horizontal guide. Compare both renderers directly for this pair.
    add(389,'Move a run onto a lower horizontal guide',text(),
        guide+f'<text font-family="{family}" font-size="24"><textPath href="#p" startOffset="10">Ab</textPath></text>')
    for i in [337,338]:
        add(i,'Rasterize an inclined edge',
            *(f'<path d="M5 5L95 20V75Z" {style(i,"shape-rendering",v)}/>' for v in ('auto','crispEdges')))
    two=Image.new('RGB',(2,2),'blue')
    two.putpixel((0,0),(255,255,255))
    data=BytesIO()
    two.save(data,format='PNG')
    uri='data:image/png;base64,'+base64.b64encode(data.getvalue()).decode()
    for i in [161,162]:
        add(i,'Magnify a two-color image',
            *(f'<image width="80" height="80" href="{uri}" {style(i,"image-rendering",v)}/>' for v in ('auto','pixelated')))
