extends RefCounted

const Character = preload("res://core/character.gd")
const GameSetup = preload("res://core/game_setup.gd")
const Store = preload("res://services/project_store.gd")
const DesktopIcon = preload("res://exporters/desktop_icon.gd")
const RUNTIME_MANIFEST := "res://exporters/runtime_sources.json"

static func write(path: String, text: String) -> String:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return "无法创建导出目录"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return "无法写入：" + path
	file.store_string(text)
	return ""

static func character_scene(model: Dictionary, data_path: String) -> String:
	var role := GameSetup.role(model)
	var collision := GameSetup.collision_settings(model.game)
	var polygon: bool = collision.shape == "polygon"
	var disabled := str(role == "prop").to_lower()
	var text := '[gd_scene load_steps=%d format=3]\n[ext_resource type="Script" path="res://addons/rigpop_runtime/runtime/game/controller.gd" id="1"]\n' % (2 if polygon else 3)
	if collision.shape == "circle":
		text += '[sub_resource type="CircleShape2D" id="shape"]\nradius = %s\n' % var_to_str(float(model.game.collision_radius))
	elif collision.shape == "rectangle":
		text += '[sub_resource type="RectangleShape2D" id="shape"]\nsize = %s\n' % var_to_str(GameSetup.collision_vector(collision.size))
	var node_names := {"player": "RigPopPlayer", "npc": "RigPopNPC", "prop": "RigPopProp"}
	text += '[node name="%s" type="CharacterBody2D" groups=["rigpop_%s"]]\nscript = ExtResource("1")\nenabled = %s\ncharacter_file = "res://%s"\n' % [node_names[role], role, str(role == "player").to_lower(), data_path]
	text += '[node name="Collision" type="CollisionShape2D" parent="."]\n'
	var offset := var_to_str(GameSetup.collision_vector(collision.offset))
	if polygon:
		text += 'disabled = true\n[node name="CollisionPolygon" type="CollisionPolygon2D" parent="."]\n'
		text += 'polygon = %s\n' % var_to_str(GameSetup.polygon_points(collision.points))
	else:
		text += 'shape = SubResource("shape")\n'
	text += 'disabled = %s\nposition = %s\n' % [disabled, offset]
	return text

static func export_package(doc: RefCounted, directory: String, target: String, icon: Image = null, companions: Array = []) -> Dictionary:
	var errors := Character.validate(doc.model)
	if not errors.is_empty(): return {"error": "\n".join(errors), "path": ""}
	var runtime_sources := PackedStringArray()
	if target == "Godot":
		var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(RUNTIME_MANIFEST))
		if not manifest is Array or manifest.is_empty(): return {"error": "Godot 运行源码清单缺失或无效", "path": ""}
		runtime_sources = PackedStringArray(manifest)
	var members := [doc] + companions if target == "桌宠" else [doc]
	var member_ids := {}
	for member in members:
		var member_errors := Character.validate(member.model)
		if not member_errors.is_empty(): return {"error": "\n".join(member_errors), "path": ""}
		if member_ids.has(member.model.id): return {"error": "组合中的角色必须不同。", "path": ""}
		member_ids[member.model.id] = true
	var basename := "RigPop_%s_%s_%d" % [doc.model.id, {"Godot": "godot", "桌宠": "pet", "工程": "project"}.get(target, "project"), Time.get_unix_time_from_system()]
	var output := directory.path_join(basename)
	if DirAccess.dir_exists_absolute(output): return {"error": "目标已存在，请稍后再导出", "path": output}
	var staging := output + ".staging"
	var copy := Store.new()
	copy.restore(doc.snapshot())
	var data_relative: String = "characters/" + str(doc.model.id) if target == "Godot" else "character"
	var character_relative := data_relative + "/character.rigpop.json"
	var error: String = copy.save_to(staging.path_join(data_relative), target == "工程")
	if not error.is_empty(): return {"error": error, "path": staging}
	var roster := [{"id": doc.model.id, "name": doc.model.name, "path": character_relative}]
	for member in members.slice(1):
		var relative := "characters/" + str(member.model.id)
		var companion_copy := Store.new()
		companion_copy.restore(member.snapshot())
		error = companion_copy.save_to(staging.path_join(relative), false)
		if not error.is_empty(): return {"error": error, "path": staging}
		roster.append({"id": member.model.id, "name": member.model.name, "path": relative + "/character.rigpop.json"})
	if target == "Godot":
		for path in runtime_sources:
			# The shipped editor uses the plain-text copies bundled at build time.
			var source_path := "res://" + path if OS.has_feature("editor") else "res://exporters/generated/" + path + ".txt"
			var source := FileAccess.get_file_as_string(source_path)
			if source.is_empty(): return {"error": "导出源模板缺失：" + path, "path": staging}
			source = source.replace("res://core/", "res://addons/rigpop_runtime/core/").replace("res://services/", "res://addons/rigpop_runtime/services/").replace("res://runtime/", "res://addons/rigpop_runtime/runtime/")
			error = write(staging.path_join("addons/rigpop_runtime/" + path), source)
			if not error.is_empty(): return {"error": error, "path": staging}
		var role := GameSetup.role(doc.model)
		error = write(staging.path_join(data_relative + "/character.tscn"), character_scene(doc.model, character_relative))
		if not error.is_empty(): return {"error": error, "path": staging}
		# The generated preview extends the scene script without replacing user scenes later.
		error = write(staging.path_join("preview.gd"), 'extends "res://addons/rigpop_runtime/runtime/game/world.gd"\nfunc _ready() -> void:\n\t$Character.load_character("res://%s")\n\tfit_artwork()\n\tenabled = %s\n' % [character_relative, str(role == "player").to_lower()])
		if not error.is_empty(): return {"error": error, "path": staging}
		error = write(staging.path_join("preview.tscn"), '[gd_scene load_steps=3 format=3]\n[ext_resource type="PackedScene" path="res://addons/rigpop_runtime/runtime/game/world.tscn" id="1"]\n[ext_resource type="Script" path="res://preview.gd" id="2"]\n[node name="Preview" instance=ExtResource("1")]\nscript = ExtResource("2")\n')
		if not error.is_empty(): return {"error": error, "path": staging}
		error = write(staging.path_join("project.godot"), 'config_version=5\n[application]\nconfig/name="RigPop Character Preview"\nrun/main_scene="res://preview.tscn"\n[display]\nwindow/size/viewport_width=960\nwindow/size/viewport_height=640\n[rendering]\nrenderer/rendering_method="gl_compatibility"\ntextures/canvas_textures/default_texture_filter=0\n')
		if not error.is_empty(): return {"error": error, "path": staging}
	elif target == "桌宠":
		var host_root := OS.get_executable_path().get_base_dir().path_join("hosts") if not OS.has_feature("editor") else ProjectSettings.globalize_path("res://build/hosts")
		for filename in ["RigPopPet.exe", "RigPopPet.pck", "rigpop_windows.dll", "platform/windows/bin/rigpop_windows.dll"]:
			if not FileAccess.file_exists(host_root.path_join(filename)):
				return {"error": "缺少预构建桌宠宿主 " + filename + "。请先执行 tools/build.ps1。工程仍完整保留。", "path": staging}
			if DirAccess.make_dir_recursive_absolute(staging.path_join(filename).get_base_dir()) != OK:
				return {"error": "桌宠宿主目录创建失败", "path": staging}
			var destination: String = DesktopIcon.STAGED_EXE if icon != null and filename == "RigPopPet.exe" else filename
			if DirAccess.copy_absolute(host_root.path_join(filename), staging.path_join(destination)) != OK:
				return {"error": "桌宠宿主复制失败", "path": staging}
		if icon != null:
			error = DesktopIcon.apply(icon, staging)
			if not error.is_empty(): return {"error": error, "path": staging}
	var application_version := str(ProjectSettings.get_setting("application/config/version"))
	var manifest := {"package_format_version": 1, "runtime_api_version": 1, "application_version": application_version, "godot_version": "4.7.2", "id": doc.model.id,
		"name": doc.model.name, "target": target, "character": character_relative, "actions": doc.model.actions,
		"entry_scene": data_relative + "/character.tscn" if target == "Godot" else "", "entry_executable": "RigPopPet.exe" if target == "桌宠" else "",
		"commands": ["move_left", "move_right", "move_up", "move_down"],
		"coordinates": {"unit": "pixel", "origin": "feet", "positive_y": "down"},
		"limitations": ["No combat ability handlers", "No PSD parser", "No Live2D model import"],
		"required_modules": ["rigpop.shared.v1"], "runtime_sources": Array(runtime_sources)}
	if target == "桌宠": manifest.characters = roster
	if target == "Godot": manifest.actor_role = GameSetup.role(doc.model)
	error = write(staging.path_join("manifest.json"), JSON.stringify(manifest, "\t"))
	if not error.is_empty(): return {"error": error, "path": staging}
	var readme := "# " + str(doc.model.name) + "\n\nRigPop %s / runtime API 1 / Godot 4.7.2\n\n" % application_version
	if target == "Godot":
		readme += "打开 project.godot 运行试演。manifest.json 的 entry_scene 是可实例化入口。\n\n合入现有项目时复制 addons/rigpop_runtime/ 与 characters/ 至目标根目录，保持相对结构。共用运行目录只安装一次；重复导入前检查 manifest 中的 API 版本。\n\n游戏身份见 actor_role。只有 player 接受本地玩家输入。NPC 和场景物件可由游戏脚本调用 execute(action_id) 播放动作和已配置的轨迹。可用动作见 manifest.json。\n"
	elif target == "桌宠":
		readme += "双击 RigPopPet.exe，需保留同目录 RigPopPet.pck、rigpop_windows.dll、platform/ 与 character/。桌宠不占 Windows 主任务栏按钮。\n\n- 桌宠模式：按住 WASD 约 0.2 秒移动角色，短按可以正常打字。前台应用照常接收按键。左键拖动，右键点按开菜单，按住右键向上放大、向下缩小，可在 1～8 倍之间连续调节。\n- 聚焦模式：桌宠获得键盘焦点，WASD 立即移动角色，按 Esc 返回桌宠模式。点回桌宠可重新获得焦点。\n- 固定模式：锁住角色位置和倍率，鼠标可穿过角色。点击屏幕左下角的紫色 R 猫头打开菜单，切换模式、隐藏或恢复桌宠。\n"
		readme += "\n一次性动作完整播放后恢复当前状态，期间的桌宠按键不会排队。持续状态在按下配置的切换键时切换。状态姿势、移动限制和专属动作可在 RigPop 编辑器的「桌宠试演 → 状态与动作」中设置。\n"
		readme += "\n右键桌宠或托盘图标可打开「详细设置」。修改按角色即时生效，并保存在本机。\n"
		if roster.size() > 1: readme += "组合中的角色可从右键菜单的「切换角色」选择。请保留 characters/ 目录。\n"
	else:
		readme += "在 RigPop 中打开 character/character.rigpop.json。PNG 与 JSON 必须一同搬移。\n"
	var art_sources := []
	for member in members: art_sources.append(member.model.get("modules", {}).get("rigpop.art", {}).get("source", ""))
	if "Kenney Toon Characters / Female adventurer" in art_sources:
		readme += "\n角色美术：Kenney Toon Characters / Female adventurer（CC0-1.0），https://kenney.nl/assets/toon-characters 。来源和授权见 licenses/Kenney-CC0.txt。\n"
		error = write(staging.path_join("licenses/Kenney-CC0.txt"), FileAccess.get_file_as_string("res://licenses/Kenney-CC0.txt"))
		if not error.is_empty(): return {"error": error, "path": staging}
	if "Tyson Tan / Chibi Kiki II" in art_sources:
		readme += "\n角色美术：Tyson Tan / Chibi Kiki II（Krita 吉祥物，CC BY-SA 4.0），https://krita.org/en/about/mascot/ 。本角色为完整立绘的位移、旋转动画，未拆分四肢骨骼。改编图片与角色动画数据继续按 CC BY-SA 4.0 授权，见 licenses/Kiki-Attribution.txt 与 CC-BY-SA-4.0.txt。\n"
		for filename in ["Kiki-Attribution.txt", "CC-BY-SA-4.0.txt"]:
			error = write(staging.path_join("licenses/" + filename), FileAccess.get_file_as_string("res://licenses/" + filename))
			if not error.is_empty(): return {"error": error, "path": staging}
	error = write(staging.path_join("README.md"), readme)
	if not error.is_empty(): return {"error": error, "path": staging}
	var check := Store.new()
	if target in ["桌宠", "Godot"]:
		for filename in ["Godot-MIT.txt", "Godot-COPYRIGHT.txt", "Noto-OFL.txt", "Lucide.txt"]:
			var license_text := FileAccess.get_file_as_string("res://licenses/" + filename)
			if not license_text.is_empty():
				error = write(staging.path_join("licenses/" + filename), license_text)
				if not error.is_empty(): return {"error": error, "path": staging}
	for entry in roster:
		error = check.open_file(staging.path_join(entry.path))
		if not error.is_empty(): return {"error": "导出回读失败：" + error, "path": staging}
	var publish_error := DirAccess.rename_absolute(staging, output)
	# Windows scanners can briefly keep a newly copied executable open.
	for attempt in 10:
		if publish_error == OK: break
		OS.delay_msec(50)
		publish_error = DirAccess.rename_absolute(staging, output)
	if publish_error != OK: return {"error": "发布目录重命名失败（%d），暂存数据仍保留：%s" % [publish_error, staging], "path": staging}
	return {"error": "", "path": output}
