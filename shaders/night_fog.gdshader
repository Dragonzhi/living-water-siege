shader_type canvas_item;
render_mode blend_mix;

// 单层连续 FBM 墨雾：只在屏幕外围（护城河与荒野）缓缓流动，
// 中心城体保持通透，避免离散圆斑造成画面发灰。
// 河灯、香案、泄洪浪与鼠标提灯以最多 16 个屏幕空间光源在雾幕上挖洞，
// 让水体、敌船与稻田被暖光真正照出，而不是只叠一层发光贴图。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform float strength : hint_range(0.0, 1.6) = 0.66;
uniform vec4 deep_color : source_color = vec4(0.0627, 0.1020, 0.1569, 1.0);   // #101A28
uniform vec4 indigo_color : source_color = vec4(0.0863, 0.1373, 0.2118, 1.0); // #162336
uniform vec4 mist_color : source_color = vec4(0.50, 0.64, 0.65, 1.0);
uniform vec4 warm_light : source_color = vec4(1.0, 0.72, 0.30, 1.0);

const int MAX_LIGHTS = 16;
uniform int light_count = 0;
uniform vec2 light_px[MAX_LIGHTS];
uniform float light_radius[MAX_LIGHTS];
uniform float light_power[MAX_LIGHTS];
uniform vec2 cursor_px = vec2(-99999.0, -99999.0);
uniform float cursor_radius = 120.0;
uniform float cursor_strength = 0.0;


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


float light_mask(vec2 px) {
	float mask = 0.0;
	for (int i = 0; i < MAX_LIGHTS; i++) {
		if (i >= light_count) {
			break;
		}
		vec2 delta = px - light_px[i];
		float radius = max(light_radius[i], 1.0);
		// 用平方距离代替 sqrt：16 盏灯下省掉每像素 16 次开方，
		// 衰减仍保持柔和，低端 WebGL2 更稳。
		float falloff = clamp(1.0 - dot(delta, delta) / (radius * radius), 0.0, 1.0);
		mask = max(mask, falloff * falloff * light_power[i]);
	}
	if (cursor_strength > 0.001) {
		vec2 delta = px - cursor_px;
		float radius = max(cursor_radius, 1.0);
		float falloff = clamp(1.0 - dot(delta, delta) / (radius * radius), 0.0, 1.0);
		mask = max(mask, falloff * falloff * cursor_strength);
	}
	return clamp(mask, 0.0, 1.0);
}


void fragment() {
	vec2 uv = UV;
	vec2 px = uv * rect_size;
	// 城体中心本就不铺雾：提前丢弃，省掉整片中心区域的噪声与 16 灯循环。
	float edge = max(abs(uv.x - 0.5) * 2.0, abs(uv.y - 0.5) * 2.0);
	float outer = smoothstep(0.38, 0.98, edge);
	if (outer <= 0.002) {
		discard;
	}
	vec2 p = uv * vec2(2.4, 1.8);
	float t = TIME;
	// WebGL2 预算：只保留 1 层实时噪声，其余起伏用解析正弦补足。
	float fog = value_noise(p + vec2(t * 0.020, -t * 0.011)) * 0.70;
	fog += sin(p.x * 1.7 + p.y * 2.3 + t * 0.021) * 0.13;
	fog += sin(p.x * 3.1 - p.y * 1.1 - t * 0.016 + 1.7) * 0.08;
	fog += 0.06;

	// 屏幕四边归一化：城体中心不铺雾，外围护城河与荒野才起烟。
	float smoke = smoothstep(0.26, 0.58, fog);
	float density = strength * outer * 1.2;

	vec3 color = mix(deep_color.rgb, indigo_color.rgb, smoothstep(0.12, 0.72, fog));
	color = mix(color, mist_color.rgb, smoke * 0.52);
	float grain = hash21(floor(uv * rect_size * 0.42)) - 0.5;
	color += vec3(grain * 0.012);

	// 在光源处减去雾幕暗度，并给雾色加一点暖金，亮区边缘保持柔和。
	float light = light_mask(px);
	color = mix(color, warm_light.rgb, light * 0.24);
	float alpha = density * (0.14 + smoke * 0.34);
	alpha *= 0.94 + grain * 0.06;
	alpha *= 1.0 - 0.90 * light;
	COLOR = vec4(color, clamp(alpha, 0.0, 0.58));
}
