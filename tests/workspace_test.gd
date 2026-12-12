extends SceneTree

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const TextLayer = preload("res://editor/text_layer_dialog.gd")
const Kit = preload("res://editor/theme.gd")

var passed := 0
var failed := 0
var app: Control

func _initialize() -> void:
	run.call_deferred()

func expect(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS ", label)
	else:
		failed += 1
		push_error(label)

func settle() -> void:
	for i in 5: await process_frame

func press_at(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = down
		event.position = pos
		event.global_position = pos
		root.push_input(event)
	await settle()

func check_key_delete() -> void:
	app.new_character("empty")
	app.set_mode(1)
	app.pixel_frame_edit = true
	app.key_edit = false
	app.add_part()
	var first: String = app.selected
	app.seek(1)
	app.insert_key()
	app.add_part()
	var second: String = app.selected
	app.insert_key()
	app.seek(0)
	app.pixel.set_tool("pencil")
	app.pixel.color = Color.RED
	await settle()
	await press_at(app.pixel.global_position + app.pixel.layer_to_screen(Vector2(4.5, 4.5)))
	var track = app.timeline
	expect(track.has_key_at(second, 0) and track.has_key_at(second, 1), "paint frame 1 after setting frame 2")
	var artwork: PackedByteArray = app.pixel.image.get_data()
	var target: Vector2 = track.global_position + Vector2(140 + track.cell * 1.5, 22 + 27 * 1.5)
	await press_at(target)
	expect(track.has_focus() and app.frame == 1 and not app.key_remove_button.disabled, "timeline focuses second key")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_DELETE
	root.push_input(key)
	key.pressed = false
	root.push_input(key)
	await settle()
	expect(not track.has_key_at(second, 1) and track.has_key_at(second, 0) and track.has_key_at(first, 1), "Delete removes only the chosen layer and frame")
	expect(app.pixel.image.get_data() == artwork and app.key_remove_button.disabled, "frame 2 holds painted frame 1 after deletion")
	app.undo()
	expect(track.has_key_at(second, 1), "undo restores the deleted key")
	app.redo()
	expect(not track.has_key_at(second, 1), "redo removes the key")
	app.seek(0)
	app.pixel_frame_edit = false
	await press_at(app.pixel.global_position + app.pixel.layer_to_screen(Vector2(5.5, 5.5)))
	expect(not track.has_key_at(second, 1), "shared drawing after delete does not recreate next key")
	var project := ProjectSettings.globalize_path("res://tests/output/keys_%d" % Time.get_ticks_usec())
	var store = preload("res://services/project_store.gd").new()
	expect(app.doc.save_to(project).is_empty() and store.open_file(project.path_join("character.rigpop.json")).is_empty(), "save and reopen deleted exposure")
	var saved := Character.find_action(store.model, app.action_id)
	expect(saved.tracks[second].size() == 1 and saved.tracks[second][0].frame == 0, "deleted key stays gone after reopen")
	app.set_mode(0)
	await settle()
	await press_at(track.global_position + Vector2(140 + track.cell * 1.5, 35), MOUSE_BUTTON_RIGHT)
	var menu: PopupMenu = track.get_child(0)
	expect(menu.visible and app.selected == first and menu.get_item_text(1) == "删除关键帧", "right click targets another track")
	menu.index_pressed.emit(1)
	menu.hide()
	await settle()
	expect(not track.clip.tracks.has(first), "deleting final key removes empty track")
	app.undo()
	await settle()
	await press_at(app.key_remove_button.get_global_rect().get_center())
	expect(not track.has_key_at(first, 1), "minus button works outside key edit mode")
	app.new_character("empty")
	app.pixel_frame_edit = true

func run() -> void:
	root.size = Vector2i(960, 640)
	app = load("res://editor/main.tscn").instantiate()
	root.add_child(app)
	await check_key_delete()
	app.set_mode(0)
	app.add_part()
	var lower: Dictionary = app.selected_part()
	app.doc.images[lower.asset].fill(Color.RED)
	app.doc.refresh_textures()
	app.add_part()
	app.set_mode(1)
	await settle()
	app.pixel.sampling_button = MOUSE_BUTTON_LEFT
	var point: Vector2 = app.pixel.layer_to_screen(Vector2(5.5, 5.5))
	app.pixel.color = Color.BLUE
	app.pixel.sample_color(point)
	expect(app.pixel.color == Color.RED, "empty layer picks from visible artwork")
	app.pixel.sample_all = false
	app.pixel.sample_color(point)
	expect(app.pixel.color.a == 0.0, "single layer sampling preserves transparency")
	app.pixel.sample_all = true
	lower.visible = false
	app.pixel.color = Color.GREEN
	app.pixel.sample_color(point)
	expect(app.pixel.color == Color.GREEN, "transparent board leaves active color alone")
	app.pixel.stop_sampling()
	lower.visible = true
	app.select_part(lower.id)
	app.set_mode(0)
	var before: String = app.doc.fingerprint()
	var light := Kit.light
	app.appearance.switch_theme(false)
	expect(Kit.light != light and app.doc.fingerprint() == before, "theme does not modify document")
	app.appearance.switch_theme(false)
	var clip: Dictionary = app.timeline.clip
	var original := int(clip.frames)
	app.timeline.length_field.value = 64
	await settle()
	expect(clip.frames == 64, "timeline frame count edits clip")
	var timeline = app.timeline
	var mouse := InputEventMouseButton.new()
	mouse.position = timeline.global_position + Vector2(622, 14)
	mouse.button_index = MOUSE_BUTTON_WHEEL_UP
	mouse.ctrl_pressed = true
	mouse.pressed = true
	var cursor := int(timeline.frame_at(622))
	root.push_input(mouse)
	await settle()
	expect(timeline.cell > 24.0, "Ctrl wheel expands frame width")
	expect(timeline.frame_at(622 + app.timeline_scroll.scroll_horizontal) == cursor, "zoom keeps the frame under the mouse")
	app.undo()
	expect(int(timeline.clip.frames) == original, "undo restores duration")
	lower = app.selected_part()
	lower.mesh = ArtMesh.create(2, 2)
	lower.mesh.fixed = {"4": true}
	lower.mesh.offsets = {"4": [0.1, 0.05]}
	Character.set_key(timeline.clip, lower.id, 0, {"mesh_offsets": {"4": [0, 0.25]}})
	before = app.doc.fingerprint()
	app.mesh_editing.change_density(lower, 5)
	var index := str(ArtMesh.grid(lower.mesh).uv.find(Vector2(0.5, 0.5)))
	expect(lower.mesh.columns == 5 and lower.mesh.fixed.has(index), "density preserves fixed UV")
	var key := Character.pose(timeline.clip, lower.id, 0)
	expect(is_equal_approx(key.mesh_offsets[index][1], 0.25) and Character.validate(app.doc.model).is_empty(), "density transfers keyed offsets")
	app.undo()
	expect(app.doc.fingerprint() == before, "density remap is undoable")
	app.new_character("typing_cat")
	app.show_text_layer()
	var dialog: TextLayer
	for child in app.get_children():
		if child is TextLayer: dialog = child
	dialog.content.text = "你好！"
	dialog.kind.select(2)
	dialog.scope.select(2)
	dialog.start.value = 3
	dialog.finish.value = 7
	dialog.refresh()
	if DisplayServer.get_name() == "headless":
		dialog.apply_art(Image.create_empty(32, 16, false, Image.FORMAT_RGBA8), {"text": "你好！"})
		dialog.queue_free()
	else:
		await settle()
		dialog.confirmed.emit()
		await settle()
		expect(app.doc.images[app.selected_part().asset].get_used_rect().has_area(), "rendered text has visible pixels")
	var id: String = app.selected
	clip = timeline.clip
	expect(app.selected_part().has("text_layer") and not Character.pose(clip, id, 1).visible and Character.pose(clip, id, 2).visible and not Character.pose(clip, id, 7).visible, "bubble limited to selected frames")
	expect(Character.validate(app.doc.model).is_empty(), "text layer validates")
	app.undo()
	expect(Character.find_part(app.doc.model, id).is_empty(), "undo removes text and keys")
	app.queue_free()
	await process_frame
	print("WORKSPACE_RESULT: %d passed, %d failed" % [passed, failed])
	quit(int(failed > 0))
