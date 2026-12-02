extends RefCounted

const STRIPS := 8
const MIN_SECTION := 0.045

static func spring_preset(kind: String) -> Dictionary:
	match kind:
		"tail":
			return {"enabled": true, "bend": true, "axis_angle": -14, "pin": 4, "segments": 4,
				"lag": 0.63, "limit": 38, "stiffness": 92, "damping": 7.0, "weight": 1.0}
		"ear":
			return {"enabled": true, "bend": true, "axis_angle": -90, "pin": 2, "segments": 3,
				"lag": 0.42, "limit": 33, "stiffness": 128, "damping": 7.0, "weight": 1.0}
		_:
			return {"enabled": true, "bend": true, "axis_angle": 49, "pin": 6, "segments": 4,
				"lag": 0.48, "limit": 42, "stiffness": 82, "damping": 8.0, "weight": 1.0}

static func sections_for(spring: Dictionary, count: int) -> Array:
	var previous: Array = spring.get("sections", [])
	if previous.size() == count: return previous.duplicate(true)
	var sections := []
	var before := 0.0
	for i in count:
		var end := float(i + 1) / count
		var heading := 0.0
		var start := 0.0
		for section in previous:
			var boundary: float = section.end
			heading += float(section.turn) * clampf((end - start) / (boundary - start), 0.0, 1.0)
			start = boundary
		sections.append({"end": end, "turn": clampf(heading - before, -58.0, 58.0)})
		before = heading
	return sections

static func extent(rect: Rect2, axis: Vector2) -> float:
	var end := 0.0
	for point in corners(rect): end = maxf(end, point.dot(axis))
	return end

static func profile(rect: Rect2, axis_angle: float, pin: float, swing: float,
		headings: PackedFloat32Array = PackedFloat32Array(), sections: Array = []) -> Dictionary:
	var axis := Vector2.RIGHT.rotated(deg_to_rad(axis_angle))
	var normal := Vector2(-axis.y, axis.x)
	var length := 0.0
	var width := 0.0
	for point in corners(rect):
		length = maxf(length, point.dot(axis) - pin)
		width = maxf(width, absf(point.dot(normal)))
	if length < 0.1: return {}
	var count := sections.size() if not sections.is_empty() else headings.size()
	if count > 1:
		var chain := []
		var heading := 0.0
		var center := Vector2(pin, 0.0)
		var bent := false
		var start := 0.0
		var rest_heading := 0.0
		for i in count:
			var end := length * (float(sections[i].end) if not sections.is_empty() else float(i + 1) / count)
			var span := end - start
			var step_limit := minf(deg_to_rad(58.0), span / maxf(1.0, width) * 0.82)
			if not sections.is_empty(): rest_heading += float(sections[i].turn)
			var dynamic := float(headings[i]) if i < headings.size() else swing * float(i + 1) / count
			var delta := clampf(deg_to_rad(rest_heading + dynamic) - heading, -step_limit, step_limit)
			var curvature := delta / span
			chain.append({"center": center, "heading": heading, "curvature": curvature, "start": start, "end": end})
			center += arc_step(span, heading, curvature)
			heading += delta
			start = end
			bent = bent or absf(delta) > 0.00035
		if not bent and sections.is_empty(): return {}
		return {"axis": axis, "normal": normal, "pin": pin, "length": length, "chain": chain}
	var maximum := minf(deg_to_rad(60.0), length / maxf(1.0, width) * 0.75)
	var angle := clampf(deg_to_rad(swing), -maximum, maximum)
	if absf(angle) < 0.00035: return {}
	return {"axis": axis, "normal": normal, "pin": pin, "length": length, "curvature": angle / length}

static func tangent(point: Vector2, bend: Dictionary) -> float:
	var axis: Vector2 = bend.axis
	var distance := maxf(0, point.dot(axis) - float(bend.pin))
	if bend.has("chain"):
		var segment := segment_at(distance, bend.chain)
		return float(segment.heading) + (distance - float(segment.start)) * float(segment.curvature)
	return distance * float(bend.curvature)

static func segment_at(distance: float, chain: Array) -> Dictionary:
	for segment: Dictionary in chain:
		if distance < float(segment.end): return segment
	return chain.back()

static func arc_step(length: float, heading: float, curvature: float) -> Vector2:
	var turn := length * curvature
	if absf(turn) < 0.00001: return Vector2(length, 0.0).rotated(heading)
	return Vector2(sin(turn), 2.0 * pow(sin(turn * 0.5), 2.0)).rotated(heading) / curvature

static func deform(point: Vector2, bend: Dictionary) -> Vector2:
	if bend.has("chain"):
		var chain_axis: Vector2 = bend.axis
		var lateral: Vector2 = bend.normal
		var distance := point.dot(chain_axis) - float(bend.pin)
		if distance <= 0.0: return point
		var segment := segment_at(distance, bend.chain)
		var along := distance - float(segment.start)
		var center: Vector2 = segment.center + arc_step(along, segment.heading, segment.curvature)
		var heading := float(segment.heading) + along * float(segment.curvature)
		return chain_axis * center.x + lateral * center.y + lateral.rotated(heading) * point.dot(lateral)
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
	var lines := [pin]
	if bend.has("chain"):
		for segment in bend.chain:
			for i in [1, 2, 3]:
				lines.append(pin + lerpf(segment.start, segment.end, float(i) / 3.0))
	else:
		for i in range(1, STRIPS + 1): lines.append(pin + float(bend.length) * i / STRIPS)
	for i in range(-1, lines.size()):
		var section := outline
		if i >= 0: section = clip_edge(section, axis, lines[i], true)
		if i + 1 < lines.size(): section = clip_edge(section, axis, lines[i + 1], false)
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
