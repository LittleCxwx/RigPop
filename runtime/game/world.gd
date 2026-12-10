extends Node2D

var enabled := false
var map_kind := 0
var zoom_factor := 1.0
var framed_area := Rect2(0, 0, 640, 400)
var collision_overlay: Node2D
@onready var player: CharacterBody2D = $Character

func configure(model: Dictionary, textures: Dictionary) -> void:
	player.configure(model, textures)
	fit_artwork()
	if collision_overlay != null: collision_overlay.queue_redraw()

func collision_visible() -> bool:
	return collision_overlay != null and collision_overlay.visible

func show_collision(value: bool) -> void:
	if collision_overlay == null:
		if not value: return
		collision_overlay = Node2D.new()
		collision_overlay.z_index = 32
		player.add_child(collision_overlay)
		collision_overlay.draw.connect(draw_collision)
	collision_overlay.visible = value
	if value: collision_overlay.queue_redraw()

func draw_collision() -> void:
	var points: PackedVector2Array = player.collision_outline()
	if points.size() < 3: return
	collision_overlay.draw_colored_polygon(points, Color(0.2, 0.93, 0.79, 0.22))
	points.append(points[0])
	var line := 1.0 / maxf(0.001, $Camera.zoom.x)
	collision_overlay.draw_polyline(points, Color("173633"), line * 3.0, true)
	collision_overlay.draw_polyline(points, Color("94ffe6"), line * 1.4, true)
	collision_overlay.draw_line(Vector2(-3, 0) * line, Vector2(3, 0) * line, Color("94ffe6"), line)
	collision_overlay.draw_line(Vector2(0, -3) * line, Vector2(0, 3) * line, Color("94ffe6"), line)

func fit_artwork() -> void:
	if player.view == null: return
	var view: Node2D = player.view
	var bounds: Rect2 = view.pixel_bounds(view.pose_transforms())
	var reference := Rect2(0, 0, 640, 400)
	framed_area = reference
	if bounds.size.x * view.scale.x > 480.0 or bounds.size.y * view.scale.y > 300.0:
		var art := Rect2($Spawn.position + bounds.position * view.scale, bounds.size * view.scale)
		framed_area = reference.merge(art.grow(maxf(20.0, art.size.length() * 0.08)))

func set_map(kind: int) -> void:
	map_kind = clampi(kind, 0, 2)
	var obstacles := map_kind == 0
	for rock in [$StoneA, $StoneB]:
		rock.get_node("Collision").set_deferred("disabled", not obstacles)
	reset_world()
	queue_redraw()

func clear_input() -> void:
	player.clear_input()

func reset_world() -> void:
	player.position = $Spawn.position
	player.actions.active.clear()
	player.sync_actions()
	player.view.position.y = 0.0
	clear_input()

func _process(_delta: float) -> void:
	player.enabled = enabled
	var viewport_size := get_viewport_rect().size
	$Camera.position = framed_area.get_center()
	var zoom := Vector2.ONE * maxf(0.001, minf(viewport_size.x / framed_area.size.x, viewport_size.y / framed_area.size.y) * zoom_factor)
	if $Camera.zoom != zoom:
		$Camera.zoom = zoom
		if collision_visible(): collision_overlay.queue_redraw()

func _draw() -> void:
	if map_kind != 0:
		draw_test_stage()
		return
	draw_rect(Rect2(-2000, -2000, 4000, 4000), Color("303c39"))
	draw_rect(Rect2(16, 16, 608, 368), Color("778b6c"))
	for y in range(24, 380, 16):
		for x in range(24, 620, 16):
			if (x * 13 + y * 7) % 5 == 0:
				draw_rect(Rect2(x, y, 2, 3), Color("8c9d7b"))
	draw_rect(Rect2(270, 16, 92, 368), Color("a8b6a2"))
	draw_rect(Rect2(16, 204, 608, 52), Color("a8b6a2"))
	for p in [Vector2(128, 112), Vector2(500, 300)]:
		draw_rect(Rect2(p + Vector2(2, 5), Vector2(76, 40)), Color("52684f"))
		draw_rect(Rect2(p, Vector2(76, 40)), Color("a9b7aa"))
		draw_rect(Rect2(p, Vector2(76, 5)), Color("d2dbca"))
		draw_rect(Rect2(p + Vector2(0, 30), Vector2(76, 10)), Color("7e9386"))
	for p in [Vector2(62, 60), Vector2(550, 100), Vector2(70, 330), Vector2(450, 60)]:
		draw_rect(Rect2(p, Vector2(30, 18)), Color("476453"))
		draw_rect(Rect2(p + Vector2(4, -5), Vector2(22, 20)), Color("587a58"))
		draw_rect(Rect2(p + Vector2(10, -8), Vector2(12, 8)), Color("91aa77"))
	draw_circle(Vector2(320, 230), 18, Color("bfd1b0"), false, 1)
	draw_line(Vector2(310, 230), Vector2(330, 230), Color("e0e6cf"))
	draw_line(Vector2(320, 220), Vector2(320, 240), Color("e0e6cf"))

func draw_test_stage() -> void:
	var extent := Rect2(-5000, -5000, 10000, 10000)
	draw_rect(extent, Color("252932") if map_kind == 1 else Color("292129"))
	if map_kind == 1:
		draw_rect(Rect2(16, 16, 608, 368), Color("484c58"))
		for x in range(16, 625, 32): draw_line(Vector2(x, 16), Vector2(x, 384), Color("575c68"))
		for y in range(16, 385, 32): draw_line(Vector2(16, y), Vector2(624, y), Color("575c68"))
	else:
		draw_rect(Rect2(-5000, 231, 10000, 5000), Color("423640"))
		draw_line(Vector2(-5000, 230), Vector2(5000, 230), Color("ba947f"), 2)
		for x in range(32, 625, 32):
			draw_line(Vector2(x, 230), Vector2(x, 241 if x % 128 == 0 else 235), Color("ba947f"))
