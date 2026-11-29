shader_type spatial;
render_mode unshaded;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 world_position;
varying vec3 world_normal;
varying vec3 landcover;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1)),f.x),f.y);}
void vertex(){
	world_position=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	world_normal=normalize(mat3(MODEL_MATRIX)*NORMAL);
	landcover=COLOR.rgb;
}
vec3 triplanar(sampler2D tex,vec3 p,vec3 w){
	return texture(tex,p.yz).rgb*w.x + texture(tex,p.xz).rgb*w.y + texture(tex,p.xy).rgb*w.z;
}
void fragment(){
	vec3 weights=pow(abs(world_normal),vec3(5.0));weights/=max(dot(weights,vec3(1.0)),.001);
	vec3 rock=triplanar(rock_tex,world_position/18.0,weights);
	vec3 coarse=triplanar(rock_tex,(world_position+vec3(197,23,431))/120.0,weights);
	rock=mix(rock,coarse,.4);
	vec2 warp=vec2(noise(world_position.xz*.006),noise(world_position.zx*.005+71.3))*25.0;
	vec2 grass_uv=(world_position.xz+warp)/15.0;
	vec2 macro_uv=mat2(vec2(.815,.579),vec2(-.579,.815))*(world_position.xz+vec2(173,461))/51.0;
	vec3 grass=mix(texture(grass_tex,grass_uv).rgb,texture(grass_tex,macro_uv).rgb,.48);
	float slope=1.0-max(world_normal.y,0.0);
	float exposure=smoothstep(.12,.40,slope);
	float snow=smoothstep(.48,.67,landcover.r);
	vec3 detail=mix(grass,rock,exposure);
	float luminance=dot(detail,vec3(.299,.587,.114));
	vec3 base=mix(landcover*1.8,detail*.75,.55);
	base*=mix(.6,1.25,clamp(luminance*2.6,0.0,1.0));
	float forest=(1.0-smoothstep(.065,.115,landcover.r))*(1.0-exposure);
	base=mix(base,landcover*(.75+grass.g*3.0),forest*.85);
	vec3 sun_direction=normalize(vec3(-.38,.72,-.5));
	float direct=max(dot(normalize(world_normal),sun_direction),0.0);
	float illumination=.42+direct*1.05;
	ALBEDO=mix(base,vec3(.65,.71,.72),snow)*illumination;
	ROUGHNESS=.95;
}
