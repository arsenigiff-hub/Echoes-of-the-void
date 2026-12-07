"""Past-directed Kerr null-geodesic cubemap LUT, M=G=c=1.

Primary convention reference: James, von Tunzelmann, Franklin & Thorne,
arXiv:1502.03808, Appendix A.1, A.1-A.4 and A.11-A.15.
This implements point rays in energy-normalised Mino time, not DNGR bundles.
"""
from pathlib import Path
import argparse, json, math, time, hashlib
import numpy as np
from scipy.integrate import solve_ivp

HERE=Path(__file__).resolve().parent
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


def reference_one(d,a=.9,disk=True,rout=2000.,diagnostics=None,r0=25.,theta0=math.radians(80)):
    y,E,lam,q,metric=initial(np.asarray(d)[None],a,r0,theta0)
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
    tolerance=max(5e-14,min(2e-10,2e-10*(25./r0)**4))
    sol=solve_ivp(fun,(0,8),y[0],method='DOP853',rtol=tolerance,atol=tolerance*.1,events=[horizon,escape,equator],max_step=.01)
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
