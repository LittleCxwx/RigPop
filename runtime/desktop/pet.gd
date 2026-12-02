extends Node2D

## 桌宠宿主：把角色画在一个无边框、透明、置顶的窗口里。
##
const Store = preload("res://services/project_store.gd")
const View = preload("res://runtime/shared/character_view.gd")
const Character = preload("res://core/character.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const Router = preload("res://core/input_router.gd")
const ActionPlayer = preload("res://core/action_player.gd")
const Taskbar = preload("res://runtime/desktop/taskbar.gd")
const Keyboard = preload("res://runtime/desktop/keyboard.gd")
const Typing = preload("res://runtime/desktop/typing_activity.gd")
const Profiles = preload("res://core/desktop_profiles.gd")
const Workstation = preload("res://runtime/desktop/workstation.gd")
const ControlsDialog = preload("res://runtime/desktop/controls_dialog.gd")
const StatesDialog = preload("res://editor/desktop_states_dialog.gd")
const ProfilesDialog = preload("res://editor/desktop_profiles_dialog.gd")
const EffectsDialog = preload("res://editor/desktop_effects_dialog.gd")
const ThemeKit = preload("res://editor/theme.gd")
const APP_ICON = preload("res://assets/rigpop-icon.png")
const MARK = preload("res://assets/rigpop-mark.png")
const MENU_FONT = preload("res://assets/NotoSansSC-VF.ttf")

enum Mode { PET, FOCUS, FIXED }
const MODE_MENU_START := 10
const PROFILE_MENU_START := 100
const CHARACTER_MENU_START := 200
const STATE_MENU_START := 300
const SETTINGS_MENU := 6
const BACKGROUND_MOVE_DELAY := 0.2
const RESIZE_DEADZONE := 6.0
const RESIZE_DOUBLE_PIXELS := 180.0
const MIN_SCALE := 1.0
const MAX_SCALE := 8.0
const ANIMATION_MARGIN := 48.0
const LAYERED_MARGIN := 32.0

var doc: RefCounted
var view: Node2D
var canvas: SubViewport
var frame_presented := false
var surface_focused := false
var menu: PopupMenu
var tray := -1
var dragging := false
var drag_offset := Vector2i.ZERO
var mouse_region := PackedVector2Array()
var fitted_scale := 0.0
var body_bounds := Rect2()
var elapsed := 0.0
var last_tick := 0
var blocked_until := -INF
var motion_position := Vector2.ZERO
var action_id := "idle"
var states: Array = []
var state_index := 0
var state_started := 0.0
var watch_menu_clicks := false
var menu_left_down := false
var wander := false
var direction := 1.0
var router := Router.new()
var window_position := Vector2.ZERO
var actions := ActionPlayer.new()
var right_pending := false
var resizing := false
var right_origin := Vector2i.ZERO
var right_scale := 1.0
var tray_hidden := false
var mode := Mode.PET
var dock: Window
var handle := 0
var foreground_before_focus := 0
var keyboard := Keyboard.new()
var typing := Typing.new()
var workstation := Workstation.new()
var profiles: Array = []
var profile_index := 0
var previous_pointer := Vector2i.ZERO
var effect_bindings: Array = []
var custom_icon: Texture2D
var roster: Array = []
var character_index := 0
var preferences := ConfigFile.new()
var preferences_path := ""
var settings_window: Window
var explicit_controls := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var path := OS.get_executable_path().get_base_dir().path_join("character/character.rigpop.json")
	for i in range(args.size() - 1):
		if args[i] == "--character": path = args[i + 1]
	var icon_path := path.get_base_dir().get_base_dir().path_join("pet-icon.png")
	if FileAccess.file_exists(icon_path):
		var icon := Image.load_from_file(icon_path)
		if icon != null and not icon.is_empty(): custom_icon = ImageTexture.create_from_image(icon)
	doc = Store.new()
	var error: String = doc.open_file(path)
	if not error.is_empty():
		push_error(error)
		get_tree().quit(1)
		return
	load_roster(path)
	preferences_path = "user://desktop-settings/" + path.simplify_path().to_lower().sha256_text() + ".cfg"
	if FileAccess.file_exists(preferences_path): preferences.load(preferences_path)
	var start := clampi(int(preferences.get_value("bundle", "character", 0)), 0, roster.size() - 1)
	if start > 0:
		var candidate := Store.new()
		if candidate.open_file(roster[start].path).is_empty() and candidate.model.id == roster[start].id:
			doc = candidate
			character_index = start
	read_preferences()
	var window := get_window()
	handle = DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	Taskbar.hide_from_taskbar(handle, true)
	get_tree().auto_accept_quit = false
	window.min_size = Vector2i(1, 1)
	window.size = Vector2i(384, 384)
	window.borderless = true
	window.transparent = true
	window.transparent_bg = true
	window.set_flag(Window.FLAG_NO_FOCUS, true)
	window.always_on_top = bool(doc.model.desktop.always_on_top)
	window.title = "RigPop Pet · " + str(doc.model.name)
	get_viewport().transparent_bg = true
	RenderingServer.set_default_clear_color(Color.TRANSPARENT)
	var screen := DisplayServer.screen_get_usable_rect()
	window.position = screen.position + screen.size - window.size - Vector2i(60, 30)
	window_position = Vector2(window.position)
	view = View.new()
	view.model = doc.model
	view.textures = doc.textures
	view.scale = Vector2.ONE * int(doc.model.desktop.scale)
	view.position = Vector2(192, 300)
	if Taskbar.use_layered_window(handle, true):
		window.title = "RigPop Desktop Host"
		Taskbar.set_topmost(handle, window.always_on_top)
		window.transparent = false
		RenderingServer.viewport_set_update_mode(window.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_DISABLED)
		canvas = SubViewport.new()
		canvas.world_2d = World2D.new()
		canvas.transparent_bg = true
		canvas.disable_3d = true
		canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(canvas)
		canvas.add_child(view)
		Engine.max_fps = 60
		RenderingServer.frame_post_draw.connect(present_frame)
	else:
		add_child(view)
	configure_character()
	fit_window()
	update_mouse_region()
	_setup_tray.call_deferred()


func load_roster(path: String) -> void:
	roster = [{"name": doc.model.name, "id": doc.model.id, "path": path}]
	var package := path.get_base_dir().get_base_dir()
	var manifest_path := package.path_join("manifest.json")
	if not FileAccess.file_exists(manifest_path): return
	var manifest = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not manifest is Dictionary or manifest.get("target") != "桌宠" or manifest.get("id") != doc.model.id: return
	var entries = manifest.get("characters", [])
	if not entries is Array: return
	var known := {str(doc.model.id): true}
	for entry in entries.slice(0, 32):
		if not entry is Dictionary: continue
		var id := str(entry.get("id", ""))
		if not Character.safe_id(id) or known.has(id): continue
		var relative := "characters/%s/character.rigpop.json" % id
		if entry.get("path") != relative or not FileAccess.file_exists(package.path_join(relative)): continue
		roster.append({"name": str(entry.get("name", id)), "id": id, "path": package.path_join(relative)})
		known[id] = true


func read_preferences() -> void:
	var section := str(doc.model.id)
	explicit_controls = preferences.has_section_key(section, "bindings")
	if explicit_controls:
		var bindings = preferences.get_value(section, "bindings", [])
		if bindings is Array and Router.binding_error(bindings).is_empty(): doc.model.bindings = bindings
	for key in [DesktopStates.MODULE, Profiles.MODULE, DesktopStates.FX_MODULE, DesktopStates.TYPING_MODULE]:
		if preferences.has_section_key(section, key): doc.model.modules[key] = preferences.get_value(section, key)


func configure_character() -> void:
	if menu != null:
		menu.hide()
		menu.queue_free()
		menu = null
	view.model = doc.model
	view.textures = doc.textures
	view.live_effects.clear()
	view.drawn_effects.clear()
	view.secondary.reset()
	view.mirrored = false
	typing = Typing.new()
	workstation = Workstation.new()
	view.prop_pose = Callable()
	view.prop_draw = Callable()
	view.prop_bounds = Callable()
	view.prop_hands = PackedStringArray()
	actions.configure(doc.model)
	blocked_until = -INF
	wander = bool(doc.model.desktop.wander)
	states = DesktopStates.read(doc.model)
	state_index = 0
	state_started = elapsed
	effect_bindings = DesktopStates.effects(doc.model)
	var configured := Profiles.read(doc.model)
	profiles = configured.items
	if profiles.is_empty(): typing.configure(doc.model)
	else: select_profile(configured.active)
	update_pose(Vector2.ZERO)
	clear_interaction()
	configure_bindings()
	build_menu()
	add_child(menu)
	refresh_menu()


func switch_character(index: int) -> void:
	if index < 0 or index >= roster.size() or index == character_index: return
	var candidate := Store.new()
	var error := candidate.open_file(roster[index].path)
	if candidate.model.get("id") != roster[index].id or not error.is_empty():
		OS.alert("角色无法打开。\n" + error, "RigPop")
		return
	doc = candidate
	character_index = index
	preferences.set_value("bundle", "character", index)
	save_preferences()
	read_preferences()
	view.scale = Vector2.ONE * int(doc.model.desktop.scale)
	fitted_scale = 0.0
	configure_character()
	fit_window()
	update_mouse_region()
	if tray >= 0: DisplayServer.status_indicator_set_tooltip(tray, "RigPop Pet · " + str(doc.model.name))


func save_preferences() -> Error:
	var target := ProjectSettings.globalize_path(preferences_path)
	var error := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if error != OK: return error
	error = preferences.save(target + ".tmp")
	if error != OK: return error
	return DirAccess.rename_absolute(target + ".tmp", target)


func apply_setting(key: String, value: Variant) -> void:
	preferences.set_value(str(doc.model.id), key, value)
	var result := save_preferences()
	if result != OK: OS.alert("设置已应用到当前运行，无法写入本机设置目录。", "RigPop")
	var previous_state := state_index
	var previous_profile := profile_index
	read_preferences()
	configure_character()
	state_index = clampi(previous_state, 0, states.size() - 1)
	if key != Profiles.MODULE and previous_profile < profiles.size(): select_profile(previous_profile)
	refresh_menu()


func show_settings() -> void:
	var panel := AcceptDialog.new()
	panel.title = "详细设置 · " + str(doc.model.name)
	panel.ok_button_text = "关闭"
	var body := VBoxContainer.new()
	panel.add_child(body)
	var pages := [["按键控制", "bindings"], ["状态与动作", DesktopStates.MODULE], ["特效快捷键", DesktopStates.FX_MODULE]]
	if typing.clips.is_empty() or not profiles.is_empty(): pages.append(["桌宠配置", Profiles.MODULE])
	for item in pages:
		var button := Button.new()
		button.text = item[0]
		var key: String = item[1]
		button.pressed.connect(func() -> void:
			panel.queue_free()
			open_setting.call_deferred(key))
		body.add_child(button)
	panel.confirmed.connect(panel.queue_free)
	panel.canceled.connect(panel.queue_free)
	show_setting_window(panel, Vector2i(334, 176))


func open_setting(key: String) -> void:
	match key:
		"bindings":
			var dialog := ControlsDialog.new()
			dialog.setup(doc.model)
			dialog.applied.connect(func(items: Array) -> void: apply_setting(key, items))
			show_setting_window(dialog, Vector2i(570, 405))
		DesktopStates.MODULE:
			var dialog := StatesDialog.new()
			dialog.setup(doc.model)
			dialog.applied.connect(func(items: Array) -> void: apply_setting(key, {"states": items}))
			show_setting_window(dialog, StatesDialog.WINDOW_SIZE)
		Profiles.MODULE:
			var dialog := ProfilesDialog.new()
			dialog.setup(doc.model)
			dialog.saved.connect(func(items: Dictionary) -> void: apply_setting(key, items))
			show_setting_window(dialog, Vector2i(568, 360))
		DesktopStates.FX_MODULE:
			var dialog := EffectsDialog.new()
			dialog.setup(doc.model, doc.textures)
			dialog.applied.connect(func(items: Array) -> void: apply_setting(key, items))
			show_setting_window(dialog, Vector2i(770, 415))


func show_setting_window(panel: Window, popup_size: Vector2i) -> void:
	if is_instance_valid(settings_window):
		settings_window.hide()
		if not settings_window.is_queued_for_deletion(): settings_window.queue_free()
	settings_window = panel
	clear_interaction()
	if not panel.close_requested.is_connected(panel.queue_free): panel.close_requested.connect(panel.queue_free)
	panel.tree_exited.connect(func() -> void:
		if settings_window == panel:
			settings_window = null
			clear_interaction()
			if mode == Mode.FOCUS: activate_pet.call_deferred())
	panel.force_native = true
	panel.exclusive = false
	panel.transient = false
	panel.theme = ThemeKit.desktop_settings()
	add_child(panel)
	panel.popup_centered(popup_size)
	panel.grab_focus()


func present_frame() -> void:
	if canvas == null or tray_hidden: return
	var image := canvas.get_texture().get_image()
	if image == null or image.is_empty(): return
	if image.get_format() != Image.FORMAT_RGBA8: image.convert(Image.FORMAT_RGBA8)
	var result := Taskbar.present_pet(handle, image)
	if result != 1:
		push_warning("Windows layered presentation failed (%d)." % result)
		RenderingServer.frame_post_draw.disconnect(present_frame)
		restore_viewport.call_deferred()
	elif not frame_presented:
		frame_presented = true
		Taskbar.set_visible(handle, true)


func restore_viewport() -> void:
	var window := get_window()
	Taskbar.use_layered_window(handle, false)
	window.title = "RigPop Pet · " + str(doc.model.name)
	window.transparent = true
	window.size = canvas.size
	view.reparent(self, false)
	canvas.queue_free()
	canvas = null
	RenderingServer.viewport_set_update_mode(window.get_viewport_rid(), RenderingServer.VIEWPORT_UPDATE_WHEN_VISIBLE)
	update_mouse_region()
	if not tray_hidden: Taskbar.set_visible(handle, true)


func build_menu() -> void:
	menu = PopupMenu.new()
	# 轮廓穿透不能排除菜单项，菜单使用原生窗口。
	menu.force_native = true
	var font := FontVariation.new()
	font.base_font = MENU_FONT
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 500.0}
	var menu_theme := Theme.new()
	menu_theme.default_font = font
	menu_theme.default_font_size = 15
	menu.theme = menu_theme
	for label in ["桌宠模式", "聚焦模式", "固定模式"]:
		menu.add_radio_check_item(label, MODE_MENU_START + menu.item_count)
	menu.set_item_checked(0, true)
	if roster.size() > 1:
		menu.add_separator("切换角色")
		for i in roster.size():
			menu.add_radio_check_item(str(roster[i].name), CHARACTER_MENU_START + i)
			menu.set_item_checked(menu.item_count - 1, i == character_index)
	if profiles.size() > 1:
		menu.add_separator("角色配置")
		for i in profiles.size():
			menu.add_radio_check_item(str(profiles[i].name), PROFILE_MENU_START + i)
			menu.set_item_checked(menu.item_count - 1, i == profile_index)
	if states.size() > 1:
		menu.add_separator("状态")
		for i in states.size(): menu.add_radio_check_item(str(states[i].name), STATE_MENU_START + i)
	menu.add_separator()
	menu.add_item("招手", 0)
	menu.add_check_item("自由漫游", 1)
	menu.set_item_checked(menu.get_item_index(1), wander)
	menu.add_check_item("窗口置顶", 2)
	menu.set_item_checked(menu.get_item_index(2), get_window().always_on_top)
	menu.add_separator()
	menu.add_item("显示桌宠", 5)
	menu.add_item("隐藏到托盘", 4)
	menu.add_separator()
	menu.add_item("详细设置…", SETTINGS_MENU)
	menu.add_item("退出桌宠", 3)
	menu.set_item_disabled(menu.get_item_index(0), Character.find_action(doc.model, "wave").is_empty())
	menu.id_pressed.connect(menu_command)
	menu.popup_hide.connect(stop_menu_watch)


## 托盘图标：点左键唤回/隐藏窗口，右键弹出同一套菜单。
func _setup_tray() -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_STATUS_INDICATOR):
		tray = DisplayServer.create_status_indicator(custom_icon if custom_icon != null else APP_ICON,
			"RigPop Pet · " + str(doc.model.name), tray_pressed)
	refresh_menu()


func tray_pressed(mouse_button: int = MOUSE_BUTTON_LEFT, _position: Vector2i = Vector2i.ZERO) -> void:
	if mouse_button == MOUSE_BUTTON_LEFT and mode != Mode.FIXED:
		show_window(tray_hidden)
	elif mouse_button == MOUSE_BUTTON_RIGHT:
		open_menu(mode == Mode.FIXED and dock != null)


func show_window(show_it: bool) -> void:
	if not show_it and mode != Mode.FIXED and tray < 0: return
	if tray_hidden == not show_it: return
	if not Taskbar.set_visible(handle, show_it): return
	tray_hidden = not show_it
	if canvas != null:
		canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS if show_it else SubViewport.UPDATE_DISABLED
	clear_interaction()
	if tray_hidden: keyboard.stop()
	refresh_menu()
	if show_it and mode == Mode.FOCUS:
		activate_pet.call_deferred()


func refresh_menu() -> void:
	for i in 3:
		menu.set_item_checked(menu.get_item_index(MODE_MENU_START + i), mode == i)
	var selected: Dictionary = states[state_index]
	var wave := DesktopStates.resolve(doc.model, selected, "wave")
	menu.set_item_disabled(menu.get_item_index(1), mode == Mode.FIXED or workstation.active() or selected.lock_movement)
	menu.set_item_disabled(menu.get_item_index(0), workstation.active() or not DesktopStates.allows_action(selected, "wave", wave) or Character.find_action(doc.model, wave).is_empty())
	if states.size() > 1:
		for i in states.size(): menu.set_item_checked(menu.get_item_index(STATE_MENU_START + i), i == state_index)
	menu.set_item_disabled(menu.get_item_index(4), tray_hidden or (tray < 0 and mode != Mode.FIXED) or not Taskbar.available())
	menu.set_item_disabled(menu.get_item_index(5), not tray_hidden)


func open_menu(from_dock: bool = false) -> void:
	if mode == Mode.FIXED and not from_dock: return
	clear_interaction()
	if mode != Mode.FOCUS:
		remember_foreground()
	var parent: Node = dock if from_dock else self
	if canvas != null and not from_dock: menu.transient = false
	if menu.get_parent() != parent: menu.reparent(parent)
	menu.transient = canvas == null or from_dock
	menu.position = DisplayServer.mouse_get_position()
	menu.popup()
	if menu.visible and not menu.is_native_menu():
		var menu_handle := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE, menu.get_window_id())
		if canvas != null and not from_dock and get_window().always_on_top: Taskbar.set_topmost(menu_handle, true)
		watch_menu_clicks = Taskbar.watch_menu(handle, menu_handle)
		menu_left_down = Taskbar.key_down(handle, 0x01)


func stop_menu_watch() -> void:
	if watch_menu_clicks: Taskbar.watch_menu(handle, 0)
	watch_menu_clicks = false


func close_menu_on_outside_click() -> void:
	if not menu.visible or menu.is_native_menu(): return
	if watch_menu_clicks:
		if Taskbar.clicked_outside_menu(handle): menu.hide()
	else:
		var left_down := Taskbar.key_down(handle, 0x01)
		if left_down and not menu_left_down:
			if not Rect2i(menu.position, menu.size).has_point(DisplayServer.mouse_get_position()):
				menu.hide()
		menu_left_down = left_down


func remember_foreground() -> void:
	var foreground := Taskbar.other_foreground(handle)
	if foreground != 0: foreground_before_focus = foreground


func activate_pet() -> void:
	if mode != Mode.FOCUS or tray_hidden: return
	if not Taskbar.activate(handle) and canvas == null: get_window().grab_focus()


func set_mode(next: Mode) -> void:
	if mode == next:
		if mode == Mode.FOCUS: activate_pet()
		return
	var was_focused := mode == Mode.FOCUS
	if next == Mode.FOCUS: remember_foreground()
	mode = next
	clear_interaction()
	configure_bindings()
	get_window().set_flag(Window.FLAG_NO_FOCUS, mode != Mode.FOCUS)
	get_window().set_flag(Window.FLAG_MOUSE_PASSTHROUGH, mode == Mode.FIXED)
	if canvas != null: Taskbar.set_pet_mode(handle, mode)
	if mode == Mode.FIXED:
		show_dock()
	elif dock != null:
		dock.hide()
		if tray_hidden: show_window(true)
	if mode == Mode.FOCUS:
		if tray_hidden: show_window(true)
		activate_pet.call_deferred()
	elif was_focused:
		Taskbar.restore_foreground(handle, foreground_before_focus)
	refresh_menu()
	update_mouse_region()


func show_dock() -> void:
	if dock == null:
		dock = Window.new()
		dock.hide()
		dock.title = "RigPop 固定模式"
		dock.force_native = true
		dock.borderless = true
		dock.transparent = true
		dock.transparent_bg = true
		dock.always_on_top = true
		dock.unresizable = true
		dock.set_flag(Window.FLAG_NO_FOCUS, true)
		add_child(dock)
		var button := TextureButton.new()
		button.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
		button.texture_normal = custom_icon if custom_icon != null else MARK
		button.ignore_texture_size = true
		button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		button.tooltip_text = "RigPop · 桌宠菜单"
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		dock.add_child(button)
		button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		button.pressed.connect(open_menu.bind(true))
	const DOCK_SIZE := Vector2i(40, 40)
	var screen := DisplayServer.screen_get_usable_rect(get_window().current_screen)
	dock.size = DOCK_SIZE
	dock.position = Vector2i(screen.position.x + 12, screen.end.y - DOCK_SIZE.y - 12)
	dock.show()
	Taskbar.hide_from_taskbar(DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE, dock.get_window_id()))


func configure_bindings() -> void:
	router.bindings = []
	var normal_bindings: Array = [] if workstation.active() else doc.model.bindings
	var bound_movement := {}
	var key_counts := {}
	for binding in normal_bindings:
		var name := str(binding.key).to_upper()
		key_counts[name] = int(key_counts.get(name, 0)) + 1
	for binding in normal_bindings:
		if binding.gesture == "hold":
			if mode == Mode.FIXED: continue
			bound_movement[str(binding.key).to_upper()] = true
		var desktop_binding: Dictionary = binding.duplicate()
		if (binding.gesture == "tap" and DesktopStates.is_jump(binding.command)
				and key_counts[str(binding.key).to_upper()] == 1 and OS.find_keycode_from_string(binding.key) != KEY_NONE):
			desktop_binding.gesture = "press"
		router.bindings.append(desktop_binding)
	if mode != Mode.FIXED and typing.clips.is_empty() and not workstation.active() and not explicit_controls:
		for key in DesktopStates.FALLBACK_MOVEMENT:
			if not bound_movement.has(key):
				router.bindings.append({"key": key, "gesture": "hold", "command": DesktopStates.FALLBACK_MOVEMENT[key]})
	var used := {}
	for binding in router.bindings:
		used[str(binding.key).to_upper()] = true
	for group in [[states, DesktopStates.COMMAND_PREFIX], [effect_bindings, DesktopStates.FX_PREFIX]]:
		var items: Array = group[0]
		for i in items.size():
			if not items[i] is Dictionary: continue
			var code := OS.find_keycode_from_string(str(items[i].get("key", "")))
			if code == KEY_NONE or code == KEY_ESCAPE: continue
			var key := OS.get_keycode_string(code)
			if used.has(key.to_upper()): continue
			used[key.to_upper()] = true
			router.bindings.append({"key": key, "gesture": "press", "command": str(group[1]) + str(i)})
	keyboard.configure(handle, router.bindings if mode != Mode.FOCUS else [],
		not typing.clips.is_empty() or workstation.is_keyboard(), mode == Mode.FOCUS, workstation.layout_keys())
	if tray_hidden or is_instance_valid(settings_window): keyboard.stop()


func clear_interaction() -> void:
	router.clear()
	if tray_hidden or is_instance_valid(settings_window): keyboard.stop()
	else: keyboard.reset()
	dragging = false
	right_pending = false
	resizing = false


func menu_command(id: int) -> void:
	if id >= CHARACTER_MENU_START and id < CHARACTER_MENU_START + roster.size():
		switch_character.call_deferred(id - CHARACTER_MENU_START)
		return
	if id >= STATE_MENU_START and id < STATE_MENU_START + states.size():
		execute(DesktopStates.COMMAND_PREFIX + str(id - STATE_MENU_START))
		return
	if id >= PROFILE_MENU_START and id < PROFILE_MENU_START + profiles.size():
		select_profile(id - PROFILE_MENU_START)
		return
	match id:
		0: execute("wave")
		1:
			if mode == Mode.FIXED: return
			wander = not wander
			menu.set_item_checked(menu.get_item_index(1), wander)
		2:
			get_window().always_on_top = not get_window().always_on_top
			if canvas != null: Taskbar.set_topmost(handle, get_window().always_on_top)
			menu.set_item_checked(menu.get_item_index(2), get_window().always_on_top)
		3: get_tree().quit()
		4: show_window(false)
		5: show_window(true)
		SETTINGS_MENU: show_settings.call_deferred()
		MODE_MENU_START, MODE_MENU_START + 1, MODE_MENU_START + 2:
			set_mode.call_deferred((id - MODE_MENU_START) as Mode)


func select_profile(index: int) -> void:
	profile_index = index
	workstation = Workstation.new()
	workstation.setup(doc.model, profiles[index])
	view.prop_pose = workstation.pose if workstation.kind == "tablet" else Callable()
	view.prop_draw = workstation.draw if workstation.active() else Callable()
	view.prop_bounds = workstation.bounds if workstation.active() else Callable()
	view.prop_hands = workstation.hands if workstation.active() else PackedStringArray()
	view.secondary.reset()
	previous_pointer = DisplayServer.mouse_get_position()
	if workstation.active(): view.mirrored = false
	if menu == null: return
	clear_interaction()
	actions.configure(doc.model)
	configure_bindings()
	for i in profiles.size():
		var menu_index := menu.get_item_index(PROFILE_MENU_START + i)
		if menu_index >= 0: menu.set_item_checked(menu_index, i == profile_index)
	refresh_menu()


func execute(command: String) -> void:
	if not actions.active.is_empty(): return
	if command.begins_with(DesktopStates.FX_PREFIX):
		if not states[state_index].allow_effects: return
		var index := command.trim_prefix(DesktopStates.FX_PREFIX).to_int()
		if index >= 0 and index < effect_bindings.size():
			view.trigger_effect(effect_bindings[index])
		return
	if command.begins_with(DesktopStates.COMMAND_PREFIX):
		var next := command.trim_prefix(DesktopStates.COMMAND_PREFIX).to_int()
		if next >= 0 and next < states.size() and next != state_index:
			var was_locked: bool = states[state_index].lock_movement
			state_index = next
			state_started = elapsed
			if was_locked or states[state_index].lock_movement: router.clear()
			refresh_menu()
		return
	var selected: Dictionary = states[state_index]
	var resolved := DesktopStates.resolve(doc.model, selected, command)
	if workstation.active() or not DesktopStates.allows_action(selected, command, resolved): return
	if actions.play(resolved, DesktopStates.ACTION_LIMIT):
		action_id = resolved
		var clip := Character.find_action(doc.model, resolved)
		blocked_until = elapsed + minf(DesktopStates.ACTION_LIMIT, float(clip.frames) / maxf(1.0, float(clip.fps)))
		router.clear()


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	var duration := float(now - last_tick) / 1000000.0 if last_tick > 0 else delta
	last_tick = now
	step_runtime(duration)


func step_runtime(delta: float) -> void:
	if view == null: return
	close_menu_on_outside_click()
	if tray_hidden or is_instance_valid(settings_window): return
	if canvas != null:
		# A non-activating Win32 window can lose button-up when the cursor leaves it.
		if dragging and not Taskbar.key_down(handle, 0x01): dragging = false
		if right_pending and not Taskbar.key_down(handle, 0x02): finish_right(DisplayServer.mouse_get_position())
		if mode == Mode.FOCUS:
			var focused := Taskbar.pet_has_focus(handle)
			if surface_focused and not focused: clear_interaction()
			surface_focused = focused
			if Taskbar.take_exit_focus_request(handle): set_mode(Mode.PET)
	elapsed += delta
	actions.advance(delta)
	var allow_interaction: bool = states[state_index].allow_interaction
	if not typing.clips.is_empty(): typing.advance(delta, keyboard.typing_activity() if allow_interaction else 0)
	if workstation.active():
		var pointer := DisplayServer.mouse_get_position()
		var pen := allow_interaction and workstation.kind == "tablet" and not dragging and not right_pending and not menu.visible \
			and (mode != Mode.FOCUS or Taskbar.pet_has_focus(handle)) and Taskbar.key_down(handle, 0x01)
		workstation.advance(delta, keyboard.typing_activity() if workstation.kind == "masked" and allow_interaction else 0,
			keyboard.desk_key_pulses() if allow_interaction else 0, pen, Vector2(pointer - previous_pointer) / view.scale.x)
		previous_pointer = pointer
	var accepting_input: bool = actions.active.is_empty() and not menu.visible
	if mode != Mode.FOCUS:
		for command in keyboard.poll(router, elapsed, accepting_input, blocked_until): execute(command)
	if accepting_input:
		for command in router.advance(elapsed): execute(command)
	var window := get_window()
	var previous_origin := Vector2(window.position) + view.position
	var move_cutoff := elapsed - BACKGROUND_MOVE_DELAY if mode == Mode.PET else INF
	var movement_locked: bool = not actions.active.is_empty() or states[state_index].lock_movement
	var moving: Vector2 = Vector2.ZERO if movement_locked else router.movement(move_cutoff)
	if right_pending: resize_from_pointer(DisplayServer.mouse_get_position())
	if dragging:
		var target := DisplayServer.mouse_get_position() - drag_offset - Vector2i(view.position.round())
		if target != window.position: window.position = target
		window_position = Vector2(window.position)
	elif not menu.visible and not right_pending and mode != Mode.FIXED:
		if wander and moving == Vector2.ZERO and not movement_locked and not workstation.active(): moving.x = direction
	if moving != Vector2.ZERO and not dragging and not right_pending and not menu.visible:
		window_position += moving * 90 * delta
		var screen := DisplayServer.screen_get_usable_rect(window.current_screen)
		var origin := window_position + view.position
		var low := Vector2(screen.position) - Vector2(90, 90) - body_bounds.position
		var high := (Vector2(screen.end) + Vector2(90, 60) - body_bounds.end).max(low)
		if moving.x * direction > 0 and (origin.x <= low.x or origin.x >= high.x): direction *= -1
		window_position = origin.clamp(low, high) - view.position
		var target := Vector2i(window_position.round())
		if window.position != target: window.position = target
	if moving.x != 0: view.mirrored = moving.x < 0
	update_pose(moving)
	var travel := (Vector2(window.position) + view.position - previous_origin) / view.scale.x
	motion_position += travel
	var drag_speed := travel.x / delta if dragging and delta > 0.0 else 0.0
	if workstation.is_keyboard(): view.refresh_effects()
	else: view.refresh_motion(delta, motion_position, drag_speed)
	var body_points := artwork_points(false)
	fit_bounds(body_points)
	update_mouse_region(body_points)


func update_pose(moving: Vector2) -> void:
	if workstation.is_keyboard():
		view.action_id = ""
		view.frame = 0.0
		view.layers = []
		action_id = "idle"
		return
	var selected: Dictionary = states[state_index]
	var state_clip := Character.find_action(doc.model, selected.clip)
	var primary := actions.primary()
	var use_state_pose: bool = primary.is_empty() and not selected.overlay and not state_clip.is_empty() and moving == Vector2.ZERO
	var typing_id := str(typing.clip.get("id", ""))
	var use_typing := primary.is_empty() and not use_state_pose and moving == Vector2.ZERO and not typing_id.is_empty() \
		and bool(selected.allow_interaction) and DesktopStates.allows_action(selected, typing_id, typing_id)
	var base_id := DesktopStates.resolve(doc.model, selected, "walk" if moving != Vector2.ZERO else "idle")
	var clip := Character.find_action(doc.model, base_id)
	if not primary.is_empty():
		clip = primary.clip
	elif use_state_pose:
		clip = state_clip
	elif use_typing:
		clip = typing.clip
	if clip.is_empty() and not doc.model.actions.is_empty():
		clip = doc.model.actions[0]
	base_id = str(clip.get("id", base_id))
	view.action_id = base_id
	view.layers = actions.layers()
	if selected.overlay and not state_clip.is_empty():
		view.layers.push_front({"clip": state_clip, "merge_pose": true,
			"frame": DesktopStates.pose_frame(state_clip, elapsed - state_started)})
	action_id = str(actions.active.back().clip.id) if not actions.active.is_empty() else base_id
	var clock: float = float(primary.clock) if not primary.is_empty() else elapsed
	if use_state_pose:
		view.frame = View.sample_frame(clip, elapsed - state_started) if clip.get("loop", false) else float(clip.frames) - 1.0
	elif use_typing:
		view.frame = View.sample_frame(clip, typing.clock, clip.loop)
	else:
		view.frame = View.sample_frame(clip, clock, primary.is_empty())


func artwork_points(include_effects: bool = true) -> PackedVector2Array:
	var clip := Character.find_action(doc.model, view.action_id)
	var transforms: Dictionary = view.pose_transforms()
	var points := PackedVector2Array()
	for p in doc.model.parts:
		var pose := Character.layered_pose(clip, p.id, view.frame, {}, 0, view.layers)
		if not transforms.has(p.id) or not Character.visible_with_parent(doc.model, p, clip, view.frame, {}, 0, view.layers): continue
		var asset := str(pose.get("asset", p.asset))
		if not doc.images.has(asset): continue
		var used: Rect2i = doc.images[asset].get_used_rect()
		if used.size == Vector2i.ZERO: continue
		for point in view.art_outline(p, Rect2(used)):
			var pos: Vector2 = transforms[p.id] * point
			if view.mirrored: pos.x = -pos.x
			points.append(pos * view.scale)
	if workstation.active():
		var bounds: Rect2 = workstation.bounds().grow(2)
		for point in [bounds.position, bounds.end, Vector2(bounds.position.x, bounds.end.y), Vector2(bounds.end.x, bounds.position.y)]:
			points.append(point * view.scale)
	if include_effects:
		append_effect_points(points)
	return points


func append_effect_points(points: PackedVector2Array) -> void:
	for cell in view.drawn_effects:
		var box: Rect2 = cell.box
		for corner in [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]:
			points.append(corner * view.scale)


func fit_window() -> void:
	fit_bounds(artwork_points(false))


func canvas_size() -> Vector2i:
	return canvas.size if canvas != null else get_window().size


func fit_bounds(body_points: PackedVector2Array) -> void:
	if not body_points.is_empty():
		body_bounds = Rect2(body_points[0], Vector2.ZERO)
		for point in body_points: body_bounds = body_bounds.expand(point)
		body_bounds = body_bounds.grow(24)
	var effects := PackedVector2Array()
	append_effect_points(effects)
	if body_points.is_empty() and effects.is_empty(): return
	var bounds := body_bounds if not body_points.is_empty() else Rect2(effects[0], Vector2.ZERO)
	for point in effects: bounds = bounds.expand(point)
	var window := get_window()
	var current := Rect2(-view.position, Vector2(canvas_size()))
	var margin := (LAYERED_MARGIN if canvas != null else ANIMATION_MARGIN) * view.scale.x
	if not resizing and fitted_scale != view.scale.x:
		bounds = bounds.grow(maxf(24, margin))
		fitted_scale = view.scale.x
	else:
		bounds = bounds.grow(4)
		if current.encloses(bounds): return
		# Extend only the edges reached by oversized custom art or effects.
		var start := Vector2(bounds.position.x - margin if bounds.position.x < current.position.x else current.position.x,
			bounds.position.y - margin if bounds.position.y < current.position.y else current.position.y)
		var end := Vector2(bounds.end.x + margin if bounds.end.x > current.end.x else current.end.x,
			bounds.end.y + margin if bounds.end.y > current.end.y else current.end.y)
		bounds = Rect2(start, end - start)
	var previous := window.position
	var origin := Vector2(previous) + view.position
	view.position = -bounds.position.floor()
	var next_size := Vector2i(bounds.end.ceil() + view.position).max(Vector2i(64, 64))
	var next_position := Vector2i((origin - view.position).round())
	if canvas != null:
		if canvas.size != next_size: canvas.size = next_size
	if window.size != next_size: window.size = next_size
	if window.position != next_position: window.position = next_position
	window_position += Vector2(window.position - previous)


func update_mouse_region(body_points: PackedVector2Array = PackedVector2Array()) -> void:
	if canvas != null or mode == Mode.FIXED: return
	var points := body_points.duplicate() if not body_points.is_empty() else artwork_points(false)
	append_effect_points(points)
	for i in points.size(): points[i] += view.position
	var region := Geometry2D.convex_hull(points) if points.size() >= 3 else PackedVector2Array()
	for i in region.size(): region[i] = region[i].round()
	if region == mouse_region: return
	mouse_region = region
	DisplayServer.window_set_mouse_passthrough(region)


func resize_from_pointer(pointer: Vector2i) -> void:
	if not right_pending: return
	if pointer.distance_to(right_origin) > RESIZE_DEADZONE: resizing = true
	if not resizing: return
	var distance := float(right_origin.y - pointer.y)
	var travel := signf(distance) * maxf(0.0, absf(distance) - RESIZE_DEADZONE)
	var next := clampf(right_scale * pow(2.0, travel / RESIZE_DOUBLE_PIXELS), MIN_SCALE, MAX_SCALE)
	if not is_equal_approx(view.scale.x, next):
		view.scale = Vector2.ONE * next
		fit_window()


func finish_right(pointer: Vector2i) -> void:
	if not right_pending: return
	resize_from_pointer(pointer)
	var clicked := not resizing
	right_pending = false
	resizing = false
	if clicked:
		open_menu()
	else:
		fitted_scale = 0.0
		fit_window()


func _input(event: InputEvent) -> void:
	if is_instance_valid(settings_window): return
	if view == null or tray_hidden or mode == Mode.FIXED or menu.visible: return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			if dragging:
				drag_offset = DisplayServer.mouse_get_position() - get_window().position - Vector2i(view.position.round())
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				right_pending = true
				resizing = false
				right_origin = DisplayServer.mouse_get_position()
				right_scale = view.scale.x
			else: finish_right(DisplayServer.mouse_get_position())
			return
	if event is InputEventKey and not event.echo:
		if mode != Mode.FOCUS: return
		if event.pressed and event.keycode == KEY_ESCAPE:
			set_mode(Mode.PET)
			return
	var key := Router.key_from_event(event)
	if not key.is_empty() and actions.active.is_empty():
		for command in router.feed(key, event.pressed, elapsed): execute(command)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		clear_interaction()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		# 关窗不退出，改为缩回托盘，避免误点就把桌宠关掉。
		if tray >= 0: show_window(false)
		else: get_tree().quit()

func _exit_tree() -> void:
	if canvas != null:
		if RenderingServer.frame_post_draw.is_connected(present_frame):
			RenderingServer.frame_post_draw.disconnect(present_frame)
		Taskbar.use_layered_window(handle, false)
	keyboard.stop()
	stop_menu_watch()
	if tray >= 0:
		DisplayServer.delete_status_indicator(tray)
		tray = -1
