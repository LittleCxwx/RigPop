extends RefCounted

const Bending = preload("res://core/accessory_glue.gd")
const NEIGHBORS := [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, 0),
	Vector2i(1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1)]

static func trace(image: Image, attachment: Vector2) -> Array:
	var used := image.get_used_rect()
	if not used.has_area() or used.size == Vector2i.ONE: return []
	var mask := image.get_region(used)
	var scale := minf(1.0, 96.0 / maxi(used.size.x, used.size.y))
	var size := Vector2i((Vector2(used.size) * scale).ceil()).max(Vector2i.ONE)
	if size != used.size: mask.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	var region := Rect2i(Vector2i.ZERO, size)
	var grid := AStarGrid2D.new()
	grid.region = region
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	var root := Vector2i.ZERO
	var root_distance := INF
	var target := (attachment - Vector2(used.position)) * Vector2(size) / Vector2(used.size)
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			var solid := mask.get_pixelv(cell).a <= 0.08
			grid.set_point_solid(cell, solid)
			var distance := target.distance_squared_to(Vector2(cell) + Vector2(0.5, 0.5))
			if not solid and distance < root_distance:
				root_distance = distance
				root = cell
	if is_inf(root_distance): return []

	var edges := PackedVector2Array()
	var clearance := {}
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			if grid.is_point_solid(cell): continue
			for step in NEIGHBORS:
				var next: Vector2i = cell + step
				if region.has_point(next) and not grid.is_point_solid(next): continue
				clearance[cell] = 1
				edges.append(Vector2(cell))
				break
	var i := 0
	while i < edges.size():
		var cell := Vector2i(edges[i])
		var depth: int = clearance[cell]
		grid.set_point_weight_scale(cell, 1.0 + 4.0 / depth)
		for step in NEIGHBORS:
			var next: Vector2i = cell + step
			if not region.has_point(next) or grid.is_point_solid(next) or clearance.has(next): continue
			clearance[next] = depth + 1
			edges.append(Vector2(next))
		i += 1

	var queue: Array[Vector2i] = [root]
	var distance_from_root := {root: 0}
	i = 0
	while i < queue.size():
		var cell := queue[i]
		for step in NEIGHBORS:
			var next: Vector2i = cell + step
			if not region.has_point(next) or grid.is_point_solid(next) or distance_from_root.has(next): continue
			distance_from_root[next] = distance_from_root[cell] + 1
			queue.append(next)
		i += 1
	if queue.size() < 2: return []
	var tip := queue[-1]
	var farthest: int = distance_from_root[tip]
	var tip_score := -INF
	for index in range(queue.size() - 1, 0, -1):
		var cell := queue[index]
		var distance: int = distance_from_root[cell]
		if distance < farthest - maxi(1, farthest / 10): break
		var score := float(distance) + 1.6 * float(clearance[cell])
		if score > tip_score:
			tip = cell
			tip_score = score

	var route := grid.get_point_path(root, tip)
	var indices: Array[int] = [0, route.size() - 1]
	while indices.size() < Bending.MAX_PATH_POINTS:
		var best_gap := 0.35
		var best_index := -1
		var insertion := -1
		for section in range(1, indices.size()):
			var a := indices[section - 1]
			var b := indices[section]
			for j in range(a + 1, b):
				var closest := Geometry2D.get_closest_point_to_segment(route[j], route[a], route[b])
				var gap := route[j].distance_squared_to(closest)
				if gap <= best_gap: continue
				best_gap = gap
				best_index = j
				insertion = section
		if best_index < 0: break
		indices.insert(insertion, best_index)
	var path := []
	for index in indices:
		var point := Vector2(used.position) + (route[index] + Vector2(0.5, 0.5)) * Vector2(used.size) / Vector2(size)
		point /= Vector2(image.get_size())
		path.append([point.x, point.y])
	return path
