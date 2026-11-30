shader_type spatial;
// Repaint the existing curved glass; no separate screen geometry in front of it.
uniform sampler2D body_texture : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D screen_texture : source_color, filter_nearest;
uniform vec4 body_tint : source_color = vec4(1.0);
uniform float body_roughness = 0.9;
uniform float body_specular = 0.5;
uniform vec4 glass_bounds = vec4(-0.153, 0.140, 0.634, 0.860);
uniform float button_press = 0.0;
varying vec3 model_position;
varying vec3 model_normal;

void vertex() {
	model_position = VERTEX;
	model_normal = NORMAL;
	float key_mask = (1.0 - smoothstep(0.012, 0.022, distance(VERTEX.xy, vec2(0.1174, 0.4568)))) * step(0.231, VERTEX.z);
	VERTEX += vec3(0.0, -0.002, -0.006) * button_press * key_mask;
}

void fragment() {
	vec3 body = texture(body_texture, UV).rgb * body_tint.rgb;
	ALBEDO = body;
	ROUGHNESS = body_roughness;
	SPECULAR = body_specular;
	vec2 screen_uv = vec2(
		(model_position.x - glass_bounds.x) / (glass_bounds.y - glass_bounds.x),
		1.0 - (model_position.y - glass_bounds.z) / (glass_bounds.w - glass_bounds.z));
	vec2 corner = abs(screen_uv - vec2(0.5)) - vec2(0.455);
	float rounded = length(max(corner, vec2(0.0))) + min(max(corner.x, corner.y), 0.0) - 0.045;
	bool front_glass = model_position.z > 0.085 && model_position.z < 0.20 && model_normal.z > 0.6;
	if (front_glass && rounded <= 0.0) {
		vec3 screen = texture(screen_texture, screen_uv).rgb;
		ALBEDO = screen * 0.03;
		EMISSION = screen;
		ROUGHNESS = 0.7;
		SPECULAR = 0.03;
	}
}
