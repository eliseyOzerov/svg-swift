"""Separate diagnostic. Measure the same inputs at (0, 0) without touching strict evidence."""
import argparse
import hashlib
import json
from pathlib import Path
import tempfile

from checks import need
from repeat import read, verify_indices
from run import HERE, REPO, VERIFIER, PIN
import verify as v


def plan(source):
    """Select all evaluated A/B visual inputs plus the gallery, deduplicating equal inputs."""
    selected = {}
    for case in read(source / 'cases.json'):
        route = case['route']
        if route not in ('frozen', 'supplemental'):
            continue
        keys = [route, 'control'] + [k for k in case if k.startswith('variant') and k != 'variantCount']
        for key in keys:
            number = case[key].get('capture', case['id'])
            label = {'frozen': 'row', 'supplemental': 'extra'}.get(key, 'test')
            for side in 'ab':
                name = f'{label}-{number:03d}-{side}'
                need(name not in selected, 'Repeated A/B case name')
                selected[name] = case['id']

    requests, groups = {}, {}
    for folder in ('frozen', 'extra', 'controls', 'variants'):
        for shot in read(source / folder / 'shots.json'):
            name = shot['name']
            gallery = folder == 'frozen' and not name.startswith('row-')
            if not gallery and name not in selected:
                continue
            need(name not in groups, 'Repeated capture')
            params = {k: shot[k] for k in ('w', 'h', 't', 'svg')}
            digest = hashlib.sha256(json.dumps(params, sort_keys=True).encode()).hexdigest()
            requests[digest] = dict(params, key=digest)
            groups[name] = dict(key=digest, folder=folder, case=selected.get(name))
    need(set(selected) <= groups.keys(), 'Missing A/B capture')
    need(len(set(selected.values())) == 268 and len(groups) - len(selected) == 151,
         'Expected all 268 visual roles and 151 gallery requests')
    return list(requests.values()), groups


def assess(source, cache, requests, groups):
    sizes = {s['key']: (s['w'], s['h']) for s in requests}
    rows = []
    for name, group in groups.items():
        folder = source / group['folder']
        refs = VERIFIER / 'reference' if group['folder'] == 'frozen' else folder / 'chromium'
        w, h = sizes[group['key']]
        for scale in (1, 2):
            suffix = f'@{scale}x.png'
            fixed = v.pixels(cache / (group['key'] + suffix))
            ref = v.pixels(refs / (name + suffix))
            native = v.pixels(folder / 'swift' / (name + suffix))
            need(fixed.shape == (h * scale, w * scale, 4), 'Wrong fixed position dimensions')
            row = dict(name=name, scale=scale, **group)
            for key, a, b in [('original', ref, native), ('isolated', fixed, native), ('position', fixed, ref)]:
                item = v.metric(a, b)[0]
                item['absolute'] = int(abs(a - b).sum())
                row[key] = item
            rows.append(row)
    return rows


def statistics(rows):
    out = {'frames': len(rows)}
    def group(row):
        return row['case'] if row['case'] is not None else row['name']

    all_ids = {group(row) for row in rows}
    for key in ('original', 'isolated', 'position'):
        different = [row for row in rows if row[key]['changed']]
        failed = sorted({group(row) for row in different})
        out[key] = dict(different=len(different), exact=len(all_ids) - len(failed), affected=failed,
                        changed=sum(row[key]['changed'] for row in different),
                        absolute=sum(row[key]['absolute'] for row in different),
                        peak=max((row[key]['max'] for row in different), default=0))
    return out


def fingerprints(cache, requests):
    wanted = {r['key'] + f'@{s}x.png' for r in requests for s in (1, 2)}
    need({p.name for p in cache.glob('*.png')} == wanted, 'Missing or unexpected fixed-origin PNG')
    return {name: v.sha(cache / name) for name in sorted(wanted)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--reuse', type=Path, help='Use previously measured fixed-origin frames')
    args = parser.parse_args()
    source = args.source.resolve()
    run = verify_indices(source)
    need(Path(v.__file__).resolve() == VERIFIER / 'source/verify.py', 'Verifier import mismatch')
    ref = VERIFIER / 'reference'
    need(v.sha(ref / 'manifest.json') == PIN == run['reference'], 'Reference fingerprint changed')
    frozen = v.inputs()
    need(read(source / 'frozen' / 'shots.json') == frozen, 'Frozen requests changed')
    engine = v.verify_reference(ref, frozen)
    need(engine == run['browser'], 'Browser drift')
    requests, groups = plan(source)
    work = REPO / '.build' / 'verification'
    out = Path(tempfile.mkdtemp(prefix='origin-', dir=work))
    print('Diagnostic', out, flush=True)
    spec = dict(reference=PIN, browser=engine, capture=v.sha(HERE / 'origin.cjs'), requests=requests)
    v.dump(out / 'requests.json', spec)
    cache = args.reuse.resolve() if args.reuse else out
    if args.reuse:
        need(read(cache / 'requests.json') == spec, 'Fixed-origin capture configuration changed')
        need(read(cache / 'hashes.json') == fingerprints(cache, requests), 'Capture integrity failure')
    else:
        v.run(['node', HERE / 'origin.cjs', out / 'requests.json', out])
        v.dump(out / 'hashes.json', fingerprints(cache, requests))
    rows = assess(source, cache, requests, groups)
    stats = dict(source=source.name, cache=cache.name, requests=len(requests),
                 visual=statistics([r for r in rows if r['case'] is not None]),
                 gallery=statistics([r for r in rows if r['case'] is None]))
    v.dump(out / 'comparison.json', rows)
    v.dump(out / 'diagnostic.json', stats)
    for section in ('visual', 'gallery'):
        for key in ('original', 'isolated', 'position'):
            print(section, key, {k: v for k, v in stats[section][key].items() if k != 'affected'})


if __name__ == '__main__':
    main()
