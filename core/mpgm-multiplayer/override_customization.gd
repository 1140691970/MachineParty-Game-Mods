extends "res://scripts/components/character customization/customization_assigner.gd"

## Blended two-tone suits derived locally from vanilla character suit textures.
## Keeps vanilla 8 colors intact and provides additional distinct combinations up to 12 players.
## Performance optimized: builds a compact 128x128 height-gradient alpha mask once and blends
## textures in native C++ via Image.blend_rect_mask() (<1ms vs. multi-second GDScript pixel loops).
const MPGM_MIXED_SUITS: Dictionary = {
	"mp8_sunset": ["red", "yellow"],
	"mp8_aurora": ["green", "blue"],
	"mp8_twilight": ["blue", "purple"],
	"mpgm_crimson_ice": ["red", "cyan"],
	"mpgm_mint_gold": ["green", "yellow"],
	"mpgm_rose_violet": ["pink", "purple"],
	"mpgm_amber_navy": ["orange", "blue"],
	"mpgm_emerald_slate": ["green", "black"],
	"mpgm_coral_white": ["orange", "white"],
	"mpgm_teal_magenta": ["cyan", "pink"],
	"mpgm_crimson_obsidian": ["red", "black"],
	"mpgm_gold_plum": ["yellow", "purple"],
}

const _MASK_BASE_SIZE := 128

static var _mpgm_mixed_texture_cache: Dictionary = {}
static var _mpgm_height_mesh: Mesh
static var _mpgm_height_mesh_checked: bool = false
static var _mpgm_base_mask_cache: Dictionary = {}
static var _mpgm_scaled_mask_cache: Dictionary = {}


static func _mpgm_canonical_height_mesh() -> Mesh:
	if _mpgm_height_mesh != null or _mpgm_height_mesh_checked:
		return _mpgm_height_mesh
	_mpgm_height_mesh_checked = true
	var path := "res://minigames/exploding_collar_race/models/main character2/main character2.glb"
	if not ResourceLoader.exists(path):
		return null
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		return null
	var state: SceneState = scene.get_state()
	for i in state.get_node_count():
		if str(state.get_node_path(i)).get_file() != "character mesh":
			continue
		for p in state.get_node_property_count(i):
			if str(state.get_node_property_name(i, p)) == "mesh":
				_mpgm_height_mesh = state.get_node_property_value(i, p) as Mesh
				return _mpgm_height_mesh
	return null


static func _mpgm_build_base_mask(source: Mesh) -> Image:
	var key: int = source.get_instance_id() if source != null else 0
	if _mpgm_base_mask_cache.has(key):
		return _mpgm_base_mask_cache[key] as Image

	var size := Vector2i(_MASK_BASE_SIZE, _MASK_BASE_SIZE)
	var heights := PackedFloat32Array()
	heights.resize(size.x * size.y)
	heights.fill(-1.0)

	var valid_mesh := false
	if source != null and source.get_surface_count() > 0:
		var arrays := source.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		if not vertices.is_empty() and uvs.size() == vertices.size():
			var indices := PackedInt32Array()
			if arrays[Mesh.ARRAY_INDEX] != null:
				indices = arrays[Mesh.ARRAY_INDEX]
			if indices.is_empty():
				indices.resize(vertices.size())
				for i in vertices.size():
					indices[i] = i
			var bottom: float = source.get_aabb().position.y
			var extent: float = source.get_aabb().size.y
			if indices.size() % 3 == 0 and extent > 0.00001:
				valid_mesh = true
				var scale_uv := Vector2(size)
				for triangle in range(0, indices.size(), 3):
					var a: int = indices[triangle]
					var b: int = indices[triangle + 1]
					var c: int = indices[triangle + 2]
					if mini(a, mini(b, c)) < 0 or maxi(a, maxi(b, c)) >= vertices.size():
						continue
					var origin: Vector2 = uvs[a] * scale_uv
					var edge_b: Vector2 = (uvs[b] - uvs[a]) * scale_uv
					var edge_c: Vector2 = (uvs[c] - uvs[a]) * scale_uv
					var determinant: float = edge_b.cross(edge_c)
					if absf(determinant) < 0.00001:
						continue
					var inverse: float = 1.0 / determinant
					var lo: Vector2 = origin.min(origin + edge_b).min(origin + edge_c)
					var hi: Vector2 = origin.max(origin + edge_b).max(origin + edge_c)
					var h_a: float = (vertices[a].y - bottom) / extent
					var h_b: float = (vertices[b].y - vertices[a].y) / extent
					var h_c: float = (vertices[c].y - vertices[a].y) / extent
					var x_begin: int = maxi(0, int(floor(lo.x)))
					var x_end: int = mini(size.x, int(ceil(hi.x)))
					var step_u: float = edge_c.y * inverse
					var step_v: float = -edge_b.y * inverse
					for y in range(maxi(0, int(floor(lo.y))), mini(size.y, int(ceil(hi.y)))):
						var start := Vector2(x_begin + 0.5, y + 0.5) - origin
						var u: float = start.cross(edge_c) * inverse
						var v: float = edge_b.cross(start) * inverse
						var row: int = y * size.x
						for x in range(x_begin, x_end):
							if u >= -0.00001 and v >= -0.00001 and u + v <= 1.00001:
								heights[row + x] = clampf(h_a + h_b * u + h_c * v, 0.0, 1.0)
							u += step_u
							v += step_v

	if valid_mesh:
		for _pass in 2:
			var padded: PackedFloat32Array = heights.duplicate()
			for y in size.y:
				var row: int = y * size.x
				for x in size.x:
					var index: int = row + x
					if heights[index] >= 0.0:
						continue
					var total: float = 0.0
					var count: int = 0
					if x > 0 and heights[index - 1] >= 0.0:
						total += heights[index - 1]
						count += 1
					if x + 1 < size.x and heights[index + 1] >= 0.0:
						total += heights[index + 1]
						count += 1
					if y > 0 and heights[index - size.x] >= 0.0:
						total += heights[index - size.x]
						count += 1
					if y + 1 < size.y and heights[index + size.x] >= 0.0:
						total += heights[index + size.x]
						count += 1
					if count > 0:
						padded[index] = total / float(count)
			heights = padded

	var mask_bytes := PackedByteArray()
	mask_bytes.resize(size.x * size.y * 4)
	for i in range(size.x * size.y):
		var w: float = (1.0 - smoothstep(0.12, 0.86, heights[i])) if heights[i] >= 0.0 else 0.5
		var alpha_byte: int = clampi(int(round(w * 255.0)), 0, 255)
		var off: int = i * 4
		mask_bytes[off] = 255
		mask_bytes[off + 1] = 255
		mask_bytes[off + 2] = 255
		mask_bytes[off + 3] = alpha_byte

	var mask_img := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, mask_bytes)
	if _mpgm_base_mask_cache.size() >= 4:
		_mpgm_base_mask_cache.clear()
	_mpgm_base_mask_cache[key] = mask_img
	return mask_img


static func _mpgm_get_mask_for_size(source: Mesh, size: Vector2i) -> Image:
	var src_id: int = source.get_instance_id() if source != null else 0
	var key := "%d:%dx%d" % [src_id, size.x, size.y]
	if _mpgm_scaled_mask_cache.has(key):
		return _mpgm_scaled_mask_cache[key] as Image
	var base_mask: Image = _mpgm_build_base_mask(source)
	var scaled: Image = base_mask.duplicate() as Image
	if scaled.get_size() != size:
		scaled.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	if _mpgm_scaled_mask_cache.size() >= 8:
		_mpgm_scaled_mask_cache.clear()
	_mpgm_scaled_mask_cache[key] = scaled
	return scaled


static func _tex_cache_id(tex: Texture) -> String:
	if tex == null:
		return "null"
	var rp: String = str(tex.resource_path)
	if not rp.is_empty():
		return rp
	return str(tex.get_instance_id())


static func mpgm_mix_texture(first: Texture, second: Texture, preset: String) -> Texture:
	if not (first is Texture2D) or not (second is Texture2D):
		return first if first != null else second
	var key := "%s|%s|%s" % [preset, _tex_cache_id(first), _tex_cache_id(second)]
	if _mpgm_mixed_texture_cache.has(key):
		return _mpgm_mixed_texture_cache[key]

	var a: Image = (first as Texture2D).get_image()
	var b: Image = (second as Texture2D).get_image()
	if a == null or b == null or a.is_empty() or b.is_empty() or a.get_size() != b.get_size():
		return first
	a = a.duplicate() as Image
	b = b.duplicate() as Image
	if a.is_compressed() and a.decompress() != OK:
		return first
	if b.is_compressed() and b.decompress() != OK:
		return first
	if a.get_format() != Image.FORMAT_RGBA8:
		a.convert(Image.FORMAT_RGBA8)
	if b.get_format() != Image.FORMAT_RGBA8:
		b.convert(Image.FORMAT_RGBA8)

	var height_source: Mesh = _mpgm_canonical_height_mesh()
	var mask: Image = _mpgm_get_mask_for_size(height_source, a.get_size())
	# Native C++ masked blend — avoids multi-million iteration GDScript pixel loops on the main thread.
	a.blend_rect_mask(b, mask, Rect2i(Vector2i.ZERO, a.get_size()), Vector2i.ZERO)
	a.generate_mipmaps()
	var texture: ImageTexture = ImageTexture.create_from_image(a)
	if _mpgm_mixed_texture_cache.size() >= 64:
		_mpgm_mixed_texture_cache.clear()
	_mpgm_mixed_texture_cache[key] = texture
	return texture


func get_suit_texture(color_name: String) -> Texture:
	if MPGM_MIXED_SUITS.has(color_name):
		var colors: Array = MPGM_MIXED_SUITS[color_name]
		return mpgm_mix_texture(super(str(colors[0])), super(str(colors[1])), color_name)
	if color_name.begins_with("mix_"):
		var parts: PackedStringArray = color_name.substr(4).split("_", false)
		if parts.size() >= 2:
			return mpgm_mix_texture(super(parts[0]), super(parts[1]), color_name)
	return super(color_name)
