extends Node2D

const Character = preload("res://core/character.gd")
const Effects = preload("res://runtime/shared/pixel_effects.gd")
const Secondary = preload("res://runtime/shared/secondary_motion.gd")
const Glue = preload("res://core/accessory_glue.gd")
const ArtMesh = preload("res://core/art_mesh.gd")

var model: Dictionary = {}
var textures: Dictionary = {}
var action_id := "idle"
var frame := 0.0
var overlay_id := ""
var overlay_frame := 0
var layers: Array = []
var mirrored := false
var playing := false
var clock := 0.0
var show_effects := true
var force_nearest := false
var secondary := Secondary.new()
var drawn_effects: Array[Dictionary] = []
var live_effects: Array[Dictionary] = []
var bends := {}
var mesh_points := {}
var preview_part := ""
var preview_offset := Vector2.ZERO
var neutral_bend_part := ""
var prop_pose := Callable()
var prop_draw := Callable()
var prop_bounds := Callable()
var prop_hands := PackedStringArray()
var pixel_viewport: SubViewport
var pixel_art: Node2D
var pixel_display: Sprite2D
var pixel_transforms := {}
var coverage_cache := {}
var used_rect_cache := {}

func _ready() -> void:
	pixel_viewport = SubViewport.new()
	pixel_viewport.transparent_bg = true
	pixel_viewport.disable_3d = true
	pixel_viewport.world_2d = World2D.new()
	pixel_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(pixel_viewport)
	pixel_art = Node2D.new()
	pixel_art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pixel_viewport.add_child(pixel_art)
	pixel_art.draw.connect(func() -> void: draw_scene(pixel_art, pixel_transforms))
	pixel_display = Sprite2D.new()
	pixel_display.centered = false
	pixel_display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pixel_display.texture = pixel_viewport.get_texture()
	pixel_display.hide()
	add_child(pixel_display)

func pixel_grid_enabled() -> bool:
	return bool(model.get("modules", {}).get("rigpop.art", {}).get("pixel_grid", false))

func invalidate_art(texture: Texture2D) -> void:
	var id := texture.get_instance_id()
	var prefix := "%s:" % id
	for key in coverage_cache.keys():
		if key.begins_with(prefix): coverage_cache.erase(key)
	used_rect_cache.erase(id)
	queue_redraw()

func mesh_coverage(texture: Texture2D, mesh: Dictionary) -> Dictionary:
	var key := "%s:%s" % [texture.get_instance_id(), ArtMesh.topology_key(mesh)]
	if not coverage_cache.has(key):
		if coverage_cache.size() >= 128: coverage_cache.clear()
		var image := texture.get_image()
		var coverage := ArtMesh.coverage(image, mesh)
		coverage.image = image
		coverage_cache[key] = coverage
	return coverage_cache[key]

func physics_rect(part: Dictionary, texture: Texture2D) -> Rect2:
	var pivot := Character.vec(part.pivot)
	if not part.get("spring", {}).has("sections"): return Rect2(-pivot, texture.get_size())
	var key := texture.get_instance_id()
	if not used_rect_cache.has(key):
		if used_rect_cache.size() >= 128: used_rect_cache.clear()
		var image := texture.get_image()
		used_rect_cache[key] = image.get_used_rect() if image != null else Rect2i(Vector2i.ZERO, texture.get_size())
	var used: Rect2i = used_rect_cache[key]
	if not used.has_area(): return Rect2(-pivot, texture.get_size())
	return Rect2(Vector2(used.position) - pivot, used.size)

func _process(delta: float) -> void:
	if playing:
		clock += delta
		var clip := Character.find_action(model, action_id)
		if not clip.is_empty():
			frame = sample_frame(clip, clock, clip.loop)
		refresh_motion(delta, Vector2.ZERO)

static func sample_frame(clip: Dictionary, time: float, loop: bool = true) -> float:
	var count := float(clip.get("frames", 1))
	var value := time * float(clip.get("fps", 8))
	return fposmod(value, count) if loop else clampf(value, 0.0, count - 0.0001)

func pose_transforms() -> Dictionary:
	var angles := secondary.angles.duplicate()
	bends.clear()
	var clip := Character.find_action(model, action_id)
	var overlay := Character.find_action(model, overlay_id)
	for part in model.get("parts", []):
		var spring: Dictionary = part.get("spring", {})
		if not spring.get("enabled", false) or not spring.get("bend", false) or part.get("physics_pinned", false):
			continue
		var swing := float(angles.get(part.id, 0))
		angles.erase(part.id)
		var sample := Character.layered_pose(clip, part.id, frame, overlay, overlay_frame, layers)
		var texture: Texture2D = textures.get(str(sample.get("asset", part.asset)))
		if texture == null: continue
		var rect := physics_rect(part, texture)
		var headings: PackedFloat32Array = secondary.chain_angles.get(part.id, PackedFloat32Array())
		var sections := Glue.posed_sections(spring.get("sections", []), sample.get("bend_turns", {}))
		var bend := {}
		if part.has("mesh") and spring.has("path"):
			if part.id == neutral_bend_part:
				sections = sections.duplicate(true)
				for section in sections: section.turn = 0.0
				headings = PackedFloat32Array()
				swing = 0.0
			bend = Glue.path_profile(spring.path, texture.get_size(), Character.vec(part.pivot), sections, headings, swing)
		if bend.is_empty():
			bend = Glue.profile(rect, float(spring.get("axis_angle", 90.0)), maxf(0, float(spring.get("pin", 0))), swing, headings, sections)
		if not bend.is_empty(): bends[part.id] = bend
	if absf(secondary.drag_angle) >= 0.02:
		for part in model.get("parts", []):
			if str(part.parent).is_empty(): angles[part.id] = secondary.drag_angle
	var transforms := Character.transforms(model, clip, frame, overlay, overlay_frame, layers, angles, bends)
	apply_preview_offset(transforms)
	if prop_pose.is_valid(): prop_pose.call(model, transforms)
	mesh_points.clear()
	var parts: Array = model.get("parts", [])
	if not parts.any(func(part: Dictionary) -> bool: return part.has("mesh")): return transforms
	var mesh_parts := {}
	var dimensions := {}
	var frame_offsets := {}
	for part in parts:
		if not transforms.has(part.id): continue
		mesh_parts[part.id] = part
		var pose := Character.layered_pose(clip, part.id, frame, overlay, overlay_frame, layers)
		var texture: Texture2D = textures.get(str(pose.get("asset", part.asset)))
		if texture != null: dimensions[part.id] = texture.get_size()
		if pose.has("mesh_offsets"): frame_offsets[part.id] = pose.mesh_offsets
	for part in mesh_parts.values():
		if part.has("mesh") and dimensions.has(part.id):
			solve_mesh(part, mesh_parts, dimensions, transforms, frame_offsets)
	return transforms

func solve_mesh(part: Dictionary, parts: Dictionary, dimensions: Dictionary, transforms: Dictionary,
		frame_offsets: Dictionary) -> PackedVector2Array:
	if mesh_points.has(part.id): return mesh_points[part.id]
	var points := ArtMesh.vertices(part, dimensions[part.id], bends.get(part.id, {}), frame_offsets.get(part.id, {}))
	mesh_points[part.id] = points
	var mesh: Dictionary = part.mesh
	if mesh.pins.is_empty() or not dimensions.has(mesh.target): return points
	var target: Dictionary = parts[mesh.target]
	var target_points := PackedVector2Array()
	if target.has("mesh"): target_points = solve_mesh(target, parts, dimensions, transforms, frame_offsets)
	var relative: Transform2D = transforms[part.id].affine_inverse() * transforms[target.id]
	for key in mesh.pins:
		var index := int(key)
		if ArtMesh.fixed_vertex(mesh, index): continue
		var uv := ArtMesh.vector(mesh.pins[key])
		var anchor: Vector2
		if target_points.is_empty():
			anchor = uv * dimensions[target.id] - Character.vec(target.pivot)
			if bends.has(target.id): anchor = Glue.deform(anchor, bends[target.id])
		else:
			anchor = ArtMesh.sample(target.mesh, target_points, uv)
		points[index] = points[index].lerp(relative * anchor, float(mesh.strength) * ArtMesh.glue_weight(mesh, key))
	mesh_points[part.id] = points
	return points

func art_outline(part: Dictionary, used: Rect2) -> PackedVector2Array:
	if mesh_points.has(part.id): return mesh_points[part.id]
	var rect := Rect2(used.position - Character.vec(part.pivot), used.size)
	var bend: Dictionary = bends.get(part.id, {})
	if bend.is_empty(): return Glue.corners(rect)
	var points := PackedVector2Array()
	for strip in Glue.strips(rect, bend):
		for point in strip: points.append(Glue.deform(point, bend))
	return points

func trigger_effect(cue: Dictionary) -> void:
	if not Effects.DURATIONS.has(cue.get("preset", "")): return
	if live_effects.size() >= 6: live_effects.pop_front()
	live_effects.append({"cue": cue, "age": 0.0})

func refresh_motion(delta: float, movement: Vector2, drag_speed_x: float = 0.0) -> void:
	var clip := Character.find_action(model, action_id)
	var anchors := Character.transforms(model, clip, frame, Character.find_action(model, overlay_id), overlay_frame, layers)
	apply_preview_offset(anchors)
	secondary.advance(model, delta, movement, drag_speed_x, -1.0 if mirrored else 1.0, anchors)
	for i in range(live_effects.size() - 1, -1, -1):
		var effect := live_effects[i]
		effect.age += delta
		if effect.age >= Effects.DURATIONS[effect.cue.preset]: live_effects.remove_at(i)
	refresh_effects()

func apply_preview_offset(transforms: Dictionary) -> void:
	if preview_part.is_empty() or preview_offset.is_zero_approx(): return
	var branch := {preview_part: true}
	var pending: Array = model.get("parts", []).duplicate()
	for _pass in pending.size():
		var changed := false
		for i in range(pending.size() - 1, -1, -1):
			var part: Dictionary = pending[i]
			if not branch.has(part.id) and not branch.has(part.parent): continue
			branch[part.id] = true
			if transforms.has(part.id):
				var t: Transform2D = transforms[part.id]
				t.origin += preview_offset
				transforms[part.id] = t
			pending.remove_at(i)
			changed = true
		if not changed: break

func refresh_effects() -> void:
	drawn_effects.clear()
	if show_effects:
		var clip := Character.find_action(model, action_id)
		var has_cues: bool = not live_effects.is_empty() or not clip.get("effects", []).is_empty()
		for layer in layers:
			has_cues = has_cues or (not layer.get("merge_pose", false) and not layer.clip.get("effects", []).is_empty())
		if has_cues:
			var transforms := pose_transforms()
			drawn_effects = Effects.sample(clip, frame, transforms, mirrored)
			for layer in layers:
				if not layer.get("merge_pose", false):
					drawn_effects.append_array(Effects.sample(layer.clip, float(layer.frame), transforms, mirrored))
			for effect in live_effects:
				Effects.sample_cue(drawn_effects, effect.cue, effect.age, transforms, mirrored)
	queue_redraw()

func draw_effects(output: Node2D, back: bool) -> void:
	for cell in drawn_effects:
		if cell.back == back: output.draw_rect(cell.box, cell.color)

func draw_art(output: Node2D, texture: Texture2D, part: Dictionary) -> void:
	if mesh_points.has(part.id):
		var layout := ArtMesh.grid(part.mesh)
		var indices := mesh_coverage(texture, part.mesh).indices as PackedInt32Array
		if indices.is_empty(): return
		RenderingServer.canvas_item_add_triangle_array(output.get_canvas_item(), indices,
			mesh_points[part.id], PackedColorArray([Color.WHITE]), layout.uv,
			PackedInt32Array(), PackedFloat32Array(), texture.get_rid())
		return
	var pivot := Character.vec(part.pivot)
	var bend: Dictionary = bends.get(part.id, {})
	if bend.is_empty():
		output.draw_texture(texture, -pivot)
		return
	var dimensions := texture.get_size()
	for strip in Glue.strips(Rect2(-pivot, dimensions), bend):
		var positions := PackedVector2Array()
		var uvs := PackedVector2Array()
		for point in strip:
			positions.append(Glue.deform(point, bend))
			uvs.append((point + pivot) / dimensions)
		output.draw_polygon(positions, PackedColorArray([Color.WHITE]), uvs, texture)

func _draw() -> void:
	var smooth: bool = model.get("modules", {}).get("rigpop.art", {}).get("texture_filter", "nearest") == "linear"
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if smooth and not force_nearest else CanvasItem.TEXTURE_FILTER_NEAREST
	var transforms := pose_transforms()
	var pixel := pixel_grid_enabled() and not transforms.is_empty()
	if pixel:
		var bounds := pixel_bounds(transforms)
		if bounds.size.x > 8192 or bounds.size.y > 8192:
			pixel = false
		else:
			pixel_viewport.size = Vector2i(bounds.size).max(Vector2i(2, 2))
			pixel_art.position = -bounds.position
			pixel_display.position = bounds.position
			pixel_transforms = transforms
			pixel_art.queue_redraw()
			pixel_display.show()
			pixel_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	if not pixel:
		pixel_display.hide()
		pixel_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		draw_scene(self, transforms)

func pixel_bounds(transforms: Dictionary) -> Rect2:
	var bounds := Rect2(Vector2.ZERO, Vector2.ZERO)
	var first := true
	var clip := Character.find_action(model, action_id)
	var overlay := Character.find_action(model, overlay_id)
	for part in model.get("parts", []):
		if not transforms.has(part.id) or not Character.visible_with_parent(model, part, clip, frame, overlay, overlay_frame, layers): continue
		var pose := Character.layered_pose(clip, part.id, frame, overlay, overlay_frame, layers)
		var texture: Texture2D = textures.get(str(pose.get("asset", part.asset)))
		if texture == null: continue
		for point in art_outline(part, Rect2(Vector2.ZERO, texture.get_size())):
			var pos: Vector2 = transforms[part.id] * point
			if mirrored: pos.x = -pos.x
			if first:
				bounds.position = pos
				first = false
			else:
				bounds = bounds.expand(pos)
	if prop_bounds.is_valid(): bounds = bounds.merge(prop_bounds.call().grow(4.0))
	for cell in drawn_effects: bounds = bounds.merge(cell.box)
	bounds = bounds.grow(2)
	var start := bounds.position.floor()
	return Rect2(start, bounds.end.ceil() - start)

func draw_scene(output: Node2D, transforms: Dictionary) -> void:
	var clip := Character.find_action(model, action_id)
	var overlay := Character.find_action(model, overlay_id)
	draw_effects(output, true)
	var parts := Character.draw_order(model)
	for p in parts:
		if not p.id in prop_hands: draw_part(output, p, clip, overlay, transforms)
	if prop_draw.is_valid():
		output.draw_set_transform_matrix(Transform2D.IDENTITY)
		prop_draw.call(output)
		for p in parts:
			if p.id in prop_hands: draw_part(output, p, clip, overlay, transforms, 0.63)
	output.draw_set_transform_matrix(Transform2D.IDENTITY)
	draw_effects(output, false)

func draw_part(output: Node2D, p: Dictionary, clip: Dictionary, overlay: Dictionary, transforms: Dictionary, size_factor: float = 1.0) -> void:
	var pose := Character.layered_pose(clip, p.id, frame, overlay, overlay_frame, layers)
	var asset: String = str(pose.get("asset", p.asset))
	if not textures.has(asset) or not transforms.has(p.id) or not Character.visible_with_parent(model, p, clip, frame, overlay, overlay_frame, layers): return
	var t: Transform2D = transforms[p.id]
	if mirrored: t = Transform2D(Vector2(-1, 0), Vector2(0, 1), Vector2.ZERO) * t
	output.draw_set_transform_matrix(t.scaled_local(Vector2.ONE * size_factor))
	draw_art(output, textures[asset], p)
