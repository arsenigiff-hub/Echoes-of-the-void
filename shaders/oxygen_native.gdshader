shader_type spatial;
render_mode specular_disabled;
uniform sampler2D base_texture : source_color, filter_nearest;
uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D reserve_display : filter_nearest;
uniform float pressure = 1.0;
uniform bool alarmed = false;
varying vec3 model_position;
varying vec3 model_normal;
void vertex() {
	model_position = VERTEX;
	model_normal = NORMAL;
}
vec3 dial(vec3 original, vec2 center, float radius, vec2 uv) {
	vec2 p = (model_position.xy - center) / radius;
	if (length(p) > 0.88) return original;
	// Restore the paper under the authored needle, retaining the printed scale.
	if (abs(p.x - p.y) < 0.18 && dot(original, vec3(0.333)) < 0.35) {
		vec3 paper = original;
		for (int i = 0; i < 4; i++) {
			float offset = 0.0015 * float(i + 1);
			paper = max(paper, texture(base_texture, uv + vec2(offset, 0.0)).rgb * base_color.rgb);
			paper = max(paper, texture(base_texture, uv - vec2(offset, 0.0)).rgb * base_color.rgb);
			paper = max(paper, texture(base_texture, uv + vec2(0.0, offset)).rgb * base_color.rgb);
			paper = max(paper, texture(base_texture, uv - vec2(0.0, offset)).rgb * base_color.rgb);
		}
		original = paper;
	}
	float angle = mix(-2.35, 0.785, clamp(pressure, 0.0, 1.0));
	vec2 direction = vec2(cos(angle), sin(angle));
	float along = dot(p, direction);
	float across = abs(p.x * direction.y - p.y * direction.x);
	if ((along > -0.22 && along < 0.74 && across < 0.045) || length(p) < 0.085) return vec3(0.012, 0.018, 0.014);
	return original;
}
void fragment() {
	ALBEDO = texture(base_texture, UV).rgb * base_color.rgb;
	ROUGHNESS = 0.9;
	EMISSION = vec3(0.0);
	if (model_normal.z > 0.35 && model_position.z > 0.11 && model_position.z < 0.22) {
		if (distance(model_position.xy, vec2(-0.253, 0.554)) < 0.0305) ALBEDO = dial(ALBEDO, vec2(-0.253, 0.554), 0.0305, UV);
		if (distance(model_position.xy, vec2(0.245, 0.554)) < 0.0335) ALBEDO = dial(ALBEDO, vec2(0.245, 0.554), 0.0335, UV);
	}
	vec2 screen = (model_position.xy - vec2(0.102, 0.676)) / vec2(0.037, 0.028);
	if (screen.x >= 0.0 && screen.y >= 0.0 && screen.x <= 1.0 && screen.y <= 1.0 && model_normal.z > 0.4) {
		vec3 reading = texture(reserve_display, vec2(screen.x, 1.0-screen.y)).rgb;
		if (alarmed) reading *= vec3(1.8, 0.35, 0.18);
		ALBEDO = reading * 0.15;
		EMISSION = reading;
	}
}
