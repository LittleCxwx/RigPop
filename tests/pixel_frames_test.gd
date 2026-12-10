extends SceneTree

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const Store = preload("res://services/project_store.gd")
const ThemeKit = preload("res://editor/theme.gd")
const Exporter = preload("res://exporters/package_exporter.gd")
const PaletteLibrary = preload("res://services/palette_library.gd")
const NewCharacterDialog = preload("res://editor/new_character_dialog.gd")

var app: Control
var passed := 0
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func expect(condition: bool, message: String) -> void:
	if condition:
		passed += 1
		print("PASS ", message)
	else:
		failures.append(message)
		push_error("FAIL " + message)

func click_at(position: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	root.push_input(motion)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.global_position = position
		event.pressed = pressed
		root.push_input(event)
	await process_frame
	await process_frame

func pointer_at(position: Vector2, button: int, pressed: bool, alt: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = position
	event.global_position = position
	event.pressed = pressed
	event.alt_pressed = alt
	root.push_input(event)

func key_press(key: Key, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	event.ctrl_pressed = ctrl
	root.push_input(event)

func palette_picker() -> OptionButton:
	for option: OptionButton in app.inspector.find_children("*", "OptionButton", true, false):
		if option.get_item_text(0) == "当前工程色板": return option
	return null

func check_paint_inputs() -> void:
	app.new_character("empty")
	app.add_part()
	app.set_mode(1)
	app.pixel.set_tool("pencil")
	app.pixel_frame_edit = false
	await process_frame
	await process_frame
	var part := Character.find_part(app.doc.model, app.selected)
	var asset: String = part.asset
	var brush: SpinBox = app.inspector_panel.brush_size_field
	var field := brush.get_line_edit()
	field.grab_focus()
	field.text = "3"
	await stroke(Vector2i(8, 8), Color.RED)
	expect(app.pixel.brush_size == 3 and not field.has_focus(), "canvas commits unsubmitted size and releases the numeric field")
	expect(app.doc.images[asset].get_pixel(7, 7) == Color.RED, "the first stroke uses the new size")
	key_press(KEY_Z, true)
	expect(app.doc.images[asset].get_pixel(7, 7) != Color.RED, "Ctrl+Z immediately undoes the stroke")

	await process_frame
	brush = app.inspector_panel.brush_size_field
	field = brush.get_line_edit()
	var point := field.get_global_rect().get_center()
	pointer_at(point, MOUSE_BUTTON_LEFT, true)
	var drag := InputEventMouseMotion.new()
	drag.position = point - Vector2(0, 12)
	drag.global_position = drag.position
	drag.relative = Vector2(0, -12)
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(drag)
	pointer_at(drag.position, MOUSE_BUTTON_LEFT, false)
	await stroke(Vector2i(8, 8), Color.RED)
	expect(app.pixel.brush_size > 3 and not field.has_focus(), "vertical scrub confirms on release")
	key_press(KEY_Z, true)
	expect(app.doc.images[asset].get_pixel(8, 8) != Color.RED, "Ctrl+Z works after scrubbing size")

	app.pixel.brush_size = 1
	app.pixel.brush_tip = "pixel"
	app.pixel.secondary_color = Color.BLUE
	var start: Vector2 = app.pixel.global_position + app.pixel.layer_to_screen(Vector2(5.5, 5.5))
	pointer_at(start, MOUSE_BUTTON_RIGHT, true)
	pointer_at(start, MOUSE_BUTTON_RIGHT, false)
	expect(app.doc.images[asset].get_pixel(5, 5) == Color.BLUE, "right click paints secondary color")
	await stroke(Vector2i(7, 5), Color.RED)
	var end: Vector2 = app.pixel.global_position + app.pixel.layer_to_screen(Vector2(7.5, 5.5))
	pointer_at(start, MOUSE_BUTTON_RIGHT, true, true)
	expect(app.pixel.secondary_color == Color.BLUE, "Alt-right press samples secondary color")
	drag.position = end
	drag.global_position = end
	drag.relative = end - start
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	drag.alt_pressed = true
	root.push_input(drag)
	pointer_at(end, MOUSE_BUTTON_RIGHT, false, true)
	expect(app.pixel.secondary_color == Color.RED and app.doc.images[asset].get_pixel(5, 5) == Color.BLUE, "Alt-right drag tracks color without painting")
	pointer_at(start, MOUSE_BUTTON_LEFT, true, true)
	pointer_at(start, MOUSE_BUTTON_LEFT, false, true)
	expect(app.pixel.color == Color.BLUE and app.pixel.secondary_color == Color.RED, "Alt-left independently samples the primary color")
	app.pixel.onion = true
	app.pixel.onion_next = true
	app.seek(1)
	expect(app.pixel.ghosts[0].visible and app.pixel.ghosts[1].visible, "paint board shows both adjacent frames")
	app.seek(0)
	expect(not app.pixel.ghosts[0].visible and app.pixel.ghosts[1].visible, "onion skin omits nonexistent previous frame")
	app.pixel.onion = false
	app.pixel.update_onion(false)

func stroke(point: Vector2i, color: Color) -> void:
	app.pixel.color = color
	await click_at(app.pixel.global_position + app.pixel.layer_to_screen(Vector2(point) + Vector2(0.5, 0.5)))

func draw_corner() -> void:
	var point: Vector2 = app.pixel.global_position + app.pixel.layer_to_screen(Vector2(2.5, 2.5))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = point
	click.global_position = point
	click.pressed = true
	root.push_input(click)
	for cell in [Vector2(3.5, 2.5), Vector2(3.5, 3.5)]:
		var move := InputEventMouseMotion.new()
		move.position = app.pixel.global_position + app.pixel.layer_to_screen(cell)
		move.global_position = move.position
		move.relative = move.position - point
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		point = move.position
		root.push_input(move)
	click.position = point
	click.global_position = point
	click.pressed = false
	root.push_input(click)
	await process_frame

func drag_path(points: PackedVector2Array) -> void:
	var previous := points[0]
	pointer_at(previous, MOUSE_BUTTON_LEFT, true)
	for i in range(1, points.size()):
		var motion := InputEventMouseMotion.new()
		motion.position = points[i]
		motion.global_position = points[i]
		motion.relative = points[i] - previous
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion)
		previous = points[i]
	pointer_at(previous, MOUSE_BUTTON_LEFT, false)
	await process_frame
	await process_frame

func check_smudge() -> void:
	app.new_character("empty")
	app.add_part()
	var layer := Character.find_part(app.doc.model, app.selected)
	var image: Image = app.doc.images[layer.asset]
	image.fill(Color.BLUE)
	image.fill_rect(Rect2i(0, 0, 8, 16), Color.RED)
	var original := image.get_data()
	app.doc.refresh_textures()
	app.set_mode(1)
	app.pixel_frame_edit = true
	app.seek(1)
	await process_frame
	await process_frame
	var pixel: Control = app.pixel
	var smudge_button: Button
	for button: Button in app.pixel_tools.get_children():
		if button.tooltip_text == "涂抹（U）": smudge_button = button
	expect(smudge_button != null and smudge_button.visible, "smudge tool is in the painting toolbar")
	if smudge_button == null: return
	await click_at(smudge_button.get_global_rect().get_center())
	expect(pixel.tool == "smudge", "toolbar activates smudge")
	var mask: Image = pixel.empty_selection()
	mask.fill_rect(Rect2i(4, 7, 10, 3), Color.WHITE)
	pixel.set_selection(mask)
	var start: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(5.5, 8.5))
	var end: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(12.5, 8.5))
	var history_count: int = app.history.undo_stack.size()
	await click_at(start)
	expect(image_at("idle", 1).get_data() == original and app.history.undo_stack.size() == history_count,
		"placing the smudge brush does not change pixels")
	await drag_path(PackedVector2Array([start, end]))
	var mixed := image_at("idle", 1).get_pixel(9, 8)
	expect(mixed.r > 0 and mixed.b > 0 and is_equal_approx(mixed.a, 1.0), "dragging smudge transports color and creates a gradient")
	expect(image_at("idle", 1).get_pixel(9, 6) == Color.BLUE and image_at("idle", 0).get_data() == original
		and image_at("idle", 2).get_data() == original, "smudge respects the selection and current frame")
	expect(app.history.undo_stack.size() == history_count + 1, "smudging is one undoable stroke")
	app.undo()
	expect(image_at("idle", 1).get_data() == original, "undo restores the original colors")
	pixel.set_tool("pencil")

func check_stabilized_canvas_edge() -> void:
	app.new_character("empty")
	app.add_part()
	app.set_mode(1)
	app.pixel_frame_edit = false
	var pixel: Control = app.pixel
	pixel.set_tool("pencil")
	pixel.brush_tip = "pixel"
	pixel.brush_size = 1
	pixel.pixel_perfect = false
	pixel.smoothing = 10
	pixel.color = Color.BLACK
	await process_frame
	await process_frame
	var canvas_origin: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2.ZERO)
	var zoom: float = pixel.zoom
	var from := canvas_origin + Vector2(3.5, 3.5) * zoom
	var to := canvas_origin + Vector2(19.5, 3.5) * zoom
	await drag_path(PackedVector2Array([from, to]))
	var art := image_at("idle", 0)
	var complete := true
	for x in range(3, 16): complete = complete and art.get_pixel(x, 3) == Color.BLACK
	expect(complete, "level 10 stabilizer finishes the stroke to the edge on quick exit and release")
	app.undo()
	expect(image_at("idle", 0).is_invisible(), "edge stroke undoes as one gesture")

	var start := canvas_origin + Vector2(3.5, 5.5) * zoom
	pointer_at(start, MOUSE_BUTTON_LEFT, true)
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	var previous := start
	for point in [Vector2(19.5, 5.5), Vector2(19.5, 11.5)]:
		move.position = canvas_origin + point * zoom
		move.global_position = move.position
		move.relative = move.position - previous
		root.push_input(move)
		pixel._process(2.0)
		previous = move.position
	var end := canvas_origin + Vector2(12.5, 11.5) * zoom
	pointer_at(end, MOUSE_BUTTON_LEFT, false)
	await process_frame
	art = image_at("idle", 0)
	expect(art.get_pixel(15, 5) == Color.BLACK and art.get_pixel(15, 8).a == 0.0
		and art.get_pixel(15, 11) == Color.BLACK and art.get_pixel(12, 11) == Color.BLACK,
		"stabilized brush reentry paints from the edge without painting along it")

	app.undo()
	var part := Character.find_part(app.doc.model, app.selected)
	part.mesh = ArtMesh.create(2, 2)
	part.rotation = 12.0
	app.update_canvas()
	await process_frame
	var start_on_mesh: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(4.5, 8.5))
	var edge_on_mesh: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(15.5, 8.5))
	var outside_mesh := edge_on_mesh + (edge_on_mesh - start_on_mesh) * 0.3
	await drag_path(PackedVector2Array([start_on_mesh, outside_mesh]))
	expect(image_at("idle", 0).get_pixel(15, 8) == Color.BLACK,
		"stabilized brush finishes at the edge of a transformed mesh")
	pixel.smoothing = 0

func check_drawing_layers() -> void:
	app.new_character("empty")
	app.add_part()
	var root_id: String = app.selected
	app.add_part()
	var layer_id: String = app.selected
	app.bind_layer(layer_id, root_id)
	app.set_mode(1)
	app.pixel_frame_edit = false
	app.key_edit = false
	await process_frame
	await process_frame
	var pixel: Control = app.pixel
	expect(app.tree.hierarchy and app.tree.get_selected().get_parent().get_metadata(0) == root_id,
		"layer tree displays parent nesting by default")
	expect(not app.add_joint_button.visible, "paint mode hides the rig joint tool")

	pixel.set_tool("marquee")
	var a: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(8, 7))
	var b: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(13, 12))
	await drag_path(PackedVector2Array([a, b]))
	var actual: Image = pixel.selection_mask
	expect(actual != null and actual.get_used_rect() == Rect2i(8, 7, 5, 5), "dragged marquee selects the correct offset rectangle")
	var outline: PackedVector2Array = pixel.selection_edges[0] if not pixel.selection_edges.is_empty() else PackedVector2Array()
	expect(not outline.is_empty() and outline[0].x >= 8 and outline[0].y >= 7, "selection outline draws at the mask offset")

	pixel.set_tool("lasso")
	var points := PackedVector2Array()
	for cell in [Vector2(3, 4), Vector2(12, 4), Vector2(3, 13), Vector2(3, 4)]:
		points.append(pixel.global_position + pixel.layer_to_screen(cell))
	await drag_path(points)
	actual = pixel.selection_mask
	expect(actual != null and actual.get_used_rect().size.x > 1 and actual.get_pixel(5, 6).a > 0
		and actual.get_pixel(11, 12).a == 0, "freehand lasso keeps the drawn path and selects multiple pixels")
	pixel.clear_selection()

	pixel.set_tool("move")
	var before := Character.find_part(app.doc.model, layer_id)
	var original_position := Character.vec(before.position)
	var asset: String = before.asset
	var original: PackedByteArray = app.doc.images[asset].get_data()
	var start: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(8.5, 8.5))
	var camera: Vector2 = pixel.board_origin()
	await drag_path(PackedVector2Array([start, start + Vector2(20, 4) * pixel.zoom]))
	expect(before.position == [20.0, 4.0] and app.doc.images[asset].get_data() == original
		and pixel.board.paint_bounds.size.x > 30 and pixel.board_origin() == camera, "move tool places the layer beyond its original 16-pixel canvas")
	app.undo()
	expect(Character.vec(Character.find_part(app.doc.model, layer_id).position).is_equal_approx(original_position),
		"moving the whole layer is one undo step")

	var layer_row: TreeItem = app.tree.get_selected()
	var row: Rect2 = app.tree.get_item_area_rect(layer_row)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.double_click = true
	mouse.pressed = true
	mouse.position = app.tree.global_position + Vector2(84, row.get_center().y)
	mouse.global_position = mouse.position
	root.push_input(mouse)
	await process_frame
	await process_frame
	var rename: ConfirmationDialog
	for child in app.get_children():
		if child is ConfirmationDialog and child.title.begins_with("图层样式"): rename = child
	expect(rename != null and rename.visible, "double-clicking the layer row opens name and style settings")
	if rename != null:
		var field: LineEdit = rename.find_children("*", "LineEdit", true, false)[0]
		field.text = "道具"
		field.text_changed.emit(field.text)
		rename.hide()
		await process_frame
	expect(Character.find_part(app.doc.model, layer_id).name == "道具", "left panel renames the layer")

	var lower := Character.find_part(app.doc.model, root_id)
	app.move_layer(layer_id, root_id, true)
	app.doc.images[lower.asset].fill(Color("8040c0"))
	app.doc.images[asset].fill(Color("80c080"))
	app.doc.refresh_textures()
	app.update_canvas()
	layer_row = app.tree.get_selected()
	row = app.tree.get_item_area_rect(layer_row)
	var at: Vector2 = app.tree.global_position + Vector2(84, row.get_center().y)
	pointer_at(at, MOUSE_BUTTON_RIGHT, true)
	pointer_at(at, MOUSE_BUTTON_RIGHT, false)
	await process_frame
	var layer_menu: PopupMenu
	for child in app.get_children():
		if child is PopupMenu and child.visible: layer_menu = child
	expect(layer_menu != null, "right-clicking the layer opens its action menu")
	if layer_menu == null: return
	layer_menu.id_pressed.emit(1)
	layer_menu.hide()
	await process_frame
	await process_frame
	var layer_style: ConfirmationDialog
	for child in app.get_children():
		if child is ConfirmationDialog and child.title.begins_with("图层样式"): layer_style = child
	expect(layer_style != null and layer_style.get_ok_button().text == "关闭", "layer menu opens the live style panel")
	if layer_style == null: return
	var blend: OptionButton = layer_style.find_children("*", "OptionButton", true, false)[0]
	blend.select(2)
	blend.item_selected.emit(2)
	var part := Character.find_part(app.doc.model, layer_id)
	expect(layer_style.visible and part.get("appearance", {}).get("blend") == "multiply"
		and pixel.board.model.parts.has(part), "selecting Multiply applies before closing")
	if DisplayServer.get_name() != "headless":
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		var at_pixel: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(8.5, 8.5))
		expect(shot.get_pixelv(Vector2i(at_pixel)).is_equal_approx(Color("403060")),
			"Multiply changes the pixels behind the open style panel")
	layer_style.hide()
	await process_frame
	app.undo()
	expect(not Character.find_part(app.doc.model, layer_id).has("appearance"), "a session of live style edits is undone together")
	app.add_part()
	var third_id: String = app.selected
	app.bind_layer(third_id, layer_id)
	app.add_part()
	var fourth_id: String = app.selected
	expect(Character.find_part(app.doc.model, fourth_id).parent == layer_id
		and app.tree.get_selected().get_parent().get_metadata(0) == layer_id,
		"adding below the third level creates a sibling")
	var hierarchy = preload("res://editor/layer_hierarchy.gd")
	expect(not hierarchy.can_attach(hierarchy.paths(app.doc.model), fourth_id, third_id), "new bindings enforce the three-level limit")
	var original_pose: Transform2D = Character.transforms(app.doc.model, {}, 0)[fourth_id]
	app.tree.layer_parent_dropped.emit(fourth_id, root_id)
	expect(Character.find_part(app.doc.model, fourth_id).parent == root_id
		and (Character.transforms(app.doc.model, {}, 0)[fourth_id] as Transform2D).is_equal_approx(original_pose),
		"binding to another layer preserves the on-canvas pose")

func check_palette_and_corner(output: String) -> void:
	app.new_character("empty")
	app.add_part()
	var part := Character.find_part(app.doc.model, app.selected)
	var base: Image = app.doc.images[part.asset]
	var previous := Color("ec8563")
	var ink := Color("79d79a")
	base.set_pixel(3, 2, previous)
	app.doc.refresh_textures()
	app.set_mode(1)
	app.seek(1)
	await process_frame
	await process_frame
	var perfect: CheckBox
	for button in app.inspector.find_children("*", "CheckBox", true, false):
		if button.text.begins_with("像素完美"): perfect = button
	expect(perfect != null and not perfect.button_pressed, "pixel-perfect pencil has a visible opt-in toggle")
	if perfect == null: return
	app.pixel.color = ink
	await draw_corner()
	expect(image_at("idle", 1).get_pixel(3, 2) == ink, "regular pencil keeps the corner")
	app.undo()
	await process_frame
	for button in app.inspector.find_children("*", "CheckBox", true, false):
		if button.text.begins_with("像素完美"): perfect = button
	await click_at(perfect.get_global_rect().get_center())
	var undo_count: int = app.history.undo_stack.size()
	await draw_corner()
	var cleaned := image_at("idle", 1)
	expect(app.pixel.pixel_perfect and cleaned.get_pixel(2, 2) == ink and cleaned.get_pixel(3, 3) == ink
		and cleaned.get_pixel(3, 2) == previous, "pixel-perfect keeps diagonal endpoints and restores the corner's previous color")
	expect(image_at("idle", 0).get_pixel(3, 2) == previous and image_at("idle", 0).get_pixel(2, 2).a == 0.0
		and app.history.undo_stack.size() == undo_count + 1, "automatic corner cleanup stays within one frame and one undo step")
	app.undo()
	expect(image_at("idle", 1).get_pixel(2, 2).a == 0.0, "undo restores the entire cleaned stroke")
	app.pixel.pixel_perfect = false

	var saved_root: String = app.data_root
	app.data_root = output.path_join("palette-library")
	DirAccess.make_dir_recursive_absolute(app.data_root)
	app.rebuild_inspector()
	await process_frame
	var picker := palette_picker()
	expect(PaletteLibrary.PRESETS.size() > 10, "palette library has more than ten built-in choices")
	expect(picker.selected == 0, "unmatched project colors are labeled as the current project palette")
	for i in picker.item_count:
		if picker.get_item_text(i).begins_with("PICO-8"):
			picker.select(i)
			picker.item_selected.emit(i)
			break
	expect(app.doc.model.palette == PaletteLibrary.PRESETS["PICO-8"] and image_at("idle", 1).get_pixel(3, 2) == previous,
		"switching presets updates the swatches and leaves artwork colors intact")
	var palette = app.inspector_panel.palette_panel
	app.pixel.color = Color("00112288")
	palette.add_color()
	expect(app.doc.model.palette.size() == 17 and app.doc.model.palette[-1] == "00112288", "user can add an alpha swatch")
	app.pixel.color = Color("123456")
	palette.replace_selected()
	expect(app.doc.model.palette[-1] == "123456", "replace color edits only the selected swatch")
	palette.remove_selected()
	expect(app.doc.model.palette == PaletteLibrary.PRESETS["PICO-8"], "remove color deletes only the selected swatch")
	palette.show_save()
	await process_frame
	var save: ConfirmationDialog
	for node in app.get_children():
		if node is ConfirmationDialog and node.title == "保存自定义色板": save = node
	var name: LineEdit = save.find_children("*", "LineEdit", true, false)[0]
	name.text = "测试色板"
	save.confirmed.emit()
	await process_frame
	var saved := PaletteLibrary.load_custom(app.data_root)
	expect(saved.get("测试色板") == PaletteLibrary.PRESETS["PICO-8"], "named custom palette saves on disk")
	app.new_character("traveler")
	await process_frame
	picker = palette_picker()
	var available := false
	for i in picker.item_count:
		if picker.get_item_text(i).begins_with("测试色板"): available = true
	expect(available, "named palette is available in another project")
	app.data_root = saved_root

func check_layered_board(output: String) -> void:
	app.new_character("empty")
	app.add_part()
	var back_id: String = app.selected
	app.add_part()
	var front_id: String = app.selected
	app.move_layer(front_id, back_id, true)
	var back := Character.find_part(app.doc.model, back_id)
	var front := Character.find_part(app.doc.model, front_id)
	back.position = [0, 0]
	back.pivot = [0, 0]
	front.position = [20, 0]
	front.pivot = [0, 0]
	front.rotation = 90
	front.mesh = ArtMesh.create(2, 2)
	var blue := Color("498dc4")
	var orange := Color("ef9a55")
	var green := Color("79d79a")
	app.doc.images[back.asset].fill(blue)
	app.doc.images[front.asset].fill(orange)
	app.doc.refresh_textures()
	var clip := Character.find_action(app.doc.model, "idle")
	Character.set_key(clip, front_id, 1, {"mesh_offsets": {"4": [0.12, 0.0]}})
	var timeline: Control = app.timeline
	app.set_mode(1)
	app.pixel_frame_edit = true
	await process_frame
	await process_frame
	var camera: Vector2 = app.pixel.board_origin()
	await click_at(timeline.global_position + Vector2(140 + app.timeline.cell * 1.5, 10))
	expect(app.frame == 1 and app.timeline == timeline and timeline.is_visible_in_tree(), "paint board uses the existing scrub timeline")
	expect(app.pixel.board_origin() == camera, "scrubbing keeps the paint board camera in place")
	app.pixel.brush_size = 3
	await stroke(Vector2i(6, 7), green)
	var painted: Image = app.doc.images[app.current_asset(front)]
	expect(painted.get_pixel(5, 6) == green and painted.get_pixel(7, 8) == green and painted.get_pixel(8, 8) == orange,
		"three-pixel brush maps to a rotated and deformed layer")
	expect(app.doc.images[back.asset].get_pixel(9, 7) == blue and app.doc.images[front.asset].get_pixel(6, 7) == orange,
		"painting overlapping layers preserves the lower layer and base exposure")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var rendered := root.get_texture().get_image()
		var board_at: Vector2 = app.pixel.global_position + app.pixel.layer_to_screen(Vector2(6.5, 7.5))
		var back_at: Vector2 = app.pixel.global_position + app.pixel.board_origin() + Vector2(2.5, 6.5) * app.pixel.zoom
		expect(rendered.get_pixelv(Vector2i(board_at)).is_equal_approx(green)
			and rendered.get_pixelv(Vector2i(back_at)).is_equal_approx(blue), "paint board renders both layers in correct order")
		rendered.save_png(output.path_join("layered-board.png"))
	app.pixel.set_tool("marquee")
	var a: Vector2 = app.pixel.layer_to_screen(Vector2(5, 6))
	var b: Vector2 = app.pixel.layer_to_screen(Vector2(8, 9))
	app.pixel.selection_shape.start(a, false)
	app.pixel.finish_selection(b)
	expect(app.pixel.selection_mask != null and app.pixel.contains_selection(Vector2i(6, 7))
		and not app.pixel.contains_selection(Vector2i(14, 14)), "marquee maps through the current mesh deformation")
	app.select_part(back_id)
	expect(app.pixel.board_origin() == camera and app.pixel.selection_mask == null, "changing layers preserves camera and clears the old selection")
	app.set_mode(0)
	app.pixel.set_tool("pencil")
	app.pixel.brush_size = 1

func image_at(action_id: String, frame: int) -> Image:
	var part: Dictionary = app.doc.model.parts[0]
	var pose := Character.pose(Character.find_action(app.doc.model, action_id), part.id, frame)
	return app.doc.images[str(pose.get("asset", part.asset))] as Image

func check_shapes_and_mask(output: String) -> void:
	app.new_character("empty", "Shapes", Vector2i(128, 96))
	var original := Character.find_part(app.doc.model, app.selected)
	app.add_part()
	var id: String = app.selected
	var part := Character.find_part(app.doc.model, id)
	var art: Image = app.doc.images[part.asset]
	expect(original.name == "图层 1" and part.name == "图层 2" and art.get_size() == Vector2i(128, 96)
		and Character.vec(original.position).is_equal_approx(Character.vec(part.position))
		and Character.vec(original.pivot).is_equal_approx(Character.vec(part.pivot)) and part.z < original.z,
		"new blank canvas layers inherit its dimensions and placement")
	app.pixel_frame_edit = false
	app.pixel.color = Color.RED
	app.pixel.set_tool("shape")
	app.pixel.shape_kind = 0
	app.pixel.shape_width = 2
	await process_frame
	var pixel: Control = app.pixel
	var start: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(20.5, 20.5))
	var end: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(32.5, 32.5))
	await drag_path(PackedVector2Array([start, end]))
	expect(art.get_pixel(21, 25) == Color.RED and art.get_pixel(22, 25).a == 0.0, "a two-pixel rectangular outline has a transparent center")
	app.pixel.shape_kind = 3
	await drag_path(PackedVector2Array([start, end]))
	expect(art.get_pixel(26, 26) == Color.RED and art.get_pixel(19, 19).a == 0.0, "filled ellipse paints inside its boundary")
	app.edit_layer_mask(id)
	app.pixel.brush_size = 1
	app.pixel.brush_tip = "pixel_circle"
	app.pixel.mask_primary = Color.BLACK
	await process_frame
	await stroke(Vector2i(26, 26), Color.YELLOW)
	var mask: Image = app.doc.images[part.mask]
	expect(mask.get_pixel(26, 26) == Color.BLACK and art.get_pixel(26, 26) == Color.RED,
		"painting the mask hides artwork without editing its color")
	var folder := output.path_join("mask-project")
	expect(app.doc.save_to(folder).is_empty(), "masked project saves")
	var opened := Store.new()
	expect(opened.open_file(folder.path_join("character.rigpop.json")).is_empty(), "masked project reopens")
	var layer := Character.find_part(opened.model, id)
	expect(opened.images[layer.mask].get_pixel(26, 26) == Color.BLACK, "mask PNG follows the layer after reopening")
	var package := Exporter.export_package(opened, output, "Godot")
	var packaged := Store.new()
	var package_file: String = package.path.path_join("characters/%s/character.rigpop.json" % opened.model.id)
	var package_error := packaged.open_file(package_file) if package.error.is_empty() else str(package.error)
	var packaged_mask: Image = packaged.images.get(Character.find_part(packaged.model, id).get("mask", ""))
	expect(package_error.is_empty() and packaged_mask != null and packaged_mask.get_pixel(26, 26) == Color.BLACK,
		"Godot package carries the remapped mask PNG")
	app.pixel.brush_tip = "pixel"
	app.pixel_frame_edit = true


func check_reference_and_lock(output: String) -> void:
	app.new_character("empty", "Reference", Vector2i(64, 64))
	var id: String = app.selected
	var layer := Character.find_part(app.doc.model, id)
	var art: Image = app.doc.images[layer.asset]
	art.set_pixel(24, 30, Color.RED)
	app.doc.refresh_textures()
	app.update_canvas()
	var source := Image.create_empty(2048, 1024, false, Image.FORMAT_RGBA8)
	source.fill(Color("2080c0"))
	source.set_pixel(1234, 537, Color.YELLOW)
	var source_path := output.path_join("reference-source.png")
	source.save_png(source_path)
	app.file_purpose = "reference"
	app.file_selected(source_path)
	await process_frame
	var reference_id: String = app.references.selected
	var reference: Dictionary = app.references.find(reference_id)
	expect(not reference.is_empty() and reference.width == 64.0 and app.doc.model.parts.size() == 1,
		"import fits the 2K reference to the 64 pixel drawing without creating a part")
	if reference.is_empty(): return
	var row: TreeItem = app.tree.get_root().get_first_child().get_next()
	expect(row.get_metadata(0) == reference_id and row.get_meta("reference") and row.get_icon(0) != null,
		"reference has a distinct row below the artwork")
	var pixel: Control = app.pixel
	var bounds: Rect2 = pixel.reference_rect(reference)
	var start: Vector2 = pixel.global_position + bounds.get_center()
	var offset: Vector2 = Vector2(3.5, 2.5) * pixel.zoom
	var original_position := Character.vec(reference.position)
	await drag_path(PackedVector2Array([start, start + offset]))
	expect(Character.vec(reference.position).is_equal_approx(original_position + Vector2(3.5, 2.5)),
		"reference moves in board coordinates without snapping to pixels")
	bounds = pixel.reference_rect(reference)
	start = pixel.global_position + bounds.end
	await drag_path(PackedVector2Array([start, start + bounds.size * 0.25]))
	expect(is_equal_approx(reference.width, 80.0) and art.get_size() == Vector2i(64, 64),
		"corner handle scales reference independently of the canvas")
	app.undo()
	reference = app.references.find(reference_id)
	expect(is_equal_approx(reference.width, 64.0), "reference resize is one undo step")
	app.select_part(id)
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var view := root.get_texture().get_image()
		var at: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(24.5, 30.5))
		var nearby: Vector2 = pixel.global_position + pixel.layer_to_screen(Vector2(25.5, 30.5))
		var background := view.get_pixelv(Vector2i(nearby))
		expect(view.get_pixelv(Vector2i(at)).is_equal_approx(Color.RED) and background.b > background.r + 0.2,
			"rendered reference is visible through transparent pixels and underneath opaque artwork")
	var part_row: TreeItem = app.tree.get_selected()
	app.tree.button_clicked.emit(part_row, 0, 2, MOUSE_BUTTON_LEFT)
	await process_frame
	await process_frame
	layer = Character.find_part(app.doc.model, id)
	var fingerprint: String = app.doc.fingerprint()
	app.insert_key()
	app.remove_key()
	app.drag_paint_layer(Vector2(2, 0))
	app.edit_layer_mask(id)
	app.delete_part()
	expect(layer.locked and app.pixel.image == null and app.doc.fingerprint() == fingerprint,
		"locking blocks painting, dragging, keyframe edits, masks and deletion")
	var folder := output.path_join("reference-project")
	var opened := Store.new()
	expect(app.doc.save_to(folder).is_empty() and opened.open_file(folder.path_join("character.rigpop.json")).is_empty(),
		"reference project saves and reopens")
	var saved: Dictionary = opened.model.references[0]
	var texture: Texture2D = opened.reference_art[saved.asset].texture
	expect(texture.get_size() == Vector2(2048, 1024) and texture.get_image().get_pixel(1234, 537) == Color.YELLOW
		and is_equal_approx(saved.opacity, 0.65) and Character.find_part(opened.model, id).locked,
		"reference pixels, opacity and layer lock survive reopening")
	var package := Exporter.export_package(opened, output, "Godot")
	var runtime := Store.new()
	var entry := "characters/%s/character.rigpop.json" % opened.model.id
	expect(package.error.is_empty() and runtime.open_file(package.path.path_join(entry)).is_empty()
		and runtime.reference_art.is_empty() and not runtime.model.has("references")
		and DirAccess.get_files_at(package.path.path_join(entry.get_base_dir()).path_join("assets")).size() == 1,
		"Godot package includes only character artwork")
	app.toggle_layer_lock(id)
	expect(app.pixel.image != null, "unlock restores painting")

func check_board_background(output: String) -> void:
	var original_root: String = app.data_root
	app.data_root = output.path_join("background-preferences")
	DirAccess.make_dir_recursive_absolute(app.data_root)
	app.new_character("empty")
	app.add_part()
	app.set_mode(1)
	root.size = Vector2i(960, 640)
	await process_frame
	await process_frame
	var group: Control = app.paint_background_controls
	var menu: OptionButton = group.find_children("*", "OptionButton", true, false)[0]
	var picker: ColorPickerButton = group.find_children("*", "ColorPickerButton", true, false)[0]
	expect(group.visible and picker.get_global_rect().end.x < app.inspector.get_global_rect().position.x,
		"background controls fit the minimum pixel workspace")
	var original: String = app.doc.fingerprint()
	menu.select(0)
	menu.item_selected.emit(0)
	expect(app.pixel.board_background == Color("777777") and picker.color == app.pixel.board_background,
		"medium gray preset updates the board and color swatch")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		var outside := Vector2i(app.pixel.global_position + Vector2(7, 7))
		expect(shot.get_pixelv(outside).is_equal_approx(Color("777777")), "rendered workspace uses the medium gray background")
		shot.save_png(output.path_join("gray-paint-board.png"))
	await click_at(picker.get_global_rect().get_center())
	expect(picker.get_popup().visible, "toolbar swatch opens the custom background color picker")
	picker.color = Color("a88f7a")
	picker.color_changed.emit(picker.color)
	picker.get_popup().hide()
	await process_frame
	var config := ConfigFile.new()
	var path: String = app.data_root.path_join("paint-board.cfg")
	expect(menu.selected == 3 and config.load(path) == OK and config.get_value("view", "background", Color.TRANSPARENT) == Color("a88f7a"),
		"custom color is labeled and stored as a local view preference")
	expect(app.doc.fingerprint() == original and image_at("idle", 0).is_invisible(), "changing the background leaves frame pixels and project metadata untouched")
	var exported := Exporter.export_package(app.doc, output, "工程")
	var reopened := Store.new()
	var export_path := str(exported.path).path_join("character/character.rigpop.json")
	expect(exported.error.is_empty() and reopened.open_file(export_path).is_empty()
		and reopened.images[reopened.model.parts[0].asset].is_invisible(), "exported artwork stays transparent with a custom background")
	app.set_mode(0)
	expect(not group.visible, "background controls are scoped to the pixel workspace")
	menu.select(0)
	menu.item_selected.emit(0)
	root.size = Vector2i(1280, 800)
	app.data_root = original_root

func check_adaptive_checker() -> void:
	if DisplayServer.get_name() == "headless": return
	app.new_character("empty")
	app.add_part()
	var part := Character.find_part(app.doc.model, app.selected)
	app.doc.images[part.asset] = Image.create_empty(224, 96, false, Image.FORMAT_RGBA8)
	app.doc.refresh_textures()
	app.set_mode(1)
	app.select_part("")
	await process_frame
	await process_frame

	var pixel: Control = app.pixel
	pixel.fit_board()
	var bounds: Rect2 = pixel.board.paint_bounds
	var anchor: Vector2 = pixel.board_origin() + bounds.position * pixel.zoom
	for level: Vector2i in [Vector2i(28, 8), Vector2i(2, 16), Vector2i(1, 32), Vector2i(0, 64)]:
		pixel.zoom_at(anchor, level.x - roundi(pixel.zoom))
		await process_frame
		await RenderingServer.frame_post_draw
		var zoom: float = pixel.zoom
		var side := level.y * zoom
		var top_left: Vector2 = pixel.global_position + pixel.board_origin() + bounds.position * zoom
		var shot := root.get_texture().get_image()
		var first := shot.get_pixelv(Vector2i(top_left + Vector2(0.2, 0.3) * side))
		var inside := shot.get_pixelv(Vector2i(top_left + Vector2(0.8, 0.3) * side))
		var horizontal := shot.get_pixelv(Vector2i(top_left + Vector2(1.2, 0.3) * side))
		var vertical := shot.get_pixelv(Vector2i(top_left + Vector2(0.2, 1.3) * side))
		var repeat := shot.get_pixelv(Vector2i(top_left + Vector2(2.2, 0.3) * side))
		expect(first == inside and first == repeat and horizontal == vertical and first != horizontal,
			"checker uses %d canvas pixels per cell at %.0f percent zoom" % [level.y, zoom * 100.0])

	pixel.fit_board()
	anchor = pixel.board_origin() + bounds.position * pixel.zoom
	pixel.zoom_at(anchor, 28 - roundi(pixel.zoom))
	pixel.pan.x -= anchor.x + 40.0
	pixel.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	var edge: Vector2 = pixel.global_position + Vector2(0, anchor.y)
	var inside := shot.get_pixelv(Vector2i(edge + Vector2(104, 54)))
	var next := shot.get_pixelv(Vector2i(edge + Vector2(204, 54)))
	var above := shot.get_pixelv(Vector2i(edge + Vector2(104, -3)))
	expect(inside == Color(pixel.board_background.darkened(0.08).to_html())
		and next == Color(pixel.board_background.lightened(0.10).to_html())
		and above == pixel.board_background, "checker clips at the paper edge and keeps its phase while panning")

func new_character_dialog() -> NewCharacterDialog:
	for child in app.get_children():
		if child is NewCharacterDialog and child.visible: return child
	return null

func check_create_character(output: String) -> void:
	app.new_character("oc")
	root.size = Vector2i(960, 640)
	await process_frame
	await process_frame
	for button: Button in app.find_children("*", "Button", true, false):
		if button.text != "新建": continue
		await click_at(button.get_global_rect().get_center())
		break
	var dialog := new_character_dialog()
	expect(dialog != null, "library New button opens the new character form")
	if dialog == null: return
	expect(dialog.get_ok_button().disabled and dialog.canvas_size() == Vector2i(64, 64), "blank project needs a name and starts at 64 by 64")
	dialog.title_field.text = "  星光旅人  "
	dialog.title_field.text_changed.emit(dialog.title_field.text)
	var full_hd := NewCharacterDialog.SIZES.find(Vector2i(1920, 1080)) + 1
	dialog.preset.select(full_hd)
	dialog.preset.item_selected.emit(full_hd)
	expect(dialog.canvas_size() == Vector2i(1920, 1080) and not dialog.get_ok_button().disabled, "size preset fills both dimensions")
	dialog.width_field.value = 98
	await process_frame
	await process_frame
	var height := dialog.height_field.get_line_edit()
	height.grab_focus()
	await process_frame
	await process_frame
	height.select_all()
	for digit in ["7", "6"]:
		var key := InputEventKey.new()
		key.pressed = true
		key.keycode = digit.unicode_at(0) as Key
		key.unicode = digit.unicode_at(0)
		dialog.push_input(key, true)
	expect(height.text == "76", "height field accepts typed digits before confirmation")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join("new-character-dialog.png"))
	var create_at := Vector2(dialog.position) + dialog.get_ok_button().get_global_rect().get_center()
	await click_at(create_at)
	expect(not is_instance_valid(dialog) or not dialog.visible, "mouse click submits the new character dialog")
	if is_instance_valid(dialog) and dialog.visible:
		dialog.hide()
		dialog.queue_free()
		return
	expect(app.doc.model.name == "星光旅人" and app.title_label.text == "星光旅人" and app.doc.path.is_empty()
		and app.library_picker.get_item_text(app.library_picker.selected) == "星光旅人", "named unsaved project appears in title and library")
	expect(app.mode == 1 and app.doc.model.parts.size() == 1 and app.pixel.image != null
		and app.pixel.image.get_size() == Vector2i(98, 76) and app.pixel.image.is_invisible(), "custom-size transparent layer is immediately editable")
	await stroke(Vector2i(42, 35), Color("6dc2ca"))
	app.seek(3)
	expect(image_at("idle", 3).get_pixel(42, 35) == Color("6dc2ca"), "initial drawing is visible across the idle frames")
	var target := output.path_join("named-character")
	var error: String = app.doc.save_to(target)
	var reopened := Store.new()
	var opened := reopened.open_file(target.path_join("character.rigpop.json"))
	var saved_image: Image = reopened.images.values().front() if not reopened.images.is_empty() else null
	expect(error.is_empty() and opened.is_empty() and reopened.model.name == "星光旅人"
		and saved_image != null and saved_image.get_size() == Vector2i(98, 76), "name and custom size survive saving and reopening")

	app.new_character("oc")
	var template_part_count: int = app.doc.model.parts.size()
	app.show_new()
	dialog = new_character_dialog()
	dialog.title_field.text = "练习角色"
	dialog.title_field.text_changed.emit(dialog.title_field.text)
	dialog.source.select(1)
	dialog.source.item_selected.emit(1)
	expect(not dialog.size_fields.visible, "template keeps the existing layer dimensions")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	await process_frame
	expect(app.doc.model.name == "练习角色" and app.doc.model.parts.size() == template_part_count, "new template accepts a name with its parts intact")
	var pending_doc: RefCounted = app.doc
	app.show_new()
	dialog = new_character_dialog()
	dialog.title_field.text = "第二张画布"
	dialog.title_field.text_changed.emit(dialog.title_field.text)
	dialog.get_ok_button().pressed.emit()
	await process_frame
	await process_frame
	expect(app.confirm.visible and app.doc == pending_doc, "new character respects unsaved edits")
	app.confirm._cancel_pressed()
	expect(app.doc == pending_doc, "cancel keeps the current character")
	root.size = Vector2i(1280, 800)

func internal_controls(node: Node) -> Array[Control]:
	var result: Array[Control] = []
	if node is Control: result.append(node)
	for child in node.get_children(true): result.append_array(internal_controls(child))
	return result

func contrast(a: Color, b: Color) -> float:
	var first := a.srgb_to_linear().get_luminance()
	var second := b.srgb_to_linear().get_luminance()
	return (maxf(first, second) + 0.05) / (minf(first, second) + 0.05)

func _run() -> void:
	root.size = Vector2i(1280, 800)
	app = load("res://editor/main.tscn").instantiate()
	root.add_child(app)
	app.new_character("empty")
	app.add_part()
	var id: String = app.selected
	var part := Character.find_part(app.doc.model, id)
	part.position = [0, 0]
	part.pivot = [0, 0]
	app.doc.images[part.asset].fill(Color("263642"))
	app.doc.refresh_textures()
	app.set_mode(1)
	await process_frame
	await process_frame
	var original := image_at("idle", 0).get_data()
	app.seek(1)
	app.pixel.pan = Vector2(17, -11)
	await stroke(Vector2i(2, 2), Color("f18b80"))
	expect(image_at("idle", 1).get_pixel(2, 2).is_equal_approx(Color("f18b80")), "current frame accepts pixel stroke")
	expect(image_at("idle", 0).get_data() == original, "previous frame pixels preserved")
	expect(image_at("idle", 2).get_data() == original, "following held frame pixels preserved")
	expect(app.doc.images[Character.find_part(app.doc.model, id).asset].get_data() == original, "base image preserved")
	expect(app.pixel.pan == Vector2(17, -11), "frame isolation preserves drawing pan")
	var image_count: int = app.doc.images.size()
	await stroke(Vector2i(3, 3), Color("8ecfbe"))
	expect(app.doc.images.size() == image_count, "further strokes reuse isolated image")
	var undo_count: int = app.history.undo_stack.size()
	await stroke(Vector2i(3, 3), Color("8ecfbe"))
	expect(app.history.undo_stack.size() == undo_count and app.doc.images.size() == image_count, "unchanged stroke creates no history or image")
	app.undo()
	expect(image_at("idle", 1).get_pixel(2, 2).is_equal_approx(Color("f18b80")), "undo retains earlier stroke")
	expect(image_at("idle", 1).get_pixel(3, 3).is_equal_approx(Color("263642")), "undo removes only latest stroke")
	app.undo()
	expect(image_at("idle", 1).get_data() == original, "one undo restores first stroke and frame isolation together")
	app.redo()
	app.redo()
	expect(image_at("idle", 1).get_pixel(3, 3).is_equal_approx(Color("8ecfbe")), "redo restores isolated pixels")
	app.pixel.tool = "eraser"
	await stroke(Vector2i(2, 2), Color.WHITE)
	expect(image_at("idle", 1).get_pixel(2, 2).a == 0, "eraser edits current frame")
	expect(image_at("idle", 0).get_data() == original, "eraser preserves other frames")
	app.undo()
	app.seek(2)
	app.pixel.tool = "fill"
	await stroke(Vector2i(0, 0), Color("9296b0"))
	expect(image_at("idle", 2).get_pixel(15, 15).is_equal_approx(Color("9296b0")), "fill edits independent frame")
	expect(image_at("idle", 3).get_data() == original, "fill preserves following frame")
	app.undo()
	app.pixel.tool = "pencil"
	app.seek(1)
	app.duplicate_action()
	var duplicate_id: String = app.action_id
	app.seek(1)
	await stroke(Vector2i(2, 2), Color("e8bd78"))
	expect(image_at("idle", 1).get_pixel(2, 2).is_equal_approx(Color("f18b80")), "drawing duplicated action preserves original action")
	expect(image_at(duplicate_id, 1).get_pixel(2, 2).is_equal_approx(Color("e8bd78")), "duplicated action gets independent frame")
	app.action_id = "idle"
	app.seek(0)
	app.pixel_frame_edit = false
	await stroke(Vector2i(1, 1), Color("e8bd78"))
	expect(image_at("idle", 2).get_pixel(1, 1).is_equal_approx(Color("e8bd78")), "shared image mode intentionally updates shared frames")
	expect(image_at("idle", 1).get_pixel(1, 1).is_equal_approx(Color("263642")), "shared image edit preserves independent frame")
	app.pixel_frame_edit = true
	app.seek(2)
	app.blank_frame()
	expect(image_at("idle", 2).is_invisible(), "blank frame is transparent")
	expect(not image_at("idle", 3).is_invisible(), "blank frame preserves next exposure")
	app.undo()
	expect(not image_at("idle", 2).is_invisible(), "blank frame can be undone")
	app.copy_previous_frame()
	expect(image_at("idle", 2).get_data() == image_at("idle", 1).get_data(), "previous frame artwork can be copied into current frame")
	await stroke(Vector2i(2, 2), Color("9296b0"))
	expect(image_at("idle", 1).get_pixel(2, 2).is_equal_approx(Color("f18b80")), "copied frame can be redrawn without changing previous frame")
	app.undo()
	app.undo()
	app.seek(3)
	var wide := Image.create(48, 24, false, Image.FORMAT_RGBA8)
	wide.fill(Color.TRANSPARENT)
	wide.fill_rect(Rect2i(32, 4, 12, 12), Color("f18b80"))
	var output := ProjectSettings.globalize_path("res://tests/output/pixel_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(output)
	var path := output.path_join("wide.png")
	wide.save_png(path)
	app.replace_image(path, true)
	expect(image_at("idle", 3).get_data() == wide.get_data(), "frame can use entirely different artwork and dimensions")
	expect(image_at("idle", 4).get_size() == Vector2i(16, 16), "replacing artwork preserves next frame")
	expect(app.stage.hit_test(Vector2(40, 10)) == id, "hit testing uses enlarged frame artwork")
	expect(app.stage.hit_test(Vector2(2, 2)).is_empty(), "transparent swapped pixels do not hit old base artwork")
	expect(app.stage.bounds.has_point(Vector2(47, 23)), "framing includes enlarged frame artwork")
	var bounds: Rect2 = app.stage.bounds
	app.seek(4)
	expect(app.stage.bounds == bounds, "frame changes keep stable camera bounds")
	app.seek(3)
	for node in app.inspector.find_children("*", "Button", true, false):
		if node.text == "裁去透明边缘": expect(not node.disabled, "frame mode can crop its independent artwork")
	app.resize_dialog()
	var resize: ConfirmationDialog
	for node in app.get_children():
		if node is ConfirmationDialog and node.title == "调整画布大小": resize = node
	var sizes: Array = resize.find_children("*", "SpinBox", true, false)
	sizes[0].value = 64
	sizes[1].value = 32
	resize.confirmed.emit()
	expect(image_at("idle", 3).get_size() == Vector2i(64, 32), "current frame canvas can grow")
	expect(image_at("idle", 3).get_pixel(40, 8).is_equal_approx(Color("f18b80")), "center anchor adds equal padding around original pixels")
	expect(Character.pose(Character.find_action(app.doc.model, "idle"), id, 3).image_pivot == [8.0, 4.0], "center resize compensates image pivot")
	expect(image_at("idle", 4).get_size() == Vector2i(16, 16), "resizing preserves other frames")
	app.undo()
	await process_frame
	app.resize_dialog()
	for node in app.get_children():
		if node is ConfirmationDialog and node.title == "调整画布大小": resize = node
	sizes = resize.find_children("*", "SpinBox", true, false)
	sizes[0].value = 4096
	sizes[1].value = 2160
	resize.confirmed.emit()
	expect(image_at("idle", 3).get_size() == Vector2i(4096, 2160), "canvas supports a 4K exposure")
	app.pixel.fit_board()
	expect(app.pixel.zoom < 1.0, "4K canvas can be zoomed to fit")
	var large_directory := output.path_join("large")
	var saved_large: String = app.doc.save_to(large_directory)
	var reopened_large := Store.new()
	var loaded_large := reopened_large.open_file(large_directory.path_join("character.rigpop.json"))
	var large_pose := Character.pose(Character.find_action(reopened_large.model, "idle"), id, 3)
	var large_image: Image = reopened_large.images.get(large_pose.get("asset", ""))
	expect(saved_large.is_empty() and loaded_large.is_empty() and large_image != null
		and large_image.get_size() == Vector2i(4096, 2160), "4K exposure survives saving and reopening")
	app.undo()
	app.set_mode(0)
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var rendered := root.get_texture().get_image()
		var at: Vector2 = app.stage.global_position + app.stage.origin() + Vector2(40.5, 10.5) * app.stage.zoom
		expect(rendered.get_pixelv(Vector2i(at)).is_equal_approx(Color("f18b80")), "rendered frame displays swapped pixels")
		rendered.save_png(output.path_join("swapped-frame.png"))
	expect(app.doc.save_to(output.path_join("project")).is_empty(), "independent frame project saves")
	var opened := Store.new()
	expect(opened.open_file(output.path_join("project/character.rigpop.json")).is_empty(), "independent frame project reopens")
	var opened_part: Dictionary = opened.model.parts[0]
	var opened_pose := Character.pose(Character.find_action(opened.model, "idle"), id, 3)
	expect(opened.images[opened_pose.asset].get_data() == wide.get_data(), "saved frame artwork round trips exactly")
	expect(opened.images[opened_part.asset].get_size() == Vector2i(16, 16), "save preserves distinct base artwork")
	var package := Exporter.export_package(app.doc, output, "Godot")
	expect(package.error.is_empty(), "different frame artwork exports to Godot package")
	await check_layered_board(output)
	await check_shapes_and_mask(output)
	await check_palette_and_corner(output)
	await check_board_background(output)
	await check_adaptive_checker()
	await check_drawing_layers()
	await check_smudge()
	await check_stabilized_canvas_edge()
	await check_paint_inputs()
	await check_create_character(output)
	app.new_character("traveler")
	app.set_mode(1)
	if DisplayServer.get_name() != "headless":
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join("character-paint-board.png"))
	for resolution in [Vector2i(1280, 800), Vector2i(960, 640)]:
		root.size = resolution
		await process_frame
		await process_frame
		var picker: ColorPickerButton = app.inspector.find_children("*", "ColorPickerButton", true, false)[0]
		await click_at(picker.get_global_rect().get_center())
		var panel := picker.get_popup()
		expect(panel.visible, "mouse opens color picker at %s" % resolution)
		var background: StyleBoxFlat = panel.get_theme_stylebox("panel", "PopupPanel")
		expect(background.bg_color == ThemeKit.SURFACE, "color popup uses opaque light background")
		var count := 0
		for control in internal_controls(picker.get_picker()):
			if control is Button and control.text in ["RGB", "HSV", "Linear"]:
				var style: StyleBoxFlat = control.get_theme_stylebox("normal")
				expect(contrast(control.get_theme_color("font_color"), style.bg_color) >= 4.5, "readable color mode: " + control.text)
				count += 1
		expect(count == 3, "all color modes have readable styles")
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://tests/output/color-picker-%dx%d.png" % [resolution.x, resolution.y])
		panel.hide()
		await process_frame
	root.size = Vector2i(1280, 800)
	await check_reference_and_lock(output)
	await check_free_transform_and_symmetry()
	print("RESULT: %d passed, %d failed" % [passed, failures.size()])
	app.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func check_free_transform_and_symmetry() -> void:
	app.new_character("empty", "Transform", Vector2i(64, 64))
	var id: String = app.selected
	var layer := Character.find_part(app.doc.model, id)
	var art: Image = app.doc.images[layer.asset]
	art.fill_rect(Rect2i(10, 12, 4, 4), Color.RED)
	art.fill_rect(Rect2i(14, 12, 4, 4), Color.YELLOW)
	art.set_pixel(40, 40, Color.BLUE)
	app.doc.refresh_textures()
	app.update_canvas()
	await process_frame
	await process_frame
	var pixel: Control = app.pixel
	var layer_row: TreeItem = app.tree.get_selected()
	var row: Rect2 = app.tree.get_item_area_rect(layer_row)
	var ctrl_click := InputEventMouseButton.new()
	ctrl_click.button_index = MOUSE_BUTTON_LEFT
	ctrl_click.ctrl_pressed = true
	ctrl_click.pressed = true
	ctrl_click.position = app.tree.global_position + Vector2(50, row.get_center().y)
	ctrl_click.global_position = ctrl_click.position
	root.push_input(ctrl_click)
	ctrl_click.pressed = false
	root.push_input(ctrl_click)
	await process_frame
	expect(pixel.selection_mask != null and pixel.contains_selection(Vector2i(10, 12)) and not pixel.contains_selection(Vector2i(18, 12)),
		"Ctrl-click on a layer selects alpha pixels and excludes transparency")
	var mask: Image = pixel.empty_selection()
	mask.fill_rect(Rect2i(10, 12, 8, 4), Color.WHITE)
	pixel.set_selection(mask)
	var key := InputEventKey.new()
	key.keycode = KEY_T
	key.ctrl_pressed = true
	key.alt_pressed = true
	key.pressed = true
	root.push_input(key)
	await process_frame
	expect(pixel.free_transform != null, "Ctrl+Alt+T activates free transform")
	if pixel.free_transform == null: return
	pixel.flip_transform(0)
	expect(art.get_pixel(10, 12) == Color.RED, "transform preview preserves stored pixels until applied")
	key_press(KEY_ENTER)
	await process_frame
	art = app.doc.images[layer.asset]
	expect(art.get_pixel(10, 12) == Color.YELLOW and art.get_pixel(17, 12) == Color.RED and art.get_pixel(40, 40) == Color.BLUE,
		"horizontal transform flips selected pixels and preserves unrelated content")
	app.undo()
	pixel.clear_selection()
	await process_frame
	var button: Button
	for node in app.pixel_tools.get_children():
		if node is Button and node.tooltip_text.begins_with("自由变换"): button = node
	expect(button != null, "free transform has a visible tool button")
	if button == null: return
	await click_at(button.get_global_rect().get_center())
	expect(pixel.free_transform != null and pixel.free_transform.bounds == Rect2i(10, 12, 31, 29),
		"toolbar transform uses the entire layer contents when there is no selection")
	if pixel.free_transform == null: return
	var corners: PackedVector2Array = pixel.transform_view() * pixel.free_transform.corners()
	var at: Vector2 = pixel.transform_handle(0, corners)
	var middle := (corners[0] + corners[2]) * 0.5
	await drag_path(PackedVector2Array([pixel.global_position + at, pixel.global_position + middle + (at - middle).rotated(PI / 2)]))
	expect(is_equal_approx(pixel.free_transform.rotation, PI / 2), "outside corner handle rotates the contents")
	key_press(KEY_ESCAPE)
	await process_frame
	expect(pixel.free_transform == null and app.doc.images[layer.asset].get_pixel(10, 12) == Color.RED, "Escape cancels a transform")
	app.start_pixel_transform()
	corners = pixel.transform_view() * pixel.free_transform.corners()
	at = pixel.global_position + corners[2]
	var destination: Vector2 = at + Vector2(20, 4) * pixel.zoom
	await drag_path(PackedVector2Array([at, destination]))
	expect(pixel.free_transform.size_factor.x > 1.4, "corner expands the entire layer's contents")
	pixel.apply_transform()
	app.undo()
	app.pixel_frame_edit = true
	var before: Vector2 = pixel.layer_to_screen(Vector2(10, 12))
	app.crop_image()
	layer = Character.find_part(app.doc.model, id)
	expect(pixel.image.get_size() == Vector2i(31, 29) and pixel.layer_to_screen(Vector2.ZERO).is_equal_approx(before)
		and app.doc.images[layer.asset].get_size() == Vector2i(64, 64), "frame crop shrinks the actual image and preserves base art and placement")
	app.seek(1)
	expect(pixel.image.get_size() == Vector2i(64, 64), "independent crop leaves following exposure intact")
	app.new_character("empty", "Symmetry", Vector2i(32, 32))
	pixel.set_tool("pencil")
	pixel.brush_size = 1
	pixel.symmetry_enabled = true
	pixel.symmetry_axes = 3
	pixel.symmetry_angle = 90.0
	pixel.symmetry_radius = 8.0
	await process_frame
	var mirrored: Array = pixel.symmetry_pixels(Vector2i(11, 15))
	await stroke(Vector2i(11, 15), Color.RED)
	expect(mirrored.size() == 6 and mirrored.all(func(point: Vector2i) -> bool: return pixel.image.get_pixelv(point) == Color.RED),
		"three axes mirror a stroke to six distinct positions")
	await stroke(Vector2i(3, 3), Color.BLUE)
	expect(pixel.image.get_pixel(3, 3) == Color.BLUE and pixel.image.get_pixel(28, 3).a == 0.0,
		"radius leaves strokes outside the symmetry region unchanged")
	pixel.symmetry_enabled = false
	pixel.color = Color.GREEN
	at = pixel.global_position + pixel.layer_to_screen(Vector2(3.5, 3.5))
	pointer_at(at, MOUSE_BUTTON_LEFT, true, true)
	expect(pixel.sampling_before == Color.GREEN and pixel.color == Color.BLUE and pixel.sampling_point.is_finite()
		and pixel.cursor_icon == "picker", "pick gesture keeps old and sampled colors for the ring")
	pointer_at(at, MOUSE_BUTTON_LEFT, false, true)
	expect(not pixel.sampling_point.is_finite(), "pick gesture removes the ring on release")
