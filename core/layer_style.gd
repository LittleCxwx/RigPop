extends RefCounted

const BLENDS := {
	"normal": "正常", "darken": "变暗", "multiply": "正片叠底", "burn": "颜色加深",
	"linear_burn": "线性加深", "lighten": "变亮", "screen": "滤色", "dodge": "颜色减淡",
	"add": "线性减淡（添加）", "overlay": "叠加", "soft_light": "柔光", "hard_light": "强光",
	"vivid_light": "亮光", "linear_light": "线性光", "pin_light": "点光", "hard_mix": "实色混合",
	"difference": "差值", "exclusion": "排除", "subtract": "减去", "divide": "划分",
	"hue": "色相", "saturation": "饱和度", "color": "颜色", "luminosity": "明度",
	"darker_color": "深色", "lighter_color": "浅色",
}
const FILTERS := {"none": "无", "grayscale": "黑白", "sepia": "棕褐色", "invert": "反相"}

static func active(style: Dictionary) -> bool:
	return style.get("blend", "normal") != "normal" or style.get("filter", "none") != "none" \
		or float(style.get("opacity", 1.0)) < 1.0 or style.get("shadow", {}).get("enabled", false)

static func number_in(value: Variant, low: float, high: float) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= low and value <= high

static func valid(value: Variant) -> bool:
	if not value is Dictionary or not BLENDS.has(value.get("blend", "normal")) \
			or not FILTERS.has(value.get("filter", "none")) or not number_in(value.get("opacity", 1.0), 0.0, 1.0):
		return false
	var shadow: Variant = value.get("shadow", {})
	if not shadow is Dictionary or not shadow.get("enabled", false) is bool: return false
	var color: Variant = shadow.get("color", "00000080")
	if not color is String or color.length() not in [6, 8] or not color.is_valid_hex_number(false): return false
	return number_in(shadow.get("x", 3.0), -128, 128) and number_in(shadow.get("y", 3.0), -128, 128) \
		and number_in(shadow.get("radius", 0.0), 0.0, 32.0)
