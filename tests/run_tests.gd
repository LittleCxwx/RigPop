extends SceneTree

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const View = preload("res://runtime/shared/character_view.gd")
const PetProjectImport = preload("res://services/pet_project_import.gd")
const Templates = preload("res://services/templates.gd")
const Store = preload("res://services/project_store.gd")
const History = preload("res://core/history.gd")
const Router = preload("res://core/input_router.gd")
const Exporter = preload("res://exporters/package_exporter.gd")
const Effects = preload("res://runtime/shared/pixel_effects.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const Glue = preload("res://core/accessory_glue.gd")
const IconImport = preload("res://services/icon_import.gd")
const SecondaryMotion = preload("res://runtime/shared/secondary_motion.gd")
const Typing = preload("res://runtime/desktop/typing_activity.gd")
const Profiles = preload("res://core/desktop_profiles.gd")
const Workstation = preload("res://runtime/desktop/workstation.gd")
var passed := 0
var failures: Array[String] = []
var report := {}
var output := ""

func _initialize() -> void:
	_run.call_deferred()

func expect(condition: bool, message: String) -> void:
	if condition:
		passed += 1
		print("PASS ", message)
	else:
		failures.append(message)
		push_error("FAIL " + message)

func check_character_library(app: Control) -> void:
	app.data_root = output.path_join("user-library")
	app.legacy_data_root = output.path_join("legacy-library")
	app.recent_paths.clear()
	app.new_character("oc")
	var picker: OptionButton = app.library_picker
	expect(picker.item_count == 3 and picker.get_selected_metadata() == &"oc"
		and picker.get_item_metadata(2) == &"typing_cat", "clean character library starts with the stick figure and typing cat")

	var old_project := Templates.make("traveler")
	var old_directory: String = app.legacy_data_root.path_join("traveler")
	var old_path := old_directory.path_join("character.rigpop.json")
	expect(old_project.save_to(old_directory).is_empty(), "legacy character fixture saved")
	app.refresh_library()
	picker.item_selected.emit(4)
	expect(app.doc.path == old_directory and picker.get_item_metadata(1) == &"oc",
		"opening a legacy project keeps the stick figure in the library")
	picker.item_selected.emit(1)
	expect(app.doc.path.is_empty() and picker.get_selected_metadata() == &"oc", "switching back creates a fresh stick figure")

	app.edit("rename", func() -> void: app.doc.model.name = "我的火柴人")
	picker.item_selected.emit(2)
	expect(app.confirm.visible and app.doc.model.name == "我的火柴人", "switching away from edited artwork asks before discarding")
	app.confirm._cancel_pressed()
	app.save_project()
	var saved_path: String = app.doc.path.path_join("character.rigpop.json")
	expect(app.doc.path.get_base_dir() == app.data_root and FileAccess.file_exists(saved_path),
		"the first save stores the project in the current user's library")
	picker.item_selected.emit(2)
	expect(app.doc.model.name == "敲键猫 · 柚柚", "the typing cat opens without modifying saved artwork")
	app.recent_paths.clear()
	app.read_recent(app.data_root)
	app.refresh_library()
	expect(not app.recent_paths.is_empty() and app.recent_paths[0] == saved_path, "local recent projects survive being read back from disk")
	picker.item_selected.emit(4)
	expect(app.doc.model.name == "我的火柴人" and app.doc.path == saved_path.get_base_dir(),
		"personal projects reopen separately from both templates")

func check_glued_accessories(doc: RefCounted) -> void:
	var model: Dictionary = doc.model
	var scarf := Character.find_part(model, "scarf")
	var body := Character.find_part(model, "body")
	var eye := Character.find_part(model, "eye_l")
	expect(Character.find_part(model, "scarf_tail").is_empty() and scarf.mesh.target == "body"
		and not scarf.mesh.pins.is_empty(), "one scarf texture has real overlap bindings to the torso")
	expect(eye.parent == "face" and Character.find_part(model, "face").parent == "head", "eyes follow the face and head chain")
	var rest := Character.transforms(model, {}, 0)
	var pinned := Character.transforms(model, {}, 0, {}, 0, [], {"scarf": 35, "eye_l": 22})
	expect(rest.eye_l.is_equal_approx(pinned.eye_l), "rigid face layers ignore local physics offsets")
	var view := View.new()
	view.model = model
	view.textures = doc.textures
	view.action_id = ""
	view.pose_transforms()
	var flat: PackedVector2Array = view.mesh_points.scarf
	view.secondary.angles["scarf"] = 35
	var transforms := view.pose_transforms()
	var flexed: PackedVector2Array = view.mesh_points.scarf
	var anchors_follow := true
	for key in scarf.mesh.pins:
		var anchor := ArtMesh.vector(scarf.mesh.pins[key]) * Vector2(doc.images[body.asset].get_size()) - Character.vec(body.pivot)
		var actual: Vector2 = transforms.scarf * flexed[int(key)]
		anchors_follow = anchors_follow and actual.is_equal_approx(transforms.body * anchor)
	expect(anchors_follow and flexed[-1].distance_to(flat[-1]) > 2.0, "glued vertices stay on the torso while the free scarf tip bends")
	var paint_mesh: Dictionary = scarf.mesh.duplicate(true)
	var pin: String = paint_mesh.pins.keys()[0]
	var center: Vector2 = flat[int(pin)]
	expect(ArtMesh.paint_glue(paint_mesh, flat, center, 4.0, -0.65)
		and is_equal_approx(ArtMesh.glue_weight(paint_mesh, pin), 0.35), "eraser decreases glue weight locally")
	expect(ArtMesh.paint_glue(paint_mesh, flat, center, 4.0, 0.25)
		and is_equal_approx(ArtMesh.glue_weight(paint_mesh, pin), 0.6) and ArtMesh.valid(paint_mesh),
		"glue brush accumulates a valid per-vertex weight")
	view.free()
	var mesh := ArtMesh.create(2, 2)
	ArtMesh.move_vertex(mesh, 4, Vector2(3, 3))
	var moved := ArtMesh.vector(mesh.offsets["4"])
	expect(moved.length() > 0 and moved.x < 0.5 and moved.y < 0.5, "vertex edits clamp before the adjacent triangles collapse")
	var blink := Character.find_action(model, "blink")
	var eyes := Character.action("test", "Test", 2)
	Character.set_key(eyes, "head", 0, {"rotation": 15})
	Character.set_key(eyes, "eye_l", 0, {"position": [1, 0]})
	var pose := Character.transforms(model, eyes, 0, {}, 0, [], {"eye_l": 30})
	var local: Transform2D = pose.face.affine_inverse() * pose.eye_l
	expect(local.origin.is_equal_approx(Character.vec(eye.position) + Vector2.RIGHT)
		and absf(local.get_rotation()) < 0.001, "eye follows the face and preserves local keyframes")
	var mood := Character.find_action(model, "happy")
	var before := Character.layered_pose({}, "eye_l", 0, {}, 0, [{"clip": mood, "frame": 0}, {"clip": blink, "frame": 0}])
	var closed := Character.layered_pose({}, "eye_l", 0, {}, 0, [{"clip": mood, "frame": 0}, {"clip": blink, "frame": 2}])
	expect(str(before.asset).ends_with("_happy.png") and str(closed.asset).ends_with("_closed.png"),
		"blink animates only the eye while preserving the expression before it")
	var bend := Glue.profile(Rect2(-3, -4, 24, 9), 0, 4, 40)
	var glued := Vector2(3, 2)
	var tip := Vector2(18, 1)
	expect(Glue.deform(glued, bend) == glued and not Glue.deform(tip, bend).is_equal_approx(tip),
		"glue fixes the attachment band and bends the free tip")
	var child := Character.part("tip_test", "Tip", "tail", [18, 1], [0, 0], 1)
	var with_child := model.duplicate(true)
	with_child.parts.append(child)
	var attachment := Character.transforms(with_child, {}, 0, {}, 0, [], {}, {"tail": bend})
	expect(Vector2(attachment.tip_test.origin).is_equal_approx(attachment.tail * Glue.deform(tip, bend)),
		"child attached to a soft parent follows its curved attachment point")
	var physics := SecondaryMotion.new()
	var jump := Character.find_action(model, "jump")
	var peaks := {"tail": 0.0, "scarf": 0.0}
	var landing := {"tail": 0.0, "scarf": 0.0}
	for i in 84:
		var sample := minf(15.0, float(i) * 16.0 / 60.0)
		physics.advance(model, 1.0 / 60.0, Vector2.ZERO, 0.0, 1.0, Character.transforms(model, jump, sample))
		for id in peaks:
			var angle := absf(float(physics.angles.get(id, 0)))
			peaks[id] = maxf(peaks[id], angle)
			if sample >= 10: landing[id] = maxf(landing[id], angle)
	expect(peaks.tail > 12 and peaks.scarf > 12 and landing.tail > 8 and landing.scarf > 8,
		"scarf and tail react to jump and landing acceleration")
	expect(not physics.angles.has("eye_l"), "fixed layers do not accumulate spring motion")

func check_pixel_mesh() -> void:
	var image := Image.create_empty(16, 8, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(0, 0, 4, 8), Color.WHITE)
	image.fill_rect(Rect2i(12, 0, 4, 8), Color.WHITE)
	var mesh := ArtMesh.for_image(image, 8)
	var layout := ArtMesh.grid(mesh)
	var coverage := ArtMesh.coverage(image, mesh)
	expect(mesh.columns == 8 and mesh.rows == 4, "mesh density follows the image aspect ratio")
	expect(coverage.indices.size() == layout.triangles.size() / 2, "transparent columns have no drawing triangles")
	var edges := ArtMesh.outline_edges(image, mesh, coverage.indices)
	var connects_transparent := false
	for edge in edges:
		var a: Vector2 = layout.uv[edge[0]]
		var b: Vector2 = layout.uv[edge[1]]
		var midpoint := a.lerp(b, (float(edge[2]) + float(edge[3])) * 0.5)
		connects_transparent = connects_transparent or midpoint.x > 0.25 and midpoint.x < 0.75
	expect(not connects_transparent, "mesh edges leave transparent gaps open")
	ArtMesh.move_vertex(mesh, 0, Vector2(-0.08, 0), Vector2(image.get_size()))
	expect(is_equal_approx(float(mesh.offsets["0"][0]) * image.get_width(), -1.0),
		"strict pixel grid rounds vertex offsets to whole source pixels")

func check_flexible_chain(model: Dictionary) -> void:
	var motion := SecondaryMotion.new()
	var anchors := Character.transforms(model, {}, 0)
	var part := Character.find_part(model, "tail")
	var rect := Rect2(-Character.vec(part.pivot), Vector2(41, 34))
	var s_curve := false
	for tick in 220:
		var point := Vector2(sin(tick / 60.0 * 10.0) * 32.0, 0.0)
		motion.advance(model, 1.0 / 60.0, point, 0.0, 1.0, anchors)
		var chain: PackedFloat32Array = motion.chain_angles.get("tail", PackedFloat32Array())
		var bend := Glue.profile(rect, part.spring.axis_angle, part.spring.pin, 0.0, chain)
		var left_turn := false
		var right_turn := false
		for span in bend.get("chain", []):
			left_turn = left_turn or span.curvature < -0.005
			right_turn = right_turn or span.curvature > 0.005
		s_curve = s_curve or (left_turn and right_turn)
	expect(s_curve, "inertia creates opposite curvatures on the same flexible tail")
	var ear := Character.find_part(model, "ear_l")
	expect(ear.parent == "head" and not ear.visible and motion.chain_angles.ear_l.size() == 3,
		"optional ears use a short flexible chain attached to the head")

func check_physics_sections(doc: RefCounted) -> void:
	var part := Character.find_part(doc.model, "tail")
	var sections := Glue.sections_for(part.spring, 4)
	sections[1].end = 0.58
	sections[1].turn = 24.0
	var rect := Rect2(0.0, -4.0, 40.0, 8.0)
	var bend := Glue.profile(rect, 0.0, 4.0, 0.0, PackedFloat32Array(), sections)
	var joint := Vector2(4.0 + float(bend.chain[1].end), 0.0)
	var near_left := Glue.deform(joint - Vector2(0.001, 0), bend)
	var near_right := Glue.deform(joint + Vector2(0.001, 0), bend)
	expect(bend.chain.size() == 4 and near_left.distance_to(near_right) < 0.004
		and Glue.deform(Vector2(9.0, 0.0), bend) == Vector2(9.0, 0.0)
		and Glue.deform(Vector2(39.0, 0.0), bend).y > 3.0,
		"rotating a section moves subsequent sections continuously and leaves upstream artwork in place")
	var resized := Glue.sections_for({"sections": sections}, 3)
	expect(Character.valid_sections(resized, 3) and is_equal_approx(float(resized[0].turn) + float(resized[1].turn) + float(resized[2].turn), 24.0),
		"changing the section count preserves the total authored bend")
	var ear := Character.find_part(doc.model, "ear_l")
	var head := Character.find_part(doc.model, "head")
	var axis := Vector2.RIGHT.rotated(deg_to_rad(ear.spring.axis_angle))
	var neutral := ArtMesh.vertices(ear, doc.images[ear.asset].get_size())
	var root_only: bool = not ear.mesh.pins.is_empty()
	for key in ear.mesh.pins:
		root_only = root_only and neutral[int(key)].dot(axis) < 5.5
	var view := View.new()
	view.model = doc.model
	view.textures = doc.textures
	view.action_id = ""
	view.preview_part = ear.id
	view.preview_offset = Vector2(7, -8)
	var transforms := view.pose_transforms()
	var anchors_match := true
	for key in ear.mesh.pins:
		var uv := ArtMesh.vector(ear.mesh.pins[key])
		var anchor := uv * Vector2(doc.images[head.asset].get_size()) - Character.vec(head.pivot)
		var actual: Vector2 = transforms[ear.id] * view.mesh_points[ear.id][int(key)]
		anchors_match = anchors_match and actual.is_equal_approx(transforms[head.id] * anchor)
	view.free()
	expect(ear.mesh.target == "head" and root_only and anchors_match and ear.mesh.pins.size() < neutral.size(),
		"template ear binds only its overlapping root and stays attached while the ear moves")

func check_editable_topology() -> void:
	var mesh := ArtMesh.create(2, 2)
	mesh.offsets["4"] = [0.03, 0.0]
	mesh.fixed = {"4": true}
	var part := {"mesh": mesh, "pivot": [0.0, 0.0]}
	var size := Vector2(32, 32)
	var sample_uv := Vector2(0.30, 0.16)
	var before := ArtMesh.sample(mesh, ArtMesh.vertices(part, size), sample_uv)
	var index := ArtMesh.add_vertex(mesh, sample_uv)
	expect(index == 9 and ArtMesh.valid(mesh) and ArtMesh.vertices(part, size)[index].is_equal_approx(before),
		"splitting a face preserves its existing deformation")
	var bend := Glue.profile(Rect2(0, 0, 32, 32), 0.0, 2.0, 25.0)
	expect(ArtMesh.vertices(part, size, bend)[4].is_equal_approx(ArtMesh.vertices(part, size)[4]),
		"a fixed vertex stays in place while other vertices bend")
	expect(ArtMesh.remove_vertex(mesh, index) and ArtMesh.remove_vertex(mesh, 1) and ArtMesh.valid(mesh)
		and ArtMesh.fixed_vertex(mesh, 3) and mesh.offsets.has("3"), "deleting a vertex fills the cavity and remaps existing edits")
	var shared_edge := ArtMesh.create(2, 2)
	expect(ArtMesh.add_vertex(shared_edge, Vector2(0.25, 0.25)) == 9 and ArtMesh.valid(shared_edge)
		and ArtMesh.grid(shared_edge).triangles.size() == 30, "inserting on a shared edge splits both adjacent triangles")

func check_rotation_center() -> void:
	var model := Character.empty("Pivot")
	var parent := Character.part("frame", "Frame", "", [27, -12], [0, 0], 0)
	parent.rotation = -42.0
	var part := Character.part("limb", "Limb", "frame", [8, 2], [0, 0], 1)
	part.rotation_pivot = [3.0, 5.0]
	part.rotation_anchor = [4.0, 5.0]
	model.parts = [parent, part]
	var clip := Character.action("turn", "Turn", 9)
	clip.loop = false
	clip.interpolation = "linear"
	Character.set_key(clip, "limb", 0, {"rotation": 0})
	Character.set_key(clip, "limb", 8, {"rotation": 113})
	model.actions = [clip]
	model.bindings = []
	var local := Character.rotation_pivot(part)
	var anchor: Vector2 = Character.transforms(model, clip, 0.0).limb * local
	var stopped := true
	for time in [2.0, 4.0, 6.0, 8.0]:
		var current: Vector2 = Character.transforms(model, clip, time).limb * local
		stopped = stopped and current.is_equal_approx(anchor)
	expect(stopped and Character.validate(model).is_empty(), "interpolated rotation keeps a custom pivot fixed under a rotated parent")
	var neutral: Transform2D = Character.transforms(model, {}, 0).limb
	expect(Character.reparent(model, "limb", "") and Character.transforms(model, {}, 0).limb.is_equal_approx(neutral),
		"reparenting preserves the bind pose of a part with a custom pivot")

func check_effect_parameters(model: Dictionary) -> void:
	var pose := Character.transforms(model, {}, 0)
	var point := {"preset": "dust", "part": "head", "offset": [42, -23], "placement": "fixed",
		"pattern": "burst", "density": 9, "spread": 1.4, "color": "16a7cf"}
	expect(Effects.origin(point, pose, true) == Vector2(42, -23), "fixed FX coordinates ignore the anchor and mirroring")
	var anchored := point.duplicate()
	anchored.placement = "anchor"
	expect(Effects.origin(anchored, pose, false) == pose.head.origin + Vector2(42, -23), "anchor offsets follow the selected part")
	var early: Array[Dictionary] = []
	var late: Array[Dictionary] = []
	Effects.sample_cue(early, point, 0.0, pose, false)
	Effects.sample_cue(late, point, 0.13, pose, false)
	var center := Vector2(42, -23)
	var short_radius := 0.0
	var long_radius := 0.0
	for cell in early: short_radius = maxf(short_radius, center.distance_to(cell.box.position))
	for cell in late: long_radius = maxf(long_radius, center.distance_to(cell.box.position))
	expect(early.size() == 9 and late.size() == 9 and long_radius > short_radius + 5, "density fixes count and burst expands over time")
	point.spread = 0
	var focused: Array[Dictionary] = []
	Effects.sample_cue(focused, point, 0.13, pose, false)
	expect(focused.all(func(p: Dictionary) -> bool: return p.box.position == center), "zero spread puts every particle on the specified point")
	var defaults := DesktopStates.effects(model)
	expect(defaults[0].key == "5" and Effects.origin(defaults[0], pose, false).x > pose.head.origin.x + 25
		and defaults[0].color == "3be2ed", "default flash starts beside the face with its contrast color")
	var customized := model.duplicate(true)
	var shortcut := point.duplicate()
	shortcut.key = "F6"
	customized.modules[DesktopStates.FX_MODULE] = [shortcut]
	var readback: Dictionary = DesktopStates.effects(customized)[0]
	expect(readback.offset == [42, -23] and readback.pattern == "burst" and readback.density == 9
		and readback.color == "16a7cf" and readback.placement == "fixed", "custom shortcut parameters survive runtime loading")

func check_typing_pet() -> void:
	var cat := Templates.make("typing_cat")
	expect(Character.validate(cat.model).is_empty(), "typing cat is an editable character template")
	var activity := Typing.new()
	activity.configure(cat.model)
	expect(activity.clip.get("id") == "think", "typing cat starts in its thinking pose")
	activity.advance(0.01, Typing.STRUCK | Typing.RELEASED)
	expect(activity.clip.id == "type_left" and activity.striking, "a tap between frames starts a left paw strike")
	activity.advance(0.03, Typing.STRUCK | Typing.HELD)
	expect(activity.clip.id == "type_left" and activity.clock > 0.0, "rapid typing does not reset the current strike")
	activity.advance(0.17, Typing.HELD)
	expect(activity.clip.id == "type_right" and activity.striking, "queued strikes alternate paws after contact completes")
	activity.advance(4.0, Typing.HELD)
	expect(activity.clip.id == "idle", "a held key leaves the paws poised without entering thought")
	activity.advance(0.02, Typing.RELEASED)
	activity.advance(2.99, 0)
	expect(activity.clip.id == "idle", "paws stay poised until three seconds after release")
	activity.advance(0.02, 0)
	expect(activity.clip.id == "think", "three quiet seconds switch to thought")
	activity.advance(0.01, Typing.STRUCK)
	expect(activity.clip.id == "type_left", "typing resumes immediately from thought")

func check_desktop_profiles(doc: RefCounted) -> void:
	var layout := Profiles.parse_keys("q W E\nA S D")
	expect(layout.error.is_empty() and layout.rows == [["Q", "W", "E"], ["A", "S", "D"]], "custom layout keeps rows and normalizes key names")
	expect(not Profiles.parse_keys("W\nw").error.is_empty(), "custom layout rejects repeated keys")
	expect(Profiles.parse_keys("Shift Tab Ctrl Alt").error.is_empty(), "custom layouts support modifiers and Tab")
	var settings := {"active": 1, "items": [Profiles.profile("normal"), Profiles.profile("wasd"), Profiles.profile("tablet")]}
	var model: Dictionary = doc.model.duplicate(true)
	model.modules[Profiles.MODULE] = settings
	expect(Profiles.read(model) == settings, "multiple configurations retain their hand bindings and default")
	var desk := Workstation.new()
	desk.setup(model, settings.items[1])
	var board := desk.board
	var rest := Character.transforms(model, {}, 0)
	expect(board.size.x > absf(rest.hand_l.origin.x - rest.hand_r.origin.x), "keyboard is wider than the wrists")
	for i in desk.keys.size():
		desk.advance(0.24, 0, 1 << i, false, Vector2.ZERO)
		desk.advance(0.07, 0, 0, false, Vector2.ZERO)
		var lit: Array[int] = []
		for key in desk.key_flash.size():
			if desk.key_flash[key] > 0.0: lit.append(key)
		var pose := Character.transforms(model, {}, 0)
		desk.pose(model, pose)
		expect(lit == [i] and pose == rest and desk.board == board,
			"WASD lights %s with the character and keyboard still" % desk.labels[i])
	desk.advance(0.3, 0, 1 << 24, false, Vector2.ZERO)
	expect(desk.key_flash[0] > 0.0, "held key stays lit")
	desk.advance(0.25, 0, 0, false, Vector2.ZERO)
	expect(desk.key_flash[0] == 0.0, "released key stops glowing")
	desk.advance(2.70, 0, 0, false, Vector2.ZERO)
	expect(not desk.thinking(), "key layout keeps the character poised before the quiet threshold")
	desk.advance(0.06, 0, 0, false, Vector2.ZERO)
	expect(desk.thinking(), "key layout switches to thought after three seconds")
	var tablet := Workstation.new()
	tablet.setup(model, settings.items[2])
	tablet.advance(0.1, 0, 0, true, Vector2(14, 5))
	expect(tablet.marks.size() == 1 and not tablet.thinking(), "tablet records a visible stroke and wakes the drawing pose")

func _run() -> void:
	output = ProjectSettings.globalize_path("res://tests/output/run_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(output)
	check_typing_pet()
	var restricted := DesktopStates.state()
	restricted.disabled_actions = ["wave", "jump_happy"]
	expect(not DesktopStates.allows_action(restricted, "wave", "wave")
		and not DesktopStates.allows_action(restricted, "jump", "jump_happy")
		and DesktopStates.allows_action(restricted, "jump", "jump"), "state permissions check both requested and replacement actions")
	var doc := Templates.make("traveler")
	expect(Character.validate(doc.model).is_empty(), "human template valid")
	var oc := Templates.make("oc")
	check_desktop_profiles(oc)
	expect(Character.validate(oc.model).is_empty(), "three-head OC template validates")
	check_glued_accessories(oc)
	check_pixel_mesh()
	check_flexible_chain(oc.model)
	check_physics_sections(oc)
	check_editable_topology()
	check_rotation_center()
	check_effect_parameters(oc.model)
	var jump := Character.find_action(oc.model, "jump")
	var rest := Character.transforms(oc.model, {}, 0)
	var crouch := Character.transforms(oc.model, jump, 2)
	expect(Vector2(rest.foot_l.origin).distance_to(crouch.foot_l.origin) < 0.05, "jump anticipation pins the support foot")
	expect(is_equal_approx(Vector2(rest.shin_l.origin).distance_to(rest.leg_l.origin),
		Vector2(crouch.shin_l.origin).distance_to(crouch.leg_l.origin)), "foot solver preserves the upper leg length")
	expect(is_equal_approx(Vector2(rest.foot_l.origin).distance_to(rest.shin_l.origin),
		Vector2(crouch.foot_l.origin).distance_to(crouch.shin_l.origin)), "foot solver preserves the lower leg length")
	for id in ["jump", "jump_happy", "jump_angry"]:
		var clip := Character.find_action(oc.model, id)
		var continuous := true
		for boundary in [0.0, 3.0, 10.0, 15.0]:
			var before := Character.transforms(oc.model, clip, maxf(0.0, boundary - 0.01))
			var after := Character.transforms(oc.model, clip, boundary + 0.01)
			for joint in ["shin_l", "shin_r", "foot_l", "foot_r"]:
				continuous = continuous and before[joint].origin.distance_to(after[joint].origin) < 0.5
		expect(continuous, "%s blends smoothly across foot contact boundaries" % id)
	var coarse: Vector2 = Character.vec(Character.pose(jump, "body", 2).position)
	var smooth: Vector2 = Character.vec(Character.pose(jump, "body", 1).position)
	expect(smooth.y > 0 and smooth.y < coarse.y, "smooth clip samples between authored frames")
	var plain := jump.duplicate(true)
	plain.erase("interpolation")
	expect(Character.vec(Character.pose(plain, "body", 1).position) == Vector2.ZERO, "legacy clip still holds the previous pose")
	expect(Effects.sample(jump, 9.9, crouch, false).is_empty() and Effects.sample(jump, 10.4, crouch, false).size() == 14
		and Effects.sample(jump, 15.0, crouch, false).is_empty(), "landing dust obeys its frame and duration")
	var motion := SecondaryMotion.new()
	motion.advance(oc.model, 0.05, Vector2.ZERO)
	motion.advance(oc.model, 0.05, Vector2(0, -12))
	expect(absf(motion.angles.tail) > 0 and absf(motion.angles.tail) <= 38.0, "accessory spring responds within configured limits")
	motion.reset()
	expect(motion.angles.is_empty(), "accessory spring resets after seeking")
	motion.advance(oc.model, 0.12, Vector2(20, 0), 240)
	expect(motion.drag_angle > 2.0 and motion.drag_angle <= 14.0, "horizontal drag produces a bounded lean")
	for _step in 25: motion.advance(oc.model, 0.06, Vector2(20, 0))
	expect(absf(motion.drag_angle) < 0.05, "drag lean settles toward neutral after release")
	var icon := Image.create_empty(576, 288, false, Image.FORMAT_RGBA8)
	icon.fill(Color("936fa1"))
	for format in ["png", "jpg", "webp"]:
		var path := output.path_join("wide-icon." + format)
		match format:
			"png": icon.save_png(path)
			"jpg": icon.save_jpg(path)
			"webp": icon.save_webp(path)
		var imported := IconImport.read(path)
		expect(imported.error.is_empty() and imported.image.get_size() == Vector2i(32, 32)
			and imported.image.get_used_rect() == Rect2i(0, 8, 32, 16), "wide %s icon scales and preserves transparent margins" % format)
	var transparent := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	var invalid := output.path_join("transparent-icon.png")
	transparent.save_png(invalid)
	expect(IconImport.read(invalid).error.contains("透明"), "fully transparent icons show an error")
	var damaged := FileAccess.open(output.path_join("invalid-icon.png"), FileAccess.WRITE)
	damaged.store_string("invalid data")
	damaged.close()
	expect(not IconImport.read(output.path_join("invalid-icon.png")).error.is_empty(), "invalid icon file is rejected")
	var image_header := icon.save_png_to_buffer()
	image_header[17] = 0xff
	damaged = FileAccess.open(output.path_join("oversized-icon.png"), FileAccess.WRITE)
	damaged.store_buffer(image_header)
	damaged.close()
	expect(IconImport.read(output.path_join("oversized-icon.png")).error.contains("8192"),
		"oversized PNG dimensions are rejected before decoding")
	expect(Character.find_part(oc.model, "hand_l").parent == "forearm_l"
		and Character.find_part(oc.model, "foot_r").parent == "shin_r", "OC wrists and ankles inherit separate lower limbs")
	var accessories_ready := true
	for id in ["tail", "shirt", "hair", "scarf"]:
		var part := Character.find_part(oc.model, id)
		accessories_ready = accessories_ready and not part.visible and oc.images[part.asset].get_used_rect().has_area()
	expect(accessories_ready, "OC accessories have editable images and start hidden")
	expect(not Character.find_action(oc.model, "tail_wag").tracks.get("tail", []).is_empty(), "optional tail has an animation")
	expect(oc.save_to(output.path_join("oc")).is_empty(), "OC project saves with all layers")
	var saved_oc := Store.new()
	expect(saved_oc.open_file(output.path_join("oc/character.rigpop.json")).is_empty(), "OC layers and expression image reopen")
	print("OC_TEST_PROJECT ", output.path_join("oc/character.rigpop.json"))
	var slime := Templates.make("slime")
	expect(Character.validate(slime.model).is_empty(), "nonhuman template valid")
	expect(slime.model.parts.size() == 2, "nonhuman has no mandatory limbs")
	var bad: Dictionary = doc.model.duplicate(true)
	bad.parts[0].parent = "head"
	expect(not Character.validate(bad).is_empty(), "cyclic hierarchy rejected")
	bad = doc.model.duplicate(true)
	bad.parts[0].asset = "../escape.png"
	expect(not Character.validate(bad).is_empty(), "traversal asset rejected")
	bad = doc.model.duplicate(true)
	bad.id = "../escape"
	expect(not Character.validate(bad).is_empty(), "unsafe character identifier rejected")
	bad = doc.model.duplicate(true)
	bad.parts[0].position = ["x", null]
	expect(not Character.validate(bad).is_empty(), "invalid coordinates rejected")
	bad = doc.model.duplicate(true)
	bad.format_version = 900
	expect(not Character.validate(bad).is_empty(), "future format rejected")
	var clip := Character.find_action(doc.model, "walk")
	expect(Character.pose(clip, "leg_l", 1).rotation == 22, "held key sampling")
	expect(Character.pose(clip, "leg_l", 4).rotation == -22, "exact frame sampling")
	Character.set_key(clip, "head", 1, {"position": [3, 2], "rotation": 0})
	Character.set_key(clip, "head", 1, {"position": [4, 2], "rotation": 0})
	expect(clip.tracks.head.size() == 1, "same frame key replaced")
	var base := Character.transforms(doc.model, clip, 4)
	var overlay := Character.transforms(doc.model, clip, 4, Character.find_action(doc.model, "wave"), 2)
	expect(base.leg_l == overlay.leg_l, "overlay preserves locomotion legs")
	expect(base.arm_r != overlay.arm_r, "overlay affects only keyed arm")
	doc.model.modules["example.unavailable"] = {"future": [1, 2, 3]}
	expect(doc.save_to(output.path_join("project")).is_empty(), "project save")
	expect(not doc.dirty(), "saved state clean")
	var opened := Store.new()
	expect(opened.open_file(output.path_join("project/character.rigpop.json")).is_empty(), "project reopen")
	expect(opened.model.modules["example.unavailable"].future.size() == 3 and int(opened.model.modules["example.unavailable"].future[1]) == 2, "unknown modules preserved")
	var all_assets := true
	for p in opened.model.parts: all_assets = all_assets and opened.images.has(p.asset)
	expect(all_assets, "all referenced assets reopened")
	var left: Dictionary = Character.find_part(opened.model, "arm_l")
	var right: Dictionary = Character.find_part(opened.model, "arm_r")
	expect(left.asset != right.asset, "identical pixels retain independent editable asset identities")
	var reopened_part := Character.find_part(opened.model, "head")
	expect(opened.images[reopened_part.asset].get_data() == doc.images["assets/head.png"].get_data(), "pixel data round trip exact")
	var saved: Dictionary = doc.snapshot()
	doc.model.name = "Changed"
	expect(doc.dirty(), "edit sets dirty")
	var history := History.new()
	history.push(saved, "rename")
	doc.restore(history.undo(doc.snapshot()))
	expect(not doc.dirty(), "undo returns clean saved state")
	doc.restore(history.redo(doc.snapshot()))
	expect(doc.model.name == "Changed", "redo restores edit")
	expect(doc.save_to(output.path_join("project")).is_empty(), "transaction updates existing project")
	expect(FileAccess.file_exists(output.path_join("project/character.rigpop.json.bak")), "previous save retained as backup")
	var different := Templates.make("slime")
	expect(not different.save_to(output.path_join("project")).is_empty(), "save refuses to overwrite different character")
	var fingerprint: String = opened.fingerprint()
	Exporter.write(output.path_join("broken.json"), '{"format_version":900}')
	expect(not opened.open_file(output.path_join("broken.json")).is_empty(), "bad project rejected")
	expect(opened.fingerprint() == fingerprint, "failed open preserves active document")
	var router := Router.new()
	router.bindings = [{"key": "E", "gesture": "tap", "command": "tap"}, {"key": "E", "gesture": "double", "command": "double"}, {"key": "E", "gesture": "long", "command": "long"}, {"key": "A", "gesture": "hold", "command": "move_left"}]
	expect(router.feed("E", true, 0).is_empty(), "press does not prematurely tap")
	expect(router.feed("E", false, 0.1).is_empty(), "tap waits for double window")
	expect(router.feed("E", true, 0.2) == ["double"], "double wins over tap")
	router.feed("E", false, 0.25)
	expect(router.advance(0.8).is_empty(), "double emits no later tap")
	router.clear()
	router.feed("E", true, 1)
	expect(router.advance(1.4) == ["long"], "long press threshold")
	expect(router.advance(1.8).is_empty(), "long fires once")
	expect(router.feed("E", false, 1.9).is_empty(), "long release does not tap")
	router.feed("A", true, 2)
	expect(router.movement() == Vector2.LEFT, "held direction mapped")
	router.clear()
	expect(router.movement() == Vector2.ZERO, "focus clear releases direction")
	router.feed("E", true, 3)
	router.feed("E", false, 3.05)
	expect(router.advance(3.4) == ["tap"], "single tap after window")
	var bundle := Exporter.export_package(doc, output, "Godot")
	expect(bundle.error.is_empty(), "Godot package exported and read back")
	var export_manifest = JSON.parse_string(FileAccess.get_file_as_string(str(bundle.path).path_join("manifest.json")))
	var application_version := str(ProjectSettings.get_setting("application/config/version"))
	expect(export_manifest is Dictionary and export_manifest.get("application_version", "") == application_version, "export manifest uses configured application version")
	expect(FileAccess.get_file_as_string(str(bundle.path).path_join("README.md")).contains("RigPop " + application_version + " /"), "export readme uses configured application version")
	report.godot_package = bundle.path
	expect(FileAccess.file_exists(str(bundle.path).path_join("characters/%s/character.tscn" % doc.model.id)), "instantiable character scene exported")
	var portable := Exporter.export_package(doc, output, "工程")
	expect(portable.error.is_empty(), "editable project copy exported")
	var pet := Exporter.export_package(doc, output, "桌宠", null, [oc])
	if not pet.error.is_empty(): print("PET_EXPORT_ERROR ", pet.error)
	if FileAccess.file_exists("res://build/hosts/RigPopPet.exe"):
		expect(pet.error.is_empty(), "desktop package exported with host")
		var pet_folder: String = pet.path
		var pet_manifest = JSON.parse_string(FileAccess.get_file_as_string(pet_folder.path_join("manifest.json")))
		expect(pet_manifest is Dictionary and pet_manifest.get("characters", []).size() == 2
			and FileAccess.file_exists(pet_folder.path_join("characters/%s/character.rigpop.json" % oc.model.id)),
			"desktop bundle contains both independently loadable characters")
		var imported := PetProjectImport.import_to(pet_folder.path_join("manifest.json"), output.path_join("import-library"))
		expect(imported.error.is_empty() and imported.get("count") == 2, "desktop package imports both characters")
		if imported.error.is_empty():
			var loaded := Store.new()
			var original := Store.new()
			var original_error := original.open_file(pet_folder.path_join("character/character.rigpop.json"))
			expect(loaded.open_file(imported.path).is_empty() and loaded.model.id != doc.model.id
				and original_error.is_empty() and loaded.model.bindings == original.model.bindings
				and loaded.model.actions == original.model.actions,
				"imported primary is an independent editable project with its original actions and controls")
			var group: String = imported.path.get_base_dir().get_base_dir()
			expect(PetProjectImport.member_files(group).size() == 2, "the saved package group can recover both members for export")
		report.pet_package = pet.path
	else:
		expect(not pet.error.is_empty(), "missing desktop host reported")
	var app: Control = load("res://editor/main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	expect(app.stage.view != null, "editor initialized")
	var coordinates := TextServerManager.get_primary_interface().font_get_variation_coordinates(app.theme.default_font.get_rids()[0])
	expect(int(coordinates.get(2003265652, 0)) == 500, "bundled variable font uses readable weight")
	check_character_library(app)
	app.new_character("empty")
	expect(Character.validate(app.doc.model).is_empty(), "empty structure valid")
	app.add_part()
	expect(app.doc.model.parts.size() == 1, "add part")
	app.undo()
	expect(app.doc.model.parts.is_empty(), "undo add part")
	app.redo()
	expect(app.doc.model.parts.size() == 1, "redo add part")
	app.new_character("traveler")
	var sheet := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("8ecfbe"))
	sheet.fill_rect(Rect2i(8, 0, 8, 8), Color("f18b80"))
	var sheet_path := output.path_join("sheet.png")
	sheet.save_png(sheet_path)
	app.asset_import.accept_image(sheet_path)
	var import_dialog: ConfirmationDialog
	for child in app.get_children():
		if child is ConfirmationDialog and child.title.begins_with("导入预览"): import_dialog = child
	var grid_fields := import_dialog.find_children("*", "SpinBox", true, false)
	grid_fields[0].value = 2
	grid_fields[1].value = 2
	import_dialog.confirmed.emit()
	expect(app.doc.model.parts.size() == 8, "sheet import adds one reusable part")
	expect(Character.find_action(app.doc.model, app.action_id).frames == 4, "sheet creates four ordered texture keys")
	app.undo()
	expect(app.doc.model.parts.size() == 7, "sheet import undone atomically")
	app.new_character("traveler")
	app.selected = "head"
	app.begin_change()
	app.drag_part("head", Vector2(3, -2))
	app.commit_change("drag")
	expect(Character.vec(Character.find_part(app.doc.model, "head").position) == Vector2(3, -13), "stage drag changes bind pose")
	app.undo()
	expect(Character.find_part(app.doc.model, "head").position == [0, -11], "whole drag undo")
	app.key_edit = true
	app.frame = 3
	app.begin_change()
	app.drag_part("head", Vector2(2, -1))
	app.commit_change("key drag")
	expect(Character.vec(Character.pose(Character.find_action(app.doc.model, "idle"), "head", 3).position) == Vector2(2, -1), "key mode drag creates key")
	expect(Character.find_part(app.doc.model, "head").position == [0, -11], "key mode leaves bind pose unchanged")
	app.key_edit = false
	app.set_mode(1)
	await process_frame
	app.select_part("head")
	app.pixel.tool = "pencil"
	app.pixel.color = Color("ff0077")
	var pixel_pos: Vector2 = app.pixel.layer_to_screen(Vector2(7.5, 8.5))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = pixel_pos
	press.pressed = true
	var old_color: Color = app.pixel.image.get_pixel(7, 8)
	app.pixel._gui_input(press)
	press.pressed = false
	app.pixel._gui_input(press)
	expect(app.pixel.image.get_pixel(7, 8).is_equal_approx(Color("ff0077")), "pixel stroke applied")
	app.undo()
	expect(app.pixel.image.get_pixel(7, 8).is_equal_approx(old_color), "stroke undone atomically")
	app.select_part("head")
	app.isolate_frame()
	var head := Character.find_part(app.doc.model, "head")
	expect(app.current_asset(head) != head.asset, "independent frame asset created")
	app.doc.images[app.current_asset(head)].set_pixel(1, 1, Color.RED)
	expect(not app.doc.images[head.asset].get_pixel(1, 1).is_equal_approx(Color.RED), "frame edit leaves base asset intact")
	app.new_character("traveler")
	app.doc.model.game.role = "player"
	app.set_mode(2)
	app.game_keyboard = true
	await process_frame
	var world: Node2D = app.game_world
	app.game_container.grab_focus()
	world.enabled = true
	world.player.enabled = true
	world.player.position = Vector2(166, 180)
	world.player.router.feed("W", true, 0)
	for i in 30:
		world.enabled = true
		world.player.enabled = true
		world.player.router.feed("W", true, 0)
		await physics_frame
	expect(world.player.position.y >= 160, "game obstacle blocks movement")
	expect(world.player.position.y < 180, "game input actually moves character")
	world.player.router.feed("D", true, 0)
	world.clear_input()
	expect(world.player.router.movement() == Vector2.ZERO, "game focus state cleared")
	var actor: CharacterBody2D = world.player
	var outline_toggle: CheckBox
	var shape_picker: OptionButton
	for item in app.inspector.get_children():
		if item is CheckBox and item.text == "显示碰撞轮廓": outline_toggle = item
		if item is OptionButton and item.item_count == 3 and item.get_item_metadata(0) == "circle": shape_picker = item
	expect(outline_toggle != null and shape_picker != null, "collision preview controls appear for the player")
	if outline_toggle != null:
		outline_toggle.button_pressed = true
		expect(world.collision_visible() and actor.collision_outline().size() == 64, "legacy radius is visible as a circle")
	if shape_picker != null:
		shape_picker.select(1)
		shape_picker.item_selected.emit(1)
		await process_frame
	var rectangle: CollisionShape2D = actor.get_node("Collision")
	expect(rectangle.shape is RectangleShape2D and actor.collision_outline().size() == 4, "shape picker installs a rectangular collider")
	app.doc.model.game.collision = {"shape": "rectangle", "size": [24, 40], "offset": [0, -2]}
	world.configure(app.doc.model, app.doc.textures)
	actor.position = Vector2(166, 185)
	for i in 20:
		actor.enabled = true
		actor.router.feed("W", true, 0)
		await physics_frame
	expect(rectangle.position == Vector2(0, -2) and rectangle.shape.size == Vector2(24, 40)
		and absf(actor.position.y - 174.0) < 0.75, "rectangle dimensions and offset determine where movement stops")
	app.rebuild_inspector()
	for item in app.inspector.get_children():
		if item is OptionButton and item.item_count == 3 and item.get_item_metadata(0) == "circle":
			item.select(2)
			item.item_selected.emit(2)
			break
	await process_frame
	await process_frame
	var editor: Control
	for item in app.inspector.get_children():
		if item.has_signal("polygon_changed"): editor = item
	expect(editor != null, "polygon choice exposes the vertex editor")
	if editor != null:
		var first: Vector2 = editor.points[0]
		var press_vertex := InputEventMouseButton.new()
		press_vertex.button_index = MOUSE_BUTTON_LEFT
		press_vertex.pressed = true
		press_vertex.position = editor.canvas_point(first)
		editor._gui_input(press_vertex)
		var drag_vertex := InputEventMouseMotion.new()
		drag_vertex.position = press_vertex.position + Vector2(0, -8)
		editor._gui_input(drag_vertex)
		press_vertex.pressed = false
		press_vertex.position = drag_vertex.position
		editor._gui_input(press_vertex)
		expect(editor.points[0].y < first.y and actor.collision_outline()[0].y < first.y,
			"dragging a vertex updates the runtime polygon")
		press_vertex.pressed = true
		press_vertex.double_click = true
		press_vertex.position = editor.canvas_point(editor.points[0].lerp(editor.points[1], 0.5))
		editor._gui_input(press_vertex)
		expect(editor.points.size() == 5, "double-click adds a polygon vertex on an edge")
		press_vertex.button_index = MOUSE_BUTTON_RIGHT
		press_vertex.double_click = false
		press_vertex.position = editor.canvas_point(editor.points[1])
		editor._gui_input(press_vertex)
		expect(editor.points.size() == 4, "right-click removes the added polygon vertex")
	var concave := [[-12, -10], [12, -10], [12, 0], [0, 0], [0, 10], [-12, 10]]
	app.doc.model.game.collision = {"shape": "polygon", "points": concave, "offset": [2, 3]}
	world.configure(app.doc.model, app.doc.textures)
	await physics_frame
	var polygon: CollisionPolygon2D = actor.get_node("CollisionPolygon")
	expect(rectangle.disabled and not polygon.disabled and polygon.position == Vector2(2, 3)
		and actor.collision_outline()[0] == Vector2(-10, -7)
		and PhysicsServer2D.body_get_shape_count(actor.get_rid()) > 1,
		"concave polygon uses real solid pieces and the outline follows its offset")
	app.doc.model.game.collision.points = [[-3, -3], [3, 3], [-3, 3], [3, -3]]
	expect(not Character.validate(app.doc.model).is_empty(), "collision validation rejects self-crossing polygons")
	app.doc.model.game.collision.points = concave
	if DisplayServer.get_name() != "headless":
		await process_frame
		await RenderingServer.frame_post_draw
		var visible_preview: Image = app.game_viewport.get_texture().get_image()
		world.show_collision(false)
		await process_frame
		await RenderingServer.frame_post_draw
		var hidden_preview: Image = app.game_viewport.get_texture().get_image()
		expect(visible_preview.get_data() != hidden_preview.get_data(), "collision toggle changes pixels in the game viewport")
	world.show_collision(false)
	var key := InputEventKey.new()
	key.keycode = KEY_RIGHT
	key.pressed = true
	app.doc.model.game.input_preset = "arrows"
	world.configure(app.doc.model, app.doc.textures)
	actor.enabled = true
	actor._input(key)
	expect(actor.router.movement() == Vector2.RIGHT, "arrow-key preset routes Godot key names")
	expect(actor.router.bindings.filter(func(binding: Dictionary) -> bool: return binding.key == "Space").is_empty(),
		"movement preset leaves Space free without a jump clip")
	app.doc.model.game.role = "npc"
	var leap := Character.action("leap_test", "跳劈", 12)
	leap.fps = 12
	leap.game_motion = {"enabled": true, "x": 48.0, "height": 30.0, "curve": "smooth"}
	app.doc.model.actions.append(leap)
	world.configure(app.doc.model, app.doc.textures)
	world.set_map(2)
	actor._input(key)
	expect(actor.router.bindings.is_empty() and actor.router.held.is_empty(), "NPC ignores local player input")
	var spawn := actor.position
	expect(actor.execute("leap_test"), "NPC action can be played explicitly")
	for i in 30: await physics_frame
	expect(actor.position.x > spawn.x + 12 and actor.view.position.y < -24
		and is_equal_approx(actor.position.y, spawn.y), "action moves the body while lifting only the rendering")
	for i in 36: await physics_frame
	expect(absf(actor.position.x - spawn.x - 48) < 0.1 and is_zero_approx(actor.view.position.y), "action reaches its authored end and lands")
	var npc_package := Exporter.export_package(app.doc, output, "Godot")
	var npc_manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(npc_package.path.path_join("manifest.json")))
	expect(npc_package.error.is_empty() and npc_manifest is Dictionary and npc_manifest.actor_role == "npc"
		and 'groups=["rigpop_npc"]' in FileAccess.get_file_as_string(npc_package.path.path_join(npc_manifest.entry_scene)),
		"Godot NPC package includes its identity and scene group")
	var npc_scene := FileAccess.get_file_as_string(npc_package.path.path_join(npc_manifest.entry_scene))
	expect('type="CollisionPolygon2D"' in npc_scene and "polygon = PackedVector2Array(" in npc_scene
		and "position = Vector2(2, 3)" in npc_scene, "exported scene includes the authored polygon and offset")
	app.doc.model.game.role = "prop"
	world.configure(app.doc.model, app.doc.textures)
	await process_frame
	expect(rectangle.disabled and polygon.disabled and actor.router.bindings.is_empty(), "scene property defaults to no collision or local input")
	app.new_character("traveler")
	app.set_mode(0)
	app.seek(0)
	for resolution in [Vector2i(960, 640), Vector2i(1280, 800), Vector2i(1920, 1080)]:
		root.size = resolution
		await process_frame
		await process_frame
		app.responsive()
		await process_frame
		expect(app.stage.size.x >= 240 and app.stage.size.y >= 160, "usable canvas at %s" % resolution)
		expect(app.inspector.get_global_rect().position.x >= app.stage.get_global_rect().end.x, "inspector does not overlap canvas at %s" % resolution)
		var visual_bounds: Rect2 = Rect2(app.stage.origin() + app.stage.bounds.position * app.stage.zoom, app.stage.bounds.size * app.stage.zoom)
		expect(visual_bounds.position.y >= 0 and visual_bounds.end.y <= app.stage.size.y, "whole character framed at %s" % resolution)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(output.path_join("editor_%dx%d.png" % [resolution.x, resolution.y]))
	if DisplayServer.get_name() != "headless":
		root.size = Vector2i(1280, 800)
		for workspace in [1, 2, 3]:
			app.set_mode(workspace)
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(output.path_join("workspace_%d.png" % workspace))
	app.set_mode(0)
	for dpi in [{"size": Vector2i(1280, 800), "scale": 1.25}, {"size": Vector2i(1920, 1080), "scale": 1.5}]:
		root.size = dpi.size
		root.content_scale_factor = dpi.scale
		await process_frame
		await process_frame
		app.responsive()
		await process_frame
		expect(app.stage.size.x >= 240 and app.stage.size.y >= 160, "usable canvas at DPI %s" % dpi.scale)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(output.path_join("dpi_%d.png" % int(float(dpi.scale) * 100)))
	root.content_scale_factor = 1
	report.passed = passed
	report.failures = failures
	report.output = output
	Exporter.write(output.path_join("report.json"), JSON.stringify(report, "\t"))
	Exporter.write(ProjectSettings.globalize_path("res://tests/output/latest.json"), JSON.stringify(report, "\t"))
	print("RESULT: %d passed, %d failed. %s" % [passed, failures.size(), output])
	app.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
