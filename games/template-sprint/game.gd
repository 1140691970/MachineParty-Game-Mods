extends Node3D

## Minimal 30s Template Stage (极速冲刺模板)
## Characters stand cleanly on the 3D stage with nameplates; 30-second countdown ends the round.

signal round_finished(scores: Dictionary)

const ROUND_TIME := 30.0

var _actors: Dictionary = {} # network_id -> Node3D
var _scores: Dictionary = {}
var _elapsed: float = 0.0
var _active: bool = false
var _ended: bool = false
var _hud_label: Label = null


func _ready() -> void:
	_build_arena()
	_build_hud()


func _build_arena() -> void:
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 9.5, 13.5)
	cam.current = true
	add_child(cam)
	cam.look_at(Vector3(0.0, 0.8, 0.0), Vector3.UP)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	add_child(light)

	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("#1b263b")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(22.0, 0.5, 16.0)
	floor_mesh.mesh = box
	floor_mesh.material_override = floor_mat
	floor_mesh.position = Vector3(0.0, -0.25, 0.0)
	add_child(floor_mesh)

	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color("#00e5ff")
	strip_mat.emission_enabled = true
	strip_mat.emission = Color("#00e5ff")
	var strip := MeshInstance3D.new()
	var strip_box := BoxMesh.new()
	strip_box.size = Vector3(22.0, 0.08, 0.5)
	strip.mesh = strip_box
	strip.material_override = strip_mat
	strip.position = Vector3(0.0, 0.04, -5.5)
	add_child(strip)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	panel.offset_left = 24
	panel.offset_right = -24
	panel.offset_top = 16
	panel.offset_bottom = 62
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.15, 0.85)
	style.border_color = Color(0.0, 0.9, 1.0, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)

	_hud_label = Label.new()
	_hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_label.add_theme_color_override("font_color", Color("#eaf6ff"))
	_hud_label.text = "极速冲刺（模板） · 倒计时 30.0s"
	panel.add_child(_hud_label)


@rpc("authority", "call_local", "reliable")
func start_round(roster: Array) -> void:
	for a in _actors.values():
		if is_instance_valid(a):
			(a as Node).queue_free()
	_actors.clear()
	_scores.clear()
	_elapsed = 0.0
	_ended = false
	_active = true

	var count: int = maxi(1, roster.size())
	var cols: int = mini(count, 8)
	var span_x: float = minf(16.0, float(cols - 1) * 2.1)
	var local_id: int = 1
	if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		local_id = multiplayer.get_unique_id()

	for i in range(roster.size()):
		var entry: Dictionary = roster[i] as Dictionary
		var pid: int = int(entry.get("network_id", i + 1))
		var nick: String = str(entry.get("nickname", "P%d" % (i + 1)))
		var cust_raw = entry.get("customization", [])
		var cust: Array = cust_raw if cust_raw is Array else []
		var row: int = i / 8
		var col: int = i % 8
		var row_count: int = mini(8, count - row * 8)
		var x: float = 0.0 if row_count <= 1 else lerpf(-span_x * 0.5, span_x * 0.5, float(col) / float(row_count - 1))
		var z: float = -1.5 + float(row) * 3.0

		var built: Dictionary = _mp_build_character(i, nick, 180.0, cust)
		var actor: Node3D = built["root"]
		actor.position = Vector3(x, 0.0, z)
		if pid == local_id:
			actor.add_to_group("mpm_local_player")
			actor.set_meta("mpm_local_player", true)
		add_child(actor)
		_actors[pid] = actor
		_scores[pid] = 0


func player_disconnected(network_id: int) -> void:
	if _actors.has(network_id):
		var a = _actors[network_id]
		if is_instance_valid(a):
			(a as Node).queue_free()
		_actors.erase(network_id)
	_scores.erase(network_id)


func _physics_process(delta: float) -> void:
	if not _active or _ended:
		return
	_elapsed += delta
	var remain: float = maxf(0.0, ROUND_TIME - _elapsed)
	if _hud_label != null:
		_hud_label.text = "极速冲刺（模板） · 角色数 %d · 倒计时 %.1fs" % [_actors.size(), remain]

	if _elapsed >= ROUND_TIME:
		_ended = true
		_active = false
		var pids: Array = _actors.keys()
		var n: int = pids.size()
		var sb = Engine.get_meta(&"mpgm_score_balancer", null)
		for idx in range(n):
			var pid = pids[idx]
			if sb != null:
				_scores[pid] = int(sb.call("ranked_score_1based", idx + 1, n))
			elif n <= 4:
				_scores[pid] = maxi(1, n - idx)
			else:
				var cap: int = 4 if n <= 8 else 5
				var idx_bot: int = n - 1 - idx
				var b_sc: int = cap if idx_bot == n - 1 else mini(cap - 1, roundi(float(idx_bot) / float(maxi(1, n - 1)) * float(cap)))
				_scores[pid] = 1 + b_sc
		if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
			round_finished.emit(_scores)

# ===========================================================================
# 机械狂欢官方人物模型 —— 强制加载官方 GLB（严禁静默降级占位模型）
# ===========================================================================
const MP_CHAR_GLB := "res://minigames/exploding_collar_race/models/main character2/main character2.glb"
const MP_SUIT_TEX := [
	"res://modules/character_customization/character_customization_textures/main character painted blue.png",
	"res://modules/character_customization/character_customization_textures/main character painted purple.png",
	"res://modules/character_customization/character_customization_textures/main character painted green.png",
	"res://modules/character_customization/character_customization_textures/main character painted red.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://modules/character_customization/character_customization_textures/main character painted yellow.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
]
const MP_SUIT_TINTS := [
	Color.WHITE,
	Color.WHITE,
	Color.WHITE,
	Color.WHITE,
	Color.WHITE,
	Color(1.0, 0.62, 0.26),
	Color(0.32, 0.92, 0.96),
	Color.WHITE,
	Color(1.0, 0.45, 0.78),
	Color(0.68, 1.0, 0.34),
	Color(1.0, 0.72, 0.30),
	Color(0.32, 0.95, 0.74),
	Color(0.95, 0.26, 0.52),
	Color(0.38, 0.58, 1.0),
	Color(0.82, 0.62, 1.0),
	Color(0.92, 0.78, 0.38),
]
const MP_SUIT_COLOR_NAMES := ["red", "blue", "green", "yellow", "purple"]
const MP_HANDS_TEX := "res://minigames/exploding_collar_race/models/main character2/main character2_main character hands boots.png"
const MP_EYES_TEX := "res://minigames/exploding_collar_race/models/main character2/main character2_main character eye open.png"
const MP_HATS := [
	{"path": "res://models/character cosmetics/cosmetic_tophat/cosmetic_tophat.glb", "tf": Transform3D(Basis(Vector3(8.158974e-05, -0.037862033, 0.99928296), Vector3(0.019726971, 0.999088, 0.037853032), Vector3(-0.999805, 0.019709742, 0.00082841865)), Vector3(-0.037711527, -0.012129298, 0.0011413771))},
	{"path": "res://models/character cosmetics/cosmetic_traffic cone/cosmetic_traffic cone.glb", "tf": Transform3D(Basis(Vector3(8.235251e-05, 0.01972697, -0.999805), Vector3(-0.037861828, 0.999088, 0.019709704), Vector3(0.99928296, 0.03785286, 0.0008291773)), Vector3(0.003989991, 0.022721278, 0.00048916205))},
	{"path": "res://models/character cosmetics/cosmetic_rubiks cube/cosmetic_rubiks cube.glb", "tf": Transform3D(Basis(Vector3(-0.0005221995, -0.03484504, 0.9993929), Vector3(0.0957382, 0.9947999, 0.034734927), Vector3(-0.995406, 0.095698185, 0.0028165167)), Vector3(-0.042844664, -0.28462917, -0.0064088996))},
	{"path": "res://models/character cosmetics/cosmetic_maska helmet/cosmetic_maska helmet.glb", "tf": Transform3D(Basis(Vector3(7.8010664e-05, -0.035887193, 0.94715995), Vector3(0.018698016, 0.94697505, 0.035878647), Vector3(-0.94765496, 0.018681668, 0.00078588596)), Vector3(0.14080398, -0.25333482, -0.0127572995))},
	{"path": "res://models/character cosmetics/cosmetic_beer hat/cosmetic_beer hat.glb", "tf": Transform3D(Basis(Vector3(1.0025692e-06, -1.7719703e-12, 0.974151), Vector3(-1.4175761e-11, 0.974151, 1.7719849e-12), Vector3(-0.974152, -1.4175778e-11, 1.0025702e-06)), Vector3(-0.0142675, -0.0986309, -0.022806684))},
	{"path": "res://models/character cosmetics/cosmetic_cap blade/cosmetic_cap blade.glb", "tf": Transform3D(Basis(Vector3(0.003480548, 0.004266754, 0.956244), Vector3(0.113083966, 0.94953805, -0.0046484363), Vector3(-0.949544, 0.11309913, 0.0029515137)), Vector3(0.084976204, -0.106761985, -0.0011991335))},
	{"path": "res://models/character cosmetics/cosmetic_drill sgt hat/cosmetic_drill sgt hat.glb", "tf": Transform3D(Basis(Vector3(-4.4703484e-08, 1.8626451e-09, 1.0), Vector3(0.10154249, 0.9948314, 3.7252903e-09), Vector3(-0.9948314, 0.10154248, -3.7252903e-08)), Vector3(0.026, -0.018, 0.0))},
	{"path": "res://models/character cosmetics/cosmetic_hard hat/cosmetic_hard hat.glb", "tf": Transform3D(Basis(Vector3(-4.4703484e-08, -1.8626451e-09, 1.0), Vector3(0.1583304, 0.9873862, 9.313226e-09), Vector3(-0.9873862, 0.15833038, -3.7252903e-08)), Vector3(0.073, -0.045, 0.0))},
]
const MP_HAT_BY_NAME := {
	"tophat": 0,
	"traffic_cone": 1,
	"rubiks_cube": 2,
	"maska_helmet": 3,
	"beer_hat": 4,
	"cap_blade": 5,
	"drill_sgt_hat": 6,
	"hard_hat": 7,
}
const MP_GLASSES_MAP := {
	0: {"path": "res://models/character cosmetics/cosmetic_glasses sunglasses/cosmetic_glasses sunglasses.glb", "tf": Transform3D(Basis(Vector3(-0.000494335, -0.00512526, 0.999987), Vector3(-0.0133705, 0.999898, 0.00511819), Vector3(-0.99991, -0.0133678, -0.000562828)), Vector3(0.249448, 0.222335, 6.0644e-05))},
	5: {"path": "res://models/character cosmetics/cosmetic_reading glasses/cosmetic_reading glasses.glb", "tf": Transform3D(Basis(Vector3(0.00952975, -0.0227329, 0.999696), Vector3(-0.141247, 0.989687, 0.0238517), Vector3(-0.989929, -0.141432, 0.00622053)), Vector3(0.253487, 0.231504, -0.0139316))},
}
const MP_GLASSES_BY_NAME := {
	"sunglasses": 0,
	"reading_glasses": 5,
}
const MP_FONT := "res://fonts/Terminal F4.ttf"
const MP_IDLE := "res://animations/standing_idle_dynamic.res"

var _mp_pck_ready: int = -1
var _mp_char_scene_cache: PackedScene = null


func _mp_opt(path: String):
	return load(path) if ResourceLoader.exists(path) else null


func _mp_ensure_official_pck() -> bool:
	if _mp_pck_ready == 1 and ResourceLoader.exists(MP_CHAR_GLB):
		return true
	if ResourceLoader.exists(MP_CHAR_GLB):
		_mp_pck_ready = 1
		return true
	var pck_path: String = OS.get_environment("MP_PCK_PATH")
	if not pck_path.is_empty() and FileAccess.file_exists(pck_path):
		if ProjectSettings.load_resource_pack(pck_path, false) and ResourceLoader.exists(MP_CHAR_GLB):
			_mp_pck_ready = 1
			return true
	_mp_pck_ready = 0
	return false


func _mp_load_char_scene() -> PackedScene:
	if _mp_char_scene_cache != null:
		return _mp_char_scene_cache
	if not _mp_ensure_official_pck():
		push_error("[MPGM][template-sprint] Official character GLB missing (%s); MP_PCK_PATH='%s'. Refusing placeholder fallback." % [MP_CHAR_GLB, OS.get_environment("MP_PCK_PATH")])
		return null
	var res = ResourceLoader.load(MP_CHAR_GLB)
	if not (res is PackedScene):
		push_error("[MPGM][template-sprint] Failed to load official character GLB as PackedScene: %s (got %s)" % [MP_CHAR_GLB, str(res)])
		return null
	_mp_char_scene_cache = res as PackedScene
	return _mp_char_scene_cache


func _mp_toon(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	return m


func _mp_customize(rig: Node3D, idx: int, customization: Array = []) -> void:
	var sk := rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if sk == null:
		push_error("[MPGM][template-sprint] Official character rig missing Armature/Skeleton3D")
		return
	var has_custom: bool = not customization.is_empty()
	var cm := sk.get_node_or_null("character mesh") as MeshInstance3D
	if cm != null:
		var suit = null
		var suit_tint := Color.WHITE
		if has_custom and customization.size() >= 3:
			var suit_name: String = str(customization[2]).strip_edges().to_lower()
			if MP_SUIT_COLOR_NAMES.has(suit_name):
				suit = _mp_opt("res://modules/character_customization/character_customization_textures/main character painted %s.png" % suit_name)
		if suit == null:
			suit = _mp_opt(MP_SUIT_TEX[idx % MP_SUIT_TEX.size()])
			suit_tint = MP_SUIT_TINTS[idx % MP_SUIT_TINTS.size()]
		if suit is Texture2D:
			var sm := StandardMaterial3D.new()
			sm.cull_mode = BaseMaterial3D.CULL_DISABLED
			sm.albedo_texture = suit as Texture2D
			sm.albedo_color = suit_tint
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			cm.set_surface_override_material(0, sm)
		var hands = _mp_opt(MP_HANDS_TEX)
		if hands is Texture2D:
			var hm := StandardMaterial3D.new()
			hm.cull_mode = BaseMaterial3D.CULL_DISABLED
			hm.albedo_texture = hands as Texture2D
			hm.roughness = 0.76
			hm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			cm.set_surface_override_material(1, hm)
		var eyes = _mp_opt(MP_EYES_TEX)
		if eyes is Texture2D:
			var em := StandardMaterial3D.new()
			em.cull_mode = BaseMaterial3D.CULL_DISABLED
			em.albedo_texture = eyes as Texture2D
			em.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			cm.set_surface_override_material(2, em)
	else:
		push_error("[MPGM][template-sprint] Official character Skeleton3D missing 'character mesh'")

	var hat_cfg = null
	if has_custom:
		var hat_name: String = str(customization[0]).strip_edges().to_lower()
		if MP_HAT_BY_NAME.has(hat_name):
			hat_cfg = MP_HATS[int(MP_HAT_BY_NAME[hat_name])]
	else:
		hat_cfg = MP_HATS[idx % MP_HATS.size()]
	if hat_cfg is Dictionary:
		var hat = _mp_opt(str(hat_cfg["path"]))
		var hb: int = sk.find_bone("hat")
		if hat is PackedScene and hb >= 0:
			var att := BoneAttachment3D.new()
			att.name = "ModHatAttachment"
			att.bone_name = &"hat"
			att.bone_idx = hb
			sk.add_child(att)
			var hinst: Node3D = (hat as PackedScene).instantiate() as Node3D
			hinst.transform = hat_cfg["tf"]
			att.add_child(hinst)

	var gl_cfg = null
	if has_custom and customization.size() >= 2:
		var gl_name: String = str(customization[1]).strip_edges().to_lower()
		if MP_GLASSES_BY_NAME.has(gl_name):
			gl_cfg = MP_GLASSES_MAP[int(MP_GLASSES_BY_NAME[gl_name])]
	elif idx % 3 == 0:
		gl_cfg = MP_GLASSES_MAP[0]
	if gl_cfg is Dictionary:
		var gl = _mp_opt(str(gl_cfg["path"]))
		var gb: int = sk.find_bone("head")
		if gl is PackedScene and gb >= 0:
			var gatt := BoneAttachment3D.new()
			gatt.name = "ModGlassesAttachment"
			gatt.bone_name = &"head"
			gatt.bone_idx = gb
			sk.add_child(gatt)
			var ginst: Node3D = (gl as PackedScene).instantiate() as Node3D
			ginst.transform = gl_cfg["tf"]
			gatt.add_child(ginst)


func _mp_anim(rig: Node3D) -> AnimationPlayer:
	var ap := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap == null:
		return null
	var idle = _mp_opt(MP_IDLE)
	if idle is Animation:
		var lib := AnimationLibrary.new()
		var dup: Animation = (idle as Animation).duplicate()
		dup.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"idle", dup)
		ap.add_animation_library(&"mp_mod", lib)
		ap.play(&"mp_mod/idle")
	elif ap.has_animation(&"standing idle"):
		ap.play(&"standing idle")
	return ap


## 生成一名官方人物角色，返回 {root, visual, label, anim}
func _mp_build_character(idx: int, nick: String, face_deg: float = 180.0, customization: Array = []) -> Dictionary:
	var root := Node3D.new()
	root.name = "Player_%d" % (idx + 1)
	var shadow := MeshInstance3D.new()
	var shm := CylinderMesh.new()
	shm.top_radius = 0.42
	shm.bottom_radius = 0.42
	shm.height = 0.02
	shadow.mesh = shm
	var shmat := _mp_toon(Color(0.02, 0.02, 0.03, 0.65))
	shmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow.material_override = shmat
	shadow.position = Vector3(0.0, 0.025, 0.0)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shadow)

	var visual := Node3D.new()
	visual.name = "Visual"
	root.add_child(visual)

	var anim: AnimationPlayer = null
	var packed := _mp_load_char_scene()
	if packed != null:
		var inst = packed.instantiate()
		if inst is Node3D:
			var rig: Node3D = inst as Node3D
			rig.name = "OfficialCharacterRig"
			rig.rotation_degrees.y = face_deg
			rig.scale = Vector3(0.31, 0.31, 0.31)
			visual.add_child(rig)
			_mp_customize(rig, idx, customization)
			anim = _mp_anim(rig)
		else:
			if inst != null:
				inst.free()
			push_error("[MPGM][template-sprint] Official GLB root is not Node3D for player %d (%s)" % [idx + 1, nick])

	var shown := nick.left(11) + "-" if nick.length() > 11 else nick
	var label := Label3D.new()
	label.name = "NicknameLabel"
	label.text = shown
	label.font_size = 36
	label.pixel_size = 0.008
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = Color.WHITE
	label.outline_modulate = Color.BLACK
	label.outline_size = 12
	var font = _mp_opt(MP_FONT)
	if font is Font:
		label.font = font as Font
	label.position = Vector3(0.0, 1.92, 0.0)
	root.add_child(label)
	return {"root": root, "visual": visual, "label": label, "anim": anim}
