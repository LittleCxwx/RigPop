extends RefCounted

const SIZES := [16, 24, 32, 48, 64, 128, 256]
const WINDOWS_EXTENSION := "res://platform/windows/rigpop_windows.gdextension"
const STAGED_EXE := "RigPopPet.exe.tmp"
static var extension: Resource

static func apply(image: Image, directory: String) -> String:
	if image == null or image.is_empty() or not image.get_used_rect().has_area():
		return "请先绘制图标，或选择默认图标。"
	if OS.get_name() != "Windows": return "EXE 图标写入需要 Windows。"
	if not ClassDB.class_exists("RigPopWindows") and ResourceLoader.exists(WINDOWS_EXTENSION):
		extension = load(WINDOWS_EXTENSION)
	if not ClassDB.class_has_method("RigPopWindows", "set_executable_icon"):
		return "Windows 图标组件缺失，请重新构建 RigPop。"
	var icon_path := directory.path_join("pet-icon.ico")
	var file := FileAccess.open(icon_path, FileAccess.WRITE)
	if file == null: return "无法创建桌宠图标。"
	file.store_16(0)
	file.store_16(1)
	file.store_16(SIZES.size())
	var offset := 6 + 16 * SIZES.size()
	var images: Array[PackedByteArray] = []
	for side in SIZES:
		var scaled: Image = image.duplicate()
		scaled.convert(Image.FORMAT_RGBA8)
		scaled.resize(side, side, Image.INTERPOLATE_NEAREST)
		var png := scaled.save_png_to_buffer()
		images.append(png)
		file.store_8(side % 256)
		file.store_8(side % 256)
		file.store_16(0)
		file.store_16(1)
		file.store_16(32)
		file.store_32(png.size())
		file.store_32(offset)
		offset += png.size()
	for png in images: file.store_buffer(png)
	var file_error := file.get_error()
	file.close()
	if file_error != OK: return "写入 ICO 文件失败。"
	var exe := ProjectSettings.globalize_path(directory.path_join(STAGED_EXE))
	var result := 0
	for attempt in 7:
		result = int(ClassDB.class_call_static("RigPopWindows", "set_executable_icon", exe, ProjectSettings.globalize_path(icon_path)))
		if result == 1:
			if image.save_png(directory.path_join("pet-icon.png")) != OK: return "无法保存桌宠托盘图标。"
			for retry in 5:
				if DirAccess.rename_absolute(exe, directory.path_join("RigPopPet.exe")) == OK: return ""
				OS.delay_msec(60)
			return "图标已写入，但无法完成桌宠 EXE 文件。"
		if result not in [-5, -32, -33, -110]: break
		OS.delay_msec(60 * (attempt + 1))
	return "无法将自定义图标写入 RigPopPet.exe。Windows 错误码 %d。" % absi(result)
