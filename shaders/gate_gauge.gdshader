shader_type canvas_item;

// 三节石刻水尺：整块组件在单次 draw call 内完成槽底、连续水柱、
// 1/3 与 2/3 分格线、2px 墨框、满格月白流光与夜间金边。

uniform vec2 rect_px = vec2(72.0, 22.0);
uniform float gauge_scale = 1.0;
uniform float vertical = 0.0;
uniform float fill_ratio = 0.0;
uniform vec4 tier_color : source_color = vec4(0.176, 0.541, 0.600, 1.0);
uniform vec4 border_color : source_color = vec4(0.102, 0.125, 0.149, 1.0);
uniform vec4 inset_color : source_color = vec4(0.145, 0.180, 0.200, 1.0);
uniform float night = 0.0;
uniform float glow = 0.0;
uniform float time_s = 0.0;

float sd_round_box(vec2 p, vec2 half_size, float radius) {
	vec2 q = abs(p) - half_size + vec2(radius);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

void fragment() {
	vec2 p = UV * rect_px - rect_px * 0.5;
	float scale = max(gauge_scale, 0.001);
	vec2 half_size = vec2(29.0, 5.25) * scale;
	if (vertical > 0.5) {
		half_size = half_size.yx;
	}
	float length_px = 58.0 * scale;
	float thick = 10.5 * scale;
	float usable = length_px - 3.0 * scale;
	float radius = 4.0 * scale;

	float d_outer = sd_round_box(p, half_size, radius);
	float d_groove = sd_round_box(p, half_size - vec2(1.2 * scale), 3.0 * scale);
	float d_fill = sd_round_box(p, half_size - vec2(1.5 * scale), 2.2 * scale);

	vec4 col = vec4(0.0);
	float alpha = 0.0;

	// 满格月白柔光：槽外一圈呼吸光晕。
	if (glow > 0.001) {
		float halo = (1.0 - smoothstep(-1.0 * scale, 7.0 * scale, d_outer)) * (0.10 + 0.08 * glow);
		col.rgb = vec3(0.953, 0.973, 0.965);
		alpha = clamp(halo, 0.0, 0.22);
	}

	// 深墨圆角石刻底座。
	if (d_outer < 0.0) {
		col.rgb = border_color.rgb;
		alpha = 1.0;
	}
	// 石槽。
	if (d_groove < 0.0) {
		col.rgb = inset_color.rgb;
		alpha = 1.0;
	}

	// 沿轴连续填充：水平门左→右，竖直门下→上。
	float axis;
	if (vertical > 0.5) {
		axis = (half_size.y - 1.5 * scale - p.y) / usable;
	} else {
		axis = (p.x + half_size.x - 1.5 * scale) / usable;
	}
	float perp = vertical > 0.5 ? abs(p.x) : abs(p.y);
	float perp_limit = thick * 0.5 - 1.2 * scale;

	if (d_groove < 0.0 && axis >= 0.0 && axis <= fill_ratio && perp <= perp_limit) {
		col.rgb = tier_color.rgb;
		alpha = 1.0;
		// 水柱受光边一线浅高光。
		float light_coord = vertical > 0.5 ? (p.x + thick * 0.5) : (p.y + thick * 0.5);
		if (light_coord < 2.2 * scale) {
			col.rgb = mix(col.rgb, vec3(0.953, 0.973, 0.965), 0.30);
		}
	}

	// 两道 2px 深墨分格线，压在填充之上。
	float divider_width = 2.0 * scale;
	if (axis >= 0.0 && axis <= 1.0) {
		if (abs(axis - 1.0 / 3.0) * usable < divider_width * 0.5
				|| abs(axis - 2.0 / 3.0) * usable < divider_width * 0.5) {
			if (d_groove < 0.0) {
				col.rgb = border_color.rgb;
				alpha = 1.0;
			}
		}
	}

	// 满格时一道月白流光沿水柱巡游。
	if (glow > 0.001 && d_groove < 0.0 && axis >= 0.0 && axis <= 1.0) {
		float sheen = fract(time_s * 0.16);
		if (abs(axis - sheen) * usable < 1.1 * scale) {
			col.rgb = vec3(0.953, 0.973, 0.965);
			alpha = 0.9;
		}
	}

	// 2px 墨框与夜间淡金内边。
	if (d_outer < 0.0 && d_outer > -2.0 * scale) {
		col.rgb = border_color.rgb;
		alpha = 1.0;
	}
	if (night > 0.5 && d_groove < 0.0 && d_groove > -0.9 * scale) {
		col.rgb = mix(col.rgb, vec3(1.0, 0.827, 0.478), 0.34);
	}

	float cover = 1.0 - smoothstep(-1.1 * scale, 1.1 * scale, d_outer);
	COLOR = vec4(col.rgb, alpha * cover);
}
