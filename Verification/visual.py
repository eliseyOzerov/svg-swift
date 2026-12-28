"""Supplemental A/B probes. Never edit or substitute a frozen comparison."""
import base64
import io
from PIL import Image
from behavior import document, ROOT


def pairs():
    result = {}

    def add(index, description, body, a, b, t=0.6):
        if index in result or '@' not in body or a == b:
            raise ValueError(f'Bad visual probe {index}')
        result[index] = (description, body.replace('@', a), body.replace('@', b), t)

    def filter_pair(index, description, primitives, a, b, attributes=''):
        body = (f'<defs><filter id="f" {attributes}>{primitives}</filter></defs>'
                '<rect x="14" y="12" width="70" height="66" fill="#c85428" filter="url(#f)"/>')
        add(index, description, body, a, b)

    rect = '<rect x="10" y="12" width="50" height="43" fill="#184889"'
    text = '<text x="8" y="60" font-family="Arial" font-size="21" @>MiXeD</text>'
    animate = '<rect y="20" width="12" height="30"><animate attributeName="x" from="0" to="40" dur="1s" @/></rect>'
    motion = '<circle cx="10" cy="50" r="8"><animateMotion dur="1s" path="M0 0 H75" @/></circle>'
    add(3, 'Second repeat accumulates displacement', animate.replace(' @', ' repeatCount="3" accumulate="@"'), 'none', 'sum', 1.5)
    # On a nested viewport the computed value changes but the pixels do not.
    add(70, 'Clip an absolutely positioned root',
        ROOT[:-1]+' style="position:absolute" clip="@">'+rect+'/></svg>',
        'auto', 'rect(0px,30px,30px,0px)')
    for i, attr in [(76, 'color-interpolation="@"'), (77, 'style="color-interpolation:@"')]:
        add(i, 'Black to white gradient midpoint', '<defs><linearGradient id="g" '+attr+'><stop/><stop offset="1" stop-color="white"/></linearGradient></defs><rect width="100" height="100" fill="url(#g)"/>', 'sRGB', 'linearRGB')
    filter_pair(78, 'Half-intensity color matrix', '<feColorMatrix type="matrix" values=".5 0 0 0 0 0 .5 0 0 0 0 0 .5 0 0 0 0 0 1 0"/>', 'linearRGB', 'sRGB', 'color-interpolation-filters="@"')
    add(88, 'Direction changes text start edge', text.replace('x="8"', 'x="50"'), 'direction="rtl"', 'direction="ltr"')
    for i, prop, kind, a, b in [(6,'amplitude','gamma','.2','1'),(100,'exponent','gamma','.4','4'),
                                (165,'intercept','linear','0','.4'),(340,'slope','linear','.2','1'),
                                (378,'tableValues','table','0 1','1 0')]:
        filter_pair(i, f'Red transfer {prop}', f'<feComponentTransfer><feFuncR type="{kind}" {prop}="@"/></feComponentTransfer>', a, b)
    for i, channel in enumerate('ABGR', 111):
        filter_pair(i, f'Zero the {channel} channel', '<feComponentTransfer>@</feComponentTransfer>', '', f'<feFunc{channel} type="linear" slope="0"/>')
    for i, attr, a, b in [(64,'bias','0','.3'), (96,'edgeMode','none','duplicate'), (171,'kernelUnitLength','1','5')]:
        filter_pair(i, f'Convolution {attr}', f'<feConvolveMatrix order="3" kernelMatrix="1 1 1 1 1 1 1 1 1" {attr}="@"/>', a, b,
                    'x="0" y="0" width="1" height="1"')
    for i, primitive in [(106,'feDiffuseLighting'), (122,'feSpecularLighting')]:
        filter_pair(i, 'Illumination by distant light', '@', '<feOffset/>', f'<{primitive}><feDistantLight azimuth="30" elevation="45"/></{primitive}>')
    for i, prop, a, b in [(180,'limitingConeAngle','8','70'),(305,'pointsAtX','20','80'),
                           (306,'pointsAtY','20','80'),(307,'pointsAtZ','0','55')]:
        params = dict(pointsAtX='42',pointsAtY='45',pointsAtZ='0',limitingConeAngle='35')
        params[prop] = '@'
        attrs = ' '.join(f'{k}="{v}"' for k,v in params.items())
        filter_pair(i, f'Spotlight {prop}', f'<feDiffuseLighting><feSpotLight x="24" y="25" z="70" {attrs}/></feDiffuseLighting>', a, b)
    add(116, 'Local shape as filter image', '<defs><circle id="dot" cx="30" cy="30" r="10" fill="red"/><filter id="f">@</filter></defs>'+rect+' filter="url(#f)"/>','<feOffset/>','<feImage href="#dot"/>')
    filter_pair(117, 'Merge source with offset copy', '<feOffset dx="12" result="shift"/>@', '', '<feMerge><feMergeNode in="SourceGraphic"/><feMergeNode in="shift"/></feMerge>')
    noise = '<feTurbulence baseFrequency=".067" @/>'
    filter_pair(125, 'Noise replaces a solid color', '@', '<feOffset/>', noise.replace('@',''))
    for i, attr, a, b in [(207,'numOctaves','1','3'),(335,'seed','1','7'),(347,'stitchTiles','stitch','noStitch')]:
        filter_pair(i, f'Noise {attr}', noise.replace('@', attr+'="@"'), a, b)
    add(133,'Referenced filter definition', '<defs>@</defs>'+rect+' filter="url(#f)"/>','','<filter id="f"><feOffset dx="10"/></filter>')
    add(134,'Apply a defined filter', '<defs><filter id="f"><feOffset dx="10"/></filter></defs>'+rect+' filter="@"/>','none','url(#f)')
    filter_pair(135,'Filter region coordinate system','<feFlood flood-color="green"/>','userSpaceOnUse','objectBoundingBox','filterUnits="@" x="0" y="0" width="1" height="1"')
    filter_pair(312,'Offset coordinate system','<feOffset dx=".25"/>','userSpaceOnUse','objectBoundingBox','primitiveUnits="@"')
    for i in range(166,170):
        prop = 'k'+str(i-165)
        filter_pair(i,'Arithmetic composite '+prop, f'<feComposite in="SourceGraphic" in2="SourceGraphic" operator="arithmetic" {prop}="@"/>','0','.7')
    filter_pair(163,'First input retains color or alpha','<feOffset in="@" dx="2"/>','SourceGraphic','SourceAlpha')
    filter_pair(164,'Second input selects mask','<feOffset dx="30" result="offset"/><feComposite in="SourceGraphic" in2="@" operator="in"/>','SourceGraphic','offset')
    filter_pair(205,'Blend two distinct colors','<feFlood flood-color="blue" result="bg"/><feBlend mode="@" in="SourceGraphic" in2="bg"/>','screen','multiply')
    filter_pair(285,'Erode or dilate','<feMorphology radius="4" operator="@"/>','erode','dilate')
    filter_pair(327,'Resolve an intermediate result','<feFlood flood-color="red" result="@"/><feFlood flood-color="blue"/><feOffset in="pick"/>','pick','other')
    for i,axis in [(415,'x'),(423,'y')]:
        filter_pair(i,axis+' displacement channel',f'<feFlood flood-color="red" result="map"/><feDisplacementMap in="SourceGraphic" in2="map" scale="24" {axis}ChannelSelector="@"/>','R','B')
    for i, key, a,b in [(140,'font-size-adjust','none','.8'),(141,'font-stretch','normal','condensed'),(143,'font-variant','normal','small-caps'),
                       (151,'glyph-orientation-horizontal','0','90'),(152,'glyph-orientation-vertical','0','90'),
                       (177,'lengthAdjust','spacing','spacingAndGlyphs'),(388,'textLength','35','85')]:
        template = text.replace('@',key+'="@"')
        # Choose a family with a condensed face on the reference Mac.
        if i==141: template=template.replace('Arial','Helvetica Neue').replace('21','24')
        if i==177: template=template.replace('<text ','<text textLength="82" ')
        if i==152: template=template.replace('x="8" y="60"', 'x="50" y="5" writing-mode="vertical-rl"')
        add(i,'Text '+key, template, a,b)
    # A two-color raster gives image-rendering real samples to interpolate.
    source = Image.new('RGB',(2,1),'red')
    source.putpixel((1,0),(0,0,255))
    data = io.BytesIO()
    source.save(data,format='PNG')
    uri='data:image/png;base64,'+base64.b64encode(data.getvalue()).decode()
    for i,attr in [(161,'image-rendering="@"'),(162,'style="image-rendering:@"')]:
        add(i,'Magnify two pixels',f'<image width="100" height="50" href="{uri}" {attr}/>','auto','pixelated')
    add(172,'Linear motion at a partial distance',motion,'calcMode="linear" keyTimes="0;1" keyPoints="0;1"','calcMode="linear" keyTimes="0;1" keyPoints="0;.4"')
    add(173,'Sample an asymmetric timing spline',animate.replace(' @',' calcMode="spline" keyTimes="0;1" keySplines="@"'),'0 0 1 1','.8 0 1 .2',.4)
    add(197,'Opaque black mask', '<defs><mask id="m" mask-type="@"><rect width="100" height="100" fill="black"/></mask></defs>'+rect+' mask="url(#m)"/>','alpha','luminance')
    curve='<defs><path id="curve" d="M5 70 Q50 -12 95 70"/></defs>'
    for i,attr,a,b in [(203,'method','align','stretch'),(339,'side','left','right'),(341,'spacing','auto','exact'),(345,'startOffset','0','30')]:
        add(i,'Curved text '+attr,curve+f'<text><textPath href="#curve" {attr}="@">Swift</textPath></text>',a,b)
    add(389,'Place text along a local curve',curve+'<text y="50">@</text>','Swift','<textPath href="#curve">Swift</textPath>')
    add(391,'Named style set selects red or blue',
        '<style title="primary">rect{fill:blue}</style><style title="@">rect{fill:red}</style>'
        '<rect width="100" height="100"/>','primary','other')
    add(204,'Minimum duration at an early end',animate.replace('dur="1s" @','dur="3s" end=".3s" min="@"'),'0s','2s',1)
    add(206,'Motion follows a referenced path',curve+'<circle r="8"><animateMotion dur="1s">@</animateMotion></circle>','','<mpath href="#curve"/>')
    add(289,'Overflow beyond nested viewport','<svg width="32" height="32" overflow="@">'+rect+'/></svg>','visible','hidden')
    for i,key in [(294,'path-length'),(295,'pathLength')]:
        add(i,'Dash calibration with '+key,'<path d="M5 50H95" stroke="red" stroke-width="8" stroke-dasharray="6 4" '+key+'="@"/>','30','90')
    # Omitted vs a private-use language avoids relying on the Mac's languages.
    # The independent model assertion also tests an explicit English match.
    for i,attr,a,b in [(325,'requiredExtensions','',' requiredExtensions="urn:unsupported:extension"'),(375,'systemLanguage','',' systemLanguage="qaa"')]:
        add(i,'Select branch by '+attr,'<switch>'+rect+'@/><circle cx="70" cy="60" r="20"/></switch>',a,b)
    add(326,'Second begin during playback',animate.replace(' @',' begin="0s;.5s" restart="@"'),'always','never',.75)
    for i,attr in [(337,'shape-rendering="@"'),(338,'style="shape-rendering:@"')]:
        add(i,'Curved edge rasterization',f'<circle cx="50" cy="50" r="33" {attr}/>','auto','crispEdges')
    for i,attr in [(386,'text-rendering="@"'),(387,'style="text-rendering:@"')]:
        add(i,'Text rasterization',text.replace('@',attr).replace('21','13.5'),'optimizeSpeed','geometricPrecision')
    add(396,'Rotate around two centers',rect+' transform="rotate(35)" transform-origin="@"/>','0 0','50% 50%')
    add(399,'Bidi override in Latin text',text.replace('@','direction="rtl" unicode-bidi="@"').replace('x="8"', 'x="93"'),'normal','bidi-override')
    for i,attr in [(403,'vector-effect="@"'),(404,'style="vector-effect:@"')]:
        add(i,'Stroke width under scale',f'<path transform="scale(2)" stroke="red" stroke-width="5" d="M5 20H45" {attr}/>','none','non-scaling-stroke')
    return result


def shots():
    root='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
    return [dict(name=f'extra-{index:03d}-{side}',fixture='',t=t,w=100,h=100,
                 svg=document(body,root))
            # Keep established tile positions when appending the style-set probe.
            for index, (_,a,b,t) in sorted(pairs().items(),key=lambda entry:(entry[0]==391,entry[0]))
            for side,body in [('a',a),('b',b)]]
