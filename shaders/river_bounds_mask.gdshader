shader_type canvas_item;
render_mode blend_mix;

// 四条外河末端的固定羽化遮罩。
// 按世界坐标判断片元落在哪条外河，只在 fade_inner -> fade_outer 区间内压 alpha：
// 护城河与城内始终 1.0，河道末端与水面入纸渐隐同步归零。
// 几何参数由 LevelLoader 按当前横竖屏河长与 river_fade_length 注入，不在此硬编码。
uniform vec4 moat_outer = vec4(0.0);
uniform vec2 river_length = vec2(235.0, 155.0);
uniform float fade_length = 48.0;
// 河道横向作用域（含血条与尾迹余量，略宽于水面半宽），只用于判定片元属于哪条外河。
uniform float river_half_width = 52.0;

varying vec2 v_world_pos;


void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}


float end_feather(float outside_distance, float arm_length) {
	// outside_distance 自护城河外缘向外计；arm_length 为该向外河的总长。
	float inner = max(0.0, arm_length - max(fade_length, 0.001));
	float span = max(0.001, arm_length - inner);
	return 1.0 - smoothstep(0.0, span, outside_distance - inner);
}


void fragment() {
	float center_y = (moat_outer.y + moat_outer.w) * 0.5;
	float center_x = (moat_outer.x + moat_outer.z) * 0.5;
	float mask = 1.0;

	// 只处理护城河外缘之外、仍落在河道横向范围内的片元；
	// 城内、护城河与河口段保持原色，不被遮罩误伤。
	bool in_west = v_world_pos.x < moat_outer.x
		&& abs(v_world_pos.y - center_y) <= river_half_width;
	bool in_east = v_world_pos.x > moat_outer.z
		&& abs(v_world_pos.y - center_y) <= river_half_width;
	bool in_north = v_world_pos.y < moat_outer.y
		&& abs(v_world_pos.x - center_x) <= river_half_width;
	bool in_south = v_world_pos.y > moat_outer.w
		&& abs(v_world_pos.x - center_x) <= river_half_width;

	if (in_west) {
		mask = end_feather(moat_outer.x - v_world_pos.x, river_length.x);
	} else if (in_east) {
		mask = end_feather(v_world_pos.x - moat_outer.z, river_length.x);
	} else if (in_north) {
		mask = end_feather(moat_outer.y - v_world_pos.y, river_length.y);
	} else if (in_south) {
		mask = end_feather(v_world_pos.y - moat_outer.w, river_length.y);
	}

	COLOR.a *= mask;
}
