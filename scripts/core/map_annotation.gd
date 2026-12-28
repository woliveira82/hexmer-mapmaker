class_name MapAnnotation
## A label and/or marker anchored to one hex of a layer (at most one per hex per layer).
## Immutable: change an annotation by replacing it, so undo commands can keep references.
## Sizes are relative to the map's hex size, so annotations scale with the map; the
## geometry helpers here are shared by the on-screen renderer and the image export.

enum Marker { NONE, CIRCLE, SQUARE, DIAMOND, TRIANGLE, STAR, CROSS }

## Marker names used in project files and the UI.
const MARKER_NAMES: Dictionary[Marker, String] = {
	Marker.NONE: "none",
	Marker.CIRCLE: "circle",
	Marker.SQUARE: "square",
	Marker.DIAMOND: "diamond",
	Marker.TRIANGLE: "triangle",
	Marker.STAR: "star",
	Marker.CROSS: "cross",
}
const DEFAULT_COLOR: Color = Color(1.0, 1.0, 1.0)
const DEFAULT_SIZE: float = 1.0
const MIN_SIZE: float = 0.25
const MAX_SIZE: float = 4.0
## Longest label, in characters.
const MAX_TEXT_LENGTH: int = 200

## Text height (font size) at size 1.0, as a fraction of the hex size's y.
const TEXT_HEIGHT_FACTOR: float = 0.6
## Marker radius at size 1.0, as a fraction of the hex size.
const MARKER_RADIUS_FACTOR: float = 0.4
## Gap between a marker and the label under it, as a fraction of the text height.
const TEXT_GAP_FACTOR: float = 0.15
## Outline around text and markers, on screen and in exported images.
const OUTLINE_COLOR: Color = Color(0.0, 0.0, 0.0, 0.85)
## Text outline width relative to the font size.
const TEXT_OUTLINE_FACTOR: float = 0.18
## Segments used to approximate the circle marker.
const CIRCLE_SEGMENTS: int = 24
## Inner radius of the star marker relative to its outer radius.
const STAR_INNER_RATIO: float = 0.45
## Half-width of the cross marker's bars relative to its radius.
const CROSS_HALF_WIDTH: float = 0.28

var text: String
var marker: Marker
var color: Color
## Scale of text and marker; 1.0 is the default, clamped to [constant MIN_SIZE]..[constant MAX_SIZE].
var size: float


func _init(
		p_text: String, p_marker: Marker = Marker.NONE, p_color: Color = DEFAULT_COLOR,
		p_size: float = DEFAULT_SIZE) -> void:
	text = p_text.strip_edges().left(MAX_TEXT_LENGTH)
	marker = p_marker
	color = p_color
	size = clampf(p_size, MIN_SIZE, MAX_SIZE)


## Returns true if there is nothing to show (no text and no marker).
func is_empty() -> bool:
	return text.is_empty() and marker == Marker.NONE


## Returns true if [param other] has the same content.
func equals(other: MapAnnotation) -> bool:
	return other != null and other.text == text and other.marker == marker \
		and other.color.is_equal_approx(color) and is_equal_approx(other.size, size)


## Returns true if both are null or have the same content.
static func same(a: MapAnnotation, b: MapAnnotation) -> bool:
	return a == b or (a != null and a.equals(b))


## Returns the marker called [param marker_name] (see [constant MARKER_NAMES]), or -1.
static func marker_from_name(marker_name: String) -> int:
	for value: Marker in MARKER_NAMES:
		if MARKER_NAMES[value] == marker_name:
			return value
	return -1


# --- Geometry (map units, relative to the hex centre) ----------------------------------------

## Returns the label's font size in map units for [param layout].
func text_height(layout: HexLayout) -> float:
	return layout.hex_size.y * TEXT_HEIGHT_FACTOR * size


## Returns the marker's outer radius in map units for [param layout].
func marker_radius(layout: HexLayout) -> float:
	return minf(layout.hex_size.x, layout.hex_size.y) * MARKER_RADIUS_FACTOR * size


## Returns where the middle of the label's text box goes, relative to the hex centre: the
## centre itself, or just below the marker when there is one.
func text_center_offset(layout: HexLayout) -> Vector2:
	if marker == Marker.NONE:
		return Vector2.ZERO
	var height: float = text_height(layout)
	return Vector2(0.0, marker_radius(layout) + height * (TEXT_GAP_FACTOR + 0.5))


## Returns the marker's outline (a closed polygon, relative to the hex centre), or an empty
## array for [constant Marker.NONE].
func marker_polygon(layout: HexLayout) -> PackedVector2Array:
	return marker_shape(marker, marker_radius(layout))


## Returns the outline of [param shape] with outer radius [param radius], centred on the origin.
static func marker_shape(shape: Marker, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	match shape:
		Marker.CIRCLE:
			for i: int in CIRCLE_SEGMENTS:
				points.append(Vector2.from_angle(TAU * i / CIRCLE_SEGMENTS) * radius)
		Marker.SQUARE:
			var half: float = radius * 0.7
			points = PackedVector2Array([
				Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)])
		Marker.DIAMOND:
			points = PackedVector2Array([
				Vector2(0, -radius), Vector2(radius, 0), Vector2(0, radius), Vector2(-radius, 0)])
		Marker.TRIANGLE:
			for i: int in 3:
				points.append(Vector2.from_angle(-PI / 2.0 + TAU * i / 3.0) * radius)
		Marker.STAR:
			for i: int in 10:
				var r: float = radius if i % 2 == 0 else radius * STAR_INNER_RATIO
				points.append(Vector2.from_angle(-PI / 2.0 + PI * i / 5.0) * r)
		Marker.CROSS:
			var w: float = radius * CROSS_HALF_WIDTH
			var r: float = radius * 0.9
			points = PackedVector2Array([
				Vector2(-w, -r), Vector2(w, -r), Vector2(w, -w), Vector2(r, -w), Vector2(r, w),
				Vector2(w, w), Vector2(w, r), Vector2(-w, r), Vector2(-w, w), Vector2(-r, w),
				Vector2(-r, -w), Vector2(-w, -w)])
	return points
