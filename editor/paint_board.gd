extends "res://runtime/shared/character_view.gd"

var layer_transform := Transform2D.IDENTITY
var texture_points := PackedVector2Array()
var layer_points := PackedVector2Array()
var triangles := PackedInt32Array()
var paint_bounds := Rect2()
var edit_ratio := Vector2.ONE
var transform_layer := ""
var transform_background: Texture2D

func resolve_layer(p: Dictionary, clip: Dictionary, overlay: Dictionary, transforms: Dictionary, size_factor: float = 1.0) -> Dictionary:
	var art := super.resolve_layer(p, clip, overlay, transforms, size_factor)
	if not art.is_empty() and p.id == transform_layer and transform_background != null:
		art.texture = transform_background
	return art

func setup(character: Dictionary, art: Dictionary, action: String, cursor: int, part: Dictionary,
		image: Image, bounds: Rect2) -> void:
	model = character
	textures = art
	action_id = action
	frame = cursor
	show_effects = false
	force_nearest = true
	var transforms := pose_transforms()
	paint_bounds = bounds.merge(pixel_bounds(transforms)) if bounds.has_area() else pixel_bounds(transforms)
	texture_points.clear()
	layer_points.clear()
	triangles = PackedInt32Array()
	if image != null and transforms.has(part.id):
		var pose := Character.pose(Character.find_action(model, action_id), part.id, frame)
		var texture: Texture2D = textures.get(pose.get("asset", part.asset))
		var art_size := texture.get_size() if texture != null else Vector2(image.get_size())
		edit_ratio = art_size / Vector2(image.get_size())
		var pivot := image_pivot(part)
		layer_transform = transforms[part.id]
		layer_transform.origin -= layer_transform.basis_xform(pivot)
		if mesh_points.has(part.id):
			var layout := ArtMesh.grid(part.mesh)
			for uv: Vector2 in layout.uv:
				texture_points.append(uv * art_size)
			for point: Vector2 in mesh_points[part.id]:
				layer_points.append(point + pivot)
			triangles = layout.triangles
		elif bends.has(part.id):
			for strip in Glue.strips(Rect2(-pivot, art_size), bends[part.id]):
				var start := texture_points.size()
				for point in strip:
					texture_points.append(point + pivot)
					layer_points.append(Glue.deform(point, bends[part.id]) + pivot)
				for i in range(1, strip.size() - 1):
					triangles.append_array([start, start + i, start + i + 1])
	queue_redraw()

func layer_to_board(point: Vector2) -> Vector2:
	point *= edit_ratio
	if triangles.is_empty(): return layer_transform * point
	var mapped := map_triangle(point, texture_points, layer_points)
	return layer_transform * mapped if mapped.is_finite() else Vector2.INF

func board_to_layer(point: Vector2) -> Vector2:
	var local := layer_transform.affine_inverse() * point
	if triangles.is_empty(): return local / edit_ratio
	return map_triangle(local, layer_points, texture_points) / edit_ratio

func map_triangle(point: Vector2, source: PackedVector2Array, target: PackedVector2Array) -> Vector2:
	for i in range(triangles.size() - 3, -1, -3):
		var a := triangles[i]
		var b := triangles[i + 1]
		var c := triangles[i + 2]
		var weight := ArtMesh.barycentric(point, source[a], source[b], source[c])
		if minf(weight.x, minf(weight.y, weight.z)) >= -0.00001:
			return target[a] * weight.x + target[b] * weight.y + target[c] * weight.z
	return Vector2.INF

func layer_selection(polygon: PackedVector2Array) -> Array[PackedVector2Array]:
	var local := layer_transform.affine_inverse() * polygon
	if triangles.is_empty():
		for i in local.size(): local[i] /= edit_ratio
		return [local]
	var regions: Array[PackedVector2Array] = []
	for i in range(0, triangles.size(), 3):
		var a := triangles[i]
		var b := triangles[i + 1]
		var c := triangles[i + 2]
		var face := PackedVector2Array([layer_points[a], layer_points[b], layer_points[c]])
		if absf((face[1] - face[0]).cross(face[2] - face[0])) < 0.00001: continue
		for region in Geometry2D.intersect_polygons(local, face):
			for j in region.size():
				var weight := ArtMesh.barycentric(region[j], face[0], face[1], face[2])
				region[j] = (texture_points[a] * weight.x + texture_points[b] * weight.y + texture_points[c] * weight.z) / edit_ratio
			regions.append(region)
	return regions

# 取角色画面，排除编辑辅助线、参考图、洋葱皮和棋盘。
func sample_visible(point: Vector2, images: Dictionary) -> Color:
	if pixel_display.visible and DisplayServer.get_name() != "headless":
		var cell := Vector2i((point - pixel_display.position).floor())
		var composite := pixel_viewport.get_texture().get_image()
		if composite != null and Rect2i(Vector2i.ZERO, composite.get_size()).has_point(cell):
			var sampled := composite.get_pixelv(cell)
			if sampled.a > 0:
				return Color(sampled.r / sampled.a, sampled.g / sampled.a, sampled.b / sampled.a, sampled.a).clamp()
			return Color.TRANSPARENT
	var clip := Character.find_action(model, action_id)
	var transforms := pose_transforms()
	var result := Color.TRANSPARENT
	for part in Character.draw_order(model):
		if not transforms.has(part.id) or not Character.visible_with_parent(model, part, clip, frame): continue
		var pose := Character.pose(clip, part.id, frame)
		var source: Image = images.get(pose.get("asset", part.asset))
		if source == null: continue
		var local: Vector2 = transforms[part.id].affine_inverse() * point
		var uv := (local + image_pivot(part)) / Vector2(source.get_size())
		if mesh_points.has(part.id):
			uv = ArtMesh.uv_at(part.mesh, mesh_points[part.id], local)
		if not uv.is_finite() or not Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv): continue
		var color := source.get_pixelv(Vector2i(uv * Vector2(source.get_size())))
		color.a *= float(part.get("appearance", {}).get("opacity", 1.0))
		var mask: Image = images.get(part.get("mask", ""))
		if mask != null: color.a *= mask.get_pixelv(Vector2i(uv * Vector2(mask.get_size()))).r
		result = result.blend(color)
	return result
