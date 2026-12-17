shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add;

uniform float progress : hint_range(0.0,1.0);
uniform float radius = 8.6;
varying float visibility;

void vertex() {
	float travel = 1.0-pow(1.0-progress, 2.4);
	visibility = 1.0-smoothstep(COLOR.r-0.05, COLOR.r+0.02, travel);
	VERTEX *= radius * max(0.015, min(COLOR.r, travel));
}

void fragment() {
	float rim = pow(1.0-abs(dot(normalize(NORMAL),normalize(VIEW))),3.5);
	ALBEDO = mix(vec3(1.0,0.50,0.19),vec3(0.82,0.81,0.72),smoothstep(0.0,0.45,progress));
	ALPHA = (0.055+rim*0.52)*visibility*(1.0-progress);
}
