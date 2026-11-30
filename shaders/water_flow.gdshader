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

// 护城河外缘圆角（水席局部像素）。主界面十字水席与局内环城水席共用同一半径；
// <=0 时按水席短边自动推导，保证不同城体尺寸下圆角比例一致。
uniform float moat_corner = -1.0;

// 主界面预览专用：一张「十字水席」同时容纳环城护城河与东西南北四条外河。
// 五个区域共用同一套水纹函数，只切换区域局部坐标，因此河口不会出现两条
// ColorRect 的 alpha 叠缝或贴岸白边。
uniform int cross_mode = 0;
uniform vec4 cross_fort = vec4(0.0);        // 城体矩形（水席局部像素）
uniform float cross_moat_pad = 64.0;
uniform float cross_half_wall = 11.0;
uniform float cross_river_half = 34.0;
// 护城河环带内、外河穿越段的水色压力。局内让河口与外侧河道完全同色；
// 主界面十字水席不需要（保持 -1，沿用 pressure）。
uniform float mouth_pressure = -1.0;

// 护城河外缘圆角半径：显式传入时以显式值为准，否则按主界面同一公式推导。
float moat_corner_radius(vec2 half_size) {
	if (moat_corner > 0.0) {
		return moat_corner;
	}
	return clamp(min(half_size.x, half_size.y) * 0.075, 10.0, 30.0);
}


// 圆角矩形 SDF：四角之外为正，直边与内部为负。
float rounded_rect_distance(vec2 p, vec2 half_size, float radius) {
	vec2 q = abs(p) - (half_size - vec2(radius));
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}


// 护城河：把像素映射到外缘圆角矩形的顺时针周长坐标。
// 返回 (沿周长距离 s, 距外岸向内距离 across, 环宽 width)。
vec3 moat_coords_rect(vec2 p, vec2 size, vec4 hole) {
	vec2 half_size = size * 0.5;
	float corner = moat_corner_radius(half_size);
	float ax = max(1.0, half_size.x - corner);
	float ay = max(1.0, half_size.y - corner);
	float ring_w = 56.0;
	if (hole.z > 0.5) {
		ring_w = min(
			min(hole.x, size.x - hole.x - hole.z),
			min(hole.y, size.y - hole.y - hole.w)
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

vec3 moat_coords(vec2 px) {
	return moat_coords_rect(px - rect_size * 0.5, rect_size, hole_rect);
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
	bool cross = cross_mode == 1;
	int region = 0; // 0 普通水席；1 护城河；2 西河；3 东河；4 北河；5 南河
	float mouth = 0.0;
	float edge_fade = 1.0;
	// 外河穿过护城河环带的延长水道：0 无，1 西，2 东，3 北，4 南。
	int corridor_side = 0;
	vec2 moat_origin = vec2(0.0);
	vec2 moat_size = vec2(0.0);
	vec2 moat_end = vec2(0.0);
	vec2 cross_center = vec2(0.0);

	if (cross) {
		cross_center = cross_fort.xy + cross_fort.zw * 0.5;
		moat_origin = cross_fort.xy - vec2(cross_moat_pad);
		moat_size = cross_fort.zw + vec2(cross_moat_pad * 2.0);
		moat_end = moat_origin + moat_size;
		vec2 hole_origin = cross_fort.xy - vec2(cross_half_wall);
		vec2 hole_end = cross_fort.xy + cross_fort.zw + vec2(cross_half_wall);
		bool in_moat = px.x >= moat_origin.x && px.x <= moat_end.x
			&& px.y >= moat_origin.y && px.y <= moat_end.y;
		bool in_hole = px.x > hole_origin.x && px.x < hole_end.x
			&& px.y > hole_origin.y && px.y < hole_end.y;
		// 外岸圆角：与静态石沿的圆角同心，避免水面仍然是尖角矩形。
		vec2 moat_half = moat_size * 0.5;
		vec2 moat_local = px - (moat_origin + moat_half);
		float corner = moat_corner_radius(moat_half);
		bool in_round = rounded_rect_distance(moat_local, moat_half, corner) <= 0.0;
		bool west = px.x < moat_origin.x && abs(px.y - cross_center.y) <= cross_river_half;
		bool east = px.x > moat_end.x && abs(px.y - cross_center.y) <= cross_river_half;
		bool north = px.y < moat_origin.y && abs(px.x - cross_center.x) <= cross_river_half;
		bool south = px.y > moat_end.y && abs(px.x - cross_center.x) <= cross_river_half;
		if (in_moat && in_round && !in_hole) {
			region = 1;
		} else if (west) {
			region = 2;
		} else if (east) {
			region = 3;
		} else if (north) {
			region = 4;
		} else if (south) {
			region = 5;
		} else {
			discard;
		}
		if (region == 1) {
			// 河口不是一条贴岸线，而是一段真正穿过环带的水道：
			// 外河水纹以同一相位继续进入护城河，避免在圆角外岸处突然换向。
			if (px.x >= moat_origin.x && px.x <= hole_origin.x
					&& abs(px.y - cross_center.y) <= cross_river_half) {
				corridor_side = 1;
			} else if (px.x >= hole_end.x && px.x <= moat_end.x
					&& abs(px.y - cross_center.y) <= cross_river_half) {
				corridor_side = 2;
			} else if (px.y >= moat_origin.y && px.y <= hole_origin.y
					&& abs(px.x - cross_center.x) <= cross_river_half) {
				corridor_side = 3;
			} else if (px.y >= hole_end.y && px.y <= moat_end.y
					&& abs(px.x - cross_center.x) <= cross_river_half) {
				corridor_side = 4;
			}
			if (corridor_side != 0) {
				// 水道两侧是敞开水席，没有实体河岸：岸影、白沫与岸线全部让位。
				mouth = 1.0;
			}
		}
		// 河口位置不画贴岸白沫/岸影：让护城河与四条外河真正连成一片水面。
		if (region == 1) {
			if (abs(px.y - cross_center.y) <= cross_river_half + 1.5
					&& (px.x <= moat_origin.x + 1.5 || px.x >= moat_end.x - 1.5)) {
				mouth = 1.0;
			}
			if (abs(px.x - cross_center.x) <= cross_river_half + 1.5
					&& (px.y <= moat_origin.y + 1.5 || px.y >= moat_end.y - 1.5)) {
				mouth = 1.0;
			}
		}
	} else if (hole_rect.z > 0.5) {
		if (px.x > hole_rect.x && px.x < hole_rect.x + hole_rect.z
				&& px.y > hole_rect.y && px.y < hole_rect.y + hole_rect.w) {
			discard;
		}
		// 局内环城水席：与主界面共用同一套圆角裁切，四角不再露出直角水块；
		// 水面正好收在静态圆角堤岸内侧，与四向河口互不影响。
		// 边缘保留约 1.4px 软过渡，避免分数缩放时圆角出现阶梯状锯齿。
		vec2 half_size = rect_size * 0.5;
		float corner = moat_corner_radius(half_size);
		float edge = rounded_rect_distance(px - half_size, half_size, corner);
		if (edge > 1.4) {
			discard;
		}
		if (edge > 0.0) {
			edge_fade = 1.0 - smoothstep(0.0, 1.4, edge);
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

	if (!cross && flow_mode == 0) {
		// 让外河的 along=0 落在靠城一端。护城河环带内的河口延长段
		// 也以 0 起算，于是同一套 TIME/flow_speed 下两岸水纹相位完全对齐。
		if (dir.x < -0.5) {
			along += rect_size.x;
		} else if (dir.y < -0.5) {
			along += rect_size.y;
		}
	}

	if (cross) {
		// 十字水席：五个区域各自使用局部正交坐标，但共享同一条水纹管线。
		if (region == 1) {
			if (corridor_side == 1) {
				span = cross_river_half * 2.0;
				along = moat_origin.x - px.x;
				across = px.y - (cross_center.y - cross_river_half);
			} else if (corridor_side == 2) {
				span = cross_river_half * 2.0;
				along = px.x - moat_end.x;
				across = px.y - (cross_center.y - cross_river_half);
			} else if (corridor_side == 3) {
				span = cross_river_half * 2.0;
				along = moat_origin.y - px.y;
				across = px.x - (cross_center.x - cross_river_half);
			} else if (corridor_side == 4) {
				span = cross_river_half * 2.0;
				along = px.y - moat_end.y;
				across = px.x - (cross_center.x - cross_river_half);
			} else {
				vec4 hole_local = vec4(
					(cross_fort.xy - vec2(cross_half_wall)) - moat_origin,
					cross_fort.zw + vec2(cross_half_wall * 2.0)
				);
				// moat_coords_rect 以矩形中心为原点；此前误传左上角坐标，
				// 导致 across 落在环宽之外，护城河水纹整段被裁掉。
				vec3 moat = moat_coords_rect(
					px - (moat_origin + moat_size * 0.5),
					moat_size,
					hole_local
				);
				along = moat.x;
				across = moat.y;
				span = moat.z;
			}
		} else if (region == 2) {
			span = cross_river_half * 2.0;
			along = moat_origin.x - px.x;
			across = px.y - (cross_center.y - cross_river_half);
		} else if (region == 3) {
			span = cross_river_half * 2.0;
			along = px.x - moat_end.x;
			across = px.y - (cross_center.y - cross_river_half);
		} else if (region == 4) {
			span = cross_river_half * 2.0;
			along = moat_origin.y - px.y;
			across = px.x - (cross_center.x - cross_river_half);
		} else if (region == 5) {
			span = cross_river_half * 2.0;
			along = px.y - moat_end.y;
			across = px.x - (cross_center.x - cross_river_half);
		}
		across01 = clamp(across / span, 0.0, 1.0);
		p = pressure;
		if (corridor_side != 0 && mouth_pressure >= 0.0) {
			p = mouth_pressure;
		}
	} else if (flow_mode == 1) {
		vec3 moat = moat_coords(px);
		along = moat.x;
		across = moat.y;
		span = moat.z;
		// 局内护城河是独立水席：同样把四条外河的水纹原样延长穿过环带。
		// 环带矩形与城体同心，因此中心就是 rect_size * 0.5。
		vec2 moat_center = rect_size * 0.5;
		float left_ring = max(1.0, hole_rect.x);
		float top_ring = max(1.0, hole_rect.y);
		float right_ring = max(1.0, rect_size.x - hole_rect.x - hole_rect.z);
		float bottom_ring = max(1.0, rect_size.y - hole_rect.y - hole_rect.w);
		if (px.x <= left_ring && abs(px.y - moat_center.y) <= cross_river_half) {
			corridor_side = 1;
			span = cross_river_half * 2.0;
			along = -px.x;
			// 西向水流在通用分支中把 across 翻转到了 68..0，
			// 这里用同一朝向，河口两侧的水线才能逐笔接上。
			across = (moat_center.y + cross_river_half) - px.y;
		} else if (px.x >= rect_size.x - right_ring
				&& abs(px.y - moat_center.y) <= cross_river_half) {
			corridor_side = 2;
			span = cross_river_half * 2.0;
			along = px.x - rect_size.x;
			across = px.y - (moat_center.y - cross_river_half);
		} else if (px.y <= top_ring && abs(px.x - moat_center.x) <= cross_river_half) {
			corridor_side = 3;
			span = cross_river_half * 2.0;
			along = -px.y;
			across = px.x - (moat_center.x - cross_river_half);
		} else if (px.y >= rect_size.y - bottom_ring
				&& abs(px.x - moat_center.x) <= cross_river_half) {
			corridor_side = 4;
			span = cross_river_half * 2.0;
			along = px.y - rect_size.y;
			across = (moat_center.x + cross_river_half) - px.x;
		}
		if (corridor_side != 0) {
			mouth = 1.0;
			if (mouth_pressure >= 0.0) {
				p = mouth_pressure;
			}
		}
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

	// 横向幅面：窄渠只留中央一笔，护城河环带用三笔，宽河五笔错落。
	// 环带只有 ~53px，若强行塞五笔，相邻行波会互相咬合成一团乱线。
	float wide = step(60.0, span);
	float mid = step(40.0, span);

	float color_pressure = clamp(p * 0.75 + 0.35, 0.0, 1.0);
	vec3 base = mix(low_color.rgb, high_color.rgb, smoothstep(0.0, 0.80, color_pressure));
	// 夜关压成靛青墨河（#0B2032 为底），只留月白水线。
	vec3 night_base = mix(vec3(0.043, 0.125, 0.196), vec3(0.071, 0.180, 0.243), smoothstep(0.0, 0.9, p));
	base = mix(base, night_base, night_amount);

	// 中心深水带：极轻的压暗，让石青底有呼吸。
	float center_band = 1.0 - smoothstep(0.30, 0.62, abs(across01 - 0.5));
	base = mix(base, base * 0.86, center_band * 0.60);

	// 贴岸深石青岸影；河口处断开，避免四向河与护城河之间出现暗接缝。
	float shore_shadow = smoothstep(0.0, 9.0, edge_dist);
	shore_shadow = mix(shore_shadow, 1.0, mouth);
	base *= mix(0.70, 1.0, shore_shadow);

	vec3 col = base;
	vec3 line_col = mix(foam_color.rgb, vec3(0.68, 0.84, 0.85), 0.38);
	line_col = mix(line_col, vec3(0.86, 0.95, 0.94), night_amount * 0.35);
	vec3 under_col = mix(base * 0.35, vec3(0.02, 0.10, 0.13), 0.55);

	float period = mix(58.0, 84.0, mid);
	float amp = mix(2.6, 5.2, mid);
	float line_alpha = (0.38 + p * 0.28) * tide_bright;
	float foam_alpha = 0.26 + p * 0.22;

	// 宽河五笔错落交织；窄渠只保留中央一笔，避免糊成一团。
	vec2 c1 = song_stroke(along, across, span * 0.50, period, flow_t, 0.0, amp, wide);
	vec2 c2 = song_stroke(along, across, span * 0.255, period, flow_t + period * 0.31, 1.7, amp * 0.86, wide);
	vec2 c3 = song_stroke(along, across, span * 0.745, period, flow_t + period * 0.63, 3.1, amp * 0.92, wide);
	vec2 c4 = song_stroke(along, across, span * 0.145, period, flow_t + period * 0.17, 4.6, amp * 0.66, wide);
	vec2 c5 = song_stroke(along, across, span * 0.855, period, flow_t + period * 0.79, 5.8, amp * 0.70, wide);
	float line_mask = c1.x + (c2.x + c3.x) * mid + (c4.x + c5.x) * wide;
	float under_mask = c1.y + (c2.y + c3.y) * mid + (c4.y + c5.y) * wide;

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
	bank_foam *= (1.0 - mouth);
	col = mix(col, line_col, bank_foam * foam_alpha);

	// 外河道两岸：极细青灰岸线，随远端一起淡出；河口处同样断开。
	float shore_line = (1.0 - smoothstep(0.65, 1.85, edge_dist)) * shore_strength;
	shore_line *= (1.0 - mouth);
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

	COLOR = vec4(col, 0.91 * end_fade * edge_fade);
}
