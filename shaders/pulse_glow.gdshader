shader_type canvas_item;
render_mode blend_add;

// 暗渠水脉、激流浪墙与护稻金光的叠加光晕。
// trail_dir 使用局部坐标，PulseGlow 节点旋转后即沿水流方向拖尾。
uniform vec2 rect_size = vec2(64.0, 64.0);
uniform vec4 glow_color : source_color = vec4(0.25, 0.80, 0.90, 1.0);
uniform float intensity : hint_range(0.0, 2.0) = 1.0;
uniform vec2 trail_dir = vec2(1.0, 0.0);
uniform float pulse_speed = 4.0;
uniform float seed = 0.0;


void fragment() {
	vec2 c = UV - 0.5;
	vec2 aspect = vec2(rect_size.x / max(rect_size.y, 1.0), 1.0);
	vec2 p = c * aspect;
	float d = length(p) * 2.0;

	float core = 1.0 - smoothstep(0.0, 0.55, d);
	float halo = 1.0 - smoothstep(0.22, 1.05, d);

	vec2 dir = normalize(trail_dir + vec2(0.0001, 0.0001));
	float along = dot(c, dir) + 0.5;
	float across = abs(dot(c, vec2(-dir.y, dir.x)));
	float trail = smoothstep(0.0, 0.52, along) * (1.0 - smoothstep(0.56, 1.0, along));
	trail *= 1.0 - smoothstep(0.0, 0.34, across);
	float streak = pow(max(0.0, sin(along * 21.0 - TIME * 7.0 * pulse_speed + seed)), 4.0) * trail;
	float pulse = 0.78 + 0.22 * sin(TIME * pulse_speed + seed);

	float alpha = (halo * 0.33 + core * 0.82 + streak * 0.42) * intensity * pulse;
	vec3 col = glow_color.rgb * (0.68 + core * 0.62 + streak * 0.55);
	COLOR = vec4(col, clamp(alpha, 0.0, 1.0));
}
