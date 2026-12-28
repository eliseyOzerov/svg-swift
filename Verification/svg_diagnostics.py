"""Independent diagnostics alongside the strict browser comparisons.

These observations never change a case's verdict. The frozen screenshots
may assign different pixels to the exact same rendering request.
"""
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path
import numpy as np


def conflicts(shots, reference, pixels):
    groups = defaultdict(list)
    for shot in shots:
        if not shot['name'].startswith('row-'):
            continue
        for scale in (1, 2):
            key = (shot['svg'], shot['w'], shot['h'], shot['t'], scale)
            groups[key].append(f"{shot['name']}@{scale}x.png")
    results = []
    repeated = 0
    for (_, width, height, time, scale), names in groups.items():
        if len(names) < 2:
            continue
        repeated += 1
        images = [pixels(Path(reference) / n) for n in names]
        counts = Counter(sha256(im.tobytes()).hexdigest() for im in images)
        if len(counts) == 1:
            continue
        changed = np.logical_or.reduce([np.any(im != images[0], axis=2) for im in images[1:]])
        results.append(dict(names=names, width=width, height=height, time=time, scale=scale,
                            outputs=len(counts), changingPixels=int(changed.sum()),
                            unavoidable=len(names)-max(counts.values())))
    return dict(repeated=repeated, groups=results, minimum=sum(x['unavoidable'] for x in results))


def ax_only(probes, native, browser):
    """Separate native requirements when CDP emits two identical AX trees."""
    from behavior import AX
    from checks import AX_ROLES
    matches, failures = [], []
    for key, probe in probes.items():
        if probe['kind'] != 'accessibility' or not probe['name'].startswith('aria-'):
            continue
        a, b = browser[str(key)]
        if a != b:
            continue
        role, first, second = AX[probe['name'][5:]]
        pair = native[str(key)]
        valid = (first != second and [x.get('axValue') for x in pair] == [first, second]
                 and all(AX_ROLES[role]+' Target' in x['accessible'] for x in pair))
        (matches if valid else failures).append(int(key))
    return dict(passed=sorted(matches), failed=sorted(failures))


def scripts(probes, native):
    # A red image alone never establishes event delivery. Keep the actual
    # delivery and the unchanged first and last paints as separate facts.
    rows = []
    for key, probe in probes.items():
        if probe['kind'] not in ('event', 'script'):
            continue
        sides = native[str(key)]
        if len(sides) != 2:
            raise ValueError(f'Incomplete disabled-script observation #{key}')
        if any(s['before'] != 'red' or s['color'] != 'red' or s['activation'] or s['outside'] for s in sides):
            raise ValueError(f'Unexpected script-driven change or URL #{key}')
        rows.append(int(key))
    return sorted(rows)



def private_links(probes, native):
    """The host gets one unmodified destination and no extra actions.

    This measures dispatch at the host boundary, not the network stack of
    a browser a caller might independently choose to open.
    """
    source, destination = 'https://svg.invalid/test.svg', 'https://svg.invalid/path'
    edge = dict(delivery='mouse down/up', target='host', opened=[], requests=[],
                tabs=[source], selected=0, exports=0)
    center = dict(edge, target='descendant', requests=[destination], tabs=[destination])
    ids = []
    for key, probe in probes.items():
        if probe['kind'] != 'link' or probe['name'] not in ('ping', 'referrerpolicy', 'rel'):
            continue
        sides = native[str(key)]
        if len(sides) != 2 or any(side.get('host') != center or side.get('outsideHost') != edge
                                 or side.get('activation') != ['one'] or side.get('outside') != []
                                 for side in sides):
            raise ValueError(f'Unexpected host action for private link #{key}')
        ids.append(int(key))
    return sorted(ids)
