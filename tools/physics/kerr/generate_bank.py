"""Bounded multi-observer bank from the validated Kerr point-ray solver.

python generate_bank.py --workers 4
python generate_bank.py --observer-r 24 --observer-theta 80 --workers 1
Outputs: KERR_LUT_OUTPUT, default .codex_qa/kerr/bank. See README.md.
"""
from pathlib import Path
import os
for _variable in ('OPENBLAS_NUM_THREADS','MKL_NUM_THREADS','OMP_NUM_THREADS'):
    os.environ[_variable]='1'
import argparse, concurrent.futures, ctypes, hashlib, json, math, time, traceback, shutil
import numpy as np
from scipy.ndimage import map_coordinates
import kerr_solver as solver

HERE=Path(os.environ.get('KERR_LUT_OUTPUT', str(Path(__file__).resolve().parents[3]/'.codex_qa/kerr/bank'))).resolve()
RADII=[24,25,32,44,60,82,112]
THETAS=[79,79.5,80,80.5,81]
SIZES=[256,128,128,128,128,128]
TOLERANCE=1e-4


def identifier(r,t):return 'r'+format(r,'g')+'_t'+format(t,'g').replace('.','p')


def atomic_json(path,value):
    temporary=path.with_suffix(path.suffix+'.tmp')
    temporary.write_text(json.dumps(value,indent=2,allow_nan=False),encoding='utf-8')
    temporary.replace(path)


def mixed_directions():
    large=solver.cube_directions(256).reshape(6,256*256,3)
    small=solver.cube_directions(128).reshape(6,128*128,3)
    return np.concatenate([large[0],*[small[i] for i in range(1,6)]],axis=0)


def face_direction(face,u,v):
    values=[(-1,-v,u),(1,-v,-u),(u,-v,1),(-u,-v,-1),(u,-1,-v),(u,1,v)]
    d=np.asarray(values[face],dtype=float);return d/np.linalg.norm(d)


def upscale_face(sky,hit,status,size):
    """Class-aware interpolation; captured/invalid texels stay exactly zero.

    Destination class is nearest source class. Continuous values interpolate
    only source texels of that same class, with re-normalized weights. No
    escape direction or disk coordinate is blended across a captured texel.
    """
    sky=sky.reshape(size,size,3);hit=hit.reshape(size,size,3);status=status.reshape(size,size)
    if size==256:return sky.copy(),hit.copy(),status.copy()
    y,x=np.meshgrid((np.arange(256)+.5)*size/256-.5,(np.arange(256)+.5)*size/256-.5,indexing='ij')
    coordinates=np.array([y,x])
    out_status=map_coordinates(status,coordinates,order=0,mode='nearest',prefilter=False).astype(np.uint8)
    out_sky=np.zeros((256,256,3));out_hit=np.zeros_like(out_sky)
    for code,source,destination in ((solver.ESCAPE,sky,out_sky),(solver.DISK,hit,out_hit)):
        weight=(status==code).astype(float)
        denominator=map_coordinates(weight,coordinates,order=1,mode='nearest',prefilter=False)
        selected=out_status==code
        for channel in range(3):
            value=map_coordinates(source[...,channel]*weight,coordinates,order=1,mode='nearest',prefilter=False)
            destination[...,channel][selected]=value[selected]/np.maximum(denominator[selected],1e-15)
    escape=out_status==solver.ESCAPE
    out_sky[escape]/=np.linalg.norm(out_sky[escape],axis=1)[:,None]
    return out_sky,out_hit,out_status


def assemble(result):
    tex0=np.zeros((512,768,4));tex1=np.zeros_like(tex0);status=np.zeros((512,768),np.uint8)
    start=0
    for face,size in enumerate(SIZES):
        end=start+size*size
        sky,hit,labels=upscale_face(result['sky'][start:end],result['hit'][start:end],result['status'][start:end],size)
        block0=np.zeros((256,256,4));block1=np.zeros_like(block0)
        escape=labels==solver.ESCAPE;disk=labels==solver.DISK
        block0[escape,:3]=sky[escape];block0[escape,3]=1
        block1[disk,:3]=hit[disk];block1[disk,3]=1
        row=(face//3)*256;col=(face%3)*256
        tex0[row:row+256,col:col+256]=block0
        tex1[row:row+256,col:col+256]=block1
        status[row:row+256,col:col+256]=labels
        start=end
    return tex0,tex1,status


def comparison(reference_code,reference_value,actual_code,actual_value):
    row={'status':int(actual_code),'dop853_status':int(reference_code)}
    if actual_code==reference_code==solver.ESCAPE:
        row['angular_error_rad']=float(math.acos(np.clip(actual_value@reference_value,-1,1)))
    elif actual_code==reference_code==solver.DISK:
        row['disk_position_error_M']=float(np.linalg.norm(actual_value[:2]-reference_value[:2]))
        row['g_relative_error']=float(abs(actual_value[2]/reference_value[2]-1))
    return row


def short_validation(result,d,r,t,tex0,tex1,atlas_status):
    rng=np.random.default_rng(int(r*100+t*2));indices=[]
    for code,count in ((solver.ESCAPE,3),(solver.DISK,3),(solver.CAPTURE,2)):
        choices=np.flatnonzero(result['status']==code)
        if len(choices):indices.extend(rng.choice(choices,min(count,len(choices)),replace=False).tolist())
    rows=[]
    for index in indices:
        code,value=solver.reference_one(d[index],r0=r,theta0=math.radians(t))
        actual_code=int(result['status'][index])
        actual_value=result['sky'][index] if actual_code==solver.ESCAPE else result['hit'][index]
        row=comparison(code,value,actual_code,actual_value);row.update(kind='source_ray',source_index=index);rows.append(row)
    # Two independent tests of the upsampled peripheral faces, rather than
    # pretending their output pixels were all individually integrated.
    for face,x,y in ((2,87,130),(4,171,70)):
        direction=face_direction(face,2*(x+.5)/256-1,2*(y+.5)/256-1)
        code,value=solver.reference_one(direction,r0=r,theta0=math.radians(t))
        row=(face//3)*256+y;col=(face%3)*256+x;actual_code=int(atlas_status[row,col])
        actual_value=tex0[row,col,:3] if actual_code==solver.ESCAPE else tex1[row,col,:3]
        item=comparison(code,value,actual_code,actual_value);item.update(kind='upsampled_peripheral_pixel',face=face,x=x,y=y);rows.append(item)
    return {'samples':rows,'classification_mismatches':sum(x['status']!=x['dop853_status'] for x in rows),'max_escape_angle_rad':max((x.get('angular_error_rad',0) for x in rows),default=0),'max_disk_position_error_M':max((x.get('disk_position_error_M',0) for x in rows),default=0),'max_g_relative_error':max((x.get('g_relative_error',0) for x in rows),default=0)}


def calculate_bank(r,t):
    began=time.time();cpu_start=time.process_time();name=identifier(r,t);folder=HERE/name;folder.mkdir(exist_ok=True)
    atomic_json(folder/'progress.json',{'id':name,'stage':'tracing','pid':os.getpid(),'started_unix':began})
    d=mixed_directions();theta=math.radians(t)
    result=solver.trace(d,r0=r,theta0=theta)
    bad=np.flatnonzero(np.isin(result['status'],[solver.INVALID,solver.UNRESOLVED])|(result['peak'].max(axis=1)>TOLERANCE))
    checks=[];used=np.zeros(len(d),bool)
    atomic_json(folder/'progress.json',{'id':name,'stage':'bounded_dop853_fallback','candidates':len(bad),'trace_seconds':time.time()-began})
    if len(bad)<=2048:
        for index in bad:
            diagnostics={}
            code,value=solver.reference_one(d[index],r0=r,theta0=theta,diagnostics=diagnostics)
            if not diagnostics['solver_success'] or max(diagnostics['radial_constraint_peak'],diagnostics['polar_constraint_peak'])>TOLERANCE:
                code=solver.INVALID;value=np.zeros(3)
            result['status'][index]=code;result['sky'][index]=0;result['hit'][index]=0
            if code==solver.ESCAPE:result['sky'][index]=value
            elif code==solver.DISK:result['hit'][index]=value
            used[index]=True;checks.append(diagnostics)
    else:
        result['status'][bad]=solver.INVALID;result['sky'][bad]=0;result['hit'][bad]=0
    status=result['status'];tex0,tex1,atlas_status=assemble(result)
    atomic_json(folder/'progress.json',{'id':name,'stage':'validating','fallback_rays':len(checks),'seconds':time.time()-began})
    sample_check=short_validation(result,d,r,t,tex0,tex1,atlas_status)
    remaining_peak=result['peak'][~used].max(axis=0).tolist() if np.any(~used) else [0,0]
    fallback_peak=[max((x['radial_constraint_peak'] for x in checks),default=0),max((x['polar_constraint_peak'] for x in checks),default=0)]
    accepted_peak=np.maximum(remaining_peak,fallback_peak).tolist()
    raw_counts={str(code):int(np.sum(status==code)) for code in range(1,6)}
    output_counts={str(code):int(np.sum(atlas_status==code)) for code in range(1,6)}
    half0=tex0.astype('<f2');half1=tex1.astype('<f2')
    finite=bool(np.isfinite(half0).all() and np.isfinite(half1).all())
    exclusive=bool(not np.any((half0[...,3]>0)&(half1[...,3]>0)))
    captured=(atlas_status==solver.CAPTURE)
    zeros=bool(np.all(half0[captured]==0) and np.all(half1[captured]==0) and np.all(half0[atlas_status!=solver.ESCAPE]==0) and np.all(half1[atlas_status!=solver.DISK]==0))
    invalid=int(np.sum(np.isin(status,[solver.INVALID,solver.UNRESOLVED])))
    accepted=finite and exclusive and zeros and invalid==0 and max(accepted_peak)<=TOLERANCE and sample_check['classification_mismatches']==0
    validation={'accepted':bool(accepted),'observer_r':r,'observer_theta_degrees':t,'source_ray_count':len(d),'source_face_sizes':SIZES,'source_counts':raw_counts,'output_counts':output_counts,'finite_half_outputs':finite,'mutually_exclusive_masks':exclusive,'captured_and_nonmatching_rgba_exact_zero':zeros,'invalid_unresolved':invalid,'initial_constraint_residual_max':solver.residual(result['initial'],result['lambda'],result['q'],.9).max(axis=0).tolist(),'raw_rk4_peak_before_fallback':result['peak'].max(axis=0).tolist(),'fallback_candidates':len(bad),'fallback_rays':len(checks),'accepted_sampled_constraint_peaks':accepted_peak,'accepted_constraint_tolerance':TOLERANCE,'dop853':sample_check,'upsample':'nearest source class; bilinear values only within matching class; escaped xyz re-normalized; captured and invalid never interpolated into luminous outputs','wall_seconds':time.time()-began,'cpu_seconds':time.process_time()-cpu_start}
    files=[]
    for filename,array in (('escape.bin',half0),('disk.bin',half1)):
        payload=array.tobytes(order='C');temporary=folder/(filename+'.tmp');temporary.write_bytes(payload);temporary.replace(folder/filename)
        files.append({'file':filename,'bytes':len(payload),'sha256':hashlib.sha256(payload).hexdigest()})
    atlas_status.tofile(folder/'trace_status_u8.bin')
    metric=result['metric']
    params={'format':'kerr_geodesic_cubemap_rgba16f_v1','face_size':256,'width':768,'height':512,'channels':4,'dtype':'float16','byte_order':'little','row_origin':'top_left','spin':.9,'mass_M':1.,'observer_r':r,'observer_theta':t,'observer_theta_degrees':t,'observer':'ZAMO/FIDO, past-directed local energy -1','observer_metric':metric,'observer_cartesian':[r*math.sin(theta),0,r*math.cos(theta)],'local_basis_cartesian':{'r':[math.sin(theta),0,math.cos(theta)],'theta':[math.cos(theta),0,-math.sin(theta)],'phi':[0,1,0]},'disk_inner':solver.isco(.9),'disk_outer':15.,'escape_radius':2000.,'source_face_sizes':SIZES,'source_ray_count':len(d),'faces':[{'index':i,'tile':[i%3,i//3],'direction':s} for i,s in enumerate(['(-1,-v,u)','(1,-v,-u)','(u,-v,1)','(-u,-v,-1)','(u,-1,-v)','(u,1,v)'])],'tex0':'asymptotic Cartesian momentum direction xyz, escapeMask','tex1':'disk r*cos(phi),r*sin(phi),nu_observer/nu_emitter,diskMask','files':files,'numerics':'validated Kerr/Mino RK4 core; bounded DOP853 fallback; no invented capture labels','upsample':validation['upsample'],'limitations':['fixed physical observer at this r/theta','peripheral faces traced at128 then class-aware upsampled to256','point rays, no DNGR bundles; no retarded emission times']}
    atomic_json(folder/'params.json',params);atomic_json(folder/'validation.json',validation)
    atomic_json(folder/'progress.json',{'id':name,'stage':'ready' if accepted else 'needs_attention','seconds':time.time()-began,'invalid_unresolved':invalid})
    return {'id':name,'status':'ready' if accepted else 'needs_attention','invalid_unresolved':invalid,'accepted_constraint_peak':max(accepted_peak),'fallback_rays':len(checks),'source_counts':raw_counts,'dop853_mismatches':sample_check['classification_mismatches'],'max_reference_angle':sample_check['max_escape_angle_rad'],'seconds':time.time()-began,'cpu_seconds':time.process_time()-cpu_start}


def available_memory():
    if os.name!='nt':return 8*1024**3
    class MemoryStatus(ctypes.Structure):
        _fields_=[('length',ctypes.c_ulong),('memory_load',ctypes.c_ulong),('total_phys',ctypes.c_ulonglong),('avail_phys',ctypes.c_ulonglong),('total_page',ctypes.c_ulonglong),('avail_page',ctypes.c_ulonglong),('total_virtual',ctypes.c_ulonglong),('avail_virtual',ctypes.c_ulonglong),('avail_extended',ctypes.c_ulonglong)]
    info=MemoryStatus();info.length=ctypes.sizeof(info);ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(info));return info.avail_phys


def save_progress(manifest,began,last=None):
    ready=[x for x in manifest['banks'] if x['status']=='ready']
    failed=[x for x in manifest['banks'] if x['status']=='needs_attention']
    manifest['completed']=len(ready);manifest['finished_jobs']=len(ready)+len(failed)
    manifest['updated_unix']=time.time()
    pending=any(x['status'] in ('pending','running') for x in manifest['banks'])
    manifest['status']='building' if pending else 'complete' if not failed else 'needs_attention'
    atomic_json(HERE/'manifest.json',manifest)
    atomic_json(HERE/'progress.json',{'completed':len(ready),'finished':manifest['finished_jobs'],'total':len(manifest['banks']),'status':manifest['status'],'last_completed':last,'elapsed_seconds':time.time()-began,'ready':[x['id'] for x in ready],'failed':[x['id'] for x in failed],'available_memory_MiB':round(available_memory()/1024**2)})


def main():
    parser=argparse.ArgumentParser();parser.add_argument('--workers',type=int,default=4);parser.add_argument('--observer-r',type=float);parser.add_argument('--observer-theta',type=float);args=parser.parse_args()
    HERE.mkdir(parents=True,exist_ok=True)
    if not (HERE/'manifest.json').exists():
        rows=[]
        for r in RADII:
            for t in THETAS:
                name=identifier(r,t)
                rows.append({'id':name,'observer_r':r,'observer_theta_degrees':t,'status':'pending','escape':name+'/escape.bin','disk':name+'/disk.bin','params':name+'/params.json','validation':name+'/validation.json','source_ray_count':sum(x*x for x in SIZES)})
        reference=HERE.parent/'physics'
        if all((reference/x).exists() for x in ['kerr_escape_rgba16f.bin','kerr_disk_rgba16f.bin','params.json','validation.json','trace_status_u8.bin']):
            row=next(x for x in rows if x['id']=='r25_t80')
            target=HERE/row['id'];target.mkdir(exist_ok=True)
            for source,dest in [('kerr_escape_rgba16f.bin','escape.bin'),('kerr_disk_rgba16f.bin','disk.bin'),('params.json','params.json'),('validation.json','validation.json'),('trace_status_u8.bin','trace_status_u8.bin')]:
                shutil.copyfile(reference/source,target/dest)
            row.update(status='ready',reused_from=str(reference),source_ray_count=6*256*256)
        atomic_json(HERE/'manifest.json',{'format':'kerr_multi_observer_bank_v1','spin':.9,'radii':RADII,'theta_degrees':THETAS,'face_size':256,'banks':rows})
    began=time.time();manifest=json.loads((HERE/'manifest.json').read_text(encoding='utf-8'))
    selected=[x for x in manifest['banks'] if x['status']!='ready']
    if args.observer_r is not None or args.observer_theta is not None:
        if args.observer_r is None or args.observer_theta is None:parser.error('Pass both observer coordinates')
        selected=[x for x in selected if x['observer_r']==args.observer_r and x['observer_theta_degrees']==args.observer_theta]
    priority=['r24_t80','r32_t80','r82_t80','r44_t80','r60_t80','r112_t80','r25_t79p5','r25_t80p5','r24_t79p5','r24_t80p5']
    selected.sort(key=lambda x:priority.index(x['id']) if x['id'] in priority else len(priority)+RADII.index(x['observer_r'])*5+THETAS.index(x['observer_theta_degrees']))
    free=available_memory();memory_workers=max(1,int((free-768*1024**2)/(350*1024**2)))
    workers=min(4,max(1,args.workers),memory_workers)
    manifest.update(workers=workers,requested_workers=args.workers,memory_available_at_start_MiB=round(free/1024**2),priority=priority)
    save_progress(manifest,began)
    print('BANK_POOL_START',workers,'banks',len(selected),'freeMiB',round(free/1024**2),flush=True)
    with concurrent.futures.ProcessPoolExecutor(max_workers=workers) as pool:
        futures={}
        for entry in selected:
            entry['status']='running'
            futures[pool.submit(calculate_bank,entry['observer_r'],entry['observer_theta_degrees'])]=entry
        save_progress(manifest,began)
        for future in concurrent.futures.as_completed(futures):
            entry=futures[future]
            try:entry.update(future.result())
            except Exception as error:
                entry.update(status='needs_attention',error=str(error));(HERE/(entry['id']+'_error.log')).write_text(traceback.format_exc(),encoding='utf-8')
            save_progress(manifest,began,entry['id'])
            print('BANK_FINISHED',entry['id'],entry['status'],'ready',manifest['completed'],'seconds',round(time.time()-began,1),flush=True)
    save_progress(manifest,began)
    print('BANK_POOL_COMPLETE',manifest['status'],'seconds',time.time()-began,flush=True)


if __name__=='__main__':main()
