extends RefCounted

const STRIPS := 8

static func profile(rect: Rect2, axis_angle: float, pin: float, swing: float) -> Dictionary:
	var axis := Vector2.RIGHT.rotated(deg_to_rad(axis_angle))
	var normal := Vector2(-axis.y, axis.x)
	var length := 0.0
	var width := 0.0
	for point in corners(rect):
		length = maxf(length, point.dot(axis) - pin)
		width = maxf(width, absf(point.dot(normal)))
	if length < 0.1: return {}
	var maximum := minf(deg_to_rad(60.0), length / maxf(1.0, width) * 0.75)
	var angle := clampf(deg_to_rad(swing), -maximum, maximum)
	if absf(angle) < 0.00035: return {}
	return {"axis": axis, "normal": normal, "pin": pin, "length": length, "curvature": angle / length}

static func tangent(point: Vector2, bend: Dictionary) -> float:
	var axis: Vector2 = bend.axis
	return maxf(0, point.dot(axis) - float(bend.pin)) * float(bend.curvature)

static func deform(point: Vector2, bend: Dictionary) -> Vector2:
	var angle := tangent(point, bend)
	if is_zero_approx(angle): return point
	var axis: Vector2 = bend.axis
	var normal: Vector2 = bend.normal
	var curve := float(bend.curvature)
	return axis * (float(bend.pin) + sin(angle) / curve) + normal * ((1.0 - cos(angle)) / curve) + normal.rotated(angle) * point.dot(normal)

static func corners(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])

static func strips(rect: Rect2, bend: Dictionary) -> Array[PackedVector2Array]:
	var outline := corners(rect)
	if bend.is_empty(): return [outline]
	var result: Array[PackedVector2Array] = []
	var axis: Vector2 = bend.axis
	var pin := float(bend.pin)
	var step := float(bend.length) / STRIPS
	for i in range(-1, STRIPS):
		var section := outline
		if i >= 0: section = clip_edge(section, axis, pin + i * step, true)
		if i < STRIPS - 1: section = clip_edge(section, axis, pin + (i + 1) * step, false)
		if section.size() >= 3: result.append(section)
	return result

static func clip_edge(polygon: PackedVector2Array, axis: Vector2, edge: float, above: bool) -> PackedVector2Array:
	var result := PackedVector2Array()
	if polygon.is_empty(): return result
	var previous := polygon[polygon.size() - 1]
	var prior := previous.dot(axis) - edge
	for point in polygon:
		var current := point.dot(axis) - edge
		var inside := current >= 0 if above else current <= 0
		var was_inside := prior >= 0 if above else prior <= 0
		if inside != was_inside:
			var intersection := previous.lerp(point, prior / (prior - current))
			if result.is_empty() or not result[-1].is_equal_approx(intersection): result.append(intersection)
		if inside and (result.is_empty() or not result[-1].is_equal_approx(point)): result.append(point)
		previous = point
		prior = current
	if result.size() > 1 and result[0].is_equal_approx(result[-1]): result.remove_at(result.size() - 1)
	return result
