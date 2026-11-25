class_name ThemePalette
extends RefCounted
## 青绿矿彩 · 宣纸版画沙盘
## 全局配色与字体的唯一收口。所有实体、HUD 与后续 Shader uniform 都从这里取色。

# ---------------------------------------------------------------------------
# 昼间常规关卡：宣纸、青砖、活水、稻田、朱砂、琥珀
# ---------------------------------------------------------------------------
const PAPER := Color("#EDE6D6")
const PAPER_DEEP := Color("#DED3BF")
const PAPER_SHADE := Color("#CBBEA4")
const PAPER_LIGHT := Color("#F7F1E4")

const INK := Color("#1A2026")
const INK_SOFT := Color("#3D4852")
const INK_MIST := Color("#6B746F")

const WALL_TOP := Color("#50606B")
const WALL_SIDE := Color("#252E35")
const WALL_RIM := Color("#728490")
const WALL_PLUG := Color("#3B464D")

const SHADOW := Color(0.094, 0.118, 0.141, 0.28)
const SHADOW_SOFT := Color(0.094, 0.118, 0.141, 0.14)

const WATER_LOW := Color("#1D6673")
const WATER_HIGH := Color("#3EB5C4")
const WATER_FOAM := Color("#F3F8F6")
const WATER_DEEP := Color("#123F4A")

const SOIL := Color("#8C7254")
const SOIL_DARK := Color("#5E4933")
const SPROUT := Color("#56994E")
const SPROUT_LIGHT := Color("#7DB76E")
const RIPE := Color("#E8B528")
const RIPE_LIGHT := Color("#F4D66B")
const FLOOD := Color("#2A7B8C")

const CRIMSON := Color("#D13B2E")
const CRIMSON_DEEP := Color("#8E241B")
const CRIMSON_LIGHT := Color("#E87A66")

const AMBER := Color("#F2A93B")
const AMBER_LIGHT := Color("#FFD37A")
const JADE := Color("#4F8A78")
const JADE_LIGHT := Color("#8FC9B6")

const WOOD := Color("#7A5A3A")
const WOOD_LIGHT := Color("#A9835A")
const WOOD_DARK := Color("#4E3724")

# ---------------------------------------------------------------------------
# 第 5 关「中元夜守」预留色（阶段 4 使用）
# ---------------------------------------------------------------------------
const NIGHT_BG := Color("#141C28")
const NIGHT_INK := Color("#0A1018")
const NIGHT_WALL_TOP := Color("#233040")
const NIGHT_WALL_SIDE := Color("#141C26")
const NIGHT_WATER := Color("#0E2538")
const NIGHT_LANTERN := Color("#FFB84D")
const NIGHT_EMBER := Color("#FF7B33")

# ---------------------------------------------------------------------------
# 字体：优先 CJK 系统字体，Web 端由浏览器 fallback 兜底
# ---------------------------------------------------------------------------
static var _sans_cache: SystemFont = null
static var _serif_cache: SystemFont = null
static var _mono_cache: SystemFont = null


static func sans_font() -> Font:
	if _sans_cache == null:
		_sans_cache = SystemFont.new()
		_sans_cache.font_names = PackedStringArray([
			"Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC",
			"Hiragino Sans GB", "Noto Sans CJK SC", "Source Han Sans SC",
			"SimHei", "sans-serif",
		])
		_sans_cache.allow_system_fallback = true
	return _sans_cache


static func serif_font() -> Font:
	if _serif_cache == null:
		_serif_cache = SystemFont.new()
		_serif_cache.font_names = PackedStringArray([
			"STKaiti", "KaiTi", "BiauKai", "Songti SC", "STSong",
			"Noto Serif CJK SC", "Source Han Serif SC", "SimSun",
			"Microsoft YaHei", "serif",
		])
		_serif_cache.allow_system_fallback = true
	return _serif_cache


static func mono_font() -> Font:
	if _mono_cache == null:
		_mono_cache = SystemFont.new()
		_mono_cache.font_names = PackedStringArray([
			"Cascadia Mono", "Consolas", "Sarasa Mono SC", "Menlo",
			"Noto Sans Mono CJK SC", "monospace",
		])
		_mono_cache.allow_system_fallback = true
	return _mono_cache


# ---------------------------------------------------------------------------
# 水压 → 色温（静水石青 → 高压澄青 → 月白浪沫）
# ---------------------------------------------------------------------------
static func water_color(pressure: float) -> Color:
	var t := clampf(pressure / 100.0, 0.0, 1.0)
	if t <= 0.72:
		return WATER_LOW.lerp(WATER_HIGH, smoothstep(0.0, 0.72, t))
	return WATER_HIGH.lerp(WATER_FOAM, smoothstep(0.72, 1.0, t) * 0.58)


static func pressure_band(pressure: float) -> String:
	if pressure >= 75.0:
		return "狂澜"
	if pressure >= 45.0:
		return "急流"
	if pressure >= 24.0:
		return "蓄压"
	return "静水"


static func pressure_band_color(pressure: float) -> Color:
	if pressure >= 75.0:
		return WATER_FOAM
	if pressure >= 45.0:
		return WATER_HIGH
	if pressure >= 24.0:
		return WATER_LOW.lerp(WATER_HIGH, 0.35)
	return WATER_LOW


# ---------------------------------------------------------------------------
# 稻田：干裂土褐 → 秧翠 → 熟稻麦金，涝淹覆蓝
# ---------------------------------------------------------------------------
static func rice_color(maturity: float, dry: bool = false, flooded: bool = false) -> Color:
	if dry:
		return SOIL.lerp(RIPE, clampf(maturity / 260.0, 0.0, 0.45))
	var m := clampf(maturity / 100.0, 0.0, 1.0)
	var base := SPROUT.darkened(0.18).lerp(SPROUT, smoothstep(0.0, 0.5, m))
	base = base.lerp(RIPE, smoothstep(0.52, 1.0, m))
	if flooded:
		base = base.lerp(FLOOD, 0.42)
	return base


static func with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))


static func ink_alpha(alpha: float) -> Color:
	return with_alpha(INK, alpha)


static func paper_alpha(alpha: float) -> Color:
	return with_alpha(PAPER, alpha)
