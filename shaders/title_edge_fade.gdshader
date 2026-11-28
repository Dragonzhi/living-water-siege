shader_type canvas_item;
render_mode blend_mix;

// 主界面沙盘入纸：只在地图边缘内侧/外侧形成一条宣纸色柔边，
// 远处留白仍由底层 PostFX 纸纹负责，不会被整块平色盖住。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform vec4 map_rect = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 paper_color : source_color = vec4(0.929, 0.902, 0.839, 1.0);
uniform float edge_feather = 34.0;
uniform float left_feather = 150.0;


void fragment() {
	vec2 px = UV * rect_size;
	float d_left = map_rect.x - px.x;
	float d_right = px.x - (map_rect.x + map_rect.z);
	float d_top = map_rect.y - px.y;
	float d_bottom = px.y - (map_rect.y + map_rect.w);
	// 负值在地图内，正值在地图外。
	float distance_to_map = max(max(d_left, d_right), max(d_top, d_bottom));
	float inside_cover = smoothstep(-max(edge_feather, 1.0), 0.0, distance_to_map);
	float outside_cover = 1.0 - smoothstep(0.0, max(edge_feather, 1.0) * 0.85, distance_to_map);
	float cover = min(inside_cover, outside_cover);
	// 左侧额外加宽，只作用于地图内部，让卷轴压住沙盘左缘。
	float left_distance = max(0.0, px.x - map_rect.x);
	float left_extra = (1.0 - smoothstep(0.0, max(left_feather, 1.0), left_distance)) * step(map_rect.x, px.x);
	cover = max(cover, left_extra);
	COLOR = vec4(paper_color.rgb, paper_color.a * cover);
}
