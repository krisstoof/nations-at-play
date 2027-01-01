shader_type canvas_item;
render_mode unshaded;

uniform sampler2D earth_mask : filter_linear_mipmap, repeat_enable;
uniform float angle = 0.0;

float star_field(vec2 p) {
	vec2 cell = floor(p);
	float seed = fract(sin(dot(cell, vec2(41.73, 289.13))) * 43758.54);
	vec2 offset = 0.18 + 0.64 * fract(seed * vec2(29.0, 47.0));
	return smoothstep(0.82, 1.0, seed) * (1.0 - smoothstep(0.0, 0.055, length(fract(p) - offset)));
}

void fragment() {
	vec2 resolution = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 p = (UV - vec2(0.81, 0.63)) * resolution / min(resolution.y * 0.58, resolution.x * 0.38);
	p.y = -p.y;
	float r = length(p);
	float edge = r - 1.0;
	float sun = exp(-3.2 * length(p - vec2(-0.67, 0.745)));
	vec3 sky = vec3(0.017, 0.043, 0.085) + vec3(0.023, 0.06, 0.1) * (1.0 - UV.y);
	sky += star_field(UV * resolution / 29.0) * vec3(0.52, 0.66, 0.79);
	sky += vec3(0.04, 0.22, 0.39) * exp(-max(edge, 0.0) * 11.0);
	sky += vec3(1.0, 0.66, 0.32) * sun * (0.33 + 0.5 * exp(-abs(edge) * 48.0));

	vec3 normal = vec3(p, sqrt(max(0.0, 1.0 - r*r)));
	// Tilt the north pole towards the viewer. Longitude rotates around that axis.
	vec2 yz = mat2(vec2(0.819152, -0.573576), vec2(0.573576, 0.819152)) * normal.yz;
	float lon = atan(normal.x, yz.y + 0.000001) + 0.24 + angle;
	float lat = asin(clamp(yz.x, -1.0, 1.0));
	vec2 st = vec2(0.5 + lon / TAU, 0.5 - lat / PI);
	vec3 masks = texture(earth_mask, st).rgb;
	float coast = min(1.0, 1.6 * fwidth(masks.r));
	float daylight = smoothstep(-0.36, 0.86, dot(normal, vec3(-0.65, 0.72, -0.26)));
	vec3 water = mix(vec3(0.016, 0.05, 0.105), vec3(0.065, 0.26, 0.4), daylight);
	vec3 land = mix(vec3(0.067, 0.156, 0.20), vec3(0.32, 0.59, 0.64), daylight);
	vec3 globe = mix(water, land, masks.r) + coast * vec3(0.19, 0.32, 0.34);
	vec2 grid = vec2(lon, lat) * (12.0 / PI);
	vec2 lines = abs(fract(grid + 0.5) - 0.5) / max(fwidth(grid), vec2(0.0001));
	globe += vec3(0.046, 0.083, 0.1) * (1.0 - smoothstep(0.0, 0.9, min(lines.x, lines.y)));
	globe += (1.0 - 0.64 * daylight) * (masks.g * vec3(1.65, 1.16, 0.57) + masks.b * vec3(0.77, 0.36, 0.075));
	globe += pow(1.0 - normal.z, 4.0) * vec3(0.22, 0.56, 0.88);
	globe += vec3(1.0, 0.68, 0.29) * sun * (0.28 + 0.9 * exp(-abs(edge) * 45.0));
	vec3 color = mix(globe, sky, smoothstep(-0.002, 0.002, edge));
	COLOR = vec4(color * (0.58 + 0.42 * smoothstep(0.2, 0.62, UV.x)), 1.0);
}
