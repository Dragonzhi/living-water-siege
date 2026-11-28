shader_type canvas_item;
render_mode blend_mix;

// 古画木刻式流动水纹：弧形鳞波 + 细长流水丝线 + 两岸月白拍岸微沫。
// 全片只用 sin/cos 解析计算，不采样噪声、不循环，WebGL2 低端核显友好。
// 所有无贴图 ColorRect 必须由脚本传入 rect_size。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform vec2 flow_dir = vec2(1.0, 0.0);
uniform float flow_speed = 1.0;
uniform float pressure : hint_range(0.0, 1.0) = 0.4;
uniform float tide_lift : hint_range(-1.0, 1.0) = 0.0;
uniform vec4 low_color : source_color = vec4(0.114, 0.400, 0.451, 1.0);
uniform vec4 high_color : source_color = vec4(0.243, 0.710, 0.769, 1.0);
uniform vec4 foam_color : source_color = vec4(0.953, 0.973, 0.965, 1.0);

// fade_mask 依次控制「上 / 下 / 左 / 右」四边是否启用远端淡出。
// 外河道只在远离城门的一端设为 1.0，近端保持 0.0。
uniform vec4 fade_mask = vec4(0.0);
uniform float end_fade_length : hint_range(0.10, 0.45) = 0.26;
uniform float shore_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 shore_color : source_color = vec4(0.330, 0.420, 0.400, 1.0);
uniform float bank_foam_strength : hint_range(0.0, 1.0) = 0.8;
// 护城河合并水席：在城内矩形（局部坐标）内直接 discard，形成环形水面。
uniform vec4 hole_rect = vec4(-1.0, -1.0, 0.0, 0.0);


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
	float across01 = clamp(across / span, 0.0, 1.0);
	float edge_dist = min(across01, 1.0 - across01);

	// 潮位与流速共同推动相位；涨潮更快，落潮近乎凝滞。
	float flow_t = TIME * (0.16 + flow_speed * 0.24) + tide_lift * 2.2;

	// 弧形鳞波：横向正弦扰动让波脊自然弯曲，不再是生硬斜线。
	float warp_a = sin(across01 * 8.6 + along * 0.004 + flow_t * 0.42) * 1.05;
	float warp_b = sin(across01 * 15.0 - along * 0.003 - flow_t * 0.30 + 1.7) * 0.55;
	float band_a = sin(along * 0.034 - flow_t * 2.1 + warp_a);
	float band_b = sin(along * 0.051 - flow_t * 3.0 + warp_b + 2.1);
	float crest_a = smoothstep(0.86, 0.965, band_a);
	float crest_b = smoothstep(0.90, 0.985, band_b);

	// 细长流水丝线：沿水流方向延展，只随横向坐标轻微摆动。
	float thread = sin(across01 * 33.0 + sin(along * 0.013 - flow_t * 0.7) * 1.5 + along * 0.002);
	float thread_line = smoothstep(0.962, 0.996, thread) * (0.055 + pressure * 0.075);

	// 浪尖碎沫：随流速与压力增强，保持窄而锐的木刻感。
	float foam_wave = sin(along * 0.078 - flow_t * 3.5 + sin(across01 * 5.5 + flow_t * 0.4) * 1.3);
	float foam = smoothstep(0.905, 0.975, foam_wave) * (0.035 + pressure * 0.16);
	float glint = smoothstep(0.972, 0.996, sin(along * 0.083 - flow_t * 2.8 + warp_b * 2.0)) * (0.035 + pressure * 0.075);

	vec3 base = mix(low_color.rgb, high_color.rgb, smoothstep(0.0, 0.88, pressure));
	vec3 col = base * (0.86 + 0.07 * sin(across01 * 6.283 + flow_t * 0.35));
	col = mix(col, high_color.rgb, crest_a * 0.17 + crest_b * 0.11);
	col = mix(col, foam_color.rgb, clamp(foam, 0.0, 0.30));
	col += vec3(glint);
	col = mix(col, foam_color.rgb, thread_line * 0.55);

	// 水渠 / 河道两侧的暗边，让硬描边沙盘更有厚度。
	float edge_fade = smoothstep(0.0, 6.0, across) * smoothstep(0.0, 6.0, span - across);
	col *= mix(0.74, 1.0, edge_fade);

	// 贴岸月白微沫：极细一条，涨潮时更宽，落潮时收束。
	float bank_width = 0.010 + pressure * 0.020 + max(tide_lift, 0.0) * 0.012;
	float bank_mask = 1.0 - smoothstep(0.0, bank_width, edge_dist);
	float bank_wobble = 0.62 + 0.38 * sin(along * 0.105 - flow_t * 3.1 + across01 * 2.0);
	float bank_foam = bank_mask * bank_wobble * bank_foam_strength;
	col = mix(col, foam_color.rgb, bank_foam * (0.16 + pressure * 0.20));

	// 外河道两岸：极细青灰岸线，随水面的末端一起淡出。
	bool vertical = rect_size.y > rect_size.x;
	float cross_coord = vertical ? UV.x : UV.y;
	float bank_distance = min(cross_coord, 1.0 - cross_coord);
	float bank_line = (1.0 - smoothstep(0.008, 0.024, bank_distance)) * shore_strength;
	col = mix(col, shore_color.rgb, bank_line * 0.42);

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

	COLOR = vec4(col, 0.90 * end_fade);
}
