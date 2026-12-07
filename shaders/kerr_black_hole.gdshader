shader_type sky;
render_mode disable_fog;
uniform sampler2D escape_00:filter_linear,repeat_disable;
uniform sampler2D disk_00:filter_linear,repeat_disable;
uniform sampler2D escape_01:filter_linear,repeat_disable;
uniform sampler2D disk_01:filter_linear,repeat_disable;
uniform sampler2D escape_10:filter_linear,repeat_disable;
uniform sampler2D disk_10:filter_linear,repeat_disable;
uniform sampler2D escape_11:filter_linear,repeat_disable;
uniform sampler2D disk_11:filter_linear,repeat_disable;
uniform sampler2D stars:source_color,filter_linear_mipmap,repeat_enable;
uniform vec4 ref_metric_00;
uniform vec4 ref_metric_01;
uniform vec4 ref_metric_10;
uniform vec4 ref_metric_11;
uniform float ref_theta_00=1.3962634;
uniform float ref_theta_01=1.3962634;
uniform float ref_theta_10=1.3962634;
uniform float ref_theta_11=1.3962634;
uniform vec4 weights=vec4(1.,0.,0.,0.);
uniform vec4 observer_metric=vec4(.959,0.,25.,25.);
uniform float observer_radius=25.;
uniform float observer_theta=1.3962634;
uniform vec3 observer_r_world=vec3(0.,0.,1.);
uniform vec3 observer_theta_world=vec3(0.,-1.,0.);
uniform vec3 observer_phi_world=vec3(1.,0.,0.);
uniform float observer_azimuth=0.;
uniform mat3 star_rotation=mat3(1.);
uniform float flow_time=0.;
uniform bool debug_unlensed=false;
uniform float panorama_offset=.5;
uniform float panorama_sign=-1.;
uniform float frequency_contrast=.25;
uniform float exposure=2.2;
uniform vec3 camera_filter=vec3(1.,.8,.5);
const float K_PI=3.141592653589793;
const float SPIN=.9;
const float INNER=2.32088304;
vec2 atlas_uv(vec3 d){
 vec3 ad=abs(d);float face=0.;vec2 p=vec2(0.);
 if(ad.x>=ad.y && ad.x>=ad.z){
  if(d.x<0.){face=0.;p=vec2(d.z,-d.y)/max(ad.x,1e-8);}
  else{face=1.;p=vec2(-d.z,-d.y)/max(ad.x,1e-8);}
 }else if(ad.z>=ad.y){
  if(d.z>0.){face=2.;p=vec2(d.x,-d.y)/max(ad.z,1e-8);}
  else{face=3.;p=vec2(-d.x,-d.y)/max(ad.z,1e-8);}
 }else{
  if(d.y<0.){face=4.;p=vec2(d.x,-d.z)/max(ad.y,1e-8);}
  else{face=5.;p=vec2(d.x,d.z)/max(ad.y,1e-8);}
 }
 vec2 uv=clamp(p*.5+.5,vec2(.5/256.),vec2(1.-.5/256.));
 return(vec2(mod(face,3.),floor(face/3.))+uv)/vec2(3.,2.);
}
void transfer(sampler2D escaped_tex,sampler2D disk_tex,vec4 m,float th,vec3 ray,float lam,float q,float eabs,out vec4 escaped,out vec4 disk,out float valid){
 float st=sin(th),ct=cos(th);
 float er=-m.x/(1.-m.y*lam);
 float polar=q+SPIN*SPIN*ct*ct-lam*lam*ct*ct/(st*st);
 float dp=lam*er/m.z;
 float dt=(ray.y<0.?-1.:1.)*abs(er)*sqrt(max(polar,0.))/m.w;
 float tangent=dp*dp+dt*dt;
 valid=(polar>=-1e-5 && tangent<=1.00001)?1.:0.;
 vec3 probe=valid>.5?vec3((ray.x<0.?-1.:1.)*sqrt(max(1.-tangent,0.)),dt,dp):ray;
 vec2 uv=atlas_uv(probe);
 vec4 e=texture(escaped_tex,uv);
 disk=texture(disk_tex,uv);
 disk.z*=abs(er)/max(eabs,1e-7);
 vec3 r_bh=vec3(st,0.,ct);
 vec3 t_bh=vec3(ct,0.,-st);
 escaped=vec4(observer_r_world*dot(e.xyz,r_bh)+observer_theta_world*dot(e.xyz,t_bh)+observer_phi_world*e.y,e.a);
}
bool captured(vec3 ray,float lam,float q){
 if(ray.x>=0.)return false;
 float b=SPIN*SPIN-lam*lam-q;
 float k=(lam-SPIN)*(lam-SPIN)+q;
 float p=b/6.;float discriminant=k*k/16.+p*p*p;
 if(discriminant>=0. || p>=0.)return true;
 float critical=2.*sqrt(-p)*cos(acos(clamp(-k/(4.*sqrt(-p*p*p)),-1.,1.))/3.);
 if(critical<=1.+sqrt(1.-SPIN*SPIN) || critical>=observer_radius)return true;
 float potential=pow(critical,4.)+b*critical*critical+2.*k*critical-SPIN*SPIN*q;
 return potential>=0.;
}
vec3 panorama(vec3 direction){
 vec3 d=normalize(star_rotation*direction);
 vec2 uv=vec2(panorama_sign*atan(d.x,d.z)/(2.*K_PI)+panorama_offset,acos(clamp(d.y,-1.,1.))/K_PI);
 return texture(stars,uv).rgb*.90;
}
vec3 planck_relative(float temperature){
 vec3 wavelength=vec3(650.,550.,450.)*1e-9;
 vec3 white=exp(vec3(.01438777)/(wavelength*6500.))-vec3(1.);
 vec3 radiance=exp(min(vec3(.01438777)/(wavelength*max(temperature,300.)),vec3(60.)))-vec3(1.);
 return white/max(radiance,vec3(.000001));
}
void sky(){
 if(AT_CUBEMAP_PASS){COLOR=vec3(.003,.004,.006);}
 else if(debug_unlensed){COLOR=panorama(EYEDIR);}
 else{
  vec3 world=normalize(EYEDIR);
  vec3 ray=vec3(dot(world,observer_r_world),dot(world,observer_theta_world),dot(world,observer_phi_world));
  float energy=-observer_metric.x+observer_metric.y*observer_metric.z*ray.z;
  float lam=observer_metric.z*ray.z/energy;
  float ct=cos(observer_theta),st=sin(observer_theta);
  float q=observer_metric.w*observer_metric.w*ray.y*ray.y/(energy*energy)+ct*ct*(lam*lam/(st*st)-SPIN*SPIN);
  vec4 e0,d0,e1,d1,e2,d2,e3,d3;float v0,v1,v2,v3;
  transfer(escape_00,disk_00,ref_metric_00,ref_theta_00,ray,lam,q,abs(energy),e0,d0,v0);
  transfer(escape_01,disk_01,ref_metric_01,ref_theta_01,ray,lam,q,abs(energy),e1,d1,v1);
  transfer(escape_10,disk_10,ref_metric_10,ref_theta_10,ray,lam,q,abs(energy),e2,d2,v2);
  transfer(escape_11,disk_11,ref_metric_11,ref_theta_11,ray,lam,q,abs(energy),e3,d3,v3);
  vec4 w=weights*vec4(v0,v1,v2,v3);float total=dot(w,vec4(1.));
  if(total<1e-7){w=vec4(1.,0.,0.,0.);total=1.;}
  w/=total;
  vec4 escaped=e0*w.x+e1*w.y+e2*w.z+e3*w.w;
  vec4 disk=d0*w.x+d1*w.y+d2*w.z+d3*w.w;
  float coverage=clamp(disk.a,0.,1.);
  vec3 far_direction=dot(escaped.xyz,escaped.xyz)>1e-12?normalize(escaped.xyz):world;
  vec3 result=captured(ray,lam,q)?vec3(0.):panorama(far_direction)*(1.-coverage);
  if(coverage>.00001){
   vec2 point=disk.xy/max(disk.a,1e-6);
   float radius=max(length(point),INNER);
   float shift=mix(1.,max(disk.z/max(disk.a,1e-6),.001),frequency_contrast);
   float azimuth=atan(point.y,point.x)+observer_azimuth;
   float omega=1./(pow(radius,1.5)+SPIN);
   float angle=azimuth-omega*flow_time/(21.18*observer_metric.x);
   float profile=pow(INNER/radius,.75)*pow(max(1.-sqrt(INNER/radius),.00001),.25);
   float filaments=1.+.12*sin(angle*11.+radius*3.1)+.07*sin(angle*29.-radius*8.);
   vec3 intensity=planck_relative(16000.*profile*shift)*max(filaments,.2)*exposure*camera_filter;
   result+=coverage*intensity/(vec3(1.)+intensity);
  }
  COLOR=result;
 }
}
