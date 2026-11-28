shader_type canvas_item;
render_mode blend_mix;

// 单层连续 FBM 墨雾：只在屏幕外围（护城河与荒野）缓缓流动，
// 中心城体保持通透，避免离散圆斑造成画面发灰。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform float strength : hint_range(0.0, 1.6) = 0.66;
uniform vec4 deep_color : source_color = vec4(0.0627, 0.1020, 0.1569, 1.0);   // #101A28
uniform vec4 indigo_color : source_color = vec4(0.0863, 0.1373, 0.2118, 1.0); // #162336
uniform vec4 mist_color : source_color = vec4(0.50, 0.64, 0.65, 1.0);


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
	vec2 uv = UV;
	vec2 p = uv * vec2(2.4, 1.8);
	float t = TIME;
	// WebGL2 预算：只保留 1 层实时噪声，其余起伏用解析正弦补足。
	float fog = value_noise(p + vec2(t * 0.020, -t * 0.011)) * 0.70;
	fog += sin(p.x * 1.7 + p.y * 2.3 + t * 0.021) * 0.13;
	fog += sin(p.x * 3.1 - p.y * 1.1 - t * 0.016 + 1.7) * 0.08;
	fog += 0.06;

	// 屏幕四边归一化：城体中心不铺雾，外围护城河与荒野才起烟。
	float edge = max(abs(uv.x - 0.5) * 2.0, abs(uv.y - 0.5) * 2.0);
	float outer = smoothstep(0.38, 0.98, edge);
	float smoke = smoothstep(0.26, 0.58, fog);
	float density = strength * outer * 1.2;

	vec3 color = mix(deep_color.rgb, indigo_color.rgb, smoothstep(0.12, 0.72, fog));
	color = mix(color, mist_color.rgb, smoke * 0.52);
	float grain = hash21(floor(uv * rect_size * 0.42)) - 0.5;
	color += vec3(grain * 0.012);

	float alpha = density * (0.14 + smoke * 0.34);
	alpha *= 0.94 + grain * 0.06;
	COLOR = vec4(color, clamp(alpha, 0.0, 0.46));
}
