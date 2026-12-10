extends RefCounted

const Character = preload("res://core/character.gd")

var model: Dictionary = {}
var images: Dictionary = {}
var textures: Dictionary = {}
var reference_art: Dictionary = {}
var sources: Dictionary = {}
var path := ""
var saved_fingerprint := ""

static func safe_source(path: String) -> bool:
	return path.get_base_dir() == "sources" and path.get_extension() == "psd" and Character.safe_id(path.get_file().get_basename())

static func psd_records(model_data: Dictionary) -> Array:
	var settings = model_data.get("modules", {}).get("import.psd", {})
	if not settings is Dictionary: return []
	var records = settings.get("imports", [])
	return [settings] + records if records is Array else [settings]

func snapshot() -> Dictionary:
	var art := {}
	for key in images:
		art[key] = images[key].save_png_to_buffer()
	return {"model": model.duplicate(true), "art": art, "reference_art": reference_art.duplicate(), "sources": sources.duplicate(), "path": path}

func restore(state: Dictionary) -> void:
	model = state.model.duplicate(true)
	path = str(state.get("path", ""))
	sources = state.get("sources", {}).duplicate()
	reference_art = state.get("reference_art", {}).duplicate()
	images.clear()
	for key in state.art:
		var img := Image.new()
		img.load_png_from_buffer(state.art[key])
		images[key] = img
	refresh_textures()

func refresh_textures() -> void:
	textures.clear()
	for key in images:
		textures[key] = ImageTexture.create_from_image(images[key])

static func reference_asset(image: Image, png: PackedByteArray) -> Dictionary:
	# Immutable references share the same texture and PNG across undo snapshots.
	return {"texture": ImageTexture.create_from_image(image), "png": png, "digest": hash(png)}

func fingerprint() -> String:
	var parts := JSON.stringify(model)
	for key in images:
		parts += str(key) + str(hash(images[key].get_data()))
	for key in reference_art:
		parts += str(key) + str(reference_art[key].digest)
	return parts.sha256_text()

func dirty() -> bool:
	return fingerprint() != saved_fingerprint

func save_to(directory: String, include_sources: bool = true) -> String:
	var errors := Character.validate(model)
	if not errors.is_empty():
		return "\n".join(errors)
	var target := directory.path_join("character.rigpop.json")
	if FileAccess.file_exists(target):
		var existing = JSON.parse_string(FileAccess.get_file_as_string(target))
		if not existing is Dictionary or str(existing.get("id", "")) != str(model.id):
			return "此目录包含其他角色或损坏工程，请选择空目录"
	var asset_dir := directory.path_join("assets")
	if DirAccess.make_dir_recursive_absolute(asset_dir) != OK:
		return "无法创建目录：" + directory
	# Content-addressed files make the JSON rename the transaction commit point.
	var disk_model := model.duplicate(true)
	if include_sources:
		for relative in sources:
			if not safe_source(str(relative)):
				return "源文件路径无效"
			if DirAccess.make_dir_recursive_absolute(directory.path_join(str(relative).get_base_dir())) != OK:
				return "无法创建源文件目录"
			var source := FileAccess.open(directory.path_join(relative), FileAccess.WRITE)
			if source == null: return "无法保存 PSD 源文件"
			source.store_buffer(sources[relative])
			source.close()
	else:
		for record in psd_records(disk_model):
			if record is Dictionary: record.erase("source_file")
		disk_model.erase("references")
		for part in disk_model.parts: part.erase("locked")
	var mapping := {}
	var required := {}
	for p in model.parts:
		required[p.asset] = true
		if p.has("mask"): required[p.mask] = true
	for clip in model.actions:
		for keys in clip.tracks.values():
			for key in keys:
				if key.has("asset"): required[key.asset] = true
	for reference in disk_model.get("references", []):
		if not reference_art.has(reference.asset): return "缺少参考图片：" + str(reference.asset)
		required[reference.asset] = true
	for key in required:
		var bytes: PackedByteArray
		if images.has(key): bytes = images[key].save_png_to_buffer()
		elif reference_art.has(key): bytes = reference_art[key].png
		else: return "缺少素材：" + str(key)
		var relative := "assets/%s_%s.png" % [str(key).sha256_text().left(8), bytes.hex_encode().sha256_text().left(20)]
		var f := FileAccess.open(directory.path_join(relative), FileAccess.WRITE)
		if f == null:
			return "素材写入失败：" + relative
		f.store_buffer(bytes)
		f.close()
		mapping[key] = relative
	for p in disk_model.parts:
		if mapping.has(p.asset):
			p.asset = mapping[p.asset]
		if p.has("mask"): p.mask = mapping[p.mask]
	for reference in disk_model.get("references", []): reference.asset = mapping[reference.asset]
	for clip in disk_model.actions:
		for keys in clip.tracks.values():
			for key in keys:
				if key.has("asset") and mapping.has(key.asset):
					key.asset = mapping[key.asset]
	var file := FileAccess.open(target + ".tmp", FileAccess.WRITE)
	if file == null:
		return "目录不可写：" + directory
	file.store_string(JSON.stringify(disk_model, "\t"))
	file.close()
	if FileAccess.file_exists(target):
		if DirAccess.copy_absolute(target, target + ".bak") != OK:
			return "无法建立恢复备份"
	if DirAccess.rename_absolute(target + ".tmp", target) != OK:
		return "无法完成工程写入，原数据与备份仍保留"
	path = directory
	saved_fingerprint = fingerprint()
	return ""

func open_file(file_path: String) -> String:
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(file_path)) != OK:
		return "工程 JSON 无法解析：" + parser.get_error_message()
	if not parser.data is Dictionary:
		return "工程根节点必须为对象"
	var errors := Character.validate(parser.data)
	if not errors.is_empty():
		return "\n".join(errors)
	var next_images := {}
	var assets: Array = []
	for p in parser.data.parts:
		assets.append(p.asset)
		if p.has("mask"): assets.append(p.mask)
	for clip in parser.data.actions:
		for keys in clip.tracks.values():
			for key in keys:
				if key.has("asset"):
					assets.append(key.asset)
	for relative in assets:
		if not Character.safe_path(str(relative)):
			return "素材路径越界"
		var source_path: String = file_path.get_base_dir().path_join(relative)
		var img: Image
		if source_path.begins_with("res://") and ResourceLoader.exists(source_path, "Texture2D"):
			img = (load(source_path) as Texture2D).get_image()
		else:
			img = Image.load_from_file(source_path)
		if img == null or img.is_empty():
			return "素材缺失：" + str(relative)
		if img.get_width() > 4096 or img.get_height() > 4096:
			return "素材超过 4096 像素上限"
		img.convert(Image.FORMAT_RGBA8)
		next_images[relative] = img
	var next_sources := {}
	for record in psd_records(parser.data):
		if not record is Dictionary: continue
		var source_key := str(record.get("source_file", ""))
		if source_key.is_empty() or next_sources.has(source_key): continue
		if not safe_source(source_key): return "PSD 源文件路径无效"
		var source_path := file_path.get_base_dir().path_join(source_key)
		if not FileAccess.file_exists(source_path): return "PSD 源文件缺失：" + source_key
		next_sources[source_key] = FileAccess.get_file_as_bytes(source_path)
	var next_references := {}
	for reference in parser.data.get("references", []):
		if next_references.has(reference.asset): continue
		var bytes := FileAccess.get_file_as_bytes(file_path.get_base_dir().path_join(reference.asset))
		var image := Image.new()
		if image.load_png_from_buffer(bytes) != OK or image.is_empty(): return "参考图片缺失或无法读取：" + str(reference.asset)
		if image.get_width() > 4096 or image.get_height() > 4096: return "参考图片超过 4096 像素上限"
		next_references[reference.asset] = reference_asset(image, bytes)
	model = parser.data
	images = next_images
	sources = next_sources
	reference_art = next_references
	path = file_path.get_base_dir()
	refresh_textures()
	saved_fingerprint = fingerprint()
	return ""
