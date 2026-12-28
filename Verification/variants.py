"""Fixed follow-up pairs for visual roles that matched simpler inputs.

Every run exercises the same inputs regardless of the current pass count.
Each round adds a new independent condition. Round five retained all three
remaining visual matches in the initial calibration. IDs remain the 425
index IDs. The leading thousands digit only identifies a capture round.
"""
from behavior import ROOT
from controls import Case


def examples():
    result={}
    suites=(combinations,boundaries,inheritance,syntax,overlap)
    for n,suite in enumerate(suites,1):
        def add(i,title,a,b,x=None,y=None,t=.5):
            key=n*1000+i
            if key in result or a==b or (x is None)!=(y is None) or (n>1 and key-1000 not in result):
                raise ValueError(f'Bad variant {n} of {i}')
            variants=(a,b) if x is None else (a,b,x,y)
            result[key]=Case(title,variants,t)
        suite(add)
    return result


def rect(x=10,y=20,w=40,h=40,fill='black'):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{fill}"/>'


def paint(i,key,value):
    css=i in (128,130,132,291,368,412,420)
    return f'style="{key}:{value}"' if css else f'{key}="{value}"'


block=rect()
full=rect(0,0,100,100)
red,blue=[rect(fill=c) for c in ('red','blue')]
plain=block.replace(' fill="black"','')


def combinations(add):
    # Distinguish transform order with unequal scale and translation.
    add(4,'Add a translation after a scale',*(f'<rect width="20" height="20" transform="scale(2)">'
        f'<animateTransform attributeName="transform" type="translate" from="0 0" to="40 20" dur="1s" additive="{v}"/></rect>'
        for v in ['replace','sum']),rect(20,10,20,20),rect(40,20,40,40))
    add(69,'A class selector overrides a presentation attribute',
        *('<style>.a{fill:red}.b{fill:blue}</style>'+block.replace('<rect ',f'<rect class="other {c}" ') for c in ['a','b']),red,blue)
    add(75,'Resolve currentColor through a group',
        *(f'<g color="{c}">'+rect(fill='currentColor')+'</g>' for c in ['red','blue']),red,blue)
    add(89,'A child cannot undo display none',*(f'<g display="{v}">'+plain.replace('<rect ','<rect display="inline" ')+'</g>' for v in ['inline','none']),block,'')
    add(407,'A child can override hidden visibility',
        *('<g visibility="hidden">'+block.replace('<rect ',f'<rect visibility="{v}" ')+'</g>' for v in ['visible','hidden']),block,'')
    for i in [127,128]:
        add(i,'Inherit fill on the first child only',
            *(f'<g {paint(i,"fill",v)}>'+plain+rect(x=55,fill='lime')+'</g>' for v in ['red','blue']),
            red+rect(x=55,fill='lime'),blue+rect(x=55,fill='lime'))
    for i in [129,130]:
        add(i,'A child can override inherited fill opacity',
            *(f'<g {paint(i,"fill-opacity",v)}>'+plain+rect(x=55).replace('<rect ','<rect fill-opacity="1" ')+'</g>' for v in ['0','1']),
            rect(x=55),block+rect(x=55))
    add(284,'Composite overlapping children as a group',
        *(f'<g opacity="{v}">'+block+rect(x=30)+'</g>' for v in ['.5','1']),
        rect(w=60).replace('<rect ','<rect opacity=".5" '),rect(w=60))
    for i in (72,131,132):
        def draw(rule):
            k='clip-rule' if i==72 else 'fill-rule'
            shape='<path d="M5 5H95V95H5Z M20 20H80V80H20Z M35 35H65V65H35Z" '+paint(i,k,rule)+'/>'
            if i==72:
                return '<defs><clipPath id="p">'+shape+'</clipPath></defs>'+full.replace('<rect ','<rect clip-path="url(#p)" ')
            return shape
        add(i,'Paint the island in a nested cutout',draw('nonzero'),draw('evenodd'),rect(5,5,90,90),
            rect(5,5,90,15)+rect(5,80,90,15)+rect(5,20,15,60)+rect(80,20,15,60)+rect(35,35,30,30))
    for i in [290,291]:
        add(i,'Omitted paint operations follow the named one',
            *(f'<rect x="30" y="30" width="40" height="40" stroke="red" stroke-width="20" {paint(i,"paint-order",v)}/>' for v in ['fill','stroke']),
            rect(20,20,60,60,'red')+rect(40,40,20,20),rect(20,20,60,60,'red')+rect(30,30))
    add(318,'Percentage rectangle uses the viewport',
        *(f'<rect x="{v}%" y="20%" width="40%" height="40%"/>' for v in [10,50]),block,rect(x=50))
    add(346,'Equal axis deviations on a wide rectangle',
        *('<defs><filter id="f"><feGaussianBlur stdDeviation="'+s+'"/></filter></defs>'+
          rect(25,30,50,40).replace('<rect ','<rect filter="url(#f)" ') for s in ('1 1','3 3')))
    for i in [367,368]:
        add(i,'Zero stroke width removes the stroke',
            *(f'<path d="M10 50H90" fill="none" stroke="black" {paint(i,"stroke-width",w)}/>' for w in ['0','20']),
            '',rect(10,40,80,20))
    add(369,'Two inline declarations override the presentation attributes',
        *(block.replace('<rect ',f'<rect fill-opacity="0" style="fill-opacity:1;fill:{c}" ') for c in ['red','blue']),red,blue)
    add(395,'Reverse translation and scaling',
        *(f'<rect width="20" height="20" transform="{v}"/>' for v in ['translate(20 10) scale(2)','scale(2) translate(20 10)']),
        rect(20,10,40,40),rect(40,20,40,40))
    for i,key in [(412,'x'),(420,'y')]:
        add(i,'CSS '+key+' wins over the presentation attribute',
            *(block.replace('<rect ',f'<rect style="{key}:{v}px" ') for v in [0,50]),
            *(rect(x=v) if key=='x' else rect(y=v) for v in [0,50]))


def boundaries(add):
    add(4,'Add a numeric animation to the base x position',
        *(block[:-2]+f'><animate attributeName="x" from="0" to="40" additive="{v}" dur="1s"/></rect>' for v in ['replace','sum']),
        rect(x=20),rect(x=30))
    add(69,'A two-class selector has greater specificity',
        *('<style>.a.b{fill:red}.b{fill:blue}</style>'+plain.replace('<rect ',f'<rect class="{c}" ') for c in ['a b','b']),red,blue)
    add(75,'Lowercase currentcolor in a nested color override',
        *(f'<g color="lime"><g color="{c}">'+rect(fill='currentcolor')+'</g></g>' for c in ['red','blue']),red,blue)
    add(89,'Inline display overrides the presentation attribute',
        *(plain.replace('<rect ',f'<rect display="none" style="display:{s}" ') for s in ['inline','none']),block,'')
    for i in [127,128]:
        add(i,'Resolve a fallback paint for an absent server',
            *(plain.replace('<rect ','<rect '+paint(i,'fill','url(#missing) '+c)+' ') for c in ['red','blue']),red,blue)
    for i in [129,130]:
        add(i,'Percentage fill opacity',
            *(block.replace('<rect ','<rect '+paint(i,'fill-opacity',v)+' ') for v in ['50%','100%']),
            block.replace('<rect ','<rect fill-opacity=".5" '),block)
    for i in (72,131,132):
        def draw(rule):
            k='clip-rule' if i==72 else 'fill-rule'
            shape='<path d="M10 20H50V60H10Z M30 20H70V60H30Z" '+paint(i,k,rule)+'/>'
            if i==72:
                return '<defs><clipPath id="p">'+shape+'</clipPath></defs>'+full.replace('<rect ','<rect clip-path="url(#p)" ')
            return shape
        add(i,'Apply the winding rule to partially overlapping subpaths',draw('nonzero'),draw('evenodd'),
            rect(w=60),rect(w=20)+rect(x=50,w=20))
    for i in [290,291]:
        add(i,'Inherit order from the parent group',
            *(f'<g {paint(i,"paint-order",v)}><rect x="30" y="30" width="40" height="40" stroke="red" stroke-width="20"/></g>' for v in ['normal','stroke fill markers']),
            rect(20,20,60,60,'red')+rect(40,40,20,20),rect(20,20,60,60,'red')+rect(30,30))
    add(318,'A missing ry uses the horizontal corner radius',
        *(block.replace('<rect ',f'<rect rx="{v}" ') for v in [0,10]),
        *(block.replace('<rect ',f'<rect rx="{v}" ry="{v}" ') for v in [0,10]))
    add(346,'Compare zero and positive blur on translucent paint',
        *('<defs><filter id="f"><feGaussianBlur stdDeviation="'+s+'"/></filter></defs>'+
          rect(25,30,50,40,'red').replace('<rect ','<rect fill-opacity=".5" filter="url(#f)" ') for s in ('0','3')))
    for i in [367,368]:
        add(i,'Percentage stroke widths use the viewport diagonal',
            *(f'<path d="M10 50H90" fill="none" stroke="black" {paint(i,"stroke-width",w)}/>' for w in ['10%','20%']),
            rect(10,45,80,10),rect(10,40,80,20))
    add(369,'Case-insensitive inline CSS property name',
        *(plain.replace('<rect ',f'<rect style=" FILL : {c} ; stroke: none" ') for c in ['red','blue']),red,blue)
    add(395,'Use a negative scale to reflect about the center',
        *(block.replace('<rect ',f'<rect transform="{v}" ') for v in ['translate(0)','translate(100 0) scale(-1 1)']),
        block,rect(x=50))
    for i,key in [(412,'x'),(420,'y')]:
        add(i,'Percentage '+key+' in a scaled viewBox',
            *(ROOT.replace('100 100','200 200')+f'<rect width="80" height="80" style="{key}:{v}%"/></svg>' for v in [10,50]),
            *(rect(x=v,y=0) if key=='x' else rect(x=0,y=v) for v in [10,50]))


def inheritance(add):
    add(89,'Case-insensitive display keywords',
        *(plain.replace('<rect ',f'<rect display="{s}" ') for s in ['INLINE','NONE']),block,'')
    for i in [127,128]:
        add(i,'Alpha in an eight-digit fill color',
            *(plain.replace('<rect ','<rect '+paint(i,'fill',c)+' ') for c in ['#ff000080','#0000ff80']),
            *(draw.replace('<rect ','<rect fill-opacity=".5" ') for draw in [red,blue]))
    for i in [129,130]:
        add(i,'Explicitly inherit fill opacity',
            *(f'<g fill-opacity="{v}">'+block.replace('<rect ','<rect '+paint(i,'fill-opacity','inherit')+' ')+'</g>' for v in ['.5','1']),
            block.replace('<rect ','<rect fill-opacity=".5" '),block)
    for i in (72,131,132):
        def draw(rule):
            k='clip-rule' if i==72 else 'fill-rule'
            shape='<path d="M5 5H95V95H5Z M20 20H80V80H20Z"/>'
            attr=paint(i,k,rule)
            if i==72:
                return f'<defs><clipPath id="p" {attr}>'+shape+'</clipPath></defs>'+full.replace('<rect ','<rect clip-path="url(#p)" ')
            return f'<g {attr}>'+shape+'</g>'
        add(i,'Inherit a winding rule from the container',draw('nonzero'),draw('evenodd'),
            rect(5,5,90,90),rect(5,5,90,15)+rect(5,80,90,15)+rect(5,20,15,60)+rect(80,20,15,60))
    for i in [290,291]:
        def mark(v):
            return ('<defs><marker id="m" markerUnits="userSpaceOnUse" markerWidth="20" markerHeight="20">'+rect(0,0,20,20,'red')+
                    '</marker></defs><path d="M20 20H80V80H20Z" fill="black" marker-start="url(#m)" '+paint(i,'paint-order',v)+'/>')
        black=rect(20,20,60,60)
        add(i,'Paint a marker before or after the fill',mark('markers fill stroke'),mark('fill markers stroke'),
            black,black+rect(20,20,20,20,'red'))
    add(346,'Compare independent horizontal and vertical deviations',
        *('<defs><filter id="f"><feGaussianBlur stdDeviation="'+s+'"/></filter></defs>'+
          rect(25,30,50,40).replace('<rect ','<rect filter="url(#f)" ') for s in ('1 3','3 1')))
    add(395,'Rotate about a nonzero center',
        *(rect(20,30,20,10).replace('<rect ',f'<rect transform="rotate({v} 50 50)" ') for v in ['90','-90']),
        rect(60,20,10,20),rect(30,60,10,20))


def syntax(add):
    for i in [129,130]:
        add(i,'Calculate a fractional fill opacity',
            *(block.replace('<rect ','<rect '+paint(i,'fill-opacity',v)+' ') for v in ['calc(25% + 25%)','calc(50% + 50%)']),
            block.replace('<rect ','<rect fill-opacity=".5" '),block)
    for i in (72,131,132):
        def draw(rule):
            k='clip-rule' if i==72 else 'fill-rule'
            shape='<path d="M5 5H95V95H5Z M20 20H80V80H20Z" '+paint(i,k,rule)+'/>'
            if i==72:
                return '<defs><clipPath id="p">'+shape+'</clipPath></defs>'+full.replace('<rect ','<rect clip-path="url(#p)" ')
            return shape
        add(i,'Case-insensitive winding keywords',draw('NONZERO'),draw('EVENODD'),
            rect(5,5,90,90),rect(5,5,90,15)+rect(5,80,90,15)+rect(5,20,15,60)+rect(80,20,15,60))
    for i in [290,291]:
        add(i,'Case-insensitive paint order',
            *(f'<rect x="30" y="30" width="40" height="40" stroke="red" stroke-width="20" {paint(i,"paint-order",v)}/>' for v in ['FILL STROKE','STROKE FILL']),
            rect(20,20,60,60,'red')+rect(40,40,20,20),rect(20,20,60,60,'red')+rect(30,30))
    add(395,'Use a matrix with exponential notation',
        *(rect(20,30,20,10).replace('<rect ',f'<rect transform="matrix({v})" ') for v in ['0 1 -1 0 1e2 0','0 -1 1 0 0 1e2']),
        rect(60,20,10,20),rect(30,60,10,20))


def overlap(add):
    for i in [290,291]:
        def mark(v):
            return ('<defs><marker id="m" markerUnits="userSpaceOnUse" markerWidth="20" markerHeight="20" refX="10" refY="10">'+rect(0,0,20,20,'red')+
                    '</marker></defs><path d="M20 20H80V80H20Z" fill="black" stroke="blue" stroke-width="20" marker-start="url(#m)" '+paint(i,'paint-order',v)+'/>')
        blue=rect(10,10,80,80,'blue')
        add(i,'Reorder three overlapping paints',mark('stroke markers fill'),mark('markers fill stroke'),
            blue+rect(10,10,20,20,'red')+rect(20,20,60,60),blue+rect(30,30))
    add(395,'Skew a rectangle in opposite directions',
        *(rect(40,10,20,20).replace('<rect ',f'<rect transform="skewX({v})" ') for v in ['45','-45']),
        '<path d="M50 10H70L90 30H70Z"/>','<path d="M30 10H50L30 30H10Z"/>')
