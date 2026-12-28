"""One strict assertion per SVG index role, plus independent coverage controls."""
from collections import Counter
import csv
import json
import unittest
import numpy as np


DELIVERY = {
    'onclick': {'button press','mouse down/up'}, 'ondblclick': {'double click'},
    'onmousedown': {'leftMouseDown'}, 'onmouseup': {'leftMouseUp'}, 'onmousemove': {'mouseMoved'},
    'onmouseenter': {'mouseEntered'}, 'onmouseleave': {'mouseExited'},
    'onmouseover': {'mouseEntered'}, 'onmouseout': {'mouseExited'},
    'onkeydown': {'keyDown'}, 'onkeyup': {'keyUp'}, 'onkeypress': {'keyDown'},
    'onfocus': {'focus'}, 'onwheel': {'scroll wheel'}, 'onresize': {'resize'},
    'onbegin': {'animation clock'}, 'onrepeat': {'animation clock'}, 'onend': {'animation clock'},
    'ondragenter': {'drag entered'}, 'ondragleave': {'drag exited'},
    'ondragover': {'drag updated'}, 'ondrop': {'drop'},
    'onload': {'document mounted'}, '<script>': {'document mounted'}
}


def need(condition, reason):
    if not condition:
        raise ValueError(reason)


def swiftui_controls(observed):
    """Require the pure SwiftUI controls alongside the AppKit bridge."""
    need([o['accessible'] for o in observed['axControls']]==
         [['AXButton First'],['AXButton Second'],['AXCheckBox Target'],[]],
         'SwiftUI accessibility controls failed')
    need([o['focus'] for o in observed['focusControls']]==[False,True],
         'SwiftUI initial focus controls failed')
    need([o['delivery'] for o in observed['dropControls']]==['drop','no drop target'],
         'SwiftUI drop controls failed')
    taps=observed['tapControl']
    need([o['delivery'] for o in taps]==['mouse down/up','double click']
         and all(o['taps'] in (0,1) for o in taps),'Unexpected tap control result')
    pointer=observed['hoverControls']
    need([o['delivery'] for o in pointer]==['mouseEntered','mouseExited','mouseMoved']
         and all(o['tracking'] for o in pointer),'SwiftUI hover tracking failed')
    enter,leave,move=(o['hover'] for o in pointer)
    entered='enter' in enter
    exited=[x for x in leave if x!='move']==['enter','leave']
    return dict(onclick=taps[0]['taps']==1,ondblclick=taps[1]['taps']==1,
                onmouseenter=entered,onmouseover=entered,onmouseleave=exited,
                onmouseout=exited,onmousemove='move' in move)


def compare_effects(reference, native):
    """Compare signed B minus A in premultiplied RGBA. No pixel tolerance."""
    need(len(reference)==len(native)==2, 'Expected exactly two variants')
    shape=reference[0].shape
    need(len(shape)==3 and shape[2]==4 and all(image.shape==shape for pair in (reference,native)
                                              for image in pair), 'Effect geometry mismatch')
    ref,swift=(b.astype(np.int16)-a.astype(np.int16) for a,b in (reference,native))
    expected=np.any(ref!=0,axis=2)
    observed=np.any(swift!=0,axis=2)
    changed=np.any(ref!=swift,axis=2)
    shared=expected & observed
    counts=dict(browserOnly=int(np.count_nonzero(expected & ~observed)),
                swiftOnly=int(np.count_nonzero(observed & ~expected)),
                matching=int(np.count_nonzero(shared & ~changed)),
                differing=int(np.count_nonzero(shared & changed)))
    return counts


def interiors(reference, native, scale):
    """Count changed centers whose entire one-point neighborhood is flat in A and B.

    Choose locations from the two reference images alone. At a selected
    coordinate compare both absolute colors exactly, including alpha.
    """
    need(scale in (1,2), 'Unexpected sample scale')
    shape=reference[0].shape
    need(len(reference)==len(native)==2 and len(shape)==3 and shape[2]==4 and
         min(shape[:2])>2*scale and all(x.shape==shape for x in (*reference,*native)),
         'Interior geometry mismatch')
    s=scale
    # Pack the four byte channels so neighborhood comparisons need one
    # integer operation per pixel. The verifier decodes into signed int16.
    a,b,x,y=(im.astype(np.uint8,order='C').view(np.uint32)[:,:,0] for im in (*reference,*native))
    inside=(a!=b)[s:-s,s:-s]
    for arr in (a,b):
        # A flat square has no internal horizontal or vertical transition.
        horizontal=arr[:,1:]!=arr[:,:-1]
        vertical=arr[1:]!=arr[:-1]
        h,w=arr.shape
        for i in range(2*s+1):
            for j in range(2*s):
                inside &= ~horizontal[i:i+h-2*s,j:j+w-2*s]
                inside &= ~vertical[j:j+h-2*s,i:i+w-2*s]
    mismatch=((a!=x)|(b!=y))[s:-s,s:-s]&inside
    return dict(sampled=int(inside.sum()),different=int(mismatch.sum()))


def classify_effect(data):
    if not all(data['contrast']):
        return 'No browser contrast'
    if not any(data['nativeContrast']):
        return 'No SwiftSVG change'
    if not all(data['nativeContrast']):
        return 'One scale only'
    if all(r['matching']==0 and r['differing']==0 for r in data['effects']):
        return 'Disjoint changes'
    if all(r['browserOnly']==r['swiftOnly']==r['differing']==0 for r in data['effects']):
        return 'Identical change'
    return 'Different change'


def control_result(d):
    """Keep the original pixel gate independent of within-renderer agreement."""
    need(len(d['contrast'])==len(d['nativeContrast'])==2 and len(d['changed'])==4,
         'Incomplete control scales')
    expected,actual=d['browserReference'],d['nativeReference']
    need(len(expected)==len(actual) and len(actual) in (0,4),'Incomplete reference drawing')
    if any(expected): return 'Invalid reference'
    if not all(d['contrast']): return 'No browser contrast'
    if not any(d['nativeContrast']): return 'No SwiftSVG change'
    if not any(d['changed']) and not any(actual): return 'Exact'
    if actual and not any(actual): return 'Equivalent in both renderers'
    return 'Different'


def group(status, effect):
    if status=='PASS': return 'pass'
    if status=='PIXEL DIFFERENCE':
        return 'silent' if effect=='No SwiftSVG change' else 'delta'
    if status in ('UNSUPPORTED','NO SIGNAL','MODEL ONLY','MISSING TEST','NO TAP CONTROL','NO HOVER CONTROL'):
        return 'gap'
    return 'fail'


# Native properties are read from the accessibility API after mounting.
# The browser half is checked against the same semantic expectation. A change
# somewhere else in the AX tree cannot satisfy a property assertion.
AX_ROLES = {
    'button':'AXButton', 'checkbox':'AXCheckBox', 'textbox':'AXTextField',
    'dialog':'AXGroup', 'heading':'AXHeading', 'option':'AXRow', 'slider':'AXSlider',
    'listbox':'AXList', 'group':'AXGroup', 'status':'AXGroup', 'grid':'AXTable',
    'gridcell':'AXCell', 'columnheader':'AXCell', 'link':'AXLink', 'listitem':'AXRow'
}


def browser_ax_value(nodes, role, name):
    targets=[n for n in nodes if n[0]==role]
    if name=='aria-hidden':
        return 'false' if any(n[1]=='Target' for n in targets) else 'true'
    if len(targets)!=1: return None
    kind,label,description,value,props=targets[0]
    if name=='role': return kind if label=='Target' else None
    if name in ('aria-label','aria-labelledby','aria-placeholder'): return label
    if label!='Target': return None
    if name=='aria-describedby': return description
    if name=='aria-valuenow': return str(value)
    key=name.removeprefix('aria-')
    attrs={k.lower():(v,related) for k,v,related in props}
    if key not in attrs:
        return {'disabled':'false','busy':'false','haspopup':'false','autocomplete':'none'}.get(key)
    val,related=attrs[key]
    if key in ('activedescendant','controls','details','errormessage','flowto','owns'):
        # Require the browser to actually resolve the reference to a node.
        if not related or any(not node[0] for node in related): return None
        ids=' '.join(node[0] for node in related)
        return ids if val in (ids,'',None) else None
    if key=='busy' and val in (0,1): return str(bool(val)).lower()
    return str(val).lower() if isinstance(val,bool) else str(val)


def matrix(rows, behavior, extras):
    routed = set()
    for i, row in rows.items():
        if row['proof'] == 'UNIT':
            route = 'metadata'
        elif i in behavior and behavior[i]['kind'] not in ('semantic','model'):
            route = behavior[i]['kind']
        elif row['visual'] != 'No signal':
            route = 'frozen'
        elif i in extras and all(extras[i]['contrast']):
            route = 'supplemental'
        elif i in behavior:
            route = 'semantic'
        else:
            raise ValueError(f'No discriminating test for {i} {row["name"]}')
        routed.add(i)
        yield i, route
    need(routed == set(range(1,426)), 'Missing index roles')


class Check(unittest.TestCase):
    def __init__(self, row, route, evidence, probe=None, browser=None, native=None, control=None, variants=None):
        super().__init__('runTest')
        self.row, self.route, self.evidence = row,route,evidence
        self.probe, self.browser, self.native = probe,browser,native
        self.control = control
        self.variants = variants or {}
        self.selected = route
        self.category = 'PASS'
        self.note = ''

    def id(self):
        return f"svg.{int(self.row['id']):03d}.{self.row['name']}"

    def __str__(self):
        return self.id()

    def require(self, value, category, detail):
        if not value:
            self.category = category
            self.fail(detail)

    def link_effects(self):
        """Check the activated host UI as well as the original fragment controls."""
        name=self.probe['name']
        source='https://svg.invalid/test.svg'
        destination='https://svg.invalid/path'
        browser=[side.get('policy') for side in self.browser]
        self.require(all(side.get('host') and side.get('outsideHost') for side in self.native),
                     'UNSUPPORTED','Requires both an activated and an outside host observation')
        self.require(browser==self.probe['values'] and len(set(browser))==2, 'NO SIGNAL',
                     'Missing contrast in offline browser policy')
        actual=[]
        for side in self.native:
            host,edge=side['host'],side['outsideHost']
            untouched=dict(delivery='mouse down/up',target='host',opened=[],requests=[],
                           tabs=[source],selected=0,exports=0)
            self.require(edge==untouched, 'WRONG RESPONSE','Outside tap affected the host')
            self.require(host.get('delivery')=='mouse down/up' and host.get('target')=='descendant',
                         'NO HIT','No policy activation on a mounted control')
            self.require(host.get('requests')==[destination] and host.get('opened')==[],
                         'WRONG RESPONSE','Missing, duplicated or misdirected host action')
            tabs=(host.get('tabs'),host.get('selected'))
            if name=='download':
                self.require(tabs==([source],0) and host.get('exports')==1 and not host.get('language'),
                             'WRONG RESPONSE','Expected one export and no navigation')
                actual.append(host.get('filename'))
            else:
                self.require(host.get('exports')==0 and host.get('filename') is None,
                             'WRONG RESPONSE','Unexpected export')
                if name=='target':
                    actual.append('same context' if tabs==([destination],0) else
                                  'new context' if tabs==([source,destination],1) else None)
                elif name=='hreflang':
                    language=host.get('language')
                    self.require(tabs==([destination],0) and language and side.get('axValue')==language
                                 and side.get('axDetail')=='Destination language = '+language
                                 and side.get('accessible')==['AXLink #one'],
                                 'WRONG RESPONSE','Need the same language on the link and in the host action')
                    actual.append(language)
        self.note+=' · native host '+str(actual)
        self.require(actual==browser, 'WRONG RESPONSE', self.note)

    def runTest(self):
        route = self.route
        if route == 'metadata':
            self.note = self.row['tests']
            self.require(bool(self.note) and set(self.note.split()) <= self.evidence,
                         'MISSING TEST', 'Named metadata assertion did not pass')
            return
        if route in ('frozen','supplemental'):
            if self.probe and self.probe['name']=='systemLanguage':
                self.note='Explicit English language preference must select branch, then fallback'
                self.require([x['model'] for x in self.native]==self.probe['values'],
                             'WRONG RESPONSE',self.note)
            for name,d in [(route,self.evidence),('control',self.control),*self.variants.items()]:
                if d is None: continue
                self.selected = name
                changed = d['changed']
                self.note = f"{name} · 1× {sum(changed[:2])} · 2× {sum(changed[2:])} differing pixels · peak {d['peak']}/255"
                self.require(all(d['contrast']), 'NO SIGNAL', 'Browser A/B is indistinguishable')
                self.require(not any(changed), 'PIXEL DIFFERENCE', self.note)
                if name!=route:
                    self.require(control_result(d)=='Exact','CONTROL FAILURE',d['description'])
            self.selected=route
            self.note='Exact at 1× and 2×'
            return
        a,b = self.native
        expected = self.probe['expected']
        if route == 'semantic':
            values = [a['model'],b['model']]
            self.note = expected+' · '+' → '.join(values)
            raw = [a['raw'],b['raw']]
            if all(raw):
                self.note = expected+' · raw attribute only · '+' → '.join(raw)
            self.require(values == self.probe['values'], 'UNSUPPORTED', self.note)
            self.require(False,'MODEL ONLY',self.note+' · no direct browser contrast for this attribute')
            return
        browser = self.browser
        self.note = expected
        if route in ('hit','link'):
            urls = [x['activation'] for x in self.native]
            self.note += ' · activated '+str(urls)
            targets = [x['center'] for x in browser]
            outside = [['#back'],['#back']] if route=='hit' else [[],[]]
            self.require([x['outside'] for x in browser]==outside,'NO SIGNAL','Wrong browser edge target')
            expected_targets=([['#back'],['#front']] if route=='hit' else
                              [[],['#one']] if self.probe['name']=='<a>' else
                              [['#one'],['#two']] if self.probe['name'] in ('href','xlink:href') else
                              [['#one'],['#one']])
            self.require(targets==expected_targets,'NO SIGNAL','Browser activation control failed')
            self.require(all(x['delivery'] in ('mouse down/up','button press') for x in self.native),
                         'NO HIT', self.note)
            self.require(all(actual or not want for actual,want in zip(urls,targets)), 'NO ACTIVATION', self.note)
            self.require([['#'+fragment for fragment in side] for side in urls]==targets,
                         'WRONG RESPONSE','Center activated the wrong link')
            self.require([['#'+fragment for fragment in x['outside']] for x in self.native]==outside,
                         'WRONG RESPONSE','Outside click activated the wrong link')
            # A matching URL cannot certify e.g. referrer policy or download.
            if self.probe['name'] in ('download','target','hreflang'):
                self.link_effects()
            elif self.probe['name']=='xlink:title':
                labels=[side.get('axValue') for side in self.native]
                self.note+=' · link names '+str(labels)
                self.require([x.get('policy') for x in browser]==self.probe['values'],'NO SIGNAL',self.note)
                self.require(labels==self.probe['values'] and
                             all('AXLink '+value in side['accessible']
                                 for value,side in zip(labels,self.native)), 'WRONG RESPONSE', self.note)
            else:
                self.require(route=='hit' or self.probe['name'] in ('<a>','href','xlink:href'),
                             'UNSUPPORTED', 'Missing link policy observation')
        elif route == 'view':
            self.note += ' · activated '+str([x['activation'] for x in self.native])
            self.require(all(x['fragment']=='#detail' and x['before']=='rgb(255, 0, 0)' for x in browser) and
                         [x['color'] for x in browser]==['rgb(255, 0, 0)','rgb(0, 255, 0)'],
                         'NO SIGNAL','Browser fragment did not select the expected region')
            self.require(all(x['before']=='red' and x['delivery'] in ('mouse down/up','button press')
                             for x in self.native),'INVALID BASELINE',self.note)
            self.require([a['color'],b['color']]==['red','lime'],
                         'NO ACTIVATION' if not any(x['activation'] for x in self.native) else 'NO RESPONSE',self.note)
        elif route in ('event','script'):
            self.note += ' · '+b['delivery']+' · B '+b['before']+' → '+b['color']
            if self.probe.get('gestureCalibration') is False:
                hover=self.probe['name'] not in ('onclick','ondblclick')
                self.note += ' · SwiftUI '+('hover' if hover else 'tap')+' control did not respond'
                self.require(False,'NO HOVER CONTROL' if hover else 'NO TAP CONTROL',self.note)
            for entry in self.native:
                delivery = entry['delivery']
                self.require(delivery!='no keyboard target','NO KEYBOARD TARGET',self.note)
                self.require(delivery!='no focus target','NO FOCUS',self.note)
                self.require(delivery!='no drop target','NO DROP TARGET',self.note)
                self.require(delivery!='drop rejected','DROP REJECTED',self.note)
                self.require(delivery!='no hit','NO HIT',self.note)
                self.require(delivery in DELIVERY.get(self.probe['name'],()),'UNSUPPORTED', self.note)
            self.require(browser==['rgb(255, 0, 0)','rgb(0, 255, 0)'],'NO SIGNAL','No browser handler effect')
            if self.probe.get('scope')=='timeline':
                self.require(all(x['edges']==self.probe['edges'] for x in self.native),
                             'WRONG TIMELINE','Animation was not in the expected position')
            self.require(a['before']=='red' and (b['delivery']=='document mounted' or b['before']=='red'),
                         'INVALID BASELINE',self.note)
            self.require([a['color'],b['color']]==['red','lime'],'NO RESPONSE',self.note)
        elif route == 'focus':
            self.note += ' · '+str([a['focus'],b['focus']])
            self.require(browser == ['', 'target'], 'NO SIGNAL','Browser focus control failed')
            self.require(not a['focus'] and b['focus'],'NO FOCUS',self.note)
        elif route == 'accessibility':
            self.note += ' · '+str([a['accessible'],b['accessible']])
            self.require(bool(a['accessible'] or b['accessible']),'NO ACCESSIBLE TARGET',self.note)
            self.require(browser[0]!=browser[1],'NO SIGNAL','No browser accessibility contrast')
            from behavior import AX
            name=self.probe['name']
            values=self.probe['values']
            roles=values if name=='role' else [AX[name[5:]][0]]*2
            want=['First','Second'] if name in ('aria-labelledby','aria-describedby') else values
            browser_values=[browser_ax_value(v,r,name) for v,r in zip(browser,roles)]
            self.require(browser_values==want,'NO SIGNAL',self.note+' · browser '+str(browser_values))
            if name=='aria-hidden':
                self.require(a['accessible']==['AXButton Target'] and not b['accessible'],'WRONG RESPONSE',self.note)
                return
            if name=='role':
                self.require(a['accessible']==['AXButton Target'] and b['accessible']==['AXCheckBox Target'],
                             'WRONG RESPONSE',self.note)
                return
            if name=='aria-autocomplete':
                self.require([x.get('axDetail') for x in self.native] ==
                             ['Autocomplete = Off', 'Autocomplete = Inline and list'], 'UNSUPPORTED',
                             'Requires two distinct autocomplete descriptions on native controls')
            if name=='aria-readonly':
                self.require([x.get('delivery') for x in self.native] ==
                             ['AXValue write read back','AXValue write refused'],'UNSUPPORTED',
                             'Requires an editable AXValue and a rejected write on the read-only field')
            actual=[x.get('axValue') for x in self.native]
            self.note+=' · native '+str(actual)
            self.require(all(x is not None for x in actual),'UNSUPPORTED','Requires property-specific AX observation')
            self.require(actual==want,'WRONG RESPONSE',self.note)
            for role,value,side in zip(roles,want,self.native):
                native_role=AX_ROLES.get(role)
                if name=='aria-multiline' and value=='true': native_role='AXTextArea'
                label=value if name in ('aria-label','aria-labelledby','aria-placeholder') else 'Target'
                self.require(native_role and native_role+' '+label in side['accessible'],'WRONG RESPONSE',self.note)
        elif route == 'cursor':
            self.require(browser == ['default','pointer'],'NO SIGNAL','Browser cursor control failed')
            self.require('cursor' in a and 'cursor' in b, 'UNSUPPORTED','No offscreen cursor observation')
            self.require(all(x.get('cursorOutside') is False and
                             x.get('delivery')=='AppKit cursor rectangle registered' for x in self.native),
                         'WRONG RESPONSE','Cursor registration missed its bounds')
            self.require([a['cursor'],b['cursor']]==browser,'WRONG RESPONSE','Wrong registered cursor')
        else:
            raise ValueError('Missing assertion for '+route)


def evaluate(out, rows, units, frozen, extras, probes, browser, native, controls, variants=None):
    checks = {}
    suite = unittest.TestSuite()
    additional={}
    rounds={}
    for key,record in sorted((variants or {}).items()):
        n,i=divmod(key,1000)
        name=f'variant{n}'
        need(n>=1 and i in controls and (n==1 or key-1000 in variants),'Orphaned additional pair')
        additional.setdefault(i,{})[name]=record
        stat=rounds.setdefault(name,dict(cases=0,different=0,first_failure=0))
        stat['cases']+=1
        stat['different']+=int(control_result(record)!='Exact')
    for i,route in matrix(rows,probes,extras):
        evidence = units if route=='metadata' else frozen[i] if route=='frozen' else extras.get(i)
        need(route not in ('frozen','supplemental') or i in controls, f'Missing independent control {i}')
        case = Check(rows[i],route,evidence,probes.get(i),browser.get(str(i)),native.get(str(i)),
                     controls.get(i),additional.get(i))
        checks[i] = case
        suite.addTest(case)
    with (out/'assertions.log').open('w') as stream:
        result = unittest.TextTestRunner(stream=stream,verbosity=2).run(suite)
    need(not result.errors and result.testsRun==425 and not result.skipped,'Incomplete test run')
    # unittest compares TestCase instances by class and method, while
    # every generated role shares runTest. Preserve the actual row IDs.
    failures = {int(case.row['id']) for case,_ in result.failures}
    need(len(failures)==len(result.failures), 'Duplicate failed role IDs')
    records = []
    for i,c in checks.items():
        status = c.category
        if i in failures and status=='PASS': status='WRONG RESPONSE'
        selected=c.control if c.selected=='control' else c.evidence if c.route in ('frozen','supplemental') else None
        if c.selected in c.variants:
            selected=c.variants[c.selected]
            rounds[c.selected]['first_failure']+=1
        interior=''
        if selected:
            samples=selected['interiors']
            interior=('Different' if any(r['different'] for r in samples) else
                      'Exact interiors' if all(r['sampled'] for r in samples) else 'Insufficient flat area')
        raw = dict(id=i, name=rows[i]['name'], role=rows[i]['role'], route=c.route, status=status,
                   note=c.note, original=rows[i]['proof'], frozen=frozen[i], supplemental=extras.get(i),
                   selected=c.selected, control=c.control, focused=control_result(c.control) if c.control else '',
                   interior=interior,
                   browser=c.browser, native=c.native,
                   gestureCalibration=c.probe.get('gestureCalibration') if c.probe else None,
                   browserMethod=c.probe.get('browserMethod','') if c.probe else '',
                   browserContrast=c.browser[0]!=c.browser[1] if c.browser is not None else None,
                   effect=selected['effect'] if selected else '')
        raw.update(c.variants)
        raw['scenario']=selected.get('description','Frozen pair') if selected else ''
        raw['variantCount']=len(c.variants)
        raw['group']=group(status,raw['effect'])
        records.append(raw)
    need({r['id'] for r in records if r['status']!='PASS'} == failures, 'Status / assertion mismatch')
    (out/'cases.json').write_text(json.dumps(records,indent=2,ensure_ascii=False)+'\n')
    with (out/'cases.csv').open('w',encoding='utf-8-sig',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=['id','role','name','route','status','selected','scenario','effect','interior','focused','variantCount','browserContrast',
                                           'browserMethod','note','original'],extrasaction='ignore')
        writer.writeheader()
        writer.writerows(records)
    return dict(total=result.testsRun,failed=len(failures),variants=rounds,status=Counter(r['status'] for r in records),
                routes=Counter(r['route'] for r in records),
                groups=Counter(r['group'] for r in records),
                focused=Counter(r['focused'] for r in records if r['focused']),
                interiors=Counter(r['interior'] for r in records if r['interior'] and r['status']!='PASS'),
                no_browser_contrast=Counter(r['route'] for r in records if r['browserContrast'] is False),
                visual_effects=Counter(r['effect'] for r in records if r['effect']))
