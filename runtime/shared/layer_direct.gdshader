shader_type canvas_item;
render_mode unshaded;

uniform bool has_mask = false;
uniform sampler2D layer_mask : filter_nearest, repeat_disable;
uniform float opacity = 1.0;
uniform int adjustment = 0;

void fragment() {
	vec4 color = COLOR;
	if (adjustment == 1) { color.rgb = vec3(dot(color.rgb, vec3(0.30, 0.59, 0.11))); }
	if (adjustment == 2) {
		vec3 s = color.rgb;
		color.rgb = clamp(vec3(dot(s, vec3(0.393, 0.769, 0.189)),
			dot(s, vec3(0.349, 0.686, 0.168)), dot(s, vec3(0.272, 0.534, 0.131))), 0.0, 1.0);
	}
	if (adjustment == 3) { color.rgb = 1.0 - color.rgb; }
	color.a *= opacity;
	if (has_mask) { color.a *= texture(layer_mask, UV).r; }
	COLOR = color;
}
