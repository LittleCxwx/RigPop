extends Control

const Character = preload("res://core/character.gd")
const Store = preload("res://services/project_store.gd")
const Templates = preload("res://services/templates.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const DesktopStatesDialog = preload("res://editor/desktop_states_dialog.gd")
const Presets = preload("res://core/presets.gd")
const Rig = preload("res://core/rig.gd")
const PsdReader = preload("res://services/psd_reader.gd")
const PsdMapper = preload("res://services/psd_mapper.gd")
const PsdImportDialog = preload("res://editor/psd_import_dialog.gd")
const PresetStore = preload("res://services/preset_store.gd")
const History = preload("res://core/history.gd")
const ThemeKit = preload("res://editor/theme.gd")
const Icons = preload("res://editor/icons.gd")
const InspectorPanel = preload("res://editor/inspector_panel.gd")
const WorkspaceLayout = preload("res://editor/workspace_layout.gd")
const Exporter = preload("res://exporters/package_exporter.gd")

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
var stored_dirty := true
var data_root := ""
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
var building := false
var recent_paths: Array[String] = []

func _ready() -> void:
	if OS.has_feature("desktop_host"):
		get_tree().change_scene_to_file.call_deferred("res://runtime/desktop/pet.tscn")
		return
	theme = ThemeKit.make()
	inspector_panel = InspectorPanel.new(self)
	get_tree().auto_accept_quit = false
	data_root = (OS.get_executable_path().get_base_dir() if not OS.has_feature("editor") else ProjectSettings.globalize_path("res://")).path_join("portable_data")
	var data_error := DirAccess.make_dir_recursive_absolute(data_root)
	doc = Templates.make("oc")
	var recent_data = JSON.parse_string(FileAccess.get_file_as_string(data_root.path_join("recent.json"))) if FileAccess.file_exists(data_root.path_join("recent.json")) else null
	if recent_data is Array:
		for item in recent_data:
			if item is String and FileAccess.file_exists(item) and recent_paths.size() < 12: recent_paths.append(item)
	if not recent_paths.is_empty() and not "--verify-install" in OS.get_cmdline_user_args():
		var last := Store.new()
		if last.open_file(recent_paths[0]).is_empty(): doc = last
	# 启动时的内容就是基线：默认模板或刚打开的文件都还没有"改动"。
	# 脏标记只由 fingerprint 与基线比较得出，所以撤销回原状会自动变回已保存。
	doc.saved_fingerprint = doc.fingerprint()
	build_ui()
	refresh_all()
	confirm.canceled.connect(refresh_library)
	if "--verify-install" in OS.get_cmdline_user_args(): verify_install.call_deferred()
	if data_error != OK:
		notify("便携目录不可写，请使用另存为选择可写目录", true)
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
	var pending: Array = doc.model.parts.duplicate()
	var items := {"": root}
	for _pass in pending.size() + 1:
		for i in range(pending.size() - 1, -1, -1):
			var p: Dictionary = pending[i]
			if not items.has(p.parent): continue
			var item := tree.create_item(items[p.parent])
			item.set_text(0, p.name)
			if p.get("kind", "part") == "joint": item.set_icon(0, Icons.get_icon("bone", 14))
			item.set_metadata(0, p.id)
			item.set_custom_color(0, ThemeKit.INK if p.visible else ThemeKit.MUTED)
			item.add_button(0, Icons.get_icon("eye", 14, ThemeKit.INK_2 if p.visible else ThemeKit.MUTED),
				0, false, "隐藏部件" if p.visible else "显示部件")
			items[p.id] = item
			if p.id == selected: item.select(0)
			pending.remove_at(i)
	building = old
	tree.ensure_cursor_is_visible.call_deferred()

func refresh_library() -> void:
	library_picker.clear()
	library_picker.add_item(doc.model.name)
	library_picker.set_item_metadata(0, "")
	var listed := {doc.path: true}
	for path in recent_paths:
		if listed.has(path.get_base_dir()): continue
		var metadata = JSON.parse_string(FileAccess.get_file_as_string(path))
		if metadata is Dictionary:
			library_picker.add_item(str(metadata.get("name", path.get_base_dir().get_file())))
			library_picker.set_item_metadata(library_picker.item_count - 1, path)
			listed[path.get_base_dir()] = true
	var dir := DirAccess.open(data_root)
	if dir == null: return
	for folder in dir.get_directories():
		var path := data_root.path_join(folder).path_join("character.rigpop.json")
		if FileAccess.file_exists(path) and not listed.has(path.get_base_dir()):
			var data = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary:
				library_picker.add_item(str(data.get("name", folder)))
				library_picker.set_item_metadata(library_picker.item_count - 1, path)

func select_part(id: String) -> void:
	selected = id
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

func begin_pixel_stroke() -> void:
	playing = false
	begin_change()
	if not pixel_frame_edit: return
	var asset := prepare_frame_image()
	if not asset.is_empty() and pixel.image != doc.images[asset]:
		var pan: Vector2 = pixel.pan
		pixel.set_image(doc.images[asset])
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
	var p := Character.find_part(doc.model, id)
	if p.is_empty(): return
	var transforms := Character.transforms(doc.model, Character.find_action(doc.model, action_id), frame)
	if transforms.has(p.parent):
		var parent: Transform2D = transforms[p.parent]
		offset = parent.basis_xform_inv(offset)
	if key_edit:
		var clip := Character.find_action(doc.model, action_id)
		var pose := Character.pose(clip, id, frame)
		pose.position = [pose.position[0] + offset.x, pose.position[1] + offset.y]
		Character.set_key(clip, id, frame, pose)
	else:
		p.position = [p.position[0] + offset.x, p.position[1] + offset.y]
	update_canvas()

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

func load_project(path: String) -> void:
	var next := Store.new()
	var error := next.open_file(path)
	if not error.is_empty(): notify(error, true); return
	doc = next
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

func show_new() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "新建角色"
	dialog.min_size = Vector2i(400, 200)
	var col := VBoxContainer.new()
	dialog.add_child(col)
	outline_button(col, "三头身 OC 底模 · 分层人形与可换配饰", func() -> void: dialog.hide(); guard(func() -> void: new_character("oc")))
	outline_button(col, "Kiki · Q 版赛博松鼠（完整立绘动画）", func() -> void: dialog.hide(); guard(func() -> void: new_character("kiki")))
	outline_button(col, "蓝衣冒险家 · Q 版人形（含动作与表情）", func() -> void: dialog.hide(); guard(func() -> void: new_character("adventurer")))
	outline_button(col, "灵犀 · 四足小兽（含预设动作）", func() -> void: dialog.hide(); guard(func() -> void: new_character("lingxi")))
	outline_button(col, "果冻团子 · 非人形", func() -> void: dialog.hide(); guard(func() -> void: new_character("slime")))
	outline_button(col, "人形基础 · 分部件骨架", func() -> void: dialog.hide(); guard(func() -> void: new_character("traveler")))
	outline_button(col, "从 PSD 导入分层角色", func() -> void: dialog.hide(); guard(import_psd))
	outline_button(col, "空白角色", func() -> void: dialog.hide(); guard(func() -> void: new_character("empty")))
	add_child(dialog)
	dialog.popup_centered()
	dialog.canceled.connect(dialog.queue_free)
	dialog.confirmed.connect(dialog.queue_free)

func new_character(kind: String) -> void:
	doc = Templates.make(kind)
	if kind == "empty":
		doc.model = Character.empty("未命名角色")
		doc.model.actions = [Character.action("idle", "待机")]
		for binding in doc.model.bindings:
			if binding.command == "wave": binding.command = "idle"
		doc.images.clear()
		doc.refresh_textures()
	history = History.new()
	frame = 0
	action_id = "idle"
	refresh_all()
	if mode == 2: game_world.configure(doc.model, doc.textures)

func duplicate_character() -> void:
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

func import_psd() -> void:
	file_purpose = "psd"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.psd ; Photoshop 分层文件"])
	file_dialog.title = "导入 PSD 分层角色"
	file_dialog.popup_centered()

## 读取 PSD、按骨骼模板自动匹配图层，然后让用户逐项确认后再装配。
func accept_psd(path: String) -> void:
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
	dialog.setup(reader, path)
	dialog.import_requested.connect(func(chosen: Array, rig: String) -> void:
		apply_psd(path, reader, chosen, rig))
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
	var errors := Character.validate(model)
	if not errors.is_empty():
		notify("\n".join(errors), true)
		return
	begin_change()
	doc.restore(candidate.snapshot())
	doc.path = ""
	selected = str(model.parts[0].id)
	action_id = str(model.actions[0].id)
	frame = 0
	playing = false
	commit_change("导入 PSD")
	refresh_all()
	notify("已导入 %d 个部件与 %d 个动作" % [chosen.size(), model.actions.size()])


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
				var designer := preload("res://editor/desktop_icon_dialog.gd").new()
				designer.theme = theme
				designer.export_selected.connect(func(icon: Image) -> void: choose_export_directory(target, icon))
				add_child(designer)
				designer.popup_centered()
			else:
				choose_export_directory(target), "export")
	add_child(dialog)
	dialog.popup_centered(Vector2i(350, 180))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)

func choose_export_directory(target: String, icon: Image = null) -> void:
	export_kind = target
	export_icon = icon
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
	var result: Dictionary = Exporter.export_package(doc, directory, export_kind, export_icon)
	export_icon = null
	if not result.error.is_empty(): notify(result.error, true)
	else: notify("导出完成  ·  " + result.path)

func show_desktop_states() -> void:
	var dialog := DesktopStatesDialog.new()
	dialog.theme = theme
	dialog.setup(doc.model)
	dialog.applied.connect(func(items: Array) -> void:
		edit("修改桌宠状态", func() -> void:
			doc.model.modules[DesktopStates.MODULE] = {"states": items})
		if desktop_pid > 0 and OS.is_process_running(desktop_pid):
			notify("桌宠状态已设置，重新启动试演后生效"))
	add_child(dialog)
	dialog.popup_centered(Vector2i(650, 420))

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
			KEY_Z: undo(); get_viewport().set_input_as_handled()
			KEY_Y: redo(); get_viewport().set_input_as_handled()

func flush_field() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit: focus.release_focus()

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
