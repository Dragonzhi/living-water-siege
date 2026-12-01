shader_type canvas_item;
render_mode blend_mix;

// 「墨岚纸雕 · 三层剪影」海雾幕
// ---------------------------------------------------------------
// 纯解析 SDF + 单次纸纹采样：不做 FBM 循环、不做多 Pass。
// 1. 以护城河外沿的圆角矩形 SDF 为清晰守望区，区内 100% 通透；
// 2. 三层纸雕从近到远依次为暖灰浅雾 / 冷青灰云岚 / 封江厚雾，
//    每层各有低频三角波起伏、1.5px 勾边与向内投影；
// 3. fog_density 驱动三层边界从画外向护城河收拢，形成卷轴合拢式起雾；
// 4. 光标提灯、泄洪浪与河灯用 smin 平滑并集推开纸雕轮廓；
// 5. 望楼信标以局部 alpha 轻揭，让朱砂倒计时穿雾可见。
// WebGL2 预算：1 次纹理采样 + 8 个 clearer + 3 组解析波形。

uniform sampler2D fog_noise : repeat_enable, filter_linear;

uniform vec2 viewport_size = vec2(1280.0, 720.0);
uniform vec2 clear_center_px = vec2(640.0, 360.0);
uniform vec2 clear_half_size_px = vec2(354.0, 276.0);
uniform float clear_corner = 42.0;
uniform float fog_density : hint_range(0.0, 1.2) = 0.0;
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;

// 三层纸雕色阶（青绿矿彩宣纸体系）
uniform vec4 tier1_color : source_color = vec4(0.8745, 0.8667, 0.8275, 1.0); // #DFDDD3
uniform vec4 tier2_color : source_color = vec4(0.8000, 0.8353, 0.8392, 1.0); // #CCD5D6
uniform vec4 tier3_color : source_color = vec4(0.8471, 0.8745, 0.8745, 1.0); // #D8DFDF
uniform vec4 rim_color : source_color = vec4(0.3690, 0.4590, 0.4780, 1.0);   // #5E757A
uniform vec4 shadow_color : source_color = vec4(0.0940, 0.1330, 0.1650, 1.0); // #18222A

// 夜间沉色：深靛青灰，不发白
uniform vec4 night_tier1 : source_color = vec4(0.1450, 0.1800, 0.2200, 1.0);
uniform vec4 night_tier2 : source_color = vec4(0.1140, 0.1490, 0.1880, 1.0);
uniform vec4 night_tier3 : source_color = vec4(0.0860, 0.1180, 0.1530, 1.0);

// 三层相对清晰区外沿的像素距离
uniform float tier1_offset = 2.0;
uniform float tier2_offset = 44.0;
uniform float tier3_offset = 92.0;

// 零延迟提灯拨雾
uniform vec2 cursor_px = vec2(-99999.0, -99999.0);
uniform float cursor_radius = 108.0;
uniform float cursor_active = 0.0;

// 泄洪浪 / 河灯等破雾通道
const int MAX_CLEARERS = 8;
uniform int clearer_count = 0;
uniform vec2 clearer_px[MAX_CLEARERS];
uniform float clearer_radius[MAX_CLEARERS];
uniform float clearer_strength[MAX_CLEARERS];

// 望楼信标：只局部减淡，不整块挖空
uniform vec2 beacon_px = vec2(-99999.0, -99999.0);
uniform float beacon_radius = 70.0;
uniform float beacon_strength = 0.0;

// 泄洪浪破雾走廊：从水门闸口外缘到浪头的胶囊线段。
// 与中心清晰区做多项式 smin，三层纸雕沿浪潮路径整段劈开，不再留下孤立圆洞。
const int MAX_CORRIDORS = 4;
uniform int corridor_count = 0;
uniform vec2 corridor_start_px[MAX_CORRIDORS];
uniform vec2 corridor_end_px[MAX_CORRIDORS];
uniform float corridor_radius[MAX_CORRIDORS];
uniform float corridor_strength[MAX_CORRIDORS];


float sd_rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}


// 多项式 smin：让纸雕轮廓被圆形拨雾场柔和顶开，而不是硬扣圆洞。
// 清晰区 = 护城河圆角矩形 ∪ 拨雾圆，因此用平滑并集。
float smin(float a, float b, float k) {
	float kk = max(k, 0.001);
	float h = clamp(0.5 + 0.5 * (b - a) / kk, 0.0, 1.0);
	return mix(b, a, h) - kk * h * (1.0 - h);
}


// 胶囊距离场：点到线段的最短距离。
float sd_capsule(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
	return length(pa - ba * h);
}


// 2~3 组低频三角波：手工纸雕的有机起伏与极慢视差呼吸。
float paper_wave(vec2 px, float phase, float amp, float freq, float speed) {
	float t = TIME * speed;
	float drift = sin(px.x * freq + phase + t) * 0.55
		+ cos(px.y * freq * 0.87 - phase * 0.6 - t * 0.83) * 0.30
		+ sin((px.x + px.y) * freq * 0.51 + phase * 1.37 + t * 0.61) * 0.15;
	return drift * amp;
}


void fragment() {
	vec2 px = UV * viewport_size;

	// 1. 清晰守望区：护城河外沿 + 呼吸边（由脚本按相机变换换算）
	float d = sd_rounded_box(px - clear_center_px, clear_half_size_px, clear_corner);

	// 2. 光标 / 泄洪浪 / 河灯：SDF 平滑布尔推开三层轮廓
	if (cursor_active > 0.001) {
		float cd = length(px - cursor_px) - max(24.0, cursor_radius);
		d = smin(d, cd, 12.0);
	}
	for (int i = 0; i < MAX_CLEARERS; i++) {
		if (i >= clearer_count) {
			break;
		}
		float radius = max(16.0, clearer_radius[i]);
		float cd = length(px - clearer_px[i]) - radius;
		float weight = clamp(clearer_strength[i], 0.0, 1.0);
		d = smin(d, cd, mix(4.0, 14.0, weight));
	}
	// 走廊与护城河清晰区平滑并集：k≈26–32px，纸雕边线与投影顺着浪路自然分开。
	for (int i = 0; i < MAX_CORRIDORS; i++) {
		if (i >= corridor_count) {
			break;
		}
		float radius = max(12.0, corridor_radius[i]);
		float cd = sd_capsule(px, corridor_start_px[i], corridor_end_px[i]) - radius;
		float weight = clamp(corridor_strength[i], 0.0, 1.0);
		d = smin(d, cd, mix(26.0, 32.0, weight));
	}

	// 3. 起雾 / 散雾：三层边界从画外向护城河收拢
	float reveal = smoothstep(0.0, 0.78, fog_density);
	float push = (1.0 - reveal) * (max(viewport_size.x, viewport_size.y) * 1.15 + 420.0);
	float t1 = push + tier1_offset + paper_wave(px, 0.0, 4.0, 0.0130, 0.100);
	float t2 = push + tier2_offset + paper_wave(px, 2.1, 6.5, 0.0105, 0.130);
	float t3 = push + tier3_offset + paper_wave(px, 4.4, 9.0, 0.0088, 0.085);
	float d1 = d - t1;
	float d2 = d - t2;
	float d3 = d - t3;

	float m1 = smoothstep(-1.2, 1.2, d1);
	float m2 = smoothstep(-1.2, 1.2, d2);
	float m3 = smoothstep(-1.2, 1.2, d3);

	// 4. 由内到外叠色：近雾暖灰、中雾冷青、外雾厚海雾
	vec3 c1 = mix(tier1_color.rgb, night_tier1.rgb, night_mix);
	vec3 c2 = mix(tier2_color.rgb, night_tier2.rgb, night_mix);
	vec3 c3 = mix(tier3_color.rgb, night_tier3.rgb, night_mix);
	vec3 base = c1;
	float alpha = 0.76 * m1;
	base = mix(base, c2, m2);
	alpha = mix(alpha, 0.92, m2);
	base = mix(base, c3, m3);
	alpha = mix(alpha, 0.985, m3);

	// 5. 纸雕阶梯投影：外层向下一层内侧投 18~24px 柔影
	float sh2 = (1.0 - smoothstep(0.0, 18.0, max(0.0, t2 - d))) * step(d, t2);
	float sh3 = (1.0 - smoothstep(0.0, 24.0, max(0.0, t3 - d))) * step(d, t3);
	float shadow = max(sh2 * 0.16, sh3 * 0.16) * m1;
	base = mix(base, shadow_color.rgb, shadow);

	// 6. 1.5px 淡青墨剪影勾线
	float rim = max(
		1.0 - smoothstep(0.4, 1.7, abs(d1)),
		max(
			1.0 - smoothstep(0.4, 1.7, abs(d2)),
			1.0 - smoothstep(0.4, 1.7, abs(d3))
		)
	);
	vec3 rim_tint = mix(rim_color.rgb, vec3(0.42, 0.55, 0.60), night_mix);
	base = mix(base, rim_tint, rim * 0.52 * clamp(alpha * 1.8, 0.0, 1.0));

	// 7. 单次预烘焙宣纸 / 柔噪纹理，沿极慢风向微飘
	float grain = texture(fog_noise, px * 0.0038 + vec2(TIME * 0.0018, -TIME * 0.0011)).r;
	base *= 0.965 + grain * 0.070;
	alpha *= 0.994 + (grain - 0.5) * 0.012;

	// 8. 清晰区内侧 18px 纸雕投影：只落在护城河外的呼吸边上，
	//    让第一层纸沿看起来是“压”在纸面上的，而不是平贴。
	float inner_shadow = (1.0 - smoothstep(0.0, 18.0, -d)) * step(d, 0.0);
	if (inner_shadow > 0.001) {
		float inner_alpha = inner_shadow * 0.10;
		if (inner_alpha > alpha) {
			base = shadow_color.rgb;
			alpha = inner_alpha;
		}
	}

	// 9. 望楼信标：中心减淡约九成，边缘柔和收口，朱砂倒计时不被雾吃掉
	if (beacon_strength > 0.001) {
		float bd = length(px - beacon_px) - max(8.0, beacon_radius);
		float hole = 1.0 - smoothstep(-beacon_radius * 0.55, 0.0, bd);
		alpha *= 1.0 - clamp(hole * beacon_strength, 0.0, 1.0);
	}

	alpha *= smoothstep(0.0, 0.15, fog_density);
	COLOR = vec4(base, clamp(alpha, 0.0, 0.985));
}
