extends "res://scripts/components/character customization/customization_assigner.gd"

## Blended two-tone suits derived locally from vanilla character suit textures.
## Keeps vanilla 8 colors intact and provides additional distinct combinations up to 16 players.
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

static var _mpgm_mixed_texture_cache: Dictionary = {}
static var _mpgm_height_mesh: Mesh
static var _mpgm_height_mesh_checked: bool = false
static var _mpgm_height_map_cache: Dictionary = {}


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


static func mpgm_build_height_map(source: Mesh, size: Vector2i) -> PackedFloat32Array:
	if source == null or source.get_surface_count() == 0 or size.x <= 0 or size.y <= 0:
		return PackedFloat32Array()
	var key := "%d:%dx%d" % [source.get_instance_id(), size.x, size.y]
	if _mpgm_height_map_cache.has(key):
		return _mpgm_height_map_cache[key]
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	if vertices.is_empty() or uvs.size() != vertices.size():
		return PackedFloat32Array()
	var indices := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		indices = arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		for i in vertices.size():
			indices.append(i)
	if indices.size() % 3 != 0:
		return PackedFloat32Array()
	var bottom: float = source.get_aabb().position.y
	var extent: float = source.get_aabb().size.y
	if extent <= 0.00001:
		return PackedFloat32Array()
	var heights := PackedFloat32Array()
	heights.resize(size.x * size.y)
	heights.fill(-1.0)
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
	for _pass in 2:
		var padded: PackedFloat32Array = heights.duplicate()
		for y in size.y:
			for x in size.x:
				var index: int = y * size.x + x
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
					padded[index] = total / count
		heights = padded
	for i in heights.size():
		heights[i] = 1.0 - smoothstep(0.12, 0.86, heights[i]) if heights[i] >= 0.0 else 0.5
	if _mpgm_height_map_cache.size() >= 4:
		_mpgm_height_map_cache.clear()
	_mpgm_height_map_cache[key] = heights
	return heights


static func mpgm_mix_texture(first: Texture, second: Texture, preset: String) -> Texture:
	if not (first is Texture2D) or not (second is Texture2D):
		return first if first != null else second
	var height_source: Mesh = _mpgm_canonical_height_mesh()
	var source_id: int = height_source.get_instance_id() if height_source != null else 0
	var key := "%s:%d:%d:%d" % [preset, first.get_instance_id(), second.get_instance_id(), source_id]
	if _mpgm_mixed_texture_cache.has(key):
		return _mpgm_mixed_texture_cache[key]
	var a: Image = (first as Texture2D).get_image()
	var b: Image = (second as Texture2D).get_image()
	if a == null or b == null or a.is_empty() or b.is_empty() or a.get_size() != b.get_size():
		return first
	a = a.duplicate()
	b = b.duplicate()
	if a.is_compressed() and a.decompress() != OK:
		return first
	if b.is_compressed() and b.decompress() != OK:
		return first
	a.convert(Image.FORMAT_RGBA8)
	b.convert(Image.FORMAT_RGBA8)
	var weights: PackedFloat32Array = mpgm_build_height_map(height_source, a.get_size())
	var result: Image = Image.create(a.get_width(), a.get_height(), false, Image.FORMAT_RGBA8)
	var width: int = a.get_width()
	var has_weights: bool = not weights.is_empty()
	for y in a.get_height():
		var row: int = y * width
		for x in width:
			var weight: float = weights[row + x] if has_weights else 0.5
			var color_a: Color = a.get_pixel(x, y)
			var color_b: Color = b.get_pixel(x, y)
			result.set_pixel(x, y, color_a if weight <= 0.0 else (color_b if weight >= 1.0 else color_a.lerp(color_b, weight)))
	result.generate_mipmaps()
	var texture: ImageTexture = ImageTexture.create_from_image(result)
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
