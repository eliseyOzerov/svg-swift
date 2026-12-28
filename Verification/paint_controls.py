"""Paint-server reftests use hard stops, integer tiles and square markers."""


def paints(add, rect, style):
    full=rect(0,0,100,100)
    blue=rect(0,0,100,100,'blue')
    red=rect(0,0,100,100,'red')
    def split(x):
        return rect(0,0,x,100,'red')+rect(x,0,100-x,100,'blue')

    def horizontal(y):
        return rect(0,0,100,y,'red')+rect(0,y,100,100-y,'blue')

    def stops(offset='.5'):
        return (f'<stop offset="{offset}" stop-color="red"/>'
                f'<stop offset="{offset}" stop-color="blue"/>')

    def paint(tag,attrs='',body=None,target=full):
        return (f'<defs><{tag} id="p" {attrs}>'+(stops() if body is None else body)+
                f'</{tag}></defs>'+target.replace('fill="black"','fill="url(#p)"'))

    linear='linearGradient'
    radial='radialGradient'
    for i,attr,a,b in [(81,'cx','.25','.75'),(83,'cy','.25','.75'),(314,'r','.3','.6')]:
        values=[a,b]
        # Solid samples on either side of the discontinuity are meaningful.
        # The circle and gradient edges have different coverage rules.
        add(i,'Radial gradient '+attr,*(paint(radial,f'r=".4" {attr}="{v}"' if attr!='r' else f'r="{v}"') for v in values))
    for i,key,a,b in [(146,'fr','0','.25'),(148,'fx','.1','.9'),(149,'fy','.1','.9')]:
        add(i,'Move the gradient focus with '+key,*(paint(radial,f'{key}="{v}"') for v in (a,b)))
    add(153,'Rotate the gradient axis',paint(linear),paint(linear,'gradientTransform="rotate(90)"'),split(50),horizontal(50))
    add(154,'Unit square or user coordinates',
        *(paint(linear,f'gradientUnits="{v}" x2="2"') for v in ['objectBoundingBox','userSpaceOnUse']),
        red,split(1))
    add(182,'Resolve a linear paint server',full,paint(linear),full,split(50))
    add(208,'Move a hard stop',paint(linear,body=stops('.25')),paint(linear,body=stops('.75')),split(25),split(75))
    add(316,'Resolve a radial paint server',full,paint(radial))
    add(344,'Pad or reflect a short gradient',
        *(paint(linear,f'x2=".5" spreadMethod="{mode}"') for mode in ('pad','reflect')),
        split(25),split(25)+rect(75,0,25,100,'red'))
    add(348,'A single stop colors the entire shape',paint(linear,body=''),
        paint(linear,body='<stop offset="0" stop-color="red"/>'),'',red)
    for i,key in [(349,'stop-color'),(350,'stop-color'),(351,'stop-opacity'),(352,'stop-opacity')]:
        colors=key=='stop-color'
        add(i,key+' on a single stop',
            *(paint(linear,body='<stop offset="0" '+style(i,key,v)+'/>') for v in (['red','blue'] if colors else ['1','0'])),
            red if colors else full,blue if colors else '')
    for i,key,values in [(413,'x1',(0,.5)),(414,'x2',(1,.5)),(421,'y1',(0,.5)),(422,'y2',(1,.5))]:
        axis=key[0]
        def axis_gradient(value):
            if axis=='x': return paint(linear, f'{key}="{value}"')
            return paint(linear, f'x2="0" {key}="{value}"'+(' y2="1"' if key=='y1' else ''))
        end=75 if key[1]=='1' else 25
        expected=split if axis=='x' else horizontal
        add(i,'Gradient endpoint '+key,*(axis_gradient(v) for v in values),expected(50),expected(end))

    def stripes(w=10,step=20,start=0):
        return ''.join(rect(x,0,w,100) for x in range(start,100,step))
    pattern='pattern'
    attrs='patternUnits="userSpaceOnUse" width="20" height="100"'
    band=rect(0,0,10,100)
    add(296,'Repeat an aligned stripe',full,paint(pattern,attrs,band),full,stripes())
    add(297,'Map pattern content into the bounding box',
        *(paint(pattern,attrs+f' patternContentUnits="{u}"',rect(0,0,.1,1))
          for u in ['userSpaceOnUse','objectBoundingBox']))
    add(298,'Shift a repeated tile by half a period',paint(pattern,attrs,band),
        paint(pattern,attrs+' patternTransform="translate(10 0)"',band),stripes(),stripes(start=10))
    add(299,'Resolve pattern dimensions relative to the object',
        *(paint(pattern,f'width=".2" height="1" patternUnits="{u}"',band) for u in ['objectBoundingBox','userSpaceOnUse']))

    # A red square at each vertex. The invisible path has a specified
    # stroke width so the default marker units remain measurable.
    def markers(prop='marker-mid',value='url(#m)',attr='',i=0,body=None,units='userSpaceOnUse',width=10,height=10):
        if body is None: body=rect(0,0,10,10,'red')
        return (f'<defs><marker id="m" markerUnits="{units}" markerWidth="{width}" markerHeight="{height}" {attr}>'+
                body+'</marker></defs><path d="M10 50H40H70" fill="none" stroke="none" stroke-width="2" '+
                style(i,prop,value)+'/>' )
    start,middle,end=(rect(x,50,10,10,'red') for x in (10,40,70))
    add(184,'Resolve a missing or present marker definition',
        markers().split('</defs>')[1],markers(),'',middle)
    for i,attribute,shape in [(185,'marker',start+middle+end),(186,'marker-end',end),(187,'marker-end',end),
                              (188,'marker-mid',middle),(189,'marker-mid',middle),(190,'marker-start',start),
                              (191,'marker-start',start)]:
        add(i,attribute+' at the expected vertices',markers(attribute,'none',i=i),markers(attribute,i=i),'',shape)
    add(192,'Crop marker height',markers(height=5),markers(),rect(40,50,10,5,'red'),middle)
    add(193,'Scale markers with stroke width',markers(),markers(units='strokeWidth'),middle,rect(40,50,20,20,'red'))
    add(194,'Crop marker width',markers(width=5),markers(),rect(40,50,5,10,'red'),middle)
    add(287,'Rotate a marker about its anchor',markers(),markers(attr='orient="90"'),middle,rect(30,50,10,10,'red'))
    add(320,'Offset the marker horizontally',markers(),markers(attr='refX="5"'),middle,rect(35,50,10,10,'red'))
    add(321,'Offset the marker vertically',markers(),markers(attr='refY="5"'),middle,rect(40,45,10,10,'red'))


def filters(add,rect):
    """Use a nonempty source for both sides, with nonzero primitive values."""
    source=rect(20,30,40,40,'red')
    full=rect(0,0,100,100,'red')
    black=rect(20,30,40,40)
    def filtered(nodes,shape=source,opts=''):
        return ('<defs><filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="100" '+
                opts+'>'+nodes+'</filter></defs>'+shape.replace('<rect ','<rect filter="url(#f)" '))

    def pair(i,label,template,a,b,shape=source):
        add(i,label,*(filtered(template.replace('@',x),shape) for x in (a,b)))
    def direct(i,label,nodes,expected):
        add(i,label,source,filtered(nodes),source,expected)
    direct(101,'Blend with a blue flood',
           '<feFlood flood-color="blue" result="blue"/><feBlend in="SourceGraphic" in2="blue" mode="screen"/>',
           rect(0,0,100,100,'blue')+rect(20,30,40,40,'magenta'))
    direct(102,'Exchange red and green',
           '<feColorMatrix values="0 1 0 0 0  1 0 0 0 0  0 0 1 0 0  0 0 0 1 0"/>',rect(20,30,40,40,'lime'))
    direct(103,'Remove the red channel','<feComponentTransfer><feFuncR type="linear" slope="0"/></feComponentTransfer>',black)
    direct(104,'Intersect with a shifted copy',
           '<feOffset dx="20" result="shift"/><feComposite in="SourceGraphic" in2="shift" operator="in"/>',
           rect(40,30,20,40,'red'))
    direct(105,'Remove color without changing alpha',
           '<feConvolveMatrix order="1" kernelMatrix="0" divisor="1" preserveAlpha="true"/>',black)
    direct(107,'Displace with a constant red map',
           '<feFlood flood-color="red" result="map"/><feDisplacementMap in="SourceGraphic" in2="map" scale="20" xChannelSelector="R" yChannelSelector="G"/>',
           rect(10,40,40,40,'red'))
    direct(109,'Hard shadow at a fixed offset',
           '<feDropShadow dx="20" dy="10" stdDeviation="0"/>',rect(40,40,40,40)+source)
    direct(110,'Flood the entire filter region','<feFlood flood-color="red"/>',full)
    direct(119,'Dilate the source rectangle','<feMorphology operator="dilate" radius="5"/>',rect(15,25,50,50,'red'))
    direct(120,'Move the source without resizing','<feOffset dx="20"/>',rect(40,30,40,40,'red'))
    add(118,'Merge a second input',
        *(filtered('<feOffset dx="20" result="shift"/><feMerge><feMergeNode in="SourceGraphic"/>'+node+'</feMerge>')
          for node in ('','<feMergeNode in="shift"/>')),source,rect(20,30,60,40,'red'))
    tile='<feFlood x="0" y="0" width="10" height="10" flood-color="red"/>'
    add(124,'Repeat a small painted tile',filtered(tile),filtered(tile+'<feTile/>'),rect(0,0,10,10,'red'),full)
    add(136,'Flood with two different colors',filtered('<feFlood flood-color="red"/>'),
        filtered('<feFlood flood-color="blue"/>'),full,rect(0,0,100,100,'blue'))
    add(137,'Switch flood opacity',filtered('<feFlood flood-color="red" flood-opacity="0"/>'),
        filtered('<feFlood flood-color="red" flood-opacity="1"/>'),'',full)
    add(317,'Change the erosion radius',*(filtered(f'<feMorphology radius="{r}"/>') for r in (2,8)),
        rect(22,32,36,36,'red'),rect(28,38,24,24,'red'))
    pair(333,'Change displacement magnitude',
         '<feFlood flood-color="red" result="map"/><feDisplacementMap in="SourceGraphic" in2="map" scale="@" xChannelSelector="R"/>','12','32')
    pair(61,'Change the turbulence frequency','<feTurbulence baseFrequency="@"/>','.04','.18')
    for i,attr,x,y in [(60,'azimuth','0','180'),(97,'elevation','15','75')]:
        pair(i,'Distant light '+attr,'<feDiffuseLighting surfaceScale="8"><feDistantLight '+attr+'="@"/></feDiffuseLighting>',x,y)
    for i,light in [(108,'<feDistantLight azimuth="30" elevation="45"/>'),(121,'<fePointLight x="20" y="60" z="50"/>'),
                    (123,'<feSpotLight x="20" y="60" z="50" pointsAtX="70" pointsAtY="40"/>')]:
        add(i,'Illuminate a solid rectangle',source,filtered('<feDiffuseLighting surfaceScale="6">'+light+'</feDiffuseLighting>'))
    for i,tag,attr,x,y in [(87,'feDiffuseLighting','diffuseConstant','.4','1'),
                          (179,'feDiffuseLighting','lighting-color','red','blue'),
                          (342,'feSpecularLighting','specularConstant','.2','1'),
                          (343,'feSpecularLighting','specularExponent','1','24'),
                          (371,'feDiffuseLighting','surfaceScale','1','12')]:
        pair(i,'Lighting with '+attr,f'<{tag} {attr}="@"><fePointLight x="25" y="25" z="65"/></{tag}>',x,y)
    pair(424,'Point light height','<feDiffuseLighting><fePointLight x="20" y="50" z="@"/></feDiffuseLighting>','15','70')
    kernel='0 0 0 0 1 0 0 0 0'
    for i,k,a,b in [(90,'divisor','1','4'),(170,'kernelMatrix',kernel,'0 1 0 0 0 0 0 0 0'),
                    (310,'preserveAlpha','true','false'),(380,'targetX','0','2'),(381,'targetY','0','2')]:
        selected='1 1 1 1 1 1 1 1 1' if i==310 else kernel
        matrix='' if k=='kernelMatrix' else f'kernelMatrix="{selected}"'
        pair(i,'Convolution with '+k,f'<feConvolveMatrix order="3" {matrix} {k}="@" edgeMode="none"/>',a,b)
    # Each kernel must have exactly order squared entries.
    pair(286,'Convolution neighborhood size','<feConvolveMatrix @ edgeMode="none"/>',
         'order="1" kernelMatrix="1"','order="3" kernelMatrix="1 1 1 1 1 1 1 1 1"')
    # Never infer the presence of positive blur from an empty filter.
    def blur(dev):
        return ('<defs><filter id="f"><feGaussianBlur stdDeviation="'+str(dev)+'"/></filter></defs>'+
                black.replace('<rect ','<rect filter="url(#f)" '))
    add(115,'Unfiltered square or one positive Gaussian blur',black,blur(2))
    add(133,'Resolve a positive blur definition',
        black.replace('<rect ','<rect filter="url(#f)" '),blur(2))
    add(134,'Apply or skip a defined blur',blur(2).replace('url(#f)','none'),blur(2))
    add(346,'Compare two positive deviations',blur(1),blur(2))


def additional_paints(add,rect,style):
    # Secondary checks for the original weak filter pairs. Choose inputs
    # with a known analytic result whenever the operation permits one.
    block=rect(20,30,40,40,'red')
    def f(body,source=block,attrs=''):
        return ('<defs><filter id="f" '+attrs+'>'+body+'</filter></defs>'+
                source.replace('<rect ','<rect filter="url(#f)" '))
    def pair(i,label,body,a,b,source=block,attrs=''):
        add(i,label,*(f(body.replace('@',s),source,attrs) for s in (a,b)))
    for i,attr,kind,a,b in [(6,'amplitude','gamma','.1','.7'),(100,'exponent','gamma','.5','3'),
                            (165,'intercept','linear','0','.6'),(340,'slope','linear','.1','.8'),
                            (378,'tableValues','table','0 0','0 1')]:
        pair(i,attr+' on a midtone',f'<feComponentTransfer><feFuncR type="{kind}" {attr}="@"/></feComponentTransfer>',
             a,b,rect(20,30,40,40,'#a00000'))
    for i,channel,color in [(111,'A',None),(112,'B','yellow'),(113,'G','magenta'),(114,'R','cyan')]:
        white=rect(20,30,40,40,'white')
        add(i,'Remove the '+channel+' component',white,
            f(f'<feComponentTransfer><feFunc{channel} type="linear" slope="0"/></feComponentTransfer>',white),
            white,rect(20,30,40,40,color) if color else '')
    for i in [76,77]:
        add(i,'Blend red and blue in two color spaces',
            *(f'<defs><linearGradient id="p" {style(i,"color-interpolation",space)}>'
              '<stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient></defs>'
              '<rect width="100" height="100" fill="url(#p)"/>' for space in ('sRGB','linearRGB')))
    add(78,'Change color space for a component transfer',
        *(f('<feComponentTransfer><feFuncR type="linear" slope=".5"/></feComponentTransfer>',
            attrs=f'color-interpolation-filters="{space}"') for space in ('sRGB','linearRGB')))
    pair(64,'Add a convolution bias','<feConvolveMatrix order="1" kernelMatrix="1" bias="@" preserveAlpha="true"/>','0','.5')
    pair(96,'Sample over the input boundary',
         '<feConvolveMatrix order="3" kernelMatrix="1 1 1 1 1 1 1 1 1" edgeMode="@"/>','none','duplicate',
         attrs='x="0" y="0" width="1" height="1"')
    for i,tag in [(106,'feDiffuseLighting'),(122,'feSpecularLighting')]:
        add(i,'Illuminate the source from above',block,
            f(f'<{tag} lighting-color="blue" surfaceScale="4"><fePointLight x="35" y="35" z="50"/></{tag}>'))
    for i,key,a,b in [(180,'limitingConeAngle','10','60'),(305,'pointsAtX','20','60'),
                      (306,'pointsAtY','20','60'),(307,'pointsAtZ','0','30')]:
        attrs=dict(pointsAtX='42',pointsAtY='45',pointsAtZ='0',limitingConeAngle='26')
        attrs[key]='@'
        params=' '.join(f'{k}="{v}"' for k,v in attrs.items())
        pair(i,'Spotlight on a red square with '+key,
             f'<feSpecularLighting><feSpotLight x="28" y="42" z="50" {params}/></feSpecularLighting>',a,b)
    add(116,'Resolve the painted input by fragment ID',
        *('<defs>'+rect(x).replace('<rect ','<rect id="s" ')+'</defs>'+f('<feImage href="#s"/>') for x in [30,45]))
    shifted='<feOffset dx="12" result="shift"/>'
    merge='<feMerge><feMergeNode in="SourceGraphic"/><feMergeNode in="shift"/></feMerge>'
    attrs='filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="100"'
    add(117,'Merge offset and original',f(shifted,attrs=attrs),f(shifted+merge,attrs=attrs),
        rect(32,30,40,40,'red'),rect(20,30,52,40,'red'))
    add(125,'Generate a noise texture',block,f('<feTurbulence type="fractalNoise" baseFrequency=".11"/>',attrs=attrs))
    for i,key,a,b in [(207,'numOctaves','1','4'),(335,'seed','5','9'),(347,'stitchTiles','noStitch','stitch')]:
        pair(i,'Fractal noise with '+key,f'<feTurbulence type="fractalNoise" baseFrequency=".073" {key}="@"/>',a,b,attrs=attrs)
    add(135,'Change the size of the flood region',
        *(f('<feFlood/>',attrs=f'filterUnits="{u}" x="0" y="0" width="1" height="1"')
          for u in ['userSpaceOnUse','objectBoundingBox']),rect(0,0,1,1),rect(20,30,40,40))
    add(163,'Use source alpha as black',
        *(f(f'<feOffset in="{v}"/>') for v in ['SourceGraphic','SourceAlpha']),block,rect(20,30,40,40))
    add(164,'Select the intersection input',
        *(f(shifted+f'<feComposite operator="in" in="SourceGraphic" in2="{v}"/>') for v in ['SourceGraphic','shift']),
        block,rect(32,30,28,40,'red'))
    for i,attr in enumerate(['k1','k2','k3','k4'],166):
        pair(i,'Isolate arithmetic coefficient '+attr,
             f'<feComposite in="SourceGraphic" in2="SourceGraphic" operator="arithmetic" {attr}="@"/>','0','1')
    pair(205,'Multiply or screen a blue flood',
         '<feFlood flood-color="blue" result="blue"/><feBlend in="SourceGraphic" in2="blue" mode="@"/>','multiply','screen')
    add(285,'Erode or dilate a square',*(f(f'<feMorphology radius="3" operator="{op}"/>') for op in ('erode','dilate')),
        rect(23,33,34,34,'red'),rect(17,27,46,46,'red'))
    pair(327,'Resolve an intermediate color by name',
         '<feFlood flood-color="blue" result="@"/><feFlood flood-color="yellow"/><feOffset in="chosen"/>','chosen','unused')
    add(312,'Measure an offset in object units or viewport units',
        *(f('<feOffset dx="1"/>',attrs=attrs+f' primitiveUnits="{u}"') for u in ('userSpaceOnUse','objectBoundingBox')),
        rect(21,30,40,40,'red'),rect(60,30,40,40,'red'))
    for i,axis in [(415,'x'),(423,'y')]:
        pair(i,axis+' displacement from red or green',
             f'<feFlood flood-color="lime" result="map"/><feDisplacementMap in="SourceGraphic" in2="map" scale="10" {axis}ChannelSelector="@"/>',
             'R','G')
