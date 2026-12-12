extends RefCounted

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const PhysicsPath = preload("res://editor/physics_path.gd")
const PhysicsSimulation = preload("res://editor/physics_simulation.gd")
const Bending = preload("res://core/accessory_glue.gd")

var app: Control

func _init(editor: Control) -> void:
	app = editor

func drag_vertex(id: String, index: int, offset: Vector2) -> void:
	var part := Character.find_part(app.doc.model, id)
	if not part.has("mesh"): return
	var clip := Character.find_action(app.doc.model, app.action_id)
	var pose := Character.pose(clip, id, app.frame)
	var pixel_size := Vector2.ZERO
	if app.stage.view.pixel_grid_enabled():
		var image: Image = app.doc.images.get(pose.get("asset", part.asset))
		if image != null: pixel_size = image.get_size()
	if app.key_edit and not clip.is_empty():
		var mesh: Dictionary = part.mesh.duplicate()
		mesh.offsets = part.mesh.offsets.duplicate()
		var animated: Dictionary = pose.get("mesh_offsets", {})
		for vertex in animated:
			var combined := Character.vec(mesh.offsets.get(vertex, [0, 0])) + Character.vec(animated[vertex])
			mesh.offsets[vertex] = [combined.x, combined.y]
		if not ArtMesh.move_vertex(mesh, index, offset, pixel_size): return
		var key := str(index)
		var delta := Character.vec(mesh.offsets[key]) - Character.vec(part.mesh.offsets.get(key, [0, 0]))
		if delta.is_zero_approx(): animated.erase(key)
		else: animated[key] = [delta.x, delta.y]
		pose.mesh_offsets = animated
		Character.set_key(clip, id, app.frame, pose)
	else:
		if not ArtMesh.move_vertex(part.mesh, index, offset, pixel_size): return
	app.update_canvas()

func create_mesh(part: Dictionary, density: int) -> void:
	var image: Image = app.doc.images.get(part.asset)
	if image == null or image.get_used_rect().size == Vector2i.ZERO:
		app.notify("先绘制或导入像素，再生成网格。", true)
		return
	app.edit("生成三角网格", func() -> void: part.mesh = ArtMesh.for_image(image, density))
	app.stage.set_tool("move")
	app.stage.mesh_mode = true
	app.stage.select_vertex(-1)
	app.stage.queue_redraw()
	app.rebuild_inspector.call_deferred()

func change_density(part: Dictionary, density: int) -> void:
	if part.get("locked", false) or not part.has("mesh"): return
	var image: Image = app.doc.images.get(part.asset)
	if image == null: return
	var mesh: Dictionary = part.mesh
	var next := ArtMesh.for_image(image, density)
	var old := ArtMesh.grid(mesh)
	next.target = mesh.target
	next.strength = mesh.strength
	# 保留约束点原始 UV，避免降密度时合并相邻的固定点。
	for field in ["pins", "fixed", "weights"]:
		if not mesh.has(field): continue
		next[field] = {}
		for key in mesh[field]:
			var uv: Vector2 = old.uv[int(key)]
			var index: int = ArtMesh.grid(next).uv.find(uv)
			if index < 0: index = ArtMesh.add_vertex(next, uv)
			if index < 0:
				app.notify("这个密度无法保留全部约束点，请换一个密度。", true)
				return
			next[field][str(index)] = mesh[field][key]
	var frames := mesh_key_offsets(part.id)
	var sources: Array[Dictionary] = [mesh.offsets]
	sources.append_array(frames)
	var targets: Array[Dictionary] = []
	for source in sources: targets.append({})
	var points: PackedVector2Array = ArtMesh.grid(next).uv
	for index in points.size():
		var mapped := false
		for i in range(0, old.triangles.size(), 3):
			var a: int = old.triangles[i]
			var b: int = old.triangles[i + 1]
			var c: int = old.triangles[i + 2]
			var w := ArtMesh.barycentric(points[index], old.uv[a], old.uv[b], old.uv[c])
			if minf(w.x, minf(w.y, w.z)) < -ArtMesh.EPSILON: continue
			for j in sources.size():
				if sources[j].is_empty(): continue
				var delta := Vector2.ZERO
				for k in 3: delta += Character.vec(sources[j].get(str(old.triangles[i + k]), [0, 0])) * w[k]
				var limit := 1.0 if j == 0 else 2.0
				delta = delta.clamp(Vector2.ONE * -limit, Vector2.ONE * limit)
				if not delta.is_zero_approx(): targets[j][str(index)] = [delta.x, delta.y]
			mapped = true
			break
		if not mapped:
			app.notify("旧网格未覆盖整张图，已保留原网格。", true)
			return
	next.offsets = targets[0]
	if not ArtMesh.valid(next):
		app.notify("无法保留原网格的约束，请尝试其他密度。", true)
		return
	app.edit("调整网格密度", func() -> void:
		part.mesh = next
		for i in frames.size(): frames[i].assign(targets[i + 1]))
	app.stage.select_vertex(-1)
	app.stage.mesh_mode = true
	app.stage.queue_redraw()
	app.rebuild_inspector.call_deferred()
	app.notify("网格已更新为 %d 个顶点 · 请检查形变和贴合" % points.size())

func show_physics_sections(part: Dictionary) -> void:
	var image: Image = app.doc.images.get(part.asset)
	if image == null or not image.get_used_rect().has_area():
		app.notify("请先为部件添加贴图", true)
		return
	var spring: Dictionary = part.get("spring", {})
	if (not part.has("mesh") or not spring.has("sections") or part.get("physics_pinned", false)
			or not spring.get("enabled", false) or not spring.get("bend", false)):
		app.edit("启用物理分段", prepare_physics_sections.bind(part, image))
	app.stage.set_tool("move")
	app.stage.mesh_mode = true
	app.stage.glue_tool = false
	app.stage.adding_vertex = false
	app.stage.sections_mode = true
	app.stage.queue_redraw()
	app.inspector_panel.show_page("网格")

func prepare_physics_sections(part: Dictionary, image: Image) -> void:
	var spring: Dictionary = part.get("spring", {})
	if not part.has("mesh"): part.mesh = ArtMesh.for_image(image, 10)
	if spring.is_empty():
		spring = Bending.spring_preset("ear" if part.get("role", "") in ["ear_l", "ear_r"] else "tail")
		var size := image.get_used_rect().size
		if size.y > size.x: spring.axis_angle = -90 if float(part.pivot[1]) > image.get_height() * 0.5 else 90
	spring.enabled = true
	spring.bend = true
	spring.segments = clampi(int(spring.get("segments", 4)), 2, 8)
	if not spring.has("sections") and not spring.has("path"):
		var path := trace_physics_path(part, image, spring)
		if Character.valid_physics_path(path): spring.path = path
	spring.sections = Bending.sections_for(spring, int(spring.segments))
	part.spring = spring
	part.physics_pinned = false

func show_physics_simulation(part: Dictionary) -> void:
	var image: Image = app.doc.images.get(part.asset)
	if image == null or not image.get_used_rect().has_area():
		app.notify("请先为部件添加贴图", true)
		return
	app.flush_field()
	app.playing = false
	app.stage.clear_preview()
	app.update_canvas()
	var model: Dictionary = app.doc.model.duplicate(true)
	var draft := Character.find_part(model, part.id)
	prepare_physics_sections(draft, image)
	draft.visible = true
	draft.inherit_visibility = false
	var clip := Character.find_action(model, app.action_id)
	for key in clip.get("tracks", {}).get(part.id, []): key.erase("visible")
	var dialog := PhysicsSimulation.new()
	dialog.theme = app.theme
	dialog.setup(model, app.doc.textures, draft, app.action_id, app.frame)
	dialog.applied.connect(func(updated: Dictionary) -> void:
		app.edit("调整物理模拟", func() -> void:
			part.spring = updated.spring
			if not part.has("mesh"): part.mesh = updated.mesh
			if part.get("physics_pinned", false): part.physics_pinned = false)
		app.rebuild_inspector.call_deferred())
	app.add_child(dialog)
	dialog.popup_centered(Vector2i(880, 500))

func trace_physics_path(part: Dictionary, image: Image, spring: Dictionary) -> Array:
	var axis := Vector2.RIGHT.rotated(deg_to_rad(float(spring.get("axis_angle", 90.0))))
	var attachment := Character.vec(part.pivot) + axis * float(spring.get("pin", 0.0))
	return PhysicsPath.trace(image, attachment)

func auto_physics_path(part: Dictionary) -> void:
	var image: Image = app.doc.images.get(part.asset)
	if image == null: return
	var path := trace_physics_path(part, image, part.spring)
	if not Character.valid_physics_path(path):
		app.notify("无法从这张贴图提取连续轨迹，请检查根部附近的像素是否连通", true)
		return
	app.edit("自动生成物理轨迹", func() -> void: part.spring.path = path)
	app.rebuild_inspector.call_deferred()

func toggle_physics_path_editor(part: Dictionary) -> void:
	if not part.spring.has("path"):
		var image: Image = app.doc.images.get(part.asset)
		if image == null: return
		var rect := Rect2(image.get_used_rect())
		if rect.size == Vector2.ONE: rect = Rect2(Vector2.ZERO, image.get_size())
		var pivot := Character.vec(part.pivot)
		var inset := Vector2(0.5, 0.5)
		var root := pivot.clamp(rect.position + inset, rect.end - inset)
		var tip := root
		for corner in Bending.corners(rect.grow(-0.5)):
			if root.distance_squared_to(corner) > root.distance_squared_to(tip): tip = corner
		root /= Vector2(image.get_size())
		tip /= Vector2(image.get_size())
		var path := [[root.x, root.y], [tip.x, tip.y]]
		if not Character.valid_physics_path(path):
			app.notify("贴图尺寸太小，无法建立物理轨迹", true)
			return
		app.edit("新建物理轨迹", func() -> void: part.spring.path = path)
	app.stage.path_editing = not app.stage.path_editing
	app.rebuild_inspector.call_deferred()

func edit_physics_path(id: String, path: Array) -> void:
	var part := Character.find_part(app.doc.model, id)
	if part.is_empty() or not part.get("spring", {}).has("sections"): return
	part.spring.path = path
	app.stage.queue_redraw()
	app.stage.view.queue_redraw()

func set_section_count(part: Dictionary, count: int) -> void:
	app.edit("修改物理分段数量", func() -> void:
		part.spring.segments = count
		if part.spring.has("sections"):
			var original: Array = part.spring.sections
			var resized := Bending.sections_for(part.spring, count) if count > 1 else []
			for clip in app.doc.model.actions:
				for key in clip.tracks.get(part.id, []):
					if not key.has("bend_turns"): continue
					var posed := Bending.posed_sections(original, key.bend_turns)
					var sampled := Bending.sections_for({"sections": posed}, count)
					key.erase("bend_turns")
					var turns := {}
					for i in resized.size():
						var difference := float(sampled[i].turn) - float(resized[i].turn)
						if not is_zero_approx(difference): turns[str(i)] = difference
					if not turns.is_empty(): key.bend_turns = turns
			if count > 1: part.spring.sections = resized
			else: part.spring.erase("sections"))
	app.rebuild_inspector.call_deferred()

func set_section_turn(part: Dictionary, index: int, value: float) -> void:
	var clip := Character.find_action(app.doc.model, app.action_id)
	if app.key_edit and not clip.is_empty():
		var pose := Character.pose(clip, part.id, app.frame)
		var turns: Dictionary = pose.get("bend_turns", {})
		var offset := value - float(part.spring.sections[index].turn)
		if is_zero_approx(offset): turns.erase(str(index))
		else: turns[str(index)] = offset
		pose.bend_turns = turns
		Character.set_key(clip, part.id, app.frame, pose)
	else:
		part.spring.sections[index].turn = value

func edit_section_handle(id: String, index: int, field: String, value: float) -> void:
	var part := Character.find_part(app.doc.model, id)
	if part.is_empty(): return
	match field:
		"pin", "axis_angle": part.spring[field] = value
		"end": part.spring.sections[index].end = value
		"turn": set_section_turn(part, index, value)
	app.stage.view.queue_redraw()
	app.stage.queue_redraw()

func glue_section_root(part: Dictionary) -> void:
	var target := Character.find_part(app.doc.model, str(part.get("parent", "")))
	var source_image: Image = app.doc.images.get(part.asset)
	var target_image: Image = app.doc.images.get(target.get("asset", ""))
	if target.is_empty() or target_image == null or source_image == null or not part.has("mesh"): return
	var parts := {}
	for member in app.doc.model.parts: parts[member.id] = member
	if ArtMesh.target_cycle(parts, part.id, target.id):
		app.notify("这个目标会形成胶水循环", true)
		return
	var pins := ArtMesh.root_overlap(part, target, source_image, target_image, Character.transforms(app.doc.model, {}, 0))
	if pins.is_empty():
		app.notify("根部与父图层没有可黏合的重叠点", true)
		return
	app.edit("胶合物理根部", func() -> void:
		part.mesh.target = target.id
		part.mesh.pins = pins
		part.mesh.erase("weights")
		part.mesh.strength = 1.0
		for key in pins:
			if part.mesh.has("fixed"): part.mesh.fixed.erase(key))
	app.rebuild_inspector.call_deferred()

func set_mesh_target(part: Dictionary, target_id: String) -> void:
	if target_id.is_empty():
		app.edit("解除图层胶水", func() -> void:
			part.mesh.target = ""
			part.mesh.pins = {}
			part.mesh.erase("weights"))
	else:
		var target := Character.find_part(app.doc.model, target_id)
		var parts := {}
		for candidate in app.doc.model.parts: parts[candidate.id] = candidate
		if target.is_empty() or ArtMesh.target_cycle(parts, part.id, target_id):
			app.notify("这个目标会形成胶水循环", true)
			app.rebuild_inspector.call_deferred()
			return
		var pins := mesh_overlap(part, target)
		if pins.is_empty():
			app.notify("绑定姿势下没有覆盖两张图片的网格点。可调整图层位置或提高网格密度。", true)
			app.rebuild_inspector.call_deferred()
			return
		app.edit("绑定重叠网格顶点", func() -> void:
			var same_target: bool = part.mesh.target == target_id
			var weights := {}
			for key in pins: weights[key] = ArtMesh.glue_weight(part.mesh, key) if same_target else 0.0
			part.mesh.target = target_id
			part.mesh.pins = pins
			part.mesh.weights = weights)
	app.rebuild_inspector.call_deferred()

func mesh_overlap(part: Dictionary, target: Dictionary) -> Dictionary:
	if target.is_empty(): return {}
	var source_image: Image = app.doc.images.get(part.asset)
	var target_image: Image = app.doc.images.get(target.asset)
	if source_image == null or target_image == null: return {}
	return ArtMesh.overlap(part, target, source_image, target_image, Character.transforms(app.doc.model, {}, 0))

func toggle_vertex_glue(id: String, index: int) -> void:
	var part := Character.find_part(app.doc.model, id)
	var key := str(index)
	if part.mesh.pins.has(key):
		app.edit("解除顶点黏合", func() -> void:
			part.mesh.pins.erase(key)
			if part.mesh.has("weights"): part.mesh.weights.erase(key))
		return
	var target := Character.find_part(app.doc.model, part.mesh.target)
	var overlap := mesh_overlap(part, target)
	if overlap.has(key):
		app.edit("黏合重叠顶点", func() -> void: part.mesh.pins[key] = overlap[key])

func paint_glue(id: String, points: PackedVector2Array, center: Vector2, radius: float, amount: float) -> void:
	var part := Character.find_part(app.doc.model, id)
	if not part.has("mesh"): return
	if ArtMesh.paint_glue(part.mesh, points, center, radius, amount):
		app.stage.view.queue_redraw()
		app.stage.mesh_overlay.queue_redraw()

func add_mesh_vertex(id: String, uv: Vector2) -> void:
	var part := Character.find_part(app.doc.model, id)
	if not part.has("mesh"): return
	var revised: Dictionary = part.mesh.duplicate(true)
	app.begin_change()
	var index := ArtMesh.add_vertex(revised, uv, mesh_key_offsets(id))
	if index < 0:
		app.before = {}
		app.notify("此处无法加点，请在三角形内选择离现有顶点稍远的位置")
		return
	part.mesh = revised
	if not revised.target.is_empty():
		var pins := mesh_overlap(part, Character.find_part(app.doc.model, revised.target))
		var key := str(index)
		if pins.has(key):
			revised.pins[key] = pins[key]
			if not revised.has("weights"): revised.weights = {}
			revised.weights[key] = 0.0
	app.commit_change("添加网格顶点")
	app.stage.select_vertex(index)
	app.notify("已添加网格顶点")

func delete_mesh_vertex(id: String, index: int) -> void:
	var part := Character.find_part(app.doc.model, id)
	if not part.has("mesh"): return
	var revised: Dictionary = part.mesh.duplicate(true)
	app.begin_change()
	if not ArtMesh.remove_vertex(revised, index, mesh_key_offsets(id)):
		app.before = {}
		app.notify("此顶点需要保留以维持贴图边界或有效三角形")
		return
	part.mesh = revised
	app.commit_change("删除网格顶点")
	app.stage.select_vertex(-1)

func mesh_key_offsets(id: String) -> Array[Dictionary]:
	var values: Array[Dictionary] = []
	for clip in app.doc.model.actions:
		for key in clip.tracks.get(id, []):
			if key.has("mesh_offsets"): values.append(key.mesh_offsets)
	return values

func reset_mesh(part: Dictionary) -> void:
	var clip := Character.find_action(app.doc.model, app.action_id)
	app.edit("重置网格顶点", func() -> void:
		if app.key_edit and not clip.is_empty():
			var pose := Character.pose(clip, part.id, app.frame)
			if pose.get("mesh_offsets", {}).is_empty(): return
			pose.mesh_offsets = {}
			Character.set_key(clip, part.id, app.frame, pose)
		else:
			part.mesh.offsets.clear())

func remove_mesh(part: Dictionary) -> void:
	app.edit("移除网格", func() -> void:
		part.erase("mesh")
		for clip in app.doc.model.actions:
			for key in clip.tracks.get(part.id, []): key.erase("mesh_offsets"))

func toggle_mesh_fixed(id: String, index: int) -> void:
	var part := Character.find_part(app.doc.model, id)
	if not part.has("mesh") or index < 0 or index >= ArtMesh.grid(part.mesh).uv.size(): return
	app.edit("切换网格顶点固定", func() -> void:
		var fixed: Dictionary = part.mesh.get("fixed", {})
		var key := str(index)
		if fixed.has(key): fixed.erase(key)
		else: fixed[key] = true
		part.mesh.fixed = fixed)
	app.rebuild_inspector.call_deferred()
