"""Independent crop and resampling controls. No production artwork is the oracle."""
import base64
from hashlib import sha256
from pathlib import Path
import struct
import zlib
from checks import need


def stripe(columns, offset, vertical):
    """Three adjacent primary-color stripes on black, encoded without file metadata."""
    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag+data))

    width, height = (16, columns) if vertical else (columns, 16)
    header = struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            for i in range(3):
                rows.append(255 if (y if vertical else x) == offset+i else 0)
    data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header) + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b'')
    return 'data:image/png;base64,' + base64.b64encode(data).decode('ascii')


def shots():
    cases = []

    def add(name, body):
        svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">{body}</svg>'
        cases.append(dict(name='bitmap-'+name, w=100, h=100, t=0.6, svg=svg))

    sizes = [(3, 3), (5, 5), (6, 9), (8, 8), (10, 10), (12, 16), (14, 16), (16, 16),
             (16, 14), (17, 19), (25, 40), (80, 40), (9, 64), (64, 9), (1, 16), (60, 60)]
    for mode in ['', 'none', 'xMinYMin meet', 'xMidYMid slice', 'xMaxYMax meet', 'xMinYMin slice']:
        option = f'preserveAspectRatio="{mode}"' if mode else ''
        for w, h in ([(10, 10), (80, 20), (11, 58), (60, 60)] if mode else sizes):
            add(f"{mode.replace(' ', '-') or 'size'}-{w}-{h}",
                f'<image x="10" y="12" width="{w}" height="{h}" href="#absent" {option}/>')
    for n, axis in [(14, 'h'), (16, 'v'), (7, 'h'), (15, 'h')]:
        for w, h in [(3, 3), (5, 5), (8, 8), (4, 4), (1, 8), (2, 2)]:
            parts = []
            for offset in range(0, n, 3):
                x, y = (10, 3*offset) if axis == 'h' else (3*offset, 10)
                href = stripe(n, offset, axis == 'v')
                parts.append(f'<image x="{x}" y="{y}" width="{w}" height="{h}" href="{href}"/>')
            add(f'{n}-{axis}-{w}-{h}', ''.join(parts))
    need(len(cases) == len({s['name'] for s in cases}) == len({s['svg'] for s in cases}) == 60,
         'Duplicate or missing bitmap control')
    return cases


def specification(cases, engine):
    requests = [dict(s, key=sha256(s['svg'].encode()).hexdigest()) for s in cases]
    return dict(browser=engine, fresh=True, requests=requests)


def capture(v, out, tmp, engine, executable, snapshot, same_image):
    cases = shots()
    for folder, sequence in [(out, cases), (tmp, list(reversed(cases)))]:
        snapshot(v, executable, folder, sequence)
        inputs = specification(sequence, engine)
        v.dump(folder/'requests.json', inputs)
        images = folder/'chromium'
        images.mkdir()
        v.run(['node', Path(__file__).with_name('origin.cjs'), folder/'requests.json', images])
        for shot, scale, filename in v.frames(inputs['requests']):
            (images/f"{shot['key']}@{scale}x.png").rename(images/filename)
    rows = []
    for shot, scale, filename in v.frames(cases):
        for kind in ('swift', 'chromium'):
            same_image(out/kind/filename, tmp/kind/filename, (shot['w']*scale, shot['h']*scale))
        browser = v.pixels(out/'chromium'/filename)
        native = v.pixels(out/'swift'/filename)
        need(bool(browser[:, :, 3].any()) != shot['name'].startswith('bitmap-none-'),
             'Missing bitmap control signal '+filename)
        rows.append(dict(file=filename, **v.metric(browser, native)[0]))
    v.dump(out/'comparison.json', rows)
    return dict(frames=len(rows), failed=[r['file'] for r in rows if r['changed']])
