extends RefCounted

const ThemeKit = preload("res://editor/theme.gd")
const Icons = preload("res://editor/icons.gd")
const ConfirmBox = preload("res://editor/confirm_box.gd")
const Stage = preload("res://editor/stage.gd")
const LayerTree = preload("res://editor/layer_tree.gd")
const PixelCanvas = preload("res://editor/pixel_canvas.gd")
const Timeline = preload("res://editor/timeline.gd")
const Character = preload("res://core/character.gd")

const RAIL_WIDTH := 218
const INSPECTOR_WIDTH := 276
const MODE_TITLES := ["角色与动作", "像素画板", "游戏试演", "桌宠试演"]

var app: Control

func _init(editor: Control) -> void:
	app = editor

func build() -> void:
	app.building = true
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	app.add_child(root)

	build_topbar(root)

	var middle := VBoxContainer.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 0)
	root.add_child(middle)

	app.body_split = HBoxContainer.new()
	app.body_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	app.body_split.add_theme_constant_override("separation", 0)
	middle.add_child(app.body_split)

	build_library(app.body_split)

	app.work_split = HBoxContainer.new()
	app.work_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.work_split.add_theme_constant_override("separation", 0)
	app.body_split.add_child(app.work_split)

	build_workspace(app.work_split)
	build_inspector(app.work_split)
	build_timeline(middle)
	build_footer(root)
	build_dialogs()
	app.building = false

# --- 顶栏：品牌、模式页签、文档名与全局动作全部收在一行 -------------------

func build_topbar(root: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	var style := ThemeKit.flat(ThemeKit.SURFACE, 0)
	style.border_width_bottom = 1
	style.border_color = ThemeKit.LINE
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size.y = 50
	root.add_child(panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	app.controls.inset(panel, 14, 10, 0, 0).add_child(row)

	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 8)
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(brand)
	# 品牌标记：作者自己的像素图标，按 2 倍资源 + 双线性缩到 26×24。
	var mark := TextureRect.new()
	mark.texture = load("res://assets/rigpop-mark.png")
	mark.custom_minimum_size = Vector2(26, 24)
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_SCALE
	mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(mark)
	var wordmark = app.controls.label("RigPop", 16, ThemeKit.INK)
	wordmark.add_theme_font_override("font", ThemeKit.font(ThemeKit.W_TITLE))
	app.controls.resize_label(wordmark)
	wordmark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(wordmark)

	divider(row)
	var icons := ["person_standing", "pencil", "gamepad_2", "monitor"]
	var modes := ButtonGroup.new()
	for i in MODE_TITLES.size():
		var tab: Button = app.controls.tab_button(row, MODE_TITLES[i], app.set_mode.bind(i))
		tab.button_group = modes
		tab.icon = Icons.get_icon(icons[i], 16)
		tab.add_theme_constant_override("h_separation", 7)
		tab.custom_minimum_size.y = 49
		app.mode_buttons.append(tab)
	divider(row)
	app.undo_button = app.controls.tool_button(row, "undo", "撤销  Ctrl+Z", app.undo)
	app.redo_button = app.controls.tool_button(row, "redo", "重做  Ctrl+Y", app.redo)
	for child in [app.undo_button, app.redo_button]:
		child.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hspace(row, 8)
	var doc := HBoxContainer.new()
	doc.add_theme_constant_override("separation", 7)
	doc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	doc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(doc)
	app.title_label = app.controls.label("", 13, ThemeKit.INK_2)
	app.title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	app.title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	doc.add_child(app.title_label)
	app.dirty_dot = app.controls.mark_dot()
	doc.add_child(app.dirty_dot)

	hspace(row, 16)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 2)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(actions)
	app.appearance.toggle = app.controls.tool_button(actions, "sun", "", app.appearance.switch_theme)
	app.appearance.refresh_icon()
	divider(actions)
	app.controls.tool_button(actions, "open", "打开可编辑角色工程  Ctrl+O", app.open_project)
	app.save_button = app.controls.tool_button(actions, "save", "保存工程  Ctrl+S · 另存为  Ctrl+Shift+S", app.save_project)
	hspace(actions, 6)
	var export = app.controls.primary_button(actions, "导出", app.show_export)
	export.icon = Icons.get_icon("export", 16, Color.WHITE)
	export.tooltip_text = "导出 Godot 角色包、桌宠包或工程副本"
	for child in actions.get_children():
		if child is Button: child.size_flags_vertical = Control.SIZE_SHRINK_CENTER

# --- 左栏：角色库、部件层级、导入入口 -----------------------------------

func build_library(parent: Node) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = RAIL_WIDTH
	app.library_panel = panel
	var style := ThemeKit.flat(ThemeKit.PAPER, 0)
	style.border_width_right = 1
	style.border_color = ThemeKit.LINE
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	var inset = app.controls.inset(panel, 10, 10, 6, 6)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_child(col)

	var library := HBoxContainer.new()
	library.add_theme_constant_override("separation", 2)
	col.add_child(library)
	app.controls.heading(library, "角色库")
	small_tool(library, "copy", "复制当前角色", app.duplicate_character)
	small_tool(library, "open", "打开本机存档文件夹", app.open_library_folder)
	app.library_picker = OptionButton.new()
	app.library_picker.fit_to_longest_item = false
	app.library_picker.clip_text = true
	app.library_picker.custom_minimum_size = Vector2(0, 28)
	app.library_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.library_picker.tooltip_text = "切换内置模板或打开本机工程"
	app.library_picker.item_selected.connect(app.select_library_item)
	col.add_child(app.library_picker)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	col.add_child(row)
	var fresh = app.controls.outline_button(row, "新建", app.show_new, "new")
	fresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	build_import(row)
	col.add_child(HSeparator.new())

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 2)
	col.add_child(header)
	app.controls.heading(header, "图层")
	var hierarchy := ButtonGroup.new()
	for i in 2:
		var option: Button = app.controls.tab_button(header, ["层级", "顺序"][i], func() -> void:
			app.tree.hierarchy = i == 0
			app.rebuild_tree())
		option.custom_minimum_size.y = 28
		option.tooltip_text = ["按父子关系显示 · 拖到行中心绑定父节点", "按绘制层级显示 · 拖动调整遮挡顺序"][i]
		option.button_group = hierarchy
		option.set_pressed_no_signal(i == 0)

	app.layer_panel.build_filter(col)
	var layer_actions := HBoxContainer.new()
	layer_actions.add_theme_constant_override("separation", 2)
	small_tool(layer_actions, "new", "新建图层", app.add_part)
	small_tool(layer_actions, "type", "新建文字或气泡", app.show_text_layer)
	app.add_joint_button = small_tool(layer_actions, "bone", "添加关节 · 控制绑定图层的移动和旋转", app.add_joint)
	small_tool(layer_actions, "trash", "删除选中部件（可撤销）", app.delete_part)

	app.controls.expand(layer_actions)
	app.layer_panel.style_button = small_tool(layer_actions, "sliders_horizontal", "图层样式 · 混合、滤镜与投影", func() -> void: app.show_layer_style(app.selected))

	app.tree = LayerTree.new()
	app.tree.item_collapsed.connect(app.layer_panel.remember_fold)
	app.tree.layer_dropped.connect(app.move_layer)
	app.tree.layer_parent_dropped.connect(app.bind_layer)
	app.tree.rename_requested.connect(app.rename_layer)
	app.tree.menu_requested.connect(app.show_layer_menu)
	app.tree.opaque_requested.connect(app.select_layer_pixels)
	app.tree.add_theme_constant_override("item_margin", 14)
	app.tree.add_theme_constant_override("draw_relationship_lines", 1)
	app.tree.custom_minimum_size.y = 68
	app.tree.hide_root = true
	app.tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	app.tree.button_clicked.connect(func(item: TreeItem, _column: int, button_id: int, mouse: int) -> void:
		if mouse != MOUSE_BUTTON_LEFT: return
		var id := str(item.get_metadata(0))
		if item.get_meta("reference", false):
			app.references.toggle_visibility.call_deferred(id)
			return
		if button_id == 2:
			app.toggle_layer_lock.call_deferred(id)
			return
		var part := Character.find_part(app.doc.model, id)
		if part.is_empty(): return
		if button_id == 1:
			app.toggle_layer_mask.call_deferred(str(part.id))
			return
		app.edit("切换可见性", func() -> void: part.visible = not part.visible)
		app.rebuild_tree.call_deferred()
		app.rebuild_inspector.call_deferred())
	app.tree.item_selected.connect(func() -> void:
		if app.building: return
		var item: TreeItem = app.tree.get_selected()
		if item != null:
			# Selection rebuilds the tree; wait until Godot finishes using the clicked item.
			app.select_part.call_deferred(str(item.get_metadata(0))))
	col.add_child(app.tree)
	col.add_child(layer_actions)
	col.add_child(HSeparator.new())
	app.controls.action_row(col, "控制绑定", "keys", app.show_controls)

func build_import(row: HBoxContainer) -> void:
	var import_menu := MenuButton.new()
	import_menu.text = "导入"
	import_menu.icon = Icons.get_icon("folder_input", 17)
	import_menu.flat = false
	import_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.controls.style_outline(import_menu)
	import_menu.alignment = HORIZONTAL_ALIGNMENT_CENTER
	import_menu.custom_minimum_size.y = 30
	import_menu.get_popup().add_item("图片 / 图集", 0)
	import_menu.get_popup().add_item("添加 PSD 图层", 1)
	import_menu.get_popup().add_item("导入桌宠工程", 2)
	import_menu.get_popup().add_item("参考图片…", 3)
	var on_import := func(id: int) -> void:
		app.flush_field()
		match id:
			0: app.asset_import.import_image()
			1: app.asset_import.import_psd(true)
			2: app.choose_pet_project()
			3: app.references.choose_file()
	import_menu.get_popup().id_pressed.connect(on_import)
	row.add_child(import_menu)

# --- 中央画布：一条 34 px 工具带 + 深色舞台 ------------------------------

func build_workspace(parent: Node) -> void:
	var work := VBoxContainer.new()
	work.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	work.add_theme_constant_override("separation", 0)
	parent.add_child(work)

	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", ThemeKit.flat(ThemeKit.PAPER, 0))
	bar.custom_minimum_size.y = 38
	app.canvas_bar = bar
	work.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	app.controls.inset(bar, 7, 10, 0, 0).add_child(row)

	app.controls.tool_button(row, "minus", "缩小画布", func() -> void: app.set_zoom(-1))
	app.controls.tool_button(row, "new", "放大画布", func() -> void: app.set_zoom(1))
	app.controls.tool_button(row, "fit", "适合画布", func() -> void:
		if app.mode == 1: app.pixel.fit_board()
		else:
			app.stage.pan = Vector2.ZERO
			app.stage.auto_fit = true
		app.update_canvas())

	app.pixel = PixelCanvas.new()
	build_paint_background(row)

	var rig_tools := HBoxContainer.new()
	rig_tools.add_theme_constant_override("separation", 2)
	row.add_child(rig_tools)
	app.rig_canvas_tools = rig_tools
	divider(rig_tools)
	var bones = app.controls.tool_button(rig_tools, "bone", "显示骨骼与枢轴", func() -> void:
		app.stage.bones = not app.stage.bones
		app.stage.queue_redraw())
	bones.toggle_mode = true
	bones.button_pressed = true
	app.mesh_button = app.controls.tool_button(rig_tools, "mesh", "三角网格 · 左键拖动顶点，右键切换重叠点黏合", func() -> void:
		app.stage.set_tool("move")
		app.stage.mesh_mode = not app.stage.mesh_mode
		app.stage.glue_tool = false
		app.stage.sections_mode = false
		app.stage.adding_vertex = false
		if app.stage.mesh_mode and app.mode == 0: app.inspector_panel.show_page("网格")
		else: app.rebuild_inspector()
		app.stage.queue_redraw())
	app.mesh_button.toggle_mode = true
	var mirror: Button = app.controls.tool_button(rig_tools, "flip", "镜像预览", func() -> void:
		app.stage.view.mirrored = not app.stage.view.mirrored
		app.stage.view.queue_redraw())
	mirror.toggle_mode = true

	app.canvas_label = app.controls.label("", 12, ThemeKit.INK_2)
	app.canvas_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.canvas_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	app.canvas_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(app.canvas_label)

	for child in row.get_children():
		if child is Button:
			child.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for child in rig_tools.get_children():
		if child is Button:
			child.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var canvas_row := HBoxContainer.new()
	canvas_row.add_theme_constant_override("separation", 0)
	canvas_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	work.add_child(canvas_row)
	app.stage_stack = Control.new()
	app.stage_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	app.stage_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.stage_stack.custom_minimum_size = Vector2(240, 160)
	canvas_row.add_child(app.stage_stack)

	app.stage = Stage.new()
	app.stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app.stage_stack.add_child(app.stage)
	app.stage.zoom_changed.connect(app.update_stage_label)
	app.stage.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			app.inspector_panel.pose_panel.cancel())
	app.stage.part_selected.connect(app.select_part)
	app.stage.selection_changed.connect(app.select_parts)
	app.stage.tool_changed.connect(func(_tool: String) -> void:
		app.update_canvas(true)
		app.rebuild_inspector.call_deferred())
	app.stage.drag_started.connect(func() -> void: app.playing = false; app.begin_change())
	app.stage.rotation_started.connect(func() -> void: app.playing = false; app.begin_change())
	app.stage.rotation_dragged.connect(app.rotate_part)
	app.stage.rotation_pivot_dragged.connect(app.move_rotation_pivot)
	app.stage.rotation_finished.connect(func() -> void: app.commit_change("编辑部件旋转"); app.rebuild_inspector())
	app.stage.duplicate_drag_started.connect(app.duplicate_drag_layer)
	app.stage.part_dragged.connect(app.drag_part)
	app.stage.drag_finished.connect(func() -> void: app.commit_change("移动部件"); app.rebuild_inspector())
	app.stage.vertex_dragged.connect(app.mesh_editing.drag_vertex)
	app.stage.vertex_drag_finished.connect(func() -> void: app.commit_change("移动网格顶点"))
	app.stage.vertex_glue_toggled.connect(app.mesh_editing.toggle_vertex_glue)
	app.stage.preview_started.connect(func() -> void:
		app.playing = false
		app.update_canvas(true))
	app.stage.vertex_selected.connect(func() -> void:
		if app.mode == 0 and app.inspector_panel.page == "网格": app.rebuild_inspector.call_deferred())
	app.stage.vertex_added.connect(app.mesh_editing.add_mesh_vertex)
	app.stage.vertex_deleted.connect(app.mesh_editing.delete_mesh_vertex)
	app.stage.vertex_fixed.connect(app.mesh_editing.toggle_mesh_fixed)
	app.stage.section_drag_started.connect(func() -> void:
		app.playing = false
		app.begin_change())
	app.stage.section_dragged.connect(app.mesh_editing.edit_section_handle)
	app.stage.section_selected.connect(func() -> void: app.rebuild_inspector.call_deferred())
	app.stage.physics_path_edited.connect(app.mesh_editing.edit_physics_path)
	app.stage.section_drag_finished.connect(func() -> void:
		app.commit_change("编辑物理分段")
		app.rebuild_inspector.call_deferred())
	app.stage.glue_stroke_started.connect(func() -> void: app.playing = false; app.begin_change())
	app.stage.glue_painted.connect(app.mesh_editing.paint_glue)
	app.stage.glue_stroke_finished.connect(func() -> void: app.commit_change("涂绘胶水权重"))

	app.pixel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app.stage_stack.add_child(app.pixel)
	app.pixel.stroke_started.connect(app.begin_pixel_stroke)
	app.pixel.stroke_finished.connect(app.finish_pixel_stroke)
	app.pixel.layer_move_started.connect(func() -> void: app.playing = false; app.begin_change())
	app.pixel.layer_moved.connect(app.drag_paint_layer)
	app.pixel.reference_scaled.connect(app.scale_paint_reference)
	app.pixel.layer_move_finished.connect(func() -> void:
		var reference_active: bool = not app.references.selected.is_empty()
		app.commit_change("变换参考图" if reference_active else "移动图层")
		if reference_active: app.rebuild_inspector())
	app.pixel.image_changed.connect(app.refresh_pixel_stroke)
	app.pixel.transform_applied.connect(app.apply_pixel_transform)
	app.pixel.transform_changed.connect(func() -> void: app.rebuild_inspector.call_deferred())
	app.pixel.transform_rejected.connect(func() -> void: app.notify("选区没有可变换内容，或变换后画布超过 4096 px。", true))
	app.pixel.zoom_changed.connect(app.update_paint_label)
	app.pixel.color_picked.connect(app.inspector_panel.sync_paint_colors)
	app.pixel.brush_size_changed.connect(app.inspector_panel.sync_brush_size)
	app.pixel.tool_shortcut.connect(func(_tool: String) -> void:
		app.key_edit_button.visible = app.pixel.tool == "move"
		app.rebuild_inspector())

	app.game_container = SubViewportContainer.new()
	app.game_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app.game_container.stretch = true
	app.game_container.focus_mode = Control.FOCUS_ALL
	app.game_container.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			app.game_container.grab_focus())
	app.stage_stack.add_child(app.game_container)

	app.game_viewport = SubViewport.new()
	app.game_viewport.size = Vector2i(640, 400)
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		app.game_viewport.msaa_2d = Viewport.MSAA_2X
	app.game_viewport.handle_input_locally = true
	app.game_container.add_child(app.game_viewport)
	app.game_world = load("res://runtime/game/world.tscn").instantiate()
	app.game_viewport.add_child(app.game_world)
	build_canvas_tools(canvas_row)

func build_onion_controls(row: HBoxContainer) -> void:
	var group := HBoxContainer.new()
	row.add_child(group)
	app.onion_tools = group
	var onion: Button = app.controls.tool_button(group, "eye", "洋葱皮 · 显示相邻帧", func() -> void:
		app.pixel.onion = not app.pixel.onion
		app.pixel.update_onion(app.playing))
	onion.toggle_mode = true
	onion.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var onion_settings := MenuButton.new()
	onion_settings.text = "洋葱皮"
	onion_settings.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	group.add_child(onion_settings)
	var onion_menu := onion_settings.get_popup()
	onion_menu.add_check_item("上一帧", 0)
	onion_menu.add_check_item("下一帧", 1)
	onion_menu.add_separator("透明度")
	for value in [15, 25, 35, 50, 65, 80]:
		onion_menu.add_radio_check_item("%d%%" % value, value)
	onion_menu.set_item_checked(0, true)
	onion_menu.set_item_checked(onion_menu.get_item_index(35), true)
	onion_menu.id_pressed.connect(func(id: int) -> void:
		if id == 0: app.pixel.onion_previous = not app.pixel.onion_previous
		elif id == 1: app.pixel.onion_next = not app.pixel.onion_next
		else: app.pixel.onion_opacity = id / 100.0
		onion_menu.set_item_checked(0, app.pixel.onion_previous)
		onion_menu.set_item_checked(1, app.pixel.onion_next)
		for value in [15, 25, 35, 50, 65, 80]:
			onion_menu.set_item_checked(onion_menu.get_item_index(value), is_equal_approx(app.pixel.onion_opacity, value / 100.0))
		app.pixel.onion = app.pixel.onion_previous or app.pixel.onion_next
		onion.set_pressed_no_signal(app.pixel.onion)
		app.pixel.update_onion(app.playing))

func build_paint_background(row: HBoxContainer) -> void:
	var group := HBoxContainer.new()
	group.add_theme_constant_override("separation", 4)
	row.add_child(group)
	app.paint_background_controls = group
	divider(group)

	var path: String = app.data_root.path_join("paint-board.cfg")
	var config := ConfigFile.new()
	config.load(path)
	var saved: Variant = config.get_value("view", "background", ThemeKit.PAINT_BACKGROUND)
	if saved is Color: app.pixel.board_background = saved
	var presets := [ThemeKit.PAINT_BACKGROUND, Color("b3b3b3"), Color("424242")]
	var menu := OptionButton.new()
	menu.custom_minimum_size = Vector2(106, 26)
	menu.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	menu.tooltip_text = "画板背景"
	for label in ["背景 · 中灰", "背景 · 浅灰", "背景 · 深灰", "背景 · 自定义"]:
		menu.add_item(label)
	menu.set_item_disabled(3, true)
	group.add_child(menu)

	var color := ColorPickerButton.new()
	color.custom_minimum_size = Vector2(30, 26)
	color.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	color.edit_alpha = false
	color.tooltip_text = "自定义画板背景颜色"
	color.color = app.pixel.board_background
	color.get_picker().presets_visible = false
	ThemeKit.style_color_picker(color.get_picker())
	group.add_child(color)

	var update_label := func() -> void:
		var match_index := presets.find(app.pixel.board_background)
		menu.select(match_index if match_index >= 0 else 3)
	var save := func() -> void:
		config.set_value("view", "background", app.pixel.board_background)
		if config.save(app.data_root.path_join("paint-board.cfg")) != OK:
			app.notify("无法保存画板背景设置", true)
	update_label.call()
	menu.item_selected.connect(func(index: int) -> void:
		app.pixel.board_background = presets[index]
		color.color = app.pixel.board_background
		save.call())
	color.color_changed.connect(func(value: Color) -> void:
		app.pixel.board_background = value
		update_label.call())
	color.popup_closed.connect(save)

func build_canvas_tools(parent: HBoxContainer) -> void:
	var rail := PanelContainer.new()
	rail.custom_minimum_size.x = 38
	var style := ThemeKit.flat(ThemeKit.PAPER, 0, ThemeKit.LINE)
	style.set_border_width_all(0)
	style.border_width_right = 1
	rail.add_theme_stylebox_override("panel", style)
	app.canvas_tool_rail = rail
	parent.add_child(rail)
	parent.move_child(rail, 0)
	var content = app.controls.inset(rail, 4, 4, 6, 4)
	app.stage_tools = VBoxContainer.new()
	content.add_child(app.stage_tools)
	app.pixel_tools = VBoxContainer.new()
	content.add_child(app.pixel_tools)
	var shared := {"move": "移动（V）", "marquee": "矩形选框（M）", "lasso": "自由套索（L）", "hand": "抓手（H）"}
	build_tool_buttons(app.stage_tools, {"select": "选择部件（A）", "move": shared.move,
		"rotate": "旋转部件（R） · 拖圆心定位，拖箭头转动，Shift 按 15° 吸附",
		"marquee": shared.marquee, "lasso": shared.lasso, "hand": shared.hand}, app.stage.set_tool, app.stage.tool_changed, "move")
	build_tool_buttons(app.pixel_tools, {"move": "移动图层或选区（V）", "marquee": shared.marquee,
		"lasso": shared.lasso, "hand": shared.hand, "pencil": "铅笔（B）", "eraser": "橡皮擦（E）",
		"smudge": "涂抹（U）", "fill": "填充（G）", "picker": "取色（I）",
		"shape": "形状 · 右键选择空心或实心矩形、圆形"}, app.pixel.set_tool, app.pixel.tool_shortcut, "pencil")
	var transform: Button = app.controls.tool_button(app.pixel_tools, "fit", "自由变换（Ctrl+T 或 Ctrl+Alt+T）", app.start_pixel_transform)
	transform.custom_minimum_size = Vector2(29, 29)

func build_tool_buttons(column: Control, tools: Dictionary, choose: Callable, changed: Signal, current: String) -> void:
	column.add_theme_constant_override("separation", 3)
	var group := ButtonGroup.new()
	var buttons := {}
	for id in tools:
		var button: Button = app.controls.tool_button(column, id, tools[id], choose.bind(id))
		button.custom_minimum_size = Vector2(29, 29)
		button.toggle_mode = true
		button.button_group = group
		button.add_theme_stylebox_override("pressed", ThemeKit.flat(ThemeKit.SELECT, 4, ThemeKit.LINE_2, 3, 3))
		button.add_theme_stylebox_override("hover_pressed", ThemeKit.flat(ThemeKit.SELECT, 4, ThemeKit.INK_2, 3, 3))
		button.set_pressed_no_signal(id == current)
		buttons[id] = button
		if id == "shape": attach_shape_menu(button)
	changed.connect(func(id: String) -> void:
		for tool in buttons:
			buttons[tool].set_pressed_no_signal(tool == id))

func attach_shape_menu(button: Button) -> void:
	var menu := PopupMenu.new()
	button.add_child(menu)
	for title in ["空心矩形", "实心矩形", "空心圆形", "实心圆形"]:
		menu.add_radio_check_item(title)
	menu.id_pressed.connect(func(id: int) -> void:
		app.pixel.shape_kind = id
		app.pixel.set_tool("shape"))
	button.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			for i in menu.item_count: menu.set_item_checked(i, i == app.pixel.shape_kind)
			menu.position = Vector2i(button.get_global_rect().position + Vector2(button.size.x, 0))
			menu.popup()
			button.accept_event())

# --- 右栏：属性检查器 ---------------------------------------------------

func build_inspector(parent: Node) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = INSPECTOR_WIDTH
	app.inspector_dock = panel
	var style := ThemeKit.flat(ThemeKit.PAPER, 0)
	style.border_width_left = 1
	style.border_color = ThemeKit.LINE
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	panel.add_child(column)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 0)
	column.add_child(tabs)
	column.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var inset = app.controls.inset(scroll, 14, 12, 10, 16)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.inspector = VBoxContainer.new()
	app.inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.inspector.add_theme_constant_override("separation", 4)
	inset.add_child(app.inspector)
	app.inspector_panel.build_tabs(tabs, scroll)

# --- 时间轴：播放、动作、关键帧三段，不要一排等重按钮 --------------------

func build_timeline(parent: Node) -> void:
	var panel := PanelContainer.new()
	var style := ThemeKit.flat(ThemeKit.PAPER, 0)
	style.border_width_top = 1
	style.border_color = ThemeKit.LINE
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	panel.add_child(col)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	app.timeline_dock = panel
	app.controls.inset(col, 6, 6, 5, 5).add_child(bar)

	bar.add_child(app.controls.label("动作", 12, ThemeKit.MUTED))
	app.action_picker = OptionButton.new()
	app.action_picker.custom_minimum_size = Vector2(96, 28)
	app.action_picker.fit_to_longest_item = false
	app.action_picker.clip_text = true
	app.action_picker.item_selected.connect(func(i: int) -> void:
		app.action_id = app.doc.model.actions[i].id
		app.seek(0)
		app.rebuild_inspector())
	bar.add_child(app.action_picker)
	small_tool(bar, "new", "新增动作", app.add_action)
	small_tool(bar, "library", "从动作预设库添加", app.show_presets)
	var more := MenuButton.new()
	more.icon = Icons.get_icon("ellipsis", 16)
	more.tooltip_text = "管理当前动作"
	var commands := [app.duplicate_action, app.save_action_as_preset, app.delete_action]
	for title in ["复制动作", "存为骨骼预设", "删除动作"]:
		more.get_popup().add_item(title)
	more.get_popup().index_pressed.connect(func(i: int) -> void:
		app.flush_field()
		commands[i].call())
	bar.add_child(more)
	divider(bar)
	small_tool(bar, "back", "返回首帧", func() -> void: app.seek(0))
	small_tool(bar, "step_back", "上一帧", func() -> void: app.seek(maxi(0, app.frame - 1)))
	app.play_button = app.controls.outline_button(bar, "播放动作", app.toggle_play, "play")
	app.play_button.custom_minimum_size = Vector2(100, 28)
	app.play_button.tooltip_text = "从当前帧播放动作，再按一次暂停。"
	small_tool(bar, "step_forward", "下一帧", func() -> void: app.seek(mini(app.frame + 1, int(app.timeline.clip.get("frames", 1)) - 1)))
	var rate := OptionButton.new()
	rate.custom_minimum_size = Vector2(64, 28)
	rate.fit_to_longest_item = false
	rate.clip_text = true
	for title in ["0.5×", "1×", "2×"]: rate.add_item(title)
	rate.select(1)
	rate.tooltip_text = "播放速率"
	rate.item_selected.connect(func(i: int) -> void: app.playback_rate = [0.5, 1.0, 2.0][i])
	bar.add_child(rate)
	divider(bar)
	app.physics_toggle = app.controls.check_field(bar, "物理预览", app.playback_physics, app.set_playback_physics)
	hspace(bar, 6)
	app.physics_toggle.tooltip_text = "播放动作时计算惯性摆动。关闭可对比原始关键帧。"
	var key_toggle: CheckBox = app.controls.check_field(bar, "编辑关键帧", app.key_edit, func(value: bool) -> void:
		app.key_edit = value
		app.rebuild_inspector())
	app.key_edit_button = key_toggle
	key_toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	key_toggle.tooltip_text = "开启后，旋转、移动、网格顶点与分段弯曲写入当前帧。关闭时修改基础姿势。"
	app.key_insert_button = app.controls.tool_button(bar, "keyplus", "插入当前部件关键帧", app.insert_key)
	app.key_remove_button = app.controls.tool_button(bar, "keyminus", "删除当前关键帧  Delete", app.remove_key)
	app.rig_onion_button = app.controls.tool_button(bar, "eye", "洋葱皮：显示上一帧", func() -> void:
		app.stage.onion = not app.stage.onion
		app.update_canvas())
	app.rig_onion_button.toggle_mode = true
	build_onion_controls(bar)

	for child in bar.get_children():
		if child is Button or child is Label:
			child.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	app.controls.expand(bar)

	app.frame_label = app.controls.label("第 1 帧", 13, ThemeKit.SIGNAL)
	app.frame_label.custom_minimum_size.x = 58
	app.frame_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	app.frame_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(app.frame_label)

	app.timeline_scroll = ScrollContainer.new()
	app.timeline_scroll.custom_minimum_size.y = 148
	app.timeline_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col.add_child(app.timeline_scroll)
	app.timeline = Timeline.new()
	app.timeline.app = app
	app.timeline.tooltip_text = "右键管理关键帧 · Delete 删除 · Ctrl + 滚轮缩放"
	var length := SpinBox.new()
	length.min_value = 1
	length.max_value = 240
	length.prefix = "共"
	length.suffix = "帧"
	length.custom_minimum_size.x = 94
	length.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	length.tooltip_text = "动作总帧数 · 1 到 240 帧"
	length.value_changed.connect(app.timeline.request_length)
	app.timeline.length_field = length
	bar.add_child(length)
	small_tool(bar, "fit", "复位轨道缩放 · Ctrl + 滚轮缩放", func() -> void:
		app.timeline.zoom_cell = 0.0
		app.timeline.update_extent()
		app.timeline_scroll.scroll_horizontal = 0)
	app.timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.timeline.frame_selected.connect(app.seek)
	app.timeline.track_selected.connect(app.select_part)
	app.timeline.key_moved.connect(app.move_key)
	app.timeline_scroll.add_child(app.timeline)

func build_footer(root: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", ThemeKit.flat(ThemeKit.SURFACE, 0))
	panel.custom_minimum_size.y = 28
	root.add_child(panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	app.controls.inset(panel, 12, 12, 0, 0).add_child(row)
	app.status = app.controls.label("就绪", 11, ThemeKit.MUTED)
	app.status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app.status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(app.status)
	app.layer_next = app.controls.button(row, "", app.layer_panel.next_action)
	app.layer_next.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	app.layer_next.custom_minimum_size.y = 26
	app.layer_next.theme_type_variation = "ToolButton"
	var toggles := HBoxContainer.new()
	toggles.add_theme_constant_override("separation", 2)
	row.add_child(toggles)
	for dock in [[app.library_panel, "panel_left", "图层栏"], [app.timeline_scroll, "panel_bottom", "时间轴轨道"], [app.inspector_dock, "panel_right", "属性栏"]]:
		var toggle := small_tool(toggles, dock[1], "显示或收起" + dock[2], func() -> void:
			dock[0].visible = not dock[0].visible
			app.update_canvas.call_deferred())
		toggle.toggle_mode = true
		toggle.set_pressed_no_signal(true)
		if dock[0] == app.timeline_scroll: app.tracks_toggle = toggle

func build_dialogs() -> void:
	app.file_dialog = FileDialog.new()
	app.file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	app.file_dialog.use_native_dialog = OS.get_name() == "Windows" and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
	app.file_dialog.size = Vector2i(780, 540)
	app.file_dialog.file_selected.connect(app.file_selected)
	app.file_dialog.dir_selected.connect(app.directory_selected)
	app.add_child(app.file_dialog)
	app.confirm = ConfirmBox.new()
	app.confirm.setup("未保存的修改", "当前角色有未保存的修改，继续操作会丢弃这些改动。", "丢弃并继续", "返回编辑")
	app.confirm.confirmed.connect(func() -> void:
		if app.pending_action.is_valid(): app.pending_action.call())
	app.add_child(app.confirm)

# --- 小工具 -------------------------------------------------------------

func hspace(parent: Node, width: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.x = width
	parent.add_child(c)
	return c

## 分组竖线：1 px 线两侧各留 7 px，替代给每个按钮描边。
func divider(parent: Node) -> void:
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_left", 7)
	wrap.add_theme_constant_override("margin_right", 7)
	wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	wrap.add_child(app.controls.rule_v(14))
	parent.add_child(wrap)

## 栏内的小号图标按钮（标题行、时间轴动作行）。
func small_tool(parent: Node, icon: String, tip: String, callback: Callable) -> Button:
	var b = app.controls.tool_button(parent, icon, tip, callback)
	b.custom_minimum_size = Vector2(22, 22)
	b.icon = Icons.get_icon(icon, 14, ThemeKit.INK_2)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b
