shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_nearest;
uniform int mode = 0;
uniform int adjustment = 0;
uniform float opacity = 1.0;

float luminance(vec3 c) {
	return dot(c, vec3(0.30, 0.59, 0.11));
}

float saturation(vec3 c) {
	return max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
}

vec3 set_luminance(vec3 c, float l) {
	c += vec3(l - luminance(c));
	float low = min(min(c.r, c.g), c.b);
	float high = max(max(c.r, c.g), c.b);
	if (low < 0.0) {
		c = l + (c - l) * l / max(l - low, 0.00001);
	}
	if (high > 1.0) {
		c = l + (c - l) * (1.0 - l) / max(high - l, 0.00001);
	}
	return c;
}

vec3 set_saturation(vec3 c, float s) {
	return (c - min(min(c.r, c.g), c.b)) * s / max(saturation(c), 0.00001);
}

vec3 burn(vec3 b, vec3 s) {
	return mix(1.0 - min(vec3(1.0), (1.0 - b) / max(s, vec3(0.00001))), vec3(1.0), step(vec3(1.0), b));
}

vec3 dodge(vec3 b, vec3 s) {
	return mix(min(vec3(1.0), b / max(1.0 - s, vec3(0.00001))), vec3(0.0), 1.0 - step(vec3(0.00001), b));
}

vec3 hard_light(vec3 b, vec3 s) {
	return mix(2.0 * b * s, 1.0 - 2.0 * (1.0 - b) * (1.0 - s), step(vec3(0.5), s));
}

vec3 soft_light(vec3 b, vec3 s) {
	vec3 d = mix(((16.0 * b - 12.0) * b + 4.0) * b, sqrt(b), step(vec3(0.25), b));
	return mix(b - (1.0 - 2.0 * s) * b * (1.0 - b), b + (2.0 * s - 1.0) * (d - b), step(vec3(0.5), s));
}

vec3 blend_colors(vec3 b, vec3 s) {
	if (mode == 1) { return min(b, s); }
	if (mode == 2) { return b * s; }
	if (mode == 3) { return burn(b, s); }
	if (mode == 4) { return clamp(b + s - 1.0, 0.0, 1.0); }
	if (mode == 5) { return max(b, s); }
	if (mode == 6) { return 1.0 - (1.0 - b) * (1.0 - s); }
	if (mode == 7) { return dodge(b, s); }
	if (mode == 8) { return min(b + s, vec3(1.0)); }
	if (mode == 9) { return hard_light(s, b); }
	if (mode == 10) { return soft_light(b, s); }
	if (mode == 11) { return hard_light(b, s); }
	if (mode == 12) { return mix(burn(b, 2.0 * s), dodge(b, 2.0 * s - 1.0), step(vec3(0.5), s)); }
	if (mode == 13) { return clamp(b + 2.0 * s - 1.0, 0.0, 1.0); }
	if (mode == 14) { return mix(min(b, 2.0 * s), max(b, 2.0 * s - 1.0), step(vec3(0.5), s)); }
	if (mode == 15) { return step(vec3(1.0), b + s); }
	if (mode == 16) { return abs(b - s); }
	if (mode == 17) { return b + s - 2.0 * b * s; }
	if (mode == 18) { return max(b - s, vec3(0.0)); }
	if (mode == 19) { return min(b / max(s, vec3(0.00001)), vec3(1.0)); }
	if (mode == 20) { return set_luminance(set_saturation(s, saturation(b)), luminance(b)); }
	if (mode == 21) { return set_luminance(set_saturation(b, saturation(s)), luminance(b)); }
	if (mode == 22) { return set_luminance(s, luminance(b)); }
	if (mode == 23) { return set_luminance(b, luminance(s)); }
	if (mode == 24) { return dot(b, vec3(1.0)) <= dot(s, vec3(1.0)) ? b : s; }
	if (mode == 25) { return dot(b, vec3(1.0)) >= dot(s, vec3(1.0)) ? b : s; }
	return s;
}

uniform bool has_mask = false;
uniform sampler2D layer_mask : filter_nearest, repeat_disable;

void fragment() {
	vec4 source = texture(TEXTURE, UV);
	float alpha = source.a * opacity;
	if (has_mask) { alpha *= texture(layer_mask, UV).r; }
	if (alpha <= 0.0) { discard; }
	vec3 s = source.rgb;
	if (adjustment == 1) { s = vec3(luminance(s)); }
	if (adjustment == 2) {
		s = clamp(vec3(dot(s, vec3(0.393, 0.769, 0.189)),
			dot(s, vec3(0.349, 0.686, 0.168)), dot(s, vec3(0.272, 0.534, 0.131))), 0.0, 1.0);
	}
	if (adjustment == 3) { s = 1.0 - s; }
	vec4 back = texture(backdrop, SCREEN_UV);
	vec3 b = clamp(back.rgb / max(back.a, 0.00001), 0.0, 1.0);
	vec3 mixed = mix(s, clamp(blend_colors(b, s), 0.0, 1.0), back.a);
	COLOR = vec4(mixed * alpha + back.rgb * (1.0 - alpha), alpha + back.a * (1.0 - alpha));
}
