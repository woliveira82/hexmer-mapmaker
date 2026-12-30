class_name PngStripWriter
extends RefCounted
## Writes a PNG file from horizontal strips, top to bottom, so images far larger than memory
## (or than [Image] allows) can be saved. Use [method open], [method write_strip] until every
## row is written, then [method finish]. No scene or main-thread dependencies.
##
## Rows are stored without PNG filtering: for tiled art this compresses as well as filtered
## rows and avoids touching every byte in GDScript. Compression and checksums are native.

const SIGNATURE: PackedByteArray = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
const BIT_DEPTH: int = 8
const COLOR_RGB: int = 2
const COLOR_RGBA: int = 6
## Bytes given to the compressor at a time. Always exactly this many (except the last time):
## [method StreamPeerGZIP.finish] fails if what is left doesn't fit a buffer as large as the
## largest piece fed so far.
const FEED_BYTES: int = 1 << 20
## Compressor output buffer; must hold what [constant FEED_BYTES] compresses to.
const BUFFER_BYTES: int = 1 << 22

var _file: FileAccess
var _deflate: StreamPeerGZIP
var _size: Vector2i
var _opaque: bool
var _rows_written: int = 0
## Rows not yet given to the compressor.
var _pending := PackedByteArray()
var _has_fed: bool = false


## Creates the file for an image of [param size]. With [param opaque], alpha is dropped.
func open(path: String, size: Vector2i, opaque: bool) -> Error:
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		return FileAccess.get_open_error()
	_file.big_endian = true
	_size = size
	_opaque = opaque
	_rows_written = 0
	_pending.clear()
	_has_fed = false
	_deflate = StreamPeerGZIP.new()
	var error: Error = _deflate.start_compression(true, BUFFER_BYTES)
	if error != OK:
		return error
	_file.store_buffer(SIGNATURE)
	var header := StreamPeerBuffer.new()
	header.big_endian = true
	header.put_32(size.x)
	header.put_32(size.y)
	header.put_8(BIT_DEPTH)
	header.put_8(COLOR_RGB if opaque else COLOR_RGBA)
	for unused: int in 3:  # compression, filter and interlace methods: all standard
		header.put_8(0)
	_store_chunk("IHDR", header.data_array)
	_store_chunk("sRGB", PackedByteArray([0]))
	return _file.get_error()


## Appends [param strip] (as wide as the image; converted in place) below what was written.
func write_strip(strip: Image) -> Error:
	assert(strip.get_width() == _size.x, "strip must be as wide as the image")
	strip.convert(Image.FORMAT_RGB8 if _opaque else Image.FORMAT_RGBA8)
	var pixels: PackedByteArray = strip.get_data()
	var stride: int = _size.x * (3 if _opaque else 4)
	var no_filter := PackedByteArray([0])
	for row: int in strip.get_height():
		_pending.append_array(no_filter)
		_pending.append_array(pixels.slice(row * stride, (row + 1) * stride))
		while _pending.size() >= FEED_BYTES:
			var error: Error = _feed(_pending.slice(0, FEED_BYTES))
			if error != OK:
				return error
			_pending = _pending.slice(FEED_BYTES)
	_rows_written += strip.get_height()
	return _file.get_error()


## Completes and closes the file.
func finish() -> Error:
	assert(_rows_written == _size.y, "every row must be written")
	var error: Error = OK
	if _has_fed:
		error = _feed(_pending)
		if error == OK:
			error = _deflate.finish()
		if error == OK:
			error = _store_compressed()
	else:
		_store_chunk("IDAT", _pending.compress(FileAccess.COMPRESSION_DEFLATE))
	if error == OK:
		_store_chunk("IEND", PackedByteArray())
		_file.flush()
		error = _file.get_error()
	close()
	return error


## Closes the file as it is (after an error or when cancelled).
func close() -> void:
	if _file != null:
		_file.close()
	_file = null
	_deflate = null
	_pending.clear()


func _feed(data: PackedByteArray) -> Error:
	_has_fed = true
	var error: Error = _deflate.put_data(data)
	return _store_compressed() if error == OK else error


## Moves the compressor's output to the file as an image data chunk.
func _store_compressed() -> Error:
	var available: int = _deflate.get_available_bytes()
	if available == 0:
		return OK
	var output: Array = _deflate.get_data(available)
	if output[0] != OK:
		return output[0]
	_store_chunk("IDAT", output[1])
	return _file.get_error()


func _store_chunk(type: String, data: PackedByteArray) -> void:
	var body: PackedByteArray = type.to_ascii_buffer()
	body.append_array(data)
	_file.store_32(data.size())
	_file.store_buffer(body)
	_file.store_32(crc32(body))


## Returns the CRC-32 of [param data], read from the trailer of its gzip form (native; a
## GDScript loop would be far too slow).
static func crc32(data: PackedByteArray) -> int:
	var gzip: PackedByteArray = data.compress(FileAccess.COMPRESSION_GZIP)
	return gzip.decode_u32(gzip.size() - 8)
