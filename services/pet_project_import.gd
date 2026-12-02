extends RefCounted

const Character = preload("res://core/character.gd")
const Store = preload("res://services/project_store.gd")
const IconImport = preload("res://services/icon_import.gd")
const PREFIX := "pet_import_"
const CHARACTER_FILE := "character.rigpop.json"

static func import_to(path: String, library: String) -> Dictionary:
	var read := read_documents(path)
	if not read.error.is_empty(): return read
	var group := library.path_join(PREFIX + Character.uid("project"))
	var staging := group + ".staging"
	var primary := ""
	var icon: Image
	if path.get_file() == "manifest.json":
		var icon_path := path.get_base_dir().path_join("pet-icon.png")
		if FileAccess.file_exists(icon_path):
			var result := IconImport.read(icon_path)
			if not result.error.is_empty(): return {"error": result.error}
			icon = result.image
	for doc in read.documents:
		doc.model.id = Character.uid("character")
		var directory := staging.path_join(doc.model.id)
		var error: String = doc.save_to(directory)
		if not error.is_empty(): return {"error": error}
		if primary.is_empty(): primary = group.path_join(doc.model.id).path_join(CHARACTER_FILE)
	if icon != null and icon.save_png(staging.path_join("pet-icon.png")) != OK:
		return {"error": "无法保存桌宠包中的图标"}
	var err := DirAccess.rename_absolute(staging, group)
	for attempt in 10:
		if err == OK: break
		OS.delay_msec(50)
		err = DirAccess.rename_absolute(staging, group)
	if err != OK: return {"error": "无法写入本机角色库（%d）" % err}
	return {"error": "", "path": primary, "count": read.documents.size()}

static func read_documents(path: String) -> Dictionary:
	var files := [path]
	var expected_ids := [""]
	if path.get_file() == "manifest.json":
		var manifest = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not manifest is Dictionary or manifest.get("target") != "桌宠" or manifest.get("package_format_version") != 1:
			return {"error": "请选择 RigPop 桌宠包的 manifest.json"}
		var base := path.get_base_dir()
		var primary := str(manifest.get("id", ""))
		if not Character.safe_id(primary) or manifest.get("character") != "character/" + CHARACTER_FILE:
			return {"error": "桌宠包的主角色条目无效"}
		files[0] = base.path_join("character").path_join(CHARACTER_FILE)
		expected_ids[0] = primary
		var roster = manifest.get("characters", [])
		if not roster is Array or roster.size() > 33: return {"error": "桌宠包的角色列表无效"}
		var listed := {}
		for entry in roster:
			if not entry is Dictionary or not entry.get("id") is String: return {"error": "桌宠包的角色条目无效"}
			var id: String = entry.id
			if not Character.safe_id(id) or listed.has(id): return {"error": "桌宠包的角色 ID 无效或重复"}
			listed[id] = true
			var relative := "character/" + CHARACTER_FILE if id == primary else "characters/%s/%s" % [id, CHARACTER_FILE]
			if entry.get("path") != relative: return {"error": "桌宠包的角色路径无效"}
			if id == primary: continue
			files.append(base.path_join(relative))
			expected_ids.append(id)
	var documents := []
	for i in files.size():
		if not FileAccess.file_exists(files[i]): return {"error": "桌宠包缺少角色工程：" + files[i]}
		var doc := Store.new()
		var error: String = doc.open_file(files[i])
		if not error.is_empty(): return {"error": error}
		if not str(expected_ids[i]).is_empty() and doc.model.id != expected_ids[i]:
			return {"error": "桌宠包的角色 ID 与清单不一致"}
		documents.append(doc)
	return {"error": "", "documents": documents}

static func is_group(folder: String) -> bool:
	return folder.begins_with(PREFIX) and not folder.ends_with(".staging")

static func member_files(group: String) -> PackedStringArray:
	var files := PackedStringArray()
	if not is_group(group.get_file()) or not DirAccess.dir_exists_absolute(group): return files
	for folder in DirAccess.get_directories_at(group):
		if not Character.safe_id(folder): continue
		var path := group.path_join(folder).path_join(CHARACTER_FILE)
		if FileAccess.file_exists(path): files.append(path)
	return files

static func icon_path(group: String) -> String:
	var path := group.path_join("pet-icon.png")
	return path if is_group(group.get_file()) and FileAccess.file_exists(path) else ""
