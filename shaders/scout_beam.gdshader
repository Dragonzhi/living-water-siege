shader_type canvas_item;
render_mode blend_mix;

// 全屏窥望层：琥珀红扇形光束 + 周围压暗 + 微尘噪点。
// origin_uv / target_uv 为视口 UV，beam_width 为半角弧度。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform vec2 origin_uv = vec2(0.82, 0.20);
uniform vec2 target_uv = vec2(0.30, 0.90);
uniform float beam_width : hint_range(0.01, 0.70) = 0.15;
uniform float active_alpha : hint_range(0.0, 1.0) = 0.0;
uniform vec4 beam_color : source_color = vec4(0.960, 0.580, 0.220, 1.0);
uniform vec4 edge_color : source_color = vec4(0.820, 0.160, 0.120, 1.0);


float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}


void fragment() {
	if (active_alpha <= 0.001) {
		COLOR = vec4(0.0);
	} else {
		vec2 aspect = vec2(rect_size.x / max(rect_size.y, 1.0), 1.0);
		vec2 origin = origin_uv * aspect;
		vec2 target = target_uv * aspect;
		vec2 p = UV * aspect;
		vec2 delta = target - origin;
		float distance_to_target = length(delta);
		vec2 dir = delta / max(distance_to_target, 0.001);
		vec2 rel = p - origin;
		float along = dot(rel, dir);
		float across = abs(dot(rel, vec2(-dir.y, dir.x)));

		float half_width = max(0.012, along * tan(clamp(beam_width, 0.01, 0.70)));
		float edge = 1.0 - smoothstep(half_width * 0.52, half_width, across);
		float length_mask = smoothstep(0.0, 0.025, along) * (1.0 - smoothstep(distance_to_target * 0.86, distance_to_target * 1.16, along));
		float beam = edge * length_mask * active_alpha;

		float center = 1.0 - smoothstep(0.0, 2.4 / max(rect_size.y, 1.0), across);
		float dust_noise = hash21(floor(p * rect_size.y * 0.35 + vec2(TIME * 0.6, TIME * 0.2)));
		float dust = smoothstep(0.87, 1.0, dust_noise) * beam * 0.55;

		vec3 warm = mix(beam_color.rgb, edge_color.rgb, clamp(along / max(distance_to_target, 0.001), 0.0, 1.0));
		vec3 lit = warm + vec3(0.72, 0.56, 0.26) * center * beam * 0.38 + vec3(0.92, 0.82, 0.58) * dust;

		vec3 dark = vec3(0.032, 0.046, 0.075);
		vec3 out_color = mix(dark, lit, clamp(beam * 1.35, 0.0, 1.0));
		float dark_alpha = (1.0 - clamp(beam * 1.35, 0.0, 1.0)) * 0.30 * active_alpha;
		float out_alpha = max(dark_alpha, beam * 0.55);
		COLOR = vec4(out_color, clamp(out_alpha, 0.0, 0.86));
	}
}
