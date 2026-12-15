shader_type canvas_item;
render_mode unshaded;

uniform float camera_scale = 1.0;
uniform float half_width = 1.5;

void vertex() {
	VERTEX += CUSTOM0.xy * CUSTOM0.z * (half_width / max(camera_scale, 0.000001));
}
