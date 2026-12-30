// Zoomed-out terrain for one layer: finds the hex under each pixel and colours it from a
// palette. See LowDetailTerrain (low_detail_terrain.gd), which sets the uniforms.
shader_type canvas_item;

// The layer's cell codes, one texel per hex at offset (col, row). Each
// RGBA8 texel holds a little-endian int32 code (MapCell.encode): R, G = variant, B + A * 256
// = interned terrain index (0 = empty).
uniform sampler2D codes : filter_nearest, repeat_disable;
// One texel per interned terrain index: its colour (alpha 0 = draw nothing).
uniform sampler2D palette : filter_nearest, repeat_disable;
// Map space to fractional axial: frac = to_hex_x * x + to_hex_y * y + to_hex_origin.
uniform vec2 to_hex_x;
uniform vec2 to_hex_y;
uniform vec2 to_hex_origin;
uniform ivec2 grid_size;
// Offset type of the map: even-q if true, else even-r (HexCoordinates.OffsetType).
uniform bool even_q;

varying vec2 map_position;

void vertex() {
	map_position = VERTEX;
}

void fragment() {
	vec2 frac = to_hex_x * map_position.x + to_hex_y * map_position.y + to_hex_origin;
	// Cube rounding, as HexCoordinates.cube_round().
	vec3 cube = vec3(frac.x, frac.y, -frac.x - frac.y);
	vec3 rounded = round(cube);
	vec3 diff = abs(rounded - cube);
	if (diff.x > diff.y && diff.x > diff.z) {
		rounded.x = -rounded.y - rounded.z;
	} else if (diff.y > diff.z) {
		rounded.y = -rounded.x - rounded.z;
	}
	int q = int(rounded.x);
	int r = int(rounded.y);
	// Axial to offset, as HexCoordinates.axial_to_offset(). Negative rows (even-r) or columns
	// (even-q) are off the map; skipping them keeps the division exact.
	int col = q;
	int row = r;
	if (even_q) {
		row = col >= 0 ? r + (col + (col & 1)) / 2 : -1;
	} else {
		col = row >= 0 ? q + (row + (row & 1)) / 2 : -1;
	}
	if (col < 0 || row < 0 || col >= grid_size.x || row >= grid_size.y) {
		COLOR = vec4(0.0);
	} else {
		vec4 code = texelFetch(codes, ivec2(col, row), 0);
		int terrain = int(round(code.b * 255.0)) + int(round(code.a * 255.0)) * 256;
		COLOR = terrain == 0 ? vec4(0.0) : texelFetch(palette, ivec2(terrain, 0), 0);
	}
}
