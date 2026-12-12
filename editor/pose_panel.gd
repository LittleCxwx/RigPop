extends RefCounted

const Character = preload("res://core/character.gd")
const ThemeKit = preload("res://editor/theme.gd")
const CHANNELS := {"位置": ["position"], "旋转": ["rotation", "rotation_spin"], "形变": ["mesh_offsets", "bend_turns"]}

var app: Control
var endpoints: Array[SpinBox] = []
var sliders: Array[HSlider] = []
var values: Array[Label] = []
var write_button: Button
var reset_button: Button
var result: Label
var preview := {}
var preview_model := {}
var target_clip := {}
var target_id := ""
var target_frame := 0

func _init(editor: Control) -> void:
	app = editor

# 用现有动作求值器在两个采样姿势之间插值。离散换图、显隐和扩展字段留在目标帧。
static func mix_pose(clip: Dictionary, id: String, frame: int, a: int, b: int, weights: Array) -> Dictionary:
	var start := Character.pose(clip, id, a)
	var end := Character.pose(clip, id, b)
	var mixed := Character.pose(clip, id, frame)
	start.frame = 0
	end.frame = 100
	var sample := {"frames": 101, "interpolation": "linear", "tracks": {id: [start, end]},
		"rotation_interpolation": clip.get("rotation_interpolation", "shortest")}
	for i in CHANNELS.size():
		var pose := Character.pose(sample, id, weights[i])
		for key in CHANNELS.values()[i]:
			if pose.has(key): mixed[key] = pose[key]
			else: mixed.erase(key)
	mixed.frame = frame
	return mixed

func build(part: Dictionary) -> void:
	target_clip = Character.find_action(app.doc.model, app.action_id)
	target_id = part.id
	target_frame = app.frame
	endpoints.clear()
	sliders.clear()
	values.clear()
	var panel = app.inspector_panel
	panel.section("姿势混合 · " + str(part.name))
	if app.playing or int(target_clip.get("frames", 0)) < 2:
		panel.section("播放中" if app.playing else "动作至少需要两帧")
		return
	var length := int(target_clip.frames)
	var a := -1
	var b := length
	for key in target_clip.tracks.get(target_id, []):
		if key.frame < target_frame: a = maxi(a, int(key.frame))
		if key.frame > target_frame: b = mini(b, int(key.frame))
	a = maxi(a, 0)
	b = mini(b, length - 1)
	var row := HBoxContainer.new()
	app.inspector.add_child(row)
	for i in 2:
		row.add_child(app.controls.label(["A", "B"][i], 13, ThemeKit.HIGHLIGHT))
		var spin := SpinBox.new()
		spin.min_value = 1
		spin.max_value = length
		spin.value = [a, b][i] + 1
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spin.tooltip_text = "取样帧 · 当前动作"
		row.add_child(spin)
		endpoints.append(spin)
		spin.value_changed.connect(func(_v: float) -> void: show_preview())
	var percent := roundi((target_frame - a) * 100.0 / maxi(1, b - a))
	for title in ["整体", "位置", "旋转", "形变"]:
		add_slider(title, percent)
	panel.section("目标 · 第 %d 帧" % (target_frame + 1))
	result = app.controls.label("", 12, ThemeKit.MUTED)
	app.inspector.add_child(result)
	var actions := HBoxContainer.new()
	app.inspector.add_child(actions)
	reset_button = app.controls.outline_button(actions, "复位", cancel, "undo")
	write_button = app.controls.primary_button(actions, "写入关键帧", apply)
	write_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	write_button.tooltip_text = "只写入当前部件的位置、旋转、网格与分段弯曲"
	reset_button.disabled = true
	write_button.disabled = true
	refresh_result()

func add_slider(title: String, percent: int) -> void:
	var row := HBoxContainer.new()
	app.inspector.add_child(row)
	var caption: Label = app.controls.label(title, 13, ThemeKit.INK)
	caption.custom_minimum_size.x = 32
	row.add_child(caption)
	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.y = 32
	slider.value = percent
	slider.tooltip_text = "0% 取 A 帧，100% 取 B 帧"
	row.add_child(slider)
	var readout: Label = app.controls.label("%d%%" % percent, 12, ThemeKit.HIGHLIGHT)
	readout.custom_minimum_size.x = 44
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(readout)
	var index := sliders.size()
	sliders.append(slider)
	values.append(readout)
	slider.value_changed.connect(func(value: float) -> void:
		if index == 0:
			for item in sliders: item.set_value_no_signal(value)
		show_preview())

func show_preview() -> void:
	if not valid_target(): return
	var weights := []
	for i in range(1, sliders.size()):
		weights.append(sliders[i].value)
		values[i].text = "%d%%" % sliders[i].value
	values[0].text = values[1].text if weights.min() == weights.max() else "混合"
	preview = mix_pose(target_clip, target_id, target_frame, int(endpoints[0].value) - 1, int(endpoints[1].value) - 1, weights)
	# 只复制要改写的轨道，素材、其余轨道与部件仍由文档持有。
	preview_model = app.doc.model.duplicate()
	preview_model.actions = app.doc.model.actions.duplicate()
	var clip := target_clip.duplicate()
	preview_model.actions[app.doc.model.actions.find(target_clip)] = clip
	clip.tracks = target_clip.tracks.duplicate()
	clip.tracks[target_id] = target_clip.tracks.get(target_id, []).duplicate()
	Character.set_key(clip, target_id, target_frame, preview)
	app.stage.view.model = preview_model
	app.stage.view.refresh_effects()
	app.stage.queue_redraw()
	reset_button.disabled = false
	write_button.disabled = false
	refresh_result()

func refresh_result() -> void:
	var pose := Character.pose(target_clip, target_id, target_frame) if preview.is_empty() else preview
	var p := Character.vec(pose.get("position", [0, 0]))
	result.text = "%s   X %.1f   Y %.1f   %.1f°" % ["原姿势" if preview.is_empty() else "预览", p.x, p.y, float(pose.get("rotation", 0))]

func valid_target() -> bool:
	return app.mode == 0 and app.inspector_panel.page == "参数" and not app.playing and not app.layer_locked(target_id) \
		and target_frame == app.frame and target_id == app.selected and is_same(target_clip, Character.find_action(app.doc.model, app.action_id))

func cancel(rebuild: bool = true) -> void:
	if preview.is_empty(): return
	preview = {}
	if is_same(app.stage.view.model, preview_model):
		app.stage.view.model = app.doc.model
		app.stage.view.refresh_effects()
		app.stage.queue_redraw()
	preview_model = {}
	if rebuild: app.rebuild_inspector.call_deferred()

func apply() -> void:
	if preview.is_empty() or not valid_target(): return
	var key := preview
	cancel()
	app.edit("混合姿势", func() -> void: Character.set_key(target_clip, target_id, target_frame, key))
	app.notify("已写入第 %d 帧的部件姿势" % (target_frame + 1))
