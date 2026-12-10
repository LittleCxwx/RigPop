extends CharacterBody2D

const View = preload("res://runtime/shared/character_view.gd")
const Character = preload("res://core/character.gd")
const Router = preload("res://core/input_router.gd")
const ActionPlayer = preload("res://core/action_player.gd")
const GameSetup = preload("res://core/game_setup.gd")

var model: Dictionary = {}
var textures: Dictionary = {}
@export var enabled := true
var router := Router.new()
var view: Node2D
var elapsed := 0.0
var overlay_clock := 0.0
var overlay_id := ""
var forced_id := ""
var forced_clock := 0.0
var actions := ActionPlayer.new()
@export_file("*.json") var character_file := ""

func _ready() -> void:
	view = View.new()
	view.scale = Vector2(2, 2)
	add_child(view)
	if model.is_empty() and not character_file.is_empty():
		load_character(character_file)

func load_character(path: String) -> String:
	var Store = load("res://services/project_store.gd")
	var doc = Store.new()
	var error: String = doc.open_file(path)
	if error.is_empty(): configure(doc.model, doc.textures)
	return error

func configure(data: Dictionary, art: Dictionary) -> void:
	model = data.duplicate(true)
	textures = art
	router.bindings = GameSetup.bindings(model)
	actions.configure(model)
	overlay_id = ""
	forced_id = ""
	clear_input()
	if view != null:
		view.secondary.reset()
		view.model = model
		view.textures = textures
		view.scale = Vector2.ONE * float(model.get("game", {}).get("visual_scale", 2.0))
		view.position = Vector2.ZERO
		view.force_nearest = model.game.get("sampling") == "nearest"
		view.force_linear = model.game.get("sampling") == "linear"
	configure_collision()

func configure_collision() -> void:
	var game: Dictionary = model.get("game", {})
	var settings := GameSetup.collision_settings(game)
	var offset := GameSetup.collision_vector(settings.offset)
	var has_polygon: bool = settings.shape == "polygon"
	var is_prop := GameSetup.role(model) == "prop"
	var collision := get_node_or_null("Collision") as CollisionShape2D
	if collision != null:
		collision.position = offset
		if settings.shape == "rectangle":
			var rectangle := RectangleShape2D.new()
			rectangle.size = GameSetup.collision_vector(settings.size)
			collision.shape = rectangle
		elif not has_polygon:
			var circle := CircleShape2D.new()
			circle.radius = float(game.get("collision_radius", 9))
			collision.shape = circle
		collision.set_deferred("disabled", has_polygon or is_prop)
	var polygon := get_node_or_null("CollisionPolygon") as CollisionPolygon2D
	if has_polygon and polygon == null:
		polygon = CollisionPolygon2D.new()
		polygon.name = "CollisionPolygon"
		add_child(polygon)
	if polygon != null:
		polygon.set_deferred("disabled", not has_polygon or is_prop)
		if has_polygon:
			polygon.position = offset
			polygon.polygon = GameSetup.polygon_points(settings.points)

func collision_outline() -> PackedVector2Array:
	if GameSetup.role(model) == "prop": return PackedVector2Array()
	var settings := GameSetup.collision_settings(model.get("game", {}))
	if settings.shape == "polygon":
		var polygon := get_node("CollisionPolygon") as CollisionPolygon2D
		var points := polygon.polygon
		for i in points.size(): points[i] = polygon.transform * points[i]
		return points
	var collision := get_node_or_null("Collision") as CollisionShape2D
	if collision == null: return PackedVector2Array()
	var points := PackedVector2Array()
	if collision.shape is RectangleShape2D:
		var half: Vector2 = collision.shape.size * 0.5
		points = PackedVector2Array([-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)])
	elif collision.shape is CircleShape2D:
		for i in 64: points.append(Vector2.from_angle(TAU * i / 64.0) * collision.shape.radius)
	for i in points.size(): points[i] = collision.transform * points[i]
	return points

func accepts_player_input() -> bool:
	return enabled and GameSetup.role(model) == "player"

func clear_input() -> void:
	router.clear()
	velocity = Vector2.ZERO

func _input(event: InputEvent) -> void:
	if not accepts_player_input(): return
	if event is InputEventKey and (event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
		clear_input()
		return
	var key := Router.key_from_event(event)
	if not key.is_empty():
		for command in router.feed(key, event.pressed, elapsed): execute(command)

func execute(command: String) -> bool:
	if not actions.play(command): return false
	var entry := actions.active.back() as Dictionary
	var motion: Dictionary = entry.clip.get("game_motion", {})
	var facing := Vector2.LEFT if view != null and view.mirrored else Vector2.RIGHT
	var direction: Vector2 = router.movement()
	entry.heading = direction if motion.get("heading", "world") == "input" and direction != Vector2.ZERO else facing
	sync_actions()
	return true

func sync_actions() -> void:
	var primary := actions.primary()
	forced_id = str(primary.get("clip", {}).get("id", ""))
	forced_clock = float(primary.get("clock", 0))
	if view == null: return
	view.layers = actions.layers()
	overlay_id = str(view.layers.back().clip.id) if not view.layers.is_empty() else ""
	view.overlay_id = ""

func _physics_process(delta: float) -> void:
	if view == null or model.is_empty(): return
	elapsed += delta
	var can_control := accepts_player_input()
	if not can_control: clear_input()
	for command in router.advance(elapsed): execute(command)
	var path_velocity := Vector2.ZERO
	view.position.y = 0.0
	for index in range(actions.active.size() - 1, -1, -1):
		var active := actions.active[index]
		var motion: Dictionary = active.clip.get("game_motion", {})
		if not motion.get("enabled", false): continue
		var heading: Vector2 = active.get("heading", Vector2.RIGHT)
		var previous := GameSetup.motion_offset(motion, GameSetup.motion_progress(active.clip, active.clock), heading)
		var next := GameSetup.motion_offset(motion, GameSetup.motion_progress(active.clip, active.clock + delta * float(active.speed)), heading)
		path_velocity = Vector2(next.x - previous.x, next.y - previous.y) / maxf(delta, 0.000001)
		view.position.y = -next.z
		break
	actions.advance(delta)
	var direction: Vector2 = router.movement() if can_control and not actions.blocks_movement() else Vector2.ZERO
	velocity = direction * float(model.get("game", {}).get("speed", 115)) + path_velocity
	move_and_slide()
	if direction.x != 0: view.mirrored = direction.x < 0
	var base := str(model.game.get("autoplay", ""))
	if Character.find_action(model, base).is_empty(): base = "idle"
	view.action_id = "walk" if direction != Vector2.ZERO and not Character.find_action(model, "walk").is_empty() else base
	var clock := elapsed
	sync_actions()
	if not forced_id.is_empty():
		view.action_id = forced_id
		clock = forced_clock
	var clip := Character.find_action(model, view.action_id)
	if clip.is_empty() and not model.actions.is_empty():
		clip = model.actions[0]
		view.action_id = clip.id
	view.frame = View.sample_frame(clip, clock, forced_id.is_empty())
	view.refresh_motion(delta, global_position / maxf(0.01, view.scale.x))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: clear_input()
