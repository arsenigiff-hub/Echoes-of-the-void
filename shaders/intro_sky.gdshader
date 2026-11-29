shader_type sky;
uniform sampler2D day_panorama : source_color, filter_linear, repeat_enable;
uniform sampler2D star_panorama : source_color, filter_linear, repeat_enable;
uniform float space_mix : hint_range(0.0,1.0)=0.0;
void sky(){
	vec3 direction=normalize(EYEDIR);
	vec2 uv=vec2(atan(direction.x,direction.z)/6.2831853+.5,acos(clamp(direction.y,-1.0,1.0))/3.14159265);
	vec3 day=texture(day_panorama,uv).rgb*2.5;
	vec3 stars=texture(star_panorama,uv).rgb*.65;
	vec3 upper_atmosphere=mix(vec3(.055,.14,.30),vec3(.003,.009,.025),smoothstep(.12,.75,space_mix));
	upper_atmosphere=mix(upper_atmosphere,stars,smoothstep(.70,1.0,space_mix));
	COLOR=mix(day,upper_atmosphere,smoothstep(0.0,.20,space_mix));
}
