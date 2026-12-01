shader_type canvas_item;

// 引水支渠：一条严格垂直/水平的矩形短渠，渠岸、渠水、流向水纹与
// 闭闸止点全部在一次 draw call 内完成，层级保持在田埂与阀体之下。

uniform vec2 rect_px = vec2(10.0, 40.0);
uniform float vertical = 1.0;
uniform float reverse = 0.0;
uniform float open_t = 0.0;
uniform float time_s = 0.0;
uniform vec4 wet_color : source_color = vec4(0.114, 0.400, 0.451, 1.0);
uniform vec4 dry_color : source_color = vec4(0.204, 0.231, 0.251, 1.0);
uniform vec4 ink : source_color = vec4(0.102, 0.125, 0.149, 0.84);
uniform vec4 rim : source_color = vec4(0.447, 0.518, 0.565, 0.40);
uniform vec4 foam : source_color = vec4(0.953, 0.973, 0.965, 1.0);
uniform vec4 crimson : source_color = vec4(0.557, 0.141, 0.106, 0.62);

void fragment() {
	vec2 p = UV * rect_px;
	vec2 half_size = rect_px * 0.5;
	float d = max(abs(p.x - half_size.x) - half_size.x, abs(p.y - half_size.y) - half_size.y);
	vec4 col = ink;
	float alpha = step(d, 0.0);

	vec2 inner_half = half_size - vec2(1.6);
	if (abs(p.x - half_size.x) <= inner_half.x && abs(p.y - half_size.y) <= inner_half.y) {
		vec4 channel = mix(dry_color, wet_color, open_t);
		col = channel;
		alpha = 1.0;
		// 受光边
		if (vertical > 0.5) {
			if (p.x <= 1.6) {
				col = mix(col, rim, 0.45);
			}
		} else {
			if (p.y <= 1.6) {
				col = mix(col, rim, 0.45);
			}
		}
	}

	// 0 端永远是阀门侧：反向上行/左行的支渠翻转 UV 轴，
	// 保证活水始终从阀门流向田埂，闭闸止点也落在田埂一侧。
	float axis = vertical > 0.5 ? UV.y : UV.x;
	if (reverse > 0.5) {
		axis = 1.0 - axis;
	}
	if (open_t > 0.04) {
		for (int i = 0; i < 3; i++) {
			float t = fract(time_s * 0.9 + float(i) / 3.0);
			float dist = abs(axis - t) * (vertical > 0.5 ? rect_px.y : rect_px.x);
			if (dist < 5.0 * open_t && alpha > 0.5) {
				col = mix(col, foam, 0.62);
			}
		}
	} else {
		// 闭闸：渠尾一枚沉暗朱砂止点。
		float end_axis = vertical > 0.5 ? 1.0 - 5.0 / rect_px.y : 1.0 - 5.0 / rect_px.x;
		float cross_axis = vertical > 0.5 ? UV.x : UV.y;
		if (abs(axis - end_axis) < 4.0 / (vertical > 0.5 ? rect_px.y : rect_px.x)
				&& abs(cross_axis - 0.5) < 0.22) {
			col = crimson;
			alpha = 1.0;
		}
	}

	COLOR = vec4(col.rgb, alpha * col.a);
}
