shader_type canvas_item;
render_mode unshaded;

uniform sampler2D overview_texture : filter_linear, repeat_disable;
uniform sampler2D detail_texture : filter_linear, repeat_disable;
uniform vec4 overview_rect;
uniform vec4 detail_rect;
uniform bool has_overview = false;
uniform bool has_detail = false;
uniform float strength = 0.18;
uniform vec2 map_canvas_origin;
uniform vec2 canvas_to_map_scale = vec2(1.0);
varying vec2 map_position;

void vertex() {
	vec2 canvas_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	map_position = (canvas_position - map_canvas_origin) * canvas_to_map_scale;
}

vec2 sample_relief(sampler2D raster, vec4 bounds) {
	vec2 uv = (map_position - bounds.xy) / bounds.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return vec2(0.0);
	}
	vec2 sample_value = texture(raster, uv).rg;
	return vec2((sample_value.r * 255.0 - 128.0) / 127.0, sample_value.g);
}

void fragment() {
	float shade = 0.0;
	if (has_overview) {
		shade = sample_relief(overview_texture, overview_rect).x;
	}
	if (has_detail) {
		vec2 detail = sample_relief(detail_texture, detail_rect);
		shade = detail.x + (1.0 - detail.y) * shade;
	}
	COLOR.rgb *= 1.0 + strength * shade;
}
