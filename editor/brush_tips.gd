extends RefCounted

const NAMES := {"pixel": "像素笔 · 方形", "pixel_circle": "像素笔 · 圆形", "round": "圆笔", "pencil": "铅笔", "blade": "柳叶刀", "ink": "毛笔", "soft": "柔边笔"}

static func mask(kind: String, point: Vector2, size: float, angle: float) -> float:
	if kind == "pixel": return 1.0
	if kind == "pixel_circle": return 1.0 if point.length_squared() <= size * size * 0.25 else 0.0
	var p := point.rotated(-angle) if kind == "blade" or kind == "ink" else point
	if kind == "blade": p.y *= 2.5
	if kind == "ink": p.y *= 1.55
	var radius := size * 0.5
	var distance := p.length()
	if kind == "soft":
		var falloff := clampf(1.0 - distance / radius, 0.0, 1.0)
		return falloff * falloff * 0.6
	var coverage := clampf(radius + 0.45 - distance, 0.0, 1.0)
	if kind == "pencil":
		var grain := 0.62 + 0.38 * absf(sin(point.dot(Vector2(12.9898, 78.233))))
		return coverage * grain * 0.66
	return coverage * 0.83 if kind == "ink" else coverage
