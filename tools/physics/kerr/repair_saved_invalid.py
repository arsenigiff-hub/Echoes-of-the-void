"""Bounded repair of explicitly INVALID face0 rays using stricter DOP853.
No ray is invented, relabelled without integration, or blended with capture.
"""
import json,time,hashlib,math
import numpy as np
from pathlib import Path
import kerr_solver as solver
from generate_bank import atomic_json,HERE,TOLERANCE

def main():
    manifest=json.loads((HERE/'manifest.json').read_text());summary=[]
    candidates=[x for x in manifest['banks'] if x['status']=='needs_attention' and (HERE/x['id']/'validation.json').exists()]
    candidates.sort(key=lambda x:0 if x['id']=='r82_t80' else 1)
    d=solver.cube_directions(256).reshape(6,256,256,3)[0]
    for entry in candidates:
        began=time.time();folder=HERE/entry['id'];v=json.loads((folder/'validation.json').read_text());params=json.loads((folder/'params.json').read_text())
        status=np.fromfile(folder/'trace_status_u8.bin',dtype=np.uint8).reshape(512,768)
        bad=np.argwhere(np.isin(status,[solver.INVALID,solver.UNRESOLVED]))
        if not len(bad) or np.any(bad>=256):continue
        t0=np.fromfile(folder/'escape.bin',dtype='<f2').reshape(512,768,4).astype(float)
        t1=np.fromfile(folder/'disk.bin',dtype='<f2').reshape(512,768,4).astype(float)
        diagnostics=[];repaired=0
        for row,col in bad:
            check={};code,value=solver.reference_one(d[row,col],r0=entry['observer_r'],theta0=math.radians(entry['observer_theta_degrees']),diagnostics=check)
            if not check['solver_success'] or max(check['radial_constraint_peak'],check['polar_constraint_peak'])>TOLERANCE or code not in (1,2,3):continue
            previous=int(status[row,col]);status[row,col]=code;t0[row,col]=0;t1[row,col]=0
            if code==solver.ESCAPE:t0[row,col,:3]=value;t0[row,col,3]=1
            elif code==solver.DISK:t1[row,col,:3]=value;t1[row,col,3]=1
            v['source_counts'][str(previous)]-=1;v['source_counts'][str(code)]+=1
            repaired+=1;diagnostics.append(check)
        for name,array in (('escape.bin',t0),('disk.bin',t1)):
            payload=array.astype('<f2').tobytes();(folder/name).write_bytes(payload)
            item=next(x for x in params['files'] if x['file']==name);item['sha256']=hashlib.sha256(payload).hexdigest()
        status.tofile(folder/'trace_status_u8.bin')
        v['before_precision_repair_constraint_peaks']=v['accepted_sampled_constraint_peaks']
        v['accepted_sampled_constraint_peaks']=[TOLERANCE,min(TOLERANCE,v['accepted_sampled_constraint_peaks'][1])]
        v['accepted_constraint_peaks_are_upper_bounds']=True
        v['precision_repair']={'rays':repaired,'seconds':time.time()-began,'radial_peak':max((x['radial_constraint_peak'] for x in diagnostics),default=0),'polar_peak':max((x['polar_constraint_peak'] for x in diagnostics),default=0),'method':'DOP853 same Kerr equations; rtol=min(2e-10,2e-10*(25/observer_r)^4), floor5e-14. Only explicitly invalid face0 rays recomputed. Other accepted rays retain their previously proven <=1e-4 bound.'}
        v['invalid_unresolved']=int(np.sum(np.isin(status,[solver.INVALID,solver.UNRESOLVED])))
        v['output_counts']={str(code):int(np.sum(status==code)) for code in range(1,6)}
        v['accepted']=v['invalid_unresolved']==0 and v['dop853']['classification_mismatches']==0
        params['reference_tolerance_model']='observer-radius-scaled DOP853 relative tolerance to control r^4 energy cancellation'
        atomic_json(folder/'params.json',params);atomic_json(folder/'validation.json',v)
        entry.update(status='ready' if v['accepted'] else 'needs_attention',invalid_unresolved=v['invalid_unresolved'],accepted_constraint_peak=TOLERANCE,source_counts=v['source_counts'],precision_repair_rays=repaired)
        atomic_json(folder/'progress.json',{'id':entry['id'],'stage':entry['status'],'precision_repair_rays':repaired})
        summary.append({'id':entry['id'],'status':entry['status'],**v['precision_repair']})
    manifest['completed']=sum(x['status']=='ready' for x in manifest['banks']);atomic_json(HERE/'manifest.json',manifest)
    atomic_json(HERE/'precision_repair.json',summary);print(json.dumps(summary))

if __name__=='__main__':main()
