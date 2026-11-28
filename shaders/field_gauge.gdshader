shader_type canvas_item;

// 稻田底部木埂水平水位安全尺：槽底、25%–78% 翠绿安全区、
// 两道浅米色刻线、左→右水柱与深墨外框全部在一次 draw call 内完成。

uniform vec2 rect_px = vec2(180.0, 13.0);
uniform float moisture = 0.5;
uniform float night = 0.0;
uniform vec4 dry_color : source_color = vec4(0.722, 0.518, 0.298, 1.0);
uniform vec4 safe_color : source_color = vec4(0.263, 0.722, 0.494, 1.0);
uniform vec4 flood_color : source_color = vec4(0.161, 0.502, 0.725, 1.0);
uniform vec4 slot_day : source_color = vec4(0.173, 0.204, 0.235, 1.0);
uniform vec4 slot_night : source_color = vec4(0.071, 0.106, 0.149, 1.0);
uniform vec4 ink : source_color = vec4(0.102, 0.125, 0.149, 1.0);
uniform vec4 tick_color : source_color = vec4(0.960, 0.980, 0.940, 0.92);
uniform vec4 paper_light : source_color = vec4(0.969, 0.945, 0.894, 1.0);

float sd_round_box(vec2 p, vec2 half_size, float radius) {
	vec2 q = abs(p) - half_size + vec2(radius);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

void fragment() {
	vec2 p = UV * rect_px;
	vec2 center = rect_px * 0.5;
	// 外圈留 2px，让 25%/78% 刻线可以微微出槽。
	vec2 half_slot = center - vec2(2.0);
	float d_slot = sd_round_box(p - center, half_slot, 2.0);
	vec2 inner_half = half_slot - vec2(1.5);
	float d_inner = sd_round_box(p - center, inner_half, 1.6);

	vec4 col = vec4(0.0);
	float alpha = 0.0;

	if (d_slot < 0.0) {
		float aa = 1.0 - smoothstep(-0.8, 0.8, d_slot);
		col = mix(slot_day, slot_night, night);
		alpha = aa;
	}

	// 安全区淡翠绿底。
	if (d_inner < 0.0) {
		float x0 = center.x - inner_half.x + inner_half.x * 2.0 * 0.25;
		float x1 = center.x - inner_half.x + inner_half.x * 2.0 * 0.78;
		if (p.x >= x0 && p.x <= x1) {
			vec3 band = safe_color.rgb;
			float band_alpha = mix(0.22, 0.16, night);
			col = vec4(mix(col.rgb, band, band_alpha), 1.0);
		}
	}

	// 左→右水柱。
	float ratio = clamp(moisture, 0.0, 1.0);
	vec3 water = safe_color.rgb;
	if (moisture < 0.25) {
		water = dry_color.rgb;
	} else if (moisture > 0.78) {
		water = flood_color.rgb;
	}
	float inner_left = center.x - inner_half.x;
	float water_right = inner_left + inner_half.x * 2.0 * ratio;
	if (p.x >= inner_left && p.x <= water_right && abs(p.y - center.y) <= inner_half.y) {
		col = vec4(water, 1.0);
		// 水面顶部一线浅高光。
		if (p.y <= center.y - inner_half.y + 1.4) {
			col.rgb = mix(col.rgb, paper_light.rgb, 0.42);
		}
	}

	// 25% 与 78% 两道高对比刻线，微出槽沿。
	float tick_top = 2.0 - 1.6;
	float tick_bottom = rect_px.y - 2.0 + 1.6;
	for (int i = 0; i < 2; i++) {
		float t = i == 0 ? 0.25 : 0.78;
		float tx = inner_left + inner_half.x * 2.0 * t;
		if (abs(p.x - tx) <= 1.3 && p.y >= tick_top && p.y <= tick_bottom) {
			col = vec4(ink.rgb, 0.55);
			if (abs(p.x - tx) <= 0.7) {
				col = tick_color;
			}
			alpha = 1.0;
		}
	}

	// 深墨外框 1.6px。
	if (d_slot < 0.0 && d_slot > -1.6) {
		col = ink;
		alpha = 1.0;
	}

	COLOR = vec4(col.rgb, alpha);
}
