shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
varying float seed;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	seed = dot(at,vec3(5.2,1.9,3.8));
	mat4 facing = mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * facing;
	VERTEX *= length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	float h = 1.0-UV.y;
	float t = TIME*9.0+seed;
	float x = (UV.x-0.5)*2.0;
	x += h*(sin(t-h*5.0)*0.22+sin(t*1.7+h*11.0)*0.10);
	float flicker = 0.06*sin(12.0*x+t)+0.03*cos(22.0*x-1.6*t);
	float width = (0.78+flicker)*(1.0-smoothstep(0.16,1.0,h));
	float edge = 1.0-smoothstep(width*0.28,width+0.12,abs(x));
	float heat = edge*(1.0-h);
	ALBEDO = mix(vec3(1.0,0.12,0.015),vec3(1.0,0.91,0.36),heat*heat)*COLOR.rgb;
	ALPHA = COLOR.a * edge * smoothstep(0.0,0.18,h)*(1.0-smoothstep(0.58,1.0,h+flicker));
}
