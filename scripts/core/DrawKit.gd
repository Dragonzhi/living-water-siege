class_name DrawKit
extends RefCounted
## 无贴图 2.5D 沙盘绘制工具：
## 圆角多边形、硬投影 + 立面厚度 + 顶面、虚线水脉、墨线文字。


static func rounded_rect_points(rect: Rect2, radius: float, segments_per_corner: int = 5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var r: float = clampf(radius, 0.0, minf(rect.size.x, rect.size.y) * 0.5)
	if r <= 0.1:
		pts.append(rect.position)
		pts.append(Vector2(rect.end.x, rect.position.y))
		pts.append(rect.end)
		pts.append(Vector2(rect.position.x, rect.end.y))
		return pts

	var centers: Array[Vector2] = [
		Vector2(rect.position.x + r, rect.position.y + r),
		Vector2(rect.end.x - r, rect.position.y + r),
		Vector2(rect.end.x - r, rect.end.y - r),
		Vector2(rect.position.x + r, rect.end.y - r),
	]
	var start_angles: Array[float] = [PI, -PI * 0.5, 0.0, PI * 0.5]
	var seg: int = maxi(1, segments_per_corner)
	for corner in range(4):
		var center: Vector2 = centers[corner]
		var start: float = start_angles[corner]
		for s in range(seg + 1):
			var angle: float = start + (PI * 0.5) * (float(s) / float(seg))
			pts.append(center + Vector2(cos(angle), sin(angle)) * r)
	return pts


static func fill(
	ci: CanvasItem,
	rect: Rect2,
	color: Color,
	radius: float = 0.0,
	outline: Color = Color.TRANSPARENT,
	outline_width: float = 0.0
) -> void:
	if color.a > 0.001:
		ci.draw_colored_polygon(rounded_rect_points(rect, radius), color)
	if outline_width > 0.0 and outline.a > 0.001:
		var pts := rounded_rect_points(rect, radius)
		pts.append(pts[0])
		ci.draw_polyline(pts, outline, outline_width, true)


static func slab(
	ci: CanvasItem,
	rect: Rect2,
	top_color: Color,
	side_color: Color,
	outline: Color,
	depth: float = 8.0,
	radius: float = 3.0,
	shadow_offset: Vector2 = Vector2(8, 10),
	shadow_color: Color = ThemePalette.SHADOW
) -> void:
	if shadow_color.a > 0.001:
		fill(ci, Rect2(rect.position + shadow_offset, rect.size), shadow_color, radius)
	if depth > 0.0:
		fill(ci, Rect2(rect.position + Vector2(0.0, depth), rect.size), side_color, radius, outline, 1.4)
	fill(ci, rect, top_color, radius, outline, 2.0)


static func bracket(ci: CanvasItem, rect: Rect2, color: Color, length: float = 12.0, width: float = 2.0) -> void:
	var p := rect.position
	var e := rect.end
	ci.draw_line(p, p + Vector2(length, 0.0), color, width, true)
	ci.draw_line(p, p + Vector2(0.0, length), color, width, true)
	ci.draw_line(Vector2(e.x, p.y), Vector2(e.x - length, p.y), color, width, true)
	ci.draw_line(Vector2(e.x, p.y), Vector2(e.x, p.y + length), color, width, true)
	ci.draw_line(Vector2(p.x, e.y), Vector2(p.x + length, e.y), color, width, true)
	ci.draw_line(Vector2(p.x, e.y), Vector2(p.x, e.y - length), color, width, true)
	ci.draw_line(e, e - Vector2(length, 0.0), color, width, true)
	ci.draw_line(e, e - Vector2(0.0, length), color, width, true)


static func dashed_polyline(
	ci: CanvasItem,
	points: PackedVector2Array,
	color: Color,
	width: float = 1.5,
	dash: float = 7.0,
	gap: float = 7.0,
	offset: float = 0.0
) -> void:
	if points.size() < 2 or color.a <= 0.001:
		return
	var drawing := true
	var remaining: float = maxf(0.5, dash)
	var carry: float = fposmod(offset, dash + gap)
	if carry > dash:
		drawing = false
		remaining = dash + gap - carry
	else:
		remaining = dash - carry

	var segments := PackedVector2Array()
	for i in range(points.size() - 1):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var length: float = a.distance_to(b)
		if length <= 0.001:
			continue
		var dir: Vector2 = (b - a) / length
		var traveled := 0.0
		while traveled < length - 0.001:
			var step: float = minf(remaining, length - traveled)
			if drawing:
				segments.append(a + dir * traveled)
				segments.append(a + dir * (traveled + step))
			traveled += step
			remaining -= step
			if remaining <= 0.001:
				drawing = not drawing
				remaining = dash if drawing else gap
	if not segments.is_empty():
		# 一次 draw_multiline 取代上百次 draw_line，显著降低兼容渲染器 draw call。
		ci.draw_multiline(segments, color, width, true)


static func sample_polyline(points: PackedVector2Array, progress: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	if points.size() == 1:
		return points[0]
	var p: float = clampf(progress, 0.0, 1.0)
	var total: float = 0.0
	var lengths: PackedFloat32Array = PackedFloat32Array()
	for i in range(points.size() - 1):
		var l: float = points[i].distance_to(points[i + 1])
		lengths.append(l)
		total += l
	if total <= 0.0001:
		return points[0]
	var target: float = total * p
	var walked: float = 0.0
	for i in range(lengths.size()):
		var seg_len: float = lengths[i]
		if walked + seg_len >= target:
			var local_t: float = (target - walked) / maxf(seg_len, 0.0001)
			return points[i].lerp(points[i + 1], local_t)
		walked += seg_len
	return points[points.size() - 1]


static func ellipse_points(
	center: Vector2,
	radius_x: float,
	radius_y: float,
	rotation: float = 0.0,
	segments: int = 40
) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var seg: int = maxi(6, segments)
	for i in range(seg + 1):
		var a: float = TAU * float(i) / float(seg)
		var p := Vector2(cos(a) * radius_x, sin(a) * radius_y).rotated(rotation)
		pts.append(center + p)
	return pts


static func glow_circle(ci: CanvasItem, center: Vector2, radius: float, color: Color, rings: int = 4) -> void:
	for i in range(rings, 0, -1):
		var t: float = float(i) / float(rings)
		var alpha: float = color.a * (1.0 - t) * 0.7
		ci.draw_circle(center, radius * t, Color(color.r, color.g, color.b, alpha))


static func label_center(
	ci: CanvasItem,
	font: Font,
	center: Vector2,
	text: String,
	font_size: int,
	color: Color,
	width: float = 360.0,
	outline_color: Color = Color.TRANSPARENT,
	outline_size: int = 4
) -> void:
	var ascent: float = font.get_ascent(font_size)
	var descent: float = font.get_descent(font_size)
	var baseline: Vector2 = Vector2(center.x - width * 0.5, center.y + (ascent - descent) * 0.5)
	if outline_color.a > 0.001 and outline_size > 0:
		ci.draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, outline_size, outline_color)
	ci.draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, color)


static func label_left(
	ci: CanvasItem,
	font: Font,
	baseline_left: Vector2,
	text: String,
	font_size: int,
	color: Color,
	width: float = 360.0,
	outline_color: Color = Color.TRANSPARENT,
	outline_size: int = 4
) -> void:
	if outline_color.a > 0.001 and outline_size > 0:
		ci.draw_string_outline(font, baseline_left, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, outline_size, outline_color)
	ci.draw_string(font, baseline_left, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)


static func label_right(
	ci: CanvasItem,
	font: Font,
	baseline_right: Vector2,
	text: String,
	font_size: int,
	color: Color,
	width: float = 360.0,
	outline_color: Color = Color.TRANSPARENT,
	outline_size: int = 4
) -> void:
	var anchor := Vector2(baseline_right.x - width, baseline_right.y)
	if outline_color.a > 0.001 and outline_size > 0:
		ci.draw_string_outline(font, anchor, text, HORIZONTAL_ALIGNMENT_RIGHT, width, font_size, outline_size, outline_color)
	ci.draw_string(font, anchor, text, HORIZONTAL_ALIGNMENT_RIGHT, width, font_size, color)


static func vertical_text(
	ci: CanvasItem,
	font: Font,
	top_center: Vector2,
	text: String,
	font_size: int,
	color: Color,
	gap: float = 2.0
) -> void:
	var step: float = float(font_size) + gap
	var y: float = top_center.y + float(font_size) * 0.5
	for i in range(text.length()):
		var ch := text.substr(i, 1)
		label_center(ci, font, Vector2(top_center.x, y), ch, font_size, color, float(font_size) * 1.4)
		y += step


static func seal(
	ci: CanvasItem,
	font: Font,
	rect: Rect2,
	text: String,
	color: Color,
	font_size: int
) -> void:
	fill(ci, rect, Color(color.r, color.g, color.b, 0.94), 3.0, ThemePalette.INK, 1.6)
	label_center(
		ci,
		font,
		rect.get_center(),
		text,
		font_size,
		ThemePalette.PAPER_LIGHT,
		rect.size.x,
		ThemePalette.INK,
		2
	)
