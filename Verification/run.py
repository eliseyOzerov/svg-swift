"""Run all roles against the existing frozen verifier and independent controls."""
import csv
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from PIL import Image
import behavior
import bitmaps
import controls
import svg_diagnostics as diagnostics
import variants
import visual
import report
import repeat as repeat_audit
import runtime
from checks import classify_effect, compare_effects, control_result, evaluate, interiors, need, swiftui_controls

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
VERIFIER = Path(os.environ.get('SWIFTSVG_VERIFIER',Path.home()/'Documents/ChatGPT/Studio/SwiftSVGVerifier')).resolve()
PIN = 'ef4869135bce53a7b08b8237215cb0b63bebcbfd347ef29140b4a95dee45259d'
sys.path.insert(0,str(VERIFIER/'source'))


def read(path):
    return json.loads(path.read_text())


def shot_ids(shots):
    return {f"{r['name']}@{s}x.png" for r in shots for s in (1,2)}


def native_capture(v, exe, folder, shots):
    (folder/'swift').mkdir(parents=True)
    v.dump(folder/'shots.json',shots)
    v.run([exe,folder,1,2])
    need(read(folder/'errors.json')==[], 'SwiftUI rendering errors')
    need({f.name for f in (folder/'swift').glob('*.png')}==shot_ids(shots),'Incomplete SwiftUI captures')


def chromium(v, folder, shots, engine):
    v.run(['node',v.SRC/'browser.cjs',folder,1,2])
    need(read(folder/'browser.json')==engine,'Browser version drift')
    dest = folder/'chromium'
    dest.mkdir()
    seen=set()
    for s in (1,2):
        positions={}
        for tile in read(folder/f'tiles-{s}.json'):
            n=f"{tile['name']}@{s}x.png"
            need(n not in seen and tile['w']==tile['h']==100,'Invalid browser tile')
            seen.add(n)
            pos=(tile['x'],tile['y'])
            need(positions.setdefault(tile['name'][:-1],pos)==pos,'A/B surface coordinates differ')
            x,y=s*tile['x'],s*tile['y']
            with Image.open(folder/tile['file']) as image:
                need(image.size==(960*s,600*s),'Wrong browser viewport')
                image.crop((x,y,x+100*s,y+100*s)).save(dest/n)
    need(seen==shot_ids(shots),'Incomplete browser capture')


def repeat_pixel_check(v,root,repeat,n,scale):
    with Image.open(root/n) as x,Image.open(repeat/root.name/n) as y:
        need(x.size==y.size==(100*scale,100*scale) and v.fileid(x)==v.fileid(y),'Unstable '+n)


def images(v, name, reference, native, repeat=None):
    data=dict(contrast=[],changed=[],peak=0,nativeContrast=[],effects=[],interiors=[])
    for s in (1,2):
        files=[f'{name}-{side}@{s}x.png' for side in ('a','b')]
        browser,swift=([v.pixels(root/n) for n in files] for root in (reference,native))
        data['contrast'].append(v.metric(*browser)[0]['changed'])
        data['nativeContrast'].append(v.metric(*swift)[0]['changed'])
        effect=compare_effects(browser,swift)
        shared=effect['matching']+effect['differing']
        need(effect['browserOnly']+shared==data['contrast'][-1] and
             effect['swiftOnly']+shared==data['nativeContrast'][-1], 'Inconsistent contrast '+name)
        data['effects'].append(effect)
        data['interiors'].append(interiors(browser,swift,s))
        for n,a,b in zip(files,browser,swift):
            if repeat:
                for root in (reference,native):
                    repeat_pixel_check(v,root,repeat,n,s)
            metric,_=v.metric(a,b)
            data['changed'].append(metric['changed'])
            data['peak']=max(data['peak'],metric['max'])
    data['effect']=classify_effect(data)
    return data


def compare_controls(v,dest,repeat,examples):
    results={}
    for i,c in examples.items():
        name=f'test-{i:03d}'
        d=images(v,name,dest/'chromium',dest/'swift',repeat)
        d.update(description=c.description,capture=i,browserReference=[],nativeReference=[])
        if len(c.variants)==4:
            for root,key in [(dest/'chromium','browserReference'),(dest/'swift','nativeReference')]:
                for s in (1,2):
                    for side,expected in zip('ab','xy'):
                        n=f'{name}-{expected}@{s}x.png'
                        repeat_pixel_check(v,root,repeat,n,s)
                        metric,_=v.metric(v.pixels(root/f'{name}-{side}@{s}x.png'),v.pixels(root/n))
                        d[key].append(metric['changed'])
        need(control_result(d)!='Invalid reference',f'Chromium disagrees with control drawing {i}')
        need(all(d['contrast']),f'Non-discriminating focused or additional pair {i}')
        results[i]=d
    return results


def focused(v,out,tmp,engine,snapshot,folder_name,examples):
    shots=controls.shots(examples)
    dest,repeat=out/folder_name,tmp/folder_name
    for folder in (dest,repeat):
        native_capture(v,snapshot,folder,shots)
        chromium(v,folder,shots,engine)
    return compare_controls(v,dest,repeat,examples),2*len(shots)


def library_link(bin_dir):
    """SwiftPM can emit an archive, one relocatable object, or per-source objects."""
    if (bin_dir / 'libSwiftSVG.a').is_file():
        return ['-I', bin_dir, '-L', bin_dir, '-lSwiftSVG']
    if (bin_dir / 'SwiftSVG.o').is_file() and (bin_dir / 'SwiftSVG.swiftmodule').exists():
        return ['-I', bin_dir, bin_dir / 'SwiftSVG.o']
    objects = sorted((bin_dir / 'SwiftSVG.build').glob('*.swift.o'))
    need(objects and (bin_dir / 'Modules').is_dir(), 'Missing SwiftSVG build products')
    return ['-I', bin_dir / 'Modules', *objects]


def compile_probes(v, tmp):
    build = tmp/'package'
    v.run(['bash',v.SRC/'build.sh',REPO,build])
    tests=subprocess.run(['swift','test','-j','2'],cwd=build,
        env=dict(os.environ,CLANG_MODULE_CACHE_PATH=str(build/'clang')),
        stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    if tests.returncode:
        print(tests.stdout[-3000:],file=sys.stderr)
        raise ValueError('Package tests failed')
    bin_dir=Path((build/'binpath').read_text().strip())
    native=bin_dir/'native'
    link=library_link(bin_dir)
    v.run(['swiftc','-parse-as-library','-module-cache-path',build/'clang',*link,HERE/'Native.swift','-o',native])
    return bin_dir/'Snapshot',native,tests.stdout,v.revision(build)


def baseline(v,out,tmp,ref,engine,shots,binaries):
    snapshot,_,tests,revision=binaries
    dest=out/'frozen'
    native_capture(v,snapshot,dest,shots)
    native_capture(v,snapshot,tmp/'repeat',shots)
    summary=v.conclude(dest,ref,tmp/'repeat',engine,shots,tests,revision)
    need(summary['reference']==PIN and summary['frames']==2002, 'Unexpected reference or frame count')
    return dest,summary


def supplemental(v,out,tmp,engine,binaries,rows):
    snapshot,native,_,_=binaries
    pairs=visual.pairs()
    shots=visual.shots()
    actions=behavior.make_probes(rows)
    semantics=list(behavior.semantic_probes(rows,pairs))
    inputs=actions+[p for p in semantics if p['kind']=='semantic']
    probes={p['id']:p for p in actions+semantics}
    need(len(probes)==len(actions)+len(semantics),'Duplicate behavior probe')
    need(len({(p['a'],p['b']) for p in probes.values()})==len(probes),'Duplicate behavior inputs')
    dest,repeat=out/'extra',tmp/'extra'
    v.dump(out/'inputs.json',inputs)
    v.dump(out/'native-inputs.json',actions+semantics)
    for folder in (dest,repeat):
        native_capture(v,snapshot,folder,shots)
        chromium(v,folder,shots,engine)
        v.run([native,out/'native-inputs.json',folder/'native.json'])
        v.run(['node',HERE/'browser.cjs',out/'inputs.json',folder/'behavior.json'])
    for filename in ['native.json','behavior.json']:
        need(read(dest/filename)==read(repeat/filename),'Unstable '+filename)
    browser=read(dest/'behavior.json')
    observed=read(dest/'native.json')
    methods=browser.pop('methods')
    need(set(methods)=={str(p['id']) for p in inputs if p['kind']=='event'}, 'Missing event method')
    for i,method in methods.items():
        probes[int(i)]['browserMethod']=method
    need(set(browser)=={str(p['id']) for p in inputs}|{'version'}, 'Missing browser input')
    control_keys={'controls','inputControls','hitControls','tapControl','hoverControls',
                  'axControls','focusControls','dropControls'}
    need(set(observed)=={str(i) for i in probes}|control_keys, 'Missing native input')
    need([o['activation'] for o in observed['hitControls']]==[['back'],['front']] and
         [o['outside'] for o in observed['hitControls']]==[['back'],['back']], 'Overlapping SwiftUI controls failed')
    calibration=swiftui_controls(observed)
    for p in inputs:
        if p['name'] in calibration:
            p['gestureCalibration']=calibration[p['name']]
    need([o['delivery'] for o in observed['inputControls']]==
         ['keyDown','keyUp','focus','scroll wheel','resize','mouseMoved','mouseEntered',
          'mouseExited','double click','drag gesture only','drop','drag exited'],'Offscreen delivery controls failed')
    need(browser['version']==engine['version'], 'Interaction browser version changed')
    need(all(browser[i]==['rgb(255, 0, 0)','rgb(0, 255, 0)'] for i in ('212','217','233','243','266','268','283'))
         and [side['center'] for side in browser['302']]==[['#back'],['#front']]
         and browser['377']==['','target'] and browser['328'][0]!=browser['328'][1], 'Browser controls failed')
    need(observed['controls'][2]['color']=='lime','Offscreen color control failed')
    for p in inputs:
        if 'policy' in p:
            need([s.get('policy') for s in browser[str(p['id'])]]==p['values'],'Browser link control failed '+p['name'])
        if p.get('scope')=='drag':
            need(browser[str(p['id'])]==['rgb(255, 0, 0)','rgb(0, 255, 0)'],'Drag control failed '+p['name'])
        if p['kind'] in ('event','script'):
            need(observed[str(p['id'])][0]['color']=='red','Missing native red control '+str(p['id']))
    extras = {i:dict(images(v,f'extra-{i:03d}',dest/'chromium',dest/'swift',repeat),description=pairs[i][0])
              for i in pairs}
    return extras,probes,browser,observed


def main():
    import verify as v
    need(Path(v.__file__).resolve()==VERIFIER/'source/verify.py','Verifier import mismatch')
    source_files=repeat_audit.sources(HERE)
    if subprocess.run([sys.executable,'-B',HERE/'test_checks.py']).returncode:
        raise ValueError('Verifier self-tests failed')
    ref=VERIFIER/'reference'
    need(v.sha(ref/'manifest.json')==PIN,'Frozen reference changed')
    shots=v.inputs()
    engine=v.verify_reference(ref,shots)
    work=REPO/'.build'/'verification'
    work.mkdir(parents=True,exist_ok=True)
    out=Path(tempfile.mkdtemp(prefix='run-',dir=work))
    print('Evidence',out,flush=True)
    with tempfile.TemporaryDirectory(prefix='SwiftSVGChecks-') as d:
        tmp=Path(d)
        binaries=compile_probes(v,tmp)
        dest,summary=baseline(v,out,tmp,ref,engine,shots,binaries)
        with (dest/'entries.csv').open(encoding='utf-8-sig') as file:
            entries=list(csv.DictReader(file))
        rows={int(r['id']):r for r in entries}
        need(len(rows)==len(entries)==425,'Incorrect role count')
        units=set(read(dest/'unit-tests.json')['names'])
        scaled=runtime.scale_tests(binaries[2])
        v.dump(out/'scale-tests.json',scaled)
        frozen={i:images(v,f'row-{i:03d}',ref,dest/'swift') for i in rows}
        extras,probes,browser,native=supplemental(v,out,tmp,engine,binaries,rows)
        controls_by_id,control_frames=focused(v,out,tmp,engine,binaries[0],'controls',controls.examples())
        more,variant_frames=focused(v,out,tmp,engine,binaries[0],'variants',variants.examples())
        runtime_checks=runtime.capture(v,out/'runtime',tmp/'runtime',engine,binaries[0],units|set(scaled),
                                       native_capture,repeat_audit.same_image)
        bitmap_checks=bitmaps.capture(v,out/'bitmaps',tmp/'bitmaps',engine,binaries[0],
                                      native_capture,repeat_audit.same_image)
        stats=evaluate(out,rows,units,frozen,extras,probes,browser,native,controls_by_id,more)
        need(v.sha(ref/'manifest.json')==PIN and v.revision(REPO)==summary['swift'] and
             repeat_audit.sources(HERE)==source_files,'Changed during run')
        conflicts=diagnostics.conflicts(shots,ref,v.pixels)
        disabled=diagnostics.scripts(probes,native)
        need(len(disabled)==76, 'Missing inert script or event-handler cases')
        private_links=diagnostics.private_links(probes,native)
        need(private_links==[300,319,322], 'Missing private link controls')
        stats.update(reference_conflicts=conflicts, disabled_script_ids=disabled, private_link_ids=private_links,
                     native_ax_only=diagnostics.ax_only(probes,native,browser),
                     reference=PIN,swift=summary['swift'],browser=engine,unit_tests=summary['unit_tests'],
                     original_gate='fail' if v.strict_failure(summary) else 'pass',
                     original_frames=summary['frames'],supplemental_frames=4*len(extras),
                     control_frames=control_frames,variant_frames=variant_frames,
                     runtime=runtime_checks,runtime_frames=runtime_checks['frames'],
                     bitmaps=bitmap_checks,bitmap_frames=bitmap_checks['frames'],
                     tap_control=native['tapControl'][0]['taps'],
                     gestures=swiftui_controls(native),
                     hit_controls=native['hitControls'],
                     verifier_files=source_files,
                     native_pairs=len(probes),browser_pairs=len(browser)-1)
        v.dump(out/'summary.json',stats)
        repeat_audit.verify_indices(out)
        report.render(out,ref)
        print(json.dumps({k:v for k,v in stats.items() if k not in ('hit_controls','verifier_files','reference_conflicts','disabled_script_ids')},indent=2))
        return int(bool(stats['failed'] or runtime_checks['failed'] or bitmap_checks['failed']) or v.strict_failure(summary))


if __name__=='__main__':
    try:
        sys.exit(main())
    except Exception as error:
        print('Incomplete verification:',error,file=sys.stderr)
        sys.exit(2)
