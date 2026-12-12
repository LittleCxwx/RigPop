extends RefCounted
const Effects = preload("res://runtime/shared/pixel_effects.gd")

const Character = preload("res://core/character.gd")
const ArtMesh = preload("res://core/art_mesh.gd")
const Bending = preload("res://core/accessory_glue.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const Rig = preload("res://core/rig.gd")
const ThemeKit = preload("res://editor/theme.gd")
const ScrubSpinBox = preload("res://editor/scrub_spin_box.gd")
const PalettePanel = preload("res://editor/palette_panel.gd")
const BrushTips = preload("res://editor/brush_tips.gd")
const LayerHierarchy = preload("res://editor/layer_hierarchy.gd")
const GameInspector = preload("res://editor/game_inspector.gd")

var app: Control
var pose_panel: RefCounted
var tabs: HBoxContainer
var scroll: ScrollContainer
var page := "部件"
var palette_panel: PalettePanel
var game_panel: GameInspector
var paint_colors: Array[ColorPickerButton] = []
var brush_size_field: SpinBox

func _init(editor: Control) -> void:
	app = editor
	pose_panel = preload("res://editor/pose_panel.gd").new(editor)
	palette_panel = PalettePanel.new(app)
	game_panel = GameInspector.new(app)

func build_tabs(container: HBoxContainer, content_scroll: ScrollContainer) -> void:
	tabs = container
	scroll = content_scroll
	var group := ButtonGroup.new()
	for title in ["部件", "网格", "参数", "动作", "角色"]:
		var button: Button = app.controls.tab_button(tabs, title, func() -> void: show_page(title))
		button.toggle_mode = true
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.set_pressed_no_signal(title == page)

func show_page(title: String) -> void:
	app.flush_field()
	page = title
	for button: Button in tabs.get_children(): button.set_pressed_no_signal(button.text == page)
	scroll.scroll_vertical = 0
	render()

func render() -> void:
	if app.inspector == null: return
	pose_panel.cancel(false)
	paint_colors.clear()
	brush_size_field = null
	tabs.visible = app.mode == 0
	for child in app.inspector.get_children():
		app.inspector.remove_child(child)
		child.queue_free()

	if app.mode == 2:
		game_panel.render()
		return
	if app.mode == 3:
		desktop_inspector()
		return
	var reference: Dictionary = app.references.find(app.references.selected)
	if app.mode == 1 and not reference.is_empty():
		app.references.inspector(reference)
		return
	if app.mode == 0 and page == "角色":
		character_inspector()
		return
	if app.mode == 0 and page == "动作":
		action_inspector()
		return
	var p := Character.find_part(app.doc.model, app.selected)
	if p.is_empty():
		section("尚无图层" if app.doc.model.parts.is_empty() else "未选中图层")
		app.controls.action_row(app.inspector, "新建图层", "new", app.add_part)
		return
	if p.get("locked", false):
		section("已锁定 · " + str(p.name))
		app.controls.action_row(app.inspector, "解锁图层", "unlock", app.toggle_layer_lock.bind(p.id))
		return
	if app.mode == 0 and page == "参数":
		pose_panel.build(p)
	elif app.mode == 1 and p.get("kind", "part") != "joint":
		pixel_inspector(p)
	elif app.mode == 0 and page == "网格":
		section(p.name)
		if p.get("kind", "part") == "joint":
			app.inspector.add_child(app.controls.label("请选中贴图部件"))
		else:
			mesh_fields(p)
	else:
		part_inspector(p)

func character_inspector() -> void:
	section("基础")
	app.controls.name_field(app.inspector, app.doc.model.name, func(text: String) -> void:
		app.edit("重命名角色", func() -> void: app.doc.model.name = text)
		app.refresh_library())
	if app.mode == 0:
		var sampling := OptionButton.new()
		sampling.add_item("最近邻显示")
		sampling.add_item("平滑显示")
		sampling.add_item("像素模式 · 整格")
		var art: Dictionary = app.doc.model.get("modules", {}).get("rigpop.art", {})
		sampling.select(2 if art.get("pixel_grid", false) else int(art.get("texture_filter") == "linear"))
		sampling.item_selected.connect(func(index: int) -> void:
			app.edit("修改角色显示采样", func() -> void:
				if not app.doc.model.has("modules"): app.doc.model.modules = {}
				var settings: Dictionary = app.doc.model.modules.get("rigpop.art", {})
				settings.texture_filter = "linear" if index == 1 else "nearest"
				settings.pixel_grid = index == 2
				app.doc.model.modules["rigpop.art"] = settings))
		app.inspector.add_child(sampling)
		var rig_picker := OptionButton.new()
		rig_picker.add_item("自由结构")
		rig_picker.set_item_metadata(0, "")
		for rig in Rig.SUPPORTED:
			rig_picker.add_item(Rig.rig_name(rig))
			rig_picker.set_item_metadata(rig_picker.item_count - 1, rig)
			if Rig.detect(app.doc.model) == rig: rig_picker.select(rig_picker.item_count - 1)
		rig_picker.item_selected.connect(func(i: int) -> void: app.set_rig(str(rig_picker.get_item_metadata(i))))
		app.inspector.add_child(rig_picker)

	rule()
	section("项目")
	app.controls.action_row(app.inspector, "控制绑定", "keys", app.show_controls)

func part_inspector(p: Dictionary) -> void:
	var joint: bool = p.get("kind", "part") == "joint"
	section(("关节 · " if joint else "部件 · ") + p.name)
	app.controls.name_field(app.inspector, p.name, func(text: String) -> void:
		app.edit("重命名部件", func() -> void: p.name = text)
		app.rebuild_tree())
	if p.has("text_layer"): app.controls.action_row(app.inspector, "编辑文字和气泡", "type", app.show_text_layer.bind(true))
	var rig := Rig.detect(app.doc.model)
	if not rig.is_empty():
		var role_picker := OptionButton.new()
		role_picker.add_item("普通部件 · 不参与动作匹配")
		role_picker.set_item_metadata(0, "")
		role_picker.fit_to_longest_item = false
		for role in Rig.roles(rig):
			role_picker.add_item(Rig.role_title(role))
			role_picker.set_item_metadata(role_picker.item_count - 1, role)
			if p.get("role", "") == role: role_picker.select(role_picker.item_count - 1)
		role_picker.item_selected.connect(func(i: int) -> void: app.set_part_role(str(p.id), str(role_picker.get_item_metadata(i))))
		app.inspector.add_child(role_picker)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	app.inspector.add_child(row)
	var caption = app.controls.label("父节点", 13, ThemeKit.INK_2)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.custom_minimum_size.x = 0
	row.add_child(caption)
	var parent_picker := OptionButton.new()
	parent_picker.custom_minimum_size = Vector2(136, 26)
	parent_picker.fit_to_longest_item = false
	parent_picker.add_item("无父节点")
	parent_picker.set_item_metadata(0, "")
	var paths := LayerHierarchy.paths(app.doc.model)
	for candidate in app.doc.model.parts:
		if candidate.id != p.parent and not LayerHierarchy.can_attach(paths, p.id, candidate.id): continue
		parent_picker.add_item(("关节 · " if candidate.get("kind", "part") == "joint" else "") + candidate.name)
		parent_picker.set_item_metadata(parent_picker.item_count - 1, candidate.id)
		if candidate.id == p.parent: parent_picker.select(parent_picker.item_count - 1)
	parent_picker.item_selected.connect(func(i: int) -> void:
		app.bind_layer.call_deferred(p.id, str(parent_picker.get_item_metadata(i))))
	row.add_child(parent_picker)

	section("基础姿势" if not app.key_edit else "关键帧 · 第 %d 帧" % (app.frame + 1))
	var clip := Character.find_action(app.doc.model, app.action_id)
	var pose := Character.pose(clip, p.id, app.frame)
	for axis in 2:
		var value := float(pose.get("position", [0, 0])[axis] if app.key_edit else p.position[axis])
		app.controls.number_field(app.inspector, ["位置 X / px", "位置 Y / px"][axis], value, -2048, 2048, 1, func(v: float) -> void:
			app.edit("修改位置", func() -> void:
				if app.key_edit:
					var updated := Character.pose(clip, p.id, app.frame)
					if not updated.has("position"): updated.position = [0, 0]
					updated.position[axis] = v
					Character.set_key(clip, p.id, app.frame, updated)
				else: p.position[axis] = v))
	app.controls.number_field(app.inspector, "旋转 / °", float(pose.get("rotation", 0.0) if app.key_edit else p.rotation), -36000, 36000, 1, func(v: float) -> void:
		app.edit("修改旋转", func() -> void:
			if app.key_edit:
				var updated := Character.pose(clip, p.id, app.frame)
				app.write_rotation_key(clip, p.id, updated, v)
			else: p.rotation = v))
	if not joint: section("装配与显示")
	for axis in 2:
		if joint: break
		app.controls.number_field(app.inspector, ["枢轴 X / px", "枢轴 Y / px"][axis], float(p.pivot[axis]), -1024, 1024, 1, func(v: float) -> void:
			app.edit("修改枢轴", func() -> void: p.pivot[axis] = v))
	if app.stage.tool == "rotate" and app.mode == 0:
		var center := Character.vec(p.pivot) + Character.rotation_pivot(p)
		for axis in 2:
			app.controls.number_field(app.inspector, ["圆心 X / px", "圆心 Y / px"][axis], center[axis], -4096, 4096, 0.1, func(value: float) -> void:
				var current := Character.vec(p.pivot) + Character.rotation_pivot(p)
				var offset := Vector2.ZERO
				offset[axis] = value - current[axis]
				app.edit("设置旋转圆心", func() -> void: app.move_rotation_pivot(p.id, offset)))
		app.controls.action_row(app.inspector, "重置旋转圆心", "undo", func() -> void:
			app.edit("重置旋转圆心", func() -> void: app.move_rotation_pivot(p.id, -Character.rotation_pivot(p)))
			app.rebuild_inspector.call_deferred())
		if p.get("spring", {}).has("path"):
			app.controls.action_row(app.inspector, "圆心对齐轨迹根部", "fit", app.align_rotation_to_path.bind(p))
	if not joint:
		app.controls.number_field(app.inspector, "绘制层级", float(p.z), -4096, 4096, 1, func(v: float) -> void:
			app.edit("修改层级", func() -> void: p.z = int(v))
			app.rebuild_tree.call_deferred())
	app.controls.check_field(app.inspector, "部件可见", bool(p.visible), func(v: bool) -> void:
		app.edit("切换可见性", func() -> void: p.visible = v)
		app.rebuild_tree())

	app.controls.gap(app.inspector, 4)
	if joint: app.controls.action_row(app.inspector, "添加子关节", "bone", app.add_joint)
	else: app.controls.action_row(app.inspector, "替换部件图片", "image", app.choose_replacement)
	motion_fields(p)
	if app.key_edit:
		app.controls.action_row(app.inspector, "删除当前关键帧", "keyminus", app.remove_key).disabled = app.playing or not clip.get("tracks", {}).get(p.id, []).any(func(key: Dictionary) -> bool: return int(key.frame) == app.frame)

func action_inspector() -> void:
	var clip := Character.find_action(app.doc.model, app.action_id)
	if not clip.is_empty():
		section(clip.name)
		app.controls.name_field(app.inspector, clip.name, func(text: String) -> void:
			app.edit("重命名动作", func() -> void: clip.name = text)
			app.refresh_all())
		app.controls.number_field(app.inspector, "帧率 / fps", float(clip.fps), 1, 60, 1, func(v: float) -> void:
			app.edit("修改帧率", func() -> void: clip.fps = v))
		app.controls.number_field(app.inspector, "动作帧数", float(clip.frames), 1, 240, 1, app.timeline.request_length)
		app.controls.check_field(app.inspector, "循环播放", bool(clip.loop), func(v: bool) -> void: app.edit("修改循环", func() -> void: clip.loop = v))
		section("关键帧插值")
		var interpolation := OptionButton.new()
		for item in ["逐帧保持", "线性关键帧", "缓动关键帧"]: interpolation.add_item(item)
		var modes := ["step", "linear", "smooth"]
		interpolation.select(maxi(0, modes.find(clip.get("interpolation", "step"))))
		interpolation.item_selected.connect(func(i: int) -> void:
			app.edit("修改关键帧插值", func() -> void: clip.interpolation = modes[i]))
		app.inspector.add_child(interpolation)
		var rotation := OptionButton.new()
		rotation.add_item("旋转 · 最短路径")
		rotation.add_item("旋转 · 连续角度")
		rotation.select(int(clip.get("rotation_interpolation", "shortest") == "continuous"))
		rotation.tooltip_text = "连续角度保留圈数，例如 0° 到 360°。配合线性或缓动关键帧使用。"
		rotation.item_selected.connect(func(i: int) -> void:
			app.edit("修改旋转插值", func() -> void:
				clip.rotation_interpolation = ["shortest", "continuous"][i]
				if i == 1 and clip.get("interpolation", "step") == "step": clip.interpolation = "linear")
			render.call_deferred())
		app.inspector.add_child(rotation)
		section("动作叠加与冲突")
		app.controls.check_field(app.inspector, "叠加动作（仅含轨道）", bool(clip.overlay), func(v: bool) -> void: app.edit("修改动作类型", func() -> void: clip.overlay = v))
		app.controls.number_field(app.inspector, "动作优先级", float(clip.get("priority", 0)), -100, 100, 1, func(v: float) -> void:
			app.edit("修改动作优先级", func() -> void: clip.priority = int(v)))
		var conflict := OptionButton.new()
		conflict.add_item("冲突时替换低 / 同优先级动作")
		conflict.add_item("冲突时放弃本次动作")
		conflict.fit_to_longest_item = false
		conflict.custom_minimum_size.y = 28
		conflict.select(1 if clip.get("conflict", "replace") == "reject" else 0)
		conflict.item_selected.connect(func(i: int) -> void:
			app.edit("修改动作冲突规则", func() -> void: clip.conflict = ["replace", "reject"][i]))
		app.inspector.add_child(conflict)
		app.controls.check_field(app.inspector, "播放时禁止移动", bool(clip.get("lock_movement", false)), func(v: bool) -> void:
			app.edit("修改动作移动限制", func() -> void: clip.lock_movement = v))
		app.controls.action_row(app.inspector, "存为骨骼预设", "save", app.save_action_as_preset)
		effect_fields(clip)

func mesh_fields(part: Dictionary) -> void:
	section("三角网格与胶水")
	var simulation: Button = app.controls.action_row(app.inspector, "物理模拟", "bone", app.mesh_editing.show_physics_simulation.bind(part))
	simulation.tooltip_text = "用垂摆链和角色预览实时调整各段物理。"
	var spring: Dictionary = part.get("spring", {})
	if spring.has("sections"):
		var root_button: Button = app.controls.action_row(app.inspector, "根部旋转", "rotate", func() -> void:
			app.stage.set_tool("rotate")
			show_page("部件"))
		root_button.tooltip_text = "拖旋转环可连续转动整层。勾选编辑关键帧时记录根部旋转。"
	var show_sections: Button = app.controls.action_row(app.inspector, "物理分段", "bone", func() -> void:
		if app.stage.sections_mode and spring.has("sections"):
			app.stage.sections_mode = false
			app.stage.queue_redraw()
			render.call_deferred()
		else: app.mesh_editing.show_physics_sections(part))
	show_sections.toggle_mode = true
	show_sections.set_pressed_no_signal(app.stage.sections_mode and spring.has("sections"))
	show_sections.tooltip_text = "拖圆心沿轨迹调整分界，拖箭头旋转一段。直线分段可按 Alt 拖第一支箭头调整轴向。"
	if app.stage.sections_mode and spring.has("sections"):
		var path_tools := HBoxContainer.new()
		app.inspector.add_child(path_tools)
		var trace: Button = app.controls.outline_button(path_tools, "自动贴合", app.mesh_editing.auto_physics_path.bind(part), "fit")
		trace.tooltip_text = "从枢轴附近沿贴图的连续不透明区域重新生成轨迹"
		var path: Button = app.controls.outline_button(path_tools, "编辑轨迹", app.mesh_editing.toggle_physics_path_editor.bind(part), "pencil")
		path.toggle_mode = true
		path.set_pressed_no_signal(app.stage.path_editing and spring.has("path"))
		path.tooltip_text = "查看原始轨迹。拖动控制点，双击线段加点，右键删除中间点。"
		for button: Button in path_tools.get_children(): button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		app.controls.number_field(app.inspector, "分段数", spring.segments, 2, 8, 1, func(value: float) -> void:
			app.mesh_editing.set_section_count(part, int(value)))
		var glue_root: Button = app.controls.action_row(app.inspector, "胶合根部到父层", "fit", func() -> void:
			app.mesh_editing.glue_section_root(part))
		glue_root.disabled = str(part.parent).is_empty()
		glue_root.tooltip_text = "在绑定姿势下将根部与父层重叠的顶点设为全强度胶水"
		section_fields(part)
	var mesh: Dictionary = part.get("mesh", {})
	if mesh.is_empty():
		var density := ScrubSpinBox.new()
		density.min_value = 0
		density.max_value = ArtMesh.MAX_DIVISIONS
		density.value = 0
		density.prefix = "密度"
		density.tooltip_text = "0 为自动。根据图片大小、长宽比和透明轮廓选择细分。"
		app.inspector.add_child(density)
		app.controls.action_row(app.inspector, "生成三角网格", "mesh", func() -> void: app.mesh_editing.create_mesh(part, int(density.value)))
		return
	var grid_row := HBoxContainer.new()
	app.inspector.add_child(grid_row)
	var detail := SpinBox.new()
	detail.prefix = "密度"
	detail.min_value = 1
	detail.max_value = ArtMesh.MAX_DIVISIONS
	detail.value = maxi(mesh.columns, mesh.rows)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.tooltip_text = "长边细分数 · 当前 %d 个顶点" % ArtMesh.grid(mesh).uv.size()
	grid_row.add_child(detail)
	var rebuild: Button = app.controls.outline_button(grid_row, "重建网格", func() -> void:
		detail.apply()
		app.mesh_editing.change_density(part, int(detail.value)), "mesh")
	rebuild.tooltip_text = "重新采样形变和关键帧，保留约束点。重建后轮廓可能变化，可撤销。"
	app.controls.action_row(app.inspector, "显示网格顶点", "mesh", func() -> void:
		app.stage.set_tool("move")
		app.stage.mesh_mode = true
		app.stage.glue_tool = false
		app.stage.adding_vertex = false
		app.stage.sections_mode = false
		render()
		app.stage.queue_redraw())
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 4)
	app.inspector.add_child(tools)
	var add: Button = app.controls.outline_button(tools, "加点", func() -> void:
		app.stage.set_tool("move")
		app.stage.mesh_mode = true
		app.stage.glue_tool = false
		app.stage.sections_mode = false
		app.stage.adding_vertex = not app.stage.adding_vertex
		app.stage.queue_redraw()
		render.call_deferred(), "new")
	add.toggle_mode = true
	add.set_pressed_no_signal(app.stage.adding_vertex)
	add.tooltip_text = "在贴图上点一下添加顶点，也可在顶点编辑时双击"
	var index: int = app.stage.selected_vertex()
	var has_vertex: bool = index >= 0 and index < ArtMesh.grid(mesh).uv.size()
	var remove: Button = app.controls.outline_button(tools, "删点", func() -> void: app.mesh_editing.delete_mesh_vertex(part.id, index), "trash")
	remove.disabled = not has_vertex
	remove.tooltip_text = "删除选中的顶点（Delete）"
	var fixed: Button = app.controls.outline_button(tools, "解锁" if has_vertex and ArtMesh.fixed_vertex(mesh, index) else "固定",
		func() -> void: app.mesh_editing.toggle_mesh_fixed(part.id, index), "fit")
	fixed.disabled = not has_vertex
	fixed.tooltip_text = "切换顶点局部固定（F）"
	for button: Button in tools.get_children(): button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var targets := OptionButton.new()
	targets.fit_to_longest_item = false
	targets.add_item("胶水目标 · 无")
	targets.set_item_metadata(0, "")
	for candidate in app.doc.model.parts:
		if candidate.id == part.id or candidate.get("kind", "part") == "joint": continue
		targets.add_item(candidate.name)
		targets.set_item_metadata(targets.item_count - 1, candidate.id)
		if candidate.id == mesh.target: targets.select(targets.item_count - 1)
	targets.tooltip_text = "选择目标图层，以绑定姿势下两张贴图的不透明重叠区确定黏合点。"
	targets.item_selected.connect(func(index: int) -> void:
		app.mesh_editing.set_mesh_target(part, str(targets.get_item_metadata(index))))
	app.inspector.add_child(targets)
	if not mesh.target.is_empty():
		var brush := OptionButton.new()
		for option in ["顶点编辑", "涂抹胶水", "擦除胶水"]: brush.add_item(option)
		brush.tooltip_text = "Alt 临时擦除。Ctrl 拖动预览。Ctrl+Shift 拖动胶水目标。"
		brush.select((2 if app.stage.glue_erase else 1) if app.stage.glue_tool else 0)
		brush.item_selected.connect(func(index: int) -> void:
			app.stage.set_tool("move")
			app.stage.mesh_mode = true
			app.stage.glue_tool = index != 0
			app.stage.glue_erase = index == 2
			app.stage.adding_vertex = false
			app.stage.sections_mode = false
			app.stage.queue_redraw()
			render.call_deferred())
		app.inspector.add_child(brush)
		if app.stage.glue_tool:
			app.controls.number_field(app.inspector, "笔刷半径 / px", app.stage.glue_radius, 2, 128, 1, func(value: float) -> void:
				app.stage.glue_radius = value
				app.stage.mesh_overlay.queue_redraw())
			app.controls.number_field(app.inspector, "笔刷力度 / %", app.stage.glue_strength * 100.0, 1, 100, 1, func(value: float) -> void:
				app.stage.glue_strength = value / 100.0)
		app.controls.number_field(app.inspector, "整体强度 / %", mesh.strength * 100.0, 0, 100, 1, func(value: float) -> void:
			app.edit("调整网格黏合强度", func() -> void: mesh.strength = value / 100.0))
		app.controls.action_row(app.inspector, "重算重叠点", "fit", func() -> void: app.mesh_editing.set_mesh_target(part, mesh.target))
	app.controls.action_row(app.inspector, "重置本帧形变" if app.key_edit else "重置基础网格", "undo", app.mesh_editing.reset_mesh.bind(part))
	app.controls.action_row(app.inspector, "移除网格", "trash", func() -> void:
		app.mesh_editing.remove_mesh(part)
		app.rebuild_inspector.call_deferred())

func section_fields(part: Dictionary) -> void:
	section("本段弯曲与物理")
	var sections: Array = part.spring.sections
	var index := clampi(app.stage.section_index, 0, sections.size() - 1)
	var picker := OptionButton.new()
	for i in sections.size(): picker.add_item("第 %d 段" % (i + 1))
	picker.select(index)
	picker.item_selected.connect(func(i: int) -> void:
		app.stage.section_index = i
		app.stage.queue_redraw()
		render.call_deferred())
	app.inspector.add_child(picker)
	var segment: Dictionary = sections[index]
	var clip := Character.find_action(app.doc.model, app.action_id)
	var pose := Character.pose(clip, part.id, app.frame)
	var turn := float(segment.turn)
	if app.key_edit: turn += float(pose.get("bend_turns", {}).get(str(index), 0.0))
	app.controls.number_field(app.inspector, "本帧弯曲 / °" if app.key_edit else "基础弯曲 / °", clampf(turn, -58, 58), -58, 58, 1, func(value: float) -> void:
		app.edit("设置分段弯曲", app.mesh_editing.set_section_turn.bind(part, index, value)))
	var response: SpinBox = app.controls.number_field(app.inspector, "物理响应 / %", float(segment.get("motion_weight", 1.0)) * 100.0, 0, 100, 1, func(value: float) -> void:
		app.edit("设置分段物理响应", func() -> void: segment.motion_weight = value * 0.01))
	response.tooltip_text = "0% 时该段跟随上游运动，自身不额外弯曲。"
	app.controls.number_field(app.inspector, "摆幅上限 / °", float(segment.get("motion_limit", 90.0)), 0, 90, 1, func(value: float) -> void:
		app.edit("设置分段摆幅上限", func() -> void: segment.motion_limit = value))

func motion_fields(part: Dictionary) -> void:
	if str(part.parent).is_empty() and not part.has("spring"): return
	section("关节与摆动")
	var inherit: CheckBox = app.controls.check_field(app.inspector, "跟随父部件显隐", part.get("inherit_visibility", false), func(value: bool) -> void:
		app.edit("设置父级显隐绑定", func() -> void: part.inherit_visibility = value))
	inherit.tooltip_text = "父部件隐藏时同步隐藏此部件。"
	var pinned: CheckBox = app.controls.check_field(app.inspector, "刚性贴合父级", part.get("physics_pinned", false), func(value: bool) -> void:
		app.edit("设置刚性贴合", func() -> void: part.physics_pinned = value)
		app.rebuild_inspector.call_deferred())
	pinned.tooltip_text = "跟随父级，保留本层关键帧，关闭本层物理摆动。"
	app.controls.check_field(app.inspector, "保持骨长", part.get("lock_bone_length", false), func(value: bool) -> void:
		app.edit("设置骨长约束", func() -> void: part.lock_bone_length = value))
	var limits: Array = part.get("rotation_limit", [])
	app.controls.check_field(app.inspector, "限制关节角度", limits.size() == 2, func(value: bool) -> void:
		app.edit("设置关节角度限制", func() -> void: part.rotation_limit = [-105, 105] if value else [])
		app.rebuild_inspector.call_deferred())
	if limits.size() == 2:
		app.controls.number_field(app.inspector, "最小角度 / °", limits[0], -179, 179, 1, func(value: float) -> void:
			app.edit("设置关节最小角度", func() -> void: part.rotation_limit[0] = minf(value, float(limits[1]))))
		app.controls.number_field(app.inspector, "最大角度 / °", limits[1], -179, 179, 1, func(value: float) -> void:
			app.edit("设置关节最大角度", func() -> void: part.rotation_limit[1] = maxf(value, float(limits[0]))))
	var spring: Dictionary = part.get("spring", {})
	if part.get("physics_pinned", false): return
	if part.get("kind", "part") != "joint":
		var presets := OptionButton.new()
		for option in ["柔性预设…", "长尾 / 旗帜", "猫耳", "围巾"]: presets.add_item(option)
		presets.item_selected.connect(func(index: int) -> void:
			if index == 0: return
			var preset: Dictionary = Bending.spring_preset(["", "tail", "ear", "scarf"][index])
			if spring.has("sections"):
				for field in ["sections", "segments", "path"]:
					if spring.has(field): preset[field] = spring[field]
			app.edit("应用柔性摆动预设", func() -> void: part.spring = preset)
			app.rebuild_inspector.call_deferred())
		app.inspector.add_child(presets)
	app.controls.check_field(app.inspector, "弹簧摆动", spring.get("enabled", false), func(value: bool) -> void:
		app.edit("设置弹簧摆动", func() -> void:
			part.spring = spring
			part.spring.enabled = value)
		app.rebuild_inspector.call_deferred())
	if not spring.get("enabled", false): return
	if part.get("kind", "part") != "joint":
		app.controls.action_row(app.inspector, "物理模拟", "bone", app.mesh_editing.show_physics_simulation.bind(part))
		var bend: CheckBox = app.controls.check_field(app.inspector, "局部物理弯曲", spring.get("bend", false), func(value: bool) -> void:
			app.edit("设置局部弯曲", func() -> void:
				part.spring.bend = value
				if value:
					if not part.spring.has("axis_angle"): part.spring.axis_angle = 90
					if not part.spring.has("pin"): part.spring.pin = 3)
			app.rebuild_inspector.call_deferred())
		bend.tooltip_text = "从枢轴沿指定方向固定贴图，固定区之外随物理弯曲。"
		if spring.get("bend", false):
			app.controls.number_field(app.inspector, "弯曲方向 / °", spring.get("axis_angle", 90), -180, 180, 1, func(value: float) -> void:
				app.edit("修改弯曲方向", func() -> void: part.spring.axis_angle = value))
			app.controls.number_field(app.inspector, "根部固定长度 / px", spring.get("pin", 3), 0, 512, 0.5, func(value: float) -> void:
				app.edit("修改根部固定长度", func() -> void: part.spring.pin = value))
			app.controls.number_field(app.inspector, "柔性链节数", spring.get("segments", 1), 1, 8, 1, func(value: float) -> void:
				app.mesh_editing.set_section_count(part, int(value)))
			app.controls.number_field(app.inspector, "末端延迟 / %", 100.0 * float(spring.get("lag", 0.55)), 0, 100, 1, func(value: float) -> void:
				app.edit("修改末端延迟", func() -> void: part.spring.lag = value * 0.01))
			app.controls.action_row(app.inspector, "在画布编辑物理分段", "bone", func() -> void: app.mesh_editing.show_physics_sections(part))
	for entry in [["limit", "最大摆幅 / °", 28, 1, 90], ["stiffness", "刚度", 48, 8, 180], ["damping", "阻尼", 8, 1, 40]]:
		var setting := str(entry[0])
		app.controls.number_field(app.inspector, entry[1], spring.get(setting, entry[2]), entry[3], entry[4], 1, func(value: float) -> void:
			app.edit("修改弹簧参数", func() -> void: part.spring[setting] = value))
	app.controls.number_field(app.inspector, "运动权重", spring.get("weight", 1), 0, 1, 0.05, func(value: float) -> void:
		app.edit("修改运动权重", func() -> void: part.spring.weight = value))
	app.controls.number_field(app.inspector, "旋转响应 / %", float(spring.get("angular_weight", 1.0 if spring.get("bend", false) else 0.0)) * 100.0, 0, 100, 1, func(value: float) -> void:
		app.edit("修改旋转物理响应", func() -> void: part.spring.angular_weight = value * 0.01))

func effect_fields(clip: Dictionary) -> void:
	section("程序特效")
	var add := OptionButton.new()
	add.add_item("在当前帧添加特效")
	for preset in Effects.NAMES: add.add_item(Effects.NAMES[preset])
	add.item_selected.connect(func(index: int) -> void:
		if index == 0: return
		var preset: String = Effects.NAMES.keys()[index - 1]
		app.edit("添加程序特效", func() -> void:
			if not clip.has("effects"): clip.effects = []
			if clip.effects.size() < 64:
				clip.effects.append({"preset": preset, "frame": app.frame,
					"part": "" if preset == "dust" else app.selected, "size": 1.0}))
		app.rebuild_inspector.call_deferred())
	app.inspector.add_child(add)
	for cue in clip.get("effects", []):
		var row := HBoxContainer.new()
		app.inspector.add_child(row)
		var title: Label = app.controls.label(str(Effects.NAMES.get(cue.preset, cue.preset)))
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(title)
		app.controls.tool_button(row, "pencil", "编辑特效与生成位置", func() -> void: app.show_effect_editor(clip, cue))
		app.controls.tool_button(row, "trash", "删除此特效", func() -> void:
			app.edit("删除程序特效", func() -> void: clip.effects.erase(cue))
			app.rebuild_inspector.call_deferred())
		app.controls.number_field(app.inspector, "触发帧", int(cue.frame) + 1, 1, int(clip.frames), 1, func(value: float) -> void:
			app.edit("移动特效触发帧", func() -> void: cue.frame = int(value) - 1))

func pixel_inspector(p: Dictionary) -> void:
	section(("蒙版 · " if app.pixel.mask_paint else "绘制 · ") + p.name)
	if app.pixel.free_transform != null:
		section("自由变换")
		var row := HBoxContainer.new()
		app.inspector.add_child(row)
		app.controls.tool_button(row, "flip", "水平翻转", app.pixel.flip_transform.bind(0))
		app.controls.tool_button(row, "flip_y", "垂直翻转", app.pixel.flip_transform.bind(1))
		app.controls.tool_button(row, "rotate", "顺时针旋转 90°", app.pixel.rotate_transform.bind(90.0))
		app.controls.action_row(app.inspector, "应用变换", "check", app.pixel.apply_transform)
		app.controls.action_row(app.inspector, "取消变换", "close", app.pixel.cancel_transform)
		return

	if not app.pixel.mask_paint:
		var scope := HBoxContainer.new()
		scope.add_theme_constant_override("separation", 4)
		app.inspector.add_child(scope)
		var group := ButtonGroup.new()
		for i in 2:
			var option: Button = app.controls.button(scope, ["当前帧", "共用图片"][i], func() -> void:
				app.pixel_frame_edit = i == 0
				app.rebuild_inspector.call_deferred())
			option.toggle_mode = true
			option.button_group = group
			option.button_pressed = app.pixel_frame_edit == (i == 0)
			option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			option.tooltip_text = ["只修改当前帧。会自动添加换图关键帧，保留后续画面。", "直接编辑所有引用这张图的帧，不自动添加关键帧。"][i]

	if app.pixel.tool == "picker" and not app.pixel.mask_paint:
		var sampling := OptionButton.new()
		sampling.add_item("取色 · 所有可见图层")
		sampling.add_item("取色 · 仅当前图层")
		sampling.select(0 if app.pixel.sample_all else 1)
		sampling.item_selected.connect(func(i: int) -> void: app.pixel.sample_all = i == 0)
		app.inspector.add_child(sampling)
	if app.pixel.tool == "shape":
		section(["空心矩形", "实心矩形", "空心圆形", "实心圆形"][app.pixel.shape_kind])
		if app.pixel.shape_kind % 2 == 0:
			app.controls.number_field(app.inspector, "线条粗细 / px", app.pixel.shape_width, 1, 256, 1,
				func(value: float) -> void: app.pixel.shape_width = int(value))

	if app.pixel.tool in ["pencil", "eraser"]:
		var tips := OptionButton.new()
		tips.tooltip_text = "笔刷形状"
		var keys := BrushTips.NAMES.keys()
		for key in keys: tips.add_item(BrushTips.NAMES[key])
		tips.select(keys.find(app.pixel.brush_tip))
		app.inspector.add_child(tips)
		tips.item_selected.connect(func(index: int) -> void:
			app.pixel.brush_tip = keys[index]
			app.rebuild_inspector.call_deferred())
	if app.pixel.tool in ["pencil", "eraser", "smudge"]:
		var is_smudge: bool = app.pixel.tool == "smudge"
		brush_size_field = app.controls.number_field(app.inspector, "涂抹大小 / px" if is_smudge else "笔刷大小 / px",
			app.pixel.active_brush_size(), 1, 256, 1, func(value: float) -> void: app.pixel.set_active_brush_size(int(value)))
		brush_size_field.tooltip_text = "[ / ] 调整大小，按住 Shift 每次调整 8 px"
		if is_smudge:
			app.controls.number_field(app.inspector, "涂抹强度 / %", app.pixel.smudge_strength * 100.0, 0, 100, 1,
				func(value: float) -> void: app.pixel.smudge_strength = value * 0.01)
		var stable: SpinBox = app.controls.number_field(app.inspector, "笔画稳定", app.pixel.smoothing, 0, 10, 1, func(value: float) -> void:
			app.pixel.smoothing = int(value))
		stable.tooltip_text = "0 级直接跟随指针，级别越高时画笔跟随越慢。"
		if app.pixel.tool == "pencil":
			var perfect: CheckBox = app.controls.check_field(app.inspector, "像素完美（Pixel Perfect）", app.pixel.pixel_perfect, func(value: bool) -> void:
				app.pixel.pixel_perfect = value)
			perfect.tooltip_text = "1 px 像素笔去除同一笔画中的 L 形拐角。"
			perfect.disabled = app.pixel.brush_size != 1 or app.pixel.brush_tip not in ["pixel", "pixel_circle"]
			brush_size_field.value_changed.connect(func(value: float) -> void:
				perfect.disabled = int(value) != 1 or app.pixel.brush_tip not in ["pixel", "pixel_circle"])

	if app.pixel.tool in ["pencil", "eraser"]: symmetry_fields()

	section("画笔颜色")
	var colors := HBoxContainer.new()
	app.inspector.add_child(colors)
	for i in 2:
		if i == 1:
			var swap: Button = app.controls.tool_button(colors, "flip", "交换主副色  X", app.pixel.change_color_pair.bind(false))
			swap.size_flags_vertical = Control.SIZE_SHRINK_END
		var channel := VBoxContainer.new()
		channel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		colors.add_child(channel)
		channel.add_child(app.controls.label("左键 · 主色" if i == 0 else "右键 · 副色", 12, ThemeKit.INK_2))
		var picker := ColorPickerButton.new()
		picker.custom_minimum_size.y = 30
		picker.edit_alpha = not app.pixel.mask_paint
		picker.tooltip_text = "Alt + %s拖动取色 · D 恢复黑白" % ("左键" if i == 0 else "右键")
		channel.add_child(picker)
		var wheel := picker.get_picker()
		wheel.picker_shape = ColorPicker.SHAPE_HSV_WHEEL
		ThemeKit.style_color_picker(wheel)
		picker.color_changed.connect(func(c: Color) -> void:
			app.pixel.set_paint_color(i == 0, c)
			sync_paint_colors())
		paint_colors.append(picker)
	sync_paint_colors()
	if app.pixel.mask_paint:
		app.controls.action_row(app.inspector, "黑色隐藏 / 白色显示", "mask", func() -> void:
			app.pixel.mask_primary = Color.BLACK
			app.pixel.mask_secondary = Color.WHITE
			sync_paint_colors())
		app.controls.action_row(app.inspector, "返回图层绘制", "pencil", app.toggle_layer_mask.bind(p.id))
		return

	section("色板")
	palette_panel.build(app.inspector)

	rule()
	section("图片操作")
	app.controls.action_row(app.inspector, "当前帧独立换图", "copy", app.isolate_frame)
	var previous: Button = app.controls.action_row(app.inspector, "复制上一帧图片", "copy", app.copy_previous_frame)
	previous.disabled = app.frame == 0
	app.controls.action_row(app.inspector, "新建空白帧", "new", app.blank_frame)
	app.controls.action_row(app.inspector, "导入当前帧图片", "image", app.choose_frame_replacement)
	var crop: Button = app.controls.action_row(app.inspector, "裁去透明边缘", "fit", app.crop_image)
	crop.disabled = app.geometry_uses_canvas(p)
	if crop.disabled:
		crop.text = "无法裁边 · 已有坐标约束"
		crop.tooltip_text = "请先解除蒙版、网格或分段物理，避免裁边破坏绑定。"
	else: crop.tooltip_text = "按当前绘制范围裁掉全透明行列，并保留像素在角色里的位置。"
	app.controls.action_row(app.inspector, "调整画布 / 重采样", "flip", app.resize_dialog)

func symmetry_fields() -> void:
	var pixel: Control = app.pixel
	app.controls.check_field(app.inspector, "对称绘制", pixel.symmetry_enabled, func(value: bool) -> void:
		pixel.symmetry_enabled = value
		pixel.queue_redraw()
		app.rebuild_inspector.call_deferred())
	if not pixel.symmetry_enabled or pixel.image == null: return
	app.controls.check_field(app.inspector, "显示对称轴", pixel.symmetry_guides, func(value: bool) -> void:
		pixel.symmetry_guides = value
		pixel.queue_redraw())
	app.controls.number_field(app.inspector, "轴数", pixel.symmetry_axes, 1, 8, 1, func(value: float) -> void:
		pixel.symmetry_axes = int(value)
		pixel.queue_redraw())
	app.controls.number_field(app.inspector, "轴角度 / °", pixel.symmetry_angle, 0, 180, 1, func(value: float) -> void:
		pixel.symmetry_angle = value
		pixel.queue_redraw())
	var radius: SpinBox = app.controls.number_field(app.inspector, "范围半径 / px", pixel.symmetry_radius, 0, 4096, 1,
		func(value: float) -> void:
			pixel.symmetry_radius = value
			pixel.queue_redraw())
	radius.tooltip_text = "0 表示整个图层。超出范围的笔画照常绘制。"
	for axis in 2:
		var center: Vector2 = pixel.symmetry_origin()
		app.controls.number_field(app.inspector, ["轴心 X / px", "轴心 Y / px"][axis], center[axis], -4096, 8192, 0.5,
			func(value: float) -> void:
				var next: Vector2 = pixel.symmetry_origin()
				next[axis] = value
				pixel.symmetry_center = next
				pixel.queue_redraw())
	app.controls.action_row(app.inspector, "轴心居中", "fit", func() -> void:
		pixel.symmetry_center = Vector2.INF
		pixel.queue_redraw()
		app.rebuild_inspector.call_deferred())

func sync_paint_colors() -> void:
	if paint_colors.size() != 2: return
	paint_colors[0].color = app.pixel.get_paint_color(true)
	paint_colors[1].color = app.pixel.get_paint_color(false)

func sync_brush_size() -> void:
	if is_instance_valid(brush_size_field): brush_size_field.value = app.pixel.active_brush_size()

func desktop_inspector() -> void:
	section("桌宠窗口")
	app.controls.number_field(app.inspector, "像素倍率", float(app.doc.model.desktop.scale), 1, 8, 1, func(v: float) -> void:
		app.edit("修改桌宠倍率", func() -> void: app.doc.model.desktop.scale = int(v)))
	app.controls.check_field(app.inspector, "窗口置顶", bool(app.doc.model.desktop.always_on_top), func(v: bool) -> void:
		app.edit("修改置顶", func() -> void: app.doc.model.desktop.always_on_top = v))
	app.controls.check_field(app.inspector, "自由漫游", bool(app.doc.model.desktop.wander), func(v: bool) -> void:
		app.edit("修改漫游", func() -> void: app.doc.model.desktop.wander = v))
	var typing = app.doc.model.modules.get(DesktopStates.TYPING_MODULE)
	if typing is Dictionary:
		app.controls.check_field(app.inspector, "键盘互动", bool(typing.get("enabled", true)), func(v: bool) -> void:
			app.edit("修改键盘互动", func() -> void: typing.enabled = v))
	app.controls.gap(app.inspector, 4)
	app.desktop_start_button = app.controls.action_row(app.inspector, "启动独立桌宠", "play", app.launch_desktop)
	app.desktop_stop_button = app.controls.action_row(app.inspector, "停止试演", "pause", app.stop_desktop)
	app.update_desktop_buttons()
	app.controls.action_row(app.inspector, "桌宠配置", "keys", app.show_desktop_profiles)
	app.controls.action_row(app.inspector, "控制绑定", "keys", app.show_controls)
	app.controls.action_row(app.inspector, "状态与动作", "key", app.show_desktop_states)
	app.controls.action_row(app.inspector, "特效快捷键", "keys", app.show_desktop_effects)

# --- 排版小工具 ---------------------------------------------------------

func section(title: String) -> void:
	if app.inspector.get_child_count() > 0: app.controls.gap(app.inspector, 6)
	var row := HBoxContainer.new()
	app.inspector.add_child(row)
	var label: Label = app.controls.heading(row, title)
	app.controls.resize_label(label, 194)
	label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	label.add_theme_color_override("font_color", ThemeKit.INK)
	var line := HSeparator.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(line)

## 分区之间的细线：上下各留白，避免把界面切成一条条表格。
func rule() -> void:
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_top", 10)
	wrap.add_theme_constant_override("margin_bottom", 8)
	wrap.add_child(HSeparator.new())
	app.inspector.add_child(wrap)
