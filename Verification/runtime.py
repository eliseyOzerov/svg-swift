"""Independent runtime checks for roles without a discriminating browser rendering.

These results accompany the original assertions. A replacement syntax or a
different drawing with the same geometry cannot turn a failed role green.
"""
from hashlib import sha256
import json
from pathlib import Path
import re
import numpy as np
from checks import need

HERE = Path(__file__).resolve().parent
IDS = [79, 140, 151, 152, 171, 203, 288, 294, 301, 339, 341, 390]


def scale_tests(log):
    """The frozen verifier only lists parameterless Swift Testing functions."""
    completed = set(re.findall(r'Test (\w+)\(scale:\) with 2 test cases passed after', log))
    started = re.findall(r'Test case passing 1 argument scale → (\d+) to (\w+)\(scale:\) started\.', log)
    return {name: [1, 2] for name in sorted(completed)
            if sorted(value for value, test in started if test == name) == ['1', '2']}


def plan():
    rows, shots = [], []

    def pair(template, first, second):
        need('@' in template and first != second, 'Missing runtime contrast')
        return [template.replace('@', value) for value in (first, second)]

    def example(i, kind, description, test, subject, controls):
        rows.append(dict(id=i, kind=kind, description=description, test=test))
        for suffix, body in zip('abxy', subject + controls, strict=True):
            if not body.startswith('<svg '):
                body = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">{body}</svg>'
            shots.append(dict(name=f'proof-{i:03d}-{suffix}', svg=body, fixture='', w=100, h=100, t=0.5))

    rect = '<rect x="20" y="30" width="40" height="40" fill="red"/>'
    example(79, 'inert', 'Local script reference stays inactive under either CORS mode',
            'embeddedCodeNeverModifiesTheDrawing',
            pair(rect + '<script href="#missing" crossorigin="@"/>', 'anonymous', 'use-credentials'),
            [rect, rect.replace('red', 'blue')])

    text = '<text x="8" y="60" font-family="Arial" font-size="21" @>MiXeD</text>'
    example(140, 'alternative', 'CSS font-size-adjust changes the used face size',
            'cssFontAdjustmentChangesTheInkButNotTheComputedEm',
            pair(text, 'font-size-adjust="none"', 'font-size-adjust=".8"'),
            pair(text, 'style="font-size-adjust:none"', 'style="font-size-adjust:.8"'))
    letters = '<text x="20" y="40" font-family="Arial" font-size="18" @>ABC</text>'
    example(151, 'alternative', 'Character rotation with the rotate attribute',
            'perCharacterPositionsAndRotation',
            pair(letters, 'glyph-orientation-horizontal="0"', 'glyph-orientation-horizontal="90"'),
            pair(letters, 'rotate="0"', 'rotate="90"'))
    vertical = '<text x="50" y="6" writing-mode="vertical-rl" font-family="Arial" font-size="21" @>ABc</text>'
    example(152, 'alternative', 'CSS text-orientation selects upright or sideways',
            'uprightAndSidewaysCharactersRespectVerticalAdvances',
            pair(vertical, 'glyph-orientation-vertical="0"', 'glyph-orientation-vertical="90"'),
            pair(vertical, 'style="text-orientation:upright"', 'style="text-orientation:sideways"'))

    kernel = ('<defs><filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="100">'
              '<feConvolveMatrix order="3 1" kernelMatrix="1 0 0" kernelUnitLength="@"/>'
              '</filter></defs>' + rect.replace('/>', ' filter="url(#f)"/>'))
    example(171, 'equivalent', 'A single nonzero kernel weight moves the rectangle by one or five user units',
            'kernelSamplingUsesSpecifiedDistancesAtBothScales', pair(kernel, '1', '5'),
            pair(rect.replace('x="20"', 'x="@"'), '19', '15'))

    def along(d):
        return (f'<defs><path id="curve" d="{d}"/></defs>'
                '<text font-size="24" font-family="Arial" text-anchor="middle">'
                '<textPath href="#curve" startOffset="50%" @>HH</textPath></text>')

    curved = along('M4 70Q50 -12 96 70')
    straight = along('M4 50H96')
    modes = ('method="align"', 'method="stretch"')
    example(203, 'geometry', 'Glyph outlines bend on curves and stay unchanged on straight paths',
            'stretchFollowsNormalsAndAutomaticSpacingPreservesTheMidline',
            pair(curved, *modes), pair(straight, *modes))

    motion = '<rect y="30" width="20" height="20"><animateMotion path="M0 0H60" dur="1s" @/></rect>'
    example(288, 'inert', 'The motion path moves the shape while the legacy origin has no effect',
            'motionSamplesPathFractionsAndTransforms', pair(motion, 'origin="default"', 'origin="parent"'),
            pair(motion.replace(' @/', '/').replace('H60', 'H@'), '60', '20'))

    dash = '<path d="M5 50H95" stroke="red" stroke-width="8" stroke-dasharray="6 4" @/>'
    example(294, 'alternative', 'The SVG spelling pathLength calibrates dash distances',
            'pathLengthCalibratesDashesAndDashOffset', pair(dash, 'path-length="30"', 'path-length="90"'),
            pair(dash, 'pathLength="30"', 'pathLength="90"'))

    clock = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" @>'
             '<rect y="30" width="20" height="20"><animate attributeName="x" from="0" to="80" '
             'begin="0s" dur="1s"/></rect></svg>')
    neutral = clock.replace(' @>', '>')
    example(301, 'inert', 'Explicit duration moves the timed shape at a fixed clock',
            'timingHandlesEndBoundsAndRestartPolicies', pair(clock, 'playbackorder="all"', 'playbackorder="forwardOnly"'),
            pair(neutral.replace('dur="1s"', 'dur="@"'), '1s', '2s'))

    left = '<text font-size="16"><textPath path="M4 60Q50 2 96 60" startOffset="30%" @>Swift</textPath></text>'
    example(339, 'equivalent', 'Right-side text matches a path drawn in reverse',
            'rightSideMatchesTheReversedCurve', pair(left, 'side="left"', 'side="right"'),
            pair(left.replace(' @>', '>').replace('M4 60Q50 2 96 60', '@'), 'M4 60Q50 2 96 60', 'M96 60Q50 2 4 60'))

    spacing = ('spacing="exact"', 'spacing="auto"')
    example(341, 'geometry', 'Optical spacing changes curves while preserving straight advances',
            'textPathMethodsAndSpacingChangeCurvesOnly', pair(curved, *spacing), pair(straight, *spacing))
    example(390, 'inert', 'Explicit begin time changes the sample independently of timelinebegin',
            'timingHandlesEndBoundsAndRestartPolicies', pair(clock, 'timelinebegin="onStart"', 'timelinebegin="onLoad"'),
            pair(neutral.replace('begin="0s"', 'begin="@"'), '0s', '1s'))
    need([r['id'] for r in rows] == IDS and len(shots) == 4 * len(rows), 'Missing runtime role')
    return rows, shots


def observe(kind, browser, native):
    """Report separate signals, never treat two absent drawings as a match."""
    def delta(a, b):
        return int(np.count_nonzero(np.any(a != b, axis=2)))

    a, b, x, y = browser
    p, q, u, v = native
    visible = all(np.any(img[:, :, 3]) for img in browser + native)
    browser_signal = delta(a, b)
    native_signal = delta(p, q)
    control = delta(x, y)
    native_control = delta(u, v)
    control_errors = [delta(x, u), delta(y, v)]
    same_input = [delta(a, p), delta(b, q)]
    errors = same_input
    if kind == 'equivalent':
        errors = [delta(x, p), delta(y, q)]
        valid = control > 0 and native_signal > 0
    elif kind == 'geometry':
        # The curved pair has no browser contrast. Require a matching
        # default, changing native ink, and matching straight controls.
        errors = [same_input[0]]
        valid = control == 0 and native_signal > 0 and delta(p, u) > 0 and delta(q, v) > 0
    elif kind in ('alternative', 'inert'):
        valid = control > 0 and native_signal == 0
        if kind == 'inert':
            valid = valid and delta(p, u) == 0
    else:
        raise ValueError(f'Unknown runtime check {kind}')
    # Require the native positive control to work independently of the browser.
    # This signal never substitutes for the pixel comparison across engines.
    response = visible and valid and browser_signal == 0 and bool(control) == bool(native_control)
    if kind == 'equivalent':
        response = response and delta(p, u) == delta(q, v) == 0
    passed = response and not any(errors + control_errors)
    return dict(passed=bool(passed), response=bool(response), visible=bool(visible), originalBrowser=browser_signal,
                nativeChange=native_signal, controlChange=control, nativeControlChange=native_control,
                controlErrors=control_errors,
                subjectErrors=same_input, comparisonErrors=errors)


def specification(shots, engine):
    requests = [dict(s, key=sha256(json.dumps(s, sort_keys=True).encode()).hexdigest()) for s in shots]
    need(len({r['key'] for r in requests}) == len(shots), 'Duplicate runtime key')
    return dict(browser=engine, requests=requests)


def validate(rows, units, ids):
    need(ids == IDS and [row['id'] for row in rows] == ids, 'Incorrect runtime assignment')
    for row in rows:
        need(row['test'] in units, 'Missing runtime assertion ' + row['test'])


def score(frame):
    rows, shots = plan()
    for row in rows:
        for scale in (1, 2):
            def images(kind):
                return [frame(kind, f"proof-{row['id']:03d}-{letter}@{scale}x.png", scale)
                        for letter in 'abxy']
            row[f'{scale}x'] = observe(row['kind'], images('chromium'), images('swift'))
        row['passed'] = row['1x']['passed'] and row['2x']['passed']
        row['response'] = row['1x']['response'] and row['2x']['response']
    return rows, dict(frames=len(shots) * 2, total=len(rows), passed=sum(r['passed'] for r in rows),
                      failed=[r['id'] for r in rows if not r['passed']],
                      response_failed=[r['id'] for r in rows if not r['response']])


def capture(verifier, out, tmp, engine, executable, units, snapshot, same_image):
    rows, shots = plan()
    validate(rows, units, IDS)
    spec = specification(shots, engine)
    for folder in (out, tmp):
        snapshot(verifier, executable, folder, shots)
        dest = folder / 'chromium'
        dest.mkdir()
        verifier.dump(folder / 'input.json', spec)
        verifier.run(['node', HERE / 'origin.cjs', folder / 'input.json', dest])
        for r in spec['requests']:
            for scale in (1, 2):
                suffix = f'@{scale}x.png'
                (dest / (r['key'] + suffix)).rename(dest / (r['name'] + suffix))

    def frame(kind, name, scale):
        same_image(out / kind / name, tmp / kind / name, (100 * scale, 100 * scale))
        return verifier.pixels(out / kind / name)

    rows, stats = score(frame)
    verifier.dump(out / 'observations.json', rows)
    return stats
