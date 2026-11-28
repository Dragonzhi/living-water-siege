shader_type canvas_item;
render_mode blend_mix;

// 可替换的海雾天气层（数据驱动：sea_fog.mode = constant / dynamic / random）。
// 该 Shader 是独立槽位：后续可直接替换本文件或在关卡配置中换材质，
// 只要保留 cursor_uv / fog_density / light_px 等 uniform 即可无缝接入光照。
//
// 视觉：城外四条来船河道与边角浓雾，城内只留一层薄纱；
// 鼠标提灯、河灯、香案与泄洪浪在雾幕上挖出柔边暖洞，被照到的敌船立刻显形。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform float fog_density : hint_range(0.0, 1.6) = 0.78;
uniform vec4 city_rect = vec4(384.0, 194.0, 512.0, 356.0);
uniform vec4 mist_color : source_color = vec4(0.74, 0.81, 0.79, 1.0);
uniform vec4 deep_mist : source_color = vec4(0.42, 0.52, 0.53, 1.0);
uniform vec4 warm_light : source_color = vec4(1.0, 0.86, 0.62, 1.0);

uniform vec2 cursor_uv = vec2(-1.0, -1.0);
uniform float cursor_radius = 128.0;
uniform float cursor_strength = 0.0;

const int MAX_LIGHTS = 16;
uniform int light_count = 0;
uniform vec2 light_px[MAX_LIGHTS];
uniform float light_radius[MAX_LIGHTS];
uniform float light_power[MAX_LIGHTS];


float hash21(vec2 p) {
	p = fract(p * vec2(127.13, 311.71));
	p += dot(p, p + 41.73);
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


float inside_city(vec2 px) {
	vec2 min_p = city_rect.xy;
	vec2 max_p = city_rect.xy + city_rect.zw;
	float x = smoothstep(min_p.x - 46.0, min_p.x + 18.0, px.x)
		* (1.0 - smoothstep(max_p.x - 18.0, max_p.x + 46.0, px.x));
	float y = smoothstep(min_p.y - 46.0, min_p.y + 18.0, px.y)
		* (1.0 - smoothstep(max_p.y - 18.0, max_p.y + 46.0, px.y));
	return x * y;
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
		vec2 delta = px - cursor_uv * rect_size;
		float radius = max(cursor_radius, 1.0);
		float falloff = clamp(1.0 - dot(delta, delta) / (radius * radius), 0.0, 1.0);
		mask = max(mask, falloff * falloff * cursor_strength);
	}
	return clamp(mask, 0.0, 1.0);
}


void fragment() {
	vec2 uv = UV;
	vec2 px = uv * rect_size;
	float t = TIME;
	vec2 p = uv * vec2(2.1, 1.65);

	// 海雾比夜雾更慢、更厚：低频噪声叠两条解析长波，避免滚动感。
	float drift = value_noise(p + vec2(t * 0.014, -t * 0.008)) * 0.62;
	drift += sin(p.x * 1.25 + p.y * 1.9 + t * 0.017) * 0.16;
	drift += sin(p.x * 2.6 - p.y * 0.9 - t * 0.012 + 2.1) * 0.09;
	drift += 0.08;

	float edge = max(abs(uv.x - 0.5) * 2.0, abs(uv.y - 0.5) * 2.0);
	float outer = smoothstep(0.16, 0.94, edge);
	float city = inside_city(px);
	// 城内只保留 26% 的薄雾，城外河道与四角浓雾压境。
	float basin = mix(1.0, 0.26, city);
	float veil = mix(0.36, 1.0, outer);
	float smoke = smoothstep(0.24, 0.62, drift);

	vec3 color = mix(deep_mist.rgb, mist_color.rgb, smoke);
	color = mix(color, mist_color.rgb, city * 0.12);
	float grain = hash21(floor(uv * rect_size * 0.38)) - 0.5;
	color += vec3(grain * 0.010);

	float alpha = fog_density * basin * veil * (0.30 + smoke * 0.52);
	alpha *= 0.95 + grain * 0.05;

	// 暖光挖洞：雾幕减淡、雾色转暖，被照到的水面与船体显形。
	float light = light_mask(px);
	color = mix(color, warm_light.rgb, light * 0.22);
	alpha *= 1.0 - 0.92 * light;
	COLOR = vec4(color, clamp(alpha, 0.0, 0.72));
}
