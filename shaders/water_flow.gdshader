shader_type canvas_item;
render_mode blend_mix;

// 「宋画水图」方向自适应水面。
// 核心约束：所有水纹都以物理像素构建 (along, across) 正交坐标，
// 因此东西河道、南北竖河、窄渠与护城河的水线粗细/波长完全一致，
// 不会因 ColorRect 的长宽比产生横向或纵向拉伸。
//
// flow_mode：
//   0 = 单向直河，沿 flow_dir 流动；
//   1 = 顺时针环城护城河，沿外缘圆角矩形周长流动；
//   2 = 城内干渠，自中央水枢向左右两翼流出（保留旧槽位，当前由 CanalArt 使用同一配方）。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform vec2 flow_dir = vec2(1.0, 0.0);
uniform int flow_mode = 0;
uniform float flow_speed = 1.0;
uniform float pressure : hint_range(0.0, 1.0) = 0.4;
uniform float pressure_b = -1.0;
uniform float tide_lift : hint_range(-1.0, 1.0) = 0.0;
uniform float night_amount : hint_range(0.0, 1.0) = 0.0;

// 矿彩石青底：昼间 #1F6875 / #195461；夜关 #0D2537。
uniform vec4 low_color : source_color = vec4(0.098, 0.329, 0.380, 1.0);
uniform vec4 high_color : source_color = vec4(0.122, 0.408, 0.459, 1.0);
uniform vec4 foam_color : source_color = vec4(0.953, 0.973, 0.965, 1.0);
uniform vec4 shore_color : source_color = vec4(0.330, 0.420, 0.400, 1.0);

// fade_mask 依次控制「上 / 下 / 左 / 右」四边是否启用远端淡出。
uniform vec4 fade_mask = vec4(0.0);
uniform float end_fade_length : hint_range(0.10, 0.45) = 0.26;
uniform float shore_strength : hint_range(0.0, 1.0) = 0.0;
uniform float bank_foam_strength : hint_range(0.0, 1.0) = 0.8;
// 护城河合并水席：在城内矩形（局部坐标）内直接 discard，形成环形水面。
uniform vec4 hole_rect = vec4(-1.0, -1.0, 0.0, 0.0);

// 护城河：把像素映射到外缘圆角矩形的顺时针周长坐标。
// 返回 (沿周长距离 s, 距外岸向内距离 across, 环宽 width)。
vec3 moat_coords(vec2 px) {
	vec2 half_size = rect_size * 0.5;
	vec2 p = px - half_size;
	float corner = clamp(min(half_size.x, half_size.y) * 0.075, 10.0, 30.0);
	float ax = max(1.0, half_size.x - corner);
	float ay = max(1.0, half_size.y - corner);
	float ring_w = 56.0;
	if (hole_rect.z > 0.5) {
		ring_w = min(
			min(hole_rect.x, rect_size.x - hole_rect.x - hole_rect.z),
			min(hole_rect.y, rect_size.y - hole_rect.y - hole_rect.w)
		);
	}
	ring_w = max(8.0, ring_w);

	float s = 0.0;
	float across = 0.0;
	float quarter = 1.57079632679;
	bool corner_zone = abs(p.x) > ax && abs(p.y) > ay;
	if (corner_zone) {
		// 四角圆弧：以圆角圆心为原点，顺时针推进。
		vec2 center = vec2(p.x > 0.0 ? ax : -ax, p.y > 0.0 ? ay : -ay);
		vec2 r = p - center;
		float theta = atan(r.y, r.x);
		across = max(0.0, corner - length(r));
		if (p.x > 0.0 && p.y < 0.0) {
			// 东北角：-90° → 0°
			s = 2.0 * ax + (theta + quarter) * corner;
		} else if (p.x > 0.0 && p.y > 0.0) {
			// 东南角：0° → 90°
			s = 2.0 * ax + quarter * corner + 2.0 * ay + theta * corner;
		} else if (p.x < 0.0 && p.y > 0.0) {
			// 西南角：90° → 180°
			s = 4.0 * ax + quarter * corner + 2.0 * ay + (theta - quarter) * corner;
		} else {
			// 西北角：180° → 270°
			s = 4.0 * ax + 3.0 * quarter * corner + 4.0 * ay + (theta - PI) * corner;
		}
	} else {
		// 直边按最近的外岸决定，不能只看 |x|>ax：护城河内半幅仍在直边带内。
		float d_right = half_size.x - p.x;
		float d_left = p.x + half_size.x;
		float d_bottom = half_size.y - p.y;
		float d_top = p.y + half_size.y;
		if (d_right <= d_left && d_right <= d_top && d_right <= d_bottom) {
			// 东侧：自上而下。
			s = 2.0 * ax + quarter * corner + (p.y + ay);
			across = d_right;
		} else if (d_left <= d_top && d_left <= d_bottom) {
			// 西侧：自下而上。
			s = 4.0 * ax + 3.0 * quarter * corner + 2.0 * ay + (ay - p.y);
			across = d_left;
		} else if (d_top <= d_bottom) {
			// 北侧：自左向右。
			s = p.x + ax;
			across = d_top;
		} else {
			// 南侧：自右向左。
			s = 2.0 * ax + quarter * corner + 2.0 * ay + quarter * corner + (ax - p.x);
			across = d_bottom;
		}
	}
	return vec3(s, across, ring_w);
}

float pressure_value(vec2 uv) {
	if (pressure_b < 0.0) {
		return pressure;
	}
	return mix(pressure, pressure_b, clamp(uv.x, 0.0, 1.0));
}

// 一条断续的宋画行波：正弦弧线 + 沿流向的长短留白。
// 返回 0..1 的线宽遮罩；under_mask 为线下方的暗石青衬影。
vec2 song_stroke(
	float along,
	float across,
	float row_y,
	float period,
	float flow_t,
	float seed,
	float amp,
	float wide
) {
	float phase = (along - flow_t) / period;
	float a = phase * TAU;
	float wander = sin(a + seed * 2.17) * 0.78 + sin(a * 2.0 + 1.73 + seed) * 0.22;
	float y = row_y + wander * amp;
	float dist = abs(across - y);
	float thin = mix(0.72, 1.05, wide);
	float line = 1.0 - smoothstep(thin, thin + 1.10, dist);
	float under = 1.0 - smoothstep(thin + 1.15, thin + 2.55, dist);

	// 断笔：每根水线只保留约 62% 的笔程，留出马远水图的疏朗空白。
	float stroke = fract(phase * 0.92 + seed * 0.371);
	float gate = smoothstep(0.015, 0.075, stroke) * (1.0 - smoothstep(0.625, 0.705, stroke));
	return vec2(line * gate, under * gate);
}

void fragment() {
	vec2 px = UV * rect_size;
	if (hole_rect.z > 0.5) {
		if (px.x > hole_rect.x && px.x < hole_rect.x + hole_rect.z
				&& px.y > hole_rect.y && px.y < hole_rect.y + hole_rect.w) {
			discard;
		}
	}

	vec2 dir = normalize(flow_dir + vec2(0.0001, 0.0001));
	vec2 side = vec2(-dir.y, dir.x);
	float span = max(1.0, dot(rect_size, abs(side)));
	float along = dot(px, dir);
	float across = dot(px, side);
	// 西向 / 南向河的 side 指向负半轴；先平移到 [0, span]，
	// 否则 across 恒为 0，水线会被压成一条贴岸线。
	if (across < 0.0) {
		across += span;
	}
	float across01 = clamp(across / span, 0.0, 1.0);
	float p = pressure_value(UV);

	if (flow_mode == 1) {
		vec3 moat = moat_coords(px);
		along = moat.x;
		across = moat.y;
		span = moat.z;
		across01 = clamp(across / span, 0.0, 1.0);
	} else if (flow_mode == 2) {
		along = abs(px.x - rect_size.x * 0.5);
		across = px.y;
		across01 = clamp(across / max(1.0, rect_size.y), 0.0, 1.0);
	}

	float edge_dist = min(across, span - across);
	float tide_speed = 1.0 + clamp(tide_lift, -1.0, 1.0) * 0.48;
	float tide_bright = 1.0 + clamp(tide_lift, -1.0, 1.0) * 0.22;
	float flow_t = TIME * (14.0 + flow_speed * 34.0) * tide_speed;

	// 横向幅面：窄渠只留中央一笔，宽河三笔错落。
	float wide = step(54.0, span);
	float narrow = 1.0 - wide;

	float color_pressure = clamp(p * 0.75 + 0.35, 0.0, 1.0);
	vec3 base = mix(low_color.rgb, high_color.rgb, smoothstep(0.0, 0.80, color_pressure));
	// 夜关压成靛青墨河，只留月白水线。
	vec3 night_base = mix(vec3(0.051, 0.145, 0.216), vec3(0.086, 0.220, 0.286), smoothstep(0.0, 0.9, p));
	base = mix(base, night_base, night_amount);

	// 中心深水带：极轻的压暗，让石青底有呼吸。
	float center_band = 1.0 - smoothstep(0.30, 0.62, abs(across01 - 0.5));
	base = mix(base, base * 0.86, center_band * 0.60);

	// 贴岸深石青岸影。
	float shore_shadow = smoothstep(0.0, 9.0, edge_dist);
	base *= mix(0.70, 1.0, shore_shadow);

	vec3 col = base;
	vec3 line_col = mix(foam_color.rgb, vec3(0.68, 0.84, 0.85), 0.38);
	line_col = mix(line_col, vec3(0.86, 0.95, 0.94), night_amount * 0.35);
	vec3 under_col = mix(base * 0.35, vec3(0.02, 0.10, 0.13), 0.55);

	float period = mix(58.0, 84.0, wide);
	float amp = mix(2.6, 5.2, wide);
	float line_alpha = (0.38 + p * 0.28) * tide_bright;
	float foam_alpha = 0.26 + p * 0.22;

	// 宽河五笔错落交织；窄渠只保留中央一笔，避免糊成一团。
	vec2 c1 = song_stroke(along, across, span * 0.50, period, flow_t, 0.0, amp, wide);
	vec2 c2 = song_stroke(along, across, span * 0.255, period, flow_t + period * 0.31, 1.7, amp * 0.86, wide);
	vec2 c3 = song_stroke(along, across, span * 0.745, period, flow_t + period * 0.63, 3.1, amp * 0.92, wide);
	vec2 c4 = song_stroke(along, across, span * 0.145, period, flow_t + period * 0.17, 4.6, amp * 0.66, wide);
	vec2 c5 = song_stroke(along, across, span * 0.855, period, flow_t + period * 0.79, 5.8, amp * 0.70, wide);
	float line_mask = c1.x + (c2.x + c3.x + c4.x + c5.x) * wide;
	float under_mask = c1.y + (c2.y + c3.y + c4.y + c5.y) * wide;

	col = mix(col, under_col, clamp(under_mask, 0.0, 1.0) * 0.60);
	col = mix(col, line_col, clamp(line_mask, 0.0, 1.0) * line_alpha);

	// 一条极淡的连续水脉，补足远看时的流向连贯性。
	float thread_y = span * 0.50 + sin(along * 0.026 - flow_t * 0.55) * amp * 0.55;
	float thread_line = 1.0 - smoothstep(0.40, 1.05, abs(across - thread_y));
	col = mix(col, line_col, thread_line * (0.10 + p * 0.10));

	// 弧形水脊：在行波节点处点一笔短弧，模拟马远水图的卷浪。
	float crest_phase = fract((along - flow_t * 0.92) / (period * 1.55) + 0.18);
	float crest_arc = 1.0 - smoothstep(0.0, 0.055, abs(crest_phase - 0.5));
	float crest_y = span * 0.50 - amp * 0.95;
	float crest_line = (1.0 - smoothstep(0.55, 1.35, abs(across - crest_y))) * crest_arc * wide;
	col = mix(col, line_col, crest_line * (0.18 + p * 0.15));

	// 贴岸月白微沫：断续细线，随潮汐涨落微微呼吸。
	float foam_offset = 2.2 + max(tide_lift, 0.0) * 1.6;
	float bank_distance = abs(edge_dist - foam_offset);
	float bank_line = 1.0 - smoothstep(0.45, 1.35, bank_distance);
	float bank_dash = step(0.30, fract((along - flow_t * 1.25) / 27.0 + across01 * 0.7));
	float bank_wobble = 0.70 + 0.30 * sin(along * 0.083 - flow_t * 0.42);
	float bank_foam = bank_line * bank_dash * bank_wobble * bank_foam_strength;
	col = mix(col, line_col, bank_foam * foam_alpha);

	// 外河道两岸：极细青灰岸线，随远端一起淡出。
	float shore_line = (1.0 - smoothstep(0.65, 1.85, edge_dist)) * shore_strength;
	col = mix(col, shore_color.rgb, shore_line * 0.40);

	// 远端入纸 / 入雾：长渐变 + 解析微扰，替代逐像素噪声采样。
	float fade_length = clamp(end_fade_length, 0.10, 0.45);
	float end_fade = 1.0;
	if (fade_mask.x > 0.5) {
		end_fade *= smoothstep(0.0, fade_length, UV.y);
	}
	if (fade_mask.y > 0.5) {
		end_fade *= 1.0 - smoothstep(1.0 - fade_length, 1.0, UV.y);
	}
	if (fade_mask.z > 0.5) {
		end_fade *= smoothstep(0.0, fade_length, UV.x);
	}
	if (fade_mask.w > 0.5) {
		end_fade *= 1.0 - smoothstep(1.0 - fade_length, 1.0, UV.x);
	}
	float fade_noise = 0.5
		+ 0.26 * sin(UV.x * 41.0 + UV.y * 17.0 + TIME * 0.020)
		+ 0.20 * sin(UV.x * 13.0 - UV.y * 29.0 - TIME * 0.015);
	float far_amount = clamp(1.0 - end_fade, 0.0, 1.0);
	end_fade = smoothstep(0.0, 1.0, end_fade * mix(1.0, 0.72 + fade_noise * 0.28, smoothstep(0.30, 1.0, far_amount)));

	COLOR = vec4(col, 0.91 * end_fade);
}
