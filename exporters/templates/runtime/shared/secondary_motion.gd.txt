extends RefCounted

const Character = preload("res://core/character.gd")
const STEP := 1.0 / 120.0
var angles := {}
var rates := {}
var chain_angles := {}
var chain_rates := {}
var previous := Vector2.ZERO
var last_anchors := {}
var filtered_velocities := {}
var remainder := 0.0
var initialized := false
var drag_angle := 0.0
var drag_rate := 0.0

func reset() -> void:
	angles.clear()
	rates.clear()
	chain_angles.clear()
	chain_rates.clear()
	initialized = false
	last_anchors.clear()
	filtered_velocities.clear()
	remainder = 0.0
	drag_angle = 0.0
	drag_rate = 0.0

func advance(model: Dictionary, delta: float, point: Vector2, drag_speed_x: float = 0.0,
		facing: float = 1.0, anchors: Dictionary = {}) -> void:
	if delta <= 0.0: return
	if not initialized:
		previous = point
		initialized = true
	var drive := ((point - previous) / delta).limit_length(240.0)
	previous = point
	drive.x *= facing
	var targets := {}
	for part in model.get("parts", []):
		var spring = part.get("spring", {})
		if not spring is Dictionary or not spring.get("enabled", false) or part.get("physics_pinned", false):
			chain_angles.erase(part.id)
			chain_rates.erase(part.id)
			continue
		var pose: Transform2D = anchors.get(part.id, Transform2D.IDENTITY)
		var last: Vector2 = last_anchors.get(part.id, pose.origin)
		var velocity := (drive + (pose.origin - last) / delta).limit_length(260.0)
		last_anchors[part.id] = pose.origin
		var prior: Vector2 = filtered_velocities.get(part.id, Vector2.ZERO)
		var filtered := prior.lerp(velocity, 1.0 - exp(-20.0 * delta))
		filtered_velocities[part.id] = filtered
		var acceleration := ((filtered - prior) / delta).limit_length(2400.0)
		var axis := Vector2.RIGHT.rotated(deg_to_rad(float(spring.axis_angle))) if spring.has("axis_angle") else Character.vec(part.position).normalized()
		if axis.is_zero_approx(): axis = Vector2.DOWN
		axis = axis.rotated(pose.get_rotation())
		var vertical := -1.0 if axis.x >= -0.001 else 1.0
		var response := Vector2(axis.y, vertical * maxf(0.52, absf(axis.x)))
		targets[part.id] = response.dot(filtered * 0.30 + acceleration * 0.018)
	remainder += minf(delta, 0.10)
	while remainder >= STEP:
		remainder -= STEP
		var lean := clampf(drag_speed_x * facing * 0.09, -12.0, 12.0)
		drag_rate += ((lean - drag_angle) * 100.0 - drag_rate * 12.0) * STEP
		var next_lean := clampf(drag_angle + drag_rate * STEP, -14.0, 14.0)
		if absf(next_lean) == 14.0 and signf(next_lean) == signf(drag_rate): drag_rate = 0.0
		drag_angle = next_lean
		for part in model.get("parts", []):
			var spring = part.get("spring", {})
			if not targets.has(part.id): continue
			var limit := clampf(float(spring.get("limit", 28)), 1, 90)
			var stiffness := clampf(float(spring.get("stiffness", 48)), 8, 180)
			var damping := clampf(float(spring.get("damping", 8)), 1, 40)
			var ratio := clampf(float(spring.get("weight", 1)), 0, 1)
			var angle := float(angles.get(part.id, 0))
			var rate := float(rates.get(part.id, 0))
			var target := clampf(float(targets[part.id]) * ratio, -limit, limit)
			rate += ((target - angle) * stiffness - rate * damping) * STEP
			var next := clampf(angle + rate * STEP, -limit, limit)
			if absf(next) == limit and signf(rate) == signf(next): rate = 0.0
			angles[part.id] = next
			rates[part.id] = rate
			var count := clampi(int(spring.get("segments", 1)), 1, 8) if spring.get("bend", false) else 1
			if count == 1:
				chain_angles.erase(part.id)
				chain_rates.erase(part.id)
				continue
			var spans: PackedFloat32Array = chain_angles.get(part.id, PackedFloat32Array())
			var velocity: PackedFloat32Array = chain_rates.get(part.id, PackedFloat32Array())
			if spans.size() != count:
				spans.resize(count)
				spans.fill(0.0)
				velocity.resize(count)
				velocity.fill(0.0)
			var lag := clampf(float(spring.get("lag", 0.55)), 0.0, 1.0)
			var follow := lerpf(0.82, 0.26, lag)
			var upstream := next
			for i in count:
				var previous_angle := spans[i]
				var response := lerpf(1.0, follow, float(i + 1) / count)
				velocity[i] += ((upstream - previous_angle) * stiffness * response
					- velocity[i] * damping * sqrt(response) * 0.82) * STEP
				spans[i] = clampf(previous_angle + velocity[i] * STEP, -limit, limit)
				if absf(spans[i]) >= limit and signf(velocity[i]) == signf(spans[i]): velocity[i] = 0.0
				upstream = previous_angle
			chain_angles[part.id] = spans
			chain_rates[part.id] = velocity
