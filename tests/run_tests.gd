extends SceneTree

const Character = preload("res://core/character.gd")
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

func check_glued_accessories(model: Dictionary) -> void:
	var scarf := Character.find_part(model, "scarf")
	var ribbon := Character.find_part(model, "scarf_tail")
	var eye := Character.find_part(model, "eye_l")
	expect(ribbon.parent == scarf.id and eye.parent == "face" and Character.find_part(model, "face").parent == "head",
		"ribbon and eyes use the intended parent chain")
	expect(not Character.visible_with_parent(model, ribbon, {}, 0), "ribbon is hidden when parent scarf is hidden")
	var rest := Character.transforms(model, {}, 0)
	var pinned := Character.transforms(model, {}, 0, {}, 0, [], {"scarf": 35, "eye_l": 22})
	expect(rest.scarf.is_equal_approx(pinned.scarf) and rest.eye_l.is_equal_approx(pinned.eye_l), "rigid glue ignores local physics offsets")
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
	var peaks := {"tail": 0.0, "scarf_tail": 0.0}
	var landing := {"tail": 0.0, "scarf_tail": 0.0}
	for i in 84:
		var sample := minf(15.0, float(i) * 16.0 / 60.0)
		physics.advance(model, 1.0 / 60.0, Vector2.ZERO, 0.0, 1.0, Character.transforms(model, jump, sample))
		for id in peaks:
			var angle := absf(float(physics.angles.get(id, 0)))
			peaks[id] = maxf(peaks[id], angle)
			if sample >= 10: landing[id] = maxf(landing[id], angle)
	expect(peaks.tail > 12 and peaks.scarf_tail > 12 and landing.tail > 8 and landing.scarf_tail > 8,
		"scarf ribbon and tail react to jump and landing acceleration")
	expect(not physics.angles.has("scarf") and not physics.angles.has("eye_l"), "fixed layers do not accumulate spring motion")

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

func _run() -> void:
	output = ProjectSettings.globalize_path("res://tests/output/run_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(output)
	var doc := Templates.make("traveler")
	expect(Character.validate(doc.model).is_empty(), "human template valid")
	var oc := Templates.make("oc")
	expect(Character.validate(oc.model).is_empty(), "three-head OC template validates")
	check_glued_accessories(oc.model)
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
	var pet := Exporter.export_package(doc, output, "桌宠")
	if not pet.error.is_empty(): print("PET_EXPORT_ERROR ", pet.error)
	if FileAccess.file_exists("res://build/hosts/RigPopPet.exe"):
		expect(pet.error.is_empty(), "desktop package exported with host")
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
	app.accept_image(sheet_path)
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
	var pixel_pos: Vector2 = app.pixel.origin() + Vector2(7.5, 8.5) * app.pixel.zoom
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
	app.set_mode(2)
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
