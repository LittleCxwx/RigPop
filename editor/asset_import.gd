extends RefCounted

const Character = preload("res://core/character.gd")
const PsdReader = preload("res://services/psd_reader.gd")
const PsdMapper = preload("res://services/psd_mapper.gd")
const PsdImportDialog = preload("res://editor/psd_import_dialog.gd")
const Store = preload("res://services/project_store.gd")
const Presets = preload("res://core/presets.gd")
const Templates = preload("res://services/templates.gd")
const ThemeKit = preload("res://editor/theme.gd")
const ScrubSpinBox = preload("res://editor/scrub_spin_box.gd")

var app: Control

func _init(editor: Control) -> void:
	app = editor

func import_image() -> void:
	app.file_purpose = "image"
	app.file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	app.file_dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 图片或规则图集"])
	app.file_dialog.title = "导入美术素材"
	app.file_dialog.popup_centered()

func import_psd(append_layers: bool = false) -> void:
	app.file_purpose = "psd_layers" if append_layers else "psd"
	app.file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	app.file_dialog.filters = PackedStringArray(["*.psd ; Photoshop 分层文件"])
	app.file_dialog.title = "向当前工程添加 PSD 图层" if append_layers else "从 PSD 新建角色"
	app.file_dialog.popup_centered()

## 读取 PSD、按骨骼模板自动匹配图层，然后让用户逐项确认后再装配。

func accept_psd(path: String, append_layers: bool = false) -> void:
	var reader := PsdReader.new()
	var progress := AcceptDialog.new()
	progress.title = "PSD 导入"
	progress.dialog_text = "正在读取图层…"
	progress.get_ok_button().hide()
	progress.unresizable = true
	app.add_child(progress)
	progress.popup_centered(Vector2i(300, 100))
	var worker := Thread.new()
	var started := worker.start(reader.load_file.bind(path))
	if started != OK:
		progress.queue_free()
		app.notify("无法启动 PSD 导入", true)
		return
	while worker.is_alive():
		await app.get_tree().create_timer(0.05).timeout
	var error: String = worker.wait_to_finish()
	progress.queue_free()
	if not error.is_empty():
		app.notify(error, true)
		return
	var dialog := PsdImportDialog.new()
	dialog.setup(reader, path, append_layers)
	dialog.import_requested.connect(func(chosen: Array, rig: String) -> void:
		if append_layers: append_psd_layers(path, reader.layers, chosen)
		else: apply_psd(path, reader, chosen, rig))
	app.add_child(dialog)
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
		app.notify("\n".join(errors), true)
		return
	app.begin_change()
	app.doc.restore(candidate.snapshot())
	app.doc.path = ""
	app.active_template = ""
	app.references.selected = ""
	app.selected = str(model.parts[0].id)
	app.action_id = str(model.actions[0].id)
	app.frame = 0
	app.playing = false
	app.commit_change("导入 PSD")
	app.refresh_all()
	app.notify("已导入 %d 个部件与 %d 个动作" % [chosen.size(), model.actions.size()])

func psd_origin(entries: Array) -> Array:
	var bounds := Rect2(entries[0].position, entries[0].size)
	for entry in entries:
		bounds = bounds.merge(Rect2(entry.position, entry.size))
	return [bounds.get_center().x, bounds.end.y]

func append_psd_layers(path: String, all_layers: Array, chosen: Array) -> void:
	if chosen.is_empty(): return
	if app.doc.model.parts.size() + chosen.size() > 256:
		app.notify("添加后会超过 256 个部件", true)
		return
	var source_data := FileAccess.get_file_as_bytes(path)
	if source_data.is_empty():
		app.notify("无法读取 PSD 源文件", true)
		return
	var source_key := "sources/" + FileAccess.get_sha256(path).left(20) + ".psd"
	var origin := psd_origin(all_layers)
	for record in Store.psd_records(app.doc.model):
		if record is Dictionary and record.get("source_file") == source_key and Character.valid_vector(record.get("origin")):
			origin = record.origin
			break
	var ordered := chosen.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("z", 0)) < int(b.get("z", 0)))
	app.begin_change()
	var reference := Character.find_part(app.doc.model, app.selected)
	var mapping := []
	for entry in ordered:
		var id := Character.uid("part")
		var pivot := Vector2(entry.size) * 0.5
		var position := Vector2(entry.position) + pivot - Character.vec(origin)
		var part := Character.part(id, entry.name, "", [position.x, position.y], [pivot.x, pivot.y], 0)
		part.visible = bool(entry.get("visible", true))
		app.doc.model.parts.append(part)
		app.place_layer(part, reference)
		reference = part
		app.doc.images[part.asset] = entry.image
		mapping.append({"key": entry.get("key", ""), "name": entry.name, "part": id, "role": ""})
	app.doc.sources[source_key] = source_data
	if not app.doc.model.has("modules"): app.doc.model.modules = {}
	var settings: Dictionary = app.doc.model.modules.get("import.psd", {})
	var records: Array = settings.get("imports", [])
	records.append({"source": path.get_file(), "source_file": source_key, "origin": origin, "layers": mapping})
	settings.imports = records
	app.doc.model.modules["import.psd"] = settings
	app.doc.refresh_textures()
	app.references.selected = ""
	app.selected = reference.id
	app.commit_change("添加 PSD 图层")
	app.refresh_all()
	app.notify("已添加 %d 个 PSD 图层" % chosen.size())

func accept_image(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty(): app.notify("图片无法读取", true); return
	if img.get_width() > 4096 or img.get_height() > 4096: app.notify("图片不能超过 4096 × 4096 像素", true); return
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
	col.add_child(app.controls.label("%d × %d px" % [img.get_width(), img.get_height()], 12, ThemeKit.MUTED))
	var row := HBoxContainer.new()
	col.add_child(row)
	row.add_child(app.controls.label("图集列数"))
	var cols := ScrubSpinBox.new()
	cols.min_value = 1; cols.max_value = 64; cols.value = 1
	row.add_child(cols)
	row.add_child(app.controls.label("行数"))
	var rows := ScrubSpinBox.new()
	rows.min_value = 1; rows.max_value = 64; rows.value = 1
	row.add_child(rows)
	dialog.confirmed.connect(func() -> void:
		var count := int(cols.value) * int(rows.value)
		if count > 240 or img.get_width() % int(cols.value) != 0 or img.get_height() % int(rows.value) != 0:
			app.notify("图集尺寸必须整除行列数，最多 240 帧", true); return
		app.begin_change()
		var id := Character.uid("part")
		var frame_size := Vector2i(img.get_width() / int(cols.value), img.get_height() / int(rows.value))
		var p := Character.part(id, path.get_basename().get_file(), "", [0, 0], [frame_size.x / 2, frame_size.y], 5)
		app.doc.model.parts.append(p)
		app.place_layer(p, Character.find_part(app.doc.model, app.selected))
		var clip := Character.action(Character.uid("action"), p.name, count)
		for i in count:
			var asset := "assets/%s_%03d.png" % [id, i]
			app.doc.images[asset] = img.get_region(Rect2i(Vector2i(i % int(cols.value), i / int(cols.value)) * frame_size, frame_size))
			if i == 0: p.asset = asset
			if count > 1: Character.set_key(clip, id, i, {"asset": asset, "position": [0, 0], "rotation": 0})
		if count > 1:
			app.doc.model.actions.append(clip)
			app.action_id = clip.id
			app.frame = 0
		app.doc.refresh_textures()
		app.commit_change("导入图片")
		app.references.selected = ""
		app.selected = id
		app.refresh_all()
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	app.add_child(dialog)
	dialog.popup_centered(Vector2i(400, 320))

## 预设动作库：按当前骨骼列出可用动作，勾选后一次性添加。
