shader_type canvas_item;
render_mode blend_mix;

// 单 Pass 域扭曲海雾（WebGL2 友好）。
// 视觉灵魂来自参考 fog.gdshader：极慢漂移的 q 域扭曲、big/mid 双尺幅雾团、
// boil 柔和翻涌与底边略厚的青灰雾色；但不再做双 Pass 零均值编码，
// 也不在每像素跑 4 层 FBM，而是采样启动时预烘焙的 256×256 无缝噪声纹理。
uniform sampler2D fog_noise : repeat_enable, filter_linear;

uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform float aspect = 1.7777778;
uniform float fog_density : hint_range(0.0, 1.6) = 0.78;
uniform vec4 city_rect = vec4(384.0, 194.0, 512.0, 356.0);
uniform vec4 mist_color : source_color = vec4(0.62, 0.68, 0.74, 1.0);
uniform vec4 deep_mist : source_color = vec4(0.40, 0.47, 0.53, 1.0);
uniform vec4 warm_light : source_color = vec4(1.0, 0.86, 0.62, 1.0);

uniform vec2 cursor_uv = vec2(-1.0, -1.0);
uniform float cursor_radius = 128.0;
uniform float cursor_strength = 0.0;

const int MAX_LIGHTS = 16;
uniform int light_count = 0;
uniform vec2 light_px[MAX_LIGHTS];
uniform float light_radius[MAX_LIGHTS];
uniform float light_power[MAX_LIGHTS];


float fog_sample(vec2 p) {
	return texture(fog_noise, p).r;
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
		float falloff = clamp(1.0 - dot(delta, delta) / (radius * radius), 0.0, 1.0);
		mask = max(mask, falloff * falloff * light_power[i]);
	}
	return clamp(mask, 0.0, 1.0);
}


void fragment() {
	vec2 uv = UV;
	vec2 px = uv * rect_size;
	// 参考 Shader 的时域降速十倍：雾团慢到几乎看不出在变。
	float t = TIME * 0.1;

	// q 域扭曲：两层低频噪声互相推挤，不用循环 FBM。
	vec2 q = uv * vec2(4.6, 2.7) + vec2(t * 0.28, -t * 0.07);
	float w1 = fog_sample(q * 0.62 + vec2(t * 0.12, 0.0));
	float w2 = fog_sample(q * 0.62 + vec2(7.3, 2.1) - vec2(0.0, t * 0.10));
	float big = fog_sample(q + vec2(w1 * 1.5 - w2 * 0.5, w2 * 0.9));
	float mid = fog_sample(uv * vec2(12.0, 7.0) + vec2(-t * 0.50, t * 0.20) + w1 * 0.6);
	float shape = smoothstep(0.28, 0.84, big * 0.65 + mid * 0.35);
	float boil = mid;

	// 底边略厚只放大振幅，不整体抬高雾幕。
	float thick = mix(0.55, 1.15, smoothstep(0.0, 0.88, uv.y));
	float signal = ((shape - 0.46) * 0.82 + (boil - 0.50) * 0.30) * thick;
	float cloud = smoothstep(-0.18, 0.56, signal);

	// 城外四条来船河道与四角浓雾，城内只留一层薄纱。
	float edge = max(abs(uv.x - 0.5) * 2.0, abs(uv.y - 0.5) * 2.0);
	float outer = smoothstep(0.16, 0.94, edge);
	float city = inside_city(px);
	float basin = mix(1.0, 0.30, city);
	float veil = mix(0.56, 1.0, outer);
	float alpha = fog_density * basin * veil * (0.30 + 0.52 * cloud);
	alpha *= mix(0.86, 1.10, thick);

	// 青灰雾色：主体保持 vec3(0.62, 0.68, 0.74)，浓处略提亮。
	vec3 fog_rgb = mix(vec3(0.62, 0.68, 0.74), vec3(0.80, 0.84, 0.85), cloud * 0.55);
	fog_rgb = mix(deep_mist.rgb, fog_rgb, 0.35 + cloud * 0.65);
	fog_rgb += vec3((boil - 0.5) * 0.035);

	// 暖光挖洞：河灯/香案/泄洪浪与鼠标提灯一起把雾幕柔和拨开。
	float light = light_mask(px);
	fog_rgb = mix(fog_rgb, warm_light.rgb, light * 0.20);
	alpha *= 1.0 - 0.88 * light;

	if (cursor_strength > 0.001) {
		// 以视口高为基准换算半径；椭圆距离保持屏幕比例，不出现生硬正圆孔。
		float cursor_r = max(16.0, cursor_radius) / max(1.0, rect_size.y);
		vec2 delta = (uv - cursor_uv) * vec2(aspect, 1.0);
		float dist = length(delta);
		float edge_noise = mid;
		float soft = 1.0 - smoothstep(cursor_r * 0.22, cursor_r * (0.92 + edge_noise * 0.16), dist);
		alpha *= 1.0 - soft * cursor_strength * 0.86;
		fog_rgb = mix(fog_rgb, mix(fog_rgb, warm_light.rgb, 0.12), soft * cursor_strength);
	}

	COLOR = vec4(fog_rgb, clamp(alpha, 0.0, 0.78));
}
