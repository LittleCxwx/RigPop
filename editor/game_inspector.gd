extends RefCounted

const Setup = preload("res://core/game_setup.gd")
const Character = preload("res://core/character.gd")
const PolygonEditor = preload("res://editor/collision_polygon_editor.gd")

var app: Control

func _init(editor: Control) -> void:
	app = editor

func render() -> void:
	var data: Dictionary = app.doc.model.game
	var playable := Setup.role(app.doc.model) == "player"
	heading("游戏身份")
	choice(Setup.ROLES, Setup.role(app.doc.model), func(id: String) -> void:
		app.game_keyboard = false
		update_game("role", id))
	if playable:
		choice(Setup.INPUTS, data.get("input_preset", "wasd"), func(id: String) -> void: update_game("input_preset", id))
		app.controls.action_row(app.inspector, "键盘接管", "keys", func() -> void:
			app.game_keyboard = true
			app.game_container.grab_focus())
		if data.get("input_preset") == "custom":
			app.controls.action_row(app.inspector, "控制绑定", "keys", app.show_controls)
		app.controls.number_field(app.inspector, "移动 / px·s", float(data.speed), 0, 4096, 1,
			func(value: float) -> void: update_game("speed", value, false))
	if Setup.role(app.doc.model) != "prop":
		collision_fields(data)

	heading("地图与显示")
	var maps := {"0": "障碍庭院", "1": "空白网格", "2": "跳跃试台"}
	choice(maps, str(app.game_world.map_kind), func(id: String) -> void: app.game_world.set_map(int(id)))
	choice(Setup.SAMPLING, data.get("sampling", "art"), func(id: String) -> void: update_game("sampling", id, false))
	app.controls.number_field(app.inspector, "显示倍率", float(data.get("visual_scale", 2.0)), 0.1, 8, 0.05,
		func(value: float) -> void: update_game("visual_scale", value, false))
	app.controls.number_field(app.inspector, "镜头倍率", app.game_world.zoom_factor, 0.25, 4, 0.05,
		func(value: float) -> void: app.game_world.zoom_factor = value)
	app.controls.action_row(app.inspector, "复位场景", "back", app.game_world.reset_world)

	heading("动作试演")
	var clips: Array = app.doc.model.actions
	var names := {"": "默认动作"}
	for clip in clips: names[clip.id] = str(clip.name)
	choice(names, data.get("autoplay", ""), func(id: String) -> void: update_game("autoplay", id, false))
	var list := HFlowContainer.new()
	app.inspector.add_child(list)
	for clip in clips:
		var id: String = clip.id
		var button: Button = app.controls.outline_button(list, clip.name, func() -> void:
			app.game_world.player.execute(id)
			app.game_motion_action = id
			app.rebuild_inspector.call_deferred(), "play")
		button.tooltip_text = clip.name
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.custom_minimum_size.x = clampf(app.theme.default_font.get_string_size(clip.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 46, 68, 210)
	if clips.is_empty(): return
	var action := Character.find_action(app.doc.model, app.game_motion_action)
	if action.is_empty(): action = clips[0]
	heading("动作轨迹 · " + str(action.name))
	names.erase("")
	choice(names, action.id, func(id: String) -> void:
		app.game_motion_action = id
		app.rebuild_inspector.call_deferred())
	motion_fields(action)

func collision_fields(game: Dictionary) -> void:
	heading("碰撞体")
	app.controls.check_field(app.inspector, "显示碰撞轮廓", app.game_world.collision_visible(), app.game_world.show_collision)
	var collision := Setup.collision_settings(game)
	choice(Setup.COLLISION_SHAPES, collision.shape, func(id: String) -> void:
		collision.shape = id
		update_game("collision", collision))
	if collision.shape == "circle":
		app.controls.number_field(app.inspector, "半径 / px", float(game.collision_radius), 1, 256, 0.25,
			func(value: float) -> void: update_game("collision_radius", value, false))
	elif collision.shape == "rectangle":
		collision_dimensions(collision, "size", ["宽度 / px", "高度 / px"], 1, 512)
	else:
		var polygon := PolygonEditor.new()
		polygon.points = Setup.polygon_points(collision.points)
		polygon.polygon_changed.connect(func(points: PackedVector2Array) -> void:
			var coordinates := []
			for point in points: coordinates.append([point.x, point.y])
			collision.points = coordinates
			update_game("collision", collision, false))
		polygon.invalid_polygon.connect(func() -> void:
			app.notify("轮廓需要 3～24 个顶点，边线不得交叉，且必须围成封闭区域。", true))
		app.inspector.add_child(polygon)
	collision_dimensions(collision, "offset", ["偏移 X / px", "偏移 Y / px"], -512, 512)

func collision_dimensions(collision: Dictionary, field: String, labels: Array, minimum: float, maximum: float) -> void:
	for axis in 2:
		app.controls.number_field(app.inspector, labels[axis], collision[field][axis], minimum, maximum, 0.25,
			func(value: float) -> void:
				collision[field][axis] = value
				update_game("collision", collision, false))

func motion_fields(action: Dictionary) -> void:
	var motion := Setup.create_motion()
	motion.merge(action.get("game_motion", {}), true)
	app.controls.check_field(app.inspector, "启用位移与跳跃", motion.enabled, func(value: bool) -> void:
		update_motion(action, "enabled", value)
		app.rebuild_inspector.call_deferred())
	if not motion.enabled: return
	choice(Setup.HEADINGS, motion.heading, func(id: String) -> void: update_motion(action, "heading", id))
	choice(Setup.CURVES, motion.curve, func(id: String) -> void: update_motion(action, "curve", id))
	for field in [["x", "横向位移 / px", -4096, 4096], ["y", "纵向位移 / px", -4096, 4096],
			["height", "跳跃高度 / px", 0, 4096], ["time", "行进时间 / %", 1, 100]]:
		var key: String = field[0]
		var factor := 100.0 if key == "time" else 1.0
		app.controls.number_field(app.inspector, field[1], float(motion[key]) * factor, field[2], field[3], 1,
			func(value: float) -> void: update_motion(action, key, value / factor))

func update_motion(action: Dictionary, field: String, value: Variant) -> void:
	app.edit("修改动作轨迹", func() -> void:
		var motion: Dictionary = action.get("game_motion", Setup.create_motion())
		motion[field] = value
		action.game_motion = motion)
	app.game_world.configure(app.doc.model, app.doc.textures)

func update_game(field: String, value: Variant, rebuild := true) -> void:
	var saved: Variant = value.duplicate(true) if value is Dictionary else value
	app.edit("修改游戏设置", func() -> void: app.doc.model.game[field] = saved)
	app.game_world.configure(app.doc.model, app.doc.textures)
	if rebuild: app.rebuild_inspector.call_deferred()

func heading(title: String) -> void:
	app.inspector.add_child(HSeparator.new())
	app.controls.heading(app.inspector, title)

func choice(labels: Dictionary, selected: String, callback: Callable) -> void:
	var picker := OptionButton.new()
	picker.fit_to_longest_item = false
	picker.clip_text = true
	for key in labels:
		picker.add_item(labels[key])
		picker.set_item_metadata(picker.item_count - 1, key)
		if key == selected: picker.select(picker.item_count - 1)
	picker.item_selected.connect(func(index: int) -> void: callback.call(str(picker.get_item_metadata(index))))
	app.inspector.add_child(picker)
