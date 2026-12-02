extends Control

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const Bending = preload("res://core/accessory_glue.gd")
const Store = preload("res://services/project_store.gd")
const Templates = preload("res://services/templates.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const DesktopStatesDialog = preload("res://editor/desktop_states_dialog.gd")
const DesktopProfiles = preload("res://core/desktop_profiles.gd")
const DesktopProfilesDialog = preload("res://editor/desktop_profiles_dialog.gd")
const Presets = preload("res://core/presets.gd")
const Rig = preload("res://core/rig.gd")
const PsdReader = preload("res://services/psd_reader.gd")
const PsdMapper = preload("res://services/psd_mapper.gd")
const PsdImportDialog = preload("res://editor/psd_import_dialog.gd")
const PetProjectImport = preload("res://services/pet_project_import.gd")
const PresetStore = preload("res://services/preset_store.gd")
const History = preload("res://core/history.gd")
const ThemeKit = preload("res://editor/theme.gd")
const Icons = preload("res://editor/icons.gd")
const InspectorPanel = preload("res://editor/inspector_panel.gd")
const WorkspaceLayout = preload("res://editor/workspace_layout.gd")
const Exporter = preload("res://exporters/package_exporter.gd")
const LIBRARY_TEMPLATES := {"oc": "火柴人 · 三头身底模", "typing_cat": "敲键猫 · 柚柚"}

var doc: RefCounted
var history := History.new()
var selected := "head"
var action_id := "idle"
var frame := 0
var playing := false
var clock := 0.0
var playback_rate := 1.0
var mode := 0
var key_edit := false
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
var tree: Tree
var inspector: VBoxContainer
var inspector_panel: RefCounted
var stage: Control
var pixel: Control
var timeline: Control
var stage_stack: Control
var canvas_tool_rail: Control
var stage_tools: Control
var pixel_tools: Control
var game_container: SubViewportContainer
var game_world: Node2D
var game_viewport: SubViewport
var mode_buttons: Array[Button] = []
var action_picker: OptionButton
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
	theme = ThemeKit.make()
	inspector_panel = InspectorPanel.new(self)
	get_tree().auto_accept_quit = false
	var verify := "--verify-install" in OS.get_cmdline_user_args()
	var app_dir := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	legacy_data_root = app_dir.path_join("portable_data")
	data_root = legacy_data_root if verify else ProjectSettings.globalize_path("user://editor")
	var data_error := DirAccess.make_dir_recursive_absolute(data_root)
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
	confirm.canceled.connect(refresh_library)
	if verify: verify_install.call_deferred()
	if data_error != OK:
		notify("本机存档目录不可写，请使用另存为选择可写目录", true)
	resized.connect(responsive)
	responsive()

func label(text: String, font_size: int = 13, color: Color = ThemeKit.INK_2) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	resize_label(l)
	return l

## 开了省略号的 Label 最小宽度只有 1 px，改完文本必须同步最小宽度，
## 否则它会被容器压成一条竖线（顶栏文档名踩过这个坑）。
func resize_label(l: Label, cap: float = 240.0) -> void:
	var size: int = l.get_theme_font_size("font_size")
	if size <= 0: size = 13
	var f: Font = theme.default_font
	if l.has_theme_font_override("font") and l.get_theme_font("font") != null:
		f = l.get_theme_font("font")
	l.custom_minimum_size.x = minf(cap, f.get_string_size(
			l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 8)

## 分区小标题：11 px、600 字重、加一点字距，只靠这点差异建立层级。
func heading(parent: Node, text: String) -> Label:
	var l := label(text, 11, ThemeKit.MUTED)
	l.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_TITLE, 1))
	l.custom_minimum_size.x = 0
	parent.add_child(l)
	return l

func button(parent: Node, text: String, callback: Callable, icon: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 30
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_LABEL))
	if not icon.is_empty():
		b.icon = Icons.get_icon(icon, 17)
	b.pressed.connect(func() -> void:
		flush_field()
		callback.call())
	parent.add_child(b)
	return b

func tool_button(parent: Node, icon: String, tip: String, callback: Callable) -> Button:
	var b := button(parent, "", callback, icon)
	b.custom_minimum_size = Vector2(28, 28)
	b.tooltip_text = tip
	return b

## 实心主按钮：全屏只有它用墨色底，一眼知道"下一步点这个"。
func primary_button(parent: Node, text: String, callback: Callable) -> Button:
	var b := button(parent, text, callback)
	style_primary(b)
	return b

## 把任意按钮改成实心主按钮的样子（对话框确认键复用同一套皮肤）。
func style_primary(b: Button) -> void:
	var ink_text := Color("f6f3fb")
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(state, ink_text)
	b.add_theme_stylebox_override("normal", ThemeKit.flat(ThemeKit.INK, 3, Color.TRANSPARENT, 13, 5))
	b.add_theme_stylebox_override("hover", ThemeKit.flat(Color("342e40"), 3, Color.TRANSPARENT, 13, 5))
	b.add_theme_stylebox_override("pressed", ThemeKit.flat(Color("141019"), 3, Color.TRANSPARENT, 13, 5))
	b.add_theme_stylebox_override("disabled", ThemeKit.flat(ThemeKit.LINE_2, 3, Color.TRANSPARENT, 13, 5))

## 对话框与列表里的描边按钮：有明确边界，避免在纸色底上糊成一片。
func outline_button(parent: Node, text: String, callback: Callable, icon: String = "") -> Button:
	var b := button(parent, text, callback, icon)
	b.custom_minimum_size.y = 32
	style_outline(b)
	return b

## 把任意按钮改成描边按钮的样子。
func style_outline(b: Button) -> void:
	b.add_theme_stylebox_override("normal", ThemeKit.flat(ThemeKit.SURFACE, 3, ThemeKit.LINE, 11, 5))
	b.add_theme_stylebox_override("hover", ThemeKit.flat(ThemeKit.SURFACE, 3, ThemeKit.LINE_2, 11, 5))
	b.add_theme_stylebox_override("pressed", ThemeKit.flat(ThemeKit.PAPER_2, 3, ThemeKit.LINE_2, 11, 5))

## 侧栏里的"行为行"：左对齐、带图标，看起来像可点的列表项而不是按钮。
func action_row(parent: Node, text: String, icon: String, callback: Callable) -> Button:
	var b := button(parent, text, callback, icon)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 30
	return b

## 顶栏模式页签：无边框，选中态只留一条 1.5 号的底线。
func tab_button(parent: Node, text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 47)
	b.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", ThemeKit.MUTED)
	b.add_theme_color_override("font_hover_color", ThemeKit.INK_2)
	b.add_theme_color_override("font_pressed_color", ThemeKit.INK)
	b.add_theme_color_override("font_hover_pressed_color", ThemeKit.INK)
	b.add_theme_stylebox_override("normal", tab_box(Color.TRANSPARENT))
	b.add_theme_stylebox_override("hover", tab_box(ThemeKit.LINE_2))
	b.add_theme_stylebox_override("pressed", tab_box(ThemeKit.INK))
	b.add_theme_stylebox_override("hover_pressed", tab_box(ThemeKit.INK))
	b.pressed.connect(func() -> void:
		flush_field()
		callback.call())
	parent.add_child(b)
	return b

func tab_box(line: Color) -> StyleBoxFlat:
	var s := ThemeKit.flat(Color.TRANSPARENT, 0, Color.TRANSPARENT, 13, 0)
	s.border_width_bottom = 2
	s.border_color = line
	return s

func expand(parent: Node) -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(c)
	return c

func gap(parent: Node, height: int = 10) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = height
	parent.add_child(c)
	return c

func margin(parent: Node, amount: int = 12) -> MarginContainer:
	return inset(parent, amount, amount, amount, amount)

func inset(parent: Node, left: int, right: int, top: int, bottom: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", left)
	m.add_theme_constant_override("margin_right", right)
	m.add_theme_constant_override("margin_top", top)
	m.add_theme_constant_override("margin_bottom", bottom)
	parent.add_child(m)
	return m

## 1 px 竖线，用来分组而不加边框。
func rule_v(height: int = 16) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(1, height)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", ThemeKit.flat(ThemeKit.LINE))
	return p

## 未保存小圆点：状态只用一个点表示，不写进标题。
func mark_dot(size: int = 5, color: Color = ThemeKit.SIGNAL) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(size, size)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", ThemeKit.flat(color, int(size / 2.0)))
	return p


func build_ui() -> void:
	WorkspaceLayout.new(self).build()

func responsive() -> void:
	if not is_instance_valid(timeline_scroll): return
	timeline_scroll.custom_minimum_size.y = 116 if size.y < 720 else 148
	update_canvas.call_deferred()

func refresh_all() -> void:
	building = true
	if Character.find_part(doc.model, selected).is_empty():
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
	stored_dirty = doc.dirty()
	update_title()
	building = false

func rebuild_tree() -> void:
	var old := building
	building = true
	tree.clear()
	var root := tree.create_item()
	var pending := Character.draw_order(doc.model)
	var items := {"": root}
	for _pass in pending.size() + 1:
		for i in range(pending.size() - 1, -1, -1):
			var p: Dictionary = pending[i]
			if tree.hierarchy and not items.has(p.parent): continue
			var item := tree.create_item(items[p.parent] if tree.hierarchy else root)
			item.set_text(0, p.name)
			if not tree.hierarchy and not str(p.parent).is_empty():
				item.set_tooltip_text(0, "绑定到「%s」" % Character.find_part(doc.model, p.parent).get("name", p.parent))
			if p.get("kind", "part") == "joint": item.set_icon(0, Icons.get_icon("bone", 14))
			item.set_metadata(0, p.id)
			if p.id != selected and stage != null and stage.selected_ids.has(p.id):
				item.set_custom_bg_color(0, ThemeKit.SELECT)
			item.set_custom_color(0, ThemeKit.INK if p.visible else ThemeKit.MUTED)
			item.add_button(0, Icons.get_icon("eye", 14, ThemeKit.INK_2 if p.visible else ThemeKit.MUTED),
				0, false, "隐藏部件" if p.visible else "显示部件")
			items[p.id] = item
			if p.id == selected: item.select(0)
			pending.remove_at(i)
	building = old
	tree.ensure_cursor_is_visible.call_deferred()

func move_layer(source: String, target: String, above: bool) -> void:
	var part := Character.find_part(doc.model, source)
	var other := Character.find_part(doc.model, target)
	if part.is_empty() or other.is_empty() or source == target: return
	edit("调整图层顺序", func() -> void: place_layer(part, other, above))
	select_part(source)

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
	select_parts(PackedStringArray() if id.is_empty() else PackedStringArray([id]))

func select_parts(ids: PackedStringArray) -> void:
	stage.selected_ids = ids
	if not ids.has(selected): selected = ids[0] if not ids.is_empty() else ""
	rebuild_tree()
	rebuild_inspector()
	update_canvas()

func set_mode(value: int) -> void:
	mode = value
	playing = false
	if game_world != null:
		game_world.configure(doc.model, doc.textures)
		game_world.enabled = mode == 2
		game_world.clear_input()
	update_canvas()
	rebuild_inspector()

func update_canvas(preserve_motion: bool = false) -> void:
	if stage.view == null: return
	stage.visible = mode in [0, 3]
	pixel.visible = mode == 1
	game_container.visible = mode == 2
	canvas_tool_rail.visible = mode != 2
	stage_tools.visible = mode in [0, 3]
	pixel_tools.visible = mode == 1
	for i in 4: mode_buttons[i].button_pressed = mode == i
	stage.selected = selected
	stage.update_view(doc.model, doc.textures, action_id, frame, preserve_motion)
	var p := Character.find_part(doc.model, selected)
	if not p.is_empty():
		var asset := current_asset(p)
		if doc.images.has(asset):
			if pixel.image != doc.images[asset]: pixel.set_image(doc.images[asset])
			var img: Image = doc.images[asset]
			canvas_label.text = "%s × %s px  ·  %s%%" % [img.get_width(), img.get_height(), (pixel.zoom if mode == 1 else stage.zoom) * 100]
	else:
		pixel.set_image(null)
		canvas_label.text = ""
	timeline.model = doc.model
	timeline.clip = Character.find_action(doc.model, action_id)
	timeline.frame = frame
	timeline.selected = selected
	timeline.custom_minimum_size.y = 22 + doc.model.parts.size() * 27
	var strip := maxi(400, 152 + int(timeline.clip.get("frames", 8)) * 24)
	# 帧数少时也让轨道铺满可视宽度，避免轨道带在半路截断。
	if timeline_scroll != null:
		strip = maxi(strip, int(timeline_scroll.size.x))
	timeline.custom_minimum_size.x = strip
	timeline.queue_redraw()
	frame_label.text = "%02d / %02d" % [frame + 1, int(timeline.clip.get("frames", 1))]
	play_button.icon = Icons.get_icon("pause" if playing else "play", 17)

func current_asset(p: Dictionary) -> String:
	return str(Character.pose(Character.find_action(doc.model, action_id), p.id, frame).get("asset", p.asset))

func seek(value: int) -> void:
	if frame == value and not playing and stage.view.action_id == action_id: return
	playing = false
	frame = value
	clock = float(frame) / maxf(1, float(Character.find_action(doc.model, action_id).get("fps", 8)))
	update_canvas()
	rebuild_inspector()

func toggle_play() -> void:
	playing = not playing
	clock = float(frame) / maxf(1, float(Character.find_action(doc.model, action_id).get("fps", 8)))
	update_canvas()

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
			if next != frame:
				frame = next
				update_canvas(playing)
			if playing and stage.visible:
				stage.view.frame = fposmod(clock * float(clip.fps), float(clip.frames))
				stage.view.refresh_motion(delta, Vector2.ZERO)
				stage.queue_redraw()
	if game_world != null:
		game_world.enabled = mode == 2 and game_container.has_focus() and not is_instance_valid(bindings_dialog)

func begin_change() -> void:
	before = doc.snapshot()
	drag_remainders.clear()

func begin_pixel_stroke() -> void:
	playing = false
	begin_change()
	if not pixel_frame_edit: return
	var asset := prepare_frame_image()
	if not asset.is_empty() and pixel.image != doc.images[asset]:
		var pan: Vector2 = pixel.pan
		pixel.set_image(doc.images[asset], true)
		pixel.pan = pan

func commit_change(text: String) -> void:
	if before.is_empty(): return
	if hash(before) != hash(doc.snapshot()):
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
	resize_label(title_label, 200.0)
	if dirty_dot != null: dirty_dot.visible = stored_dirty
	get_window().title = "RigPop · %s%s" % [doc.model.name, " *" if stored_dirty else ""]
	undo_button.disabled = history.undo_stack.is_empty()
	redo_button.disabled = history.redo_stack.is_empty()

func undo() -> void:
	var state := history.undo(doc.snapshot())
	if not state.is_empty():
		doc.restore(state)
		refresh_all()
		notify("已撤销")

func redo() -> void:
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

func has_selected_parent(part: Dictionary, ids: PackedStringArray) -> bool:
	var parent := str(part.parent)
	while not parent.is_empty():
		if ids.has(parent): return true
		parent = str(Character.find_part(doc.model, parent).get("parent", ""))
	return false

func move_part(p: Dictionary, offset: Vector2, transforms: Dictionary, clip: Dictionary) -> void:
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
	if part.is_empty() or initial.is_empty(): return
	var clip := Character.find_action(doc.model, action_id)
	if key_edit and not clip.is_empty():
		var old_clip := Character.find_action(before.model, action_id)
		var pose := Character.pose(old_clip, id, frame)
		pose.rotation = float(pose.get("rotation", 0.0)) + delta
		Character.set_key(clip, id, frame, pose)
	else:
		part.rotation = float(initial.rotation) + delta
	update_canvas()

func move_rotation_pivot(id: String, offset: Vector2) -> void:
	var part := Character.find_part(doc.model, id)
	var initial := Character.find_part(before.get("model", {}), id)
	if part.is_empty() or initial.is_empty(): return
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
	if part.is_empty() or doc.model.parts.size() >= 256: return
	var copy := part.duplicate(true)
	copy.id = Character.uid("part")
	copy.name += " 副本"
	var assets := {}
	copy.asset = duplicate_layer_asset(copy.id, part.asset, assets)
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

func drag_vertex(id: String, index: int, offset: Vector2) -> void:
	var part := Character.find_part(doc.model, id)
	if not part.has("mesh"): return
	var pixel_size := Vector2.ZERO
	if stage.view.pixel_grid_enabled():
		var pose := Character.pose(Character.find_action(doc.model, action_id), id, frame)
		var image: Image = doc.images.get(pose.get("asset", part.asset))
		if image != null: pixel_size = image.get_size()
	ArtMesh.move_vertex(part.mesh, index, offset, pixel_size)
	update_canvas()

func create_mesh(part: Dictionary, density: int) -> void:
	var image: Image = doc.images.get(part.asset)
	if image == null or image.get_used_rect().size == Vector2i.ZERO:
		notify("先绘制或导入像素，再生成网格。", true)
		return
	edit("生成三角网格", func() -> void: part.mesh = ArtMesh.for_image(image, density))
	stage.set_tool("move")
	stage.mesh_mode = true
	stage.select_vertex(-1)
	stage.queue_redraw()
	rebuild_inspector.call_deferred()

func show_physics_sections(part: Dictionary) -> void:
	var image: Image = doc.images.get(part.asset)
	if image == null or not image.get_used_rect().has_area():
		notify("请先为部件添加贴图", true)
		return
	var spring: Dictionary = part.get("spring", {})
	if (not part.has("mesh") or not spring.has("sections") or part.get("physics_pinned", false)
			or not spring.get("enabled", false) or not spring.get("bend", false)):
		edit("启用物理分段", func() -> void:
			if not part.has("mesh"): part.mesh = ArtMesh.for_image(image, 10)
			if spring.is_empty():
				spring = Bending.spring_preset("ear" if part.get("role", "") in ["ear_l", "ear_r"] else "tail")
				var size := image.get_used_rect().size
				if size.y > size.x: spring.axis_angle = -90 if float(part.pivot[1]) > image.get_height() * 0.5 else 90
			spring.enabled = true
			spring.bend = true
			spring.segments = clampi(int(spring.get("segments", 4)), 2, 8)
			spring.sections = Bending.sections_for(spring, int(spring.segments))
			part.spring = spring
			part.physics_pinned = false)
	stage.set_tool("move")
	stage.mesh_mode = true
	stage.glue_tool = false
	stage.adding_vertex = false
	stage.sections_mode = true
	stage.queue_redraw()
	inspector_panel.show_page("网格")

func set_section_count(part: Dictionary, count: int) -> void:
	edit("修改物理分段数量", func() -> void:
		part.spring.segments = count
		if part.spring.has("sections"):
			if count > 1: part.spring.sections = Bending.sections_for(part.spring, count)
			else: part.spring.erase("sections"))
	rebuild_inspector.call_deferred()

func edit_section_handle(id: String, index: int, field: String, value: float) -> void:
	var part := Character.find_part(doc.model, id)
	if part.is_empty(): return
	match field:
		"pin", "axis_angle": part.spring[field] = value
		"end", "turn": part.spring.sections[index][field] = value
	stage.view.queue_redraw()
	stage.queue_redraw()

func glue_section_root(part: Dictionary) -> void:
	var target := Character.find_part(doc.model, str(part.get("parent", "")))
	var source_image: Image = doc.images.get(part.asset)
	var target_image: Image = doc.images.get(target.get("asset", ""))
	if target.is_empty() or target_image == null or source_image == null or not part.has("mesh"): return
	var parts := {}
	for member in doc.model.parts: parts[member.id] = member
	if ArtMesh.target_cycle(parts, part.id, target.id):
		notify("这个目标会形成胶水循环", true)
		return
	var pins := ArtMesh.root_overlap(part, target, source_image, target_image, Character.transforms(doc.model, {}, 0))
	if pins.is_empty():
		notify("根部与父图层没有可黏合的重叠点", true)
		return
	edit("胶合物理根部", func() -> void:
		part.mesh.target = target.id
		part.mesh.pins = pins
		part.mesh.erase("weights")
		part.mesh.strength = 1.0
		for key in pins:
			if part.mesh.has("fixed"): part.mesh.fixed.erase(key))
	rebuild_inspector.call_deferred()

func set_mesh_target(part: Dictionary, target_id: String) -> void:
	if target_id.is_empty():
		edit("解除图层胶水", func() -> void:
			part.mesh.target = ""
			part.mesh.pins = {}
			part.mesh.erase("weights"))
	else:
		var target := Character.find_part(doc.model, target_id)
		var parts := {}
		for candidate in doc.model.parts: parts[candidate.id] = candidate
		if target.is_empty() or ArtMesh.target_cycle(parts, part.id, target_id):
			notify("这个目标会形成胶水循环", true)
			rebuild_inspector.call_deferred()
			return
		var pins := mesh_overlap(part, target)
		if pins.is_empty():
			notify("绑定姿势下没有覆盖两张图片的网格点。可调整图层位置或提高网格密度。", true)
			rebuild_inspector.call_deferred()
			return
		edit("绑定重叠网格顶点", func() -> void:
			var same_target: bool = part.mesh.target == target_id
			var weights := {}
			for key in pins: weights[key] = ArtMesh.glue_weight(part.mesh, key) if same_target else 0.0
			part.mesh.target = target_id
			part.mesh.pins = pins
			part.mesh.weights = weights)
	rebuild_inspector.call_deferred()

func mesh_overlap(part: Dictionary, target: Dictionary) -> Dictionary:
	if target.is_empty(): return {}
	var source_image: Image = doc.images.get(part.asset)
	var target_image: Image = doc.images.get(target.asset)
	if source_image == null or target_image == null: return {}
	return ArtMesh.overlap(part, target, source_image, target_image, Character.transforms(doc.model, {}, 0))

func toggle_vertex_glue(id: String, index: int) -> void:
	var part := Character.find_part(doc.model, id)
	var key := str(index)
	if part.mesh.pins.has(key):
		edit("解除顶点黏合", func() -> void:
			part.mesh.pins.erase(key)
			if part.mesh.has("weights"): part.mesh.weights.erase(key))
		return
	var target := Character.find_part(doc.model, part.mesh.target)
	var overlap := mesh_overlap(part, target)
	if overlap.has(key):
		edit("黏合重叠顶点", func() -> void: part.mesh.pins[key] = overlap[key])

func paint_glue(id: String, points: PackedVector2Array, center: Vector2, radius: float, amount: float) -> void:
	var part := Character.find_part(doc.model, id)
	if not part.has("mesh"): return
	if ArtMesh.paint_glue(part.mesh, points, center, radius, amount):
		stage.view.queue_redraw()
		stage.mesh_overlay.queue_redraw()

func add_mesh_vertex(id: String, uv: Vector2) -> void:
	var part := Character.find_part(doc.model, id)
	if not part.has("mesh"): return
	var revised: Dictionary = part.mesh.duplicate(true)
	var index := ArtMesh.add_vertex(revised, uv)
	if index < 0:
		notify("此处无法加点，请在三角形内选择离现有顶点稍远的位置")
		return
	edit("添加网格顶点", func() -> void:
		part.mesh = revised
		if not revised.target.is_empty():
			var pins := mesh_overlap(part, Character.find_part(doc.model, revised.target))
			var key := str(index)
			if pins.has(key):
				revised.pins[key] = pins[key]
				if not revised.has("weights"): revised.weights = {}
				revised.weights[key] = 0.0)
	stage.select_vertex(index)
	notify("已添加网格顶点")

func delete_mesh_vertex(id: String, index: int) -> void:
	var part := Character.find_part(doc.model, id)
	if not part.has("mesh"): return
	var revised: Dictionary = part.mesh.duplicate(true)
	if not ArtMesh.remove_vertex(revised, index):
		notify("此顶点需要保留以维持贴图边界或有效三角形")
		return
	edit("删除网格顶点", func() -> void: part.mesh = revised)
	stage.select_vertex(-1)

func toggle_mesh_fixed(id: String, index: int) -> void:
	var part := Character.find_part(doc.model, id)
	if not part.has("mesh") or index < 0 or index >= ArtMesh.grid(part.mesh).uv.size(): return
	edit("切换网格顶点固定", func() -> void:
		var fixed: Dictionary = part.mesh.get("fixed", {})
		var key := str(index)
		if fixed.has(key): fixed.erase(key)
		else: fixed[key] = true
		part.mesh.fixed = fixed)
	rebuild_inspector.call_deferred()

func insert_key() -> void:
	if selected.is_empty(): return
	var clip := Character.find_action(doc.model, action_id)
	if clip.is_empty(): return
	edit("插入关键帧", func() -> void: Character.set_key(clip, selected, frame, Character.pose(clip, selected, frame)))
	notify("已在第 %d 帧插入关键帧" % (frame + 1))

func move_key(id: String, source: int, destination: int) -> void:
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
	if mode == 1: pixel.zoom = clampi(pixel.zoom + amount, 1, 32); pixel.queue_redraw()
	else:
		stage.auto_fit = false
		stage.zoom = clampi(stage.zoom + amount, 1, 20)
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
		dialog.popup_centered(Vector2i(460, 160))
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
	active_template = ""
	remember_project()
	history = History.new()
	frame = 0
	playing = false
	refresh_all()
	if mode == 2: game_world.configure(doc.model, doc.textures)
	notify("已打开  ·  " + path)

func file_selected(path: String) -> void:
	if file_purpose == "open": guard(func() -> void: load_project(path))
	elif file_purpose == "image": accept_image(path)
	elif file_purpose == "replace": replace_image(path)
	elif file_purpose == "frame_image": replace_image(path, true)
	elif file_purpose == "psd": accept_psd(path)
	elif file_purpose == "psd_layers": accept_psd(path, true)
	elif file_purpose == "pet_project": guard(func() -> void: import_pet_project(path))

func show_new() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "新建角色"
	dialog.min_size = Vector2i(400, 200)
	var col := VBoxContainer.new()
	dialog.add_child(col)
	for kind in LIBRARY_TEMPLATES:
		outline_button(col, LIBRARY_TEMPLATES[kind], func() -> void: dialog.queue_free(); guard(func() -> void: new_character(kind)))
	outline_button(col, "火柴人桌宠 · 绑定键盘或数位板", func() -> void: dialog.queue_free(); show_new_desktop_pet())
	outline_button(col, "从 PSD 导入分层角色", func() -> void: dialog.queue_free(); guard(import_psd))
	outline_button(col, "空白角色", func() -> void: dialog.queue_free(); guard(func() -> void: new_character("empty")))
	add_child(dialog)
	dialog.popup_centered()
	dialog.canceled.connect(dialog.queue_free)
	dialog.confirmed.connect(dialog.queue_free)

func show_new_desktop_pet() -> void:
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
			new_character("oc")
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

func new_character(kind: String) -> void:
	doc = Templates.make(kind)
	active_template = kind if LIBRARY_TEMPLATES.has(kind) else ""
	if not active_template.is_empty(): doc.saved_fingerprint = doc.fingerprint()
	if kind == "empty":
		doc.model = Character.empty("未命名角色")
		doc.model.actions = [Character.action("idle", "待机")]
		for binding in doc.model.bindings:
			if binding.command == "wave": binding.command = "idle"
		doc.images.clear()
		doc.refresh_textures()
	history = History.new()
	playing = false
	frame = 0
	action_id = "idle"
	refresh_all()
	if mode == 2: game_world.configure(doc.model, doc.textures)

func duplicate_character() -> void:
	active_template = ""
	doc.model.id = Character.uid("character")
	doc.model.name += " 副本"
	doc.path = ""
	doc.saved_fingerprint = ""
	history = History.new()
	refresh_all()
	notify("已建立独立副本")

func add_part() -> void:
	var id := Character.uid("part")
	edit("添加部件", func() -> void:
		var p := Character.part(id, "新部件", selected, [0, 0], [8, 8], 6)
		doc.model.parts.append(p)
		place_layer(p, Character.find_part(doc.model, selected))
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color.TRANSPARENT)
		doc.images[p.asset] = img
		doc.refresh_textures())
	select_part(id)

func delete_part() -> void:
	var p := Character.find_part(doc.model, selected)
	if p.is_empty(): return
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

func import_image() -> void:
	file_purpose = "image"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 图片或规则图集"])
	file_dialog.title = "导入美术素材"
	file_dialog.popup_centered()

func import_psd(append_layers: bool = false) -> void:
	file_purpose = "psd_layers" if append_layers else "psd"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.psd ; Photoshop 分层文件"])
	file_dialog.title = "向当前工程添加 PSD 图层" if append_layers else "从 PSD 新建角色"
	file_dialog.popup_centered()

## 读取 PSD、按骨骼模板自动匹配图层，然后让用户逐项确认后再装配。
func accept_psd(path: String, append_layers: bool = false) -> void:
	var reader := PsdReader.new()
	var progress := AcceptDialog.new()
	progress.title = "PSD 导入"
	progress.dialog_text = "正在读取图层…"
	progress.get_ok_button().hide()
	progress.unresizable = true
	add_child(progress)
	progress.popup_centered(Vector2i(300, 100))
	var worker := Thread.new()
	var started := worker.start(reader.load_file.bind(path))
	if started != OK:
		progress.queue_free()
		notify("无法启动 PSD 导入", true)
		return
	while worker.is_alive():
		await get_tree().create_timer(0.05).timeout
	var error: String = worker.wait_to_finish()
	progress.queue_free()
	if not error.is_empty():
		notify(error, true)
		return
	var dialog := PsdImportDialog.new()
	dialog.setup(reader, path, append_layers)
	dialog.import_requested.connect(func(chosen: Array, rig: String) -> void:
		if append_layers: append_psd_layers(path, reader.layers, chosen)
		else: apply_psd(path, reader, chosen, rig))
	add_child(dialog)
	dialog.popup_centered(Vector2i(660, 480))

func apply_psd(path: String, _reader: RefCounted, chosen: Array, rig: String) -> void:
	var model := PsdMapper.build_model(chosen, rig, path.get_basename().get_file())
	var candidate := Store.new()
	candidate.model = model
	for entry in chosen:
		candidate.images["assets/%s.png" % entry.part_id] = entry.image
	for preset in Presets.for_rig(rig):
		var clip := Templates.apply_preset(model, preset)
		if not clip.is_empty(): model.actions.append(clip)
	if model.actions.is_empty(): model.actions = [Character.action("idle", "待机", 8)]
	for binding in model.bindings:
		if not str(binding.command).begins_with("move_") and Character.find_action(model, str(binding.command)).is_empty():
			binding.command = str(model.actions[0].id)
	var source_key := "sources/" + FileAccess.get_sha256(path).left(20) + ".psd"
	candidate.sources[source_key] = FileAccess.get_file_as_bytes(path)
	var mapping := []
	for entry in chosen:
		mapping.append({"key": entry.get("key", ""), "name": entry.name, "part": entry.part_id, "role": entry.get("role", "")})
	model.modules["import.psd"] = {"source": path.get_file(), "source_file": source_key, "layers": mapping,
		"imported_at": Time.get_datetime_string_from_system()}
	model.modules["import.psd"].origin = psd_origin(chosen)
	var errors := Character.validate(model)
	if not errors.is_empty():
		notify("\n".join(errors), true)
		return
	begin_change()
	doc.restore(candidate.snapshot())
	doc.path = ""
	active_template = ""
	selected = str(model.parts[0].id)
	action_id = str(model.actions[0].id)
	frame = 0
	playing = false
	commit_change("导入 PSD")
	refresh_all()
	notify("已导入 %d 个部件与 %d 个动作" % [chosen.size(), model.actions.size()])

func psd_origin(entries: Array) -> Array:
	var bounds := Rect2(entries[0].position, entries[0].size)
	for entry in entries:
		bounds = bounds.merge(Rect2(entry.position, entry.size))
	return [bounds.get_center().x, bounds.end.y]

func append_psd_layers(path: String, all_layers: Array, chosen: Array) -> void:
	if chosen.is_empty(): return
	if doc.model.parts.size() + chosen.size() > 256:
		notify("添加后会超过 256 个部件", true)
		return
	var source_data := FileAccess.get_file_as_bytes(path)
	if source_data.is_empty():
		notify("无法读取 PSD 源文件", true)
		return
	var source_key := "sources/" + FileAccess.get_sha256(path).left(20) + ".psd"
	var origin := psd_origin(all_layers)
	for record in Store.psd_records(doc.model):
		if record is Dictionary and record.get("source_file") == source_key and Character.valid_vector(record.get("origin")):
			origin = record.origin
			break
	var ordered := chosen.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("z", 0)) < int(b.get("z", 0)))
	begin_change()
	var reference := Character.find_part(doc.model, selected)
	var mapping := []
	for entry in ordered:
		var id := Character.uid("part")
		var pivot := Vector2(entry.size) * 0.5
		var position := Vector2(entry.position) + pivot - Character.vec(origin)
		var part := Character.part(id, entry.name, "", [position.x, position.y], [pivot.x, pivot.y], 0)
		part.visible = bool(entry.get("visible", true))
		doc.model.parts.append(part)
		place_layer(part, reference)
		reference = part
		doc.images[part.asset] = entry.image
		mapping.append({"key": entry.get("key", ""), "name": entry.name, "part": id, "role": ""})
	doc.sources[source_key] = source_data
	if not doc.model.has("modules"): doc.model.modules = {}
	var settings: Dictionary = doc.model.modules.get("import.psd", {})
	var records: Array = settings.get("imports", [])
	records.append({"source": path.get_file(), "source_file": source_key, "origin": origin, "layers": mapping})
	settings.imports = records
	doc.model.modules["import.psd"] = settings
	doc.refresh_textures()
	selected = reference.id
	commit_change("添加 PSD 图层")
	refresh_all()
	notify("已添加 %d 个 PSD 图层" % chosen.size())

func accept_image(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty(): notify("图片无法读取", true); return
	if img.get_width() > 4096 or img.get_height() > 4096: notify("图片不能超过 4096 × 4096 像素", true); return
	img.convert(Image.FORMAT_RGBA8)
	var dialog := ConfirmationDialog.new()
	dialog.title = "导入预览 · " + path.get_file()
	dialog.ok_button_text = "导入为部件"
	var col := VBoxContainer.new()
	dialog.add_child(col)
	var preview := TextureRect.new()
	preview.texture = ImageTexture.create_from_image(img)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.custom_minimum_size = Vector2(340, 180)
	col.add_child(preview)
	col.add_child(label("%d × %d px" % [img.get_width(), img.get_height()], 12, ThemeKit.MUTED))
	var row := HBoxContainer.new()
	col.add_child(row)
	row.add_child(label("图集列数"))
	var cols := SpinBox.new()
	cols.min_value = 1; cols.max_value = 64; cols.value = 1
	row.add_child(cols)
	row.add_child(label("行数"))
	var rows := SpinBox.new()
	rows.min_value = 1; rows.max_value = 64; rows.value = 1
	row.add_child(rows)
	dialog.confirmed.connect(func() -> void:
		var count := int(cols.value) * int(rows.value)
		if count > 240 or img.get_width() % int(cols.value) != 0 or img.get_height() % int(rows.value) != 0:
			notify("图集尺寸必须整除行列数，最多 240 帧", true); return
		begin_change()
		var id := Character.uid("part")
		var frame_size := Vector2i(img.get_width() / int(cols.value), img.get_height() / int(rows.value))
		var p := Character.part(id, path.get_basename().get_file(), "", [0, 0], [frame_size.x / 2, frame_size.y], 5)
		doc.model.parts.append(p)
		place_layer(p, Character.find_part(doc.model, selected))
		var clip := Character.action(Character.uid("action"), p.name, count)
		for i in count:
			var asset := "assets/%s_%03d.png" % [id, i]
			doc.images[asset] = img.get_region(Rect2i(Vector2i(i % int(cols.value), i / int(cols.value)) * frame_size, frame_size))
			if i == 0: p.asset = asset
			if count > 1: Character.set_key(clip, id, i, {"asset": asset, "position": [0, 0], "rotation": 0})
		if count > 1:
			doc.model.actions.append(clip)
			action_id = clip.id
			frame = 0
		doc.refresh_textures()
		commit_change("导入图片")
		selected = id
		refresh_all()
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(400, 320))

## 预设动作库：按当前骨骼列出可用动作，勾选后一次性添加。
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
		outline_button(col, {"Godot": "Godot 角色包", "桌宠": "Windows 桌宠包", "工程": "可编辑工程副本"}[target], func() -> void:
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
		outline_button(col, "导出已导入的桌宠组合", func() -> void:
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
		outline_button(col, option[0], func() -> void:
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
	outline_button(col, "加入已有角色工程…", func() -> void:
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
	var error: String = doc.save_to(temporary)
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
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed:
		match event.keycode:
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
	if focus is LineEdit: focus.release_focus()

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

func name_field(parent: Node, value: String, callback: Callable) -> void:
	var field := LineEdit.new()
	field.text = value
	field.custom_minimum_size.y = 28
	field.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	field.focus_exited.connect(func() -> void:
		var text := field.text.strip_edges()
		if not text.is_empty() and text != value: callback.call(text))
	field.text_submitted.connect(func(_text: String) -> void: field.release_focus())
	parent.add_child(field)

func number_field(parent: Node, title: String, value: float, minimum: float, maximum: float, step: float, callback: Callable) -> SpinBox:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := label(title, 13, ThemeKit.INK_2)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 0
	row.add_child(l)
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.value = value
	spin.custom_minimum_size = Vector2(96, 26)
	spin.get_line_edit().add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	spin.value_changed.connect(callback)
	row.add_child(spin)
	return spin

func check_field(parent: Node, title: String, value: bool, callback: Callable) -> CheckBox:
	var check := CheckBox.new()
	check.text = title
	check.button_pressed = value
	check.custom_minimum_size.y = 26
	check.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_BODY))
	check.toggled.connect(callback)
	parent.add_child(check)
	return check

func remove_key() -> void:
	var clip := Character.find_action(doc.model, action_id)
	edit("删除关键帧", func() -> void:
		var keys: Array = clip.get("tracks", {}).get(selected, [])
		for i in range(keys.size() - 1, -1, -1):
			if int(keys[i].frame) == frame: keys.remove_at(i))
	rebuild_inspector()

func choose_replacement() -> void:
	file_purpose = "replace"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 部件图片"])
	file_dialog.title = "替换当前部件图片"
	file_dialog.popup_centered()

func choose_frame_replacement() -> void:
	choose_replacement()
	file_purpose = "frame_image"
	file_dialog.title = "替换第 %d 帧图片" % (frame + 1)

func replace_image(path: String, frame_only: bool = false) -> void:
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
	if p.is_empty() or clip.is_empty(): return ""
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
	var previous := str(Character.pose(clip, selected, frame - 1).get("asset", p.asset))
	if not doc.images.has(previous): return
	edit("复制上一帧图片", func() -> void:
		var asset := prepare_frame_image(false, true)
		if asset.is_empty(): return
		doc.images[asset] = doc.images[previous].duplicate()
		doc.refresh_textures())

func crop_image() -> void:
	var p := Character.find_part(doc.model, selected)
	if p.is_empty(): return
	var asset := current_asset(p)
	if (mode == 1 and pixel_frame_edit) or asset != p.asset:
		notify("逐帧图片请使用画布调整；基础图片裁边请切换到共用图片", true); return
	var img: Image = doc.images[asset]
	var used := img.get_used_rect()
	if used.size == Vector2i.ZERO: notify("图片完全透明，无可裁内容"); return
	edit("透明裁边", func() -> void:
		doc.images[asset] = img.get_region(used)
		p.pivot = [float(p.pivot[0]) - used.position.x, float(p.pivot[1]) - used.position.y]
		doc.refresh_textures())
	update_canvas()

func resize_dialog() -> void:
	var p := Character.find_part(doc.model, selected)
	if p.is_empty(): return
	var asset := current_asset(p)
	var frame_only := mode == 1 and pixel_frame_edit
	var img: Image = doc.images[asset]
	var dialog := ConfirmationDialog.new()
	dialog.title = "画布与最近邻重采样"
	var col := VBoxContainer.new()
	dialog.add_child(col)
	var w := number_field(col, "宽 / px", img.get_width(), 1, 512, 1, func(_v: float) -> void: pass)
	var h := number_field(col, "高 / px", img.get_height(), 1, 512, 1, func(_v: float) -> void: pass)
	var resample := check_field(col, "重采样像素（否则只改变画布）", false, func(_v: bool) -> void: pass)
	dialog.confirmed.connect(func() -> void:
		edit("调整图片尺寸", func() -> void:
			var next := img.duplicate() as Image
			if resample.button_pressed:
				next.resize(int(w.value), int(h.value), Image.INTERPOLATE_NEAREST)
				if not frame_only and asset == p.asset:
					p.pivot = [float(p.pivot[0]) * w.value / img.get_width(), float(p.pivot[1]) * h.value / img.get_height()]
			else:
				next = Image.create(int(w.value), int(h.value), false, Image.FORMAT_RGBA8)
				next.fill(Color.TRANSPARENT)
				next.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
			var target := prepare_frame_image(false, true) if frame_only else asset
			if target.is_empty(): return
			doc.images[target] = next
			doc.refresh_textures())
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(350, 180))

func show_controls() -> void:
	if is_instance_valid(bindings_dialog): return
	flush_field()
	bindings_dialog = preload("res://editor/bindings_dialog.gd").new()
	bindings_dialog.setup(self)
	add_child(bindings_dialog)


func rebuild_inspector() -> void:
	if inspector_panel != null: inspector_panel.render()
