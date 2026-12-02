extends RefCounted

const Windows = preload("res://runtime/desktop/taskbar.gd")
const SPECIAL_KEYS := {
	KEY_ESCAPE: 0x1b, KEY_TAB: 0x09, KEY_BACKSPACE: 0x08, KEY_ENTER: 0x0d,
	KEY_INSERT: 0x2d, KEY_DELETE: 0x2e, KEY_HOME: 0x24, KEY_END: 0x23,
	KEY_LEFT: 0x25, KEY_UP: 0x26, KEY_RIGHT: 0x27, KEY_DOWN: 0x28,
	KEY_PAGEUP: 0x21, KEY_PAGEDOWN: 0x22, KEY_PAUSE: 0x13,
	KEY_PRINT: 0x2c, KEY_CAPSLOCK: 0x14, KEY_NUMLOCK: 0x90, KEY_SCROLLLOCK: 0x91,
	KEY_SHIFT: 0x10, KEY_CTRL: 0x11, KEY_ALT: 0x12, KEY_MENU: 0x5d,
	KEY_KP_MULTIPLY: 0x6a, KEY_KP_ADD: 0x6b, KEY_KP_SUBTRACT: 0x6d,
	KEY_KP_PERIOD: 0x6e, KEY_KP_DIVIDE: 0x6f,
}

var handle := 0
var watched := {}
var pressed := {}
var suspended := true
var native_events := false
var keys_by_code := {}
var typing := false
var focus_only := false
var desk_keys := PackedStringArray()

func configure(window_handle: int, bindings: Array, typing_enabled: bool = false, focused: bool = false,
		layout_keys: PackedStringArray = PackedStringArray()) -> void:
	handle = window_handle
	typing = typing_enabled
	focus_only = focused
	desk_keys = layout_keys
	watched.clear()
	keys_by_code.clear()
	if Windows.available():
		for binding in bindings:
			if watched.has(binding.key): continue
			var key := OS.find_keycode_from_string(binding.key)
			var virtual_key := to_virtual_key(key)
			if virtual_key != 0:
				watched[binding.key] = virtual_key
				if not keys_by_code.has(virtual_key): keys_by_code[virtual_key] = []
				keys_by_code[virtual_key].append(binding.key)
	reset()

func reset() -> void:
	pressed.clear()
	suspended = true
	var enabled := typing or not watched.is_empty()
	native_events = Windows.watch_keys(handle, enabled, typing, focus_only) and enabled
	if native_events:
		for key in keys_by_code: Windows.watch_key(handle, key)
		for i in desk_keys.size(): Windows.watch_desk_key(handle, to_virtual_key(OS.find_keycode_from_string(desk_keys[i])), i)

func stop() -> void:
	Windows.watch_keys(handle, false)
	native_events = false

func typing_activity() -> int:
	return Windows.typing_activity(handle) if native_events and typing else 0

func desk_key_pulses() -> int:
	return Windows.desk_key_pulses(handle) if native_events and not desk_keys.is_empty() else 0

func poll(router: RefCounted, now: float, accept_input: bool = true, since: float = -INF) -> Array[String]:
	var commands: Array[String] = []
	if watched.is_empty(): return commands
	if native_events:
		for _i in 256:
			var event := Windows.next_key_event(handle)
			if event == 0: break
			var when := now - float(event >> 10) * 0.001
			if not accept_input or when < since: continue
			var down := (event & 256) != 0
			if down and (event & 512) != 0: continue
			for name in keys_by_code.get(event & 255, []):
				commands.append_array(router.feed(name, down, when))
		return commands
	var shortcut := (Windows.key_down(handle, 0x11) or Windows.key_down(handle, 0x12)
		or Windows.key_down(handle, 0x5b) or Windows.key_down(handle, 0x5c))
	for name in watched:
		var down := Windows.key_down(handle, watched[name])
		if accept_input and not suspended and down != pressed.get(name, false):
			if down and not shortcut:
				commands.append_array(router.feed(name, true, now))
			elif not down:
				commands.append_array(router.feed(name, false, now))
		pressed[name] = down
	suspended = false
	return commands

func to_virtual_key(key: Key) -> int:
	if key >= KEY_F1 and key <= KEY_F24: return 0x70 + key - KEY_F1
	if key >= KEY_KP_0 and key <= KEY_KP_9: return 0x60 + key - KEY_KP_0
	if key >= KEY_SPACE and key < KEY_SPECIAL:
		return Windows.printable_virtual_key(handle, key)
	return int(SPECIAL_KEYS.get(key, 0))
