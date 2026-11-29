shader_type spatial;
render_mode unshaded;
uniform sampler2D earth_map : source_color, filter_linear_mipmap;
void fragment(){
	vec3 earth=texture(earth_map,UV).rgb;
	float rim=pow(1.0-max(dot(normalize(NORMAL),normalize(VIEW)),0.0),3.0);
	ALBEDO=mix(earth*.8,vec3(.12,.37,.62),rim*.85);
}
