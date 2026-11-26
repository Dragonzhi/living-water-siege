shader_type canvas_item;
render_mode blend_mix;

// 稻田叠加层：风浪、干裂纹、涝淹水膜、燃烧橙红边缘与扫田金光。
// 基础田埂与稻穗仍由 RiceField.gd 绘制，本 Shader 负责矿彩矿物质的动态层。
uniform vec2 rect_size = vec2(176.0, 112.0);
uniform float moisture : hint_range(0.0, 1.0) = 0.5;
uniform float growth : hint_range(0.0, 1.0) = 0.2;
uniform float burn : hint_range(0.0, 1.0) = 0.0;
uniform float highlight : hint_range(0.0, 1.0) = 0.0;
uniform vec4 gold_color : source_color = vec4(0.910, 0.710, 0.157, 1.0);
uniform vec4 sprout_color : source_color = vec4(0.337, 0.600, 0.306, 1.0);
uniform vec4 flood_color : source_color = vec4(0.165, 0.482, 0.549, 1.0);
uniform vec4 dry_color : source_color = vec4(0.349, 0.259, 0.176, 1.0);
uniform vec4 ember_color : source_color = vec4(1.0, 0.360, 0.100, 1.0);


float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}


float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
	return length(pa - ba * h);
}


void fragment() {
	vec2 uv = UV;
	float grain = hash21(floor(uv * rect_size * 0.22 + TIME * 0.35));

	// 稻浪风痕：量化为硬边光带
	float wind = sin(uv.x * 26.0 + TIME * 1.7 + sin(uv.y * 12.0 - TIME * 0.75) * 1.7);
	float bands = floor((wind * 0.5 + 0.5) * 4.0) / 4.0;
	float sheen = smoothstep(0.75, 0.82, bands) * (0.022 + growth * 0.055 + grain * 0.018);
	vec3 gold = mix(sprout_color.rgb, gold_color.rgb, smoothstep(0.42, 1.0, growth));
	vec3 col = gold;
	float alpha = sheen;

	// 干裂龟纹
	float dry_amount = 1.0 - smoothstep(0.12, 0.32, moisture);
	float crack = 0.0;
	crack = max(crack, 1.0 - smoothstep(0.004, 0.012, sd_segment(uv, vec2(0.13, 0.16), vec2(0.26, 0.45))));
	crack = max(crack, 1.0 - smoothstep(0.004, 0.012, sd_segment(uv, vec2(0.26, 0.45), vec2(0.21, 0.72))));
	crack = max(crack, 1.0 - smoothstep(0.004, 0.012, sd_segment(uv, vec2(0.62, 0.19), vec2(0.75, 0.45))));
	crack = max(crack, 1.0 - smoothstep(0.004, 0.012, sd_segment(uv, vec2(0.75, 0.45), vec2(0.67, 0.76))));
	crack = max(crack, 1.0 - smoothstep(0.004, 0.012, sd_segment(uv, vec2(0.45, 0.74), vec2(0.36, 0.54))));
	float crack_alpha = crack * dry_amount * 0.55;
	col = mix(col, dry_color.rgb, dry_amount * 0.7);
	alpha = max(alpha, crack_alpha);

	// 涝淹水膜与横向水纹
	float flood = smoothstep(0.74, 0.86, moisture);
	float flood_wave = sin(uv.x * 21.0 + uv.y * 8.0 - TIME * 2.3);
	float flood_band = smoothstep(0.65, 0.72, floor((flood_wave * 0.5 + 0.5) * 3.0) / 3.0);
	float flood_alpha = flood * (0.13 + flood_band * 0.11);
	col = mix(col, flood_color.rgb, flood_band * 0.42);
	alpha = max(alpha, flood_alpha);

	// 燃烧：沿田缘闪烁的橙红硬边
	float edge = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	float rim = 1.0 - smoothstep(0.0, 0.16, edge);
	float flicker = 0.55 + 0.45 * sin(TIME * 17.0 + uv.x * 39.0 + uv.y * 23.0);
	float burn_alpha = burn * max(rim * 0.82, 0.12 * flicker);
	vec3 burn_col = mix(ember_color.rgb, vec3(1.0, 0.82, 0.28), flicker);
	col = mix(col, burn_col, burn_alpha);
	alpha = max(alpha, burn_alpha);

	// 窥望扫中健康稻田时的金色涟漪
	float hi_band = smoothstep(0.25, 0.9, sin(uv.y * 17.0 - TIME * 7.0) * 0.5 + 0.5);
	float hi_alpha = highlight * (0.18 + hi_band * 0.32);
	col = mix(col, gold_color.rgb, highlight * 0.55);
	alpha = max(alpha, hi_alpha);

	COLOR = vec4(col, clamp(alpha, 0.0, 0.82));
}
