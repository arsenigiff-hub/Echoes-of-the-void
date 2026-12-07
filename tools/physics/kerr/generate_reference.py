"""Past-directed Kerr null-geodesic cubemap LUT, M=G=c=1.

Primary convention reference: James, von Tunzelmann, Franklin & Thorne,
arXiv:1502.03808, Appendix A.1, A.1-A.4 and A.11-A.15.
This implements point rays in energy-normalised Mino time, not DNGR bundles.
"""
from pathlib import Path
import argparse, json, math, time, hashlib, os
import numpy as np
from scipy.integrate import solve_ivp

HERE=Path(os.environ.get('KERR_REFERENCE_OUTPUT', str(Path(__file__).resolve().parents[3]/'.codex_qa/kerr/physics'))).resolve()
HERE.mkdir(parents=True,exist_ok=True)
ESCAPE,DISK,CAPTURE,INVALID,UNRESOLVED=1,2,3,4,5


def isco(a):
    z1=1+(1-a*a)**(1/3)*((1+a)**(1/3)+(1-a)**(1/3))
    z2=math.sqrt(3*a*a+z1*z1)
    return 3+z2-math.copysign(math.sqrt((3-z1)*(3+z1+2*z2)),a)


def initial(d,a=.9,r=25.,theta=math.radians(80)):
    d=np.asarray(d,dtype=np.float64)
    d=d/np.linalg.norm(d,axis=1)[:,None]
    sigma=r*r+a*a*math.cos(theta)**2
    delta=r*r-2*r+a*a
    big_a=(r*r+a*a)**2-a*a*delta*math.sin(theta)**2
    alpha=math.sqrt(sigma*delta/big_a)
    omega=2*a*r/big_a
    gpp=big_a*math.sin(theta)**2/sigma
    L=math.sqrt(gpp)*d[:,2]
    E=-alpha+omega*L
    lam=L/E
    q=sigma*d[:,1]**2/E**2+math.cos(theta)**2*(lam**2/math.sin(theta)**2-a*a)
    y=np.zeros((len(d),5),dtype=np.float64)
    y[:,0]=r;y[:,1]=math.cos(theta)
    y[:,3]=math.sqrt(sigma*delta)*d[:,0]/np.abs(E)
    y[:,4]=-math.sin(theta)*math.sqrt(sigma)*d[:,1]/np.abs(E)
    return y,E,lam,q,{'alpha':alpha,'omega':omega,'g_phiphi':gpp,'sigma':sigma,'delta':delta}


def rhs(y,lam,q,sign_e,a):
    r,mu,phi,vr,vm=y.T
    delta=r*r-2*r+a*a
    P=r*r+a*a-a*lam
    K=(lam-a)**2+q
    out=np.empty_like(y)
    out[:,0]=vr;out[:,1]=vm
    out[:,2]=sign_e*(lam/np.maximum(1-mu*mu,1e-14)+a*(P/np.maximum(delta,1e-14)-1))
    out[:,3]=2*r*P-(r-1)*K
    out[:,4]=(a*a-lam*lam-q)*mu-2*a*a*mu**3
    return out


def residual(y,lam,q,a):
    r,mu,phi,vr,vm=y.T
    P=r*r+a*a-a*lam;delta=r*r-2*r+a*a;K=(lam-a)**2+q
    R=P*P-delta*K
    U=q+(a*a-lam*lam-q)*mu*mu-a*a*mu**4
    er=np.abs(vr*vr-R)/(vr*vr+P*P+np.abs(delta*K)+1)
    em=np.abs(vm*vm-U)/(vm*vm+np.abs(q)+np.abs((a*a-lam*lam-q)*mu*mu)+a*a*mu**4+1)
    return np.column_stack((er,em))


def hermite(y0,y1,d0,d1,h,t):
    return (2*t**3-3*t*t+1)*y0+(t**3-2*t*t+t)*h*d0+(-2*t**3+3*t*t)*y1+(t**3-t*t)*h*d1


def disk_event(old,new,h,lam,q,sign_e,a):
    t=np.clip(old[:,1]/(old[:,1]-new[:,1]),0,1)
    for _ in range(3):
        value=hermite(old[:,1],new[:,1],old[:,4],new[:,4],h,t)
        derivative=(6*t*t-6*t)*old[:,1]+(3*t*t-4*t+1)*h*old[:,4]+(-6*t*t+6*t)*new[:,1]+(3*t*t-2*t)*h*new[:,4]
        t=np.clip(t-value/np.where(np.abs(derivative)>1e-15,derivative,1),0,1)
    r=hermite(old[:,0],new[:,0],old[:,3],new[:,3],h,t)
    p0=rhs(old,lam,q,sign_e,a)[:,2];p1=rhs(new,lam,q,sign_e,a)[:,2]
    phi=hermite(old[:,2],new[:,2],p0,p1,h,t)
    return r,phi


def redshift(r,lam,E,a):
    omega=1/(r**1.5+a)
    gtt=-(1-2/r);gtp=-2*a/r;gpp=r*r+a*a+2*a*a/r
    ut=1/np.sqrt(-(gtt+2*omega*gtp+omega*omega*gpp))
    return 1/(np.abs(E)*ut*(1-omega*lam))


def escaped_direction(y,lam,q,E,a):
    deriv=rhs(y,lam,q,np.sign(E),a)
    r=y[:,0];mu=np.clip(y[:,1],-1,1);phi=y[:,2]
    st=np.sqrt(np.maximum(1-mu*mu,1e-20));cp=np.cos(phi);sp=np.sin(phi)
    theta_dot=-y[:,4]/st
    er=np.column_stack((st*cp,st*sp,mu))
    et=np.column_stack((mu*cp,mu*sp,-st))
    ep=np.column_stack((-sp,cp,np.zeros_like(sp)))
    velocity=y[:,3,None]*er+(r*theta_dot)[:,None]*et+(r*st*deriv[:,2])[:,None]*ep
    return velocity/np.linalg.norm(velocity,axis=1)[:,None]


def trace(d,a=.9,r0=25.,theta0=math.radians(80),rout=2000.,disk=True,step=.01,max_steps=2400,progress=False):
    full,E,lam,q,metric=initial(d,a,r0,theta0)
    n=len(full);status=np.zeros(n,np.uint8);sky=np.zeros((n,3));hit=np.zeros((n,3));peak=np.zeros((n,2))
    end=full.copy();ids=np.arange(n);y=full.copy();la=lam.copy();qq=q.copy();ee=E.copy()
    rin=isco(a);rh=1+math.sqrt(1-a*a);stop=rh+5e-4
    for iteration in range(max_steps):
        if not len(ids):break
        k1=rhs(y,la,qq,np.sign(ee),a)
        h=step/np.maximum(y[:,0],1)
        h=np.minimum(h,.045/(np.abs(k1[:,2])+1))
        inward=y[:,3]<0
        h[inward]=np.minimum(h[inward],.12*np.maximum(y[inward,0]-rh,1e-7)/np.maximum(-y[inward,3],1e-12))
        hh=h[:,None]
        k2=rhs(y+.5*hh*k1,la,qq,np.sign(ee),a)
        k3=rhs(y+.5*hh*k2,la,qq,np.sign(ee),a)
        k4=rhs(y+hh*k3,la,qq,np.sign(ee),a)
        new=y+hh*(k1+2*k2+2*k3+k4)/6
        alive=np.ones(len(ids),bool)
        bad=(~np.isfinite(new).all(axis=1))|(np.abs(new[:,1])>1+2e-7)|(h<1e-12)
        if np.any(bad):status[ids[bad]]=INVALID;alive[bad]=False
        if iteration%8==0 or iteration==max_steps-1:
            err=residual(new,la,qq,a)
            peak[ids]=np.maximum(peak[ids],np.nan_to_num(err,nan=1.,posinf=1.))
        if disk:
            cross=alive&(y[:,1]*new[:,1]<0)
            if np.any(cross):
                ix=np.flatnonzero(cross)
                rr,pp=disk_event(y[ix],new[ix],h[ix],la[ix],qq[ix],np.sign(ee[ix]),a)
                good=(rr>=rin)&(rr<=15.)
                chosen=ix[good]
                if len(chosen):
                    rr=rr[good];pp=pp[good]
                    gg=redshift(rr,la[chosen],ee[chosen],a)
                    valid=np.isfinite(gg)&(gg>0)
                    if np.any(~valid):status[ids[chosen[~valid]]]=INVALID
                    done=chosen[valid]
                    status[ids[done]]=DISK
                    hit[ids[done],0]=rr[valid]*np.cos(pp[valid]);hit[ids[done],1]=rr[valid]*np.sin(pp[valid]);hit[ids[done],2]=gg[valid]
                    alive[chosen]=False
        capture=alive&(new[:,0]<=stop)
        status[ids[capture]]=CAPTURE;alive[capture]=False
        escape=alive&(new[:,0]>=rout)&(new[:,3]>0)
        if np.any(escape):
            sky[ids[escape]]=escaped_direction(new[escape],la[escape],qq[escape],ee[escape],a)
            status[ids[escape]]=ESCAPE;alive[escape]=False
        end[ids[~alive]]=new[~alive]
        ids=ids[alive];y=new[alive];la=la[alive];qq=qq[alive];ee=ee[alive]
        if progress and iteration%150==0:print('TRACE',iteration,'active',len(ids),flush=True)
    if len(ids):status[ids]=UNRESOLVED;end[ids]=y
    return {'status':status,'sky':sky,'hit':hit,'peak':peak,'end':end,'E':E,'lambda':lam,'q':q,'initial':full,'metric':metric,'iterations':iteration+1}


def reference_one(d,a=.9,disk=True,rout=2000.,diagnostics=None):
    y,E,lam,q,metric=initial(np.asarray(d)[None],a)
    ee=float(E[0]);la=float(lam[0]);qq=float(q[0]);K=(la-a)**2+qq;sgn=math.copysign(1,ee)
    rh=1+math.sqrt(1-a*a)+5e-4
    def fun(t,y):
        r,mu,phi,vr,vm=y;delta=max(r*r-2*r+a*a,1e-14);P=r*r+a*a-a*la
        return [vr,vm,sgn*(la/max(1-mu*mu,1e-14)+a*(P/delta-1)),2*r*P-(r-1)*K,(a*a-la*la-qq)*mu-2*a*a*mu**3]
    def horizon(t,y):return y[0]-rh
    def escape(t,y):return y[0]-rout
    def equator(t,y):return y[1]
    horizon.terminal=True;horizon.direction=-1
    escape.terminal=True;escape.direction=1
    equator.terminal=False;equator.direction=0
    sol=solve_ivp(fun,(0,8),y[0],method='DOP853',rtol=2e-10,atol=2e-11,events=[horizon,escape,equator],max_step=.01)
    if diagnostics is not None:
        checks=residual(sol.y.T,np.full(sol.t.size,la),np.full(sol.t.size,qq),a)
        diagnostics.update({'solver_success':bool(sol.success),'steps':int(sol.t.size),'radial_constraint_peak':float(checks[:,0].max()),'polar_constraint_peak':float(checks[:,1].max())})
    if disk:
        for event in sol.y_events[2]:
            if isco(a)<=event[0]<=15:
                rr=event[0];pp=event[2]
                return DISK,np.array([rr*math.cos(pp),rr*math.sin(pp),redshift(np.array([rr]),np.array([la]),np.array([ee]),a)[0]])
    if len(sol.t_events[0]):return CAPTURE,np.zeros(3)
    if len(sol.t_events[1]):return ESCAPE,escaped_direction(sol.y_events[1],lam,q,E,a)[0]
    return INVALID if not sol.success else UNRESOLVED,np.zeros(3)


def cube_directions(size):
    coords=2*(np.arange(size)+.5)/size-1
    u,v=np.meshgrid(coords,coords)
    faces=[np.stack((-np.ones_like(u),-v,u),-1),np.stack((np.ones_like(u),-v,-u),-1),np.stack((u,-v,np.ones_like(u)),-1),np.stack((-u,-v,-np.ones_like(u)),-1),np.stack((u,-np.ones_like(u),-v),-1),np.stack((u,np.ones_like(u),v),-1)]
    d=np.stack(faces).reshape(-1,3)
    return d/np.linalg.norm(d,axis=1)[:,None]


def atlas(array,size):
    faces=array.reshape(6,size,size,*array.shape[1:]);shape=(2*size,3*size,*array.shape[1:])
    out=np.zeros(shape,dtype=array.dtype)
    for i in range(6):out[(i//3)*size:(i//3+1)*size,(i%3)*size:(i%3+1)*size]=faces[i]
    return out


def validate(result,d,size,a):
    status=result['status'];peak=result['peak']
    summary={'counts':{str(k):int(np.sum(status==k)) for k in (ESCAPE,DISK,CAPTURE,INVALID,UNRESOLVED)},'initial_constraint_residual_max':residual(result['initial'],result['lambda'],result['q'],a).max(axis=0).tolist(),'raw_rk4_peak_constraint_residual_percentiles':{str(p):np.percentile(peak,p,axis=0).tolist() for p in (50,95,99,100)},'raw_rk4_peak_note':'Peaks BEFORE bounded DOP853 replacements; not the final accepted rays.','initial_E_range':[float(result['E'].min()),float(result['E'].max())]}
    rng=np.random.default_rng(9707);selected=[]
    for code,count in ((ESCAPE,24),(DISK,24),(CAPTURE,12)):
        ids=np.flatnonzero(status==code)
        if len(ids):selected.extend(rng.choice(ids,min(count,len(ids)),replace=False).tolist())
    comparisons=[]
    for index in selected:
        code,value=reference_one(d[index],a)
        row={'index':index,'face':index//(size*size),'lut_status':int(status[index]),'dop853_status':code}
        if code==status[index]==ESCAPE:
            row['angular_error_rad']=float(math.acos(np.clip(result['sky'][index]@value,-1,1)))
        if code==status[index]==DISK:
            row['disk_position_error_M']=float(np.linalg.norm(result['hit'][index,:2]-value[:2]));row['g_relative_error']=float(abs(result['hit'][index,2]/value[2]-1))
        comparisons.append(row)
    summary['independent_dop853_samples']=comparisons
    summary['dop853_classification_mismatches']=sum(x['lut_status']!=x['dop853_status'] for x in comparisons)
    summary['independent_error_summary']={'max_escape_angular_error_rad':max((x.get('angular_error_rad',0) for x in comparisons),default=0),'max_disk_position_error_M':max((x.get('disk_position_error_M',0) for x in comparisons),default=0),'max_g_relative_error':max((x.get('g_relative_error',0) for x in comparisons),default=0)}
    alpha=math.sqrt(1-2/25);critical=math.asin(3*math.sqrt(3)*alpha/25)
    offsets=np.linspace(-.003,.003,64);angles=critical*(1+offsets)
    rays=np.column_stack((-np.cos(angles),np.sin(angles),np.zeros_like(angles)))
    schwarz=trace(rays,a=0,disk=False,step=.008,max_steps=2600)
    expected=np.where(angles<critical,CAPTURE,ESCAPE)
    caps=angles[schwarz['status']==CAPTURE];esc=angles[schwarz['status']==ESCAPE]
    measured=.5*(caps.max()+esc.min()) if len(caps) and len(esc) else float('nan')
    summary['schwarzschild_shadow']={'observer_r_M':25,'analytic_critical_impact_M':3*math.sqrt(3),'analytic_angular_radius_rad':critical,'analytic_angular_radius_deg':math.degrees(critical),'measured_boundary_rad':measured,'relative_boundary_error':abs(measured/critical-1),'classification_mismatches_out_of_64':int(np.sum(schwarz['status']!=expected)),'boundary_bracket_rad':[float(caps.max()),float(esc.min())] if len(caps) and len(esc) else None}
    summary['escape_norm_error_max']=float(np.max(np.abs(np.linalg.norm(result['sky'][status==ESCAPE],axis=1)-1)))
    disk_values=result['hit'][status==DISK]
    summary['disk_radius_range_M']=[float(np.linalg.norm(disk_values[:,:2],axis=1).min()),float(np.linalg.norm(disk_values[:,:2],axis=1).max())] if len(disk_values) else None
    summary['g_range']=[float(disk_values[:,2].min()),float(disk_values[:,2].max())] if len(disk_values) else None
    return summary


def main():
    parser=argparse.ArgumentParser();parser.add_argument('--size',type=int,default=256);args=parser.parse_args()
    started=time.time();a=.9;size=args.size;directions=cube_directions(size)
    result=trace(directions,a=a,progress=True)
    # Bounded exact fallback for genuinely failed/unresolved or constraint-bad
    # rays. Such rays are never silently re-labelled as captured.
    bad=np.flatnonzero(np.isin(result['status'],[INVALID,UNRESOLVED])|(result['peak'].max(axis=1)>1e-4))
    fallback=[];fallback_checks=[]
    if len(bad)<=512:
        for i in bad:
            check={};code,value=reference_one(directions[i],a,diagnostics=check)
            fallback_checks.append(check)
            result['status'][i]=code;result['sky'][i]=0;result['hit'][i]=0
            if code==ESCAPE:result['sky'][i]=value
            elif code==DISK:result['hit'][i]=value
            fallback.append(int(i))
    else:
        result['status'][bad]=INVALID;result['sky'][bad]=0;result['hit'][bad]=0
        print('FALLBACK_LIMIT_EXCEEDED',len(bad),'rays explicitly INVALID, not captured',flush=True)
    tex0=np.zeros((len(directions),4));tex1=np.zeros_like(tex0);s=result['status']
    tex0[s==ESCAPE,:3]=result['sky'][s==ESCAPE];tex0[s==ESCAPE,3]=1
    tex1[s==DISK,:3]=result['hit'][s==DISK];tex1[s==DISK,3]=1
    files=[]
    for name,array in (('kerr_escape_rgba16f.bin',tex0),('kerr_disk_rgba16f.bin',tex1)):
        payload=atlas(array,size).astype('<f2').tobytes(order='C');(HERE/name).write_bytes(payload)
        files.append({'file':name,'bytes':len(payload),'sha256':hashlib.sha256(payload).hexdigest()})
    atlas(s,size).tofile(HERE/'trace_status_u8.bin')
    params={'format':'kerr_geodesic_cubemap_rgba16f_v1','face_size':size,'width':3*size,'height':2*size,'channels':4,'dtype':'float16','byte_order':'little','row_origin':'top_left','sample_positions':'texel centres; u,v=2*(index+0.5)/face_size-1','spin':a,'mass_M':1.,'observer_r':25.,'observer_theta_degrees':80.,'observer':'ZAMO/FIDO; past-directed local p^(t)=-1; unit local spatial direction','disk_inner':isco(a),'disk_outer':15.,'disk_model':'equatorial, optically thick, first valid intersection; prograde circular-geodesic emitters','escape_radius':2000.,'horizon_stop_offset':5e-4,'faces':[{'index':i,'tile':[i%3,i//3],'direction':value} for i,value in enumerate(['(-1,-v,u)','(1,-v,-u)','(u,-v,1)','(-u,-v,-1)','(u,-1,-v)','(u,1,v)'])],'tex0':'escapeDirection Cartesian BH xyz, escapeMask','tex1':'disk r*cos(phi), r*sin(phi), nu_observer/nu_emitter, diskMask','nonmatching_channels':'all zero, including both textures on captured rays','escape_direction':'normalised Cartesian momentum evaluated at r=2000M, not radial position','observer_cartesian':[25*math.sin(math.radians(80)),0,25*math.cos(math.radians(80))],'local_basis_cartesian':{'r':[math.sin(math.radians(80)),0,math.cos(math.radians(80))],'theta':[math.cos(math.radians(80)),0,-math.sin(math.radians(80))],'phi':[0,1,0]},'trace_status_codes':{'1':'escape','2':'disk','3':'horizon capture','4':'numerical failure','5':'unresolved'},'files':files,'source':'https://arxiv.org/abs/1502.03808; AppendixA.1','limitations':['fixed observer position/inclination, varying viewing direction only','point rays, no DNGR ray bundles or footprint filtering','zero-thickness opaque disc; no GRMHD, returning radiation, absorption or scattering','finite escape radius with Cartesian-momentum asymptote','float16 output and finite cubemap resolution; mask edges need careful filtering'],'generator_seconds_before_validation':time.time()-started,'fallback_rays':len(fallback),'fallback_candidate_count':len(bad)}
    (HERE/'params.json').write_text(json.dumps(params,indent=2),encoding='utf-8')
    print('LUTS_WRITTEN',json.dumps({'counts':{str(k):int(np.sum(s==k)) for k in range(1,6)},'seconds':time.time()-started,'fallback':len(fallback)}),flush=True)
    validation=validate(result,directions,size,a)
    validation['fallback_indices']=fallback
    validation['accepted_constraint_tolerance']=1e-4
    validation['fallback_dop853_validation']={'rays':len(fallback_checks),'all_succeeded':all(x['solver_success'] for x in fallback_checks),'radial_constraint_max':max((x['radial_constraint_peak'] for x in fallback_checks),default=0),'polar_constraint_max':max((x['polar_constraint_peak'] for x in fallback_checks),default=0)}
    validation['finite_half_outputs']=bool(np.isfinite(atlas(tex0,size).astype('<f2')).all() and np.isfinite(atlas(tex1,size).astype('<f2')).all())
    validation['masked_channels_exact_zero']=bool(np.all(tex0[s!=ESCAPE]==0) and np.all(tex1[s!=DISK]==0))
    validation['runtime_seconds']=time.time()-started
    validation['unresolved_or_failed_ray_count']=int(np.sum(np.isin(s,[INVALID,UNRESOLVED])))
    (HERE/'validation.json').write_text(json.dumps(validation,indent=2),encoding='utf-8')
    print('VALIDATION_DONE',json.dumps({'seconds':time.time()-started,'schwarzschild':validation['schwarzschild_shadow'],'reference_mismatches':validation['dop853_classification_mismatches'],'failed':validation['unresolved_or_failed_ray_count'],'raw_rk4_peak':validation['raw_rk4_peak_constraint_residual_percentiles']}),flush=True)


if __name__=='__main__':main()
