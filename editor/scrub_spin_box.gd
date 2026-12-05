extends SpinBox

const DRAG_THRESHOLD := 5.0
const PIXELS_PER_STEP := 3.0
const HINT := "按住数字上下拖动。单击数字可输入，按住 Shift 可加快。"

var live_scrub := true
var pressed := false
var scrubbing := false
var start_mouse := Vector2.ZERO
var start_value := 0.0
var drag_steps := 0.0

func _ready() -> void:
	enable_scrub()

func enable_scrub() -> void:
	var line := get_line_edit()
	if line.gui_input.is_connected(begin_drag): return
	line.gui_input.connect(begin_drag)
	line.tooltip_text = HINT
	set_process_input(false)

func begin_drag(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if not event.pressed or event.double_click or not get_line_edit().editable:
		return
	pressed = true
	start_mouse = event.global_position
	set_process_input(true)

func _input(event: InputEvent) -> void:
	if not pressed: return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		finish_drag()
		return
	if not event is InputEventMouseMotion: return
	if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		finish_drag()
		return
	var offset: Vector2 = event.global_position - start_mouse
	if not scrubbing:
		if absf(offset.y) < DRAG_THRESHOLD or absf(offset.y) <= absf(offset.x):
			if absf(offset.x) >= DRAG_THRESHOLD and absf(offset.x) > absf(offset.y): finish_drag()
			return
		start_value = value
		drag_steps = -offset.y * (4.0 if event.shift_pressed else 1.0) / PIXELS_PER_STEP
		scrubbing = true
		get_line_edit().deselect()
		get_line_edit().mouse_default_cursor_shape = CURSOR_VSIZE
	else:
		drag_steps -= event.relative.y * (4.0 if event.shift_pressed else 1.0) / PIXELS_PER_STEP
	var increment := step if step > 0.0 else 0.01
	drag_steps = clampf(drag_steps, (min_value - start_value) / increment, (max_value - start_value) / increment)
	var next := start_value + roundf(drag_steps) * increment
	if live_scrub: value = next
	else: set_value_no_signal(next)
	get_viewport().set_input_as_handled()

func finish_drag() -> void:
	pressed = false
	set_process_input(false)
	if not scrubbing: return
	scrubbing = false
	get_line_edit().mouse_default_cursor_shape = CURSOR_IBEAM
	if not live_scrub and not is_equal_approx(start_value, value):
		value_changed.emit(value)
	get_line_edit().release_focus()

func _notification(what: int) -> void:
	if (what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()) and pressed:
		finish_drag()
