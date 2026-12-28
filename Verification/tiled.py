"""Draw the same inputs in their original positions. Never replace a strict result."""
import argparse
from collections import defaultdict
from pathlib import Path
import tempfile

import controls
import report
import variants
import visual
from checks import need
from origin import plan
from repeat import read, same_image, sources, verify_indices
from run import HERE, REPO, VERIFIER, PIN, library_link
import verify as v


def sheets(requests):
    """Mirror grouping in the manifest-pinned browser.cjs before selecting any roles."""
    timed = {s['fixture'] for s in requests if s['fixture'] and s['t'] > 0}
    groups = defaultdict(list)
    for s in requests:
        f = s['fixture']
        group = ('time', s['t']) if f in timed else 'static' if f else s['name'][-1]
        groups[group].append(s)
    for group in groups.values():
        for start in range(0, len(group), 48):
            yield [dict(item, x=i % 8 * 120, y=i // 8 * 100)
                   for i, item in enumerate(group[start:start + 48])]


def check_positions(batches, tiles):
    def coords(s):
        return s['name'], s['x'], s['y'], s['w'], s['h']
    expected = [coords(s) for batch in batches for s in batch]
    need([coords(s) for s in tiles] == expected, 'Unexpected browser positions')


def prepare(source, frozen):
    _, selected = plan(source)
    batches = []
    for folder, shots in [('frozen', frozen), ('extra', visual.shots()),
                          ('controls', controls.shots(controls.examples())),
                          ('variants', controls.shots(variants.examples()))]:
        need(read(source / folder / 'shots.json') == shots, 'Requests changed in ' + folder)
        layout = list(sheets(shots))
        if folder != 'frozen':
            for scale in [1, 2]:
                check_positions(layout, read(source / folder / f'tiles-{scale}.json'))
        if folder in ('controls', 'variants'):
            for s in shots:
                name = s['name']
                if name[-1] in 'xy':
                    other = name[:-1] + ('a' if name.endswith('x') else 'b')
                    need(other in selected and name not in selected, 'Unexpected reference drawing')
                    selected[name] = dict(folder=folder, case=selected[other]['case'], equivalent=other)
        for group in layout:
            batch = [s for s in group if s['name'] in selected]
            if batch:
                batches.append(batch)
    actual = [s['name'] for group in batches for s in group]
    need(len(actual) == len(set(actual)) == len(selected) and set(actual) == selected.keys(),
         'Duplicate or missing shot')
    need(sum('equivalent' in value for value in selected.values()) == 474, 'Reference count changed')
    return batches, selected


def compile_snapshots(tmp, revision):
    build = tmp / 'package'
    v.run(['bash', VERIFIER / 'source/build.sh', REPO, build])
    need(v.revision(build) == revision, 'Package source changed after the strict run')
    bin_dir = Path((build / 'binpath').read_text().strip())
    link = library_link(bin_dir)
    executables = {}
    for kind, flags in [('swift', ['-D', 'PUBLIC_VIEW']), ('canvas', [])]:
        exe = bin_dir / ('tiled-' + kind)
        v.run(['swiftc', '-parse-as-library', '-module-cache-path', build / 'clang',
               *flags, *link, HERE / 'TiledSnapshot.swift', '-o', exe])
        executables[kind] = exe
    return executables


def compare_views(folder, repeat, sizes):
    """Both the public SwiftUI view and Canvas must repeat independently."""
    for kind in ('swift', 'canvas'):
        for root in (folder, repeat):
            need({p.name for p in (root / kind).glob('*.png')} == sizes.keys(),
                 'Incomplete tiled snapshot for ' + kind)
        for file, size in sizes.items():
            same_image(folder / kind / file, repeat / kind / file, size)
    # A wrapper must not change the meaning of any request. Use decoded
    # bytes, including every channel under transparent pixels.
    for file, size in sizes.items():
        same_image(folder / 'swift' / file, folder / 'canvas' / file, size)
    return dict(public=len(sizes), canvas=len(sizes), identical=len(sizes))


def capture_views(out, tmp, batches, revision):
    sizes = {f"{s['name']}@{scale}x.png": (s['w'] * scale, s['h'] * scale)
             for batch in batches for s in batch for scale in (1, 2)}
    need(len(sizes) == sum(map(len, batches)) * 2 > 0, 'Invalid sheet inputs')
    executables = compile_snapshots(tmp, revision)
    for folder in (out, tmp):
        for kind, exe in executables.items():
            print('Offscreen', kind, 'repeat' if folder == tmp else 'capture', flush=True)
            directory = folder / kind
            directory.mkdir()
            v.run([exe, out / 'batches.json', directory])
    return compare_views(out, tmp, sizes)


def statistics(rows):
    ids = {x['case'] if x['case'] is not None else x['name'] for x in rows}
    bad = [x for x in rows if x['changed']]
    failed = sorted({x['case'] if x['case'] is not None else x['name'] for x in bad})
    return dict(total=len(ids), exact=len(ids) - len(failed), affected=failed, frames=len(rows),
                different=len(bad), changed=sum(x['changed'] for x in bad),
                absolute=sum(x['absolute'] for x in bad), peak=max((x['max'] for x in bad), default=0))


def compare(source, out, selected):
    rows = []
    for name, info in selected.items():
        folder = info['folder']
        reference = VERIFIER / 'reference' if folder == 'frozen' else source / folder / 'chromium'
        for scale in (1, 2):
            file = f'{name}@{scale}x.png'
            target, result = v.pixels(reference / file), v.pixels(out / file)
            need(target.shape == result.shape, 'Invalid image size ' + file)
            if 'equivalent' in info:
                other = f"{info['equivalent']}@{scale}x.png"
                need(not v.metric(target, v.pixels(reference / other))[0]['changed'],
                     'Invalid reference drawing ' + file)
            metric = v.metric(target, result)[0]
            rows.append(dict(name=name, scale=scale, case=info['case'], folder=folder,
                             equivalent=info.get('equivalent'), absolute=int(abs(target - result).sum()), **metric))
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    source = parser.parse_args().source.resolve()
    run = verify_indices(source)
    need(Path(v.__file__).resolve() == VERIFIER / 'source/verify.py', 'Verifier import mismatch')
    ref = VERIFIER / 'reference'
    need(v.sha(ref / 'manifest.json') == PIN == run['reference'], 'Frozen reference changed')
    need(v.revision(REPO) == run['swift'], 'Stale package build')
    fingerprints = sources(HERE)
    need(run['verifier_files'] == fingerprints, 'Verifier changed since strict run')
    frozen = v.inputs()
    need(v.verify_reference(ref, frozen) == run['browser'], 'Browser drift')
    batches, selected = prepare(source, frozen)
    out = Path(tempfile.mkdtemp(prefix='tiled-', dir=REPO / '.build/verification'))
    print('Diagnostic', out, flush=True)
    spec = out / 'batches.json'
    v.dump(spec, batches)
    with tempfile.TemporaryDirectory(prefix='SwiftSVGTiles-') as name:
        tmp = Path(name)
        views = capture_views(out, tmp, batches, run['swift'])
        rows = compare(source, out / 'swift', selected)
    need(v.revision(REPO) == run['swift'] and sources(HERE) == fingerprints and
         v.sha(ref / 'manifest.json') == PIN, 'Changed during tiled capture')
    cases = [row for row in rows if row['case'] is not None]
    stats = dict(source=source.name, reference=PIN, requests=len(selected), repeat_frames=len(rows),
                 views=views, verifier_files=fingerprints, swift=run['swift'],
                 visual=statistics([row for row in cases if not row['equivalent']]),
                 with_equivalents=statistics(cases),
                 gallery=statistics([row for row in rows if row['case'] is None]))
    v.dump(out / 'comparison.json', rows)
    v.dump(out / 'diagnostic.json', stats)
    report.render(source, ref, out)
    print('Public view / Canvas cross-check', views)
    for key in ['visual', 'with_equivalents', 'gallery']:
        print(key, {k: v for k, v in stats[key].items() if k != 'affected'})


if __name__ == '__main__':
    main()
