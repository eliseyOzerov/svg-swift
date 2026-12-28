"""Independent iPhone captures. Never convert a native check to a strict pass."""
from collections import Counter
import argparse
import json
from pathlib import Path
import tempfile

import behavior
import bitmaps
import blur
import events
from checks import need
from iOS.capture import capture
from repeat import read, same_image, sources, verify_indices
from run import HERE, REPO, VERIFIER, PIN
import runtime
from mobile_controls import ACCESS, actions, index, metadata_probes, visual_response
from tiled import prepare, compare, statistics
import verify as v


def requests(source):
    strict = verify_indices(source)
    need(Path(v.__file__).resolve() == VERIFIER/'source/verify.py', 'Verifier import mismatch')
    ref = VERIFIER/'reference'
    need(v.sha(ref/'manifest.json') == PIN == strict['reference'], 'Frozen reference changed')
    need(v.revision(REPO) == strict['swift'] and sources(HERE) == strict['verifier_files'],
         'Package or verifier changed since strict run')
    frozen = v.inputs()
    need(v.verify_reference(ref, frozen) == strict['browser'], 'Browser drift')
    batches, selected = prepare(source, frozen)
    rows = {r['id']: r for r in read(source/'cases.json')}
    probes = behavior.make_probes(rows)
    need(probes == [p for p in read(source/'native-inputs.json') if p['kind'] not in ('model', 'semantic')],
         'Mobile probe inputs changed')
    need(len(probes) == 141 and len(ACCESS) == 49, 'Mobile controls incomplete')
    probes.extend(metadata_probes(frozen))
    shots = []
    for group in ('frozen', 'extra', 'controls', 'variants', 'runtime'):
        shots.extend(dict(shot, group=group) for shot in read(source/group/'shots.json'))
    need(len(shots) == 2351, 'Expected 4,702 frames')
    controls = bitmaps.shots()
    need(read(source/'bitmaps/shots.json') == controls, 'Bitmap controls changed')
    shots.extend(dict(shot, group='bitmaps') for shot in controls)
    stress, sheets, anchors = blur.plan(frozen)
    need(not selected.keys() & {s['name'] for s in stress}, 'Duplicate blur filename')
    plan = dict(shots=shots, probes=probes, batches=batches + sheets, events=events.fixtures())
    return strict, selected, plan, (stress, sheets, anchors)


def visual_pairs(source, out, selected):
    """Measure each discriminating pair where Chromium originally drew it."""
    rows = []
    for name, info in selected.items():
        if info['case'] is None or not name.endswith('-a'):
            continue
        folder = info['folder']
        other = selected.get(name[:-1]+'b')
        need(other and other['folder'] == folder and other['case'] == info['case'],
             'Unpaired visual check '+name)
        reference = VERIFIER/'reference' if folder == 'frozen' else source/folder/'chromium'
        for scale in (1, 2):
            names = [name[:-1] + f'{side}@{scale}x.png' for side in 'ab']
            browser = [v.pixels(reference/file) for file in names]
            native = [v.pixels(out/'positioned'/file) for file in names]
            result = visual_response(browser, native, scale)
            rows.append(dict(case=info['case'], name=name[:-2], scale=scale, **result))
    need(len(rows) == 2 * (268 + 268 + 67), 'Incomplete phone visual responses')
    return rows


def score(plan, selected, source, out):
    measured = actions(plan['probes'], read(out/'actions.json'), read(source/'extra/behavior.json'))
    v.dump(out/'controls.json', measured)
    frames = []
    for shot in plan['shots']:
        group, name = shot['group'], shot['name']
        root = VERIFIER/'reference' if group == 'frozen' else source/group/'chromium'
        case = selected.get(name, {}).get('case')
        for s in [1, 2]:
            file = f'{name}@{s}x.png'
            phone = v.pixels(out/group/file)
            need(phone.shape == (s*shot['h'], s*shot['w'], 4), 'Unexpected dimensions '+file)
            row = dict(file=file, group=group, case=case, scale=s)
            for key, path in [('mac', source/group/'swift'), ('chromium', root)]:
                target = v.pixels(path/file)
                row[key] = dict(absolute=int(abs(target-phone).sum()), **v.metric(target, phone)[0])
            frames.append(row)
    v.dump(out/'frames.json', frames)

    def runtime_frame(kind, name, scale):
        path = source/'runtime'/kind if kind == 'chromium' else out/'runtime'
        return v.pixels(path/name)

    results, runtime_stats = runtime.score(runtime_frame)
    v.dump(out/'runtime.json', results)
    stats = dict(frames=len(frames), runtime=runtime_stats,
                 controls=Counter(x['kind'] for x in measured.values()),
                 failed=sorted(int(i) for i, x in measured.items() if x['passed'] is False),
                 skipped=sorted(int(i) for i, x in measured.items() if x['passed'] is None))
    samples = [x for x in frames if x['group'] == 'bitmaps']
    need(len(samples) == 120, 'Incomplete phone bitmap controls')
    stats['bitmaps'] = dict(frames=len(samples),
                            failed=[x['file'] for x in samples if x['chromium']['changed']])
    steps, clicks = events.measure(out/'events', out/'browser-events', plan['events'])
    v.dump(out/'event-frames.json', steps)
    stats['events'] = dict(frames=len(steps), clicks_per_scale=clicks, fixtures=len(plan['events']),
                           failed=[x['file'] for x in steps if x['changed']])
    ids = {x['case'] for x in frames if x['case'] is not None}
    need(len(ids) == 268, 'Incomplete visual comparison')
    for key in ('mac', 'chromium'):
        bad = [x for x in frames if x[key]['changed']]
        affected = sorted({x['case'] for x in bad if x['case'] is not None})
        stats[key] = dict(mismatched=len(bad), affected=affected, exact=len(ids)-len(affected),
                          pixels=sum(x[key]['changed'] for x in bad),
                          absolute=sum(x[key]['absolute'] for x in bad))
    positioned = compare(source, out / 'positioned', selected)
    v.dump(out/'positioned.json', positioned)
    responses = visual_pairs(source, out, selected)
    v.dump(out/'visual-responses.json', responses)
    need({r['case'] for r in responses} == ids, 'Missing phone visual response')
    failed = {r['case'] for r in responses if not r['observed']}
    stats['visual_response'] = dict(
        pairs=len(responses)//2, failed=sorted(failed),
        sampled=sum(r['interior']['sampled'] for r in responses),
        different=sum(r['interior']['different'] for r in responses))
    evidence = index(read(source/'cases.json'), measured, results, frames, positioned)
    for row in evidence:
        if row['kind'] == 'visual':
            row['observed'] = row['id'] not in failed
    v.dump(out/'index.json', evidence)
    stats['indexed'] = len(evidence)
    cases = [row for row in positioned if row['case'] is not None]
    stats['positioned'] = dict(
        visual=statistics([row for row in cases if not row['equivalent']]),
        with_equivalents=statistics(cases),
        gallery=statistics([row for row in positioned if row['case'] is None]))
    return stats


def audit(first, second):
    need(first.resolve() != second.resolve(), 'Supply two independent iPhone runs')
    for filename in ['plan.json', 'actions.json', 'controls.json', 'index.json', 'frames.json', 'positioned.json',
                     'runtime.json', 'visual-responses.json', 'event-frames.json', 'blur-frames.json', 'summary.json']:
        need(read(first/filename) == read(second/filename), 'iPhone evidence changed '+filename)
    plan = read(first/'plan.json')
    count = 0
    for shot in plan['shots']:
        for scale in [1, 2]:
            path = Path(shot['group']) / f"{shot['name']}@{scale}x.png"
            same_image(first/path, second/path, (shot['w']*scale, shot['h']*scale))
            count += 1
    need(count == 4822 and len(plan['probes']) == 145, 'Incomplete iPhone repeat')
    placed = blurred = 0
    for batch in plan['batches']:
        for shot in batch:
            for scale in [1, 2]:
                path = Path('positioned') / f"{shot['name']}@{scale}x.png"
                same_image(first/path, second/path, (shot['w']*scale, shot['h']*scale))
                if shot['fixture'] == 'blur':
                    reference = Path('browser-blur') / path.name
                    same_image(first/reference, second/reference, (shot['w']*scale, shot['h']*scale))
                    blurred += 1
                else:
                    placed += 1
    need(placed == 3662 and blurred == 576, 'Incomplete positioned or blur repeat')
    need(plan['events'] == events.fixtures(), 'Event plan changed')
    animated = events.compare_repeat(first/'events', second/'events', plan['events'])
    web = events.compare_repeat(first/'browser-events', second/'browser-events', plan['events'])
    return dict(identicalFrames=count, positionedFrames=placed, stablePairs=len(plan['probes']),
                blurFrames=blurred, browserBlurFrames=blurred,
                triggeredFrames=animated, browserTriggeredFrames=web)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--compare', type=Path, help='Previous independent iPhone evidence')
    args = parser.parse_args()
    source = args.source.resolve()
    strict, selected, plan, (stress, sheets, anchors) = requests(source)
    out = Path(tempfile.mkdtemp(prefix='iphone-', dir=REPO/'.build/verification'))
    print('iPhone evidence', out, flush=True)
    v.dump(out/'plan.json', plan)
    v.dump(out/'event-inputs.json', plan['events'])
    events.capture_browser(out/'event-inputs.json', out/'browser-events', strict['browser'])
    blur.browser(out/'browser-blur', stress, sheets, strict['browser'])
    platform = capture(REPO, out, plan)
    stats = score(plan, selected, source, out)
    rows = blur.measure(stress, anchors, out/'browser-blur', out/'positioned', VERIFIER/'reference')
    need(len(rows) == 576 and sum(bool(r['frozen']) for r in rows) == 4, 'Incomplete phone blur controls')
    v.dump(out/'blur-frames.json', rows)
    stats['blur'] = dict(frames=len(rows), failed=[r['file'] for r in rows if r['changed']])
    need(v.revision(REPO) == strict['swift'] and sources(HERE) == strict['verifier_files']
         and v.sha(VERIFIER/'reference/manifest.json') == PIN, 'Changed during phone capture')
    v.dump(out/'summary.json', dict(platform=platform, swift=strict['swift'], reference=PIN,
                                    verifier_files=strict['verifier_files'], **stats))
    print(json.dumps(stats))
    if args.compare:
        comparison = audit(args.compare.resolve(), out)
        v.dump(out/'repeat.json', comparison)
        print(json.dumps(comparison))
    # Keep visual differences visible, including the original placement offsets.
    # This additional gate covers control delivery, not macOS pixel equivalence.
    if (stats['failed'] or stats['bitmaps']['failed'] or stats['blur']['failed']
            or stats['visual_response']['failed'] or stats['visual_response']['different']
            or stats['runtime']['response_failed']
            or stats['events']['failed'] or stats['skipped']):
        raise SystemExit(1)


if __name__ == '__main__':
    main()
