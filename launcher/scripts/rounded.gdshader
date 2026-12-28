// A picture with rounded corners (the icons of the games).
shader_type canvas_item;

uniform float radius = 0.22;   // of the width

void fragment() {
	vec2 d = abs(UV - 0.5) - (0.5 - radius);
	float distance = length(max(d, vec2(0.0))) - radius;
	float edge = fwidth(distance);
	COLOR = texture(TEXTURE, UV) * COLOR;
	COLOR.a *= 1.0 - smoothstep(-edge, edge, distance);
}
