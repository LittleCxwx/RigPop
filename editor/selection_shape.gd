extends RefCounted

var points := PackedVector2Array()
var active := false
var lasso := false

func start(point: Vector2, freehand: bool) -> void:
	active = true
	lasso = freehand
	points = PackedVector2Array([point, point])

func extend(point: Vector2, spacing: float = 2.0) -> void:
	points[-1] = point
	if lasso and points.size() < 4096 and points[-2].distance_to(point) >= spacing:
		points.append(point)

func polygon() -> PackedVector2Array:
	if lasso:
		var path := points.duplicate()
		while path.size() > 1 and (path[-1].is_equal_approx(path[-2]) or path[-1].is_equal_approx(path[0])):
			path.resize(path.size() - 1)
		return path
	var a := points[0]
	var b := points[-1]
	return PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])

func clear() -> void:
	active = false
	points.clear()

static func combines(previous: bool, hit: bool, add: bool, subtract: bool) -> bool:
	if add and subtract: return previous and hit
	if subtract: return previous and not hit
	return hit or (add and previous)

static func overlaps(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for p in a:
		if Geometry2D.is_point_in_polygon(p, b): return true
	for p in b:
		if Geometry2D.is_point_in_polygon(p, a): return true
	for i in a.size():
		for j in b.size():
			if Geometry2D.segment_intersects_segment(a[i], a[(i + 1) % a.size()], b[j], b[(j + 1) % b.size()]) != null:
				return true
	return false
