extends RefCounted

## Small in-process Win32 adapter. Avoids cross-process synchronous window messages.
const EXTENSION := "res://platform/windows/rigpop_windows.gdextension"
static var extension: Resource

static func available() -> bool:
	if OS.get_name() != "Windows" or DisplayServer.get_name() == "headless": return false
	if ClassDB.class_exists("RigPopWindows"): return true
	if extension == null and ResourceLoader.exists(EXTENSION):
		extension = load(EXTENSION)
	return ClassDB.class_exists("RigPopWindows")

static func _operate(handle: int, command: int, value: int = 0) -> int:
	if not available(): return 0
	return int(ClassDB.class_call_static("RigPopWindows", "operate", handle, command, value))

static func hide_from_taskbar(handle: int, transparent: bool = false) -> bool:
	return _operate(handle, 0, int(transparent)) == 1

static func set_visible(handle: int, visible: bool) -> bool:
	return _operate(handle, 1, int(visible)) == 1

static func is_visible(handle: int) -> bool:
	return _operate(handle, 3) == 1

static func is_tool_window(handle: int) -> bool:
	var style := _operate(handle, 2)
	return (style & 0x80) != 0 and (style & 0x40000) == 0

static func is_layered_window(handle: int) -> bool:
	return (_operate(handle, 2) & 0x80000) != 0

static func is_click_through(handle: int) -> bool:
	return (_operate(handle, 2) & 0x20) != 0

static func other_foreground(handle: int) -> int:
	return _operate(handle, 4)

static func activate(handle: int) -> bool:
	return _operate(handle, 5) == 1

static func restore_foreground(handle: int, previous: int) -> void:
	if previous != 0: _operate(handle, 6, previous)

static func key_down(handle: int, virtual_key: int) -> bool:
	return _operate(handle, 7, virtual_key) == 1

static func printable_virtual_key(handle: int, key: int) -> int:
	return _operate(handle, 8, key)

static func watch_menu(handle: int, menu_handle: int) -> bool:
	return _operate(handle, 9, menu_handle) == 1

static func clicked_outside_menu(handle: int) -> bool:
	return _operate(handle, 10) == 1

static func watch_keys(handle: int, enabled: bool, typing: bool = false, focused: bool = false) -> bool:
	return _operate(handle, 11, int(enabled) | (2 if typing else 0) | (4 if typing and focused else 0)) == 1

static func typing_activity(handle: int) -> int:
	return _operate(handle, 19)

static func watch_desk_key(handle: int, key: int, index: int) -> void:
	if key > 0 and index >= 0 and index < 24: _operate(handle, 20, key | (index << 8))

static func desk_key_pulses(handle: int) -> int:
	return _operate(handle, 21)

static func watch_key(handle: int, key: int) -> void:
	_operate(handle, 12, key)

static func next_key_event(handle: int) -> int:
	return _operate(handle, 13)

static func use_layered_window(handle: int, enabled: bool) -> bool:
	if enabled and (not available() or not ClassDB.class_has_method("RigPopWindows", "present_pet")): return false
	return _operate(handle, 14, int(enabled)) == 1

static func set_pet_mode(handle: int, mode: int) -> void:
	_operate(handle, 15, mode)

static func set_topmost(handle: int, enabled: bool) -> void:
	_operate(handle, 16, int(enabled))

static func pet_has_focus(handle: int) -> bool:
	return _operate(handle, 17) == 1

static func take_exit_focus_request(handle: int) -> bool:
	return _operate(handle, 18) == 1

static func present_pet(handle: int, image: Image) -> int:
	return int(ClassDB.class_call_static("RigPopWindows", "present_pet", handle, image.get_width(), image.get_height(), image.get_data()))
