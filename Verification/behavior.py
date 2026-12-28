"""Non-pixel expectations. Inputs are local, inert outside the isolated test."""


# role, two valid contrasting values (ID references are supplied below)
AX = {
    'activedescendant': ('listbox','first','second'), 'atomic': ('status','false','true'),
    'autocomplete': ('textbox','none','both'), 'busy': ('group','false','true'),
    'checked': ('checkbox','false','true'), 'colcount': ('grid','2','5'),
    'colindex': ('gridcell','1','2'), 'colspan': ('gridcell','1','2'),
    'controls': ('button','first','second'), 'current': ('link','false','page'),
    'describedby': ('button','first','second'), 'details': ('button','first','second'),
    'disabled': ('button','false','true'), 'dropeffect': ('group','none','copy'),
    'errormessage': ('textbox','first','second'), 'expanded': ('button','false','true'),
    'flowto': ('button','first','second'), 'grabbed': ('group','false','true'),
    'haspopup': ('button','false','menu'), 'hidden': ('button','false','true'),
    'invalid': ('textbox','false','true'), 'keyshortcuts': ('button','Alt+A','Alt+B'),
    'label': ('button','First','Second'), 'labelledby': ('button','first','second'),
    'level': ('heading','1','3'), 'live': ('status','polite','assertive'),
    'modal': ('dialog','false','true'), 'multiline': ('textbox','false','true'),
    'multiselectable': ('listbox','false','true'), 'orientation': ('slider','vertical','horizontal'),
    'owns': ('group','first','second'), 'placeholder': ('textbox','Name','Surname'),
    'posinset': ('listitem','1','2'), 'pressed': ('button','false','true'),
    'readonly': ('textbox','false','true'), 'relevant': ('status','additions','removals'),
    'required': ('textbox','false','true'), 'roledescription': ('button','Play','Stop'),
    'rowcount': ('grid','2','5'), 'rowindex': ('gridcell','1','2'),
    'rowspan': ('gridcell','1','2'), 'selected': ('option','false','true'),
    'setsize': ('listitem','2','5'), 'sort': ('columnheader','ascending','descending'),
    'valuemax': ('slider','100','150'), 'valuemin': ('slider','0','10'),
    'valuenow': ('slider','20','60'), 'valuetext': ('slider','Low','High'),
}
LINK = {92:('download','one.txt','two.txt'),157:('href','#one','#two'),
        158:('hreflang','en','fr'),300:('ping','/one','/two'),
        319:('referrerpolicy','no-referrer','origin'),322:('rel','noopener','noreferrer'),
        379:('target','_self','_blank'),416:('xlink:href','#one','#two'),417:('xlink:title','One','Two')}
POLICY = {
    92: ('Download filename',['one.txt','two.txt']),
    158: ('Link language property',['en','fr']),
    300: ('Ping destination',['/one','/two']),
    319: ('Referrer scope',['no referrer','origin']),
    322: ('Referrer scope',['full referrer','no referrer']),
    379: ('Navigation target',['same context','new context']),
    417: ('Accessible link name',['One','Two'])
}

ROOT = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 100 100">'


def document(body,root=ROOT):
    """Keep attributes on fixtures that supply their own outermost viewport."""
    return body if body.startswith('<svg xmlns=') else root+body+'</svg>'


TARGET = '<rect id="target" x="20" y="20" width="60" height="60" fill="#ff0000" '
CHANGE = "document.getElementById('target').setAttribute('fill','#00ff00')"
WINDOW_EVENTS = {
    'afterprint','beforeprint','hashchange','message','offline','online','pagehide',
    'pageshow','popstate','resize','storage','unload'
}
TIMES = {
    'begin': (.5, 1.5, 20, 30),
    'repeat': (1.75, 2.25, 35, 25),
    'end': (2.5, 3.5, 30, 20),
}
DRAG = {'drag','dragstart','dragend','dragenter','dragleave','dragover','drop'}


def accessibility_case(name,value):
    """Keep row, option and list-item targets in the appropriate structure."""
    role=AX[name[5:]][0] if name!='role' else ''
    attrs=f'{name}="{value}" '
    if role: attrs+=f'role="{role}" '
    if name not in ('aria-label','aria-labelledby','aria-placeholder'): attrs+='aria-label="Target" '
    if name=='aria-errormessage': attrs+='aria-invalid="true" '
    if name=='aria-activedescendant':
        return ('<g id="target" tabindex="0" '+attrs+'>'
                '<text role="option" id="first" y="25">First</text>'
                '<text role="option" id="second" y="75">Second</text></g>')
    target=TARGET+attrs+'/>'
    if role in ('gridcell','columnheader'):
        return '<g role="grid" aria-rowcount="10" aria-colcount="10"><g role="row">'+target+'</g></g>'
    if role=='grid':
        return '<g id="target" '+attrs+'><g role="row"><text role="gridcell" y="25">Item</text></g></g>'
    if role in ('listitem','option'):
        return '<g role="'+('list' if role=='listitem' else 'listbox')+'">'+target+'</g>'
    if value in ('first','second'):
        target+='<text id="first" y="10">First</text><text id="second" y="95">Second</text>'
    return target


def make_probes(rows):
    probes = []
    def add(i, kind, expected, a, b):
        if a == b:
            raise ValueError(f'Identical behavior fixtures {i}')
        probes.append(dict(id=i, kind=kind, expected=expected, name=rows[i]['name'],
                           a=ROOT+a+'</svg>', b=ROOT+b+'</svg>'))

    for i, row in rows.items():
        name = row['name']
        if name.startswith('aria-') or name == 'role':
            a, b = AX[name[5:]][1:] if name != 'role' else ('button','checkbox')
            add(i,'accessibility',f'Accessible target · {name} {a} → {b}',
                *(accessibility_case(name,x) for x in (a,b)))
            probes[-1]['values']=[a,b]
        elif name.startswith('on'):
            if not name.isascii() or not name.isalpha(): raise ValueError(name)
            event = name[2:]
            attr = f'{name}="{CHANGE}"'
            if event in WINDOW_EVENTS or event=='load':
                # Window callbacks belong on the outermost SVG element. An
                # identical rect is the visual witness for both variants.
                body = TARGET + '/></svg>'
                probes.append(dict(id=i,kind='event',name=name,scope='mount' if event=='load' else 'window',
                    expected=('Document ' if event=='load' else 'Window ')+event+' · red → green',
                    a=ROOT+body,b=ROOT[:-1]+' '+attr+'>'+body))
                continue
            if event in TIMES:
                # The moving left edge witnesses the sampled animation time.
                # The center remains inside throughout, independent of color.
                template = TARGET+('><animate attributeName="x" from="20" to="40" begin="1s" '
                                   'dur="1s" repeatCount="2" fill="remove" {}/></rect>')
                add(i,'event','Animation '+event+' · red → green',template.format(''),template.format(attr))
                before,after,x1,x2=TIMES[event]
                probes[-1].update(scope='timeline',times=[before,after],edges=[x1,x2])
                continue
            if event in DRAG:
                template=TARGET+'style="-webkit-user-drag:element" draggable="true" {}/>'
                add(i,'event','Drag gesture · '+event+' · red → green',template.format(''),template.format(attr))
                probes[-1]['scope']='drag'
                continue
            template = TARGET+'tabindex="0" {}/>'
            add(i,'event','Dispatch '+event+' · red → green',template.format(''),template.format(attr))
        elif i==1:
            shape=TARGET+'/>'
            add(i,'link','Same shape without and with a link · none → #one',
                shape+'<g id="one"/>','<a href="#one">'+shape+'</a><g id="one"/>')
        elif i in LINK:
            key,a,b = LINK[i]
            common = '' if key.endswith('href') else 'href="#one" '
            add(i,'link',f'Activate link with {key} {a} → {b}',
                *(f'<a {common}{key}="{x}">'+TARGET+'/></a><g id="one"/><g id="two"/>' for x in (a,b)))
            if i in POLICY: probes[-1].update(policy=POLICY[i][0],values=POLICY[i][1])
        elif i in (302,303):
            fmt = 'pointer-events="{}"' if i==302 else 'style="pointer-events:{}"'
            back = '<a href="#back"><rect width="100" height="100" fill="blue"/></a>'
            add(i,'hit','Center click · back → front',
                *(back+'<a href="#front">'+TARGET+fmt.format(x)+'/></a>' for x in ('none','all')))
        elif i in (59,377):
            first,second = ('tabindex="0"','tabindex="0" autofocus="autofocus"') if i==59 else ('tabindex="-1"','tabindex="0"')
            add(i,'focus','Initial focus' if i==59 else 'Tab reaches target',TARGET+first+'/>',TARGET+second+'/>')
        elif i==334:
            add(i,'script','Inline script · red → green',TARGET+'/>',TARGET+'/><script>'+CHANGE+'</script>')
        elif i==405:
            add(i,'view','Click a fragment to select the left or right view',
                *(f'<view id="detail" viewBox="{x} 30 40 40"/><a href="#detail">'
                  '<rect width="60" height="100" fill="red"/>'
                  '<rect x="60" width="40" height="100" fill="lime"/></a>' for x in (0,60)))
        elif i==80:
            add(i,'cursor','Cursor over painted target · default → pointer',TARGET+'cursor="default"/>',TARGET+'cursor="pointer"/>')
    return probes


def semantic_probes(rows, visuals):
    # These probes are deliberately narrower than rendering. Record the typed
    # value separately even when the browser has no observable pixel delta.
    cases = {
        79: ('Script CORS mode','<script href="#local" crossorigin="@"/>','anonymous','use-credentials'),
        288: ('Motion origin','<circle r="3"><animateMotion path="M0 0H20" dur="1s" origin="@"/></circle>','default','parent'),
        301: ('Timeline playback order','<svg playbackorder="@"><rect width="10" height="10"/></svg>','all','forwardOnly'),
        390: ('Timeline start','<svg timelinebegin="@"><rect width="10" height="10"/></svg>','onStart','onLoad'),
    }
    for i,(a,b) in {140:('none','.8'),
                    151:('0','90'),152:('0','90'),171:('1','5'),203:('align','stretch'),294:('30','90'),
                    339:('left','right'),341:('auto','exact'),375:('branch','fallback')}.items():
        if i==375:
            template = '<switch><rect id="branch" systemLanguage="@" width="10" height="10"/><circle id="fallback" r="15"/></switch>'
            cases[i]=('English branch selection',template,'en','es')
        else:
            title,left,right,_ = visuals[i]
            cases[i]=(title,None,a,b)
    for i,(label,template,a,b) in cases.items():
        def body(value,side):
            return template.replace('@',value) if template else visuals[i][side]
        yield dict(id=i,kind='model' if i==375 else 'semantic',name=rows[i]['name'],expected=label,
                   values=[a,b] if i!=375 else ['branch','fallback'],
                   a=ROOT+body(a,1)+'</svg>',b=ROOT+body(b,2)+'</svg>')
