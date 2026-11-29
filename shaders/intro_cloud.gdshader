shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
uniform float density : hint_range(0.0,1.0)=0.0;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1)),f.x),f.y);}
void fragment(){
	vec2 p=UV*5.0+vec2(TIME*.035,-TIME*.09);
	float cloud=noise(p)*.6+noise(p*2.1)*.25+noise(p*4.3)*.15;
	ALBEDO=mix(vec3(.64,.72,.76),vec3(.94,.96,.96),cloud);
	ALPHA=density*mix(.65,1.0,cloud)+density*density*.35;
}
