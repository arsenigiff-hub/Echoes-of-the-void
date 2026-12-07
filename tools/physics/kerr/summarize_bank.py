"""One final byte-level/mask/metadata audit of the completed bank; no tracing."""
from pathlib import Path
import json,hashlib,shutil
import numpy as np
from generate_bank import HERE

def main():
    manifest=json.loads((HERE/'manifest.json').read_text());rows=[];problems=[]
    legacy_status=HERE/'r25_t80/trace_status_u8.bin'
    if not legacy_status.exists() and (HERE.parent/'physics/trace_status_u8.bin').exists():shutil.copyfile(HERE.parent/'physics/trace_status_u8.bin',legacy_status)
    for entry in manifest['banks']:
        if entry['status']!='ready':problems.append(entry['id']+': '+entry['status']);continue
        folder=HERE/entry['id'];p=json.loads((folder/'params.json').read_text());v=json.loads((folder/'validation.json').read_text())
        raw0=(folder/'escape.bin').read_bytes();raw1=(folder/'disk.bin').read_bytes()
        t0=np.frombuffer(raw0,dtype='<f2').reshape(512,768,4).astype(float);t1=np.frombuffer(raw1,dtype='<f2').reshape(512,768,4).astype(float)
        labels=np.fromfile(folder/'trace_status_u8.bin',dtype=np.uint8).reshape(512,768)
        e=t0[...,3]>0;d=t1[...,3]>0
        checks={'finite':bool(np.isfinite(t0).all() and np.isfinite(t1).all()),'binary_masks':bool(np.isin(t0[...,3],[0,1]).all() and np.isin(t1[...,3],[0,1]).all()),'exclusive':bool(not np.any(e&d)),'masked_zero':bool(np.all(t0[~e]==0) and np.all(t1[~d]==0)),'captured_zero':bool(np.all(t0[labels==3]==0) and np.all(t1[labels==3]==0)),'no_invalid_unresolved':bool(not np.any(np.isin(labels,[4,5]))),'file_sizes_correct':len(raw0)==len(raw1)==3145728,'observer_matches_manifest':p['observer_r']==entry['observer_r'] and p['observer_theta_degrees']==entry['observer_theta_degrees']}
        for item,raw in zip(p['files'],(raw0,raw1)):
            if hashlib.sha256(raw).hexdigest()!=item['sha256']:checks['hashes_match']=False
        checks.setdefault('hashes_match',True)
        norm_error=float(np.abs(np.linalg.norm(t0[e,:3],axis=1)-1).max())
        radius=np.linalg.norm(t1[d,:2],axis=1)
        checks['disk_domain_with_fp16_tolerance']=bool(np.all(radius>=p['disk_inner']-.02) and np.all(radius<=p['disk_outer']+.02) and np.all(t1[d,2]>0))
        for key,ok in checks.items():
            if not ok:problems.append(entry['id']+': '+key)
        legacy=entry.get('reused_from') is not None
        ref=v.get('dop853',{})
        count=len(v.get('independent_dop853_samples',[])) if legacy else len(ref.get('samples',[]))
        mismatches=v.get('dop853_classification_mismatches',0) if legacy else ref.get('classification_mismatches',0)
        if mismatches:problems.append(entry['id']+': reference classifications')
        peak=max(v.get('accepted_sampled_constraint_peaks',[1e-4]))
        rows.append({'id':entry['id'],'observer_r':entry['observer_r'],'observer_theta_degrees':entry['observer_theta_degrees'],'checks':checks,'source_ray_count':entry['source_ray_count'],'accepted_constraint_peak_or_bound':peak,'constraint_value_is_bound':legacy or v.get('accepted_constraint_peaks_are_upper_bounds',False),'reference_samples':count,'reference_mismatches':mismatches,'escape_norm_error_fp16':norm_error,'disk_radius_range_fp16':[float(radius.min()),float(radius.max())] if len(radius) else None,'fallback_rays':len(v.get('fallback_indices',[])) if legacy else v.get('fallback_rays',0),'precision_repair_rays':v.get('precision_repair',{}).get('rays',0)})
    report={'passed':len(rows)==35 and not problems,'ready_banks':len(rows),'expected_banks':35,'unique_source_rays_including_reused_legacy':sum(x['source_ray_count'] for x in rows),'reference_samples':sum(x['reference_samples'] for x in rows),'reference_mismatches':sum(x['reference_mismatches'] for x in rows),'max_accepted_constraint_peak_or_bound':max((x['accepted_constraint_peak_or_bound'] for x in rows),default=0),'max_fp16_escape_norm_error':max((x['escape_norm_error_fp16'] for x in rows),default=0),'lut_bytes':len(rows)*2*3145728,'problems':problems,'banks':rows}
    (HERE/'bank_validation.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    lines=['# Kerr multi-observer LUT bank','',f"Ready: {len(rows)}/35. Byte-level audit passed: {report['passed']}.",'','Radii:24,25,32,44,60,82,112M. Inclinations:79,79.5,80,80.5,81deg. Spin0.9; progradeISCO..15M opaque equatorial disk. Observer and reference solver use each bank\'s physical coordinates.','', 'Every new bank traces147456 initial directions: inward face256x256, other faces128x128. Peripheral outputs are upsampled to256 with nearest discrete class and class-matched weighted interpolation; captured/invalid samples never blend into escape/disk values. Reused r25_t80 is the original fully traced256cube,393216directions, with its60-sample validation and Schwarzschild check.','',f"Unique source directions including reused data: {report['unique_source_rays_including_reused_legacy']}. Reference comparisons: {report['reference_samples']}, classification mismatches: {report['reference_mismatches']}.", '', 'Near-critical/constraint-bad rays use DOP853. At large observer radii the relative tolerance is tightened by(25/r)^4 to control cancellation of the r^4 radial potential; minimum5e-14. This changes numerical precision, not equations, capture labels, or the physical observer. Four initial theta80 banks required a bounded repair of explicitly rejected pixels, recorded in precision_repair.json and per-bank validation. Other accepted output pixels were retained.', '', 'The accepted sampled invariant limit is1e-4. Per-bank raw RK4 maxima are BEFORE fallback; they must not be presented as the accepted final errors. Conservative bounds are explicitly flagged in bank_validation.json. Finite output, binary/exclusive masks, exact zero captured/nonmatching RGBA, hashes and observer metadata are independently audited in that report.', '', 'Each folder contains escape.bin,disk.bin,params.json,validation.json and diagnostic trace_status_u8.bin. Atlas768x512 RGBA16F little endian, top-left rows,3145728bytes per image. All70LUTs total210MiB. manifest.json is the routing source; READY means validated. No extrapolation beyond the physical bank grid is justified by these data.', '', 'A bank is a fixed-observer point-ray transfer map. Interpolating observers requires caller-side physical coordinate/constant-of-motion treatment and discrete visibility handling; simply lerping dissimilar masks is not a new null-geodesic solution. No DNGR ray bundles, GRMHD, retarded emission times or arbitrary free-fall observer are supplied. No Godot, canonical files, or original physics directory were changed.', '', '| Bank | Source rays | Invariant peak/bound | Reference samples |', '|---|---:|---:|---:|']
    for row in rows:lines.append(f"| {row['id']} | {row['source_ray_count']} | {row['accepted_constraint_peak_or_bound']:.6g}{' (bound)' if row['constraint_value_is_bound'] else ''} | {row['reference_samples']} |")
    if problems:lines+=['','## Problems',*['- '+x for x in problems]]
    (HERE/'BANK_REPORT.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')
    print(json.dumps({k:v for k,v in report.items() if k!='banks'}))

if __name__=='__main__':main()
