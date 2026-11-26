shader_type canvas_item;
render_mode blend_mix;

// 阶梯状硬边风格化水纹，替代模糊噪声。
// 所有无贴图 ColorRect 必须由脚本传入 rect_size。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform vec2 flow_dir = vec2(1.0, 0.0);
uniform float flow_speed = 1.0;
uniform float pressure : hint_range(0.0, 1.0) = 0.4;
uniform float tide_lift : hint_range(-1.0, 1.0) = 0.0;
uniform vec4 low_color : source_color = vec4(0.114, 0.400, 0.451, 1.0);
uniform vec4 high_color : source_color = vec4(0.243, 0.710, 0.769, 1.0);
uniform vec4 foam_color : source_color = vec4(0.953, 0.973, 0.965, 1.0);


float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}


void fragment() {
	vec2 px = UV * rect_size;
	vec2 dir = normalize(flow_dir + vec2(0.0001, 0.0001));
	vec2 side = vec2(-dir.y, dir.x);
	float along = dot(px, dir);
	float across = dot(px, side);

	float t = TIME * (0.55 + flow_speed * 1.6) + tide_lift * 8.0;
	float warp = sin(across * 0.042 + t * 0.55) * 5.5 + sin(across * 0.013 - t * 0.22) * 9.0;
	float wave_a = sin((along + warp) * 0.055 - t * 1.75);
	float wave_b = sin((along - warp * 0.62) * 0.029 - t * 1.05 + 1.7);

	// 硬边阶梯：把连续波量化成 4~5 层传统水纹弧线
	float stepped_a = floor((wave_a * 0.5 + 0.5) * 5.0) / 5.0;
	float stepped_b = floor((wave_b * 0.5 + 0.5) * 4.0) / 4.0;
	float crest = smoothstep(0.78, 0.82, stepped_a) * 0.5 + smoothstep(0.72, 0.78, stepped_b) * 0.34;

	float foam_wave = sin(along * 0.078 - t * 2.3 + wave_b * 1.12 + across * 0.012);
	float foam = smoothstep(0.88, 0.94, foam_wave) * (0.03 + pressure * 0.22);
	float glint = smoothstep(0.94, 0.985, sin(along * 0.075 - t * 2.0 + stepped_b * 2.6)) * (0.05 + pressure * 0.10);

	float grain = hash21(floor(px * 0.35));
	crest *= 0.88 + grain * 0.22;

	vec3 base = mix(low_color.rgb, high_color.rgb, smoothstep(0.0, 0.9, pressure));
	vec3 col = base * 0.88;
	col = mix(col, high_color.rgb * 0.98, crest * 0.24);
	col = mix(col, foam_color.rgb, clamp(foam, 0.0, 0.34));
	col += vec3(glint);

	// 水渠两岸的暗边，让硬描边沙盘更有厚度
	float half_span = 0.5 * dot(rect_size, abs(side));
	float edge_fade = smoothstep(0.0, 6.0, across) * smoothstep(0.0, 6.0, 2.0 * half_span - across);
	col *= mix(0.72, 1.0, edge_fade);

	COLOR = vec4(col, 0.90);
}
