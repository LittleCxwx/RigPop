extends Control

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const Bending = preload("res://core/accessory_glue.gd")
const View = preload("res://runtime/shared/character_view.gd")
const ThemeKit = preload("res://editor/theme.gd")
const SelectionShape = preload("res://editor/selection_shape.gd")

signal part_selected(id: String)
signal drag_started
signal part_dragged(id: String, offset: Vector2)
signal drag_finished
signal vertex_dragged(id: String, index: int, offset: Vector2)
signal vertex_drag_finished
signal vertex_glue_toggled(id: String, index: int)
signal duplicate_drag_started(id: String)
signal glue_stroke_started
signal glue_stroke_finished
signal glue_painted(id: String, points: PackedVector2Array, center: Vector2, radius: float, amount: float)
signal preview_started
signal vertex_selected
signal vertex_added(id: String, uv: Vector2)
signal vertex_deleted(id: String, index: int)
signal vertex_fixed(id: String, index: int)
signal section_drag_started
signal section_dragged(id: String, index: int, field: String, value: float)
signal section_drag_finished
signal section_selected
signal physics_path_edited(id: String, path: Array)
signal selection_changed(ids: PackedStringArray)
signal tool_changed(tool: String)
signal rotation_started
signal rotation_dragged(id: String, degrees: float)
signal rotation_pivot_dragged(id: String, offset: Vector2)
signal rotation_finished

const SECTION_COLORS := ThemeKit.PHYSICS_SECTION_COLORS

var view: Node2D
var ghost: Node2D
var selected := ""
var selected_ids := PackedStringArray()
var tool := "move"
var selection_shape := SelectionShape.new()
var selection_add := false
var selection_subtract := false
var rotation_drag := {}
signal zoom_changed

var zoom := 7.0
var pan := Vector2.ZERO
var bones := true
var checker := true
var onion := false
var dragging := false
var pan_button := 0
var space_down := false
var duplicate_drag := false
var drag_axis := -1
var drag_origin := Vector2.ZERO
var last_offset := Vector2.ZERO
var bounds := Rect2(-20, -40, 40, 48)
var auto_fit := true
var mesh_mode := false
var sections_mode := false:
	set(value):
		sections_mode = value
		if not value: path_editing = false
var section_drag := {}
var section_index := 0
var section_key_edit := false
var path_editing := false:
	set(value):
		path_editing = value
		if view != null: view.neutral_bend_part = selected if value else ""
		queue_redraw()
var mesh_overlay := Node2D.new()
var dragged_vertex := -1
var glue_tool := false
var glue_erase := false
var glue_radius := 12.0
var glue_strength := 0.35
var glue_stroke_points := PackedVector2Array()
var glue_last := Vector2.ZERO
var glue_cursor := Vector2.ZERO
var show_glue_cursor := false
var active_vertex := -1
var active_vertex_part := ""
var adding_vertex := false
var preview_dragging := false
var preview_origin := Vector2.ZERO
var preview_remaining := 0.0

func _ready() -> void:
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	ghost = View.new()
	ghost.show_effects = false
	ghost.modulate = Color(0.95, 0.93, 0.9, 0.22)
	add_child(ghost)
	view = View.new()
	add_child(view)
	add_child(mesh_overlay)
	mesh_overlay.draw.connect(draw_mesh_overlay)
	mouse_exited.connect(func() -> void:
		show_glue_cursor = false
		mesh_overlay.queue_redraw())
	resized.connect(_resize_view)

func draw_mesh_overlay() -> void:
	if selection_shape.active: draw_selection_shape()
	if tool == "rotate" and not mesh_mode: draw_rotation_handles()
	if not mesh_mode: return
	var part := Character.find_part(view.model, selected)
	var points := mesh_screen_points(part)
	if points.is_empty(): return
	var coverage := selected_coverage(part)
	if coverage.is_empty(): return
	if not coverage.has("edges"):
		coverage.edges = ArtMesh.outline_edges(coverage.image, part.mesh, coverage.indices)
	var layout := section_layout(part) if sections_mode else {}
	var neutral := PackedVector2Array()
	if not layout.is_empty():
		var pose := Character.pose(Character.find_action(view.model, view.action_id), part.id, view.frame)
		neutral = ArtMesh.vertices(part, coverage.image.get_size(), {}, pose.get("mesh_offsets", {}))
	for edge in coverage.edges:
		var a := points[edge[0]]
		var b := points[edge[1]]
		if not layout.is_empty():
			draw_section_edge(edge, a, b, neutral, layout.profile)
			continue
		var ink := Color("55d0e9")
		if glue_tool: ink = glue_color((ArtMesh.glue_weight(part.mesh, str(edge[0])) + ArtMesh.glue_weight(part.mesh, str(edge[1]))) * 0.5)
		mesh_overlay.draw_line(a.lerp(b, edge[2]), a.lerp(b, edge[3]), ink, 1.0, true)
	if not layout.is_empty():
		if path_editing and layout.profile.has("path"):
			draw_path_points(layout)
		else:
			draw_section_dividers(part, layout, coverage.image)
			draw_section_handles(part, layout, coverage, points)
		return
	for i in mesh_handles(part, coverage):
		var weight := ArtMesh.glue_weight(part.mesh, str(i))
		var color := Color("ffbe68") if weight > 0.0 else Color("ecfaff")
		var radius := 4.1 if i == dragged_vertex else 3.1
		if ArtMesh.fixed_vertex(part.mesh, i): color = Color("72d6a0")
		if glue_tool and part.mesh.pins.has(str(i)):
			color = glue_color(weight)
			radius = 5.0
			mesh_overlay.draw_circle(points[i], radius + 1, Color("f7edff"))
		mesh_overlay.draw_circle(points[i], radius, color)
		if i == selected_vertex():
			mesh_overlay.draw_arc(points[i], radius + 2.6, 0.0, TAU, 24, Color("fff6ca"), 1.2, true)
	if glue_tool and show_glue_cursor and not part.mesh.pins.is_empty():
		mesh_overlay.draw_arc(glue_cursor, glue_radius * zoom, 0.0, TAU, 48, Color("f3deff"), 1.2, true)

func set_tool(value: String) -> void:
	tool = value
	if value != "move":
		mesh_mode = false
		glue_tool = false
		sections_mode = false
		adding_vertex = false
	mouse_default_cursor_shape = CURSOR_DRAG if value == "hand" else CURSOR_CROSS
	tool_changed.emit(value)
	queue_redraw()

func draw_selection_shape() -> void:
	var outline := selection_shape.polygon()
	var color := Color("cbb9ff")
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		mesh_overlay.draw_line(a, b, Color("252236"), 2.7)
		mesh_overlay.draw_dashed_line(a, b, color, 1.3, 5.0)

func rotation_layout() -> Dictionary:
	var part := Character.find_part(view.model, selected)
	if part.is_empty() or not Character.visible_with_parent(view.model, part,
			Character.find_action(view.model, view.action_id), view.frame): return {}
	var transforms: Dictionary = view.pose_transforms()
	if not transforms.has(selected): return {}
	var t: Transform2D = transforms[selected]
	var center := section_to_screen(t, Character.rotation_pivot(part))
	var facing := t.x.normalized()
	if view.mirrored: facing.x = -facing.x
	return {"center": center, "tip": center + facing * 43.0, "direction": facing, "transform": t}

func draw_rotation_handles() -> void:
	var handle := rotation_layout()
	if handle.is_empty(): return
	var center: Vector2 = handle.center
	var tip: Vector2 = handle.tip
	var facing: Vector2 = handle.direction
	var accent := Color("bfa4ff")
	var normal := facing.orthogonal() * 5.0
	mesh_overlay.draw_arc(center, 43.0, 0.0, TAU, 48, Color(accent, 0.48), 1.0, true)
	mesh_overlay.draw_line(center, tip, Color("272235"), 4.6, true)
	mesh_overlay.draw_line(center, tip, accent, 2.0, true)
	mesh_overlay.draw_colored_polygon(PackedVector2Array([tip, tip - facing * 11 + normal, tip - facing * 11 - normal]), accent)
	mesh_overlay.draw_circle(center, 7.0, Color("282238"))
	mesh_overlay.draw_arc(center, 6.0, 0.0, TAU, 24, accent, 2.0, true)
	mesh_overlay.draw_circle(center, 2.0, ThemeKit.INK)

func start_rotation(position: Vector2) -> bool:
	if layer_locked(selected): return false
	var handle := rotation_layout()
	if handle.is_empty(): return false
	var distance := position.distance_to(handle.center)
	var move_pivot := distance <= 10.0
	if not move_pivot and absf(distance - 43.0) > 10.0: return false
	rotation_drag = {"id": selected, "handle": handle, "pivot": move_pivot, "mouse": position,
		"previous": position - handle.center, "degrees": 0.0}
	rotation_started.emit()
	return true

func update_rotation(position: Vector2, snap: bool) -> void:
	var handle: Dictionary = rotation_drag.handle
	if rotation_drag.pivot:
		var t: Transform2D = handle.transform
		var offset: Vector2 = (position - rotation_drag.mouse) / zoom
		if view.mirrored: offset.x = -offset.x
		rotation_pivot_dragged.emit(rotation_drag.id, t.affine_inverse().basis_xform(offset))
	else:
		var direction: Vector2 = position - handle.center
		if direction.length() < 5.0: return
		var previous: Vector2 = rotation_drag.previous
		rotation_drag.degrees += rad_to_deg(previous.angle_to(direction)) * (-1.0 if view.mirrored else 1.0)
		rotation_drag.previous = direction
		var degrees: float = rotation_drag.degrees
		rotation_dragged.emit(rotation_drag.id, snappedf(degrees, 15.0) if snap else degrees)

func finish_rotation() -> void:
	if rotation_drag.is_empty(): return
	rotation_drag.clear()
	rotation_finished.emit()

func apply_selection(hits: PackedStringArray, add: bool, subtract: bool) -> void:
	var next := PackedStringArray()
	for part: Dictionary in Character.draw_order(view.model):
		if SelectionShape.combines(selected_ids.has(part.id), hits.has(part.id), add, subtract):
			next.append(part.id)
	next.reverse()
	selection_changed.emit(next)

func finish_selection(position: Vector2) -> void:
	selection_shape.extend(position)
	var polygon := selection_shape.polygon()
	var source := PackedStringArray()
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon: bounds = bounds.expand(point)
	if bounds.size.x < 3 or bounds.size.y < 3:
		var id := hit_test((position - origin()) / zoom)
		if not id.is_empty(): source.append(id)
	else:
		var transforms: Dictionary = view.pose_transforms()
		var clip := Character.find_action(view.model, view.action_id)
		for part: Dictionary in view.model.get("parts", []):
			if not transforms.has(part.id) or not Character.visible_with_parent(view.model, part, clip, view.frame): continue
			var t: Transform2D = transforms[part.id]
			if part.get("kind", "part") == "joint":
				if Geometry2D.is_point_in_polygon(section_to_screen(t, Vector2.ZERO), polygon): source.append(part.id)
				continue
			var used := visible_part_bounds(part, clip, t)
			if used.size() >= 3 and SelectionShape.overlaps(polygon, used): source.append(part.id)
	selection_shape.clear()
	apply_selection(source, selection_add, selection_subtract)

func visible_part_bounds(part: Dictionary, clip: Dictionary, t: Transform2D) -> PackedVector2Array:
	var pose := Character.pose(clip, part.id, view.frame)
	var texture: Texture2D = view.textures.get(str(pose.get("asset", part.asset)))
	if texture == null: return PackedVector2Array()
	var image := texture.get_image()
	if image == null or not image.get_used_rect().has_area(): return PackedVector2Array()
	var outline: PackedVector2Array
	if view.mesh_points.has(part.id):
		var coverage: Dictionary = view.mesh_coverage(texture, part.mesh)
		outline = PackedVector2Array()
		for index in coverage.active: outline.append(view.mesh_points[part.id][index])
	else:
		outline = view.art_outline(part, Rect2(image.get_used_rect()))
	var shape := PackedVector2Array()
	for point in outline: shape.append(section_to_screen(t, point))
	return Geometry2D.convex_hull(shape)

func section_layout(part: Dictionary) -> Dictionary:
	if not part.get("spring", {}).has("sections"): return {}
	var pose := Character.pose(Character.find_action(view.model, view.action_id), part.id, view.frame)
	var texture: Texture2D = view.textures.get(str(pose.get("asset", part.asset)))
	if texture == null or not Character.visible_with_parent(view.model, part,
			Character.find_action(view.model, view.action_id), view.frame): return {}
	var transforms: Dictionary = view.pose_transforms()
	var profile: Dictionary = view.bends.get(part.id, {})
	if not transforms.has(part.id) or not profile.has("chain"): return {}
	var t: Transform2D = transforms[part.id]
	return {"transform": t, "profile": profile, "rect": view.physics_rect(part, texture),
		"dimensions": texture.get_size(), "pivot": view.image_pivot(part)}

func section_to_screen(t: Transform2D, point: Vector2) -> Vector2:
	var world := t * point
	if view.mirrored: world.x = -world.x
	return origin() + world * zoom

func section_handles(layout: Dictionary) -> Array:
	var handles := []
	var profile: Dictionary = layout.profile
	for segment in profile.chain:
		var t: Transform2D = layout.transform
		var center := section_to_screen(t, Bending.section_center(segment.start, profile))
		var local_angle := float(segment.heading) + float(segment.curvature) * (float(segment.end) - float(segment.start))
		var axis := Bending.section_axis(segment.start, profile)
		var facing := t.basis_xform(axis.rotated(local_angle)).normalized()
		if view.mirrored: facing.x = -facing.x
		var length := clampf((float(segment.end) - float(segment.start)) * zoom * 0.68, 15.0, 32.0)
		handles.append({"circle": center, "arrow": center + facing * length, "direction": facing})
	return handles

func draw_section_edge(edge: Array, a: Vector2, b: Vector2, neutral: PackedVector2Array, profile: Dictionary) -> void:
	var start := Bending.section_distance(neutral[edge[0]], profile)
	var end := Bending.section_distance(neutral[edge[1]], profile)
	var cuts: Array[float] = [edge[2], edge[3]]
	if not is_equal_approx(start, end):
		for span in profile.chain:
			var ratio := (float(span.start) - start) / (end - start)
			if ratio > float(edge[2]) and ratio < float(edge[3]): cuts.append(ratio)
		cuts.sort()
	for i in range(1, cuts.size()):
		var midpoint := lerpf(start, end, (cuts[i - 1] + cuts[i]) * 0.5)
		var tint := Color("8b93a5")
		if midpoint >= 0.0:
			var segment := Bending.segment_at(midpoint, profile.chain)
			tint = SECTION_COLORS[profile.chain.find(segment) % SECTION_COLORS.size()]
		mesh_overlay.draw_line(a.lerp(b, cuts[i - 1]), a.lerp(b, cuts[i]), Color(tint, 0.78), 1.2, true)

func draw_section_dividers(part: Dictionary, layout: Dictionary, image: Image) -> void:
	var profile: Dictionary = layout.profile
	var pivot: Vector2 = layout.pivot
	var size_in_pixels := Vector2(image.get_size())
	for i in profile.chain.size():
		var segment: Dictionary = profile.chain[i]
		var distance := float(segment.start)
		var axis := Bending.section_axis(distance, profile)
		var normal := Vector2(-axis.y, axis.x)
		var line: Vector2 = Bending.point_at(profile.path, profile.distances, distance) if profile.has("path") else profile.axis * (float(profile.pin) + distance)
		var low := INF
		var high := -INF
		for corner in Bending.corners(layout.rect):
			var projected := (corner - line).dot(normal)
			low = minf(low, projected)
			high = maxf(high, projected)
		var steps := clampi(ceili((high - low) * 1.5), 1, 512)
		var center := Bending.section_center(distance, profile)
		var bent_normal := normal.rotated(float(segment.heading))
		var color: Color = SECTION_COLORS[i % SECTION_COLORS.size()]
		var first := -1
		for j in range(steps + 1):
			var midpoint := line + normal * lerpf(low, high, (j + 0.5) / steps)
			if j < steps and ArtMesh.opaque(image, (midpoint + pivot) / size_in_pixels):
				if first < 0: first = j
			elif first >= 0:
				var a := center + bent_normal * lerpf(low, high, float(first) / steps)
				var b := center + bent_normal * lerpf(low, high, float(j) / steps)
				mesh_overlay.draw_line(section_to_screen(layout.transform, a),
					section_to_screen(layout.transform, b), color, 2.0, true)
				first = -1

func draw_section_handles(part: Dictionary, layout: Dictionary, coverage: Dictionary, mesh_points: PackedVector2Array) -> void:
	for key: String in part.mesh.pins:
		if ArtMesh.glue_weight(part.mesh, key) > 0 and coverage.active.has(int(key)):
			mesh_overlay.draw_circle(mesh_points[int(key)], 2.8, Color("ff8fc7"))
	var profile: Dictionary = layout.profile
	var handles := section_handles(layout)
	for i in handles.size():
		var handle: Dictionary = handles[i]
		var start: Vector2 = handle.circle
		var tip: Vector2 = handle.arrow
		var facing: Vector2 = handle.direction
		var color: Color = SECTION_COLORS[i % SECTION_COLORS.size()]
		var segment: Dictionary = profile.chain[i]
		var guide := PackedVector2Array([start])
		if profile.has("path"):
			for station: float in profile.stations:
				if station > float(segment.start) and station < float(segment.end):
					guide.append(section_to_screen(layout.transform, Bending.section_center(station, profile)))
		guide.append(section_to_screen(layout.transform, Bending.section_center(segment.end, profile)))
		mesh_overlay.draw_polyline(guide, Color("202333"), 4.0, true)
		mesh_overlay.draw_polyline(guide, Color(color, 0.85), 2.0, true)
		mesh_overlay.draw_line(start, tip, Color("202333"), 4.2, true)
		mesh_overlay.draw_line(start, tip, color, 2.0, true)
		var wing := facing.orthogonal() * 4.0
		mesh_overlay.draw_colored_polygon(PackedVector2Array([tip + facing * 2.0, tip - facing * 7.0 + wing, tip - facing * 7.0 - wing]), color)
	for i in handles.size():
		var center: Vector2 = handles[i].circle
		var color: Color = SECTION_COLORS[i % SECTION_COLORS.size()]
		mesh_overlay.draw_circle(center, 6.2, Color("1e2536"))
		mesh_overlay.draw_arc(center, 5.0, 0.0, TAU, 24, color, 1.7, true)
		if section_drag.get("index", -1) == i: mesh_overlay.draw_circle(center, 2.4, color)
		elif i == section_index: mesh_overlay.draw_arc(center, 8.0, 0.0, TAU, 24, color, 1.2, true)

func start_section_drag(position: Vector2, axis_tool: bool) -> bool:
	if layer_locked(selected): return false
	var part := Character.find_part(view.model, selected)
	var layout := section_layout(part)
	if layout.is_empty(): return false
	var handles := section_handles(layout)
	var index := -1
	var distance := 9.0
	var is_arrow := false
	for i in handles.size():
		var handle: Dictionary = handles[i]
		for key in ["circle", "arrow"]:
			var gap := position.distance_to(handle[key])
			if gap < distance:
				distance = gap
				index = i
				is_arrow = key == "arrow"
	if index < 0: return false
	section_index = index
	section_selected.emit()
	var spring: Dictionary = part.spring
	var curved: bool = layout.profile.has("path")
	if curved and index == 0 and not is_arrow: return true
	var field := ("axis_angle" if axis_tool and index == 0 and not curved else "turn") if is_arrow else ("pin" if index == 0 else "end")
	var ref_index := index - 1 if field == "end" else index
	var initial: float = spring.get(field, 0.0) if field in ["axis_angle", "pin"] else spring.sections[ref_index][field]
	if field == "turn" and section_key_edit:
		var clip := Character.find_action(view.model, view.action_id)
		var pose := Character.pose(clip, part.id, view.frame)
		initial = clampf(initial + float(pose.get("bend_turns", {}).get(str(ref_index), 0.0)), -58.0, 58.0)
	section_drag = {"id": part.id, "index": index, "field": field, "ref_index": ref_index,
		"initial": initial, "mouse": position, "center": handles[index].circle, "layout": layout}
	section_drag_started.emit()
	return true

func move_section_handle(position: Vector2) -> void:
	var part := Character.find_part(view.model, section_drag.id)
	if not part.get("spring", {}).has("sections"): return
	var layout: Dictionary = section_drag.layout
	var profile: Dictionary = layout.profile
	var field: String = section_drag.field
	var value: float = section_drag.initial
	var index: int = section_drag.ref_index
	if field in ["axis_angle", "turn"]:
		var first: Vector2 = section_drag.mouse - section_drag.center
		var next: Vector2 = position - section_drag.center
		if next.length() < 3.0: return
		var rotation := rad_to_deg(first.angle_to(next)) * (-1.0 if view.mirrored else 1.0)
		value = wrapf(value + rotation, -180.0, 180.0) if field == "axis_angle" else clampf(value + rotation, -58.0, 58.0)
	else:
		var t: Transform2D = layout.transform
		var offset: Vector2 = (position - section_drag.mouse) / zoom
		if view.mirrored: offset.x = -offset.x
		var local := t.affine_inverse().basis_xform(offset)
		var delta := 0.0
		if profile.has("path"):
			var original_distance := float(section_drag.initial) * float(profile.length)
			var center := Bending.section_center(original_distance, profile)
			delta = Bending.projected_distance(center + local, profile.moved, profile.stations) - original_distance
		else:
			delta = local.dot(profile.axis)
		if field == "pin":
			value = clampf(value + delta, 0.0, maxf(0.0, float(profile.pin) + float(profile.length) - 2.0))
		else:
			var sections: Array = part.spring.sections
			var lower := float(sections[index - 1].end) if index > 0 else 0.0
			var upper := float(sections[index + 1].end)
			value = clampf(value + delta / float(profile.length), lower + Bending.MIN_SECTION, upper - Bending.MIN_SECTION)
	section_dragged.emit(part.id, index, field, value)

func finish_section_drag() -> void:
	if section_drag.is_empty(): return
	section_drag.clear()
	section_drag_finished.emit()

func path_screen_points(layout: Dictionary) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point: Vector2 in layout.profile.path:
		result.append(section_to_screen(layout.transform, point))
	return result

func draw_path_points(layout: Dictionary) -> void:
	var points := path_screen_points(layout)
	mesh_overlay.draw_polyline(points, Color("212333"), 5.0, true)
	mesh_overlay.draw_polyline(points, Color("e3dcff"), 2.4, true)
	for i in points.size():
		var color := Color("6ae0f1") if i == 0 else (Color("ffbf73") if i == points.size() - 1 else Color("e3dcff"))
		mesh_overlay.draw_circle(points[i], 5.5, Color("1e2536"), true, -1.0, true)
		mesh_overlay.draw_circle(points[i], 3.4, color, true, -1.0, true)

func start_path_edit(position: Vector2, add_point: bool, remove_point: bool = false) -> void:
	if layer_locked(selected): return
	var part := Character.find_part(view.model, selected)
	var layout := section_layout(part)
	if layout.is_empty() or not layout.profile.has("path"): return
	var points := path_screen_points(layout)
	var index := -1
	var nearest := 9.0
	for i in points.size():
		var distance := position.distance_to(points[i])
		if distance >= nearest: continue
		index = i
		nearest = distance
	var path: Array = part.spring.path.duplicate(true)
	if remove_point:
		if index <= 0 or index >= path.size() - 1: return
		path.remove_at(index)
	elif add_point:
		if index >= 0 or path.size() >= Bending.MAX_PATH_POINTS: return
		nearest = 12.0
		var projected := Vector2.ZERO
		for i in range(1, points.size()):
			var point := Geometry2D.get_closest_point_to_segment(position, points[i - 1], points[i])
			var distance := position.distance_to(point)
			if distance >= nearest: continue
			projected = point
			index = i
			nearest = distance
		if index < 0: return
		var uv := path_uv(projected, layout)
		path.insert(index, [uv.x, uv.y])
	else:
		if index < 0: return
		section_drag = {"id": part.id, "index": index, "layout": layout, "field": "path"}
	if not Character.valid_physics_path(path): return
	section_drag_started.emit()
	if add_point or remove_point:
		physics_path_edited.emit(part.id, path)
		section_drag_finished.emit()

func path_uv(position: Vector2, layout: Dictionary) -> Vector2:
	var world := (position - origin()) / zoom
	if view.mirrored: world.x = -world.x
	var t: Transform2D = layout.transform
	var point: Vector2 = t.affine_inverse() * world + layout.pivot
	return (point / layout.dimensions).clamp(Vector2.ZERO, Vector2.ONE)

func move_path_point(position: Vector2) -> void:
	var part := Character.find_part(view.model, section_drag.id)
	if not part.get("spring", {}).has("path"): return
	var path: Array = part.spring.path.duplicate(true)
	var point := path_uv(position, section_drag.layout)
	path[int(section_drag.index)] = [point.x, point.y]
	if Character.valid_physics_path(path): physics_path_edited.emit(part.id, path)

func glue_color(weight: float) -> Color:
	return Color("faf4ff").lerp(Color("850d69"), weight)

func brush_glue(position: Vector2, erase: bool) -> void:
	var radius := glue_radius * zoom
	var spacing := maxf(1.0, radius * 0.35)
	var distance := glue_last.distance_to(position)
	if distance < spacing: return
	for _i in range(floori(distance / spacing)):
		var point := glue_last.move_toward(position, spacing)
		glue_painted.emit(selected, glue_stroke_points, point, radius, -glue_strength if erase else glue_strength)
		glue_last = point

func start_glue(position: Vector2, erase: bool) -> bool:
	if layer_locked(selected): return false
	var part := Character.find_part(view.model, selected)
	if not part.has("mesh") or part.mesh.pins.is_empty(): return false
	glue_stroke_points = mesh_screen_points(part)
	if glue_stroke_points.is_empty(): return false
	glue_last = position
	glue_stroke_started.emit()
	glue_painted.emit(selected, glue_stroke_points, position, glue_radius * zoom, -glue_strength if erase else glue_strength)
	return true

func finish_glue() -> void:
	if glue_stroke_points.is_empty(): return
	glue_stroke_points.clear()
	glue_stroke_finished.emit()

func selected_coverage(part: Dictionary) -> Dictionary:
	if not part.has("mesh"): return {}
	var pose := Character.pose(Character.find_action(view.model, view.action_id), part.id, view.frame)
	var texture: Texture2D = view.textures.get(str(pose.get("asset", part.asset)))
	if texture == null: return {}
	return view.mesh_coverage(texture, part.mesh)

func mesh_handles(part: Dictionary, coverage: Dictionary) -> Array:
	if coverage.is_empty(): return []
	if not coverage.has("handles"):
		var uv: PackedVector2Array = ArtMesh.grid(part.mesh).uv
		coverage.handles = coverage.active.keys().filter(func(i: int) -> bool: return ArtMesh.touches_art(coverage.image, uv[i]))
		if coverage.handles.is_empty(): coverage.handles = coverage.active.keys()
	return coverage.handles

func mesh_screen_points(part: Dictionary) -> PackedVector2Array:
	var points := PackedVector2Array()
	if not part.has("mesh"): return points
	var transforms: Dictionary = view.pose_transforms()
	if not view.mesh_points.has(part.id) or not Character.visible_with_parent(view.model, part,
			Character.find_action(view.model, view.action_id), view.frame): return points
	var transform: Transform2D = transforms[part.id]
	for point: Vector2 in view.mesh_points[part.id]:
		var screen_point := transform * point
		if view.mirrored: screen_point.x = -screen_point.x
		if view.pixel_grid_enabled(): screen_point = screen_point.round()
		points.append(origin() + screen_point * zoom)
	return points

func mesh_vertex_at(part: Dictionary, point: Vector2) -> int:
	var points := mesh_screen_points(part)
	var distance := 8.0
	var closest := -1
	if points.is_empty(): return closest
	for index in mesh_handles(part, selected_coverage(part)):
		var gap := points[index].distance_to(point)
		if gap >= distance: continue
		distance = gap
		closest = index
	return closest

func start_mesh_drag(point: Vector2) -> bool:
	if layer_locked(selected): return false
	var part := Character.find_part(view.model, selected)
	var closest := mesh_vertex_at(part, point)
	if closest < 0: return false
	select_vertex(closest)
	if ArtMesh.fixed_vertex(part.mesh, closest) or ArtMesh.glue_weight(part.mesh, str(closest)) > 0.0: return true
	dragged_vertex = closest
	drag_started.emit()
	mesh_overlay.queue_redraw()
	return true

func selected_vertex() -> int:
	return active_vertex if active_vertex_part == selected else -1

func select_vertex(index: int) -> void:
	active_vertex = index
	active_vertex_part = selected
	vertex_selected.emit()
	mesh_overlay.queue_redraw()

func add_vertex_at(point: Vector2) -> bool:
	if layer_locked(selected): return false
	var part := Character.find_part(view.model, selected)
	var coverage := selected_coverage(part)
	if coverage.is_empty(): return false
	var transforms: Dictionary = view.pose_transforms()
	if not view.mesh_points.has(part.id): return false
	var position := (point - origin()) / zoom
	if view.mirrored: position.x = -position.x
	var transform: Transform2D = transforms[part.id]
	var uv := ArtMesh.uv_at(part.mesh, view.mesh_points[part.id], transform.affine_inverse() * position)
	if not ArtMesh.opaque(coverage.image, uv): return false
	vertex_added.emit(selected, uv)
	return true

func begin_preview(position: Vector2, move_glue_target: bool) -> bool:
	var part := Character.find_part(view.model, selected)
	var candidate := hit_test((position - origin()) / zoom)
	if mesh_mode and part.has("mesh"):
		if move_glue_target and not part.mesh.target.is_empty(): candidate = part.mesh.target
		else: candidate = selected
	if candidate.is_empty(): return false
	preview_started.emit()
	preview_origin = position
	preview_dragging = true
	preview_remaining = 1.5
	view.preview_part = candidate
	view.preview_offset = Vector2.ZERO
	return true

func end_preview() -> void:
	preview_dragging = false

func clear_preview() -> void:
	end_preview()
	view.preview_part = ""
	view.preview_offset = Vector2.ZERO

func _process(delta: float) -> void:
	if view == null or view.preview_part.is_empty(): return
	if not preview_dragging:
		view.preview_offset *= exp(-13.0 * delta)
		preview_remaining -= delta
		if preview_remaining <= 0.0:
			view.preview_part = ""
			view.preview_offset = Vector2.ZERO
	view.refresh_motion(delta, Vector2.ZERO)
	queue_redraw()

func drag_mesh_vertex(relative: Vector2) -> void:
	var part := Character.find_part(view.model, selected)
	if not part.has("mesh"): return
	var transforms: Dictionary = view.pose_transforms()
	if not transforms.has(selected): return
	var pose := Character.pose(Character.find_action(view.model, view.action_id), selected, view.frame)
	var texture: Texture2D = view.textures.get(str(pose.get("asset", part.asset)))
	if texture == null: return
	var transform: Transform2D = transforms[selected]
	if view.mirrored: relative.x = -relative.x
	var delta := transform.affine_inverse().basis_xform(relative / zoom)
	var offset := delta / texture.get_size()
	if view.pixel_grid_enabled():
		offset = (delta.round() - last_offset) / texture.get_size()
		last_offset = delta.round()
	vertex_dragged.emit(selected, dragged_vertex, offset)

func _resize_view() -> void:
	if view != null and not view.model.is_empty():
		update_view(view.model, view.textures, view.action_id, int(view.frame))
	else:
		queue_redraw()

func origin() -> Vector2:
	return (size * 0.5 - bounds.get_center() * zoom).round() + pan

func step_zoom(amount: int) -> void:
	if zoom < 1.0 or (zoom == 1.0 and amount < 0):
		zoom = clampf(zoom * (1.25 if amount > 0 else 0.8), 0.01, 1.0)
	else:
		zoom = clampf(zoom + amount, 1.0, 20.0)

func update_view(model: Dictionary, textures: Dictionary, action: String, frame: int, preserve_motion: bool = false) -> void:
	if not is_same(view.model, model):
		view.preview_part = ""
		view.preview_offset = Vector2.ZERO
		preview_dragging = false
		rotation_drag.clear()
		selection_shape.clear()
		active_vertex = -1
		adding_vertex = false
		selected_ids = PackedStringArray([selected]) if not selected.is_empty() else PackedStringArray()
	elif not selected.is_empty() and not selected_ids.has(selected):
		selected_ids = PackedStringArray([selected])
	var previous_origin := origin()
	var transforms := Character.transforms(model, {}, 0)
	var clip := Character.find_action(model, action)
	var first := true
	for p in model.get("parts", []):
		if not transforms.has(p.id): continue
		# Include swapped artwork without changing the camera on every frame.
		var artworks := [p]
		var sweep: bool = tool == "rotate" and p.id == selected
		for key in clip.get("tracks", {}).get(p.id, []):
			if key.has("asset") or key.has("image_pivot"):
				artworks.append({"asset": key.get("asset", p.asset), "pivot": key.get("image_pivot", p.pivot)})
			if key.has("rotation") and (key.get("rotation_spin", false) or clip.get("rotation_interpolation") == "continuous"):
				sweep = true
		var center := Character.rotation_pivot(p)
		var radius := 0.0
		for artwork in artworks:
			var asset: String = artwork.asset
			if not textures.has(asset): continue
			var tex: Texture2D = textures[asset]
			var pivot := Character.vec(artwork.pivot)
			for point in [Vector2.ZERO, Vector2(tex.get_width(), 0), tex.get_size(), Vector2(0, tex.get_height())]:
				var local: Vector2 = point - pivot
				var pos: Vector2 = transforms[p.id] * local
				if sweep: radius = maxf(radius, local.distance_to(center))
				if first:
					bounds = Rect2(pos, Vector2.ZERO)
					first = false
				else: bounds = bounds.expand(pos)
		if radius > 0.0:
			var world_center: Vector2 = transforms[p.id] * center
			var extent := Vector2.ONE * radius
			bounds = bounds.merge(Rect2(world_center - extent, extent * 2.0))
	if dragging or dragged_vertex >= 0 or not glue_stroke_points.is_empty() or not rotation_drag.is_empty():
		pan += previous_origin - origin()
	elif auto_fit:
		var fit := minf((size.x - 64) / maxf(1, bounds.size.x), (size.y - 64) / maxf(1, bounds.size.y))
		zoom = clampf(floorf(fit) if fit >= 1.0 else fit, 0.01, 8.0)
	view.model = model
	view.textures = textures
	view.action_id = action
	view.frame = frame
	if path_editing:
		var spring: Dictionary = Character.find_part(model, selected).get("spring", {})
		if not spring.has("path") or not spring.has("sections"): path_editing = false
	view.neutral_bend_part = selected if path_editing else ""
	if not preserve_motion and view.preview_part.is_empty(): view.secondary.reset()
	view.refresh_effects()
	view.position = origin()
	view.scale = Vector2(zoom, zoom)
	view.queue_redraw()
	ghost.model = model
	ghost.textures = textures
	ghost.action_id = action
	ghost.frame = maxi(0, frame - 1)
	ghost.position = view.position
	ghost.scale = view.scale
	ghost.visible = onion
	ghost.queue_redraw()
	queue_redraw()

func _draw() -> void:
	mesh_overlay.queue_redraw()
	draw_rect(Rect2(Vector2.ZERO, size), ThemeKit.CANVAS)

	# 极淡的方格底：只为提示"这里是画布"，不与像素争夺注意力。
	if checker:
		for y in range(0, int(size.y), 16):
			for x in range(0, int(size.x), 16):
				if (x / 16 + y / 16) % 2 == 0:
					draw_rect(Rect2(x, y, 16, 16), ThemeKit.CANVAS_CHECK)

	var o := origin()

	draw_line(Vector2(0, o.y), Vector2(size.x, o.y), ThemeKit.CANVAS_LINE, 1.0)
	draw_line(Vector2(o.x, 0), Vector2(o.x, size.y), ThemeKit.CANVAS_LINE, 1.0)

	if view == null:
		return

	view.position = o
	ghost.position = o
	var transforms: Dictionary = view.pose_transforms()
	var clip := Character.find_action(view.model, view.action_id)

	for p in view.model.get("parts", []):
		var pose := Character.pose(clip, p.id, view.frame)
		var asset := str(pose.get("asset", p.asset))
		if not transforms.has(p.id) or not Character.visible_with_parent(view.model, p, clip, view.frame):
			continue
		var t: Transform2D = transforms[p.id]
		var pos := section_to_screen(t, Vector2.ZERO)

		if bones:
			if transforms.has(p.parent):
				var parent_pos := section_to_screen(transforms[p.parent], Vector2.ZERO)
				draw_line(parent_pos, pos, Color(ThemeKit.CANVAS_ANCHOR, 0.5), 1.0, true)
			if p.get("kind", "part") == "joint":
				draw_circle(pos, 6, ThemeKit.CANVAS)
				draw_circle(pos, 5, ThemeKit.SIGNAL if p.id == selected else ThemeKit.CANVAS_ANCHOR, false, 1.5, true)
				draw_circle(pos, 1.5, ThemeKit.INK)
			else: draw_circle(pos, 2.5, Color(ThemeKit.CANVAS_ANCHOR, 0.9))

		if selected_ids.has(p.id) and p.get("kind", "part") != "joint" and view.textures.has(asset) and not sections_mode:
			var tex: Texture2D = view.textures[asset]
			var corners := PackedVector2Array()
			for point in [Vector2.ZERO, Vector2(tex.get_width(), 0), tex.get_size(), Vector2(0, tex.get_height()), Vector2.ZERO]:
				corners.append(section_to_screen(t, point - view.image_pivot(p)))

			draw_polyline(corners, Color(ThemeKit.INK, 0.85) if p.id == selected else Color("bba6e5"), 1.0, true)
			for i in range(corners.size() - 1):
				draw_rect(Rect2(corners[i] - Vector2(1.5, 1.5), Vector2(3, 3)), ThemeKit.INK)

			if tool != "rotate":
				draw_line(pos - Vector2(5, 0), pos + Vector2(5, 0), ThemeKit.SIGNAL, 1.0)
				draw_line(pos - Vector2(0, 5), pos + Vector2(0, 5), ThemeKit.SIGNAL, 1.0)
			var spring: Dictionary = p.get("spring", {})
			if bones and spring.get("enabled", false) and spring.get("bend", false) and not p.get("physics_pinned", false):
				var axis := Vector2.RIGHT.rotated(deg_to_rad(float(spring.get("axis_angle", 90))) + t.get_rotation())
				var edge := pos + axis * float(spring.get("pin", 0)) * zoom
				draw_line(pos, edge + axis * 8, ThemeKit.SIGNAL, 1.0, true)
				var cross := axis.orthogonal() * 7
				draw_line(edge - cross, edge + cross, ThemeKit.SIGNAL, 1.0, true)

func layer_locked(id: String) -> bool:
	return bool(Character.find_part(view.model, id).get("locked", false))

func _input(event: InputEvent) -> void:
	if not event is InputEventKey: return
	if event.keycode == KEY_SPACE and not event.pressed: space_down = false
	var focus := get_viewport().gui_get_focus_owner()
	if not is_visible_in_tree() or get_viewport().gui_get_hovered_control() != self or focus is LineEdit or focus is TextEdit:
		return
	if event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_D:
		selection_shape.clear()
		apply_selection(PackedStringArray(), false, false)
		get_viewport().set_input_as_handled()
		return
	if event.ctrl_pressed or event.alt_pressed: return
	if event.keycode == KEY_SPACE:
		space_down = event.pressed
		mouse_default_cursor_shape = CURSOR_DRAG if space_down or pan_button or tool == "hand" else CURSOR_CROSS
		get_viewport().set_input_as_handled()
	elif event.pressed and not event.echo:
		var shortcut: String = {KEY_A: "select", KEY_V: "move", KEY_R: "rotate", KEY_M: "marquee", KEY_L: "lasso", KEY_H: "hand"}.get(event.keycode, "")
		if not shortcut.is_empty():
			set_tool(shortcut)
		elif event.keycode == KEY_ESCAPE and selection_shape.active:
			selection_shape.clear()
			queue_redraw()
		elif event.keycode == KEY_DELETE and mesh_mode and not glue_tool and not sections_mode and selected_vertex() >= 0 and not layer_locked(selected):
			vertex_deleted.emit(selected, selected_vertex())
		elif event.keycode == KEY_F and mesh_mode and not glue_tool and not sections_mode and selected_vertex() >= 0 and not layer_locked(selected):
			vertex_fixed.emit(selected, selected_vertex())
		else: return
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_WINDOW_FOCUS_OUT: return
	space_down = false
	pan_button = 0
	mouse_default_cursor_shape = CURSOR_DRAG if tool == "hand" else CURSOR_CROSS
	selection_shape.clear()
	finish_rotation()
	finish_glue()
	finish_section_drag()
	end_preview()
	if dragged_vertex >= 0:
		dragged_vertex = -1
		vertex_drag_finished.emit()
	elif dragging:
		dragging = false
		drag_finished.emit()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			var anchor: Vector2 = (event.position - origin()) / zoom
			auto_fit = false
			step_zoom(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
			pan += event.position - origin() - anchor * zoom
			zoom_changed.emit()
			view.scale = Vector2(zoom, zoom)
			ghost.scale = view.scale
			queue_redraw()
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed and not dragging and dragged_vertex < 0: pan_button = MOUSE_BUTTON_MIDDLE
			elif not event.pressed and pan_button == MOUSE_BUTTON_MIDDLE: pan_button = 0
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and sections_mode and path_editing:
			start_path_edit(event.position, false, true)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and mesh_mode and not sections_mode:
			if layer_locked(selected): return
			var part := Character.find_part(view.model, selected)
			var index := mesh_vertex_at(part, event.position)
			if index >= 0 and not part.mesh.target.is_empty():
				vertex_glue_toggled.emit(selected, index)
				accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed and pan_button == MOUSE_BUTTON_LEFT:
				pan_button = 0
				accept_event()
			elif event.pressed:
				if tool == "hand" or space_down or Input.is_physical_key_pressed(KEY_SPACE):
					pan_button = MOUSE_BUTTON_LEFT
					accept_event()
					return
				if event.ctrl_pressed and begin_preview(event.position, event.shift_pressed):
					accept_event()
					return
				if tool in ["marquee", "lasso"]:
					selection_shape.start(event.position, tool == "lasso")
					selection_add = event.shift_pressed
					selection_subtract = event.alt_pressed
					queue_redraw()
					accept_event()
					return
				if tool in ["select", "rotate"]:
					if tool != "rotate" or not start_rotation(event.position):
						var target := hit_test((event.position - origin()) / zoom)
						var hits := PackedStringArray([target]) if not target.is_empty() else PackedStringArray()
						apply_selection(hits, event.shift_pressed, event.alt_pressed)
					accept_event()
					return
				if sections_mode and mesh_mode:
					if path_editing:
						start_path_edit(event.position, event.double_click)
						accept_event()
						return
					if start_section_drag(event.position, event.alt_pressed):
						accept_event()
						return
				var edit_vertices := mesh_mode and not sections_mode
				if edit_vertices and not glue_tool and (adding_vertex or event.double_click):
					if add_vertex_at(event.position): adding_vertex = false
					accept_event()
					return
				if mesh_mode and glue_tool:
					start_glue(event.position, glue_erase or event.alt_pressed)
					accept_event()
					return
				var move_layer: bool = event.shift_pressed or event.alt_pressed
				if edit_vertices and not move_layer and start_mesh_drag(event.position):
					drag_origin = event.position
					last_offset = Vector2.ZERO
					accept_event()
					return
				var hit := hit_test((event.position - origin()) / zoom)
				if mesh_mode and move_layer and mesh_vertex_at(Character.find_part(view.model, selected), event.position) >= 0:
					hit = selected
				if not hit.is_empty():
					if not selected_ids.has(hit) or event.alt_pressed: part_selected.emit(hit)
					if layer_locked(hit): return
					dragging = true
					drag_origin = event.position
					last_offset = Vector2.ZERO
					drag_axis = -1
					duplicate_drag = event.alt_pressed
					drag_started.emit()
			elif preview_dragging:
				end_preview()
				accept_event()
			elif selection_shape.active:
				finish_selection(event.position)
				accept_event()
			elif not rotation_drag.is_empty():
				finish_rotation()
				accept_event()
			elif not section_drag.is_empty():
				finish_section_drag()
				accept_event()
			elif not glue_stroke_points.is_empty():
				finish_glue()
				accept_event()
			elif dragged_vertex >= 0:
				dragged_vertex = -1
				vertex_drag_finished.emit()
				mesh_overlay.queue_redraw()
			elif dragging:
				dragging = false
				drag_finished.emit()
	if event is InputEventMouseMotion:
		if glue_tool:
			glue_cursor = event.position
			show_glue_cursor = true
			mesh_overlay.queue_redraw()
		if pan_button:
			pan += event.relative
			queue_redraw()
			accept_event()
		elif selection_shape.active:
			selection_shape.extend(event.position)
			queue_redraw()
		elif not rotation_drag.is_empty():
			update_rotation(event.position, event.shift_pressed)
		elif preview_dragging:
			var offset: Vector2 = (event.position - preview_origin) / zoom
			if view.mirrored: offset.x = -offset.x
			view.preview_offset = offset.round() if view.pixel_grid_enabled() else offset
			queue_redraw()
		elif not section_drag.is_empty():
			if section_drag.field == "path": move_path_point(event.position)
			else: move_section_handle(event.position)
		elif not glue_stroke_points.is_empty():
			brush_glue(event.position, glue_erase or event.alt_pressed)
		elif dragged_vertex >= 0:
			drag_mesh_vertex(event.position - drag_origin if view.pixel_grid_enabled() else event.relative)
		elif dragging:
			var offset: Vector2 = ((event.position - drag_origin) / zoom).round()
			if view.mirrored: offset.x = -offset.x
			if event.shift_pressed:
				if drag_axis < 0 and offset != Vector2.ZERO:
					drag_axis = 0 if absf(offset.x) >= absf(offset.y) else 1
				if drag_axis >= 0: offset[1 - drag_axis] = 0
			else: drag_axis = -1
			if offset != last_offset:
				if duplicate_drag:
					duplicate_drag = false
					duplicate_drag_started.emit(selected)
				part_dragged.emit(selected, offset - last_offset)
				last_offset = offset

func hit_test(pos: Vector2) -> String:
	if view.pixel_grid_enabled(): pos = pos.floor() + Vector2(0.5, 0.5)
	if view.mirrored: pos.x = -pos.x
	var transforms: Dictionary = view.pose_transforms()
	var clip := Character.find_action(view.model, view.action_id)
	var parts := Character.draw_order(view.model)
	if bones:
		var nearest := ""
		var distance := 8.0 / zoom
		for p in parts:
			if p.get("kind", "part") != "joint" or not transforms.has(p.id) or not Character.visible_with_parent(view.model, p, clip, view.frame): continue
			var delta: float = pos.distance_to(transforms[p.id].origin)
			if delta <= distance:
				nearest = p.id
				distance = delta
		if not nearest.is_empty(): return nearest
	parts.reverse()
	for p in parts:
		var pose := Character.pose(clip, p.id, view.frame)
		var asset := str(pose.get("asset", p.asset))
		if not transforms.has(p.id) or not view.textures.has(asset) or not Character.visible_with_parent(view.model, p, clip, view.frame):
			continue
		var pivot: Vector2 = view.image_pivot(p)
		var local: Vector2 = transforms[p.id].affine_inverse() * pos + pivot
		var img: Image = view.textures[asset].get_image()
		if view.mesh_points.has(p.id):
			var uv := ArtMesh.uv_at(p.mesh, view.mesh_points[p.id], local - pivot)
			if ArtMesh.opaque(img, uv): return p.id
			continue
		if Rect2(Vector2.ZERO, img.get_size()).has_point(local) and img.get_pixelv(Vector2i(local)).a > 0.1:
			return p.id
	return ""
