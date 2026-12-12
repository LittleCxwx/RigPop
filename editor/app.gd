extends Control

const Character = preload("res://core/character.gd")
const WorkspaceControls = preload("res://editor/workspace_controls.gd")
const MeshEditing = preload("res://editor/mesh_editing.gd")
const AssetImport = preload("res://editor/asset_import.gd")
const Store = preload("res://services/project_store.gd")
const Templates = preload("res://services/templates.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const DesktopStatesDialog = preload("res://editor/desktop_states_dialog.gd")
const DesktopProfiles = preload("res://core/desktop_profiles.gd")
const DesktopProfilesDialog = preload("res://editor/desktop_profiles_dialog.gd")
const Presets = preload("res://core/presets.gd")
const Rig = preload("res://core/rig.gd")
const PetProjectImport = preload("res://services/pet_project_import.gd")
const PresetStore = preload("res://services/preset_store.gd")
const History = preload("res://core/history.gd")
const ThemeKit = preload("res://editor/theme.gd")
const Icons = preload("res://editor/icons.gd")
const InspectorPanel = preload("res://editor/inspector_panel.gd")
const WorkspaceLayout = preload("res://editor/workspace_layout.gd")
const NewCharacterDialog = preload("res://editor/new_character_dialog.gd")
const LayerHierarchy = preload("res://editor/layer_hierarchy.gd")
const LayerStyleDialog = preload("res://editor/layer_style_dialog.gd")
const Exporter = preload("res://exporters/package_exporter.gd")
const LIBRARY_TEMPLATES := {"oc": "火柴人 · 三头身底模", "typing_cat": "敲键猫 · 柚柚"}

var doc: RefCounted
var history := History.new()
var appearance := preload("res://editor/appearance.gd").new()
var controls: WorkspaceControls
var mesh_editing := MeshEditing.new(self)
var asset_import := AssetImport.new(self)
var references := preload("res://editor/reference_layers.gd").new(self)
var selected := "head"
var action_id := "idle"
var frame := 0
var playing := false
var clock := 0.0
var playback_rate := 1.0
var mode := 0
var key_edit := false:
	set(value):
		key_edit = value
		if is_instance_valid(key_edit_button): key_edit_button.set_pressed_no_signal(value)
		if is_instance_valid(stage): stage.section_key_edit = value
var playback_physics := true
var pixel_frame_edit := true
var before: Dictionary = {}
var drag_remainders := {}
var stored_dirty := true
var data_root := ""
var legacy_data_root := ""
var active_template := "oc"
var desktop_pid := -1
var desktop_start_button: Button
var desktop_stop_button: Button
var bindings_dialog: Control
var layer_panel := preload("res://editor/layer_panel.gd").new(self)
var layer_next: Button
var library_panel: PanelContainer
var inspector_dock: PanelContainer
var tree: Tree
var add_joint_button: Button
var inspector: VBoxContainer
var inspector_panel: RefCounted
var stage: Control
var pixel: Control
var timeline: Control
var stage_stack: Control
var canvas_tool_rail: Control
var stage_tools: Control
var rig_canvas_tools: HBoxContainer
var paint_background_controls: HBoxContainer
var pixel_tools: Control
var game_container: SubViewportContainer
var game_world: Node2D
var game_viewport: SubViewport
var game_keyboard := false
var game_motion_action := ""
var mask_part := ""
var onion_tools: HBoxContainer
var rig_onion_button: Button
var mode_buttons: Array[Button] = []
var action_picker: OptionButton
var key_edit_button: Button
var library_picker: OptionButton
var status: Label
var title_label: Label
var dirty_dot: Panel
var frame_label: Label
var canvas_label: Label
var play_button: Button
var save_button: Button
var undo_button: Button
var redo_button: Button
var work_split: HBoxContainer
var body_split: HBoxContainer
var timeline_scroll: ScrollContainer
var timeline_dock: PanelContainer
var tracks_toggle: Button
var canvas_bar: PanelContainer
var mesh_button: Button
var key_insert_button: Button
var key_remove_button: Button
var physics_toggle: CheckBox
var file_dialog: FileDialog
var confirm
var pending_action: Callable
var file_purpose := ""
var export_kind := ""
var export_icon: Image
var export_companions: Array = []
var building := false
var recent_paths: Array[String] = []

func _ready() -> void:
	if OS.has_feature("desktop_host"):
		get_tree().change_scene_to_file.call_deferred("res://runtime/desktop/pet.tscn")
		return
	inspector_panel = InspectorPanel.new(self)
	get_tree().auto_accept_quit = false
	var verify := "--verify-install" in OS.get_cmdline_user_args()
	var app_dir := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	legacy_data_root = app_dir.path_join("portable_data")
	data_root = legacy_data_root if verify else ProjectSettings.globalize_path("user://editor")
	var data_error := DirAccess.make_dir_recursive_absolute(data_root)
	appearance.setup(self)
	controls = WorkspaceControls.new(theme, flush_field)
	child_entered_tree.connect(func(child: Node) -> void:
		if child is AcceptDialog: appearance.style_dialog(child))
	doc = Templates.make(active_template)
	if not verify:
		read_recent(data_root)
		read_recent(legacy_data_root)
	for path in recent_paths:
		var last := Store.new()
		if last.open_file(path).is_empty():
			doc = last
			active_template = ""
			break
	# 启动时的内容就是基线：默认模板或刚打开的文件都还没有"改动"。
	# 脏标记只由 fingerprint 与基线比较得出，所以撤销回原状会自动变回已保存。
	doc.saved_fingerprint = doc.fingerprint()
	build_ui()
	refresh_all()
	if not verify and get_tree().current_scene == self and DisplayServer.get_name() != "headless":
		get_window().mode = Window.MODE_MAXIMIZED
	confirm.canceled.connect(refresh_library)
	if verify: verify_install.call_deferred()
	if data_error != OK:
		notify("本机存档目录不可写，请使用另存为选择可写目录", true)
	resized.connect(responsive)
	responsive()

func build_ui() -> void:
	WorkspaceLayout.new(self).build()

func responsive() -> void:
	if not is_instance_valid(timeline_scroll): return
	library_panel.custom_minimum_size.x = clampf(roundf(size.x * 0.18), 210, 280)
	inspector_dock.custom_minimum_size.x = clampf(roundf(size.x * 0.225), 268, 334)
	timeline_scroll.custom_minimum_size.y = 106 if size.y < 720 else clampf(roundf(size.y * 0.19), 148, 210)
	update_canvas.call_deferred()

func refresh_all() -> void:
	building = true
	frame = clampi(frame, 0, maxi(0, int(Character.find_action(doc.model, action_id).get("frames", 1)) - 1))
	if not Character.find_part(doc.model, mask_part).has("mask"): mask_part = ""
	if references.find(references.selected).is_empty(): references.selected = ""
	if references.selected.is_empty() and Character.find_part(doc.model, selected).is_empty():
		selected = str(doc.model.parts[0].id) if not doc.model.parts.is_empty() else ""
	if Character.find_action(doc.model, action_id).is_empty():
		action_id = str(doc.model.actions[0].id) if not doc.model.actions.is_empty() else ""
	action_picker.clear()
	for c in doc.model.actions:
		action_picker.add_item(c.name)
		if c.id == action_id: action_picker.select(action_picker.item_count - 1)
	rebuild_tree()
	refresh_library()
	rebuild_inspector()
	update_canvas()
	if mode == 2: game_world.configure(doc.model, doc.textures)
	stored_dirty = doc.dirty()
	update_title()
	building = false

func selected_part() -> Dictionary:
	return Character.find_part(doc.model, selected)

func rebuild_tree() -> void:
	var old := building
	building = true
	layer_panel.reset_rows()
	tree.clear()
	var root := tree.create_item()
	var order := Character.draw_order(doc.model)
	order.reverse()
	var paths := LayerHierarchy.paths(doc.model) if tree.hierarchy else {}
	var groups := {}
	for part in order:
		var parent := LayerHierarchy.display_parent(paths[part.id]) if tree.hierarchy else ""
		if not groups.has(parent): groups[parent] = []
		groups[parent].append(part)
	add_layer_rows(root, "", groups)
	references.append_rows(root)
	layer_panel.apply_filter(layer_panel.filter.text)
	layer_panel.sync()
	building = old
	tree.ensure_cursor_is_visible.call_deferred()

func add_layer_rows(parent_item: TreeItem, parent_id: String, groups: Dictionary) -> void:
	for p: Dictionary in groups.get(parent_id, []):
		var item := tree.create_item(parent_item)
		item.set_text(0, p.name)
		if not str(p.parent).is_empty():
			item.set_tooltip_text(0, "绑定到「%s」" % Character.find_part(doc.model, p.parent).get("name", p.parent))
		if p.has("text_layer"): item.set_icon(0, Icons.get_icon("type", 16))
		if p.get("kind", "part") == "joint": item.set_icon(0, Icons.get_icon("bone", 14))
		item.set_metadata(0, p.id)
		layer_panel.rows[p.id] = item
		if p.id != selected and stage != null and stage.selected_ids.has(p.id):
			item.set_custom_bg_color(0, ThemeKit.SELECT)
		item.set_custom_color(0, ThemeKit.INK if p.visible else ThemeKit.MUTED)
		item.add_button(0, Icons.get_icon("eye" if p.visible else "eye_off", 14, ThemeKit.INK_2 if p.visible else ThemeKit.MUTED),
			0, false, "隐藏部件" if p.visible else "显示部件")
		if p.has("mask"):
			item.add_button(0, Icons.get_icon("mask", 14, ThemeKit.INK if p.id == mask_part else ThemeKit.MUTED),
				1, false, "返回图层像素" if p.id == mask_part else "编辑图层蒙版")
		var locked: bool = p.get("locked", false)
		item.set_meta("locked", locked)
		item.add_button(0, Icons.get_icon("lock" if locked else "unlock", 14, ThemeKit.INK if locked else ThemeKit.MUTED),
			2, false, "解锁图层" if locked else "锁定图层")
		if p.id == selected: item.select(0)
		add_layer_rows(item, p.id, groups)

func move_layer(source: String, target: String, above: bool) -> void:
	var part := Character.find_part(doc.model, source)
	var other := Character.find_part(doc.model, target)
	if part.is_empty() or other.is_empty() or source == target or part.get("locked", false): return
	edit("调整图层顺序", func() -> void: place_layer(part, other, above))
	select_part(source)

func bind_layer(id: String, parent: String) -> void:
	var part := Character.find_part(doc.model, id)
	if part.is_empty() or part.parent == parent or part.get("locked", false) or not references.find(parent).is_empty(): return
	if not LayerHierarchy.can_attach(LayerHierarchy.paths(doc.model), id, parent):
		notify("无法绑定到该图层。新绑定最多三层，且不能形成循环。", true)
		rebuild_inspector.call_deferred()
		return
	edit("修改父图层", func() -> void: Character.reparent(doc.model, id, parent))
	select_part(id)

func show_layer_menu(id: String, at: Vector2) -> void:
	if not references.find(id).is_empty():
		references.show_menu(id, at)
		return
	var part := Character.find_part(doc.model, id)
	if part.is_empty(): return
	var menu := PopupMenu.new()
	menu.theme = theme
	if part.get("locked", false):
		menu.add_item("解锁图层", 5)
		menu.id_pressed.connect(func(_choice: int) -> void: toggle_layer_lock.call_deferred(id))
		menu.popup_hide.connect(menu.queue_free)
		add_child(menu)
		menu.position = Vector2i(at)
		menu.popup()
		return
	menu.add_item("重命名", 0)
	menu.add_item("图层样式…", 1)
	menu.set_item_disabled(1, part.get("kind", "part") == "joint")
	menu.add_item("调整画布大小…", 2)
	menu.set_item_disabled(2, part.get("kind", "part") == "joint")
	if part.get("kind", "part") != "joint":
		menu.add_item("编辑蒙版" if part.has("mask") else "添加蒙版", 3)
		if part.has("mask"): menu.add_item("删除蒙版", 4)
	menu.add_item("锁定图层", 5)
	menu.add_separator()
	var parents := PopupMenu.new()
	parents.name = "Parents"
	menu.add_child(parents)
	menu.add_submenu_item("父图层", "Parents")
	parents.add_item("设为顶层")
	parents.set_item_metadata(0, "")
	parents.set_item_disabled(0, str(part.parent).is_empty())
	var paths := LayerHierarchy.paths(doc.model)
	for candidate in Character.draw_order(doc.model):
		if not LayerHierarchy.can_attach(paths, id, candidate.id) and candidate.id != part.parent: continue
		parents.add_item(str(candidate.name))
		var index := parents.item_count - 1
		parents.set_item_metadata(index, candidate.id)
		parents.set_item_disabled(index, candidate.id == part.parent)
	parents.index_pressed.connect(func(index: int) -> void: bind_layer.call_deferred(id, str(parents.get_item_metadata(index))))
	menu.id_pressed.connect(func(choice: int) -> void:
		if choice == 0: rename_layer.call_deferred(id)
		elif choice == 1: show_layer_style.call_deferred(id)
		elif choice == 2: resize_layer_canvas.call_deferred(id)
		elif choice == 3: edit_layer_mask.call_deferred(id)
		elif choice == 4: remove_layer_mask.call_deferred(id)
		elif choice == 5: toggle_layer_lock.call_deferred(id))
	menu.popup_hide.connect(menu.queue_free)
	add_child(menu)
	menu.position = Vector2i(at)
	menu.popup()

func rename_layer(id: String) -> void:
	if not references.find(id).is_empty():
		references.select(id)
		return
	var part := Character.find_part(doc.model, id)
	if part.is_empty() or part.get("locked", false): return
	if part.get("kind", "part") != "joint":
		show_layer_style(id)
		return
	flush_field()
	var dialog := ConfirmationDialog.new()
	dialog.theme = theme
	dialog.title = "重命名图层"
	dialog.ok_button_text = "重命名"
	dialog.cancel_button_text = "取消"
	var field := LineEdit.new()
	field.text = part.name
	field.custom_minimum_size.x = 300
	dialog.add_child(field)
	dialog.register_text_enter(field)
	field.text_changed.connect(func(value: String) -> void: dialog.get_ok_button().disabled = value.strip_edges().is_empty())
	dialog.confirmed.connect(func() -> void:
		var new_name := field.text.strip_edges()
		if not new_name.is_empty() and new_name != part.name:
			edit("重命名图层", func() -> void: part.name = new_name)
			rebuild_tree()
			rebuild_inspector()
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()
	field.grab_focus()
	field.select_all()

func show_layer_style(id: String) -> void:
	var part := Character.find_part(doc.model, id)
	if part.is_empty() or part.get("kind", "part") == "joint" or part.get("locked", false): return
	flush_field()
	select_part(id)
	var dialog := LayerStyleDialog.new()
	dialog.setup(self, part)
	add_child(dialog)
	dialog.popup_centered(Vector2i(396, 0))

func resize_layer_canvas(id: String) -> void:
	select_part(id)
	resize_dialog()

func edit_layer_mask(id: String) -> void:
	var part := Character.find_part(doc.model, id)
	if part.is_empty() or part.get("kind", "part") == "joint" or part.get("locked", false): return
	var art: Image = doc.images.get(part.asset)
	if art == null: return
	if not part.has("mask"):
		edit("添加图层蒙版", func() -> void:
			part.mask = "assets/%s.png" % Character.uid("mask")
			var mask := Image.create_empty(art.get_width(), art.get_height(), false, Image.FORMAT_RGBA8)
			mask.fill(Color.WHITE)
			doc.images[part.mask] = mask
			doc.textures[part.mask] = ImageTexture.create_from_image(mask))
	mask_part = id
	select_part(id)
	set_mode(1)
	pixel.set_tool("pencil")

func toggle_layer_mask(id: String) -> void:
	if mask_part == id and mode == 1:
		mask_part = ""
		select_part(id)
	else:
		edit_layer_mask(id)

func remove_layer_mask(id: String) -> void:
	var part := Character.find_part(doc.model, id)
	if not part.has("mask") or part.get("locked", false): return
	if mask_part == id: mask_part = ""
	edit("删除图层蒙版", func() -> void:
		var mask: String = part.mask
		part.erase("mask")
		doc.images.erase(mask)
		doc.textures.erase(mask))
	rebuild_tree()
	rebuild_inspector()

func toggle_layer_lock(id: String) -> void:
	var part := Character.find_part(doc.model, id)
	if part.is_empty(): return
	flush_field()
	var locked: bool = not part.get("locked", false)
	if mask_part == id and locked: mask_part = ""
	edit("锁定图层" if locked else "解锁图层", func() -> void:
		if locked: part.locked = true
		else: part.erase("locked"))
	rebuild_tree()
	rebuild_inspector()

func place_layer(part: Dictionary, relative: Dictionary, above: bool = true) -> void:
	var order := Character.draw_order(doc.model)
	order.erase(part)
	var index := order.find(relative)
	order.insert(order.size() if index < 0 else index + int(above), part)
	for i in order.size(): order[i].z = i

func refresh_library() -> void:
	library_picker.clear()
	library_picker.add_separator("内置模板")
	var active_index := -1
	for kind in LIBRARY_TEMPLATES:
		var index := library_picker.item_count
		library_picker.add_item(LIBRARY_TEMPLATES[kind])
		library_picker.set_item_metadata(index, StringName(kind))
		if doc.path.is_empty() and active_template == kind: active_index = index

	var current_path: String = "" if doc.path.is_empty() else doc.path.path_join("character.rigpop.json")
	var project_paths := recent_paths.duplicate()
	if not current_path.is_empty() and not project_paths.has(current_path): project_paths.push_front(current_path)
	for directory: String in [data_root, legacy_data_root]:
		if not DirAccess.dir_exists_absolute(directory): continue
		for folder in DirAccess.get_directories_at(directory):
			var project := directory.path_join(folder)
			for member in PetProjectImport.member_files(project):
				if not project_paths.has(member): project_paths.append(member)
			var path := project.path_join("character.rigpop.json")
			if FileAccess.file_exists(path) and not project_paths.has(path): project_paths.append(path)

	var has_project_section := false
	if current_path.is_empty() and active_index < 0:
		library_picker.add_separator("本机工程")
		has_project_section = true
		active_index = library_picker.item_count
		library_picker.add_item(doc.model.name)
	for path: String in project_paths:
		var is_current := path == current_path
		if not is_current and not FileAccess.file_exists(path): continue
		var model = doc.model if is_current else JSON.parse_string(FileAccess.get_file_as_string(path))
		if not model is Dictionary: continue
		if not has_project_section:
			library_picker.add_separator("本机工程")
			has_project_section = true
		var index := library_picker.item_count
		library_picker.add_item(str(model.get("name", path.get_base_dir().get_file())))
		library_picker.set_item_metadata(index, path)
		if is_current: active_index = index
	library_picker.select(active_index)

func select_library_item(index: int) -> void:
	var entry: Variant = library_picker.get_item_metadata(index)
	flush_field()
	if entry is StringName:
		guard(func() -> void: new_character(String(entry)))
	elif entry is String:
		guard(func() -> void: load_project(entry))

func open_library_folder() -> void:
	if OS.shell_open(data_root) != OK:
		notify("无法打开本机存档目录：" + data_root, true)

func select_part(id: String) -> void:
	if not references.find(id).is_empty():
		references.select(id)
		return
	select_parts(PackedStringArray() if id.is_empty() else PackedStringArray([id]))

func select_parts(ids: PackedStringArray) -> void:
	references.selected = ""
	stage.selected_ids = ids
	if not ids.has(selected): selected = ids[0] if not ids.is_empty() else ""
	if mask_part != selected: mask_part = ""
	rebuild_tree()
	rebuild_inspector()
	update_canvas()

func select_layer_pixels(id: String) -> void:
	if mode != 1 or Character.find_part(doc.model, id).is_empty(): return
	flush_field()
	select_part(id)
	pixel.select_opaque()

func set_mode(value: int) -> void:
	if value != 1: pixel.cancel_transform()
	if value != mode: game_keyboard = false
	mode = value
	if mode != 1 and not references.selected.is_empty():
		references.selected = ""
		selected = str(doc.model.parts[0].id) if not doc.model.parts.is_empty() else ""
		rebuild_tree()
	playing = false
	if game_world != null:
		game_world.configure(doc.model, doc.textures)
		game_world.enabled = false
		game_world.clear_input()
	update_canvas()
	rebuild_inspector()

func update_canvas(preserve_motion: bool = false) -> void:
	if stage.view == null: return
	inspector_panel.pose_panel.cancel()
	layer_panel.sync()
	stage.visible = mode in [0, 3]
	pixel.visible = mode == 1
	game_container.visible = mode == 2
	canvas_bar.visible = mode != 2
	timeline_dock.visible = mode != 2
	tracks_toggle.disabled = mode == 2
	physics_toggle.visible = mode != 1
	mesh_button.set_pressed_no_signal(stage.mesh_mode)
	key_edit_button.visible = mode == 0 or (mode == 1 and pixel.tool == "move")
	key_edit_button.text = "移动写入关键帧" if mode == 1 else "编辑关键帧"
	key_insert_button.visible = mode in [0, 1]
	key_remove_button.visible = key_insert_button.visible
	canvas_tool_rail.visible = mode != 2
	stage_tools.visible = mode in [0, 3]
	rig_canvas_tools.visible = stage.visible
	paint_background_controls.visible = pixel.visible
	pixel_tools.visible = mode == 1
	tree.select_alpha = mode == 1
	onion_tools.visible = mode == 1
	rig_onion_button.visible = mode == 0
	add_joint_button.visible = mode == 0
	for i in 4: mode_buttons[i].button_pressed = mode == i
	stage.selected = selected
	stage.update_view(doc.model, doc.textures, action_id, frame, preserve_motion or playing)
	if mode == 1:
		update_paint_board()
		update_paint_label()
	else:
		update_stage_label()
	timeline.model = doc.model
	timeline.clip = Character.find_action(doc.model, action_id)
	if timeline.frame != frame: timeline.reveal_frame.call_deferred(timeline_scroll)
	timeline.frame = frame
	timeline.selected = selected
	key_edit_button.disabled = selected.is_empty() or not references.selected.is_empty() or layer_locked(selected)
	key_insert_button.disabled = key_edit_button.disabled or timeline.clip.is_empty()
	key_remove_button.disabled = key_insert_button.disabled or playing or not timeline.has_key_at(selected, frame)
	key_remove_button.tooltip_text = "删除「%s」第 %d 帧关键帧  Delete" % [selected_part().get("name", ""), frame + 1] if not key_remove_button.disabled else "当前帧没有可删除的关键帧"
	timeline.update_extent()
	frame_label.text = "第 %d 帧" % (frame + 1)
	play_button.icon = Icons.get_icon("pause" if playing else "play", 17)
	play_button.text = "暂停动作" if playing else "播放动作"

func current_asset(p: Dictionary) -> String:
	return str(Character.pose(Character.find_action(doc.model, action_id), p.id, frame).get("asset", p.asset))

func update_paint_board(keep_selection: bool = false) -> void:
	var clip := Character.find_action(doc.model, action_id)
	var part := Character.find_part(doc.model, selected)
	pixel.mask_paint = mask_part == selected and part.has("mask")
	var asset := paint_asset(part) if not part.is_empty() else ""
	var editable: bool = not part.is_empty() and not part.get("locked", false) and part.get("kind", "part") != "joint" and Character.visible_with_parent(doc.model, part, clip, frame)
	pixel.transform_can_expand = not geometry_uses_canvas(part)
	pixel.source_images = doc.images
	pixel.set_board(doc.get_instance_id(), doc.model, doc.textures, stage.bounds,
		action_id, frame, part, doc.images.get(asset) if editable else null, keep_selection)
	pixel.set_references(references.items(), doc.reference_art, references.find(references.selected))
	pixel.update_onion(playing)

func paint_asset(part: Dictionary) -> String:
	return str(part.mask) if mask_part == part.id and part.has("mask") else current_asset(part)

func update_stage_label() -> void:
	if mode not in [0, 3]: return
	var part := selected_part()
	var img: Image = doc.images.get(current_asset(part)) if not part.is_empty() else null
	var dims := "%d × %d px   ·   " % [img.get_width(), img.get_height()] if img != null else ""
	canvas_label.text = "%s%d%%" % [dims, roundi(stage.zoom * 100)]
	canvas_label.tooltip_text = canvas_label.text

func update_paint_label() -> void:
	if mode != 1: return
	var part := Character.find_part(doc.model, selected)
	var reference := references.find(references.selected)
	var name_text := str(part.get("name", "未选择图层"))
	if not reference.is_empty(): name_text = "参考 · " + str(reference.name)
	if pixel.mask_paint: name_text += " · 蒙版"
	if pixel.image != null: name_text += " · %d × %d px" % [pixel.image.get_width(), pixel.image.get_height()]
	if part.get("locked", false): name_text += " · 已锁定"
	elif pixel.image == null and not part.is_empty(): name_text += " · 不可绘制"
	canvas_label.text = "%d%%  ·  %s" % [roundi(pixel.zoom * 100), name_text]
	canvas_label.tooltip_text = name_text

func refresh_pixel_stroke() -> void:
	var part := Character.find_part(doc.model, selected)
	if part.is_empty(): return
	var asset := paint_asset(part)
	var texture: ImageTexture = pixel.texture
	doc.textures[asset] = texture
	pixel.board.invalidate_art(texture)
	stored_dirty = true

func finish_pixel_stroke() -> void:
	var part := Character.find_part(doc.model, selected)
	if not part.is_empty() and pixel.image != null:
		doc.textures[paint_asset(part)] = ImageTexture.create_from_image(pixel.image)
	commit_change("像素笔画")

func seek(value: int) -> void:
	if frame == value and not playing and stage.view.action_id == action_id: return
	playing = false
	frame = value
	clock = float(frame) / maxf(1, float(Character.find_action(doc.model, action_id).get("fps", 8)))
	update_canvas()
	rebuild_inspector()

func toggle_play() -> void:
	pixel.cancel_transform()
	var clip := Character.find_action(doc.model, action_id)
	if clip.is_empty(): return
	playing = not playing
	if playing:
		if not clip.loop and frame >= int(clip.frames) - 1: frame = 0
		stage.path_editing = false
		stage.clear_preview()
		stage.view.secondary.reset()
	clock = float(frame) / maxf(1, float(clip.fps))
	update_canvas()
	rebuild_inspector()

func set_playback_physics(value: bool) -> void:
	playback_physics = value
	stage.view.secondary.reset()
	stage.view.refresh_effects()
	stage.queue_redraw()

func _process(delta: float) -> void:
	if doc == null: return
	if desktop_pid > 0 and not OS.is_process_running(desktop_pid):
		desktop_pid = -1
		update_desktop_buttons()
	if playing:
		var clip := Character.find_action(doc.model, action_id)
		if not clip.is_empty():
			clock += delta * playback_rate
			var next := int(clock * float(clip.fps))
			if next >= int(clip.frames) and not clip.loop:
				playing = false
				next = int(clip.frames) - 1
			else: next %= int(clip.frames)
			if next != frame or not playing:
				frame = next
				update_canvas(playing)
				if not playing: rebuild_inspector()
			if playing and stage.visible:
				stage.view.frame = fposmod(clock * float(clip.fps), float(clip.frames))
				if playback_physics: stage.view.refresh_motion(delta, Vector2.ZERO)
				else: stage.view.refresh_effects()
				stage.queue_redraw()
	if game_world != null:
		game_world.enabled = mode == 2 and game_keyboard and game_container.has_focus() and not is_instance_valid(bindings_dialog)

func begin_change() -> void:
	before = doc.snapshot()
	drag_remainders.clear()

func begin_pixel_stroke() -> void:
	playing = false
	begin_change()
	if pixel.mask_paint or not pixel_frame_edit: return
	var asset := prepare_frame_image()
	if not asset.is_empty() and pixel.image != doc.images[asset]:
		doc.textures[asset] = ImageTexture.create_from_image(doc.images[asset])
		update_paint_board(true)

func commit_change(text: String) -> void:
	if before.is_empty(): return
	if before.model != doc.model or before.art != doc.snapshot().art or before.sources != doc.sources:
		history.push(before, text)
	before = {}
	stored_dirty = doc.dirty()
	update_title()
	update_canvas()

func edit(text: String, callback: Callable) -> void:
	begin_change()
	callback.call()
	commit_change(text)

func update_title() -> void:
	title_label.text = doc.model.name
	title_label.custom_minimum_size.x = 0
	title_label.tooltip_text = str(doc.model.name) + (" · 未保存" if stored_dirty else "")
	dirty_dot.tooltip_text = "未保存"
	save_button.tooltip_text = ("有未保存的修改 · " if stored_dirty else "") + "保存  Ctrl+S · 另存为  Ctrl+Shift+S"
	if dirty_dot != null: dirty_dot.visible = stored_dirty
	get_window().title = "RigPop · %s%s" % [doc.model.name, " *" if stored_dirty else ""]
	undo_button.disabled = history.undo_stack.is_empty()
	redo_button.disabled = history.redo_stack.is_empty()

func undo() -> void:
	pixel.cancel_transform()
	var state := history.undo(doc.snapshot())
	if not state.is_empty():
		doc.restore(state)
		refresh_all()
		notify("已撤销")

func redo() -> void:
	pixel.cancel_transform()
	var state := history.redo(doc.snapshot())
	if not state.is_empty():
		doc.restore(state)
		refresh_all()
		notify("已重做")

func drag_part(id: String, offset: Vector2) -> void:
	var clip := Character.find_action(doc.model, action_id)
	var transforms := Character.transforms(doc.model, clip, frame)
	var ids: PackedStringArray = stage.selected_ids if stage.selected_ids.has(id) else PackedStringArray([id])
	for member in ids:
		var part := Character.find_part(doc.model, member)
		if not part.is_empty() and not has_selected_parent(part, ids):
			move_part(part, offset, transforms, clip)
	update_canvas()

func drag_paint_layer(offset: Vector2) -> void:
	var reference := references.find(references.selected)
	if not reference.is_empty():
		var position := (Character.vec(reference.position) + offset).clamp(Vector2.ONE * -32768, Vector2.ONE * 32768)
		reference.position = [position.x, position.y]
		pixel.queue_redraw()
		return
	var part := Character.find_part(doc.model, selected)
	if part.is_empty(): return
	var clip := Character.find_action(doc.model, action_id)
	move_part(part, offset, Character.transforms(doc.model, clip, frame), clip)
	update_paint_board(true)

func scale_paint_reference(width: float) -> void:
	var reference := references.find(references.selected)
	if reference.is_empty(): return
	reference.width = clampf(width, 0.001, 32768.0)
	pixel.queue_redraw()

func layer_locked(id: String) -> bool:
	return bool(Character.find_part(doc.model, id).get("locked", false))

func has_selected_parent(part: Dictionary, ids: PackedStringArray) -> bool:
	var parent := str(part.parent)
	while not parent.is_empty():
		if ids.has(parent): return true
		parent = str(Character.find_part(doc.model, parent).get("parent", ""))
	return false

func move_part(p: Dictionary, offset: Vector2, transforms: Dictionary, clip: Dictionary) -> void:
	if p.get("locked", false): return
	if transforms.has(p.parent):
		var parent: Transform2D = transforms[p.parent]
		offset = parent.basis_xform_inv(offset)
	var snap_pixels: bool = stage.view.pixel_grid_enabled()
	if snap_pixels:
		offset += drag_remainders.get(p.id, Vector2.ZERO)
		drag_remainders[p.id] = offset - offset.round()
		offset = offset.round()
	if key_edit and not clip.is_empty():
		var pose := Character.pose(clip, p.id, frame)
		var position := Character.vec(pose.get("position", [0, 0])) + offset
		if snap_pixels: position = position.round()
		pose.position = [position.x, position.y]
		Character.set_key(clip, p.id, frame, pose)
	else:
		var position := Character.vec(p.position) + offset
		if snap_pixels: position = position.round()
		p.position = [position.x, position.y]

func rotate_part(id: String, delta: float) -> void:
	var part := Character.find_part(doc.model, id)
	var initial := Character.find_part(before.get("model", {}), id)
	if part.is_empty() or initial.is_empty() or part.get("locked", false): return
	var clip := Character.find_action(doc.model, action_id)
	if key_edit and not clip.is_empty():
		var old_clip := Character.find_action(before.model, action_id)
		var pose := Character.pose(old_clip, id, frame)
		write_rotation_key(clip, id, pose, float(pose.get("rotation", 0.0)) + delta, absf(delta) > 180.0)
	else:
		part.rotation = float(initial.rotation) + delta
	update_canvas()

func write_rotation_key(clip: Dictionary, id: String, pose: Dictionary, angle: float, spin: bool = false) -> void:
	pose.rotation = angle
	pose.erase("rotation_spin")
	if spin or absf(angle) > 180.0: pose.rotation_spin = true
	Character.set_key(clip, id, frame, pose)

func align_rotation_to_path(part: Dictionary) -> void:
	var image: Image = doc.images.get(current_asset(part))
	if image == null or not part.get("spring", {}).has("path"): return
	var root := Character.vec(part.spring.path[0]) * Vector2(image.get_size()) - Character.vec(part.pivot)
	edit("旋转圆心对齐轨迹根部", func() -> void:
		move_rotation_pivot(part.id, root - Character.rotation_pivot(part)))
	rebuild_inspector.call_deferred()

func move_rotation_pivot(id: String, offset: Vector2) -> void:
	var part := Character.find_part(doc.model, id)
	var initial := Character.find_part(before.get("model", {}), id)
	if part.is_empty() or initial.is_empty() or part.get("locked", false): return
	if stage.view.pixel_grid_enabled(): offset = offset.round()
	if offset.is_zero_approx() and not initial.has("rotation_pivot") and not initial.has("rotation_anchor"):
		part.erase("rotation_pivot")
		part.erase("rotation_anchor")
	else:
		var pose := Character.pose(Character.find_action(before.model, action_id), id, frame)
		var angle := Character.rotation_radians(initial, pose)
		var pivot := Character.rotation_pivot(initial) + offset
		var anchor := Character.rotation_anchor(initial) + offset.rotated(angle)
		part.rotation_pivot = [pivot.x, pivot.y]
		part.rotation_anchor = [anchor.x, anchor.y]
	update_canvas()

func duplicate_drag_layer(id: String) -> void:
	var part := Character.find_part(doc.model, id)
	if part.is_empty() or part.get("locked", false) or doc.model.parts.size() >= 256: return
	var copy := part.duplicate(true)
	copy.id = Character.uid("part")
	copy.name += " 副本"
	var assets := {}
	copy.asset = duplicate_layer_asset(copy.id, part.asset, assets)
	if part.has("mask"): copy.mask = duplicate_layer_asset(copy.id, part.mask, assets)
	for clip in doc.model.actions:
		if not clip.tracks.has(id): continue
		var keys: Array = clip.tracks[id].duplicate(true)
		for key in keys:
			if key.has("asset"): key.asset = duplicate_layer_asset(copy.id, key.asset, assets)
		clip.tracks[copy.id] = keys
	doc.model.parts.append(copy)
	place_layer(copy, part)
	doc.refresh_textures()
	select_part(copy.id)

func duplicate_layer_asset(id: String, asset: String, assets: Dictionary) -> String:
	if not assets.has(asset):
		var path := "assets/%s_%d.png" % [id, assets.size()]
		assets[asset] = path
		doc.images[path] = doc.images[asset].duplicate()
	return assets[asset]

func insert_key() -> void:
	if selected.is_empty() or layer_locked(selected): return
	var clip := Character.find_action(doc.model, action_id)
	if clip.is_empty(): return
	edit("插入关键帧", func() -> void: Character.set_key(clip, selected, frame, Character.pose(clip, selected, frame)))
	rebuild_inspector.call_deferred()
	notify("已在第 %d 帧插入关键帧" % (frame + 1))

func move_key(id: String, source: int, destination: int) -> void:
	if layer_locked(id): return
	var clip := Character.find_action(doc.model, action_id)
	if clip.is_empty() or source == destination or destination < 0 or destination >= int(clip.frames): return
	var keys: Array = clip.get("tracks", {}).get(id, [])
	var original := {}
	var occupied := {}
	for key in keys:
		if int(key.frame) == source: original = key.duplicate(true)
		if int(key.frame) == destination: occupied = key.duplicate(true)
	if original.is_empty(): return
	edit("移动关键帧", func() -> void:
		for i in range(keys.size() - 1, -1, -1):
			if int(keys[i].frame) in [source, destination]: keys.remove_at(i)
		Character.set_key(clip, id, destination, original)
		if not occupied.is_empty(): Character.set_key(clip, id, source, occupied))
	frame = destination
	selected = id
	playing = false
	refresh_all()

func set_zoom(amount: int) -> void:
	if mode == 1: pixel.zoom_at(pixel.size * 0.5, amount)
	else:
		stage.auto_fit = false
		stage.step_zoom(amount)
	update_canvas()

func notify(text: String, error: bool = false) -> void:
	status.text = text
	status.tooltip_text = text
	status.add_theme_color_override("font_color", ThemeKit.SIGNAL if error else ThemeKit.MUTED)
	if error:
		var dialog := AcceptDialog.new()
		dialog.title = "操作未完成"
		dialog.dialog_text = text
		add_child(dialog)
		dialog.ok_button_text = "知道了"
		dialog.dialog_autowrap = true
		dialog.popup_centered(Vector2i(420, 126))
		dialog.confirmed.connect(dialog.queue_free)
		dialog.canceled.connect(dialog.queue_free)

func guard(callback: Callable) -> void:
	if doc.dirty():
		pending_action = callback
		confirm.open()
	else: callback.call()

func save_project() -> void:
	flush_field()
	var directory: String = doc.path if not doc.path.is_empty() else data_root.path_join(doc.model.id)
	var error: String = doc.save_to(directory)
	if not error.is_empty(): notify(error, true); return
	stored_dirty = false
	remember_project()
	update_title()
	refresh_library()
	notify("已保存  ·  " + directory)

func open_project() -> void:
	file_purpose = "open"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.json ; RigPop 工程"])
	file_dialog.title = "打开角色工程"
	file_dialog.current_dir = data_root
	file_dialog.popup_centered()

func choose_pet_project() -> void:
	file_purpose = "pet_project"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["manifest.json, *.rigpop.json ; RigPop 桌宠包或角色工程"])
	file_dialog.title = "导入桌宠工程 · 选择 Manifest 或角色 JSON"
	file_dialog.popup_centered()

func import_pet_project(path: String) -> void:
	var result := PetProjectImport.import_to(path, data_root)
	if not result.error.is_empty():
		notify(result.error, true)
		return
	load_project(result.path)
	notify("已导入 %d 个可编辑角色到本机工程" % result.count)

func load_project(path: String) -> void:
	var next := Store.new()
	var error := next.open_file(path)
	if not error.is_empty():
		refresh_library()
		notify(error, true)
		return
	doc = next
	references.selected = ""
	mask_part = ""
	game_keyboard = false
	game_motion_action = ""
	active_template = ""
	remember_project()
	history = History.new()
	frame = 0
	playing = false
	refresh_all()
	notify("已打开  ·  " + path)

func file_selected(path: String) -> void:
	if file_purpose == "open": guard(func() -> void: load_project(path))
	elif file_purpose == "image": asset_import.accept_image(path)
	elif file_purpose == "reference": references.import_file(path)
	elif file_purpose == "replace": replace_image(path)
	elif file_purpose == "frame_image": replace_image(path, true)
	elif file_purpose == "psd": asset_import.accept_psd(path)
	elif file_purpose == "psd_layers": asset_import.accept_psd(path, true)
	elif file_purpose == "pet_project": guard(func() -> void: import_pet_project(path))

func show_new() -> void:
	flush_field()
	var dialog := NewCharacterDialog.new()
	dialog.theme = theme
	dialog.setup(controls, LIBRARY_TEMPLATES)
	dialog.create_requested.connect(func(kind: String, character_name: String, canvas_size: Vector2i) -> void:
		if kind == "desktop":
			show_new_desktop_pet.call_deferred(character_name)
		else:
			guard.call_deferred(new_character.bind(kind, character_name, canvas_size)))
	dialog.psd_requested.connect(func() -> void: guard.call_deferred(asset_import.import_psd))
	add_child(dialog)
	dialog.popup_centered(Vector2i(430, 0))
	dialog.title_field.grab_focus()

func show_new_desktop_pet(character_name: String = "") -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "新建火柴人桌宠"
	dialog.ok_button_text = "创建"
	dialog.cancel_button_text = "取消"
	var list := VBoxContainer.new()
	dialog.add_child(list)
	var boxes := {}
	for kind in DesktopProfiles.LABELS:
		var option := CheckBox.new()
		option.text = DesktopProfiles.LABELS[kind]
		option.button_pressed = kind == "normal"
		boxes[kind] = option
		list.add_child(option)
		option.toggled.connect(func(_value: bool) -> void:
			dialog.get_ok_button().disabled = not boxes.values().any(func(box: CheckBox) -> bool: return box.button_pressed))
	dialog.confirmed.connect(func() -> void:
		var items := []
		for kind in boxes:
			if boxes[kind].button_pressed: items.append(DesktopProfiles.profile(kind))
		dialog.queue_free()
		guard(func() -> void:
			new_character("oc", character_name)
			edit("绑定桌宠配置", func() -> void: doc.model.modules[DesktopProfiles.MODULE] = {"items": items, "active": 0})
			set_mode(3)))
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(360, 252))

func show_desktop_profiles() -> void:
	var dialog := DesktopProfilesDialog.new()
	dialog.setup(doc.model)
	dialog.saved.connect(func(settings: Dictionary) -> void:
		edit("修改桌宠配置", func() -> void: doc.model.modules[DesktopProfiles.MODULE] = settings))
	add_child(dialog)
	dialog.popup_centered(Vector2i(568, 360))

func new_character(kind: String, character_name: String = "", canvas_size := Vector2i.ZERO) -> void:
	references.selected = ""
	mask_part = ""
	game_keyboard = false
	game_motion_action = ""
	var paint_blank := kind == "empty" and canvas_size != Vector2i.ZERO
	if paint_blank:
		doc = Templates.make_blank(character_name, canvas_size)
		pixel_frame_edit = false
	else:
		doc = Templates.make(kind)
		if not character_name.is_empty(): doc.model.name = character_name
	active_template = kind if character_name.is_empty() and LIBRARY_TEMPLATES.has(kind) else ""
	if not active_template.is_empty(): doc.saved_fingerprint = doc.fingerprint()
	history = History.new()
	playing = false
	frame = 0
	action_id = "idle"
	refresh_all()
	if paint_blank:
		set_mode(1)
		pixel.set_tool("pencil")

func duplicate_character() -> void:
	active_template = ""
	doc.model.id = Character.uid("character")
	doc.model.name += " 副本"
	doc.path = ""
	doc.saved_fingerprint = ""
	history = History.new()
	refresh_all()
	notify("已建立独立副本")

func show_text_layer(edit_current := false) -> void:
	var part := selected_part() if edit_current else {}
	if not edit_current and doc.model.parts.size() >= 256:
		notify("图层数量已达上限", true)
		return
	if edit_current and (not part.has("text_layer") or part.get("locked", false)): return
	if edit_current and geometry_uses_canvas(part):
		notify("文字层带有蒙版、网格或物理分段。请先移除这些约束，或新建文字图层。", true)
		return
	playing = false
	update_canvas()
	var dialog := preload("res://editor/text_layer_dialog.gd").new()
	dialog.setup(self, part)
	add_child(dialog)
	dialog.popup_centered()
	dialog.content.grab_focus()
	dialog.content.select_all()

func add_part() -> void:
	var id := Character.uid("part")
	var paths := LayerHierarchy.paths(doc.model)
	var parent := LayerHierarchy.display_parent(paths.get(selected, PackedStringArray()))
	var reference := Character.find_part(doc.model, selected)
	var used_names := {}
	for p in doc.model.parts: used_names[p.name] = true
	var number := 1
	while used_names.has("图层 %d" % number): number += 1
	var extent := Vector2i(16, 16)
	var anchor := Vector2(8, 8)
	var world := Transform2D.IDENTITY
	var transforms := Character.transforms(doc.model, {}, 0)
	for p in [reference] + doc.model.parts:
		var image: Image = doc.images.get(p.get("asset", ""))
		if image != null and p.get("kind", "part") != "joint":
			extent = image.get_size()
			anchor = Character.vec(p.pivot)
			world = transforms.get(p.id, Transform2D.IDENTITY)
			break
	var basis: Transform2D = transforms.get(parent, Transform2D.IDENTITY)
	var local := basis.affine_inverse() * world
	var same_parent: bool = reference.has("asset") and doc.images.has(reference.asset) and reference.parent == parent and reference.get("kind", "part") != "joint"
	edit("新建图层", func() -> void:
		var p := Character.part(id, "图层 %d" % number, parent, [local.origin.x, local.origin.y], [anchor.x, anchor.y], 0)
		p.rotation = rad_to_deg(local.get_rotation())
		if same_parent:
			p.position = reference.position.duplicate()
			p.rotation = reference.rotation
			for field in ["rotation_pivot", "rotation_anchor"]:
				if reference.has(field): p[field] = reference[field].duplicate()
		doc.model.parts.append(p)
		place_layer(p, reference, false)
		doc.images[p.asset] = Image.create_empty(extent.x, extent.y, false, Image.FORMAT_RGBA8)
		doc.refresh_textures())
	select_part(id)
	notify("已创建空白图层 · " + selected_part().name)

func delete_part() -> void:
	if not references.selected.is_empty():
		references.remove(references.selected)
		return
	var p := Character.find_part(doc.model, selected)
	if p.is_empty() or p.get("locked", false): return
	edit("删除部件", func() -> void:
		for child in doc.model.parts:
			if child.parent == selected: Character.reparent(doc.model, child.id, p.parent)
			if child.get("mesh", {}).get("target", "") == selected:
				child.mesh.target = ""
				child.mesh.pins = {}
				child.mesh.erase("weights")
		doc.model.parts.erase(p)
		for clip in doc.model.actions:
			clip.tracks.erase(selected)
			for cue in clip.get("effects", []):
				if cue.get("part", "") == selected: cue.part = "")
	refresh_all()

func add_joint() -> void:
	var id := Character.uid("joint")
	edit("添加关节", func() -> void:
		var p := Character.joint(id, "新关节", selected, [0, -8] if not selected.is_empty() else [0, 0])
		doc.model.parts.append(p)
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.TRANSPARENT)
		doc.images[p.asset] = img
		doc.refresh_textures())
	stage.bones = true
	select_part(id)

func add_action() -> void:
	var clip := Character.action(Character.uid("action"), "新动作")
	edit("新增动作", func() -> void: doc.model.actions.append(clip))
	action_id = clip.id
	frame = 0
	refresh_all()

func duplicate_action() -> void:
	var clip := Character.find_action(doc.model, action_id).duplicate(true)
	if clip.is_empty(): return
	clip.id = Character.uid("action")
	clip.name += " 副本"
	edit("复制动作", func() -> void: doc.model.actions.append(clip))
	action_id = clip.id
	refresh_all()

func delete_action() -> void:
	if doc.model.actions.size() <= 1:
		notify("至少保留一个动作")
		return
	edit("删除动作", func() -> void:
		doc.model.actions.erase(Character.find_action(doc.model, action_id))
		for i in range(doc.model.bindings.size() - 1, -1, -1):
			if doc.model.bindings[i].command == action_id: doc.model.bindings.remove_at(i))
	frame = 0
	refresh_all()

func show_presets() -> void:
	var rig := Rig.detect(doc.model)
	if rig.is_empty():
		notify("请先在角色属性中指定骨骼模板", true)
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "预设动作库 · " + Rig.rig_name(rig)
	dialog.ok_button_text = "添加到时间轴"
	dialog.cancel_button_text = "取消"
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(400, 320)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dialog.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	var clips: Array = []
	for preset in Presets.for_rig(rig):
		var clip := Templates.apply_preset(doc.model, str(preset))
		if not clip.is_empty(): clips.append(clip)
	clips.append_array(PresetStore.load_clips(data_root.path_join("presets"), doc.model))
	if legacy_data_root != data_root:
		clips.append_array(PresetStore.load_clips(legacy_data_root.path_join("presets"), doc.model))
	var checks: Array = []
	for clip in clips:
		var existing := not Character.find_action(doc.model, str(clip.id)).is_empty()
		var check := CheckBox.new()
		check.text = "%s · %d 帧 / %d fps" % [clip.name, int(clip.frames), int(clip.fps)]
		check.button_pressed = not existing
		check.disabled = existing
		check.tooltip_text = "已存在同名动作" if existing else "添加后可继续编辑"
		if clip.has("missing_roles"):
			var missing: Array = []
			for role in clip.missing_roles: missing.append(Rig.role_title(str(role)))
			check.tooltip_text += "\n未匹配部位：" + "、".join(missing)
		col.add_child(check)
		checks.append([clip, check])
	dialog.confirmed.connect(func() -> void:
		var added := 0
		begin_change()
		for pair in checks:
			if not pair[1].button_pressed or pair[1].disabled: continue
			if not Character.find_action(doc.model, str(pair[0].id)).is_empty(): continue
			doc.model.actions.append(pair[0].duplicate(true))
			added += 1
		commit_change("添加预设动作")
		refresh_all()
		notify("已添加 %d 个预设动作" % added)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(440, 400))

func save_action_as_preset() -> void:
	var clip := Character.find_action(doc.model, action_id)
	if clip.is_empty(): return
	if Rig.detect(doc.model).is_empty():
		notify("请先在角色属性中指定骨骼模板", true)
		return
	var error := PresetStore.save_clip(clip, doc.model, data_root.path_join("presets"))
	notify(error if not error.is_empty() else "动作已保存到预设库", not error.is_empty())

func set_rig(rig: String) -> void:
	edit("修改骨骼模板", func() -> void:
		doc.model.rig = rig
		if not rig.is_empty(): Rig.assign_roles(doc.model))
	rebuild_inspector.call_deferred()

func set_part_role(id: String, role: String) -> void:
	var part := Character.find_part(doc.model, id)
	if part.is_empty(): return
	for other in doc.model.parts:
		if other.id != id and not role.is_empty() and other.get("role", "") == role:
			notify("此部位已匹配：" + str(other.name), true)
			rebuild_inspector.call_deferred()
			return
	edit("修改骨骼匹配", func() -> void: part.role = role)

func show_export() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "导出角色"
	var col := VBoxContainer.new()
	dialog.add_child(col)
	for target in ["Godot", "桌宠", "工程"]:
		controls.outline_button(col, {"Godot": "Godot 角色包", "桌宠": "Windows 桌宠包", "工程": "可编辑工程副本"}[target], func() -> void:
			dialog.hide()
			dialog.queue_free()
			if target == "桌宠":
				show_desktop_companions()
			else:
				choose_export_directory(target), "export")
	add_child(dialog)
	dialog.popup_centered(Vector2i(350, 180))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)

func show_desktop_companions() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Windows 桌宠包"
	dialog.ok_button_text = "取消"
	var col := VBoxContainer.new()
	dialog.add_child(col)
	var siblings := PetProjectImport.member_files(doc.path.get_base_dir())
	siblings.erase(doc.path.path_join("character.rigpop.json"))
	if not siblings.is_empty():
		controls.outline_button(col, "导出已导入的桌宠组合", func() -> void:
			dialog.hide()
			dialog.queue_free()
			var companions := []
			for path in siblings:
				var companion := Store.new()
				var error: String = companion.open_file(path)
				if not error.is_empty():
					notify(error, true)
					return
				companions.append(companion)
			choose_desktop_icon(companions))
	for option in [["仅导出当前角色", ""], ["加入敲键猫 · 柚柚", "typing_cat"], ["加入火柴人", "oc"]]:
		var kind: String = option[1]
		controls.outline_button(col, option[0], func() -> void:
			dialog.hide()
			dialog.queue_free()
			var companions := []
			if not kind.is_empty():
				var companion := Templates.make(kind)
				if kind == "oc":
					companion.model.name = "火柴人"
					var items := []
					for profile_kind in DesktopProfiles.LABELS: items.append(DesktopProfiles.profile(profile_kind))
					companion.model.modules[DesktopProfiles.MODULE] = {"items": items, "active": 0}
				companions.append(companion)
			choose_desktop_icon(companions))
	controls.outline_button(col, "加入已有角色工程…", func() -> void:
		dialog.hide()
		dialog.queue_free()
		var picker := FileDialog.new()
		picker.title = "选择配套角色工程"
		picker.access = FileDialog.ACCESS_FILESYSTEM
		picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		picker.filters = PackedStringArray(["*.rigpop.json ; RigPop 角色工程"])
		picker.file_selected.connect(func(path: String) -> void:
			var companion := Store.new()
			var error := companion.open_file(path)
			picker.hide()
			picker.queue_free()
			if not error.is_empty(): notify(error, true)
			elif companion.model.id == doc.model.id: notify("请选择另一个角色工程。", true)
			else: choose_desktop_icon([companion]))
		picker.canceled.connect(picker.queue_free)
		add_child(picker)
		picker.popup_centered(Vector2i(720, 440)))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(360, 205))

func choose_desktop_icon(companions: Array) -> void:
	var designer := preload("res://editor/desktop_icon_dialog.gd").new()
	designer.theme = theme
	designer.export_selected.connect(func(icon: Image) -> void: choose_export_directory("桌宠", icon, companions))
	add_child(designer)
	var icon_path := PetProjectImport.icon_path(doc.path.get_base_dir())
	if not icon_path.is_empty(): designer.import_icon(icon_path)
	designer.popup_centered()

func choose_export_directory(target: String, icon: Image = null, companions: Array = []) -> void:
	export_kind = target
	export_icon = icon
	export_companions = companions
	file_purpose = "export"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	file_dialog.filters = PackedStringArray()
	file_dialog.title = "选择导出父目录"
	file_dialog.popup_centered()

func directory_selected(directory: String) -> void:
	if file_purpose == "save_as":
		var error: String = doc.save_to(directory)
		if not error.is_empty(): notify(error, true); return
		stored_dirty = false
		remember_project()
		update_title()
		refresh_library()
		notify("已另存为  ·  " + directory)
		return
	if file_purpose != "export": return
	var result: Dictionary = Exporter.export_package(doc, directory, export_kind, export_icon, export_companions)
	export_icon = null
	export_companions = []
	if not result.error.is_empty(): notify(result.error, true)
	else: notify("导出完成  ·  " + result.path)

func show_desktop_states() -> void:
	var dialog := DesktopStatesDialog.new()
	dialog.theme = ThemeKit.desktop_settings()
	dialog.transient = true
	dialog.exclusive = true
	dialog.setup(doc.model)
	dialog.applied.connect(func(items: Array) -> void:
		edit("修改桌宠状态", func() -> void:
			doc.model.modules[DesktopStates.MODULE] = {"states": items})
		if desktop_pid > 0 and OS.is_process_running(desktop_pid):
			notify("桌宠状态已设置，重新启动试演后生效"))
	add_child(dialog)
	dialog.popup_centered(DesktopStatesDialog.WINDOW_SIZE)

func show_desktop_effects() -> void:
	var dialog := preload("res://editor/desktop_effects_dialog.gd").new()
	dialog.theme = theme
	dialog.setup(doc.model, doc.textures)
	dialog.applied.connect(func(items: Array) -> void:
		edit("修改桌宠特效快捷键", func() -> void: doc.model.modules[DesktopStates.FX_MODULE] = items)
		if desktop_pid > 0 and OS.is_process_running(desktop_pid):
			notify("桌宠特效快捷键已设置，重新启动试演后生效"))
	add_child(dialog)
	dialog.popup_centered(Vector2i(770, 415))

func show_effect_editor(clip: Dictionary, cue: Dictionary) -> void:
	if playing:
		playing = false
		update_canvas()
	var dialog := ConfirmationDialog.new()
	dialog.title = "编辑动作特效"
	dialog.theme = theme
	dialog.ok_button_text = "应用"
	dialog.cancel_button_text = "取消"
	var draft := cue.duplicate(true)
	var controls := preload("res://editor/effect_controls.gd").new()
	controls.setup(doc.model, doc.textures, draft, clip.id, float(cue.frame))
	dialog.add_child(controls)
	dialog.confirmed.connect(func() -> void:
		edit("修改动作特效", func() -> void: cue.merge(draft, true))
		rebuild_inspector.call_deferred()
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(585, 350))

func launch_desktop() -> void:
	if desktop_pid > 0 and OS.is_process_running(desktop_pid):
		update_desktop_buttons()
		notify("桌宠试演正在运行")
		return
	var temporary := data_root.path_join("preview").path_join(str(doc.model.id))
	var original_path: String = doc.path
	var original_fingerprint: String = doc.saved_fingerprint
	var error: String = doc.save_to(temporary, false)
	doc.path = original_path
	doc.saved_fingerprint = original_fingerprint
	if not error.is_empty(): notify(error, true); return
	var engine := OS.get_executable_path()
	var args := PackedStringArray()
	if not OS.has_feature("editor"):
		engine = OS.get_executable_path().get_base_dir().path_join("hosts/RigPopPet.exe")
		if not FileAccess.file_exists(engine): notify("桌宠宿主缺失，请运行构建脚本生成 hosts/RigPopPet.exe", true); return
	else:
		args.append_array(["--path", ProjectSettings.globalize_path("res://"), "res://runtime/desktop/pet.tscn"])
	args.append_array(["--", "--character", temporary.path_join("character.rigpop.json")])
	desktop_pid = OS.create_process(engine, args)
	update_desktop_buttons()
	notify("桌宠试演已启动" if desktop_pid > 0 else "桌宠进程启动失败", desktop_pid <= 0)

func stop_desktop() -> void:
	if desktop_pid > 0 and OS.is_process_running(desktop_pid): OS.kill(desktop_pid)
	desktop_pid = -1
	update_desktop_buttons()
	notify("桌宠试演已停止")

func update_desktop_buttons() -> void:
	var running := desktop_pid > 0 and OS.is_process_running(desktop_pid)
	if is_instance_valid(desktop_start_button): desktop_start_button.disabled = running
	if is_instance_valid(desktop_stop_button): desktop_stop_button.disabled = not running

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and doc != null:
		guard(func() -> void: stop_desktop(); get_tree().quit())

func _shortcut_input(event: InputEvent) -> void:
	if is_instance_valid(bindings_dialog): return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and not inspector_panel.pose_panel.preview.is_empty():
		inspector_panel.pose_panel.cancel()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		var window := get_window()
		window.mode = Window.MODE_WINDOWED if window.mode == Window.MODE_MAXIMIZED else Window.MODE_MAXIMIZED
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed:
		match event.keycode:
			KEY_O:
				open_project()
				get_viewport().set_input_as_handled()
			KEY_T:
				if mode != 1: return
				start_pixel_transform()
				get_viewport().set_input_as_handled()
			KEY_S:
				if event.shift_pressed: save_as()
				else: save_project()
				get_viewport().set_input_as_handled()
			KEY_Z:
				if event.shift_pressed: redo()
				else: undo()
				get_viewport().set_input_as_handled()
			KEY_Y: redo(); get_viewport().set_input_as_handled()

func flush_field() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		if focus.get_parent() is SpinBox: focus.get_parent().apply()
		focus.release_focus()

func read_recent(directory: String) -> void:
	var path := directory.path_join("recent.json")
	if not FileAccess.file_exists(path): return
	var items = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not items is Array: return
	for item in items:
		if recent_paths.size() >= 12: break
		if item is String and not recent_paths.has(item) and FileAccess.file_exists(item):
			recent_paths.append(item)

func remember_project() -> void:
	if doc.path.is_empty(): return
	var path: String = doc.path.path_join("character.rigpop.json")
	recent_paths.erase(path)
	recent_paths.push_front(path)
	if recent_paths.size() > 12: recent_paths.resize(12)
	var file := FileAccess.open(data_root.path_join("recent.json.tmp"), FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(recent_paths, "\t"))
	file.close()
	DirAccess.rename_absolute(data_root.path_join("recent.json.tmp"), data_root.path_join("recent.json"))

func save_as() -> void:
	flush_field()
	file_purpose = "save_as"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	file_dialog.filters = PackedStringArray()
	file_dialog.title = "另存为 · 选择空目录"
	file_dialog.popup_centered()

func verify_install() -> void:
	var destination := data_root.path_join("verification_%d" % Time.get_unix_time_from_system())
	DirAccess.make_dir_recursive_absolute(destination)
	var errors: Array = []
	var saved := doc.save_to(destination.path_join("editable")) as String
	if not saved.is_empty(): errors.append(saved)
	var readback := Store.new()
	var read_error := readback.open_file(destination.path_join("editable/character.rigpop.json"))
	if not read_error.is_empty(): errors.append(read_error)
	var outputs := {}
	for kind in ["Godot", "桌宠", "工程"]:
		var result: Dictionary = Exporter.export_package(doc, destination, kind)
		outputs[kind] = result
		if not result.error.is_empty(): errors.append(result.error)
	Exporter.write(destination.path_join("verification.json"), JSON.stringify({"errors": errors, "outputs": outputs}, "\t"))
	print("RIGPOP_VERIFY ", JSON.stringify({"errors": errors, "path": destination}))
	get_tree().quit(0 if errors.is_empty() else 1)

func remove_key() -> void:
	if selected.is_empty() or layer_locked(selected) or playing or not references.selected.is_empty(): return
	var clip := Character.find_action(doc.model, action_id)
	var keys: Array = clip.get("tracks", {}).get(selected, [])
	for i in keys.size():
		if int(keys[i].frame) != frame: continue
		pixel.cancel_transform()
		edit("删除关键帧", func() -> void:
			keys.remove_at(i)
			if keys.is_empty(): clip.tracks.erase(selected))
		rebuild_inspector.call_deferred()
		notify("已删除「%s」第 %d 帧关键帧" % [selected_part().name, frame + 1])
		return

func choose_replacement() -> void:
	if selected.is_empty() or layer_locked(selected): return
	file_purpose = "replace"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 部件图片"])
	file_dialog.title = "替换当前部件图片"
	file_dialog.popup_centered()

func choose_frame_replacement() -> void:
	if selected.is_empty() or layer_locked(selected): return
	choose_replacement()
	file_purpose = "frame_image"
	file_dialog.title = "替换第 %d 帧图片" % (frame + 1)

func replace_image(path: String, frame_only: bool = false) -> void:
	if selected.is_empty() or layer_locked(selected): return
	var img := Image.load_from_file(path)
	if img == null or img.is_empty() or img.get_width() > 4096 or img.get_height() > 4096:
		notify("图片无法读取或尺寸超过 4096 像素", true); return
	img.convert(Image.FORMAT_RGBA8)
	var p := Character.find_part(doc.model, selected)
	if p.is_empty(): return
	edit("替换部件图片", func() -> void:
		var asset := "assets/%s.png" % Character.uid("image")
		if frame_only or key_edit:
			asset = prepare_frame_image(false, true)
			if asset.is_empty(): return
		else: p.asset = asset
		doc.images[asset] = img
		doc.refresh_textures())
	update_canvas()

func prepare_frame_image(blank: bool = false, force_copy: bool = false) -> String:
	var p := Character.find_part(doc.model, selected)
	var clip := Character.find_action(doc.model, action_id)
	if p.is_empty() or clip.is_empty() or p.get("locked", false): return ""
	var source := current_asset(p)
	if not doc.images.has(source): return ""
	var pose := Character.pose(clip, selected, frame)
	# Preserve the following exposure before changing a held image at this frame.
	if frame + 1 < int(clip.frames):
		var has_next := false
		for key in clip.tracks.get(selected, []):
			if int(key.frame) == frame + 1: has_next = true
		if not has_next:
			var next_pose := Character.pose(clip, selected, frame + 1)
			next_pose.asset = str(next_pose.get("asset", p.asset))
			Character.set_key(clip, selected, frame + 1, next_pose)
	var shared := blank or force_copy
	for part in doc.model.parts:
		if part.asset == source: shared = true
	for action in doc.model.actions:
		for part_id in action.tracks:
			for key in action.tracks[part_id]:
				if key.get("asset", "") == source and (action.id != action_id or part_id != selected or int(key.frame) != frame):
					shared = true
	var asset := source
	if shared:
		asset = "assets/%s.png" % Character.uid("frame")
		doc.images[asset] = doc.images[source].duplicate()
		if blank: doc.images[asset].fill(Color.TRANSPARENT)
	pose.asset = asset
	Character.set_key(clip, selected, frame, pose)
	return asset

func isolate_frame() -> void:
	if layer_locked(selected): return
	edit("独立帧图片", func() -> void:
		prepare_frame_image(false, true)
		doc.refresh_textures())
	notify("当前帧已使用独立图片")

func blank_frame() -> void:
	edit("新建空白帧", func() -> void:
		prepare_frame_image(true)
		doc.refresh_textures())

func copy_previous_frame() -> void:
	var p := Character.find_part(doc.model, selected)
	var clip := Character.find_action(doc.model, action_id)
	if frame <= 0 or p.is_empty() or clip.is_empty(): return
	var previous_pose := Character.pose(clip, selected, frame - 1)
	var previous := str(previous_pose.get("asset", p.asset))
	if not doc.images.has(previous): return
	edit("复制上一帧图片", func() -> void:
		var asset := prepare_frame_image(false, true)
		if asset.is_empty(): return
		doc.images[asset] = doc.images[previous].duplicate()
		var pose := Character.pose(clip, selected, frame)
		pose.erase("image_pivot")
		if previous_pose.has("image_pivot"): pose.image_pivot = previous_pose.image_pivot
		Character.set_key(clip, selected, frame, pose)
		doc.refresh_textures())

func start_pixel_transform() -> void:
	if mode != 1 or pixel.image == null: return
	flush_field()
	playing = false
	pixel.start_transform()

func geometry_uses_canvas(part: Dictionary) -> bool:
	return part.has("mesh") or part.has("mask") or part.get("spring", {}).has("sections")

func apply_pixel_transform(result: Dictionary) -> void:
	apply_pixel_image(result.image, result.offset, "自由变换")

func apply_pixel_image(next: Image, offset: Vector2i, text: String) -> void:
	var p := Character.find_part(doc.model, selected)
	if p.is_empty() or p.get("locked", false): return
	var active_asset := paint_asset(p)
	var frame_only: bool = mode == 1 and pixel_frame_edit and not pixel.mask_paint
	var auto_fit: bool = pixel.auto_fit
	pixel.auto_fit = false
	edit(text, func() -> void:
		var target := prepare_frame_image(false, true) if frame_only else active_asset
		if target.is_empty(): return
		if offset != Vector2i.ZERO:
			if frame_only:
				var clip := Character.find_action(doc.model, action_id)
				var pose := Character.pose(clip, p.id, frame)
				var pivot := Character.image_pivot(p, pose) + Vector2(offset)
				pose.image_pivot = [pivot.x, pivot.y]
				Character.set_key(clip, p.id, frame, pose)
			else:
				for part in doc.model.parts:
					for clip in doc.model.actions:
						for key in clip.tracks.get(part.id, []):
							if str(key.get("asset", part.asset)) != target: continue
							if not key.has("image_pivot") and part.asset == target: continue
							var keyed := Character.image_pivot(part, key) + Vector2(offset)
							key.image_pivot = [keyed.x, keyed.y]
					if part.asset == target:
						var pivot := Character.vec(part.pivot) + Vector2(offset)
						part.pivot = [pivot.x, pivot.y]
		doc.images[target] = next
		doc.textures[target] = ImageTexture.create_from_image(next))
	pixel.auto_fit = auto_fit

func crop_image() -> void:
	var p := Character.find_part(doc.model, selected)
	if p.is_empty() or p.get("locked", false): return
	var img: Image = doc.images.get(current_asset(p))
	if img == null: return
	var used := img.get_used_rect()
	if not used.has_area(): notify("图片完全透明，无可裁内容"); return
	if used.size == img.get_size(): notify("图片四周没有可裁的透明边缘"); return
	if geometry_uses_canvas(p):
		notify("此图层的蒙版、网格或分段物理使用原画布坐标，暂时无法裁边。", true)
		return
	pixel.cancel_transform()
	apply_pixel_image(img.get_region(used), -used.position, "裁去透明边缘")
	notify("已裁边 · %d × %d → %d × %d px" % [img.get_width(), img.get_height(), used.size.x, used.size.y])

func resize_dialog() -> void:
	var p := Character.find_part(doc.model, selected)
	if p.is_empty() or p.get("locked", false): return
	var asset := current_asset(p)
	var frame_only := mode == 1 and pixel_frame_edit
	var img: Image = doc.images.get(asset)
	if img == null: return
	var dialog := ConfirmationDialog.new()
	dialog.title = "调整画布大小"
	dialog.theme = theme
	dialog.ok_button_text = "应用"
	dialog.cancel_button_text = "取消"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	dialog.add_child(col)
	var w := controls.number_field(col, "宽度 / px", img.get_width(), 1, 4096, 1, func(_v: float) -> void: pass)
	var h := controls.number_field(col, "高度 / px", img.get_height(), 1, 4096, 1, func(_v: float) -> void: pass)
	var method := OptionButton.new()
	for label in ["仅调整画布", "最近邻重采样", "Lanczos 重采样"]: method.add_item(label)
	col.add_child(method)
	var anchor_row := HBoxContainer.new()
	col.add_child(anchor_row)
	var anchor_label := controls.label("画布锚点")
	anchor_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	anchor_row.add_child(anchor_label)
	var anchors := GridContainer.new()
	anchors.columns = 3
	anchor_row.add_child(anchors)
	var group := ButtonGroup.new()
	for i in 9:
		var point := Button.new()
		point.text = ["↖", "↑", "↗", "←", "•", "→", "↙", "↓", "↘"][i]
		point.tooltip_text = ["左上", "上中", "右上", "左中", "中心", "右中", "左下", "下中", "右下"][i]
		point.custom_minimum_size = Vector2(36, 30)
		point.toggle_mode = true
		point.button_group = group
		point.set_meta("anchor", Vector2(i % 3, floori(i / 3.0)) * 0.5)
		controls.style_outline(point)
		anchors.add_child(point)
		point.set_pressed_no_signal(i == 4)
	method.item_selected.connect(func(index: int) -> void:
		for point: Button in anchors.get_children(): point.disabled = index != 0)
	dialog.confirmed.connect(func() -> void:
		for field in [w, h]:
			if field.get_line_edit().has_focus(): field.apply()
		edit("调整图片尺寸", func() -> void:
			var size := Vector2i(int(w.value), int(h.value))
			if size == img.get_size(): return
			var next := img.duplicate() as Image
			var clip := Character.find_action(doc.model, action_id)
			var pose := Character.pose(clip, p.id, frame)
			var resize_scale := Vector2.ONE
			var offset := Vector2i.ZERO
			if method.selected > 0:
				next.resize(size.x, size.y, Image.INTERPOLATE_NEAREST if method.selected == 1 else Image.INTERPOLATE_LANCZOS)
				resize_scale = Vector2(size) / Vector2(img.get_size())
			else:
				var anchor: Vector2 = group.get_pressed_button().get_meta("anchor")
				offset = Vector2i((Vector2(size - img.get_size()) * anchor).floor())
				next = Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
				var source := Rect2i(-offset, size).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
				next.blit_rect(img, source, source.position + offset)
			var target := prepare_frame_image(false, true) if frame_only else asset
			if target.is_empty(): return
			if frame_only:
				var pivot := Character.image_pivot(p, pose) * resize_scale + Vector2(offset)
				pose.asset = target
				pose.image_pivot = [pivot.x, pivot.y]
				Character.set_key(clip, p.id, frame, pose)
			else:
				for part in doc.model.parts:
					for action in doc.model.actions:
						for key in action.tracks.get(part.id, []):
							if str(key.get("asset", part.asset)) != asset: continue
							if not key.has("image_pivot") and part.asset == asset: continue
							var pivot := Character.image_pivot(part, key) * resize_scale + Vector2(offset)
							key.image_pivot = [pivot.x, pivot.y]
					if part.asset == asset:
						var pivot := Character.vec(part.pivot) * resize_scale + Vector2(offset)
						part.pivot = [pivot.x, pivot.y]
			doc.images[target] = next
			doc.refresh_textures())
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(390, 270))

func show_controls() -> void:
	if is_instance_valid(bindings_dialog): return
	flush_field()
	bindings_dialog = preload("res://editor/bindings_dialog.gd").new()
	bindings_dialog.setup(self)
	add_child(bindings_dialog)


func rebuild_inspector() -> void:
	if inspector_panel != null: inspector_panel.render()
