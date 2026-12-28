"""Independent stress test for source clipping. Never write into the reference directory."""
from pathlib import Path
import tempfile
from PIL import Image

from checks import need
from repeat import pixels, read, same_image, sources
from run import HERE, REPO, VERIFIER, PIN
from tiled import sheets, check_positions, capture_views
import verify as v


# (sigma, corner radius, x, y, width, height). The first two geometries
# are the two gallery inputs. The others exercise different clip boundaries.
GEOMETRIES = [(5, 12, 32, 20, 56, 40), (4, 12, 32, 20, 56, 40),
              (3, 10, 26, 17, 68, 46), (5, 9, 24, 16, 72, 48),
              (2, 8, 14, 10, 92, 60), (4, 16, 26, 18, 70, 42)]


def plan(frozen):
    gallery = {s['fixture']: (s['svg'], s['name'], (s['x'], s['y'])) for group in sheets(frozen)
               for s in group if s['fixture'] in ('fe-gaussian-blur', 'filter-element')}
    template = gallery['fe-gaussian-blur'][0]
    requests, anchors = [], {}
    for j, (sigma, r, x, y, w, h) in enumerate(GEOMETRIES):
        svg = template.replace('stdDeviation="5"', f'stdDeviation="{sigma}"').replace(
            'x="32" y="20" width="56" height="40" rx="12"',
            f'x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}"')
        for i in range(48):
            requests.append(dict(name=f'blur-{j}-{i}', fixture='blur', svg=svg, w=120, h=80, t=0))
    batches = list(sheets(requests))
    need(len(batches) == len(GEOMETRIES) == len({s['svg'] for s in requests}), 'Missing blur geometry')
    for batch in batches:
        need(len(batch) == 48 and len({s['svg'] for s in batch}) == 1, 'Invalid blur sheet')
        for s in batch:
            for svg, name, xy in gallery.values():
                if s['svg'] == svg and (s['x'], s['y']) == xy:
                    anchors[s['name']] = name
    need(len(anchors) == len(set(anchors.values())) == 2, 'Missing frozen blur inputs')
    return requests, batches, anchors


def browser(folder, requests, batches, engine):
    folder.mkdir()
    v.dump(folder / 'shots.json', requests)
    v.run(['node', v.SRC / 'browser.cjs', folder, 1, 2])
    need(read(folder / 'browser.json') == engine, 'Chromium version drift')
    for scale in [1, 2]:
        tiles = read(folder / f'tiles-{scale}.json')
        check_positions(batches, tiles)
        for group in batches:
            names = {s['name'] for s in group}
            files = {t['file'] for t in tiles if t['name'] in names}
            need(len(files) == 1, 'Blur geometry split across sheets')
            with Image.open(folder / files.pop()) as sheet:
                need(sheet.size == (960 * scale, 600 * scale), 'Invalid blur sheet dimensions')
                for s in group:
                    x, y, w, h = [s[key] * scale for key in ('x', 'y', 'w', 'h')]
                    sheet.crop((x, y, x + w, y + h)).save(folder / f"{s['name']}@{scale}x.png")


def measure(requests, anchors, chromium, native, reference):
    """Use the same zero-tolerance pixel comparison for both native platforms."""
    rows = []
    for shot, scale, file in v.frames(requests):
        size = shot['w'] * scale, shot['h'] * scale
        target = chromium / file
        anchor = anchors.get(shot['name'])
        if anchor:
            frozen_png = reference / f'{anchor}@{scale}x.png'
            same_image(target, frozen_png, size)
            target = frozen_png
        expected = pixels(target, size)
        need((expected != expected[0, 0]).any(), 'Blank blur control ' + file)
        metric, _ = v.metric(expected, pixels(native / file, size))
        rows.append(dict(file=file, frozen=anchor, **metric))
    return rows


def main():
    ref = VERIFIER / 'reference'
    need(Path(v.__file__).resolve() == VERIFIER / 'source/verify.py', 'Verifier import mismatch')
    need(v.sha(ref / 'manifest.json') == PIN, 'Frozen reference changed')
    frozen = v.inputs()
    engine = v.verify_reference(ref, frozen)
    fingerprints, swift = sources(HERE), v.revision(REPO)
    requests, batches, anchors = plan(frozen)
    root = REPO / '.build/verification'
    root.mkdir(exist_ok=True, parents=True)
    out = Path(tempfile.mkdtemp(prefix='blur-', dir=root))
    print('Diagnostic', out, flush=True)
    v.dump(out / 'batches.json', batches)
    with tempfile.TemporaryDirectory(prefix='SwiftSVGBlur-') as name:
        tmp = Path(name)
        views = capture_views(out, tmp, batches, swift)
        for folder in (out, tmp):
            browser(folder / 'chromium', requests, batches, engine)
        for shot, scale, file in v.frames(requests):
            size = 120 * scale, 80 * scale
            same_image(out / 'chromium' / file, tmp / 'chromium' / file, size)
        rows = measure(requests, anchors, out / 'chromium', out / 'swift', ref)
    need(sources(HERE) == fingerprints and swift == v.revision(REPO) and
         v.sha(ref / 'manifest.json') == PIN, 'Changed during blur capture')
    bad = [row for row in rows if row['changed']]
    v.dump(out / 'diagnostic.json', dict(reference=PIN, browser=engine, swift=swift,
           verifier_files=fingerprints, views=views, geometries=GEOMETRIES, frames=rows))
    print('Exact blur captures', len(rows) - len(bad), '/', len(rows),
          'including', sum(bool(row['frozen']) and not row['changed'] for row in rows), '/ 4 frozen frames')
    return int(bool(bad))


if __name__ == '__main__':
    raise SystemExit(main())
