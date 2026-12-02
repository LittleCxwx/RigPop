extends RefCounted

const Character = preload("res://core/character.gd")
const DesktopStates = preload("res://core/desktop_states.gd")
const WAIT_SECONDS := 3.0
# Windows supplies activity flags without a key code or text.
const HELD := 1
const STRUCK := 2
const RELEASED := 4

var clips := {}
var clip: Dictionary = {}
var clock := 0.0
var quiet := WAIT_SECONDS
var striking := false
var pending := false
var next_left := true

func configure(model: Dictionary) -> void:
	var settings = model.get("modules", {}).get(DesktopStates.TYPING_MODULE)
	if not settings is Dictionary or not settings.get("enabled", true): return
	for id in ["idle", "think", "type_left", "type_right"]:
		var action := Character.find_action(model, id)
		if action.is_empty():
			clips.clear()
			return
		clips[id] = action
	clip = clips.think

func advance(delta: float, activity: int) -> void:
	if clips.is_empty(): return
	quiet = 0.0 if activity & (HELD | STRUCK | RELEASED) else quiet + delta
	clock += delta
	if activity & STRUCK: pending = true
	if striking and clock >= float(clip.frames) / float(clip.fps): striking = false
	if quiet >= WAIT_SECONDS:
		striking = false
		pending = false
		select(clips.think)
	elif not striking:
		if pending:
			pending = false
			striking = true
			select(clips.type_left if next_left else clips.type_right)
			next_left = not next_left
		else:
			select(clips.idle)

func select(next: Dictionary) -> void:
	if clip.id == next.id: return
	clip = next
	clock = 0.0
