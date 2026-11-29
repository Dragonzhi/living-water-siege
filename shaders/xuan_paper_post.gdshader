shader_type canvas_item;
render_mode blend_mix;

// 唯一一层全屏后处理：宣纸纤维、墨晕暗角与昼夜过渡。
// 纤维在 XuanPaperPost._ready() 中预烘焙为 256x256 可平铺贴图；
// 这里每像素仅采样一次纹理 + 一次暗角计算，避免 WebGL2 全屏噪声开销。
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform sampler2D paper_tex : repeat_enable, filter_linear;
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform float grain_strength : hint_range(0.0, 0.3) = 0.085;
uniform float vignette_strength : hint_range(0.0, 0.4) = 0.15;


void fragment() {
	// 256px 纸纹按屏幕像素平铺，保持纤维的真实尺度。
	float fiber = texture(paper_tex, UV * rect_size / vec2(256.0)).r;
	float grain = fiber - 0.5;

	vec2 v = (UV - 0.5) * 2.0;
	float vignette = smoothstep(0.36, 1.28, length(v));

	// 昼纸 #EDE6D6 / 夜墨 #101A28：与 MainMenu 全屏底色严格同色，
	// 避免后处理把夜色洗成灰褐。
	vec3 paper_tint = mix(vec3(0.929, 0.902, 0.839), vec3(0.063, 0.102, 0.157), night_mix);
	vec3 ink_tint = mix(vec3(0.075, 0.095, 0.115), vec3(0.008, 0.016, 0.030), night_mix);

	float grain_alpha = grain_strength * (0.35 + fiber * 0.65) * mix(1.0, 0.40, night_mix);
	float vignette_alpha = vignette * vignette_strength * (0.62 + night_mix * 0.60);
	float night_wash = night_mix * (0.50 + vignette * 0.14);
	float alpha = grain_alpha + vignette_alpha + night_wash;

	vec3 color = mix(paper_tint, ink_tint, clamp(vignette * 0.72 + 0.06, 0.0, 1.0));
	color = mix(color, vec3(0.063, 0.102, 0.157), night_mix);
	color += vec3(grain * mix(0.12, 0.045, night_mix));
	COLOR = vec4(color, clamp(alpha, 0.0, 0.78));
}
