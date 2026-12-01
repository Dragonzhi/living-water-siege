class_name TerrainContours
extends RefCounted
## 测绘古图等高线：一次生成折线缓存，随后烘焙为单张静态世界贴图。
## 高度场只描述山海地势，不对任何河道做压平或挖槽；
## 等高线完整位于水体层下方，护城河与外河自然压在其上。

const GRID_STEP := 10.0
const LEVELS := [0.14, 0.20, 0.26, 0.32, 0.38, 0.44, 0.50, 0.56, 0.62, 0.68, 0.74]
const MAJOR_EVERY := 2
const TICK_LIMIT := 168

## 同一座永昌堡的高度场与折线缓存跨关卡复用：所有内置关卡共享堡体/望楼坐标，
## 切关时不再重复采样，只重新烘焙昼/夜线色。折线缓存为只读数据。
static var _cache_key: String = ""
static var _cache_data: Dictionary = {}

# 相对永昌堡中心的大罗山余脉主峰：x, y, 半轴 x, 半轴 y, 振幅。
const RIDGE_PEAKS := [
	[-495.0, -255.0, 230.0, 175.0, 1.05],
	[-345.0, -325.0, 185.0, 135.0, 0.78],
	[-640.0, -115.0, 210.0, 165.0, 0.92],
	[-455.0, 245.0, 215.0, 155.0, 0.66],
	[-275.0, 345.0, 175.0, 120.0, 0.48],
	[-790.0, 110.0, 250.0, 185.0, 0.58],
	[-680.0, 500.0, 265.0, 190.0, 0.40],
	[-80.0, 610.0, 255.0, 170.0, 0.28],
	[260.0, -520.0, 260.0, 155.0, 0.34],
	[1450.0, -430.0, 330.0, 180.0, 0.22],
]


static func build(world: Rect2, fort: Rect2, hill_center: Vector2) -> Dictionary:
	var key: String = "%s|%s|%s" % [world, fort, hill_center]
	if key == _cache_key and not _cache_data.is_empty():
		return _cache_data
	var step: float = GRID_STEP
	var nx: int = int(ceil(world.size.x / step)) + 1
	var ny: int = int(ceil(world.size.y / step)) + 1
	var fort_center: Vector2 = fort.get_center()
	var heights := PackedFloat32Array()
	heights.resize(nx * ny)
	for gy in range(ny):
		var y: float = world.position.y + float(gy) * step
		for gx in range(nx):
			var x: float = world.position.x + float(gx) * step
			heights[gy * nx + gx] = _height(x, y, hill_center, fort_center)

	var major := PackedVector2Array()
	var minor := PackedVector2Array()
	for level_index in range(LEVELS.size()):
		var level: float = float(LEVELS[level_index])
		var segments := PackedVector2Array()
		for gy in range(ny - 1):
			var y: float = world.position.y + float(gy) * step
			for gx in range(nx - 1):
				var x: float = world.position.x + float(gx) * step
				# 城堡庭院由地坪自然遮盖；跳过可显著减少静态烘焙开销。
				if fort.has_point(Vector2(x + step * 0.5, y + step * 0.5)):
					continue
				var h0: float = heights[gy * nx + gx]
				var h1: float = heights[gy * nx + gx + 1]
				var h2: float = heights[(gy + 1) * nx + gx + 1]
				var h3: float = heights[(gy + 1) * nx + gx]
				var mask: int = 0
				if h0 > level:
					mask |= 1
				if h1 > level:
					mask |= 2
				if h2 > level:
					mask |= 4
				if h3 > level:
					mask |= 8
				if mask == 0 or mask == 15:
					continue
				var p0 := Vector2.ZERO
				var p1 := Vector2.ZERO
				var p2 := Vector2.ZERO
				var p3 := Vector2.ZERO
				if (h0 > level) != (h1 > level):
					p0 = Vector2(x + step * _edge_t(h0, h1, level), y)
				if (h1 > level) != (h2 > level):
					p1 = Vector2(x + step, y + step * _edge_t(h1, h2, level))
				if (h2 > level) != (h3 > level):
					p2 = Vector2(x + step * _edge_t(h3, h2, level), y + step)
				if (h3 > level) != (h0 > level):
					p3 = Vector2(x, y + step * _edge_t(h0, h3, level))

				match mask:
					1:
						_add_segment(segments, p3, p0)
					2:
						_add_segment(segments, p0, p1)
					3:
						_add_segment(segments, p3, p1)
					4:
						_add_segment(segments, p1, p2)
					5:
						if (h0 + h1 + h2 + h3) * 0.25 > level:
							_add_segment(segments, p3, p0)
							_add_segment(segments, p2, p1)
						else:
							_add_segment(segments, p3, p2)
							_add_segment(segments, p0, p1)
					6:
						_add_segment(segments, p0, p2)
					7:
						_add_segment(segments, p3, p2)
					8:
						_add_segment(segments, p2, p3)
					9:
						_add_segment(segments, p0, p2)
					10:
						if (h0 + h1 + h2 + h3) * 0.25 > level:
							_add_segment(segments, p0, p1)
							_add_segment(segments, p2, p3)
						else:
							_add_segment(segments, p3, p0)
							_add_segment(segments, p1, p2)
					11:
						_add_segment(segments, p1, p2)
					12:
						_add_segment(segments, p1, p3)
					13:
						_add_segment(segments, p0, p1)
					14:
						_add_segment(segments, p3, p0)
		if level_index % MAJOR_EVERY == 0:
			major.append_array(segments)
		else:
			minor.append_array(segments)

	var ticks := _build_ticks(major, hill_center, fort_center)
	var tufts := _build_tufts()
	var tidal := _build_tidal_ripples(world)
	var result := {
		"major": major,
		"minor": minor,
		"ticks": ticks,
		"tufts": tufts,
		"tidal": tidal,
	}
	_cache_key = key
	_cache_data = result
	return result


static func _add_segment(target: PackedVector2Array, a: Vector2, b: Vector2) -> void:
	# 相邻格子共享端点，但 draw_multiline 逐段抗锯齿时端点会略显断续；
	# 每段沿切向多伸出 0.65px，让等高线在视觉上真正连成一条。
	var delta: Vector2 = b - a
	if delta.length_squared() < 0.000001:
		return
	var extend: Vector2 = delta.normalized() * 0.65
	target.append(a - extend)
	target.append(b + extend)


static func _edge_t(a: float, b: float, level: float) -> float:
	var delta: float = b - a
	if absf(delta) < 0.000001:
		return 0.5
	return clampf((level - a) / delta, 0.0, 1.0)


static func _height(x: float, y: float, hill_center: Vector2, fort_center: Vector2) -> float:
	# 低频域扭曲：让山脊与等高线像真实地形一样蜿蜒盘旋、形成山谷与鞍部。
	var warp_x: float = (_vnoise(x, y, 520.0, 3) - 0.5) * 150.0
	var warp_y: float = (_vnoise(x + 137.0, y - 89.0, 520.0, 5) - 0.5) * 150.0
	var wx: float = x + warp_x + 26.0 * sin(y * 0.0062 + 0.7)
	var wy: float = y + warp_y + 20.0 * cos(x * 0.0068 - 0.4)
	var ox: float = wx - fort_center.x
	var oy: float = wy - fort_center.y

	# 纸面基准起伏：让平坦处也留下稀疏首曲线，而不是大片空白。
	var high: float = 0.070
	high += 0.045 * sin(wx * 0.0031 + 0.8) * cos(wy * 0.0027 - 0.3)
	high += 0.035 * (_vnoise(wx, wy, 260.0, 3) - 0.5)

	# 西北大罗山余脉：多重山脊 + 鞍部 + 次峰，等高线自然盘旋闭合。
	for peak in RIDGE_PEAKS:
		var dx: float = (ox - float(peak[0])) / float(peak[2])
		var dy: float = (oy - float(peak[1])) / float(peak[3])
		high += float(peak[4]) * exp(-(dx * dx + dy * dy))

	# 东北独立小高丘：NE-SW 长轴，托住敌酋望楼；轻扭曲避免靶心圆。
	var hill_x: float = wx + warp_x * 0.12 + 18.0 * sin((wy - hill_center.y) * 0.017 + 1.2)
	var hill_y: float = wy + warp_y * 0.12 + 14.0 * sin((wx - hill_center.x) * 0.016 - 0.6)
	var hill_dx: float = hill_x - hill_center.x
	var hill_dy: float = hill_y - hill_center.y
	var hill_angle: float = -0.46
	var hill_u: float = hill_dx * cos(hill_angle) + hill_dy * sin(hill_angle)
	var hill_v: float = -hill_dx * sin(hill_angle) + hill_dy * cos(hill_angle)
	high += 0.34 * exp(-(pow(hill_u / 215.0, 2.0) + pow(hill_v / 96.0, 2.0)))
	var shoulder_dx: float = (wx - (hill_center.x - 132.0)) / 210.0
	var shoulder_dy: float = (wy - (hill_center.y + 86.0)) / 142.0
	high += 0.07 * exp(-(shoulder_dx * shoulder_dx + shoulder_dy * shoulder_dy))

	# 东侧与东南侧：东海涂滩/湿地浅滩负高程，潮线向画外舒展。
	var coast: float = (ox - 295.0) * 0.76 + (oy + 65.0) * 0.48
	if coast > 0.0:
		var t: float = clampf((coast - 20.0) / 400.0, 0.0, 1.0)
		high -= (t * t * (3.0 - 2.0 * t)) * 0.85

	# 细腻地形微起伏：三层不同尺度，避免等高线过于规整。
	high += 0.050 * (_vnoise(wx, wy, 170.0, 7) - 0.5)
	high += 0.026 * (_vnoise(wx, wy, 82.0, 11) - 0.5)
	high += 0.014 * (_vnoise(wx, wy, 38.0, 17) - 0.5)
	return high


static func _vnoise(x: float, y: float, scale: float, seed: int) -> float:
	var fx: float = x / scale
	var fy: float = y / scale
	var x0: int = floori(fx)
	var y0: int = floori(fy)
	var tx: float = fx - float(x0)
	var ty: float = fy - float(y0)
	tx = tx * tx * (3.0 - 2.0 * tx)
	ty = ty * ty * (3.0 - 2.0 * ty)
	var a: float = _lattice(x0, y0, seed)
	var b: float = _lattice(x0 + 1, y0, seed)
	var c: float = _lattice(x0, y0 + 1, seed)
	var d: float = _lattice(x0 + 1, y0 + 1, seed)
	var top: float = a + (b - a) * tx
	var bottom: float = c + (d - c) * tx
	return top + (bottom - top) * ty


static func _lattice(ix: int, iy: int, seed: int) -> float:
	var n: int = (ix * 374761393 + iy * 668265263 + seed * 144269 + 1013904223) & 0x7FFFFFFF
	n = (n ^ (n >> 13)) & 0x7FFFFFFF
	n = (n * 1274126177) & 0x7FFFFFFF
	n = (n ^ (n >> 16)) & 0x7FFFFFFF
	return float(n & 0xFFFFFF) / 16777215.0


static func _build_ticks(
	major: PackedVector2Array,
	hill_center: Vector2,
	fort_center: Vector2
) -> PackedVector2Array:
	var ticks := PackedVector2Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261130
	for i in range(0, major.size(), 2):
		if ticks.size() >= TICK_LIMIT:
			break
		if rng.randf() > 0.016:
			continue
		var a: Vector2 = major[i]
		var b: Vector2 = major[i + 1]
		var mid: Vector2 = (a + b) * 0.5
		var tangent: Vector2 = (b - a).normalized()
		if tangent.length_squared() < 0.5:
			continue
		var normal := Vector2(-tangent.y, tangent.x)
		var gx: float = _height(mid.x + 2.0, mid.y, hill_center, fort_center) - _height(mid.x - 2.0, mid.y, hill_center, fort_center)
		var gy: float = _height(mid.x, mid.y + 2.0, hill_center, fort_center) - _height(mid.x, mid.y - 2.0, hill_center, fort_center)
		var downhill := Vector2(-gx, -gy)
		if downhill.length_squared() < 0.000001:
			continue
		if normal.dot(downhill) < 0.0:
			normal = -normal
		ticks.append(mid + normal * 2.6)
		ticks.append(mid + normal * 9.4)
	return ticks


static func _build_tufts() -> PackedVector2Array:
	var tufts := PackedVector2Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 771930
	var centers := [
		Vector2(862.0, 566.0), Vector2(948.0, 628.0), Vector2(1042.0, 578.0),
		Vector2(1126.0, 648.0), Vector2(1192.0, 596.0), Vector2(1008.0, 600.0),
		Vector2(1180.0, 566.0), Vector2(884.0, 644.0), Vector2(1320.0, 700.0),
		Vector2(1480.0, 760.0), Vector2(1650.0, 820.0), Vector2(1780.0, 900.0),
		Vector2(1210.0, 980.0), Vector2(960.0, 1050.0), Vector2(1520.0, 1040.0),
	]
	for center in centers:
		var c: Vector2 = center + Vector2(rng.randf_range(-9.0, 9.0), rng.randf_range(-7.0, 7.0))
		for k in range(3):
			var lean: float = rng.randf_range(-0.5, 0.5)
			var length: float = rng.randf_range(4.0, 7.0)
			var from := c + Vector2(float(k - 1) * 2.8, 1.5)
			tufts.append(from)
			tufts.append(from + Vector2(lean * length, -length))
	return tufts


static func _build_tidal_ripples(world: Rect2) -> PackedVector2Array:
	var ripples := PackedVector2Array()
	for k in range(6):
		var base_y: float = 500.0 + float(k) * 39.0
		var x: float = 760.0
		var previous := Vector2(x, base_y + 3.0 * sin(x * 0.021 + float(k) * 1.7))
		while x < world.end.x - 12.0:
			x += 9.0
			var y: float = base_y + 3.0 * sin(x * 0.021 + float(k) * 1.7) + 1.5 * sin(x * 0.053 - float(k))
			var point := Vector2(x, y)
			ripples.append(previous)
			ripples.append(point)
			previous = point
	return ripples
