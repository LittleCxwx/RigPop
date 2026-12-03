extends RefCounted

const Bending = preload("res://core/accessory_glue.gd")
const MAX_DIVISIONS := 16
const MAX_VERTICES := 512
const EPSILON := 0.000002
static var grids := {}
static var edited_grids := {}

static func create(columns: int = 6, rows: int = 6) -> Dictionary:
	return {"columns": columns, "rows": rows, "offsets": {}, "target": "", "pins": {}, "strength": 1.0}

static func for_image(image: Image, detail: int = 0) -> Dictionary:
	var size := image.get_size()
	var longest := maxi(size.x, size.y)
	if detail <= 0:
		var mask := BitMap.new()
		mask.create_from_image_alpha(image, 0.01)
		var used := image.get_used_rect()
		var fill := float(mask.get_true_bit_count()) / maxi(1, used.get_area())
		detail = clampi(ceili(longest / 8.0) + roundi((1.0 - fill) * 5.0), 3, MAX_DIVISIONS)
	return create(clampi(roundi(float(size.x) / longest * detail), 1, mini(size.x, MAX_DIVISIONS)),
		clampi(roundi(float(size.y) / longest * detail), 1, mini(size.y, MAX_DIVISIONS)))

static func vector(pair: Array) -> Vector2:
	return Vector2(float(pair[0]), float(pair[1]))

static func glue_weight(mesh: Dictionary, key: String) -> float:
	if not mesh.pins.has(key): return 0.0
	return float(mesh.get("weights", {}).get(key, 1.0))

static func topology_key(mesh: Dictionary) -> String:
	if mesh.has("vertices"): return "custom:%s" % hash([mesh.vertices, mesh.triangles])
	return "%s:%s" % [int(mesh.columns), int(mesh.rows)]

static func fixed_vertex(mesh: Dictionary, index: int) -> bool:
	return mesh.get("fixed", {}).has(str(index))

static func paint_glue(mesh: Dictionary, points: PackedVector2Array, center: Vector2,
		radius: float, amount: float) -> bool:
	var weights: Dictionary = mesh.get("weights", {})
	var changed := false
	for key: String in mesh.pins:
		if fixed_vertex(mesh, int(key)): continue
		var distance := center.distance_to(points[int(key)])
		if distance >= radius: continue
		var previous := glue_weight(mesh, key)
		var updated := clampf(previous + amount * (1.0 - smoothstep(0.0, radius, distance)), 0.0, 1.0)
		if is_equal_approx(previous, updated): continue
		weights[key] = updated
		changed = true
	if changed: mesh.weights = weights
	return changed

static func grid(mesh: Dictionary) -> Dictionary:
	if mesh.has("vertices"):
		var key := topology_key(mesh)
		if not edited_grids.has(key):
			if edited_grids.size() >= 64: edited_grids.clear()
			var uv := PackedVector2Array()
			for point: Array in mesh.vertices: uv.append(vector(point))
			edited_grids[key] = {"uv": uv, "triangles": PackedInt32Array(mesh.triangles)}
		return edited_grids[key]
	var width := int(mesh.columns)
	var height := int(mesh.rows)
	var size := Vector2i(width, height)
	if grids.has(size): return grids[size]
	var uv := PackedVector2Array()
	var triangles := PackedInt32Array()
	for y in height + 1:
		for x in width + 1:
			uv.append(Vector2(float(x) / width, float(y) / height))
	for y in height:
		for x in width:
			var a := y * (width + 1) + x
			var c := a + width + 1
			triangles.append_array([a, a + 1, c + 1, a, c + 1, c])
	grids[size] = {"uv": uv, "triangles": triangles}
	return grids[size]

static func vertices(part: Dictionary, size: Vector2, bend: Dictionary = {}, frame_offsets: Dictionary = {}) -> PackedVector2Array:
	var mesh: Dictionary = part.mesh
	var pivot := vector(part.pivot)
	var positions := PackedVector2Array()
	for uv: Vector2 in grid(mesh).uv:
		positions.append(uv * size - pivot)
	for key in mesh.offsets:
		positions[int(key)] += vector(mesh.offsets[key]) * size
	for key in frame_offsets:
		positions[int(key)] += vector(frame_offsets[key]) * size
	if not bend.is_empty():
		for i in positions.size():
			if not fixed_vertex(mesh, i): positions[i] = Bending.deform(positions[i], bend)
	return positions

static func sample(mesh: Dictionary, points: PackedVector2Array, uv: Vector2) -> Vector2:
	if mesh.has("vertices"):
		var layout := grid(mesh)
		var indices: PackedInt32Array = layout.triangles
		var vertices_uv: PackedVector2Array = layout.uv
		for i in range(0, indices.size(), 3):
			var a := indices[i]
			var b := indices[i + 1]
			var c := indices[i + 2]
			var weights := barycentric(uv, vertices_uv[a], vertices_uv[b], vertices_uv[c])
			if minf(weights.x, minf(weights.y, weights.z)) >= -EPSILON:
				return points[a] * weights.x + points[b] * weights.y + points[c] * weights.z
		return points[0]
	var width := int(mesh.columns)
	var height := int(mesh.rows)
	var cell := uv.clamp(Vector2.ZERO, Vector2.ONE) * Vector2(width, height)
	var x := mini(floori(cell.x), width - 1)
	var y := mini(floori(cell.y), height - 1)
	var blend := cell - Vector2(x, y)
	var a := y * (width + 1) + x
	var c := a + width + 1
	if blend.x >= blend.y:
		return points[a] * (1.0 - blend.x) + points[a + 1] * (blend.x - blend.y) + points[c + 1] * blend.y
	return points[a] * (1.0 - blend.y) + points[c] * (blend.y - blend.x) + points[c + 1] * blend.x

static func barycentric(point: Vector2, a: Vector2, b: Vector2, c: Vector2) -> Vector3:
	var ab := b - a
	var ac := c - a
	var area := ab.cross(ac)
	if absf(area) <= EPSILON: return -Vector3.ONE
	var v := (point - a).cross(ac) / area
	var w := ab.cross(point - a) / area
	return Vector3(1.0 - v - w, v, w)

static func add_vertex(mesh: Dictionary, point: Vector2, frame_offsets: Array[Dictionary] = []) -> int:
	var layout := grid(mesh)
	var uv: PackedVector2Array = layout.uv.duplicate()
	if uv.size() >= MAX_VERTICES or point != point.clamp(Vector2.ZERO, Vector2.ONE): return -1
	for existing in uv:
		if existing.distance_squared_to(point) < 0.000004: return -1
	var new_index := uv.size()
	uv.append(point)
	var new_triangles := PackedInt32Array()
	var split := false
	var face := PackedInt32Array()
	var blend := Vector3.ZERO
	var indices: PackedInt32Array = layout.triangles
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var weights := barycentric(point, uv[a], uv[b], uv[c])
		if minf(weights.x, minf(weights.y, weights.z)) < -EPSILON:
			new_triangles.append_array([a, b, c])
			continue
		for edge in [Vector2i(a, b), Vector2i(b, c), Vector2i(c, a)]:
			append_face(new_triangles, uv, edge.x, edge.y, new_index)
		split = true
		face = PackedInt32Array([a, b, c])
		blend = weights
	if not split: return -1
	write_topology(mesh, uv, new_triangles)
	var all_offsets := frame_offsets.duplicate()
	all_offsets.append(mesh.offsets)
	for values in all_offsets:
		var offset := Vector2.ZERO
		for i in 3: offset += vector(values.get(str(face[i]), [0, 0])) * blend[i]
		if not offset.is_zero_approx():
			var limit := 1.0 if is_same(values, mesh.offsets) else 2.0
			offset = offset.clamp(Vector2.ONE * -limit, Vector2.ONE * limit)
			values[str(new_index)] = [offset.x, offset.y]
	return new_index

static func remove_vertex(mesh: Dictionary, index: int, frame_offsets: Array[Dictionary] = []) -> bool:
	var layout := grid(mesh)
	var uv: PackedVector2Array = layout.uv.duplicate()
	if index < 0 or index >= uv.size(): return false
	var point := uv[index]
	if ((is_zero_approx(point.x) or is_equal_approx(point.x, 1.0))
			and (is_zero_approx(point.y) or is_equal_approx(point.y, 1.0))): return false
	var next := {}
	var incoming := {}
	var kept := PackedInt32Array()
	var indices: PackedInt32Array = layout.triangles
	for i in range(0, indices.size(), 3):
		var face := [indices[i], indices[i + 1], indices[i + 2]]
		var slot := face.find(index)
		if slot < 0:
			kept.append_array(face)
			continue
		var a: int = face[(slot + 1) % 3]
		var b: int = face[(slot + 2) % 3]
		next[a] = b
		incoming[b] = true
	if next.is_empty(): return false
	var start: int = next.keys()[0]
	for key: int in next:
		if not incoming.has(key):
			start = key
			break
	var ring := PackedInt32Array()
	var outline := PackedVector2Array()
	var vertex := start
	while not ring.has(vertex):
		ring.append(vertex)
		outline.append(uv[vertex])
		if not next.has(vertex): break
		vertex = next[vertex]
	var fill := Geometry2D.triangulate_polygon(outline)
	if fill.size() != maxi(0, (ring.size() - 2) * 3): return false
	for i in range(0, fill.size(), 3):
		append_face(kept, uv, ring[fill[i]], ring[fill[i + 1]], ring[fill[i + 2]])
	for i in kept.size():
		if kept[i] > index: kept[i] -= 1
	uv.remove_at(index)
	var all_offsets := frame_offsets.duplicate()
	for field in ["offsets", "pins", "weights", "fixed"]:
		if mesh.has(field): all_offsets.append(mesh[field])
	for values in all_offsets:
		var shifted := {}
		for key in values:
			var id := int(key)
			if id != index: shifted[str(id - int(id > index))] = values[key]
		values.assign(shifted)
	write_topology(mesh, uv, kept)
	return true

static func append_face(triangles: PackedInt32Array, uv: PackedVector2Array, a: int, b: int, c: int) -> void:
	var area := (uv[b] - uv[a]).cross(uv[c] - uv[a])
	if absf(area) > EPSILON: triangles.append_array([a, b, c] if area > 0.0 else [a, c, b])

static func write_topology(mesh: Dictionary, uv: PackedVector2Array, indices: PackedInt32Array) -> void:
	var values := []
	for point in uv: values.append([point.x, point.y])
	mesh.vertices = values
	mesh.triangles = Array(indices)

static func uv_at(mesh: Dictionary, points: PackedVector2Array, point: Vector2) -> Vector2:
	var layout := grid(mesh)
	var indices: PackedInt32Array = layout.triangles
	var uv: PackedVector2Array = layout.uv
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var offset := point - points[a]
		var edge := points[b] - points[a]
		var other := points[c] - points[a]
		var area := edge.cross(other)
		if absf(area) < 0.00001: continue
		var s := offset.cross(other) / area
		var t := edge.cross(offset) / area
		if s >= -0.00001 and t >= -0.00001 and s + t <= 1.00001:
			return (uv[a] + (uv[b] - uv[a]) * s + (uv[c] - uv[a]) * t).clamp(Vector2.ZERO, Vector2.ONE)
	return Vector2(-1, -1)

static func opaque(image: Image, uv: Vector2) -> bool:
	if uv.x < 0 or uv.y < 0 or uv.x > 1 or uv.y > 1: return false
	var size := image.get_size()
	var pixel := Vector2i(uv * Vector2(size)).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	return image.get_pixelv(pixel).a >= 0.2

static func coverage(image: Image, mesh: Dictionary) -> Dictionary:
	var indices := PackedInt32Array()
	var active := {}
	if mesh.has("vertices"):
		var topology := grid(mesh)
		var uv: PackedVector2Array = topology.uv
		var faces: PackedInt32Array = topology.triangles
		var size := Vector2(image.get_size())
		var used := image.get_used_rect()
		for i in range(0, faces.size(), 3):
			var face := faces.slice(i, i + 3)
			var a := uv[face[0]] * size
			var b := uv[face[1]] * size
			var c := uv[face[2]] * size
			if triangle_covers_art(image, used, a, b, c):
				indices.append_array(face)
				for index in face: active[index] = true
		return {"indices": indices, "active": active}
	var columns := int(mesh.columns)
	var rows := int(mesh.rows)
	var step := Vector2(image.get_size()) / Vector2(columns, rows)
	var used := image.get_used_rect()
	for row in rows:
		for column in columns:
			var start := Vector2(column, row) * step
			var end := Vector2(column + 1, row + 1) * step
			var pixels := Rect2i(Vector2i(start.floor()), Vector2i(end.ceil() - start.floor())).intersection(used)
			var top := false
			var bottom := false
			for y in range(pixels.position.y, pixels.end.y):
				for x in range(pixels.position.x, pixels.end.x):
					if image.get_pixel(x, y).a <= 0.0: continue
					# A source texel may straddle the diagonal and cover both triangles.
					top = top or (x + 1 - start.x) / step.x > (y - start.y) / step.y
					bottom = bottom or (x - start.x) / step.x < (y + 1 - start.y) / step.y
					if top and bottom: break
				if top and bottom: break
			var a := row * (columns + 1) + column
			var c := a + columns + 1
			if top: indices.append_array([a, a + 1, c + 1])
			if bottom: indices.append_array([a, c + 1, c])
	for index in indices: active[index] = true
	return {"indices": indices, "active": active}

static func triangle_covers_art(image: Image, used: Rect2i, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var lo := a.min(b).min(c).floor()
	var hi := a.max(b).max(c).ceil()
	var bounds := Rect2i(Vector2i(lo), Vector2i(hi - lo)).intersection(used)
	var edges := [b - a, c - b, a - c]
	var corners := [a, b, c]
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			if image.get_pixel(x, y).a <= 0.0: continue
			var center := Vector2(x + 0.5, y + 0.5)
			var inside := true
			for j in 3:
				var edge: Vector2 = edges[j]
				if edge.cross(center - corners[j]) + (absf(edge.x) + absf(edge.y)) * 0.5 <= 0.0:
					inside = false
					break
			if inside: return true
	return false

static func outline_edges(image: Image, mesh: Dictionary, indices: PackedInt32Array) -> Array:
	var uv: PackedVector2Array = grid(mesh).uv
	var visited := {}
	var segments := []
	var size := Vector2(image.get_size())
	for i in range(0, indices.size(), 3):
		for j in 3:
			var a := indices[i + j]
			var b := indices[i + (j + 1) % 3]
			var key := Vector2i(mini(a, b), maxi(a, b))
			if visited.has(key): continue
			visited[key] = true
			var steps := maxi(1, ceili(((uv[b] - uv[a]) * size).length() * 2.0))
			var start := -1
			for s in range(steps + 1):
				var point := uv[a].lerp(uv[b], (s + 0.5) / steps)
				if s < steps and touches_art(image, point):
					if start < 0: start = s
				elif start >= 0:
					segments.append([a, b, float(start) / steps, float(s) / steps])
					start = -1
	return segments

static func touches_art(image: Image, uv: Vector2) -> bool:
	var epsilon := Vector2(0.001, 0.001) / Vector2(image.get_size())
	for direction in [Vector2.ONE, -Vector2.ONE, Vector2(1, -1), Vector2(-1, 1)]:
		if opaque(image, (uv + direction * epsilon).clamp(Vector2.ZERO, Vector2.ONE)): return true
	return false

static func overlap(source: Dictionary, target: Dictionary, source_image: Image, target_image: Image,
		transforms: Dictionary) -> Dictionary:
	var pins := {}
	var layout: Dictionary = grid(source.mesh)
	var points := vertices(source, source_image.get_size())
	var mapping: Transform2D = transforms[target.id].affine_inverse() * transforms[source.id]
	var target_mesh: Dictionary = target.get("mesh", {})
	var target_points := PackedVector2Array()
	if not target_mesh.is_empty(): target_points = vertices(target, target_image.get_size())
	for i in points.size():
		if not opaque(source_image, layout.uv[i]): continue
		var point: Vector2 = mapping * points[i]
		var uv := (point + vector(target.pivot)) / Vector2(target_image.get_size()) if target_mesh.is_empty() \
			else uv_at(target_mesh, target_points, point)
		if opaque(target_image, uv): pins[str(i)] = [uv.x, uv.y]
	return pins

static func root_overlap(source: Dictionary, target: Dictionary, source_image: Image, target_image: Image,
		transforms: Dictionary) -> Dictionary:
	var pins := overlap(source, target, source_image, target_image, transforms)
	var spring: Dictionary = source.spring
	var axis := Vector2.RIGHT.rotated(deg_to_rad(float(spring.get("axis_angle", 90.0))))
	var points := vertices(source, source_image.get_size())
	var pin := float(spring.get("pin", 0.0))
	var used := source_image.get_used_rect()
	var rect := Rect2(Vector2(used.position) - vector(source.pivot), used.size)
	var cutoff := pin + maxf(1.0, (Bending.extent(rect, axis) - pin) * 0.12)
	var path := Bending.path_profile(spring.get("path", []), source_image.get_size(), vector(source.pivot), spring.get("sections", []))
	for key in pins.keys():
		if path.is_empty():
			if points[int(key)].dot(axis) > cutoff: pins.erase(key)
		elif Bending.section_distance(points[int(key)], path) > maxf(1.0, float(path.length) * 0.12):
			pins.erase(key)
	return pins

static func move_vertex(mesh: Dictionary, index: int, delta: Vector2, pixel_size: Vector2 = Vector2.ZERO) -> bool:
	var key := str(index)
	if fixed_vertex(mesh, index) or glue_weight(mesh, key) > 0.0 or delta.is_zero_approx(): return false
	var layout := grid(mesh)
	var uv: PackedVector2Array = layout.uv
	var indices: PackedInt32Array = layout.triangles
	var original := vector(mesh.offsets.get(key, [0, 0]))
	var position := uv[index] + original
	var desired := (original + delta).clamp(-Vector2.ONE, Vector2.ONE)
	if pixel_size != Vector2.ZERO: desired = (desired * pixel_size).round() / pixel_size
	var movement := desired - original
	var fraction := 1.0
	for i in range(0, indices.size(), 3):
		var corners := PackedInt32Array([indices[i], indices[i + 1], indices[i + 2]])
		var slot := corners.find(index)
		if slot < 0: continue
		var first := corners[(slot + 1) % 3]
		var second := corners[(slot + 2) % 3]
		var b := uv[first] + vector(mesh.offsets.get(str(first), [0, 0]))
		var c := uv[second] + vector(mesh.offsets.get(str(second), [0, 0]))
		var minimum := 0.12 * (uv[first] - uv[index]).cross(uv[second] - uv[index])
		var before := (b - position).cross(c - position)
		var after := (b - position - movement).cross(c - position - movement)
		if after < minimum and after < before:
			fraction = minf(fraction, clampf((before - minimum) / (before - after), 0.0, 1.0))
	if pixel_size != Vector2.ZERO and fraction < 1.0: return false
	var adjusted := original + movement * fraction
	if adjusted.is_equal_approx(original): return false
	mesh.offsets[key] = [adjusted.x, adjusted.y]
	return true

static func valid_points(values: Variant, count: int, minimum: float, maximum: float) -> bool:
	if not values is Dictionary or values.size() > count: return false
	for key in values:
		if not key is String or not key.is_valid_int() or int(key) < 0 or int(key) >= count or str(int(key)) != key:
			return false
		var pair = values[key]
		if not pair is Array or pair.size() != 2: return false
		for value in pair:
			if value is not int and not value is float: return false
			if not is_finite(value) or value < minimum or value > maximum: return false
	return true

static func target_cycle(parts: Dictionary, source: String, target: String) -> bool:
	var visited := {source: true}
	while not target.is_empty():
		if visited.has(target): return true
		visited[target] = true
		var part: Dictionary = parts.get(target, {})
		var mesh = part.get("mesh", {})
		target = str(mesh.get("target", "")) if mesh is Dictionary else ""
	return false

static func valid(mesh: Variant) -> bool:
	if not mesh is Dictionary: return false
	for key in ["columns", "rows"]:
		var size = mesh.get(key)
		if not size is int and not size is float: return false
		if not is_finite(size) or size < 1 or size > MAX_DIVISIONS or floorf(size) != size: return false
	var count := (int(mesh.columns) + 1) * (int(mesh.rows) + 1)
	if mesh.has("vertices") or mesh.has("triangles"):
		if not valid_topology(mesh): return false
		count = mesh.vertices.size()
	if not mesh.get("target") is String: return false
	var strength = mesh.get("strength")
	if not strength is int and not strength is float: return false
	if not is_finite(strength) or strength < 0 or strength > 1: return false
	for field in ["offsets", "pins"]:
		if not valid_points(mesh.get(field), count, 0.0 if field == "pins" else -1.0, 1.0): return false
	var weights = mesh.get("weights", {})
	if not weights is Dictionary or weights.size() > mesh.pins.size(): return false
	for key in weights:
		var weight = weights[key]
		if not mesh.pins.has(key) or (not weight is int and not weight is float): return false
		if not is_finite(weight) or weight < 0 or weight > 1: return false
	var fixed = mesh.get("fixed", {})
	if not fixed is Dictionary or fixed.size() > count: return false
	for key in fixed:
		if not key is String or not key.is_valid_int() or int(key) < 0 or int(key) >= count or str(int(key)) != key or fixed[key] != true:
			return false
	return not mesh.target.is_empty() or mesh.pins.is_empty()

static func valid_topology(mesh: Dictionary) -> bool:
	var vertices_data = mesh.get("vertices")
	var triangles_data = mesh.get("triangles")
	if not vertices_data is Array or vertices_data.size() < 4 or vertices_data.size() > MAX_VERTICES: return false
	if not triangles_data is Array or triangles_data.is_empty() or triangles_data.size() % 3 != 0 or triangles_data.size() > MAX_VERTICES * 6:
		return false
	var uv := PackedVector2Array()
	for pair in vertices_data:
		if not pair is Array or pair.size() != 2: return false
		for value in pair:
			if (not value is float and not value is int) or not is_finite(value) or value < 0 or value > 1: return false
		uv.append(vector(pair))
	for value in triangles_data:
		if (not value is float and not value is int) or not is_finite(value) or value < 0 or value >= uv.size() or floorf(value) != value:
			return false
	var area := 0.0
	for i in range(0, triangles_data.size(), 3):
		var a := uv[int(triangles_data[i])]
		var face_area := (uv[int(triangles_data[i + 1])] - a).cross(uv[int(triangles_data[i + 2])] - a)
		if face_area <= EPSILON: return false
		area += face_area
	return absf(area - 2.0) < EPSILON * 8.0
