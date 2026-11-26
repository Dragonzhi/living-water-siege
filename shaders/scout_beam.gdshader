shader_type canvas_item;
render_mode blend_mix;

// 窥望外缘层：只保留极淡的墨色暗角与一圈朱砂暖边，不再压暗整张宣纸。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform float active_alpha : hint_range(0.0, 1.0) = 0.0;
uniform vec4 vignette_color : source_color = vec4(0.075, 0.070, 0.060, 1.0);
uniform vec4 rim_color : source_color = vec4(0.700, 0.220, 0.140, 1.0);


void fragment() {
	if (active_alpha <= 0.001) {
		COLOR = vec4(0.0);
	} else {
		// 以屏幕四边归一化：横屏、超宽屏与竖屏都能得到同一档极淡外缘墨晕。
		vec2 edge_uv = abs(UV - vec2(0.5)) * 2.0;
		float edge = max(edge_uv.x, edge_uv.y);
		float vignette = smoothstep(0.66, 1.0, edge);
		float rim = smoothstep(0.78, 0.93, edge) * (1.0 - smoothstep(1.0, 1.08, edge));
		vec3 color = mix(vignette_color.rgb, rim_color.rgb, rim * 0.34);
		// 硬上限 0.08：窥望期间水门、敌船与稻田仍清晰通透。
		float alpha = vignette * 0.08 * active_alpha;
		COLOR = vec4(color, alpha);
	}
}
