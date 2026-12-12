extends SceneTree

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const Glue = preload("res://core/accessory_glue.gd")
const PhysicsSimulation = preload("res://editor/physics_simulation.gd")
const ActionPlayer = preload("res://core/action_player.gd")
const Router = preload("res://core/input_router.gd")
const Store = preload("res://services/project_store.gd")
const Exporter = preload("res://exporters/package_exporter.gd")

var app: Control
var passed := 0
var failures: Array[String] = []
var output := ""

func _initialize() -> void:
	run.call_deferred()

func expect(condition: bool, message: String) -> void:
	if condition:
		passed += 1
		print("PASS ", message)
	else:
		failures.append(message)
		push_error(message)

func mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	root.push_input(event)

func click(point: Vector2) -> void:
	mouse(point, true)
	mouse(point, false)
	await process_frame
	await process_frame

func drag(start: Vector2, finish: Vector2) -> void:
	mouse(start, true)
	var motion := InputEventMouseMotion.new()
	motion.position = finish
	motion.global_position = finish
	motion.relative = finish - start
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion)
	mouse(finish, false)
	await process_frame
	await process_frame

func screenshot(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join(name + ".png"))

func check_mesh_animation() -> void:
	app.new_character("empty")
	app.add_part()
	var id: String = app.selected
	var part := Character.find_part(app.doc.model, id)
	app.doc.images[part.asset].fill(Color("498dc4"))
	app.doc.refresh_textures()
	part.mesh = ArtMesh.create(2, 2)
	var clip := Character.find_action(app.doc.model, "idle")
	clip.interpolation = "linear"
	app.seek(0)
	app.insert_key()
	app.seek(4)
	app.key_edit = true
	app.stage.set_tool("move")
	app.stage.mesh_mode = true
	app.update_canvas()
	await process_frame
	var vertex: Vector2 = app.stage.global_position + app.stage.mesh_screen_points(part)[4]
	await drag(vertex, vertex + Vector2(app.stage.zoom * 2, 0))
	var final_pose := Character.pose(clip, id, 4)
	expect(final_pose.has("mesh_offsets") and part.mesh.offsets.is_empty(), "vertex drag records a key without modifying the base mesh")
	var final_offset := Character.vec(final_pose.get("mesh_offsets", {}).get("4", [0, 0]))
	expect(final_offset.is_equal_approx(Vector2(0.125, 0)), "mesh key stores normalized vertex movement")
	var view: Node2D = app.stage.view
	view.frame = 2
	view.pose_transforms()
	var neutral := ArtMesh.vertices(part, Vector2(16, 16))
	expect(view.mesh_points[id][4].is_equal_approx(neutral[4] + Vector2(1, 0)), "shared runtime interpolates mesh vertices between keys")
	clip.interpolation = "step"
	view.pose_transforms()
	expect(view.mesh_points[id][4].is_equal_approx(neutral[4]), "step interpolation holds the earlier mesh shape")
	clip.interpolation = "smooth"
	view.frame = 1
	view.pose_transforms()
	expect(view.mesh_points[id][4].is_equal_approx(neutral[4] + Vector2(0.3125, 0)), "smooth interpolation eases mesh motion")
	app.update_canvas()
	app.undo()
	clip = Character.find_action(app.doc.model, "idle")
	expect(not Character.pose(clip, id, 4).has("mesh_offsets"), "one undo removes the mesh key")
	app.redo()
	clip = Character.find_action(app.doc.model, "idle")
	part = Character.find_part(app.doc.model, id)
	expect(Character.pose(clip, id, 4).get("mesh_offsets", {}).has("4"), "redo restores the animated shape")
	app.mesh_editing.add_mesh_vertex(id, Vector2(0.33, 0.28))
	expect(Character.pose(clip, id, 4).get("mesh_offsets", {}).has("9"), "inserting a vertex inherits the existing animated shape")
	app.mesh_editing.delete_mesh_vertex(id, 1)
	var remapped: Dictionary = Character.pose(clip, id, 4).get("mesh_offsets", {})
	expect(remapped.has("3") and remapped.has("8") and Character.validate(app.doc.model).is_empty(), "deleting a vertex remaps animation indices")
	app.move_key(id, 4, 5)
	expect(Character.pose(clip, id, 5).get("mesh_offsets", {}) == remapped, "timeline moves shape data with its key")
	var directory := output.path_join("mesh-editable")
	var reopened := Store.new()
	expect(app.doc.save_to(directory).is_empty() and reopened.open_file(directory.path_join("character.rigpop.json")).is_empty(),
		"animated mesh project saves and reopens")
	var restored: Dictionary = Character.pose(Character.find_action(reopened.model, "idle"), id, 5).get("mesh_offsets", {})
	var shape_matches := restored.size() == remapped.size()
	for vertex_id in remapped:
		shape_matches = shape_matches and restored.has(vertex_id) and Character.vec(restored[vertex_id]).is_equal_approx(Character.vec(remapped[vertex_id]))
	expect(shape_matches, "mesh keys round-trip through project files")
	app.mesh_editing.reset_mesh(part)
	expect(Character.pose(clip, id, 5).get("mesh_offsets", {}).is_empty(), "reset writes a neutral shape at the current key")
	app.undo()
	part = Character.find_part(app.doc.model, id)
	app.mesh_editing.remove_mesh(part)
	clip = Character.find_action(app.doc.model, "idle")
	expect(not Character.pose(clip, id, 5).has("mesh_offsets") and Character.validate(app.doc.model).is_empty(),
		"removing a mesh clears its shape data and leaves a valid ordinary key")

func check_curved_sections() -> void:
	app.new_character("empty")
	app.add_part()
	var id: String = app.selected
	var part := Character.find_part(app.doc.model, id)
	part.pivot = [5, 36]
	part.spring = Glue.spring_preset("tail")
	part.spring.pin = 0.0
	var art := Image.create_empty(64, 48, false, Image.FORMAT_RGBA8)
	var outline := PackedVector2Array([Vector2(4, 36), Vector2(27, 36), Vector2(42, 25), Vector2(42, 11), Vector2(34, 5)])
	for i in range(1, outline.size()):
		var steps := ceili(outline[i - 1].distance_to(outline[i]))
		for j in range(steps + 1):
			var center := Vector2i(outline[i - 1].lerp(outline[i], float(j) / steps).round())
			art.fill_rect(Rect2i(center - Vector2i(2, 2), Vector2i(5, 5)), Color("e29462"))
	app.doc.images[part.asset] = art
	app.doc.refresh_textures()
	app.mesh_editing.show_physics_sections(part)
	await process_frame
	var path: Array = part.spring.get("path", [])
	expect(Character.valid_physics_path(path) and path.size() > 2, "alpha tracing follows the turns of a curved tail")
	if path.size() < 3: return
	var neutral := Glue.path_profile(path, art.get_size(), Character.vec(part.pivot), part.spring.sections)
	var follows_art := true
	for i in 17:
		var local := Glue.section_center(float(neutral.length) * i / 16, neutral)
		follows_art = follows_art and art.get_pixelv(Vector2i((local + Character.vec(part.pivot)).floor())).a > 0.0
	expect(follows_art, "automatic centerline stays inside the painted silhouette")
	var source := ArtMesh.vertices(part, art.get_size())
	var still := ArtMesh.vertices(part, art.get_size(), neutral)
	var movement := Glue.path_profile(path, art.get_size(), Character.vec(part.pivot), part.spring.sections, PackedFloat32Array([0, 8, -10, 20]))
	var moving := ArtMesh.vertices(part, art.get_size(), movement)
	var stable := true
	for i in source.size(): stable = stable and source[i].is_equal_approx(still[i])
	expect(stable and moving != still, "curved physics preserves rest art and bends with dynamic angles")
	expect(Glue.section_center(0.0, neutral).is_equal_approx(Glue.section_center(0.0, movement)), "path root anchors the bend")
	var stage: Control = app.stage
	var layout: Dictionary = stage.section_layout(part)
	var previous_end: float = part.spring.sections[0].end
	var center: Vector2 = stage.global_position + stage.section_handles(layout)[1].circle
	var target: Vector2 = stage.global_position + stage.section_to_screen(layout.transform, Glue.section_center(neutral.length * 0.31, neutral))
	await drag(center, target)
	expect(is_equal_approx(float(part.spring.sections[0].end), 0.31) and previous_end < part.spring.sections[0].end,
		"dragging a division changes its distance along the trajectory")
	await screenshot("curved_sections")
	app.mesh_editing.toggle_physics_path_editor(part)
	await process_frame
	layout = stage.section_layout(part)
	var points: PackedVector2Array = stage.path_screen_points(layout)
	var original_path: Array = path.duplicate(true)
	await drag(stage.global_position + points[1], stage.global_position + points[1] + Vector2(0, -stage.zoom))
	expect(part.spring.path != original_path, "canvas control points edit the saved trajectory")
	var saved_path: Array = part.spring.path.duplicate(true)
	app.undo()
	part = Character.find_part(app.doc.model, id)
	expect(part.spring.path == original_path, "path edits undo as a single gesture")
	app.redo()
	part = Character.find_part(app.doc.model, id)
	expect(part.spring.path == saved_path, "redo restores the edited trajectory")
	await screenshot("curved_path_edit")
	layout = stage.section_layout(part)
	points = stage.path_screen_points(layout)
	var longest := 1
	for i in range(2, points.size()):
		if points[i].distance_squared_to(points[i - 1]) > points[longest].distance_squared_to(points[longest - 1]): longest = i
	var split := points[longest - 1].lerp(points[longest], 0.5)
	stage.start_path_edit(split, true)
	expect(part.spring.path.size() == saved_path.size() + 1, "double click inserts a control point on the path")
	stage.start_path_edit(split, false, true)
	expect(part.spring.path == saved_path, "right click removes the inserted control point")
	var project := output.path_join("curved-editable")
	var reopened := Store.new()
	expect(app.doc.save_to(project).is_empty() and reopened.open_file(project.path_join("character.rigpop.json")).is_empty()
		and Character.valid_physics_path(Character.find_part(reopened.model, id).spring.path), "curved paths round-trip through project files")
	await check_tail_playback(part)
	app.add_part()
	expect(not stage.path_editing, "switching to an unrelated layer leaves path editing")

func check_physics_simulator() -> void:
	app.new_character("oc")
	app.select_part("tail")
	var tail := Character.find_part(app.doc.model, "tail")
	app.inspector_panel.show_page("部件")
	await process_frame
	var regular: SpinBox = app.inspector.find_children("*", "SpinBox", true, false)[0]
	var initial := regular.value
	var change_count: int = app.history.undo_stack.size()
	var point := regular.get_line_edit().get_global_rect().get_center()
	mouse(point, true)
	var motion := InputEventMouseMotion.new()
	motion.position = point + Vector2(0, -15)
	motion.global_position = motion.position
	motion.relative = Vector2(0, -15)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion)
	expect(is_equal_approx(regular.value, initial + 5.0) and app.history.undo_stack.size() == change_count,
		"dragging a normal number changes the displayed value without adding intermediate undo entries")
	mouse(motion.position, false)
	expect(is_equal_approx(float(tail.position[0]), initial + 5.0) and app.history.undo_stack.size() == change_count + 1,
		"releasing the number writes one undoable document edit")
	await drag(point, point + Vector2(0, 12))
	expect(is_equal_approx(regular.value, initial + 1.0), "dragging down decreases the numeric value")
	await click(point)
	regular.get_line_edit().text = str(initial)
	regular.apply()
	expect(is_equal_approx(float(tail.position[0]), initial), "numeric fields still accept direct text entry")

	var original: Dictionary = tail.spring.duplicate(true)
	root.size = Vector2i(960, 640)
	app.mesh_editing.show_physics_simulation(tail)
	await process_frame
	await process_frame
	var dialog: PhysicsSimulation
	for child in app.get_children():
		if child is PhysicsSimulation: dialog = child
	expect(dialog != null and dialog.visible, "selected accessory opens a dedicated physics simulator")
	if dialog == null: return
	expect(root.get_visible_rect().encloses(Rect2(Vector2(dialog.position), Vector2(dialog.size))),
		"physics panel fits the minimum editor window")
	dialog.set_process(false)
	dialog.reset_simulation()
	for _tick in 60: dialog.simulate(1.0 / 120.0)
	dialog.view.pose_transforms()
	var last: int = dialog.draft.spring.sections.size() - 1
	expect(absf(dialog.offsets[0]) > 0.5 and dialog.view.bends.has("tail"), "pendulum and character share live spring simulation")
	var fields: Array[Node] = dialog.find_children("*", "SpinBox", true, false)
	var response: SpinBox = fields[2 + last * 2]
	var response_point := response.get_line_edit().get_global_rect().get_center()
	var press := InputEventMouseButton.new()
	press.position = response_point
	press.global_position = response_point
	press.pressed = true
	press.button_index = MOUSE_BUTTON_LEFT
	dialog.push_input(press, true)
	motion.position = response_point + Vector2(0, 120)
	motion.global_position = motion.position
	motion.relative = Vector2(0, 120)
	dialog.push_input(motion, true)
	expect(is_equal_approx(response.value, 60.0) and is_equal_approx(dialog.draft.spring.sections[last].motion_weight, 0.6),
		"dragging a segment response updates the simulation before release")
	press.position = motion.position
	press.global_position = motion.position
	press.pressed = false
	dialog.push_input(press, true)
	response.value = 0.0
	dialog.simulate(1.0 / 120.0)
	expect(is_equal_approx(dialog.offsets[last], dialog.offsets[last - 1]) and tail.spring == original,
		"zero response removes the selected segment's extra bend on the preview draft")
	await screenshot("physics_simulator")
	dialog.canceled.emit()
	await process_frame
	expect(tail.spring == original, "cancel discards simulator changes")
	app.mesh_editing.show_physics_simulation(tail)
	await process_frame
	for child in app.get_children():
		if child is PhysicsSimulation: dialog = child
	dialog.set_parameter(dialog.draft.spring.sections[last], "motion_limit", 8.0, 90.0)
	change_count = app.history.undo_stack.size()
	dialog.confirmed.emit()
	await process_frame
	expect(is_equal_approx(tail.spring.sections[last].motion_limit, 8.0) and app.history.undo_stack.size() == change_count + 1,
		"applying the simulator stores all parameters as one history entry")
	app.undo()
	expect(Character.find_part(app.doc.model, "tail").spring == original, "undo restores the physics setup")
	root.size = Vector2i(1280, 800)

func check_tail_playback(part: Dictionary) -> void:
	var id: String = part.id
	var clip := Character.find_action(app.doc.model, app.action_id)
	clip.loop = true
	clip.interpolation = "step"
	clip.tracks[id] = []
	app.align_rotation_to_path(part)
	app.stage.set_tool("rotate")
	app.seek(0)
	app.key_edit = false
	await process_frame
	await click(app.key_edit_button.get_global_rect().get_center())
	expect(app.key_edit and app.key_edit_button.button_pressed, "timeline checkbox enables keyframe editing")
	app.insert_key()
	app.seek(6)
	var handle: Dictionary = app.stage.rotation_layout()
	expect(app.stage.start_rotation(handle.tip), "tail root rotation ring is editable")
	for i in range(1, 25):
		app.stage.update_rotation(handle.center + (handle.tip - handle.center).rotated(TAU * i / 24.0), false)
	app.stage.finish_rotation()
	expect(is_equal_approx(float(Character.pose(clip, id, 6).rotation), 360.0) and is_zero_approx(float(part.rotation)),
		"one revolution of the root ring writes 360 degrees to the selected key")
	expect(is_equal_approx(float(Character.pose(clip, id, 3).rotation), 180.0) and clip.interpolation == "step",
		"continuous tail rotation interpolates on a stepped action without changing its setting")
	expect(is_equal_approx(float(Character.pose(clip, id, 6.5).rotation), 360.0), "loop closure holds the authored revolution's final orientation")
	app.edit("分段关键帧", app.mesh_editing.set_section_turn.bind(part, 3, 16.0))
	var keyed := Character.pose(clip, id, 6)
	expect(is_equal_approx(float(keyed.bend_turns["3"]), 16.0) and is_zero_approx(float(part.spring.sections[3].turn)),
		"local bend writes to the current key and leaves the base section unchanged")
	clip.interpolation = "linear"
	expect(is_equal_approx(float(Character.pose(clip, id, 3).bend_turns["3"]), 8.0), "authored local bends interpolate with other keyframes")
	clip.interpolation = "step"
	part.spring.sections[2].motion_limit = 2.0
	part.spring.sections[3].motion_weight = 0.0
	var controlled := Glue.section_motion(part.spring.sections, PackedFloat32Array([0, 2, 12, 20]), 0.0, 4)
	expect(is_equal_approx(controlled[2] - controlled[1], 2.0) and is_equal_approx(controlled[3], controlled[2]),
		"individual sections cap or suppress their contribution to physical bending")
	app.seek(0)
	app.set_process(false)
	await click(app.play_button.get_global_rect().get_center())
	expect(app.playing and app.play_button.text == "暂停动作", "labeled play button starts the animation")
	for _tick in 42: app._process(1.0 / 120.0)
	var physical: PackedFloat32Array = app.stage.view.secondary.chain_angles.get(id, PackedFloat32Array())
	expect(not physical.is_empty() and absf(physical[0]) > 1.0, "root rotation keys drive spring physics in the timeline preview")
	var sweep: Rect2 = app.stage.bounds
	var root_at: Vector2 = Character.transforms(app.doc.model, {}, 0)[id] * Character.rotation_pivot(part)
	expect(sweep.has_point(root_at - Vector2(45, 0)) and sweep.has_point(root_at + Vector2(45, 0)),
		"auto framing includes the width of the tail's full rotation")
	app.set_playback_physics(false)
	for _tick in 6: app._process(1.0 / 120.0)
	expect(app.stage.view.secondary.chain_angles.is_empty() and app.stage.view.frame > 0.0,
		"turning off physical preview still plays the authored root rotation")
	app.toggle_play()
	app.set_playback_physics(true)
	await screenshot("tail_rotation_timeline")
	app.mesh_editing.show_physics_sections(part)
	app.stage.section_index = 3
	app.rebuild_inspector()
	await screenshot("tail_section_controls")
	app.set_process(true)
	app.key_edit = false

func run() -> void:
	output = ProjectSettings.globalize_path("res://tests/output/animation_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(output)
	root.size = Vector2i(1280, 800)
	app = load("res://editor/main.tscn").instantiate()
	root.add_child(app)
	app.new_character("traveler")
	await process_frame
	await process_frame
	var model: Dictionary = app.doc.model
	var blink := Character.action("blink", "Blink", 4)
	blink.overlay = true
	Character.set_key(blink, "head", 0, {"position": [0, 0], "rotation": 12})
	model.actions.append(blink)
	var slash: Dictionary = Character.find_action(model, "wave").duplicate(true)
	slash.id = "slash"
	slash.name = "Slash"
	slash.priority = 10
	model.actions.append(slash)
	var player := ActionPlayer.new()
	player.configure(model)
	expect(player.play("wave") and player.play("blink") and player.active.size() == 2, "disjoint arm and head actions coexist")
	player.advance(0.2)
	var walk := Character.find_action(model, "walk")
	var base := Character.transforms(model, walk, 2)
	var mixed := Character.transforms(model, walk, 2, {}, 0, player.layers())
	expect(base.leg_l == mixed.leg_l and base.leg_r == mixed.leg_r, "combined upper-body actions preserve walking legs")
	expect(base.head != mixed.head and base.arm_r != mixed.arm_r, "both concurrent upper-body tracks render")
	expect(player.play("slash") and player.active.size() == 2, "higher priority arm action replaces arm while retaining head")
	expect(not player.play("wave") and player.active.size() == 2, "lower priority conflicting action is refused atomically")
	blink.conflict = "reject"
	expect(not player.play("blink"), "reject conflict policy preserves existing action")
	player.advance(10)
	expect(player.active.is_empty(), "independent action clocks finish and clear")
	player.play("slash")
	expect(not player.play("idle"), "low-priority full-body action cannot interrupt stronger arm action")
	slash.priority = 0
	player.configure(model)
	player.play("wave")
	expect(player.play("idle") and player.active.size() == 1 and player.layers().is_empty(), "full-body replacement clears conflicting overlays")
	var character: CharacterBody2D = app.game_world.player
	character.set_physics_process(false)
	model.game.role = "player"
	character.configure(model, app.doc.textures)
	character.enabled = true
	character.router.feed("D", true, 0)
	character.execute("wave")
	character._physics_process(0.1)
	expect(character.velocity.x > 0 and character.view.action_id == "walk" and character.view.layers.size() == 1, "runtime walks and waves with independent playback")
	slash.lock_movement = true
	character.configure(model, app.doc.textures)
	character.enabled = true
	character.router.feed("D", true, character.elapsed)
	character.execute("slash")
	character._physics_process(0.1)
	expect(character.velocity == Vector2.ZERO and character.router.held.has("D"), "movement lock pauses movement without losing held direction")
	character._physics_process(10)
	expect(character.velocity.x > 0, "held movement resumes when locking action ends")
	character.router.clear()
	character.router.bindings = [{"key": "MouseRight", "gesture": "tap", "command": "wave"}, {"key": "MouseMiddle", "gesture": "tap", "command": "blink"}]
	for index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		for pressed in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = index
			event.pressed = pressed
			character._input(event)
	expect(character.actions.active.size() == 2, "game right and middle mouse bindings both execute")
	character.enabled = false

	app.show_controls()
	await process_frame
	await process_frame
	var dialog: Control = app.bindings_dialog
	expect(dialog != null and dialog is Control, "bindings use themed in-app modal")
	var row: HBoxContainer = dialog.rows.get_child(0)
	var capture_button: Button = row.get_child(1)
	await click(capture_button.get_global_rect().get_center())
	var key := InputEventKey.new()
	key.keycode = KEY_F6
	key.pressed = true
	root.push_input(key)
	key.pressed = false
	root.push_input(key)
	expect(dialog.bindings[0].key == "F6" and capture_button.text == "F6", "keyboard button captures actual key without typing")
	var device: OptionButton = row.get_child(0)
	device.select(1)
	device.item_selected.emit(1)
	await process_frame
	await process_frame
	row = dialog.rows.get_child(0)
	var mouse_picker: OptionButton = row.get_child(1)
	mouse_picker.select(2)
	mouse_picker.item_selected.emit(2)
	expect(dialog.bindings[0].key == "MouseMiddle" and mouse_picker.item_count == 3, "mouse device exposes left right middle selector")
	for resolution in [Vector2i(960, 640), Vector2i(1280, 800), Vector2i(1920, 1080)]:
		root.size = resolution
		await process_frame
		await process_frame
		expect(Rect2(Vector2.ZERO, root.size).encloses(dialog.card.get_global_rect()), "bindings fit viewport %s" % resolution)
		for child in row.get_children():
			expect(dialog.card.get_global_rect().encloses(child.get_global_rect()), "binding column remains within modal %s" % resolution)
		await screenshot("bindings_%dx%d" % [resolution.x, resolution.y])
	var before: String = app.doc.fingerprint()
	dialog.bindings.append(dialog.bindings[0].duplicate(true))
	dialog.apply()
	expect(not dialog.warning.text.is_empty() and app.doc.fingerprint() == before, "duplicate binding rejected without modifying document")
	dialog.bindings.pop_back()
	dialog.apply()
	await process_frame
	expect(app.doc.model.bindings[0].key == "MouseMiddle", "binding apply persists selected mouse input")
	app.undo()
	expect(app.doc.model.bindings[0].key == "A", "binding apply is one undoable edit")
	root.size = Vector2i(1280, 800)
	await process_frame

	app.action_id = "idle"
	app.seek(0)
	var clip := Character.find_action(app.doc.model, "idle")
	var id: String = app.doc.model.parts[0].id
	clip.tracks[id] = []
	Character.set_key(clip, id, 0, {"position": [1, 0], "rotation": 0, "asset": app.doc.model.parts[0].asset})
	Character.set_key(clip, id, 4, {"position": [9, 0], "rotation": 30})
	app.update_canvas()
	await process_frame
	await process_frame
	var timeline: Control = app.timeline
	var origin: Vector2 = timeline.global_position
	await drag(origin + Vector2(140 + timeline.cell * 1.5, 10), origin + Vector2(140 + timeline.cell * 6.5, 10))
	expect(app.frame == 6 and not timeline.scrubbing, "timeline header drag continuously scrubs and releases")
	var history_count: int = app.history.undo_stack.size()
	await drag(origin + Vector2(140 + timeline.cell * 0.5, 35.5), origin + Vector2(140 + timeline.cell * 4.5, 35.5))
	expect(Character.pose(clip, id, 4).position == [1, 0] and Character.pose(clip, id, 0).position == [9, 0], "dragging onto occupied key swaps complete poses")
	expect(Character.pose(clip, id, 4).has("asset"), "keyframe move retains texture swaps")
	expect(app.history.undo_stack.size() == history_count + 1, "entire keyframe drag is one history operation")
	app.undo()
	clip = Character.find_action(app.doc.model, "idle")
	expect(Character.pose(clip, id, 0).position == [1, 0], "keyframe move undo restores both keys")
	app.redo()
	clip = Character.find_action(app.doc.model, "idle")
	expect(Character.pose(clip, id, 4).position == [1, 0], "keyframe move redo restores swap")
	await screenshot("timeline")

	app.key_edit = false
	app.selected = ""
	app.add_joint()
	var shoulder: String = app.selected
	app.add_joint()
	var elbow: String = app.selected
	app.add_joint()
	var wrist: String = app.selected
	model = app.doc.model
	var shoulder_part := Character.find_part(model, shoulder)
	shoulder_part.position = [28, -20]
	Character.find_part(model, elbow).position = [10, 0]
	Character.find_part(model, wrist).position = [10, 0]
	var hand: Dictionary = Character.find_part(model, "arm_r")
	var previous_world: Transform2D = Character.transforms(model, {}, 0).arm_r
	expect(Character.reparent(model, "arm_r", wrist), "sprite can bind to terminal joint")
	expect(previous_world.is_equal_approx(Character.transforms(model, {}, 0).arm_r), "binding to joint preserves world placement")
	shoulder_part.rotation = 90
	var transforms := Character.transforms(model, {}, 0)
	expect(transforms[wrist].origin.is_equal_approx(Vector2(28, 0)), "shoulder rotation moves elbow and wrist together")
	var cycle_before := model.duplicate(true)
	expect(not Character.reparent(model, shoulder, wrist) and model == cycle_before, "joint cycles refused without mutation")
	app.action_id = "idle"
	app.seek(0)
	app.selected = elbow
	var local_before: Vector2 = Character.vec(Character.find_part(model, elbow).position)
	app.drag_part(elbow, Vector2(0, 3))
	expect(Character.vec(Character.find_part(model, elbow).position).is_equal_approx(local_before + Vector2(3, 0)), "dragging under rotated joint converts world displacement to local coordinates")
	Character.set_key(Character.find_action(model, "idle"), shoulder, 0, {"position": [0, 0], "rotation": 30})
	app.refresh_all()
	await process_frame
	expect(app.stage.hit_test(Character.transforms(model, Character.find_action(model, "idle"), 0)[wrist].origin) == wrist, "transparent joint is selectable by canvas handle")
	var descendant_action := Character.action("chain", "Chain")
	descendant_action.overlay = true
	Character.set_key(descendant_action, shoulder, 0, {"rotation": 10})
	model.actions.append(descendant_action)
	player.configure(model)
	player.play("chain")
	expect(player.affected_parts(descendant_action).has("arm_r"), "joint action conflict mask includes descendant sprites")
	Character.find_action(model, "wave").conflict = "reject"
	expect(not player.play("wave"), "joint and descendant sprite actions conflict")
	expect(Character.validate(model).is_empty(), "multi-joint character with action rules validates")
	await screenshot("joint_chain")
	var saved := app.doc.save_to(output.path_join("editable")) as String
	var reopened := Store.new()
	expect(saved.is_empty() and reopened.open_file(output.path_join("editable/character.rigpop.json")).is_empty(), "joint chain saves and reopens with complete assets")
	expect(Character.find_part(reopened.model, wrist).parent == elbow and Character.find_part(reopened.model, shoulder).kind == "joint", "reopened chain retains joint identity and hierarchy")
	var exported := Exporter.export_package(app.doc, output, "Godot")
	expect(exported.error.is_empty() and FileAccess.file_exists(str(exported.path).path_join("addons/rigpop_runtime/core/action_player.gd")), "export includes action compositor and joint data")
	var world_before := Character.transforms(model, {}, 0)
	app.selected = elbow
	app.delete_part()
	expect(Character.find_part(app.doc.model, wrist).parent == shoulder, "deleting joint reparents surviving child")
	expect(world_before[wrist].is_equal_approx(Character.transforms(app.doc.model, {}, 0)[wrist]), "deleting intermediate joint preserves child bind pose")
	app.undo()
	expect(not Character.find_part(app.doc.model, elbow).is_empty(), "joint deletion is undoable")
	if "--native-preview" in OS.get_cmdline_user_args():
		app.set_mode(3)
		app.launch_desktop()
		var pid: int = app.desktop_pid
		expect(pid > 0 and OS.is_process_running(pid), "preview starts managed native process")
		app.launch_desktop()
		expect(app.desktop_pid == pid and app.desktop_start_button.disabled and not app.desktop_stop_button.disabled, "repeated launch retains one managed pet and correct controls")
		app.stop_desktop()
		expect(app.desktop_pid == -1 and not app.desktop_start_button.disabled and app.desktop_stop_button.disabled, "preview stop resets controls")
	app.set_mode(0)
	await check_mesh_animation()
	await check_curved_sections()
	await check_physics_simulator()
	await check_workspace()
	Exporter.write(output.path_join("report.json"), JSON.stringify({"passed": passed, "failures": failures, "godot_export": exported.path}, "\t"))
	print("ANIMATION_RESULT: %d passed, %d failed. %s" % [passed, failures.size(), output])
	app.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func check_workspace() -> void:
	app.new_character("oc")
	app.set_mode(0)
	app.select_part("head")
	var layers = app.layer_panel
	var stage_text: String = app.canvas_label.text
	app.pixel.zoom_changed.emit()
	expect(app.canvas_label.text == stage_text, "hidden paint board cannot change the stage dimensions")
	app.pixel.set_paint_color(true, Color.RED)
	app.pixel.set_paint_color(false, Color.BLUE)
	app.pixel.change_color_pair(false)
	expect(app.pixel.color == Color.BLUE and app.pixel.secondary_color == Color.RED, "swap primary and secondary")
	app.pixel.change_color_pair(true)
	expect(app.pixel.color == Color.BLACK and app.pixel.secondary_color == Color.WHITE, "restore black and white")
	layers.rows["head"].collapsed = true
	app.select_part("body")
	expect(layers.rows["head"].collapsed, "selecting another part preserves collapsed branches")
	app.select_part("head")
	var filter: LineEdit = layers.filter
	filter.text = "右眼"
	filter.text_changed.emit(filter.text)
	var matches := 0
	for row: TreeItem in layers.rows.values():
		if row.visible and row.get_text(0) == "右眼":
			matches += 1
			expect(row.get_parent().visible, "search retains the parent path")
	expect(matches == 1 and not layers.rows["scarf"].visible and app.tree.filtering, "search filters the layer tree")
	filter.text_changed.emit("unmatched-123456")
	expect(layers.empty.visible, "filter has an empty state")
	filter.clear()
	filter.text_changed.emit("")
	expect(layers.rows["scarf"].visible and not app.tree.filtering, "clear search restores layer order editing")
	expect(layers.rows["head"].get_icon(0).get_size() == Vector2(24, 24), "art layer has a thumbnail")
	var before: String = app.doc.fingerprint()
	layers.opacity.value = 37
	expect(is_equal_approx(app.selected_part().appearance.opacity, 0.37), "opacity updates selected artwork")
	app.undo()
	expect(app.doc.fingerprint() == before, "undo restores appearance")
	app.toggle_layer_lock("head")
	expect(layers.blend.disabled and not layers.opacity.editable, "locked artwork disables quick styles")
	app.undo()
	app.new_character("typing_cat")
	app.set_mode(0)
	var id: String = app.doc.model.parts[0].id
	app.select_part(id)
	var clip := Character.find_action(app.doc.model, app.action_id)
	Character.set_key(clip, id, 0, {"position": [0, 8], "rotation": 20})
	Character.set_key(clip, id, 2, {"visible": true, "asset": app.selected_part().asset})
	Character.set_key(clip, id, 6, {"position": [12, 0], "rotation": 100})
	app.seek(2)
	app.inspector_panel.show_page("参数")
	await process_frame
	var mixer = app.inspector_panel.pose_panel
	before = app.doc.fingerprint()
	mixer.sliders[0].value = 50
	mixer.sliders[2].value = 75
	var sample := Character.pose(Character.find_action(app.stage.view.model, app.action_id), id, 2)
	expect(Character.vec(sample.position) == Vector2(6, 4) and is_equal_approx(sample.rotation, 80.0), "preview mixes channels independently")
	expect(sample.asset == app.selected_part().asset and sample.visible, "pose blending preserves target artwork and visibility")
	expect(app.doc.fingerprint() == before, "preview does not modify document")
	app.seek(3)
	await process_frame
	expect(mixer.preview.is_empty() and is_same(app.stage.view.model, app.doc.model), "seeking discards preview")
	app.seek(2)
	mixer.sliders[0].value = 50
	await process_frame
	await process_frame
	await click(mixer.write_button.get_global_rect().get_center())
	expect(Character.vec(Character.pose(clip, id, 2).position) == Vector2(6, 4), "write button inserts pose key")
	var after: String = app.doc.fingerprint()
	app.undo()
	expect(app.doc.fingerprint() == before, "pose mix is one undo command")
	app.redo()
	expect(app.doc.fingerprint() == after, "redo restores mixed key")
	var directory := output.path_join("mix")
	var reopened := Store.new()
	expect(app.doc.save_to(directory).is_empty() and reopened.open_file(directory.path_join("character.rigpop.json")).is_empty(),
		"mixed pose saves and reopens")
	var saved := Character.find_action(reopened.model, app.action_id)
	expect(Character.vec(Character.pose(saved, id, 2).position) == Vector2(6, 4), "saved key retains mixed pose")
	app.doc.model.name = "超长角色工程名".repeat(25)
	app.doc.model.actions[0].name = "超长动作".repeat(25)
	app.refresh_all()
	root.size = Vector2i(960, 640)
	for mode in 4:
		app.set_mode(mode)
		for i in 4: await process_frame
		expect(app.inspector_dock.get_global_rect().end.x <= 960 and app.status.get_global_rect().end.y <= 640,
			"small window fits workspace %d with long names" % mode)
