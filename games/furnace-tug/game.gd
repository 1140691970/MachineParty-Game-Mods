extends Node3D

## 《熔炉拔河 / Furnace Tug-of-War》（furnace-tug）— 2–12人环形熔炉废料坑绞盘拔河混战（单文件自包含）
##
## 玩法：
##   - 12 名使用《机械狂欢》官方角色模型（main character2.glb）的玩家围绕下沉式工业熔炉废料坑环形站位。
##   - 每名玩家操控一台带警示涂装底座、旋转线轴与发热指示灯的工业绞盘吊机，脚下带有高对比彩色玩家光环。
##   - 鼠标指向或 [A/D] 旋转瞄准方向，[左键 / Space] 发射抓钩；多人同时勾中同一核心即刻触发【拼手速拔河】！
##   - 狂按 [左键 / Space] 增大拉力，但需留意绞盘过热（OVERHEAT!! 触发断缆 SNAPPED!）与钢缆交叉纠缠（TANGLED!）。
##   - 红油桶被拦截碰撞或拖入人群会爆破飞溅油污/火花并震屏击晕附近玩家；快拖回己方站台时可用 [右键 / E] 及时松钩！

signal round_finished(scores: Dictionary)

# ---------------------------------------------------------------------------
# Godot 4.5 骨骼修改器：让官方角色双臂握住绞盘摇柄 / 拔河后仰拉拽 / 过热触电晃动
# ---------------------------------------------------------------------------
class _WinchArmModifier extends SkeletonModifier3D:
	var visual_ref: Node3D = null
	var pull_weight: float = 0.0
	var brace_weight: float = 0.85
	var stunned_weight: float = 0.0
	var crank_phase: float = 0.0
	var _cached: bool = false
	var _u_l: int = -1
	var _f_l: int = -1
	var _h_l: int = -1
	var _u_r: int = -1
	var _f_r: int = -1
	var _h_r: int = -1

	func _cache_bones(sk: Skeleton3D) -> void:
		if _cached or sk == null:
			return
		_cached = true
		_u_l = sk.find_bone("upper_arm.L")
		_f_l = sk.find_bone("forearm.L")
		_h_l = sk.find_bone("hand.L")
		_u_r = sk.find_bone("upper_arm.R")
		_f_r = sk.find_bone("forearm.R")
		_h_r = sk.find_bone("hand.R")

	func _aim_seg(sk: Skeleton3D, idx: int, child_idx: int, desired_dir_vis: Vector3, blend: float) -> void:
		if idx < 0 or child_idx < 0 or blend <= 0.001:
			return
		var dir_sk: Vector3 = (sk.global_transform.basis.inverse() * visual_ref.global_transform.basis * desired_dir_vis).normalized()
		if dir_sk.length_squared() < 0.0001:
			return
		var p_pose: Transform3D = sk.get_bone_global_pose(idx)
		var c_pose: Transform3D = sk.get_bone_global_pose(child_idx)
		var cur_dir: Vector3 = (c_pose.origin - p_pose.origin).normalized()
		if cur_dir.length_squared() < 0.0001:
			return
		var dot_val: float = clampf(cur_dir.dot(dir_sk), -1.0, 1.0)
		var full_q: Quaternion = Quaternion.IDENTITY
		if dot_val < -0.998:
			var ortho: Vector3 = Vector3.UP.cross(cur_dir)
			if ortho.length_squared() < 0.001:
				ortho = Vector3.RIGHT.cross(cur_dir)
			full_q = Quaternion(ortho.normalized(), PI)
		elif dot_val < 0.9999:
			full_q = Quaternion(cur_dir, dir_sk)
		var q_blend: Quaternion = Quaternion.IDENTITY.slerp(full_q, clampf(blend, 0.0, 1.0))
		p_pose.basis = Basis(q_blend) * p_pose.basis
		sk.set_bone_global_pose(idx, p_pose)

	func _process_modification() -> void:
		var sk: Skeleton3D = get_skeleton()
		if sk == null or visual_ref == null or not is_instance_valid(visual_ref):
			return
		if not sk.is_inside_tree() or not visual_ref.is_inside_tree():
			return
		_cache_bones(sk)
		if stunned_weight > 0.05:
			var sw: float = clampf(stunned_weight, 0.0, 1.0)
			_aim_seg(sk, _u_l, _f_l, Vector3(0.45, 0.85, 0.20), 0.90 * sw)
			_aim_seg(sk, _f_l, _h_l, Vector3(0.15, 0.96, 0.15), 0.92 * sw)
			_aim_seg(sk, _u_r, _f_r, Vector3(-0.45, 0.85, 0.20), 0.90 * sw)
			_aim_seg(sk, _f_r, _h_r, Vector3(-0.15, 0.96, 0.15), 0.92 * sw)
			return
		if pull_weight > 0.05:
			var pw: float = clampf(pull_weight, 0.0, 1.0)
			var bob: float = sin(crank_phase) * 0.18
			_aim_seg(sk, _u_l, _f_l, Vector3(0.12, -0.10 + bob, 0.96), 0.92 * pw)
			_aim_seg(sk, _f_l, _h_l, Vector3(-0.24, 0.22 - bob, 0.92), 0.94 * pw)
			_aim_seg(sk, _u_r, _f_r, Vector3(-0.12, -0.10 - bob, 0.96), 0.92 * pw)
			_aim_seg(sk, _f_r, _h_r, Vector3(0.24, 0.22 + bob, 0.92), 0.94 * pw)
		elif brace_weight > 0.05:
			var bw: float = clampf(brace_weight, 0.0, 1.0)
			_aim_seg(sk, _u_l, _f_l, Vector3(0.14, -0.30, 0.93), 0.85 * bw)
			_aim_seg(sk, _f_l, _h_l, Vector3(-0.22, 0.08, 0.96), 0.88 * bw)
			_aim_seg(sk, _u_r, _f_r, Vector3(-0.14, -0.30, 0.93), 0.85 * bw)
			_aim_seg(sk, _f_r, _h_r, Vector3(0.22, 0.08, 0.96), 0.88 * bw)


# ---------------------------------------------------------------------------
# 核心玩法与场景参数
# ---------------------------------------------------------------------------
const COUNTDOWN_TIME := 1.0
const ROUND_TIME := 45.0
const NET_SYNC_INTERVAL := 0.05

const PIT_RADIUS := 10.4
const PIT_FLOOR_Y := -1.55
const ITEM_Y := -0.42
const RIM_Y := 0.0
const STATION_RADIUS := 12.25
const WINCH_OFFSET_FWD := 1.15
const RIM_OUTER_RADIUS := 16.4
const MAX_CABLE_LEN := 19.2

const HOOK_EXTEND_SPEED := 14.5
const HOOK_GRAB_RADIUS := 1.25
const BASE_REEL_SPEED := 5.0
const MASH_HEAT_COST := 11.0
const PASSIVE_HEAT_RATE := 16.0
const COOL_RATE := 28.0
const OVERHEAT_DURATION := 1.55
const STUN_DURATION := 1.35
const TANGLE_DURATION := 1.15
const TANGLE_RADIUS := 0.72
const MAX_ACTIVE_ITEMS := 15

# 道具类型
enum ItemKind {
	GEAR = 0,
	GOLD_CORE = 1,
	MEGA_CORE = 2,
	BOMB_BARREL = 3,
}

# 抓钩状态
enum HookState {
	IDLE = 0,
	EXTENDING = 1,
	REELING = 2,
	TUG_OF_WAR = 3,
	TANGLED = 4,
	OVERHEAT = 5,
	STUNNED = 6,
}

# ---------------------------------------------------------------------------
# 《机械狂欢》官方资产路径（已验证真实存在于 Machine Party.pck）
# ---------------------------------------------------------------------------
const MP_TEX_FLOOR := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba floor5.png"
const MP_TEX_WALL := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba walls1.png"
const MP_TEX_HEAVY_RUST := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust2.png"
const MP_TEX_DARK_METAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_shotgun device metal darkened3.png"
const MP_TEX_METAL_PLATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_metal plate1.png"
const MP_TEX_PIPES := "res://minigames/forklift_certified/models/forklift certified visuals1/forklift certified visuals1_fc pipes2.png"
const MP_FONT := "res://fonts/Terminal F4.ttf"
const MP_IDLE := "res://animations/standing_idle_dynamic.res"
const MP_SFX_SHOVE := "res://audio/unique/disco dodge/dd shove.ogg"

const MP_CHAR_GLB := "res://minigames/exploding_collar_race/models/main character2/main character2.glb"
const MP_SUIT_TEX := [
	"res://modules/character_customization/character_customization_textures/main character painted red.png",
	"res://modules/character_customization/character_customization_textures/main character painted blue.png",
	"res://modules/character_customization/character_customization_textures/main character painted green.png",
	"res://modules/character_customization/character_customization_textures/main character painted yellow.png",
	"res://modules/character_customization/character_customization_textures/main character painted purple.png",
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
	Color(1.0, 0.56, 0.22),
	Color(0.24, 0.90, 0.98),
	Color(1.0, 0.40, 0.78),
	Color(0.65, 1.0, 0.30),
	Color(1.0, 0.78, 0.28),
	Color(0.32, 0.95, 0.72),
	Color(0.82, 0.54, 1.0),
]
const MP_RING_COLORS: Array[Color] = [
	Color("#ff3b30"), Color("#0a84ff"), Color("#30d158"), Color("#ffd60a"),
	Color("#bf5af2"), Color("#ff9f0a"), Color("#00e5ff"), Color("#ff375f"),
	Color("#a2ff2e"), Color("#ffb340"), Color("#32e0b4"), Color("#9e7bff"),
]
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

# ---------------------------------------------------------------------------
# 运行时节点与状态
# ---------------------------------------------------------------------------
var _arena_root: Node3D = null
var _pit_swirl_root: Node3D = null
var _players_root: Node3D = null
var _items_root: Node3D = null
var _fx_root: Node3D = null
var _cam: Camera3D = null
var _pit_light: OmniLight3D = null

var _mat_cache: Dictionary = {}
var _res_cache: Dictionary = {}
var _mp_pck_ready: int = -1
var _mp_char_scene_cache: PackedScene = null
var _sfx_pop: AudioStreamPlayer = null

var _actors: Dictionary = {}        # pid -> Node3D (for debug-game rig verification!)
var _stations: Dictionary = {}      # pid -> Dictionary
var _items: Dictionary = {}         # item_id -> Dictionary
var _scores: Dictionary = {}        # pid -> int (game score, converted at round end)
var _roster: Array = []

var _active: bool = false
var _ended: bool = false
var _is_server_sim: bool = true
var _local_pid: int = 1
var _countdown_left: float = COUNTDOWN_TIME
var _time_left: float = ROUND_TIME
var _sim_time: float = 0.0
var _next_item_id: int = 1
var _net_sync_acc: float = 0.0
var _shake_trauma: float = 0.0
var _cam_base_pos: Vector3 = Vector3(0.0, 26.2, 22.0)
var _cam_look_target: Vector3 = Vector3(0.0, -0.4, -0.4)

# 本地玩家输入
var _local_aim_yaw: float = 0.0
var _local_fire_queued: bool = false
var _local_mash_queued: bool = false
var _local_release_queued: bool = false
var _mouse_aim_valid: bool = false

# HUD 控件
var _hud_layer: CanvasLayer = null
var _timer_lbl: Label = null
var _title_badge_lbl: Label = null
var _scoreboard_box: HBoxContainer = null
var _score_chips: Dictionary = {}   # pid -> {panel, label}
var _station_bubbles: Dictionary = {} # pid -> {panel, label}
var _heat_bar: ProgressBar = null
var _heat_hint_lbl: Label = null
var _banner_lbl: Label = null
var _popups: Array = []             # [{label, world_pos, life, max_life, rise}]
var _fx_bursts: Array = []          # [{node, life, max_life, spin}]


func _ready() -> void:
	_build_environment()
	_build_hud()


func _exit_tree() -> void:
	_actors.clear()
	_stations.clear()
	_items.clear()


func _mp_bot_ids() -> Dictionary:
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var bots = (meta as Dictionary).get("bots", {})
			if bots is Dictionary:
				return bots as Dictionary
	return {}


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


func _mp_opt(path: String):
	if _res_cache.has(path):
		return _res_cache[path]
	_mp_ensure_official_pck()
	if ResourceLoader.exists(path):
		var r = ResourceLoader.load(path)
		_res_cache[path] = r
		return r
	_res_cache[path] = null
	return null


func _mp_load_char_scene() -> PackedScene:
	if _mp_char_scene_cache != null:
		return _mp_char_scene_cache
	if not _mp_ensure_official_pck():
		push_error("[MPGM][furnace-tug] Official character GLB missing (%s)." % MP_CHAR_GLB)
		return null
	var res = ResourceLoader.load(MP_CHAR_GLB)
	if not (res is PackedScene):
		push_error("[MPGM][furnace-tug] Failed to load official character GLB: %s" % MP_CHAR_GLB)
		return null
	_mp_char_scene_cache = res as PackedScene
	return _mp_char_scene_cache


# ---------------------------------------------------------------------------
# 材质 & 几何快捷构建（工业朋克写实风格）
# ---------------------------------------------------------------------------
func _pbr_mat(col: Color, rough: float = 0.65, metal: float = 0.35, emit: Color = Color.BLACK, emit_e: float = 0.0, unshaded: bool = false) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f_%s_%.2f_%s" % [col.to_html(), rough, metal, emit.to_html(), emit_e, str(unshaded)]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if emit_e > 0.01:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	_mat_cache[key] = m
	return m


func _tex_mat(tex_path: String, tint: Color, rough: float = 0.68, metal: float = 0.35, uv_scale: Vector3 = Vector3.ONE) -> StandardMaterial3D:
	var key := "tex_%s_%s_%.2f_%.2f_%s" % [tex_path, tint.to_html(), rough, metal, str(uv_scale)]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.roughness = rough
	m.metallic = metal
	var t = _mp_opt(tex_path)
	if t is Texture2D:
		m.albedo_texture = t as Texture2D
		m.uv1_scale = uv_scale
	_mat_cache[key] = m
	return m


func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, segs: int = 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _add_torus(parent: Node3D, inner_r: float, outer_r: float, pos: Vector3, mat: Material, rings: int = 36) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner_r
	tm.outer_radius = outer_r
	tm.rings = rings
	tm.ring_segments = 10
	mi.mesh = tm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------------------
# 1. 构建工业环形熔炉竞技场 & 俯视等轴视角
# ---------------------------------------------------------------------------
func _build_environment() -> void:
	_arena_root = Node3D.new()
	_arena_root.name = "Arena"
	add_child(_arena_root)

	_pit_swirl_root = Node3D.new()
	_pit_swirl_root.name = "PitSwirl"
	_arena_root.add_child(_pit_swirl_root)

	_players_root = Node3D.new()
	_players_root.name = "Players"
	add_child(_players_root)

	_items_root = Node3D.new()
	_items_root.name = "Items"
	add_child(_items_root)

	_fx_root = Node3D.new()
	_fx_root.name = "FX"
	add_child(_fx_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#130d0b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#3d2a20")
	env.ambient_light_energy = 1.35
	env.glow_enabled = true
	env.glow_intensity = 0.52
	env.glow_bloom = 0.14
	var we := WorldEnvironment.new()
	we.environment = env
	_arena_root.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-56.0, 28.0, 0.0)
	sun.light_energy = 1.55
	sun.light_color = Color("#ffe5c8")
	sun.shadow_enabled = true
	_arena_root.add_child(sun)

	var fill_light := DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(-38.0, -145.0, 0.0)
	fill_light.light_energy = 0.75
	fill_light.light_color = Color("#82b8ff")
	_arena_root.add_child(fill_light)

	_pit_light = OmniLight3D.new()
	_pit_light.position = Vector3(0.0, 1.4, 0.0)
	_pit_light.omni_range = 24.0
	_pit_light.light_energy = 3.2
	_pit_light.light_color = Color("#ff8a24")
	_arena_root.add_child(_pit_light)

	_cam = Camera3D.new()
	_cam.fov = 44.0
	_cam.far = 160.0
	_cam.position = _cam_base_pos
	_arena_root.add_child(_cam)
	_cam.look_at(_cam_look_target, Vector3.UP)
	_cam.current = true

	var floor_mat := _tex_mat(MP_TEX_FLOOR, Color("#606770"), 0.72, 0.45, Vector3(4.0, 4.0, 1.0))
	var plate_mat := _tex_mat(MP_TEX_METAL_PLATE, Color("#56606b"), 0.56, 0.62, Vector3(1.5, 1.5, 1.0))
	var rust_mat := _tex_mat(MP_TEX_HEAVY_RUST, Color("#735340"), 0.75, 0.45, Vector3(1.5, 1.5, 1.0))
	var dark_mat := _tex_mat(MP_TEX_DARK_METAL, Color("#3a4049"), 0.52, 0.70, Vector3(1.0, 1.0, 1.0))
	var pipe_mat := _tex_mat(MP_TEX_PIPES, Color("#7d6452"), 0.58, 0.58, Vector3(1.0, 2.0, 1.0))
	var wall_mat := _tex_mat(MP_TEX_WALL, Color("#403a38"), 0.80, 0.25, Vector3(3.0, 2.0, 1.0))

	var lava_mat := _pbr_mat(Color("#361208"), 0.45, 0.12, Color("#9c2a08"), 0.90)
	var lava_hot_mat := _pbr_mat(Color("#ff7816"), 0.28, 0.05, Color("#ff8e1c"), 1.75)
	var hazard_y := _pbr_mat(Color("#e8a818"), 0.55, 0.22, Color("#ff9d00"), 0.28)
	var hazard_b := _pbr_mat(Color("#1d2128"), 0.65, 0.45)

	# 熔融中心坑底 + 旋涡流光环
	_add_cyl(_arena_root, PIT_RADIUS + 0.4, PIT_RADIUS + 0.4, 0.35, Vector3(0.0, PIT_FLOOR_Y - 0.18, 0.0), lava_mat, 48)
	_add_torus(_pit_swirl_root, 2.6, 3.15, Vector3(0.0, PIT_FLOOR_Y + 0.08, 0.0), lava_hot_mat, 40)
	_add_torus(_pit_swirl_root, 6.1, 6.75, Vector3(0.0, PIT_FLOOR_Y + 0.06, 0.0), lava_hot_mat, 48)
	for si in range(8):
		var sang: float = float(si) * TAU / 8.0
		var swirl_bar := _add_box(_pit_swirl_root, Vector3(1.4, 0.12, 3.4), Vector3(cos(sang) * 4.5, PIT_FLOOR_Y + 0.06, sin(sang) * 4.5), lava_hot_mat)
		swirl_bar.rotation.y = -sang + 0.65

	# 熔炉坑内壁（18段弧形工业炉壁 + 环形警示唇边）
	var rim_segs := 24
	for i in range(rim_segs):
		var a: float = float(i) * TAU / float(rim_segs)
		var ca: float = cos(a)
		var sa: float = sin(a)
		# 坑内壁立板
		var wall := _add_box(_arena_root, Vector3(1.1, 1.85, 3.15), Vector3(ca * (PIT_RADIUS + 0.35), -0.82, sa * (PIT_RADIUS + 0.35)), dark_mat)
		wall.rotation.y = -a
		# 警示黄黑斜条内缘
		var lip_mat := hazard_y if (i % 2 == 0) else hazard_b
		var lip := _add_box(_arena_root, Vector3(0.85, 0.22, 3.05), Vector3(ca * (PIT_RADIUS + 0.35), 0.11, sa * (PIT_RADIUS + 0.35)), lip_mat)
		lip.rotation.y = -a
		# 玩家环形操作平台板块
		var deck := _add_box(_arena_root, Vector3(5.6, 0.45, 4.35), Vector3(ca * 13.7, -0.22, sa * 13.7), floor_mat if (i % 2 == 0) else plate_mat)
		deck.rotation.y = -a

	# 外围工业背景墙柱、蒸汽烟囱与管廊
	for wi in range(12):
		var wa: float = float(wi) * TAU / 12.0 + 0.13
		var wx: float = cos(wa) * 18.2
		var wz: float = sin(wa) * 18.2
		var pillar := _add_box(_arena_root, Vector3(1.6, 7.5, 2.6), Vector3(wx, 2.8, wz), wall_mat if (wi % 2 == 0) else rust_mat)
		pillar.rotation.y = -wa
		var stack := _add_cyl(_arena_root, 0.48, 0.58, 6.2, Vector3(cos(wa) * 16.9, 3.0, sin(wa) * 16.9), pipe_mat, 12)
		var vent_glow := _pbr_mat(Color("#ff6a14"), 0.3, 0.1, Color("#ff6a14"), 2.4)
		_add_cyl(stack, 0.52, 0.52, 0.25, Vector3(0.0, 2.9, 0.0), vent_glow, 12)

	# 外围大地面承托阴影
	_add_cyl(_arena_root, 26.0, 26.0, 0.3, Vector3(0.0, -2.2, 0.0), dark_mat, 32)

	_sfx_pop = AudioStreamPlayer.new()
	var s = _mp_opt(MP_SFX_SHOVE)
	if s is AudioStream:
		_sfx_pop.stream = s as AudioStream
		_sfx_pop.volume_db = -5.0
	_arena_root.add_child(_sfx_pop)


# ---------------------------------------------------------------------------
# 2. 官方角色装配（必须使用 main character2.glb 与官方皮肤/配饰）
# ---------------------------------------------------------------------------
func _mp_apply_body_materials(cm: MeshInstance3D, idx: int, customization: Array) -> void:
	var suit = null
	var suit_tint := Color.WHITE
	if customization.size() >= 3:
		var suit_name: String = str(customization[2]).strip_edges().to_lower()
		if not suit_name.is_empty():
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
	var hands = _mp_opt("res://models/intermission intro2/intermission intro2_main character2_hands.png")
	if hands is Texture2D:
		var hm := StandardMaterial3D.new()
		hm.cull_mode = BaseMaterial3D.CULL_DISABLED
		hm.albedo_texture = hands as Texture2D
		hm.roughness = 0.76
		hm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		cm.set_surface_override_material(1, hm)
	var eyes = _mp_opt("res://models/intermission intro2/intermission intro2_main character2_eyes.png")
	if eyes is Texture2D:
		var em := StandardMaterial3D.new()
		em.cull_mode = BaseMaterial3D.CULL_DISABLED
		em.albedo_texture = eyes as Texture2D
		em.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		cm.set_surface_override_material(2, em)


func _mp_customize_rig(rig: Node3D, idx: int, customization: Array) -> void:
	var sk := rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if sk == null:
		return
	var cm := sk.get_node_or_null("character mesh") as MeshInstance3D
	if cm != null:
		_mp_apply_body_materials(cm, idx, customization)

	var hat_cfg = null
	if not customization.is_empty():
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
	if customization.size() >= 2:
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


func _mp_setup_anim(rig: Node3D, mod: _WinchArmModifier) -> AnimationPlayer:
	var ap := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap == null:
		return null
	var lib := AnimationLibrary.new()
	var idle = _mp_opt(MP_IDLE)
	if idle is Animation:
		var dup_idle: Animation = (idle as Animation).duplicate()
		dup_idle.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"idle", dup_idle)
	elif ap.has_animation(&"standing idle"):
		var b_idle := ap.get_animation(&"standing idle").duplicate() as Animation
		b_idle.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"idle", b_idle)
	if not lib.get_animation_list().is_empty():
		ap.add_animation_library(&"mp_mod", lib)
		if lib.has_animation(&"idle"):
			ap.play(&"mp_mod/idle")
	elif ap.has_animation(&"standing idle"):
		ap.play(&"standing idle")
	var sk := rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if sk != null and mod != null:
		mod.name = "WinchArmModifier"
		sk.add_child(mod)
	return ap


# ---------------------------------------------------------------------------
# 3. 构建站台（官方角色 + 彩色光环 + 工业绞盘吊机 + 钢缆抓钩）
# ---------------------------------------------------------------------------
func _build_station(slot: int, total: int, pid: int, nick: String, cust: Array, is_local: bool, is_bot: bool) -> Dictionary:
	var angle: float = (float(slot) * TAU / float(maxi(total, 1))) - PI * 0.5
	var dir_out := Vector3(cos(angle), 0.0, sin(angle))
	var base_pos := dir_out * STATION_RADIUS
	var inward_yaw: float = atan2(-dir_out.x, -dir_out.z)
	var ring_col: Color = MP_RING_COLORS[slot % MP_RING_COLORS.size()]

	var root := Node3D.new()
	root.name = "Station_%d" % pid
	root.position = base_pos
	root.rotation.y = inward_yaw
	if is_local:
		root.add_to_group("mpm_local_player")
		root.set_meta("mpm_local_player", true)
	_players_root.add_child(root)

	# Visual 容器用于兼容 scripts/debug-game.mjs 的 OfficialCharacterRig 检查
	var visual := Node3D.new()
	visual.name = "Visual"
	visual.position = Vector3(0.0, 0.0, -0.55)
	root.add_child(visual)

	var char_mod := _WinchArmModifier.new()
	char_mod.visual_ref = visual
	var packed := _mp_load_char_scene()
	var ap: AnimationPlayer = null
	if packed != null:
		var inst = packed.instantiate()
		if inst is Node3D:
			var rig := inst as Node3D
			rig.name = "OfficialCharacterRig"
			rig.scale = Vector3(0.55, 0.55, 0.55)
			visual.add_child(rig)
			_mp_customize_rig(rig, slot, cust)
			ap = _mp_setup_anim(rig, char_mod)

	# 玩家脚下高饱和发光光环
	var ring_mat := _pbr_mat(ring_col, 0.25, 0.1, ring_col, 2.2, true)
	_add_torus(visual, 0.68, 0.86, Vector3(0.0, 0.06, 0.0), ring_mat, 28)

	# 工业绞盘吊机底座与旋转线轴（位于角色正前方 PIT 边缘）
	var turret := Node3D.new()
	turret.name = "WinchTurret"
	turret.position = Vector3(0.0, 0.0, WINCH_OFFSET_FWD)
	root.add_child(turret)

	var dark_mat := _tex_mat(MP_TEX_DARK_METAL, Color("#373c44"), 0.52, 0.72)
	var rust_mat := _tex_mat(MP_TEX_HEAVY_RUST, Color("#735340"), 0.72, 0.45)
	var hazard_y := _pbr_mat(Color("#f0ac18"), 0.48, 0.25, Color("#ff9800"), 0.25)
	var drum_mat := _pbr_mat(Color("#9aa3b2"), 0.38, 0.82, ring_col, 0.65)
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = ring_col
	glow_mat.emission_enabled = true
	glow_mat.emission = ring_col
	glow_mat.emission_energy_multiplier = 1.6

	_add_box(root, Vector3(1.55, 0.28, 1.40), Vector3(0.0, 0.14, WINCH_OFFSET_FWD), hazard_y)
	_add_box(turret, Vector3(1.12, 0.52, 1.05), Vector3(0.0, 0.48, 0.0), dark_mat)
	for sx in [-0.48, 0.48]:
		_add_box(turret, Vector3(0.16, 0.78, 0.72), Vector3(float(sx), 0.92, 0.0), rust_mat)
	var drum := _add_cyl(turret, 0.34, 0.34, 0.82, Vector3(0.0, 1.02, 0.0), drum_mat, 14)
	drum.rotation_degrees.z = 90.0
	var heat_lamp := _add_cyl(turret, 0.16, 0.16, 0.20, Vector3(0.0, 1.42, -0.18), glow_mat, 12)
	# 前伸吊臂导口
	_add_box(turret, Vector3(0.28, 0.24, 0.95), Vector3(0.0, 1.02, 0.62), dark_mat)

	# 本地玩家激光瞄准线
	var aim_line := _add_box(turret, Vector3(0.05, 0.03, 9.5), Vector3(0.0, 0.55, 5.4), _pbr_mat(ring_col, 0.2, 0.0, ring_col, 2.5, true))
	aim_line.visible = is_local

	# 钢缆（世界空间动态拉伸）与 抓钩
	var cable_mat := StandardMaterial3D.new()
	cable_mat.albedo_color = Color("#eef2f8")
	cable_mat.metallic = 0.85
	cable_mat.roughness = 0.22
	cable_mat.emission_enabled = true
	cable_mat.emission = Color("#ff9824")
	cable_mat.emission_energy_multiplier = 0.65

	var cable_mesh := _add_cyl(_fx_root, 0.10, 0.10, 1.0, Vector3.ZERO, cable_mat, 10)
	cable_mesh.visible = false

	var hook_node := Node3D.new()
	hook_node.name = "Hook_%d" % pid
	hook_node.scale = Vector3(1.45, 1.45, 1.45)
	hook_node.visible = false
	_fx_root.add_child(hook_node)
	var hook_mat := _pbr_mat(Color("#e8ecf2"), 0.25, 0.85, ring_col, 1.4)
	_add_cyl(hook_node, 0.16, 0.24, 0.32, Vector3.ZERO, hook_mat, 10).rotation_degrees.x = 90.0
	for ci in range(3):
		var ca: float = float(ci) * TAU / 3.0
		var prong := _add_box(hook_node, Vector3(0.08, 0.08, 0.48), Vector3(cos(ca) * 0.20, sin(ca) * 0.20, 0.22), hook_mat)
		prong.rotation_degrees = Vector3(sin(ca) * 24.0, -cos(ca) * 24.0, 0.0)

	_actors[pid] = root
	return {
		"pid": pid,
		"slot": slot,
		"nick": nick,
		"is_local": is_local,
		"is_bot": is_bot,
		"ring_color": ring_col,
		"root": root,
		"visual": visual,
		"turret": turret,
		"drum": drum,
		"heat_lamp": heat_lamp,
		"glow_mat": glow_mat,
		"aim_line": aim_line,
		"cable_mesh": cable_mesh,
		"cable_mat": cable_mat,
		"hook_node": hook_node,
		"char_mod": char_mod,
		"anim": ap,
		"base_pos": base_pos,
		"base_yaw": inward_yaw,
		"aim_offset": 0.0,
		"aim_dir_input": 0.0,
		"state": HookState.IDLE,
		"state_timer": 0.0,
		"heat": 0.0,
		"hook_pos": base_pos,
		"hook_dir": -dir_out,
		"target_item_id": -1,
		"mash_boost": 0.0,
		"tangle_partner": -1,
		"bot_cooldown": randf_range(0.05, 0.25),
		"bot_mash_acc": 0.0,
		"bubble_override": "",
		"bubble_timer": 0.0,
	}


# ---------------------------------------------------------------------------
# 4. 熔炉废料（黄金大核心 / 金核 / 生锈齿轮 / 红色危险爆炸桶）
# ---------------------------------------------------------------------------
func _build_item_visual(kind: int) -> Node3D:
	var root := Node3D.new()
	var gold_mat := _pbr_mat(Color("#ffcf33"), 0.22, 0.85, Color("#ffaa00"), 2.1)
	var mega_mat := _pbr_mat(Color("#ffe26a"), 0.16, 0.90, Color("#ffb800"), 3.4)
	var rust_mat := _tex_mat(MP_TEX_HEAVY_RUST, Color("#966348"), 0.72, 0.65)
	var bomb_mat := _pbr_mat(Color("#d9241b"), 0.35, 0.30, Color("#ff2a14"), 1.8)
	var stripe_mat := _pbr_mat(Color("#ffd60a"), 0.40, 0.25, Color("#ffae00"), 0.9)

	if kind == ItemKind.MEGA_CORE:
		var sph := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.96
		sm.height = 1.92
		sph.mesh = sm
		sph.material_override = mega_mat
		root.add_child(sph)
		_add_torus(root, 1.05, 1.24, Vector3.ZERO, gold_mat, 24)
		var ring2 := _add_torus(root, 1.05, 1.24, Vector3.ZERO, gold_mat, 24)
		ring2.rotation_degrees = Vector3(60.0, 45.0, 0.0)
	elif kind == ItemKind.GOLD_CORE:
		var bm := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(0.92, 0.92, 0.92)
		bm.mesh = bmesh
		bm.material_override = gold_mat
		root.add_child(bm)
		_add_torus(root, 0.56, 0.70, Vector3.ZERO, mega_mat, 18)
	elif kind == ItemKind.GEAR:
		_add_cyl(root, 0.68, 0.68, 0.24, Vector3.ZERO, rust_mat, 14)
		_add_cyl(root, 0.22, 0.22, 0.30, Vector3.ZERO, gold_mat, 10)
		for gi in range(6):
			var ga: float = float(gi) * TAU / 6.0
			var tooth := _add_box(root, Vector3(0.24, 0.24, 0.34), Vector3(cos(ga) * 0.72, 0.0, sin(ga) * 0.72), rust_mat)
			tooth.rotation.y = -ga
	else:
		_add_cyl(root, 0.52, 0.52, 1.15, Vector3.ZERO, bomb_mat, 14)
		_add_cyl(root, 0.55, 0.55, 0.16, Vector3(0.0, 0.30, 0.0), stripe_mat, 14)
		_add_cyl(root, 0.55, 0.55, 0.16, Vector3(0.0, -0.30, 0.0), stripe_mat, 14)
	return root


func _spawn_item(kind: int, r_min: float, r_max: float) -> void:
	var id: int = _next_item_id
	_next_item_id += 1
	var r: float = randf_range(r_min, r_max)
	var theta: float = randf_range(0.0, TAU)
	var pos := Vector3(cos(theta) * r, ITEM_Y, sin(theta) * r)
	var weight: float = 1.0
	var pts: int = 100
	var rad: float = 0.85
	if kind == ItemKind.MEGA_CORE:
		weight = 2.6
		pts = 600
		rad = 1.35
	elif kind == ItemKind.GOLD_CORE:
		weight = 1.5
		pts = 220
		rad = 1.0
	elif kind == ItemKind.BOMB_BARREL:
		weight = 1.15
		pts = -150
		rad = 0.92

	var node := _build_item_visual(kind)
	node.position = pos
	_items_root.add_child(node)
	_items[id] = {
		"id": id,
		"kind": kind,
		"node": node,
		"pos": pos,
		"radius": rad,
		"weight": weight,
		"points": pts,
		"orbit_r": r,
		"orbit_ang": theta,
		"orbit_spd": (0.28 + (1.0 - clampf(r / PIT_RADIUS, 0.0, 1.0)) * 0.25) * (1.0 if id % 2 == 0 else 0.85),
		"hooks": [],
	}


func _maintain_items() -> void:
	var count_mega := 0
	var count_bomb := 0
	for iid in _items.keys():
		var it: Dictionary = _items[iid]
		if int(it["kind"]) == ItemKind.MEGA_CORE:
			count_mega += 1
		elif int(it["kind"]) == ItemKind.BOMB_BARREL:
			count_bomb += 1
	if count_mega < 1:
		_spawn_item(ItemKind.MEGA_CORE, 0.4, 2.3)
	while _items.size() < MAX_ACTIVE_ITEMS:
		if count_mega < 2 and randf() < 0.14:
			_spawn_item(ItemKind.MEGA_CORE, 0.6, 3.0)
			count_mega += 1
		elif count_bomb < 3 and randf() < 0.24:
			_spawn_item(ItemKind.BOMB_BARREL, 3.4, 7.8)
			count_bomb += 1
		elif randf() < 0.42:
			_spawn_item(ItemKind.GOLD_CORE, 2.2, 6.8)
		else:
			_spawn_item(ItemKind.GEAR, 3.6, 8.6)


# ---------------------------------------------------------------------------
# 5. HUD & 飘字/站台气泡
# ---------------------------------------------------------------------------
func _make_badge_style(bg: Color, border: Color, rad: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(rad)
	sb.set_content_margin_all(6)
	return sb


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "FurnaceHud"
	_hud_layer.layer = 12
	add_child(_hud_layer)

	var font = _mp_opt(MP_FONT)

	# 顶部中央标题 & 倒计时
	var top_bar := VBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_top = 8
	top_bar.offset_left = 18
	top_bar.offset_right = -18
	top_bar.add_theme_constant_override("separation", 6)
	_hud_layer.add_child(top_bar)

	var header_row := HBoxContainer.new()
	header_row.alignment = BoxContainer.ALIGNMENT_CENTER
	header_row.add_theme_constant_override("separation", 12)
	top_bar.add_child(header_row)

	var title_panel := PanelContainer.new()
	title_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.09, 0.07, 0.06, 0.88), Color("#ff8a1e"), 12))
	header_row.add_child(title_panel)
	_title_badge_lbl = Label.new()
	_title_badge_lbl.text = "熔炉拔河 · 12人乱斗 · 熔炉废料坑"
	_title_badge_lbl.add_theme_font_size_override("font_size", 15)
	_title_badge_lbl.add_theme_color_override("font_color", Color("#ffd580"))
	if font is Font:
		_title_badge_lbl.add_theme_font_override("font", font as Font)
	title_panel.add_child(_title_badge_lbl)

	var timer_panel := PanelContainer.new()
	timer_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.11, 0.08, 0.06, 0.92), Color("#ffd60a"), 12))
	header_row.add_child(timer_panel)
	_timer_lbl = Label.new()
	_timer_lbl.text = "0:45"
	_timer_lbl.add_theme_font_size_override("font_size", 24)
	_timer_lbl.add_theme_color_override("font_color", Color("#ffffff"))
	if font is Font:
		_timer_lbl.add_theme_font_override("font", font as Font)
	timer_panel.add_child(_timer_lbl)

	# 顶部 12 人实时排名分数条
	_scoreboard_box = HBoxContainer.new()
	_scoreboard_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_scoreboard_box.add_theme_constant_override("separation", 6)
	top_bar.add_child(_scoreboard_box)

	# 底部：绞盘热量条 & 操控提示
	var bottom_panel := PanelContainer.new()
	bottom_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom_panel.offset_top = -54
	bottom_panel.offset_bottom = -10
	bottom_panel.offset_left = -340
	bottom_panel.offset_right = 340
	bottom_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.08, 0.07, 0.07, 0.85), Color("#46505e"), 10))
	_hud_layer.add_child(bottom_panel)

	var b_hbox := HBoxContainer.new()
	b_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	b_hbox.add_theme_constant_override("separation", 12)
	bottom_panel.add_child(b_hbox)

	_heat_hint_lbl = Label.new()
	_heat_hint_lbl.text = "左键/Space 钩取·狂按拔河 | 右键/E 松钩油桶 | 绞盘热量:"
	_heat_hint_lbl.add_theme_font_size_override("font_size", 13)
	_heat_hint_lbl.add_theme_color_override("font_color", Color("#e5ecf5"))
	b_hbox.add_child(_heat_hint_lbl)

	_heat_bar = ProgressBar.new()
	_heat_bar.custom_minimum_size = Vector2(140, 18)
	_heat_bar.max_value = 100.0
	_heat_bar.value = 0.0
	_heat_bar.show_percentage = false
	_heat_bar.add_theme_stylebox_override("background", _make_badge_style(Color(0.14, 0.16, 0.20, 0.95), Color("#636e7b"), 6))
	_heat_bar.add_theme_stylebox_override("fill", _make_badge_style(Color("#ff8811"), Color("#ffd60a"), 5))
	b_hbox.add_child(_heat_bar)

	# 中央倒计时/结束横幅
	_banner_lbl = Label.new()
	_banner_lbl.set_anchors_preset(Control.PRESET_CENTER)
	_banner_lbl.offset_left = -240
	_banner_lbl.offset_right = 240
	_banner_lbl.offset_top = -40
	_banner_lbl.offset_bottom = 40
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_lbl.add_theme_font_size_override("font_size", 42)
	_banner_lbl.add_theme_color_override("font_color", Color("#ffe066"))
	_banner_lbl.add_theme_color_override("font_outline_color", Color("#1a0c04"))
	_banner_lbl.add_theme_constant_override("outline_size", 8)
	if font is Font:
		_banner_lbl.add_theme_font_override("font", font as Font)
	_banner_lbl.visible = false
	_hud_layer.add_child(_banner_lbl)


func _rebuild_player_hud() -> void:
	for k in _score_chips.keys():
		var chip: Dictionary = _score_chips[k]
		if chip.get("panel") is Node and is_instance_valid(chip["panel"]):
			(chip["panel"] as Node).queue_free()
	_score_chips.clear()
	for k in _station_bubbles.keys():
		var b: Dictionary = _station_bubbles[k]
		if b.get("panel") is Node and is_instance_valid(b["panel"]):
			(b["panel"] as Node).queue_free()
	_station_bubbles.clear()

	for pid in _stations.keys():
		var st: Dictionary = _stations[pid]
		var col: Color = st["ring_color"] as Color
		var chip_panel := PanelContainer.new()
		chip_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.08, 0.09, 0.12, 0.88), col, 8))
		_scoreboard_box.add_child(chip_panel)
		var chip_lbl := Label.new()
		chip_lbl.add_theme_font_size_override("font_size", 12)
		chip_lbl.add_theme_color_override("font_color", Color.WHITE)
		chip_panel.add_child(chip_lbl)
		_score_chips[pid] = {"panel": chip_panel, "label": chip_lbl}

		var b_panel := PanelContainer.new()
		b_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.07, 0.08, 0.11, 0.84), col, 14))
		_hud_layer.add_child(b_panel)
		var b_lbl := Label.new()
		b_lbl.add_theme_font_size_override("font_size", 12)
		b_lbl.add_theme_color_override("font_color", Color.WHITE)
		b_panel.add_child(b_lbl)
		_station_bubbles[pid] = {"panel": b_panel, "label": b_lbl}


func _spawn_fx_burst(world_pos: Vector3, col: Color, max_life: float = 0.55) -> void:
	if _fx_root == null or not is_instance_valid(_fx_root):
		return
	var node := Node3D.new()
	node.position = world_pos
	_fx_root.add_child(node)
	var mat := _pbr_mat(col, 0.2, 0.0, col, 3.2, true)
	for i in range(6):
		var a: float = float(i) * TAU / 6.0
		var sp := _add_box(node, Vector3(0.14, 0.14, 0.55), Vector3(cos(a) * 0.45, 0.25, sin(a) * 0.45), mat)
		sp.rotation.y = -a
	_fx_bursts.append({"node": node, "life": max_life, "max_life": max_life, "spin": randf_range(3.5, 6.5)})


func _spawn_popup(text: String, world_pos: Vector3, col: Color, dur: float = 1.25) -> void:
	if _hud_layer == null or not is_instance_valid(_hud_layer):
		return
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color("#100804"))
	lbl.add_theme_constant_override("outline_size", 5)
	_hud_layer.add_child(lbl)
	_popups.append({"label": lbl, "world_pos": world_pos, "life": dur, "max_life": dur, "rise": 1.35})


@rpc("authority", "call_local", "reliable")
func _rpc_event_popup(text: String, world_pos: Vector3, col_html: String, shake: float) -> void:
	if not is_inside_tree():
		return
	var col := Color.from_string(col_html, Color("#ffd60a"))
	_spawn_popup(text, world_pos, col, 1.35)
	_spawn_fx_burst(world_pos, col, 0.55)
	_shake_trauma = maxf(_shake_trauma, shake)
	if shake >= 0.45 and _sfx_pop != null and _sfx_pop.stream != null:
		_sfx_pop.play()


# ---------------------------------------------------------------------------
# 6. 回合生命周期（start_round / player_disconnected / 断线 & 结束结算）
# ---------------------------------------------------------------------------
func _clear_dynamic_nodes() -> void:
	for k in _actors.keys():
		if is_instance_valid(_actors[k]):
			(_actors[k] as Node).queue_free()
	_actors.clear()
	for k in _stations.keys():
		var st: Dictionary = _stations[k]
		if st.get("cable_mesh") is Node and is_instance_valid(st["cable_mesh"]):
			(st["cable_mesh"] as Node).queue_free()
		if st.get("hook_node") is Node and is_instance_valid(st["hook_node"]):
			(st["hook_node"] as Node).queue_free()
	_stations.clear()
	for k in _items.keys():
		var it: Dictionary = _items[k]
		if it.get("node") is Node and is_instance_valid(it["node"]):
			(it["node"] as Node).queue_free()
	_items.clear()
	for p in _popups:
		if p.get("label") is Node and is_instance_valid(p["label"]):
			(p["label"] as Node).queue_free()
	_popups.clear()
	for fx in _fx_bursts:
		if fx.get("node") is Node and is_instance_valid(fx["node"]):
			(fx["node"] as Node).queue_free()
	_fx_bursts.clear()


@rpc("authority", "call_local", "reliable")
func start_round(roster: Array) -> void:
	_clear_dynamic_nodes()
	_roster = roster.duplicate(true)
	_scores.clear()
	_ended = false
	_active = true
	_countdown_left = COUNTDOWN_TIME
	_time_left = ROUND_TIME
	_sim_time = 0.0
	_next_item_id = 1
	_shake_trauma = 0.0
	_local_aim_yaw = 0.0
	_mouse_aim_valid = false

	var has_peer: bool = (
		is_inside_tree()
		and multiplayer != null
		and multiplayer.has_multiplayer_peer()
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	)
	_is_server_sim = (not has_peer) or multiplayer.is_server()
	_local_pid = multiplayer.get_unique_id() if has_peer else 1
	var bot_ids: Dictionary = _mp_bot_ids()

	var n: int = _roster.size()
	for i in range(n):
		var r: Dictionary = _roster[i]
		var pid: int = int(r.get("network_id", i + 1))
		var nick: String = str(r.get("nickname", "P%d" % (i + 1)))
		var cust: Array = r.get("customization", []) if r.get("customization") is Array else []
		var is_local: bool = (pid == _local_pid)
		var is_bot: bool = bot_ids.has(pid) or ((not has_peer) and (not is_local))
		_scores[pid] = 0
		_stations[pid] = _build_station(i, n, pid, nick, cust, is_local, is_bot)

	_rebuild_player_hud()
	if _is_server_sim:
		_maintain_items()


func player_disconnected(network_id: int) -> void:
	if not _stations.has(network_id):
		return
	var st: Dictionary = _stations[network_id]
	_detach_hook(st)
	if st.get("cable_mesh") is Node and is_instance_valid(st["cable_mesh"]):
		(st["cable_mesh"] as Node).visible = false
	if st.get("hook_node") is Node and is_instance_valid(st["hook_node"]):
		(st["hook_node"] as Node).visible = false
	st["is_bot"] = true


# ---------------------------------------------------------------------------
# 7. 输入与服务端权威物理（拔河 / 纠缠 / 过热 / 油桶拦截爆破）
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if not _active or _ended:
		return
	if event is InputEventMouseMotion and _cam != null and is_inside_tree():
		var mpos: Vector2 = (event as InputEventMouseMotion).position
		var ro: Vector3 = _cam.project_ray_origin(mpos)
		var rd: Vector3 = _cam.project_ray_normal(mpos)
		if absf(rd.y) > 0.001:
			var t: float = (ITEM_Y - ro.y) / rd.y
			if t > 0.0:
				var hit: Vector3 = ro + rd * t
				if _stations.has(_local_pid):
					var st: Dictionary = _stations[_local_pid]
					var nozzle := _get_nozzle_world(st)
					var d := Vector3(hit.x - nozzle.x, 0.0, hit.z - nozzle.z)
					if d.length_squared() > 0.1:
						var world_yaw: float = atan2(d.x, d.z)
						_local_aim_yaw = clampf(wrapf(world_yaw - float(st["base_yaw"]), -PI, PI), -0.92, 0.92)
						_mouse_aim_valid = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_local_fire_queued = true
				_local_mash_queued = true
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_local_release_queued = true
	elif event is InputEventKey:
		var ek := event as InputEventKey
		if ek.pressed and not ek.echo:
			if ek.keycode == KEY_SPACE:
				_local_fire_queued = true
				_local_mash_queued = true
			elif ek.keycode == KEY_E:
				_local_release_queued = true


func _gather_local_aim_step(delta: float) -> void:
	var dir: float = 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir -= 1.0
	if absf(dir) > 0.01:
		_local_aim_yaw = clampf(_local_aim_yaw + dir * 1.85 * delta, -0.92, 0.92)
		_mouse_aim_valid = true


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_client_input(aim_yaw: float, fire: bool, mash: bool, release: bool) -> void:
	if not _is_server_sim or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _stations.has(sender):
		return
	var st: Dictionary = _stations[sender]
	st["aim_offset"] = clampf(aim_yaw, -0.92, 0.92)
	if fire:
		_try_fire_hook(st)
	if mash:
		_apply_mash(st)
	if release:
		_try_release_hook(st)


func _get_nozzle_world(st: Dictionary) -> Vector3:
	var root := st["root"] as Node3D
	var turret := st["turret"] as Node3D
	if root != null and turret != null:
		return root.to_global(turret.position + Vector3(0.0, 0.92, 0.85))
	return st["base_pos"] as Vector3


func _get_aim_dir(st: Dictionary) -> Vector3:
	var yaw: float = float(st["base_yaw"]) + float(st["aim_offset"])
	return Vector3(sin(yaw), 0.0, cos(yaw)).normalized()


func _try_fire_hook(st: Dictionary) -> void:
	if _countdown_left > 0.0 or _ended:
		return
	if int(st["state"]) != HookState.IDLE:
		return
	st["state"] = HookState.EXTENDING
	var start_hp := _get_nozzle_world(st)
	start_hp.y = ITEM_Y
	st["hook_pos"] = start_hp
	st["hook_dir"] = _get_aim_dir(st)
	st["target_item_id"] = -1


func _apply_mash(st: Dictionary) -> void:
	var hs: int = int(st["state"])
	if hs != HookState.TUG_OF_WAR and hs != HookState.REELING and hs != HookState.TANGLED:
		return
	st["mash_boost"] = minf(2.4, float(st["mash_boost"]) + 0.85)
	st["heat"] = float(st["heat"]) + MASH_HEAT_COST
	if float(st["heat"]) >= 100.0:
		_trigger_overheat(st)


func _try_release_hook(st: Dictionary) -> void:
	var hs: int = int(st["state"])
	if hs == HookState.REELING or hs == HookState.TUG_OF_WAR or hs == HookState.TANGLED:
		_detach_hook(st)
		st["state"] = HookState.IDLE


func _detach_hook(st: Dictionary) -> void:
	var iid: int = int(st["target_item_id"])
	if iid >= 0 and _items.has(iid):
		var it: Dictionary = _items[iid]
		(it["hooks"] as Array).erase(int(st["pid"]))
	st["target_item_id"] = -1
	var partner: int = int(st["tangle_partner"])
	st["tangle_partner"] = -1
	if partner >= 0 and _stations.has(partner):
		var pst: Dictionary = _stations[partner]
		if int(pst["tangle_partner"]) == int(st["pid"]):
			pst["tangle_partner"] = -1
			if int(pst["state"]) == HookState.TANGLED:
				pst["state"] = HookState.REELING if int(pst["target_item_id"]) >= 0 else HookState.IDLE


func _trigger_overheat(st: Dictionary) -> void:
	var had_tug: bool = int(st["state"]) == HookState.TUG_OF_WAR
	var burst_pos: Vector3 = st["hook_pos"] as Vector3
	_detach_hook(st)
	st["state"] = HookState.OVERHEAT
	st["state_timer"] = OVERHEAT_DURATION
	st["heat"] = 100.0
	st["bubble_override"] = "OVERHEAT!!"
	st["bubble_timer"] = OVERHEAT_DURATION
	var msg := "SNAPPED!" if had_tug else "OVERHEAT!!"
	_emit_event(msg, burst_pos if had_tug else (_get_nozzle_world(st) + Vector3.UP * 1.4), "#ff5252", 0.35)


func _emit_event(text: String, pos: Vector3, col_html: String, shake: float) -> void:
	if (
		multiplayer != null
		and multiplayer.has_multiplayer_peer()
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	):
		_rpc_event_popup.rpc(text, pos, col_html, shake)
	else:
		_rpc_event_popup(text, pos, col_html, shake)


func _detonate_barrel(item_id: int, culprit_pid: int, is_intercept: bool) -> void:
	if not _items.has(item_id):
		return
	var it: Dictionary = _items[item_id]
	var pos: Vector3 = it["pos"] as Vector3
	var hooks: Array = (it["hooks"] as Array).duplicate()
	for hpid in hooks:
		if _stations.has(hpid):
			var hst: Dictionary = _stations[hpid]
			_detach_hook(hst)
			hst["state"] = HookState.IDLE
	if it.get("node") is Node and is_instance_valid(it["node"]):
		(it["node"] as Node).queue_free()
	_items.erase(item_id)

	var blast_radius := 5.2
	for spid in _stations.keys():
		var st: Dictionary = _stations[spid]
		var s_pos := st["base_pos"] as Vector3
		var d: float = Vector2(s_pos.x - pos.x, s_pos.z - pos.z).length()
		if d <= blast_radius or (not is_intercept and int(spid) == culprit_pid):
			_detach_hook(st)
			st["state"] = HookState.STUNNED
			st["state_timer"] = STUN_DURATION
			st["bubble_override"] = "STUNNED!"
			st["bubble_timer"] = STUN_DURATION
			_scores[spid] = maxi(0, int(_scores.get(spid, 0)) - (150 if int(spid) == culprit_pid and not is_intercept else 80))

	_emit_event("INTERCEPT! BOOM!" if is_intercept else "BOOM! -150", pos + Vector3.UP * 1.2, "#ff3b30", 0.72)


func _step_bot_ai(st: Dictionary, delta: float) -> void:
	if _countdown_left > 0.0 or _ended:
		return
	var hs: int = int(st["state"])
	if hs == HookState.OVERHEAT or hs == HookState.STUNNED:
		return
	if hs == HookState.TUG_OF_WAR or hs == HookState.TANGLED:
		st["bot_mash_acc"] = float(st["bot_mash_acc"]) + delta
		if float(st["bot_mash_acc"]) >= 0.24:
			st["bot_mash_acc"] = 0.0
			if float(st["heat"]) < 82.0:
				_apply_mash(st)
		return
	if hs == HookState.REELING:
		var iid: int = int(st["target_item_id"])
		if _items.has(iid) and int((_items[iid] as Dictionary)["kind"]) == ItemKind.BOMB_BARREL:
			_try_release_hook(st)
		return
	if hs != HookState.IDLE or _items.is_empty():
		return

	# 寻找角度最近且价值高的核心
	var nozzle := _get_nozzle_world(st)
	var base_yaw: float = float(st["base_yaw"])
	var best_yaw: float = 0.0
	var best_score: float = -1e9
	for iid in _items.keys():
		var it: Dictionary = _items[iid]
		if int(it["kind"]) == ItemKind.BOMB_BARREL:
			continue
		var ipos: Vector3 = it["pos"] as Vector3
		var dvec := Vector2(ipos.x - nozzle.x, ipos.z - nozzle.z)
		var dist: float = dvec.length()
		if dist > MAX_CABLE_LEN - 1.5:
			continue
		var wyaw: float = atan2(dvec.x, dvec.y)
		var off: float = wrapf(wyaw - base_yaw, -PI, PI)
		if absf(off) > 0.88:
			continue
		var val: float = float(it["points"]) - dist * 16.0
		if val > best_score:
			best_score = val
			best_yaw = off

	st["aim_offset"] = move_toward(float(st["aim_offset"]), best_yaw, 4.5 * delta)
	st["bot_cooldown"] = float(st["bot_cooldown"]) - delta
	if float(st["bot_cooldown"]) <= 0.0 and absf(float(st["aim_offset"]) - best_yaw) < 0.22:
		_try_fire_hook(st)
		st["bot_cooldown"] = randf_range(0.25, 0.65)


func _seg_closest_dist(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> float:
	var u := a2 - a1
	var v := b2 - b1
	var w := a1 - b1
	var a: float = u.dot(u)
	var b: float = u.dot(v)
	var c: float = v.dot(v)
	var d: float = u.dot(w)
	var e: float = v.dot(w)
	var denom: float = a * c - b * b
	var sc: float = 0.0
	var tc: float = 0.0
	if denom < 0.0001:
		sc = 0.0
		tc = clampf(e / maxf(c, 0.0001), 0.0, 1.0)
	else:
		sc = clampf((b * e - c * d) / denom, 0.0, 1.0)
		tc = clampf((a * e - b * d) / denom, 0.0, 1.0)
		sc = clampf((tc * b - d) / maxf(a, 0.0001), 0.0, 1.0)
	return (a1 + u * sc).distance_to(b1 + v * tc)


func _step_server_simulation(delta: float) -> void:
	if _countdown_left > 0.0:
		_countdown_left = maxf(0.0, _countdown_left - delta)
		return

	_time_left = maxf(0.0, _time_left - delta)
	if _time_left <= 0.0:
		_finish_game()
		return

	_maintain_items()

	# 1. 中心废料随熔渣漩涡旋转（无人拔河/拖拽时）
	for iid in _items.keys():
		var it: Dictionary = _items[iid]
		if (it["hooks"] as Array).is_empty():
			it["orbit_ang"] = float(it["orbit_ang"]) + float(it["orbit_spd"]) * delta
			var r: float = float(it["orbit_r"])
			var a: float = float(it["orbit_ang"])
			it["pos"] = Vector3(cos(a) * r, ITEM_Y, sin(a) * r)

	# 2. 更新所有玩家与机器人输入、热量、抓钩伸出与冷却
	for pid in _stations.keys():
		var st: Dictionary = _stations[pid]
		st["mash_boost"] = maxf(0.0, float(st["mash_boost"]) - 1.9 * delta)
		if float(st["bubble_timer"]) > 0.0:
			st["bubble_timer"] = maxf(0.0, float(st["bubble_timer"]) - delta)
			if float(st["bubble_timer"]) <= 0.0:
				st["bubble_override"] = ""

		if bool(st["is_bot"]):
			_step_bot_ai(st, delta)

		var hs: int = int(st["state"])
		if hs == HookState.OVERHEAT or hs == HookState.STUNNED or hs == HookState.TANGLED:
			st["state_timer"] = maxf(0.0, float(st["state_timer"]) - delta)
			if hs == HookState.OVERHEAT:
				st["heat"] = maxf(0.0, float(st["heat"]) - COOL_RATE * 2.2 * delta)
			if float(st["state_timer"]) <= 0.0:
				if hs == HookState.TANGLED:
					var partner: int = int(st["tangle_partner"])
					st["tangle_partner"] = -1
					if partner >= 0 and _stations.has(partner):
						(_stations[partner] as Dictionary)["tangle_partner"] = -1
					st["state"] = HookState.REELING if int(st["target_item_id"]) >= 0 else HookState.IDLE
				else:
					st["state"] = HookState.IDLE
					st["heat"] = minf(35.0, float(st["heat"]))
		else:
			if hs == HookState.TUG_OF_WAR:
				st["heat"] = float(st["heat"]) + PASSIVE_HEAT_RATE * delta
				if float(st["heat"]) >= 100.0:
					_trigger_overheat(st)
			else:
				st["heat"] = maxf(0.0, float(st["heat"]) - COOL_RATE * delta)

		hs = int(st["state"])
		if hs == HookState.EXTENDING:
			var nozzle := _get_nozzle_world(st)
			nozzle.y = ITEM_Y
			var hpos: Vector3 = st["hook_pos"] as Vector3
			hpos += (st["hook_dir"] as Vector3) * HOOK_EXTEND_SPEED * delta
			hpos.y = ITEM_Y
			st["hook_pos"] = hpos
			if hpos.distance_to(nozzle) >= MAX_CABLE_LEN:
				st["state"] = HookState.REELING
				st["target_item_id"] = -1
			else:
				# 检测命中废料核心
				for iid in _items.keys().duplicate():
					if not _items.has(iid):
						continue
					var it: Dictionary = _items[iid]
					var ipos: Vector3 = it["pos"] as Vector3
					var hit_r: float = float(it["radius"]) + HOOK_GRAB_RADIUS * 0.55
					if Vector2(hpos.x - ipos.x, hpos.z - ipos.z).length() <= hit_r:
						var hooks: Array = it["hooks"] as Array
						if int(it["kind"]) == ItemKind.BOMB_BARREL and not hooks.is_empty():
							_detonate_barrel(iid, pid, true)
							break
						var was_pulled: bool = not hooks.is_empty()
						if not hooks.has(pid):
							hooks.append(pid)
						st["target_item_id"] = iid
						if hooks.size() >= 2:
							for hpid in hooks:
								if _stations.has(hpid):
									(_stations[hpid] as Dictionary)["state"] = HookState.TUG_OF_WAR
							if not was_pulled:
								pass
							else:
								_emit_event("TUG-OF-WAR!", ipos + Vector3.UP * 1.1, "#ffe066", 0.35)
						else:
							st["state"] = HookState.REELING
						break

	# 3. 处理正在 REELING 的单人拖拽（非拔河）
	for pid in _stations.keys():
		var st: Dictionary = _stations[pid]
		if int(st["state"]) != HookState.REELING:
			continue
		var nozzle := _get_nozzle_world(st)
		nozzle.y = ITEM_Y
		var iid: int = int(st["target_item_id"])
		if iid >= 0 and _items.has(iid):
			var it: Dictionary = _items[iid]
			var weight: float = float(it["weight"])
			var spd: float = (BASE_REEL_SPEED / weight) + float(st["mash_boost"]) * 2.2
			var ipos: Vector3 = it["pos"] as Vector3
			var dir := Vector3(nozzle.x - ipos.x, 0.0, nozzle.z - ipos.z)
			var dist: float = dir.length()
			if dist <= 1.25:
				var pts: int = int(it["points"])
				var kind: int = int(it["kind"])
				if kind == ItemKind.BOMB_BARREL:
					_detonate_barrel(iid, pid, false)
				else:
					_scores[pid] = int(_scores.get(pid, 0)) + pts
					if (it["node"] as Node) != null and is_instance_valid(it["node"]):
						(it["node"] as Node).queue_free()
					_items.erase(iid)
					st["target_item_id"] = -1
					st["state"] = HookState.IDLE
					var txt := "+%d MEGA CORE!" % pts if kind == ItemKind.MEGA_CORE else "+%d pts" % pts
					_emit_event(txt, nozzle + Vector3.UP * 1.4, "#ffd60a" if kind == ItemKind.MEGA_CORE else "#69f0ae", 0.30 if kind == ItemKind.MEGA_CORE else 0.12)
			else:
				ipos += dir.normalized() * spd * delta
				it["pos"] = ipos
				st["hook_pos"] = ipos
		else:
			# 空钩收回
			var hpos: Vector3 = st["hook_pos"] as Vector3
			var dir := Vector3(nozzle.x - hpos.x, 0.0, nozzle.z - hpos.z)
			if dir.length() <= 1.35:
				st["state"] = HookState.IDLE
			else:
				hpos += dir.normalized() * HOOK_EXTEND_SPEED * 1.05 * delta
				st["hook_pos"] = hpos

	# 4. 多人拔河拉力结算
	for iid in _items.keys().duplicate():
		if not _items.has(iid):
			continue
		var it: Dictionary = _items[iid]
		var hooks: Array = it["hooks"] as Array
		if hooks.size() < 2:
			if hooks.size() == 1:
				var sole: int = int(hooks[0])
				if _stations.has(sole) and int((_stations[sole] as Dictionary)["state"]) == HookState.TUG_OF_WAR:
					(_stations[sole] as Dictionary)["state"] = HookState.REELING
			continue
		var net_force := Vector3.ZERO
		var winner_pid: int = -1
		var winner_score: float = -1.0
		var second_score: float = -1.0
		var ipos: Vector3 = it["pos"] as Vector3
		for hpid in hooks:
			if not _stations.has(hpid):
				continue
			var hst: Dictionary = _stations[hpid]
			var noz := _get_nozzle_world(hst)
			noz.y = ITEM_Y
			var f_mag: float = 1.0 + float(hst["mash_boost"]) * 1.65
			var dir := Vector3(noz.x - ipos.x, 0.0, noz.z - ipos.z).normalized()
			net_force += dir * f_mag
			if f_mag > winner_score:
				second_score = winner_score
				winner_score = f_mag
				winner_pid = int(hpid)
			elif f_mag > second_score:
				second_score = f_mag
		ipos += net_force * 2.35 * delta
		it["pos"] = ipos
		for hpid in hooks:
			if _stations.has(hpid):
				(_stations[hpid] as Dictionary)["hook_pos"] = ipos
		# 检测是否有玩家把拔河目标拉回本方站台边缘
		for hpid in hooks:
			if not _stations.has(hpid):
				continue
			var hst: Dictionary = _stations[hpid]
			var noz := _get_nozzle_world(hst)
			if Vector2(ipos.x - noz.x, ipos.z - noz.z).length() <= 1.85:
				var pts: int = int(it["points"])
				var kind: int = int(it["kind"])
				var double_snatch: bool = (winner_pid == int(hpid) and winner_score > second_score + 0.4)
				_scores[hpid] = int(_scores.get(hpid, 0)) + pts
				for opid in hooks.duplicate():
					if _stations.has(opid):
						var ost: Dictionary = _stations[opid]
						ost["target_item_id"] = -1
						ost["state"] = HookState.IDLE
						if int(opid) != int(hpid):
							ost["bubble_override"] = "SNAPPED!"
							ost["bubble_timer"] = 1.0
				if is_instance_valid(it["node"]):
					(it["node"] as Node).queue_free()
				_items.erase(iid)
				var callout := "DOUBLE SNATCH! +%d" % pts if double_snatch else "TUG WIN! +%d" % pts
				_emit_event(callout, ipos + Vector3.UP * 1.5, "#ffe066" if kind == ItemKind.MEGA_CORE else "#ff9f0a", 0.48)
				break

	# 5. 检测延伸中钢缆之间的交叉纠缠（TANGLED!）
	var pids: Array = _stations.keys()
	for i in range(pids.size()):
		var st_a: Dictionary = _stations[pids[i]]
		var ha: int = int(st_a["state"])
		if ha != HookState.EXTENDING and ha != HookState.REELING:
			continue
		if int(st_a["target_item_id"]) >= 0:
			continue
		var a1 := Vector2(_get_nozzle_world(st_a).x, _get_nozzle_world(st_a).z)
		var a2 := Vector2((st_a["hook_pos"] as Vector3).x, (st_a["hook_pos"] as Vector3).z)
		if a1.distance_to(a2) < 2.2:
			continue
		for j in range(i + 1, pids.size()):
			var st_b: Dictionary = _stations[pids[j]]
			var hb: int = int(st_b["state"])
			if hb != HookState.EXTENDING and hb != HookState.REELING:
				continue
			if int(st_b["target_item_id"]) >= 0:
				continue
			var b1 := Vector2(_get_nozzle_world(st_b).x, _get_nozzle_world(st_b).z)
			var b2 := Vector2((st_b["hook_pos"] as Vector3).x, (st_b["hook_pos"] as Vector3).z)
			if b1.distance_to(b2) < 2.2:
				continue
			if _seg_closest_dist(a1, a2, b1, b2) <= TANGLE_RADIUS:
				st_a["state"] = HookState.TANGLED
				st_a["state_timer"] = TANGLE_DURATION
				st_a["tangle_partner"] = int(st_b["pid"])
				st_a["bubble_override"] = "TANGLED!"
				st_a["bubble_timer"] = TANGLE_DURATION
				st_b["state"] = HookState.TANGLED
				st_b["state_timer"] = TANGLE_DURATION
				st_b["tangle_partner"] = int(st_a["pid"])
				st_b["bubble_override"] = "TANGLED!"
				st_b["bubble_timer"] = TANGLE_DURATION
				var mid := Vector3((a2.x + b2.x) * 0.5, ITEM_Y + 0.5, (a2.y + b2.y) * 0.5)
				_emit_event("TANGLED!", mid, "#ff9f0a", 0.25)
				break


func _finish_game() -> void:
	if _ended:
		return
	_ended = true
	_active = false
	# 排名转换（与 mpm-core 计分及 Team Party 兼容）
	var ordered: Array = _scores.keys()
	ordered.sort_custom(func(a, b): return int(_scores[a]) > int(_scores[b]))
	var final_scores: Dictionary = {}
	var n: int = ordered.size()
	for i in range(n):
		final_scores[int(ordered[i])] = maxi(0, (n - 1) - i)
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary and (core as Dictionary).has("create_team_support"):
			var fn = (core as Dictionary)["create_team_support"]
			if fn is Callable and (fn as Callable).is_valid():
				var ts = (fn as Callable).call(self)
				if ts != null and ts.has_method("finalize_scores"):
					final_scores = ts.call("finalize_scores", final_scores)
	round_finished.emit(final_scores)


# ---------------------------------------------------------------------------
# 8. 网络快照同步（20 Hz）
# ---------------------------------------------------------------------------
func _build_snapshot() -> Dictionary:
	var st_list: Array = []
	for pid in _stations.keys():
		var st: Dictionary = _stations[pid]
		var hp: Vector3 = st["hook_pos"] as Vector3
		st_list.append([
			int(pid),
			float(st["aim_offset"]),
			int(st["state"]),
			float(st["heat"]),
			hp.x,
			hp.y,
			hp.z,
			int(st["target_item_id"]),
			int(_scores.get(pid, 0)),
		])
	var it_list: Array = []
	for iid in _items.keys():
		var it: Dictionary = _items[iid]
		var p: Vector3 = it["pos"] as Vector3
		it_list.append([int(iid), int(it["kind"]), p.x, p.y, p.z, (it["hooks"] as Array).size()])
	return {
		"cd": _countdown_left,
		"t": _time_left,
		"st": st_list,
		"it": it_list,
	}


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_snapshot(snap: Dictionary) -> void:
	if _is_server_sim or not is_inside_tree():
		return
	_countdown_left = float(snap.get("cd", _countdown_left))
	_time_left = float(snap.get("t", _time_left))
	for row in snap.get("st", []):
		if not (row is Array) or (row as Array).size() < 9:
			continue
		var arr := row as Array
		var pid: int = int(arr[0])
		if not _stations.has(pid):
			continue
		var st: Dictionary = _stations[pid]
		st["aim_offset"] = float(arr[1])
		st["state"] = int(arr[2])
		st["heat"] = float(arr[3])
		st["hook_pos"] = Vector3(float(arr[4]), float(arr[5]), float(arr[6]))
		st["target_item_id"] = int(arr[7])
		_scores[pid] = int(arr[8])

	var seen: Dictionary = {}
	for irow in snap.get("it", []):
		if not (irow is Array) or (irow as Array).size() < 6:
			continue
		var ia := irow as Array
		var iid: int = int(ia[0])
		seen[iid] = true
		var kind: int = int(ia[1])
		var pos := Vector3(float(ia[2]), float(ia[3]), float(ia[4]))
		if not _items.has(iid):
			var node := _build_item_visual(kind)
			_items_root.add_child(node)
			_items[iid] = {"id": iid, "kind": kind, "node": node, "pos": pos, "hooks": []}
		var it: Dictionary = _items[iid]
		it["pos"] = pos
	for iid in _items.keys().duplicate():
		if not seen.has(iid):
			var it: Dictionary = _items[iid]
			if it.get("node") is Node and is_instance_valid(it["node"]):
				(it["node"] as Node).queue_free()
			_items.erase(iid)


# ---------------------------------------------------------------------------
# 9. 每帧视觉表现 & HUD 更新
# ---------------------------------------------------------------------------
func _process(raw_delta: float) -> void:
	if not _active:
		return
	var delta: float = minf(raw_delta, 0.05)
	_sim_time += delta

	if _is_server_sim:
		if _stations.has(_local_pid):
			_gather_local_aim_step(delta)
			var lst: Dictionary = _stations[_local_pid]
			if _mouse_aim_valid:
				lst["aim_offset"] = _local_aim_yaw
			if _local_fire_queued:
				_try_fire_hook(lst)
			if _local_mash_queued:
				_apply_mash(lst)
			if _local_release_queued:
				_try_release_hook(lst)
		_local_fire_queued = false
		_local_mash_queued = false
		_local_release_queued = false

		_step_server_simulation(delta)
		_net_sync_acc += delta
		if _net_sync_acc >= NET_SYNC_INTERVAL:
			_net_sync_acc = 0.0
			if (
				multiplayer != null
				and multiplayer.has_multiplayer_peer()
				and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
			):
				_rpc_sync_snapshot.rpc(_build_snapshot())
	else:
		_gather_local_aim_step(delta)
		_net_sync_acc += delta
		if _local_fire_queued or _local_mash_queued or _local_release_queued or _net_sync_acc >= NET_SYNC_INTERVAL:
			_net_sync_acc = 0.0
			if multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_client_input.rpc_id(1, _local_aim_yaw, _local_fire_queued, _local_mash_queued, _local_release_queued)
			_local_fire_queued = false
			_local_mash_queued = false
			_local_release_queued = false

	_update_visuals(delta)
	_update_hud(delta)


func _update_visuals(delta: float) -> void:
	if _pit_swirl_root != null:
		_pit_swirl_root.rotation.y += 0.28 * delta
	if _pit_light != null:
		_pit_light.light_energy = 3.2 + sin(_sim_time * 5.2) * 0.45

	if _cam != null:
		var shake_off := Vector3.ZERO
		if _shake_trauma > 0.001:
			_shake_trauma = maxf(0.0, _shake_trauma - 1.65 * delta)
			var mag: float = _shake_trauma * _shake_trauma * 0.65
			shake_off = Vector3(randf_range(-mag, mag), randf_range(-mag * 0.6, mag * 0.6), randf_range(-mag, mag))
		_cam.position = _cam_base_pos + shake_off
		_cam.look_at(_cam_look_target, Vector3.UP)

	for iid in _items.keys():
		var it: Dictionary = _items[iid]
		var node := it.get("node") as Node3D
		if node != null and is_instance_valid(node):
			node.position = (it["pos"] as Vector3) + Vector3(0.0, sin(_sim_time * 3.2 + float(iid)) * 0.08, 0.0)
			node.rotation.y += (1.2 if int(it["kind"]) == ItemKind.MEGA_CORE else 0.75) * delta

	for pid in _stations.keys():
		var st: Dictionary = _stations[pid]
		var turret := st["turret"] as Node3D
		var drum := st["drum"] as Node3D
		var char_mod := st["char_mod"] as _WinchArmModifier
		var hs: int = int(st["state"])
		var heat: float = float(st["heat"])

		if turret != null:
			turret.rotation.y = float(st["aim_offset"])
		if drum != null and (hs == HookState.REELING or hs == HookState.TUG_OF_WAR or hs == HookState.EXTENDING):
			drum.rotation.x += (8.0 if hs == HookState.TUG_OF_WAR else 5.5) * delta
		if char_mod != null:
			char_mod.stunned_weight = 1.0 if (hs == HookState.STUNNED or hs == HookState.OVERHEAT) else 0.0
			char_mod.pull_weight = 1.0 if (hs == HookState.TUG_OF_WAR or hs == HookState.REELING or hs == HookState.TANGLED) else 0.0
			char_mod.crank_phase += (12.0 if hs == HookState.TUG_OF_WAR else 6.0) * delta

		var gmat := st["glow_mat"] as StandardMaterial3D
		if gmat != null:
			if hs == HookState.OVERHEAT or heat > 75.0:
				gmat.emission = Color("#ff3b30")
				gmat.emission_energy_multiplier = 3.2
			else:
				gmat.emission = st["ring_color"] as Color
				gmat.emission_energy_multiplier = 1.4

		var cable := st["cable_mesh"] as MeshInstance3D
		var hook := st["hook_node"] as Node3D
		var show_hook: bool = (hs == HookState.EXTENDING or hs == HookState.REELING or hs == HookState.TUG_OF_WAR or hs == HookState.TANGLED)
		if cable != null and hook != null:
			cable.visible = show_hook
			hook.visible = show_hook
			if show_hook:
				var start_p := _get_nozzle_world(st)
				var end_p: Vector3 = st["hook_pos"] as Vector3
				var mid := (start_p + end_p) * 0.5
				var span := end_p - start_p
				var length: float = maxf(0.15, span.length())
				cable.position = mid
				var dir_n := span.normalized()
				var q := Quaternion(Vector3.UP, dir_n)
				cable.basis = Basis(q).scaled_local(Vector3(1.0, length, 1.0))
				hook.position = end_p
				hook.look_at(start_p, Vector3.UP)
				var cmat := st["cable_mat"] as StandardMaterial3D
				if cmat != null:
					cmat.emission_energy_multiplier = 2.6 if hs == HookState.TUG_OF_WAR else (2.2 if hs == HookState.TANGLED else 0.2)

	for i in range(_fx_bursts.size() - 1, -1, -1):
		var fx: Dictionary = _fx_bursts[i]
		fx["life"] = float(fx["life"]) - delta
		var fnode := fx.get("node") as Node3D
		if float(fx["life"]) <= 0.0 or fnode == null or not is_instance_valid(fnode):
			if fnode != null and is_instance_valid(fnode):
				fnode.queue_free()
			_fx_bursts.remove_at(i)
		else:
			var t_rat: float = 1.0 - (float(fx["life"]) / float(fx["max_life"]))
			fnode.scale = Vector3.ONE * (0.65 + t_rat * 1.45)
			fnode.rotation.y += float(fx["spin"]) * delta


func _update_hud(delta: float) -> void:
	if _timer_lbl != null:
		var secs: int = ceili(maxf(0.0, _time_left))
		@warning_ignore("integer_division")
		var mm: int = secs / 60
		var ss: int = secs % 60
		_timer_lbl.text = "%d:%02d" % [mm, ss]

	if _banner_lbl != null:
		if _countdown_left > 0.05:
			_banner_lbl.visible = true
			_banner_lbl.text = str(ceili(_countdown_left))
		elif _ended:
			_banner_lbl.visible = true
			_banner_lbl.text = "熔炉结算!"
		else:
			_banner_lbl.visible = false

	if _heat_bar != null and _stations.has(_local_pid):
		_heat_bar.value = clampf(float((_stations[_local_pid] as Dictionary)["heat"]), 0.0, 100.0)

	# 刷新顶部排名分数条与各站台气泡
	var ranked: Array = _scores.keys()
	ranked.sort_custom(func(a, b): return int(_scores[a]) > int(_scores[b]))
	for idx in range(ranked.size()):
		var pid: int = int(ranked[idx])
		if _score_chips.has(pid) and _stations.has(pid):
			var st: Dictionary = _stations[pid]
			var chip: Dictionary = _score_chips[pid]
			var panel := chip["panel"] as Control
			var lbl := chip["label"] as Label
			_scoreboard_box.move_child(panel, idx)
			lbl.text = "P%d %d" % [int(st["slot"]) + 1, int(_scores.get(pid, 0))]

		if _station_bubbles.has(pid) and _stations.has(pid) and _cam != null:
			var st: Dictionary = _stations[pid]
			var b: Dictionary = _station_bubbles[pid]
			var bp := b["panel"] as Control
			var bl := b["label"] as Label
			var anchor: Vector3 = (st["base_pos"] as Vector3) + Vector3(0.0, 2.35, 0.0)
			if _cam.is_position_behind(anchor):
				bp.visible = false
				continue
			var sp: Vector2 = _cam.unproject_position(anchor)
			var vp_size: Vector2 = get_viewport().get_visible_rect().size
			var bpos: Vector2 = sp - bp.size * 0.5
			bpos.x = clampf(bpos.x, 8.0, maxf(8.0, vp_size.x - bp.size.x - 8.0))
			bpos.y = clampf(bpos.y, 96.0, maxf(96.0, vp_size.y - 72.0))
			bp.visible = true
			bp.position = bpos
			var hs: int = int(st["state"])
			var over_txt: String = str(st.get("bubble_override", ""))
			if not over_txt.is_empty():
				bl.text = "P%d %s" % [int(st["slot"]) + 1, over_txt]
			elif hs == HookState.TUG_OF_WAR:
				bl.text = "P%d MASH SPACE!" % (int(st["slot"]) + 1)
			elif hs == HookState.OVERHEAT:
				bl.text = "P%d OVERHEAT!!" % (int(st["slot"]) + 1)
			elif hs == HookState.TANGLED:
				bl.text = "P%d TANGLED!" % (int(st["slot"]) + 1)
			elif hs == HookState.STUNNED:
				bl.text = "P%d STUNNED!" % (int(st["slot"]) + 1)
			else:
				bl.text = "P%d %dpts" % [int(st["slot"]) + 1, int(_scores.get(pid, 0))]

	# 刷新 3D 飘字
	for i in range(_popups.size() - 1, -1, -1):
		var pop: Dictionary = _popups[i]
		pop["life"] = float(pop["life"]) - delta
		var lbl := pop.get("label") as Label
		if float(pop["life"]) <= 0.0 or lbl == null or not is_instance_valid(lbl):
			if lbl != null and is_instance_valid(lbl):
				lbl.queue_free()
			_popups.remove_at(i)
			continue
		var wp: Vector3 = pop["world_pos"] as Vector3
		wp.y += float(pop["rise"]) * delta
		pop["world_pos"] = wp
		if _cam != null and not _cam.is_position_behind(wp):
			lbl.visible = true
			var sp: Vector2 = _cam.unproject_position(wp)
			lbl.position = sp - Vector2(60.0, 14.0)
			lbl.modulate.a = clampf(float(pop["life"]) / float(pop["max_life"]), 0.0, 1.0)
		else:
			lbl.visible = false
