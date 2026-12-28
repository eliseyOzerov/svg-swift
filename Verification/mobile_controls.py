"""Evaluate recorded iPhone controls and rendering without loading a browser."""
import numpy as np
from checks import compare_effects, interiors, need


# A native field or search result measured on a mounted control, with the
# expected value on each side. Descriptions do not imply an editor, installed
# keyboard shortcut, live announcement or system drag payload.
ACCESS = {
    'activedescendant': ('rotor.Active item', 'first', 'second'),
    'atomic': ('detail.Read entire region', 'No', 'Yes'),
    'autocomplete': ('detail.Autocomplete', 'Off', 'Inline and list'),
    'busy': ('detail.Busy', 'No', 'Yes'),
    'checked': ('value', 'Off', 'On'),
    'colcount': ('columns', '2', '5'),
    'colindex': ('col', '1', '2'),
    'colspan': ('colspan', '1', '2'),
    'controls': ('rotor.Controls', 'first', 'second'),
    'current': ('detail.Current', None, 'Page'),
    'describedby': ('hint', 'First', 'Second'),
    'details': ('rotor.Details', 'first', 'second'),
    'disabled': ('disabled', 'false', 'true'),
    'dropeffect': ('detail.Drop effect', 'None', 'Copy'),
    'errormessage': ('rotor.Error message', 'first', 'second'),
    'expanded': ('expanded', 'false', 'true'),
    'flowto': ('rotor.Next items', 'first', 'second'),
    'grabbed': ('detail.Grabbed', 'No', 'Yes'),
    'haspopup': ('detail.Popup', 'None', 'Menu'),
    'hidden': ('visible', 'true', 'false'),
    'invalid': ('detail.Invalid', 'No', 'Yes'),
    'keyshortcuts': ('detail.Keyboard shortcuts', 'Alt+A', 'Alt+B'),
    'label': ('label', 'First', 'Second'),
    'labelledby': ('label', 'First', 'Second'),
    'level': ('level', '1', '3'),
    'live': ('detail.Live region', 'Polite', 'Assertive'),
    'modal': ('modal', 'false', 'true'),
    'multiline': ('detail.Multiple lines', 'No', 'Yes'),
    'multiselectable': ('detail.Multiple selection', 'No', 'Yes'),
    'orientation': ('detail.Orientation', 'Vertical', 'Horizontal'),
    'owns': ('rotor.Owned items', 'first', 'second'),
    'placeholder': ('label', 'Name', 'Surname'),
    'posinset': ('detail.Position', '1', '2'),
    'pressed': ('value', 'Off', 'On'),
    'readonly': ('detail.Read only', 'No', 'Yes'),
    'relevant': ('detail.Relevant changes', 'Additions', 'Removals'),
    'required': ('detail.Required', 'No', 'Yes'),
    'roledescription': ('detail.Role', 'Play', 'Stop'),
    'rowcount': ('rows', '2', '5'),
    'rowindex': ('row', '1', '2'),
    'rowspan': ('rowspan', '1', '2'),
    'selected': ('selected', 'false', 'true'),
    'setsize': ('detail.Items', '2', '5'),
    'sort': ('detail.Sort order', 'Ascending', 'Descending'),
    'valuemax': ('detail.Maximum', '100', '150'),
    'valuemin': ('detail.Minimum', '0', '10'),
    'valuenow': ('value', '20', '60'),
    'valuetext': ('value', 'Low', 'High'),
    'role': ('toggle', 'false', 'true'),
}


METADATA = {86: '<desc>', 176: 'lang', 202: '<metadata>', 392: '<title>'}


def metadata_probes(frozen):
    by_name = {s['name']: s['svg'] for s in frozen}
    return [dict(id=i, name=name, kind='metadata', a=by_name[f'row-{i:03d}-a'], b=by_name[f'row-{i:03d}-b'])
            for i, name in METADATA.items()]


def accessibility(name, controls):
    key = name.removeprefix('aria-')
    field, first, second = ACCESS[key]
    values = [item.get(field) for item in controls]
    target = ['true', 'true']
    if key in ('rowcount', 'colcount'):
        target = ['false', 'false']  # A data table exposes its children.
    if key == 'hidden':
        target[1] = 'false'
    ok = values == [first, second] and [item.get('visible') for item in controls] == target
    if key in ('checked', 'pressed'):
        ok &= all(item.get('toggle') == 'true' for item in controls)
        ok &= [item.get('selected') for item in controls] == ['false', 'true']
    if key == 'disabled':
        ok &= [item.get('enabled') for item in controls] == ['true', 'false']
    if key == 'level':
        ok &= all(item.get('header') == 'true' for item in controls)
    if key == 'activedescendant':
        ok &= [item.get('value') for item in controls] == ['First', 'Second']
    if key == 'role':
        ok &= all(item.get('button') == 'true' for item in controls)
    kind = 'detail' if field.startswith('detail.') else 'rotor' if field.startswith('rotor.') else 'property'
    return dict(passed=ok, kind=kind, field=field, values=values, expected=[first, second])


def actions(probes, observed, browser):
    need(len(probes) == len(observed) and {str(p['id']) for p in probes} == observed.keys(), 'Incomplete phone actions')
    result = {}
    for p in probes:
        name, kind, key = p['name'], p['kind'], str(p['id'])
        pair = observed[key]
        need(len(pair) == 2 and all(x['defaultURLs'] == [] for x in pair), 'Unexpected URL action '+key)
        ax = [x['access'] for x in pair]
        if kind == 'metadata':
            expected = [['en'], ['fr']] if name == 'lang' else [[], ['abc']]
            values = [x['metadata'] for x in pair]
            entry = dict(kind=kind, passed=values == expected, values=values, expected=expected)
        elif kind == 'accessibility':
            entry = accessibility(name, ax)
        elif kind in ('hit', 'link'):
            web = browser[key]
            need(len(web) == 2, 'Incomplete browser link pair '+key)
            ok = all(x[side] == y[ref] for x, y in zip(pair, web)
                     for side, ref in [('center', 'center'), ('edge', 'outside')])
            expected = [['same context'] * len(x['center']) for x in web]
            if name == 'download':
                expected = [['export '+x['policy']] for x in web]
            if name == 'target':
                expected = [[x['policy']] for x in web]
            if name == 'hreflang':
                ok &= all(x['languages'] == [y['policy']] and x['access'].get('language') == y['policy']
                          for x, y in zip(pair, web))
            else:
                ok &= all(x['languages'] == [''] * len(x['center']) for x in pair)
            if name == 'xlink:title':
                ok &= all(x['access'].get('linkLabel') == y['policy'] for x, y in zip(pair, web))
            ok &= [x['intents'] for x in pair] == expected
            private = name in ('ping', 'referrerpolicy', 'rel')
            entry = dict(kind='private link' if private else kind, passed=ok)
        elif kind in ('event', 'script', 'view'):
            # These are tap and paint controls only. No claim of delivering
            # browser-only events such as print, pagehide or storage.
            after = ['255,0,0,255', '0,255,0,255' if kind == 'view' else '255,0,0,255']
            ok = all(x['before'] == '255,0,0,255' and not x['center'] and not x['edge']
                     and not x['intents'] and not x['languages']
                     and x['taps'] == (['Rect 1'] if kind == 'view' else ['target']) for x in pair)
            entry = dict(kind='view' if kind == 'view' else 'script off',
                         passed=ok and [x['after'] for x in pair] == after)
        elif kind == 'focus':
            field = 'preferred' if name == 'autofocus' else 'focusable'
            entry = dict(kind='focus preference', field=field,
                         passed=[item.get(field) for item in ax] == ['false', 'true'])
        else:
            need(kind == 'cursor', 'Unknown mobile control '+name)
            values = [item.get('cursor') for item in ax]
            ok = values == ['system', 'custom'] and all(item.get('outsideCursor') == 'system' for item in ax)
            entry = dict(kind='pointer style', passed=ok, values=values)
        result[key] = dict(name=name, **entry)
    return result


def visual_response(browser, native, scale):
    """Distinguish both states even when glyph edges differ. Keep exact pixels separate."""
    effect = compare_effects(browser, native)

    def distance(x, y):
        return int(np.abs(np.subtract(x, y, dtype=np.int16)).sum())

    matched = [distance(browser[i], native[i]) for i in (0, 1)]
    swapped = [distance(browser[i], native[1-i]) for i in (0, 1)]
    # Both diagonals must win independently. Two identical, reversed or
    # unrelated effects cannot pass by changing an arbitrary number of pixels.
    overlap = effect['matching'] + effect['differing']
    return dict(observed=overlap > 0 and max(matched) < min(swapped), matched=matched,
                swapped=swapped, effect=effect, interior=interiors(browser, native, scale))


def index(cases, measured, runtime, frames, positioned):
    """Cover every source ID once. Do not equate any diagnostic with conformance."""
    records = {}

    def record(number, kind, **fields):
        need(number not in records, 'Overlapping iPhone checks '+str(number))
        records[number] = dict(kind=kind, **fields)

    for key, entry in measured.items():
        record(int(key), entry['kind'], observed=entry['passed'])
    for row in runtime:
        record(row['id'], 'runtime', diagnostic=row['kind'], exact=row['passed'], observed=row['response'],
               nativeChange=[row[scale]['nativeChange'] for scale in ('1x', '2x')],
               browserChange=[row[scale]['originalBrowser'] for scale in ('1x', '2x')])

    def differences(items, metric):
        result = {}
        for item in items:
            if item['case'] is None:
                continue
            group = result.setdefault(item['case'], {})
            scale = item['scale']
            group[scale] = group.get(scale, 0) + metric(item)
        need(all(set(v) == {1, 2} for v in result.values()), 'Missing iPhone scale')
        return {key: [v[1], v[2]] for key, v in result.items()}

    isolated = differences(frames, lambda r: r['chromium']['changed'])
    placed = differences(positioned, lambda r: r['changed'])
    need(isolated.keys() == placed.keys(), 'Missing iPhone positions')
    for number, errors in isolated.items():
        record(number, 'visual', isolated=errors, positioned=placed[number])
    numbers = {row['id'] for row in cases}
    need(len(cases) == 425 and numbers == records.keys() == set(range(1, 426)),
         'Incomplete iPhone index')
    return [dict(id=row['id'], name=row['name'], strict=row['status'], **records[row['id']])
            for row in sorted(cases, key=lambda x: x['id'])]
