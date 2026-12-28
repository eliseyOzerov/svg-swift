"""Portable per-role inspector. Embed both renderers' actual captures."""
from pathlib import Path
import base64
import io
import json


def differences(roots,prefix,index,changed):
    """Render from the same premultiplied pixels as the strict comparison."""
    from verify import heat, metric, pixels
    result=[]
    for scale in (1,2):
        for side in 'ab':
            name=f'{prefix}-{index:03d}-{side}@{scale}x.png'
            n=changed[len(result)]
            if not n:
                result.append(None)
                continue
            counts,delta=metric(*(pixels(root/name) for root in roots))
            if counts['changed']!=n:
                raise ValueError('Stale difference image '+name)
            image=io.BytesIO()
            heat(delta).save(image,format='PNG')
            result.append(base64.b64encode(image.getvalue()).decode())
    return result


def sheet_index(folder, summary, diagnostic, batches, comparisons):
    """Tie an optional position comparison to the exact strict capture."""
    from checks import need
    need(diagnostic['source'] == folder.name and
         all(diagnostic[k] == summary[k] for k in ('reference', 'verifier_files', 'swift')),
         'Sheet diagnostic belongs to a different run')
    coordinates = {s['name']: [s['x'], s['y']] for batch in batches for s in batch}
    counts = {(r['name'], r['scale']): r['changed'] for r in comparisons}
    expected = {(name, scale) for name in coordinates for scale in (1, 2)}
    need(len(coordinates) == sum(map(len, batches)) == diagnostic['requests'] > 0 and
         counts.keys() == expected and len(comparisons) == len(expected) == diagnostic['repeat_frames'] and
         diagnostic['views'] == dict.fromkeys(('public','canvas','identical'), len(expected)),
         'Incomplete sheet comparison')
    from tiled import statistics
    cases = [item for item in comparisons if item['case'] is not None]
    need(statistics(cases) == diagnostic['with_equivalents'] and
         statistics([item for item in cases if not item['equivalent']]) == diagnostic['visual'],
         'Inconsistent sheet totals')
    return coordinates, counts


def sheet_pair(root, label, reference, strict, coordinates, counts):
    """Keep the original verdict while exposing pixel evidence from the same position."""
    import verify as v
    from checks import need
    from run import images

    point = coordinates[label+'-a']
    sides = 'abxy' if strict.get('drawings') else 'ab'
    need(all(coordinates[label+'-'+k] == point for k in sides), 'Sheet pair positions differ')
    native = root/'swift'
    d = images(v, label, reference, native)
    d['position'] = point
    prefix, number = label.rsplit('-', 1)
    d['heat'] = differences([reference,native], prefix, int(number), d['changed'])
    if len(sides) == 4:
        d['nativeReference'] = []
    for media, pair in [('images','ab'),('drawings',sides[2:])]:
        if not pair:
            continue
        # The two Chromium inputs are unchanged. Reuse an existing PNG
        # only when the file bytes are identical, including the alpha.
        d[media] = [None] * 8
        for scale in (1,2):
            for i,side in enumerate(pair):
                name = label+'-'+side
                file = f'{name}@{scale}x.png'
                channel = (scale-1)*4 + 2+i
                if media == 'drawings':
                    measured = v.metric(v.pixels(reference/file), v.pixels(native/file))[0]['changed']
                    other = f"{label}-{'ab'[i]}@{scale}x.png"
                    d['nativeReference'].append(v.metric(v.pixels(native/other),v.pixels(native/file))[0]['changed'])
                else:
                    measured = d['changed'][2*(scale-1)+i]
                need(measured == counts[(name, scale)], 'Stale sheet image '+file)
                encoded = base64.b64encode((native/file).read_bytes()).decode()
                if encoded != strict[media][channel]:
                    d[media][channel] = encoded
    return d


def render(folder,ref,tiles=None):
    cases=json.loads((folder/'cases.json').read_text())
    summary=json.loads((folder/'summary.json').read_text())
    probes={p['id']:p for p in json.loads((folder/'native-inputs.json').read_text())}
    sources={sub:{shot['name']:shot for shot in json.loads((folder/sub/'shots.json').read_text())}
             for sub in ('frozen','extra','controls','variants')}
    suites=[('frozen','row','frozen'),('supplemental','extra','extra'),('control','test','controls')]
    suites.extend((key,'test','variants') for key in summary['variants'])
    if 'runtime' in summary:
        sources['runtime']={s['name']:s for s in json.loads((folder/'runtime'/'shots.json').read_text())}
        for row in json.loads((folder/'runtime'/'observations.json').read_text()):
            cases[row['id']-1]['runtime']=row
        suites.append(('runtime','proof','runtime'))
    if tiles is not None:
        from repeat import read
        diagnostic = read(tiles/'diagnostic.json')
        positions, counts = sheet_index(folder, summary, diagnostic, read(tiles/'batches.json'),
                                        read(tiles/'comparison.json'))
        summary['sheet'] = diagnostic['with_equivalents']
    seen = set()
    for case in cases:
        case['probe']=probes.get(case['id'])
        for key,prefix,sub in suites:
            if not case.get(key): continue
            roots=[ref if sub=='frozen' else folder/sub/'chromium',folder/sub/'swift']
            d=case[key]
            index=d.get('capture',case['id'])
            sides='abxy' if d.get('browserReference') or key=='runtime' else 'ab'
            if key!='runtime':
                d['heat']=differences(roots,prefix,index,d['changed'])
            d['inputs']=[sources[sub][f"{prefix}-{index:03d}-{side}"] for side in sides]
            for name,pair in [('images','ab'),('drawings',sides[2:])]:
                if pair:
                    d[name]=[base64.b64encode((root/f"{prefix}-{index:03d}-{side}@{s}x.png").read_bytes()).decode()
                             for s in (1,2) for root in roots for side in pair]
            label = f'{prefix}-{index:03d}'
            if tiles is not None and label+'-a' in positions:
                d['sheet'] = sheet_pair(tiles, label, roots[0], d, positions, counts)
                seen.update(label+'-'+side for side in sides)
    if tiles is not None:
        from checks import need
        records = [r for r in cases if r['route'] in ('frozen','supplemental')]
        affected = sorted(r['id'] for r in records if any(
            any(r[k]['sheet']['changed']) for k,_,_ in suites
            if k in r and r[k] and (k in (r['route'],'control') or k.startswith('variant'))))
        need(len(records) == summary['sheet']['total'] and affected == summary['sheet']['affected'] and
             len(seen) * 2 == summary['sheet']['frames'], 'Sheet inspection missed visual inputs')
    data=json.dumps(dict(rows=cases,summary=summary),ensure_ascii=False,separators=(',',':')).replace('<','\\u003c')
    template=Path(__file__).with_name('report.html').read_text()
    output = tiles if tiles is not None else folder
    (output/'Verification.html').write_text(template.replace('/*DATA*/', data))
