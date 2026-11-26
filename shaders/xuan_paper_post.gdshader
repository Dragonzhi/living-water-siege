shader_type canvas_item;
render_mode blend_mix;

// 唯一一层全屏后处理：宣纸纤维、墨晕暗角与昼夜过渡。
// 挂载于最顶层 CanvasLayer 的 ColorRect，禁止叠第二层 screen texture。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform float grain_strength : hint_range(0.0, 0.3) = 0.085;
uniform float vignette_strength : hint_range(0.0, 0.4) = 0.15;


float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}


float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}


void fragment() {
	vec2 px = UV * rect_size;

	// 纤维：横向 / 纵向拉伸的细噪声，形成宣纸的纤维感
	float fiber_a = value_noise(vec2(px.x * 0.035, px.y * 0.42));
	float fiber_b = value_noise(vec2(px.x * 0.42, px.y * 0.035));
	float fibers = smoothstep(0.52, 0.92, fiber_a * 0.6 + fiber_b * 0.4);
	float grain = hash21(floor(px * 0.72)) - 0.5;
	float specks = smoothstep(0.94, 1.0, hash21(floor(px * 0.33)));

	vec2 v = (UV - 0.5) * 2.0;
	float vignette = smoothstep(0.36, 1.28, length(v));

	vec3 paper_tint = mix(vec3(0.94, 0.91, 0.85), vec3(0.070, 0.100, 0.150), night_mix);
	vec3 ink_tint = mix(vec3(0.075, 0.095, 0.115), vec3(0.008, 0.016, 0.030), night_mix);

	float grain_alpha = grain_strength * (0.30 + fibers * 0.70) + specks * 0.028;
	float vignette_alpha = vignette * vignette_strength * (0.62 + night_mix * 0.75);
	float night_wash = night_mix * (0.58 + vignette * 0.16);
	float alpha = grain_alpha + vignette_alpha + night_wash;

	vec3 color = mix(paper_tint, ink_tint, clamp(vignette * 0.72 + 0.06, 0.0, 1.0));
	color = mix(color, vec3(0.040, 0.060, 0.100), night_mix);
	color += vec3(grain * 0.12);
	COLOR = vec4(color, clamp(alpha, 0.0, 0.78));
}
