shader_type spatial;
render_mode specular_disabled;
uniform sampler2D readout : filter_nearest;
uniform sampler2D base_texture : source_color, filter_nearest;
uniform vec4 base_color : source_color = vec4(1.0);
uniform bool powered = true;
uniform vec2 glass_min = vec2(-0.20, 0.54);
uniform vec2 glass_size = vec2(0.40, 0.32);
varying vec3 local_position;
varying vec3 local_normal;
void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
}
void fragment() {
	vec2 p = (local_position.xy - glass_min) / glass_size;
	ALBEDO = texture(base_texture, UV).rgb * base_color.rgb;
	ROUGHNESS = 0.88;
	EMISSION = vec3(0.0);
	bool inside = p.x >= 0.0 && p.y >= 0.0 && p.x <= 1.0 && p.y <= 1.0 && local_position.z > 0.075 && local_position.z < 0.25;
	vec2 edge = abs(p - vec2(0.5));
	if (inside && length(max(edge - vec2(0.43), vec2(0.0))) < 0.075) {
		vec3 color = powered ? texture(readout, vec2(p.x, 1.0 - p.y)).rgb : vec3(0.004, 0.008, 0.004);
		ALBEDO = color * 0.15;
		EMISSION = color;
	}
}
