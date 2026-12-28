"""Audit two finished runs, including captured pixels and negative results."""
import argparse
from collections import Counter
import csv
from hashlib import sha256
import json
from pathlib import Path
import re
import numpy as np
from PIL import Image
import runtime
import bitmaps
from checks import need, control_result


def sources(folder):
    # Report formatting does not influence any verdict.
    files = {f.name:sha256(f.read_bytes()).hexdigest() for f in sorted(folder.iterdir())
             if f.suffix in ('.swift','.cjs','.py') and f.name not in ('report.py','phone.py')}
    # Swift source identity alone cannot detect a changed package resource.
    resources = folder.parent / 'Sources' / 'SwiftSVG' / 'Resources'
    tests = folder.parent / 'Tests' / 'SwiftSVGTests'
    inputs = [p for p in sorted(tests.rglob('*'))
              if p.suffix in ('.swift', '.svg') or p.name.endswith('.golden.txt')]
    for f in [folder/'check', folder.parent/'Package.swift', *sorted(resources.rglob('*')), *inputs]:
        if f.is_file():
            files[str(f.relative_to(folder.parent))] = sha256(f.read_bytes()).hexdigest()
    for f in sorted((folder/'iOS').glob('*')):
        if f.is_file() and (f.suffix in ('.swift', '.py') or f.name == 'check'):
            files['iOS/'+f.name] = sha256(f.read_bytes()).hexdigest()
    return files


def read(path):
    return json.loads(path.read_text())


def pixels(file, size):
    with Image.open(file) as image:
        need(image.size == size, 'Unexpected dimensions '+file.name)
        rgba = np.array(image.convert('RGBA'), dtype=np.uint16)
    rgba[:,:,:3] = (rgba[:,:,:3]*rgba[:,:,3:]+127)//255
    return rgba.astype(np.int16)


def bitmap_observation(name, chromium, native):
    need(bool(chromium[:,:,3].any()) != name.startswith('bitmap-none-'),
         'Missing bitmap control signal '+name)
    delta = np.abs(chromium-native).max(axis=2)
    return dict(file=name, changed=int(np.count_nonzero(delta)), max=int(delta.max()),
                over16=int((delta > 16).sum()))


def verify_bitmaps(folder, summary):
    checks = folder/'bitmaps'
    plan = bitmaps.shots()
    need(read(checks/'shots.json') == plan, 'Bitmap inputs changed')
    need(read(checks/'requests.json') == bitmaps.specification(plan, summary['browser']),
         'Bitmap browser inputs changed')
    rows = []
    for scale in [1, 2]:
        for shot in plan:
            name = f"{shot['name']}@{scale}x.png"
            size = (shot['w']*scale, shot['h']*scale)
            rows.append(bitmap_observation(name, pixels(checks/'chromium'/name, size),
                                            pixels(checks/'swift'/name, size)))
    need(read(checks/'comparison.json') == rows, 'Bitmap observation mismatch')
    need(summary['bitmaps'] == dict(frames=len(rows), failed=[r['file'] for r in rows if r['changed']])
         and summary['bitmap_frames'] == len(rows), 'Bitmap results mismatch')


def verify_runtime(folder,summary,cases):
    dest=folder/'runtime'
    rows,shots=runtime.plan()
    scaled=read(folder/'scale-tests.json')
    need(all(values==[1,2] for values in scaled.values()),'Missing Swift scale')
    runtime.validate(rows,set(read(folder/'frozen'/'unit-tests.json')['names'])|set(scaled),
                     [r['id'] for r in cases if r['route']=='semantic'])
    need(read(dest/'shots.json')==shots and read(dest/'input.json')==runtime.specification(shots,summary['browser']),
         'Runtime inputs changed')

    def frame(kind,name,scale):
        return pixels(dest/kind/name, (100*scale,100*scale))

    observed,stats=runtime.score(frame)
    need(read(dest/'observations.json')==observed,'Runtime observation mismatch')
    need(summary.get('runtime')==stats and summary.get('runtime_frames')==stats['frames'],
         'Runtime count mismatch')


def verify_indices(folder):
    summary=read(folder/'summary.json')
    cases=read(folder/'cases.json')
    want=list(range(1,426))
    need([r['id'] for r in cases]==want and summary['total']==425,'Incorrect role sequence')
    need(summary['status']==Counter(r['status'] for r in cases),'Summary count mismatch')
    need(summary['routes']==Counter(r['route'] for r in cases),'Summary route mismatch')
    need(summary['groups']==Counter(r['group'] for r in cases),'Summary group mismatch')
    if 'runtime.py' in summary['verifier_files'] or 'runtime' in summary:
        verify_runtime(folder,summary,cases)
    if 'bitmaps.py' in summary['verifier_files'] or 'bitmaps' in summary:
        verify_bitmaps(folder, summary)
    need(summary['focused']==Counter(r['focused'] for r in cases if r['control']),'Focused count mismatch')
    need(all((r['control'] is not None)==(r['route'] in ('frozen','supplemental')) for r in cases),
         'Wrong control assignment')
    for key,stat in summary['variants'].items():
        matching=[r for r in cases if key in r]
        number=int(key.removeprefix('variant'))
        need(all(r[key]['capture']==number*1000+r['id'] for r in matching),'Additional pair ID mismatch')
        need(stat==dict(cases=len(matching),
                        different=sum(control_result(r[key])!='Exact' for r in matching),
                        first_failure=sum(r['selected']==key for r in matching)),'Summary variant mismatch')
    need(all(r['variantCount']==sum(k in r for k in summary['variants']) for r in cases),
         'Additional pair coverage mismatch')
    expected=[r['id'] for r in cases if r['status']!='PASS']
    log=(folder/'assertions.log').read_text()
    failures=[int(n) for n in re.findall(r'^FAIL: svg\.(\d+)\.',log,re.M)]
    ran=[int(n) for n in re.findall(r'^svg\.(\d+)\.',log,re.M)]
    need(ran==want and failures==expected and len(failures)==summary['failed'],'Test outcome mismatch')
    with (folder/'cases.csv').open(encoding='utf-8-sig',newline='') as f:
        data=list(csv.DictReader(f))
    need(len(data)==425,'Incorrect CSV length')
    for actual,record in zip(data,cases):
        for key in ('id','name','role','route','status','selected','scenario','effect','interior','focused','variantCount',
                    'browserContrast','browserMethod','note','original'):
            expected='' if record[key] is None else str(record[key])
            need(actual[key]==expected,'CSV mismatch '+str(record['id'])+' '+key)
    return summary


def same_image(a,b,expected_size):
    with Image.open(a) as one, Image.open(b) as two:
        need(one.size==two.size==expected_size,'Unexpected dimensions '+a.name)
        need(one.convert('RGBA').tobytes()==two.convert('RGBA').tobytes(),'Pixels changed '+a.name)


def audit(first,second):
    need(first.resolve()!=second.resolve(),'Supply two different runs')
    summary=verify_indices(first)
    need(summary==verify_indices(second),'Summary or sources changed')
    need(summary['original_frames']==2002, 'Frozen coverage changed')
    for file in ('cases.json','inputs.json','native-inputs.json','extra/native.json','extra/behavior.json',
                 'frozen/summary.json','frozen/shots.json','extra/shots.json','controls/shots.json','variants/shots.json'):
        need(read(first/file)==read(second/file),file+' changed')
    for file in ('frozen/frames.csv','cases.csv'):
        need((first/file).read_bytes()==(second/file).read_bytes(),file+' changed')
    frames=Counter()
    suites=[('frozen','original_frames'),('extra','supplemental_frames'),('controls','control_frames'),
            ('variants','variant_frames')]
    if 'runtime' in summary:
        need(read(first/'scale-tests.json')==read(second/'scale-tests.json'),'Swift scale tests changed')
        suites.append(('runtime','runtime_frames'))
    if 'bitmaps' in summary:
        suites.append(('bitmaps','bitmap_frames'))
    for folder,key in suites:
        shots=read(first/folder/'shots.json')
        wanted={f"{s['name']}@{scale}x.png":(s['w']*scale,s['h']*scale) for scale in [1,2] for s in shots}
        need(len(wanted)==len(shots)*2==summary[key],'Shot count changed '+folder)
        for engine in (['swift'] if folder=='frozen' else ['swift','chromium']):
            a,b=(d/folder/engine for d in (first,second))
            for root in (a,b):
                need({f.name for f in root.glob('*.png')}==wanted.keys(),'Missing screenshot '+folder+'/'+engine)
            for name,size in wanted.items():
                same_image(a/name,b/name,size)
                frames[engine]+=1
    return dict(cases=summary['total'],failures=summary['failed'],compared=dict(frames),
                browser_pairs=summary['browser_pairs'],native_pairs=summary['native_pairs'],
                reference=summary['reference'])


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('first',type=Path)
    parser.add_argument('second',type=Path)
    args=parser.parse_args()
    print(json.dumps(audit(args.first,args.second),indent=2))
