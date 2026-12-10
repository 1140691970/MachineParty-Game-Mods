extends Node3D

## 《熔炉拔河 / Furnace Tug-of-War》（furnace-tug）— 2–12人环形工业熔炉废料坑绞盘拔河混战（单文件自包含）
##
## 视觉风格：
##   - 严格对齐《机械狂欢 / Machine Party》官方重工业铸造厂美术体系：
##     ACES 色调映射 + SSAO 接触阴影 + 暖炉冷钢三点布光 + 世界空间三平面官方工业贴图（砖窑、花纹钢板、
##     工业格栅、重锈铁皮、铆接管道、控制台面板、油渍与焦痕贴花）+ 官方 3D 排风扇/壁灯/吊灯/机柜/托盘道具。
##   - 中央下沉式漩涡熔渣池采用实时 GLSL Voronoi 龟裂玄武岩壳与熔融岩浆漩涡着色器，辅以熔渣倾倒槽、
##     浮渣碎块、动态上升火星与北墙 3D 工业 CRT 倒计时大屏。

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
# 《机械狂欢》官方资产路径（均已验证真实存在于 Machine Party.pck）
# ---------------------------------------------------------------------------
const MP_TEX_FLOOR := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba floor5.png"
const MP_TEX_GRATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba grate.png"
const MP_TEX_SIDING := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba siding.png"
const MP_TEX_WALL := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba walls1.png"
const MP_TEX_BRICK := "res://minigames/burn_recycle/models/burn recycle visuals6/burn recycle visuals6_burn and recycle brick wall bake.png"
const MP_TEX_CONSOLE := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_chisel gauntlet control panel1.png"
const MP_TEX_TREADPLATE := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_threadplate albedo.png"
const MP_TEX_BARREL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_barrel.jpg"
const MP_TEX_PLASTER_NORMAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_plaster damaged normal.png"
const MP_TEX_HEAVY_RUST := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust2.png"
const MP_TEX_RUST_PAINTED := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust painted2.png"
const MP_TEX_DARK_METAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_shotgun device metal darkened3.png"
const MP_TEX_METAL_PLATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_metal plate1.png"
const MP_TEX_PIPES := "res://minigames/forklift_certified/models/forklift certified visuals1/forklift certified visuals1_fc pipes2.png"
const MP_TEX_DECAL_STAIN := "res://textures/decal stain masked1.png"
const MP_TEX_DECAL_SCORCH := "res://textures/decals/explosion_mark.png"

const MP_GLB_WALL_LAMP := "res://models/elevator light2/elevator light2.glb"
const MP_GLB_FAN := "res://minigames/smoke_break/models/smoke break fan1/smoke break fan1.glb"
const MP_GLB_LIGHT_FIXTURE := "res://minigames/exploding_collar_race/models/collar race light fixture1/collar race light fixture1.glb"
const MP_GLB_SERVER_RACK := "res://minigames/intermission_new/models/intermission server rack temp1/intermission server rack temp1.glb"
const MP_GLB_PALLET := "res://minigames/chisel_gauntlet_multiplayer/models/chisel game pallet1/chisel game pallet1.glb"
const MP_GLB_DEBRIS := "res://minigames/junk_platform/models/junk platform debris1/junk platform debris1.glb"

const MP_FONT := "res://fonts/Terminal F4.ttf"
const MP_IDLE := "res://animations/standing_idle_dynamic.res"

const MP_AMB_FOUNDRY := "res://audio/ambience/industrial-machine-cycle_loop.ogg"
const MP_SFX_SHOVE := "res://audio/unique/disco dodge/dd shove.ogg"
const MP_SFX_FIRE := "res://audio/sfx/click4.ogg"
const MP_SFX_LATCH := "res://audio/sfx/manufacture_gun_pickup_gear.ogg"
const MP_SFX_SCORE := "res://audio/sfx/ding.wav"
const MP_SFX_BUZZ := "res://audio/sfx/buzz.wav"
const MP_SFX_EXPLODE := "res://audio/sfx/explosion.wav"
const MP_SFX_CLASH := "res://audio/sfx/countdown_mechanism2.ogg"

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
var _lava_shader_mat: ShaderMaterial = null
var _pour_shader_mat: ShaderMaterial = null
var _hazard_tex: Texture2D = null
var _cjk_font: Font = null

var _exhaust_fans: Array = []
var _flicker_lamp_mat: StandardMaterial3D = null
var _crt_timer_lbl: Label3D = null
var _crt_status_lbl: Label3D = null
var _embers: Array = []             # [{node, r, ang, y, spd, rise, wobble}]
var _smoke_puffs: Array = []        # [{node, vel, life, max_life, grow}]
var _blast_flashes: Array = []      # [{light, life, max_life, base_energy}]

var _mat_cache: Dictionary = {}
var _res_cache: Dictionary = {}
var _mp_pck_ready: int = -1
var _mp_char_scene_cache: PackedScene = null

var _amb_player: AudioStreamPlayer = null
var _sfx_pop: AudioStreamPlayer = null
var _sfx_fire: AudioStreamPlayer = null
var _sfx_latch: AudioStreamPlayer = null
var _sfx_score: AudioStreamPlayer = null
var _sfx_buzz: AudioStreamPlayer = null
var _sfx_explode: AudioStreamPlayer = null
var _sfx_clash: AudioStreamPlayer = null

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
var _input_send_accum: float = 0.0
var _fx_ring_mesh: TorusMesh = null
var _fx_spark_mesh_big: BoxMesh = null
var _fx_spark_mesh_small: BoxMesh = null
var _fx_smoke_mesh: SphereMesh = null
var _fx_smoke_mat: StandardMaterial3D = null
var _fx_ring_mat_cache: Dictionary = {}
var _fx_spark_mat_cache: Dictionary = {}
var _shake_trauma: float = 0.0
var _cam_base_pos: Vector3 = Vector3(0.0, 25.4, 22.8)
var _cam_look_target: Vector3 = Vector3(0.0, -0.25, -1.15)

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
var _heat_fill_sb: StyleBoxFlat = null
var _heat_hint_lbl: Label = null
var _banner_lbl: Label = null
var _popups: Array = []             # [{label, world_pos, life, max_life, rise}]
var _fx_bursts: Array = []          # [{root, ring, sparks, life, max_life}]


func _ready() -> void:
	_build_environment()
	_build_hud()


func _exit_tree() -> void:
	_actors.clear()
	_stations.clear()
	_items.clear()
	_embers.clear()
	_smoke_puffs.clear()
	_blast_flashes.clear()
	_exhaust_fans.clear()
	_fx_ring_mat_cache.clear()
	_fx_spark_mat_cache.clear()
	_fx_smoke_mat = null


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


func _get_cjk_terminal_font() -> Font:
	if _cjk_font != null:
		return _cjk_font
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray([
		"Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC",
		"Microsoft JhengHei", "PingFang TC", "Heiti SC", "Arial",
	])
	var raw = _mp_opt(MP_FONT)
	if raw is Font:
		var fv := FontVariation.new()
		fv.base_font = raw as Font
		fv.fallbacks = [sys]
		_cjk_font = fv
		return _cjk_font
	_cjk_font = sys
	return _cjk_font


func _strip_prop_collisions(node: Node) -> void:
	for raw_c in node.get_children():
		var c: Node = raw_c as Node
		if c is CollisionObject3D or c is CollisionShape3D:
			node.remove_child(c)
			c.free()
		else:
			_strip_prop_collisions(c)


# ---------------------------------------------------------------------------
# 材质、程序化工业贴图 & 几何快捷构建（《机械狂欢》官方重工业写实质感）
# ---------------------------------------------------------------------------
func _pbr_mat(col: Color, rough: float = 0.65, metal: float = 0.35, emit: Color = Color.BLACK, emit_e: float = 0.0, unshaded: bool = false, alpha: bool = false) -> StandardMaterial3D:
	var key := "pbr_%s_%.2f_%.2f_%s_%.2f_%s_%s" % [col.to_html(), rough, metal, emit.to_html(), emit_e, str(unshaded), str(alpha)]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emit_e > 0.01:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	_mat_cache[key] = m
	return m


func _tex_mat(
	tex_path: String,
	tint: Color,
	rough: float = 0.68,
	metal: float = 0.35,
	uv_scale: Vector3 = Vector3(0.32, 0.32, 0.32),
	triplanar: bool = true,
	normal_path: String = "",
	normal_scale: float = 0.65,
	nearest: bool = true
) -> StandardMaterial3D:
	var key := "tex_%s_%s_%.2f_%.2f_%s_%s_%s_%.2f_%s" % [
		tex_path, tint.to_html(), rough, metal, str(uv_scale), str(triplanar), normal_path, normal_scale, str(nearest)
	]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.roughness = rough
	m.metallic = metal
	var t = _mp_opt(tex_path)
	if t is Texture2D:
		m.albedo_texture = t as Texture2D
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if nearest else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.uv1_scale = uv_scale
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
	if not normal_path.is_empty():
		var nt = _mp_opt(normal_path)
		if nt is Texture2D:
			m.normal_enabled = true
			m.normal_texture = nt as Texture2D
			m.normal_scale = normal_scale
	_mat_cache[key] = m
	return m


func _get_hazard_stripe_tex() -> Texture2D:
	if _hazard_tex != null:
		return _hazard_tex
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var col_y := Color("#d89a16")
	var col_b := Color("#1c1f24")
	var col_scuff := Color("#54453a")
	for y in range(size):
		for x in range(size):
			var diag: int = (x + y) % 32
			var base: Color = col_y if diag < 16 else col_b
			# 工业做旧漆面微噪与边缘划痕
			var h: float = fposmod(sin(float(x) * 12.9898 + float(y) * 78.233) * 43758.5453, 1.0)
			var grime: float = 0.0
			if h > 0.88:
				grime = (h - 0.88) * 3.8
			elif y < 5 or y > size - 6:
				grime = 0.35 + h * 0.25
			var c: Color = base.lerp(col_scuff, clampf(grime, 0.0, 0.62))
			c = c.darkened(0.08 * h)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	_hazard_tex = ImageTexture.create_from_image(img)
	return _hazard_tex


func _hazard_mat(uv_scale: Vector3 = Vector3(0.75, 0.75, 0.75), triplanar: bool = true) -> StandardMaterial3D:
	var key := "hazard_%s_%s" % [str(uv_scale), str(triplanar)]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_texture = _get_hazard_stripe_tex()
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.roughness = 0.62
	m.metallic = 0.24
	m.uv1_scale = uv_scale
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
	_mat_cache[key] = m
	return m


func _create_furnace_lava_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;

uniform float u_time = 0.0;
uniform float u_pit_radius = 10.4;

varying vec3 v_local_pos;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453123);
}

float voronoi_edge(vec2 x, float t) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	float md1 = 8.0;
	float md2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash2(n + g);
			o = 0.5 + 0.40 * sin(t * 0.55 + 6.2831 * o);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md1) {
				md2 = md1;
				md1 = d;
			} else if (d < md2) {
				md2 = d;
			}
		}
	}
	return sqrt(md2) - sqrt(md1);
}

void vertex() {
	v_local_pos = VERTEX;
	float r = length(VERTEX.xz);
	float ang = atan(VERTEX.z, VERTEX.x);
	float swell = sin(r * 0.85 - u_time * 1.45) * cos(ang * 3.0 + u_time * 0.75);
	VERTEX.y += swell * 0.085;
}

void fragment() {
	vec2 p = v_local_pos.xz;
	float r = length(p);
	float rn = clamp(r / max(u_pit_radius, 0.1), 0.0, 1.0);
	float ang = atan(p.y, p.x);

	// 差速漩涡扭曲：靠近中心旋转更快
	float swirl_ang = ang + u_time * (0.20 + (1.0 - rn) * 0.34) + (1.0 - rn) * 1.45;
	vec2 sp = vec2(cos(swirl_ang), sin(swirl_ang)) * r;

	float c1 = voronoi_edge(sp * 0.46, u_time * 0.75);
	float c2 = voronoi_edge(sp * 1.08 + vec2(3.7, -2.1), u_time * 1.15);

	float primary_crack = smoothstep(0.24, 0.018, c1);
	float fine_crack = smoothstep(0.16, 0.015, c2) * 0.48;
	float core_boost = smoothstep(0.36, 0.0, rn) * 0.65;
	float rim_vent = smoothstep(0.84, 1.0, rn) * (0.28 + 0.22 * sin(ang * 12.0));
	float pulse = 0.06 * sin(u_time * 2.4 + r * 0.75);

	float heat = clamp(primary_crack * 0.86 + fine_crack + core_boost + rim_vent + pulse, 0.0, 1.15);

	vec3 basalt = vec3(0.055, 0.040, 0.036);
	vec3 dark_slag = vec3(0.13, 0.065, 0.042);
	vec3 red_magma = vec3(0.76, 0.14, 0.018);
	vec3 bright_amber = vec3(1.00, 0.48, 0.055);
	vec3 white_core = vec3(1.00, 0.88, 0.48);

	vec3 col = mix(basalt, dark_slag, smoothstep(0.05, 0.28, heat));
	col = mix(col, red_magma, smoothstep(0.26, 0.56, heat));
	col = mix(col, bright_amber, smoothstep(0.56, 0.86, heat));
	col = mix(col, white_core, smoothstep(0.88, 1.12, heat));

	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.28, smoothstep(0.24, 0.85, heat));
	METALLIC = mix(0.16, 0.02, smoothstep(0.25, 0.75, heat));
	EMISSION = col * (smoothstep(0.20, 1.05, heat) * 2.15);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("u_pit_radius", PIT_RADIUS)
	return sm


func _create_molten_pour_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;

uniform float u_time = 0.0;

void fragment() {
	vec2 uv = UV;
	float flow = sin(uv.y * 16.0 - u_time * 7.5 + sin(uv.x * 10.0) * 1.4) * 0.5 + 0.5;
	float core = 1.0 - abs(uv.x * 2.0 - 1.0);
	float intensity = clamp(core * 0.85 + flow * 0.35, 0.0, 1.0);
	vec3 col = mix(vec3(0.85, 0.20, 0.02), vec3(1.0, 0.78, 0.22), intensity);
	ALBEDO = col;
	ROUGHNESS = 0.25;
	EMISSION = col * (1.8 + intensity * 1.4);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	return sm


func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, segs: int = 16, cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_torus(parent: Node3D, inner_r: float, outer_r: float, pos: Vector3, mat: Material, rings: int = 36, ring_segs: int = 10, cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner_r
	tm.outer_radius = outer_r
	tm.rings = rings
	tm.ring_segments = ring_segs
	mi.mesh = tm
	mi.position = pos
	mi.material_override = mat
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_annulus(parent: Node3D, r_in: float, r_out: float, height: float, top_y: float, mat: Material, segs: int = 48, cast_shadow: bool = true) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y_top: float = top_y
	var y_bot: float = top_y - height
	for i in range(segs):
		var a0: float = float(i) * TAU / float(segs)
		var a1: float = float(i + 1) * TAU / float(segs)
		var c0: float = cos(a0)
		var s0: float = sin(a0)
		var c1: float = cos(a1)
		var s1: float = sin(a1)
		var u0: float = float(i) / float(segs) * 6.0
		var u1: float = float(i + 1) / float(segs) * 6.0

		var ti0 := Vector3(c0 * r_in, y_top, s0 * r_in)
		var to0 := Vector3(c0 * r_out, y_top, s0 * r_out)
		var to1 := Vector3(c1 * r_out, y_top, s1 * r_out)
		var ti1 := Vector3(c1 * r_in, y_top, s1 * r_in)
		var bi0 := Vector3(c0 * r_in, y_bot, s0 * r_in)
		var bo0 := Vector3(c0 * r_out, y_bot, s0 * r_out)
		var bo1 := Vector3(c1 * r_out, y_bot, s1 * r_out)
		var bi1 := Vector3(c1 * r_in, y_bot, s1 * r_in)

		# 顶面 (+Y, CW when viewed from +Y)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(ti0)
		st.set_uv(Vector2(u0, 1.0)); st.add_vertex(to0)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(to1)
		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(ti0)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(to1)
		st.set_uv(Vector2(u1, 0.0)); st.add_vertex(ti1)

		# 外柱面 (outward normal)
		var no0 := Vector3(c0, 0.0, s0)
		var no1 := Vector3(c1, 0.0, s1)
		st.set_normal(no1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(to1)
		st.set_normal(no0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(to0)
		st.set_normal(no0); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(bo0)
		st.set_normal(no1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(to1)
		st.set_normal(no0); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(bo0)
		st.set_normal(no1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(bo1)

		# 内柱面 (inward normal)
		var ni0 := Vector3(-c0, 0.0, -s0)
		var ni1 := Vector3(-c1, 0.0, -s1)
		st.set_normal(ni0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(ti0)
		st.set_normal(ni1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(ti1)
		st.set_normal(ni1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(bi1)
		st.set_normal(ni0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(ti0)
		st.set_normal(ni1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(bi1)
		st.set_normal(ni0); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(bi0)

	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_decal(parent: Node3D, tex_path: String, pos: Vector3, sz: Vector3, modulate: Color, rot_y: float = 0.0) -> void:
	var t = _mp_opt(tex_path)
	if not (t is Texture2D):
		return
	var d := Decal.new()
	d.texture_albedo = t as Texture2D
	d.size = sz
	d.modulate = modulate
	d.upper_fade = 0.25
	d.lower_fade = 0.25
	d.position = pos
	d.rotation.y = rot_y
	parent.add_child(d)


func _add_ibeam_column(parent: Node3D, height: float, pos: Vector3, yaw: float, steel_mat: Material, rust_mat: Material) -> Node3D:
	var col := Node3D.new()
	col.position = pos
	col.rotation.y = yaw
	parent.add_child(col)
	# 工字钢腹板 + 前后翼缘 + 底座铆接加强板
	_add_box(col, Vector3(0.24, height, 0.84), Vector3(0.0, height * 0.5, 0.0), steel_mat)
	_add_box(col, Vector3(0.82, height, 0.16), Vector3(0.0, height * 0.5, 0.44), steel_mat)
	_add_box(col, Vector3(0.82, height, 0.16), Vector3(0.0, height * 0.5, -0.44), steel_mat)
	_add_box(col, Vector3(1.12, 0.45, 1.18), Vector3(0.0, 0.22, 0.0), rust_mat)
	_add_box(col, Vector3(1.06, 0.34, 1.10), Vector3(0.0, height - 0.17, 0.0), rust_mat)
	return col


# ---------------------------------------------------------------------------
# 1. 构建《机械狂欢》官方重工业熔炉铸造厅 & 灯光氛围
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

	# --- 电影级工业熔炉后期与雾效（ACES + SSAO + 暖霾深景雾） ---
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#110c0b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#3a2b25")
	env.ambient_light_energy = 0.64
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.06
	env.ssao_enabled = true
	env.ssao_radius = 1.25
	env.ssao_intensity = 1.45
	env.ssao_power = 1.5
	env.fog_enabled = true
	env.fog_light_color = Color("#241510")
	env.fog_density = 0.0075
	env.glow_enabled = true
	env.glow_intensity = 0.36
	env.glow_bloom = 0.14
	env.glow_hdr_threshold = 1.08
	var we := WorldEnvironment.new()
	we.environment = env
	_arena_root.add_child(we)

	# --- 暖炉主光 + 冷钢轮廓辅光 + 动态熔池底光 + 北墙洗墙暖灯 ---
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-54.0, 26.0, 0.0)
	sun.light_energy = 1.32
	sun.light_color = Color("#ffe5c6")
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_bias = 0.08
	sun.shadow_normal_bias = 1.65
	sun.shadow_blur = 1.4
	sun.directional_shadow_max_distance = 56.0
	_arena_root.add_child(sun)

	var rim_light := DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-34.0, -148.0, 0.0)
	rim_light.light_energy = 0.52
	rim_light.light_color = Color("#74a6dc")
	_arena_root.add_child(rim_light)

	_pit_light = OmniLight3D.new()
	_pit_light.position = Vector3(0.0, 1.35, 0.0)
	_pit_light.omni_range = 25.0
	_pit_light.omni_attenuation = 1.15
	_pit_light.light_energy = 4.2
	_pit_light.light_color = Color("#ff781c")
	_arena_root.add_child(_pit_light)

	for wl_x in [-11.5, 0.0, 11.5]:
		var wall_wash := OmniLight3D.new()
		wall_wash.position = Vector3(float(wl_x), 6.2, -14.8)
		wall_wash.omni_range = 22.0
		wall_wash.light_energy = 2.6 if absf(float(wl_x)) > 1.0 else 2.2
		wall_wash.light_color = Color("#ff9d42")
		_arena_root.add_child(wall_wash)

	_cam = Camera3D.new()
	_cam.fov = 43.0
	_cam.far = 160.0
	_cam.position = _cam_base_pos
	_arena_root.add_child(_cam)
	_cam.look_at(_cam_look_target, Vector3.UP)
	_cam.current = true

	# --- 官方三平面重工业 PBR 材质库 ---
	var concrete_mat := _tex_mat(MP_TEX_FLOOR, Color("#85898e"), 0.80, 0.18, Vector3(0.24, 0.24, 0.24), true, MP_TEX_PLASTER_NORMAL, 0.42)
	var tread_mat := _tex_mat(MP_TEX_TREADPLATE, Color("#737a82"), 0.50, 0.68, Vector3(0.45, 0.45, 0.45), true)
	var grate_mat := _tex_mat(MP_TEX_GRATE, Color("#60676f"), 0.55, 0.72, Vector3(0.55, 0.55, 0.55), true)
	var plate_mat := _tex_mat(MP_TEX_METAL_PLATE, Color("#67707a"), 0.54, 0.65, Vector3(0.36, 0.36, 0.36), true)
	var brick_mat := _tex_mat(MP_TEX_BRICK, Color("#968074"), 0.86, 0.08, Vector3(0.22, 0.22, 0.22), true, MP_TEX_PLASTER_NORMAL, 0.65)
	var rust_mat := _tex_mat(MP_TEX_HEAVY_RUST, Color("#8a6856"), 0.74, 0.48, Vector3(0.35, 0.35, 0.35), true)
	var rust_paint_mat := _tex_mat(MP_TEX_RUST_PAINTED, Color("#7e7066"), 0.68, 0.52, Vector3(0.34, 0.34, 0.34), true)
	var dark_steel_mat := _tex_mat(MP_TEX_DARK_METAL, Color("#494f58"), 0.48, 0.76, Vector3(0.32, 0.32, 0.32), true)
	var pipe_mat := _tex_mat(MP_TEX_PIPES, Color("#8c7361"), 0.56, 0.62, Vector3(0.35, 0.35, 0.35), true)
	var siding_mat := _tex_mat(MP_TEX_SIDING, Color("#5c6168"), 0.64, 0.58, Vector3(0.26, 0.26, 0.26), true)
	var hazard_curb_mat := _hazard_mat(Vector3(0.70, 0.70, 0.70), true)
	var vent_glow_mat := _pbr_mat(Color("#ff7418"), 0.30, 0.05, Color("#ff6a10"), 2.4)
	var sub_glow_mat := _pbr_mat(Color("#7a2208"), 0.60, 0.10, Color("#e84c0c"), 1.35)
	var rail_yellow_mat := _pbr_mat(Color("#c98f18"), 0.54, 0.36)

	# =========================================================================
	# A. 熔融漩涡中心池（GLSL Voronoi 龟裂玄武岩 + 中央排渣格栅 + 浮渣礁石）
	# =========================================================================
	_lava_shader_mat = _create_furnace_lava_shader()
	var lava_mesh := PlaneMesh.new()
	lava_mesh.size = Vector2((PIT_RADIUS + 0.9) * 2.0, (PIT_RADIUS + 0.9) * 2.0)
	lava_mesh.subdivide_width = 40
	lava_mesh.subdivide_depth = 40
	var lava_mi := MeshInstance3D.new()
	lava_mi.name = "MoltenSlagSurface"
	lava_mi.mesh = lava_mesh
	lava_mi.position = Vector3(0.0, PIT_FLOOR_Y, 0.0)
	lava_mi.material_override = _lava_shader_mat
	lava_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arena_root.add_child(lava_mi)

	# 中央沉底工业排渣炉芯（暗铁格栅辐射辐条 + 中心高热泄压环）
	_add_torus(_pit_swirl_root, 1.45, 1.88, Vector3(0.0, PIT_FLOOR_Y + 0.08, 0.0), dark_steel_mat, 28, 8, false)
	for sp_i in range(6):
		var sp_ang: float = float(sp_i) * TAU / 6.0
		var spoke := _add_box(_pit_swirl_root, Vector3(0.24, 0.14, 3.2), Vector3(cos(sp_ang) * 0.0, PIT_FLOOR_Y + 0.07, sin(sp_ang) * 0.0), dark_steel_mat, false)
		spoke.rotation.y = sp_ang

	# 池内缓慢随漩涡漂浮的焦黑浮渣块与官方废料碎片
	var debris_packed = _mp_opt(MP_GLB_DEBRIS)
	var slag_rock_mat := _tex_mat(MP_TEX_HEAVY_RUST, Color("#2b1c17"), 0.90, 0.25, Vector3(0.6, 0.6, 0.6), true)
	for ri in range(8):
		var ra: float = float(ri) * TAU / 8.0 + 0.35
		var rr: float = 7.9 + (0.85 if ri % 2 == 0 else -0.65)
		var rpos := Vector3(cos(ra) * rr, PIT_FLOOR_Y + 0.06, sin(ra) * rr)
		var raft := _add_box(_pit_swirl_root, Vector3(1.15, 0.24, 0.82), rpos, slag_rock_mat, false)
		raft.rotation = Vector3(0.08 * sin(ra), -ra + 0.4, 0.06 * cos(ra))
		if debris_packed is PackedScene and ri % 2 == 0:
			var dinst: Node3D = (debris_packed as PackedScene).instantiate() as Node3D
			_strip_prop_collisions(dinst)
			dinst.position = rpos + Vector3(0.0, 0.14, 0.0)
			dinst.rotation.y = ra * 1.7
			dinst.scale = Vector3(0.26, 0.26, 0.26)
			_pit_swirl_root.add_child(dinst)

	# 动态上升熔炉火星微粒池
	var ember_mat := _pbr_mat(Color("#ffba42"), 0.2, 0.0, Color("#ff7e18"), 3.6, true)
	var ember_mesh := BoxMesh.new()
	ember_mesh.size = Vector3(0.10, 0.18, 0.10)
	for ei in range(34):
		var emi := MeshInstance3D.new()
		emi.mesh = ember_mesh
		emi.material_override = ember_mat
		emi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arena_root.add_child(emi)
		_embers.append({
			"node": emi,
			"r": randf_range(0.8, PIT_RADIUS - 0.5),
			"ang": randf_range(0.0, TAU),
			"y": randf_range(PIT_FLOOR_Y + 0.3, 6.2),
			"spd": randf_range(0.18, 0.46),
			"rise": randf_range(0.75, 1.85),
			"wobble": randf_range(0.0, TAU),
		})

	# =========================================================================
	# B. 下沉坩埚炉壁（耐火砖 + 散热导流筋 + 发光风口 + 斜纹警示钢唇）
	#    与三层同心工业甲板（花纹钢板内圈 + 透光格栅沟槽 + 磨损混凝土外环）
	# =========================================================================
	# 格栅沟槽下方微弱橘红暗光衬底
	_add_annulus(_arena_root, 12.70, 14.00, 0.14, -0.34, sub_glow_mat, 48, false)
	# 下方整体承重钢构底盘（无悬浮缝隙）
	_add_cyl(_arena_root, 27.5, 27.5, 0.5, Vector3(0.0, -2.35, 0.0), dark_steel_mat, 40, false)

	# 一体化无缝同心环形结构（彻底消除多段方块共面 Z-fighting 与阴影闪烁！）
	# 1) 坩埚内炉壁（耐火砖整环）+ 底部耐热铸铁护脚
	_add_annulus(_arena_root, PIT_RADIUS + 0.02, PIT_RADIUS + 1.02, 1.88, -0.02, brick_mat, 48, true)
	_add_annulus(_arena_root, PIT_RADIUS - 0.10, PIT_RADIUS + 0.08, 0.36, PIT_FLOOR_Y + 0.32, dark_steel_mat, 48, false)
	# 2) 熔池顶部斜纹警示钢唇 + 外侧倒角压条（高低错层，无共面重叠）
	_add_annulus(_arena_root, PIT_RADIUS - 0.06, PIT_RADIUS + 0.66, 0.24, 0.16, hazard_curb_mat, 48, true)
	_add_annulus(_arena_root, PIT_RADIUS + 0.66, PIT_RADIUS + 0.96, 0.20, 0.10, dark_steel_mat, 48, true)
	# 3) 三层同心操作甲板（严格错开高度与半径，零重叠）：
	#    内圈花纹钢板 (Y=-0.01) / 中圈下沉格栅 (Y=-0.04) / 外圈工业混凝土 (Y=0.00)
	_add_annulus(_arena_root, PIT_RADIUS + 0.94, 12.82, 0.42, -0.01, tread_mat, 48, false)
	_add_annulus(_arena_root, 12.80, 13.94, 0.28, -0.04, grate_mat, 48, false)
	_add_annulus(_arena_root, 13.92, 19.15, 0.46, 0.00, concrete_mat, 48, false)
	# 4) 外圈工业钢制地脚边沿（整环无缝）
	_add_annulus(_arena_root, 17.42, 17.92, 0.28, 0.28, dark_steel_mat, 48, true)

	# 炉壁风口、铸铁竖肋与工位径向伸缩缝（彼此独立不重叠）
	var rim_segs := 24
	for i in range(rim_segs):
		var a: float = float(i) * TAU / float(rim_segs)
		var ca: float = cos(a)
		var sa: float = sin(a)
		if i % 2 == 0:
			var vent := _add_box(_arena_root, Vector3(0.16, 0.58, 1.28), Vector3(ca * (PIT_RADIUS - 0.04), -0.78, sa * (PIT_RADIUS - 0.04)), vent_glow_mat, false)
			vent.rotation.y = -a
			for bi in [-0.38, 0.0, 0.38]:
				var bar := _add_box(vent, Vector3(0.12, 0.64, 0.09), Vector3(-0.08, 0.0, float(bi)), dark_steel_mat, false)
				bar.name = "VentBar"
			# 12 个工位之间的径向铆接伸缩缝钢条（略高于地面，避免共面闪烁）
			var seam := _add_box(_arena_root, Vector3(3.35, 0.04, 0.14), Vector3(ca * 15.65, 0.022, sa * 15.65), dark_steel_mat, false)
			seam.rotation.y = -a
		else:
			var rib := _add_box(_arena_root, Vector3(0.32, 1.68, 0.30), Vector3(ca * (PIT_RADIUS + 0.02), -0.82, sa * (PIT_RADIUS + 0.02)), dark_steel_mat, false)
			rib.rotation.y = -a

	# 地表工业污渍与焦痕贴花（消除干净 CG 塑料感）
	for di in range(12):
		var da: float = float(di) * TAU / 12.0 + 0.22
		_add_decal(
			_arena_root,
			MP_TEX_DECAL_SCORCH if (di % 2 == 0) else MP_TEX_DECAL_STAIN,
			Vector3(cos(da) * 11.55, 0.04, sin(da) * 11.55),
			Vector3(2.4, 0.5, 2.4),
			Color(0.28, 0.24, 0.22, 0.62),
			da * 1.9
		)
		if di % 3 == 0:
			_add_decal(
				_arena_root,
				MP_TEX_DECAL_STAIN,
				Vector3(cos(da + 0.18) * 14.8, 0.04, sin(da + 0.18) * 14.8),
				Vector3(3.1, 0.5, 3.1),
				Color(0.22, 0.20, 0.18, 0.48),
				-da
			)

	# =========================================================================
	# C. 宏伟重工业铸造大厅背景围合（北/东/西半环砖窑大厅，南向保持镜头通透）
	# =========================================================================
	var hall_r := 18.6
	var wall_h := 11.2
	var fan_packed = _mp_opt(MP_GLB_FAN)
	var lamp_packed = _mp_opt(MP_GLB_WALL_LAMP)
	var fixture_packed = _mp_opt(MP_GLB_LIGHT_FIXTURE)
	var rack_packed = _mp_opt(MP_GLB_SERVER_RACK)
	var pallet_packed = _mp_opt(MP_GLB_PALLET)

	var lamp_mat := _pbr_mat(Color("#ffbc5c"), 0.15, 0.10, Color("#ffa030"), 2.1)
	_flicker_lamp_mat = _pbr_mat(Color("#ffbc5c"), 0.15, 0.10, Color("#ffa030"), 2.1)

	# 16 段环形外墙架构：上半弧（北/东北/西北/东西侧）建完整 11m 铸造砖墙 + 工业走道；
	# 下半弧（南侧靠镜头）仅建低矮护栏与脚踢板，绝不遮挡视角！
	var bay_count := 16
	var half_step: float = PI / float(bay_count)
	var chord_rail: float = 2.0 * 17.32 * sin(half_step) - 0.10
	var chord_wall: float = 2.0 * hall_r * sin(half_step) - 0.12
	var chord_dado: float = 2.0 * (hall_r - 0.14) * sin(half_step) - 0.22
	var chord_pipe: float = 2.0 * (hall_r - 0.72) * sin(half_step) - 0.06
	var chord_cw: float = 2.0 * (hall_r - 1.15) * sin(half_step) - 0.14
	for bi in range(bay_count):
		var ang: float = float(bi) * TAU / float(bay_count)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var is_back_arc: bool = (sa < 0.28) # z < ~5.2 属于镜头远端与左右两侧

		if is_back_arc:
			# 工业黄色安全护栏（精确弦长，段间零重叠）
			var rail_top := _add_box(_arena_root, Vector3(0.10, 0.10, chord_rail), Vector3(ca * 17.32, 1.18, sa * 17.32), rail_yellow_mat, false)
			rail_top.rotation.y = -ang
			var rail_mid := _add_box(_arena_root, Vector3(0.08, 0.08, chord_rail), Vector3(ca * 17.32, 0.68, sa * 17.32), rail_yellow_mat, false)
			rail_mid.rotation.y = -ang
			_add_box(_arena_root, Vector3(0.14, 1.24, 0.14), Vector3(ca * 17.32, 0.62, sa * 17.32), dark_steel_mat, false)

			# 高耸耐火砖主墙体 + 下部钢板护墙裙 + 顶部钢檐口（接缝收口于工字钢立柱内，杜绝共面闪烁）
			var wpos := Vector3(ca * hall_r, wall_h * 0.5 - 0.5, sa * hall_r)
			var main_wall := _add_box(_arena_root, Vector3(0.95, wall_h, chord_wall), wpos, brick_mat, false)
			main_wall.rotation.y = -ang
			var dado := _add_box(_arena_root, Vector3(0.24, 2.35, chord_dado), Vector3(ca * (hall_r - 0.56), 1.17, sa * (hall_r - 0.56)), siding_mat, false)
			dado.rotation.y = -ang
			var cornice := _add_box(_arena_root, Vector3(0.95, 0.65, chord_dado), Vector3(ca * (hall_r - 0.52), wall_h - 0.55, sa * (hall_r - 0.52)), dark_steel_mat, false)
			cornice.rotation.y = -ang

			# 重型工字钢立柱（精准包覆墙体接缝）
			var col_ang: float = ang + half_step
			_add_ibeam_column(
				_arena_root,
				wall_h + 0.4,
				Vector3(cos(col_ang) * (hall_r - 0.42), -0.35, sin(col_ang) * (hall_r - 0.42)),
				-col_ang,
				dark_steel_mat,
				rust_mat
			)

			# 二层环形蒸汽管道（双层水平管廊 + 法兰环）
			for py in [3.4, 7.6]:
				var p_seg := _add_cyl(_arena_root, 0.26, 0.26, chord_pipe, Vector3(ca * (hall_r - 0.72), float(py), sa * (hall_r - 0.72)), pipe_mat, 10, false)
				p_seg.rotation = Vector3(PI * 0.5, -ang, 0.0)
				var flg := _add_cyl(_arena_root, 0.36, 0.36, 0.18, Vector3(ca * (hall_r - 0.72), float(py), sa * (hall_r - 0.72)), dark_steel_mat, 10, false)
				flg.rotation = Vector3(PI * 0.5, -ang, 0.0)

			# 二层检修钢走道（仅在最北侧几段，丰富建筑层次）
			if sa < -0.55:
				var catwalk := _add_box(_arena_root, Vector3(1.65, 0.22, chord_cw), Vector3(ca * (hall_r - 1.15), 5.65, sa * (hall_r - 1.15)), grate_mat, false)
				catwalk.rotation.y = -ang
				var cw_rail := _add_box(_arena_root, Vector3(0.08, 0.08, chord_cw - 0.10), Vector3(ca * (hall_r - 1.90), 6.55, sa * (hall_r - 1.90)), rail_yellow_mat, false)
				cw_rail.rotation.y = -ang

			# 官方工业笼式壁灯（elevator light2.glb）挂于隔跨砖墙
			if bi % 2 == 0:
				var lpos := Vector3(ca * (hall_r - 0.65), 4.65, sa * (hall_r - 0.65))
				var use_lmat: StandardMaterial3D = _flicker_lamp_mat if bi == 10 else lamp_mat
				if lamp_packed is PackedScene:
					var linst: Node3D = (lamp_packed as PackedScene).instantiate() as Node3D
					_strip_prop_collisions(linst)
					linst.position = lpos
					linst.rotation.y = atan2(-ca, -sa) + PI * 0.5
					linst.scale = Vector3(0.82, 0.82, 0.82)
					_arena_root.add_child(linst)
					for lc in linst.get_children():
						if lc is MeshInstance3D:
							(lc as MeshInstance3D).set_surface_override_material(0, use_lmat)
				else:
					var lbox := _add_box(_arena_root, Vector3(0.32, 0.42, 0.95), lpos, use_lmat, false)
					lbox.rotation.y = -ang

	# --- 官方大型工业排风扇（3 台嵌装在北/西北/东北砖墙高处，实时旋转） ---
	var fan_angles := [-PI * 0.5 - 0.58, -PI * 0.5, -PI * 0.5 + 0.58]
	for fi in range(fan_angles.size()):
		var fa: float = float(fan_angles[fi])
		var fca: float = cos(fa)
		var fsa: float = sin(fa)
		var fy: float = 4.15 if fi != 1 else 2.65
		var fpos := Vector3(fca * (hall_r - 0.55), fy, fsa * (hall_r - 0.55))
		var shroud := _add_cyl(_arena_root, 1.38, 1.46, 0.52, fpos, dark_steel_mat, 20)
		shroud.rotation = Vector3(PI * 0.5, atan2(-fca, -fsa), 0.0)

		var fan_mount := Node3D.new()
		fan_mount.name = "FoundryExhaustFan_%d" % fi
		fan_mount.position = Vector3(fca * (hall_r - 0.78), fy, fsa * (hall_r - 0.78))
		fan_mount.rotation.y = atan2(-fca, -fsa) + PI
		fan_mount.scale = Vector3(0.95, 0.95, 0.95)
		_arena_root.add_child(fan_mount)

		if fan_packed is PackedScene:
			var finst: Node3D = (fan_packed as PackedScene).instantiate() as Node3D
			_strip_prop_collisions(finst)
			var fmesh := finst.get_node_or_null("fan_002") as MeshInstance3D
			if fmesh != null:
				fmesh.position = Vector3(-0.034, 0.021, 0.0)
			fan_mount.add_child(finst)
			_exhaust_fans.append(finst)
		else:
			var hub := Node3D.new()
			for bi2 in range(4):
				var blade := _add_box(hub, Vector3(2.2, 0.30, 0.08), Vector3.ZERO, rust_mat, false)
				blade.rotation_degrees.z = float(bi2) * 45.0
			fan_mount.add_child(hub)
			_exhaust_fans.append(hub)

	# --- 2 条熔渣倾倒滑槽（从西北/东北高墙向炉坑边缘倾泻炽热铁水） ---
	_pour_shader_mat = _create_molten_pour_shader()
	for side_s in [-1.0, 1.0]:
		var pa: float = -PI * 0.5 + float(side_s) * 0.88
		var pca: float = cos(pa)
		var psa: float = sin(pa)
		var chute_root := Node3D.new()
		chute_root.position = Vector3(pca * 13.8, 3.85, psa * 13.8)
		chute_root.rotation.y = atan2(-pca, -psa)
		_arena_root.add_child(chute_root)
		# U 形铸铁溜槽
		var trough_base := _add_box(chute_root, Vector3(1.35, 0.24, 5.4), Vector3(0.0, 0.0, 0.0), rust_paint_mat)
		trough_base.rotation_degrees.x = 18.0
		var trough_l := _add_box(chute_root, Vector3(0.18, 0.62, 5.4), Vector3(-0.62, 0.28, 0.0), dark_steel_mat)
		trough_l.rotation_degrees.x = 18.0
		var trough_r := _add_box(chute_root, Vector3(0.18, 0.62, 5.4), Vector3(0.62, 0.28, 0.0), dark_steel_mat)
		trough_r.rotation_degrees.x = 18.0
		# 槽内流动铁水
		var trough_flow := _add_box(chute_root, Vector3(0.92, 0.14, 5.2), Vector3(0.0, 0.16, 0.08), _pour_shader_mat, false)
		trough_flow.rotation_degrees.x = 18.0
		# 垂直倾泻的炽热熔岩柱（落入炉坑内壁边缘）
		_add_cyl(chute_root, 0.34, 0.44, 5.3, Vector3(0.0, -3.1, 2.85), _pour_shader_mat, 12, false)
		# 落点熔浆飞溅发光环
		_add_torus(chute_root, 0.42, 0.95, Vector3(0.0, -5.32, 2.85), vent_glow_mat, 16, 8, false)

	# --- 官方辅助工业道具：灯架、控制机柜、工业托盘（仅贴靠北/侧墙，零悬浮） ---
	if fixture_packed is PackedScene:
		for f_ang in [-PI * 0.5 - 0.34, -PI * 0.5 + 0.34]:
			var fx_inst: Node3D = (fixture_packed as PackedScene).instantiate() as Node3D
			_strip_prop_collisions(fx_inst)
			fx_inst.position = Vector3(cos(float(f_ang)) * 16.9, 0.0, sin(float(f_ang)) * 16.9)
			fx_inst.rotation.y = atan2(-cos(float(f_ang)), -sin(float(f_ang)))
			fx_inst.scale = Vector3(0.56, 0.56, 0.56)
			var cyl_mi := fx_inst.get_node_or_null("Cylinder") as MeshInstance3D
			if cyl_mi != null:
				cyl_mi.set_surface_override_material(1, lamp_mat)
			_arena_root.add_child(fx_inst)

	if rack_packed is PackedScene:
		for r_ang in [-PI * 0.5 - 0.18, -PI * 0.5 + 0.18]:
			var rk_inst: Node3D = (rack_packed as PackedScene).instantiate() as Node3D
			_strip_prop_collisions(rk_inst)
			rk_inst.position = Vector3(cos(float(r_ang)) * 16.75, 0.0, sin(float(r_ang)) * 16.75)
			rk_inst.rotation.y = atan2(-cos(float(r_ang)), -sin(float(r_ang)))
			rk_inst.scale = Vector3(0.52, 0.52, 0.52)
			_arena_root.add_child(rk_inst)

	if pallet_packed is PackedScene:
		for p_ang in [-PI * 0.5 - 1.18, -PI * 0.5 + 1.18]:
			var pl_inst: Node3D = (pallet_packed as PackedScene).instantiate() as Node3D
			_strip_prop_collisions(pl_inst)
			pl_inst.position = Vector3(cos(float(p_ang)) * 16.55, 0.06, sin(float(p_ang)) * 16.55)
			pl_inst.rotation.y = float(p_ang) + 0.4
			pl_inst.scale = Vector3(0.85, 0.85, 0.85)
			_arena_root.add_child(pl_inst)

	# --- 北墙上方 3D 工业 CRT 倒计时/工况大屏（《机械狂欢》标志性场景内 UI） ---
	var crt := Node3D.new()
	crt.name = "DiegeticFoundryCRT"
	crt.position = Vector3(0.0, 7.65, -(hall_r - 1.25))
	crt.rotation_degrees.x = 18.0
	_arena_root.add_child(crt)
	_add_box(crt, Vector3(6.8, 2.95, 0.72), Vector3.ZERO, rust_mat)
	_add_box(crt, Vector3(6.35, 2.52, 0.14), Vector3(0.0, 0.0, 0.34), dark_steel_mat)
	var crt_screen_mat := _pbr_mat(Color("#121712"), 0.30, 0.15, Color("#1f3b22"), 0.85)
	_add_box(crt, Vector3(5.92, 2.12, 0.08), Vector3(0.0, 0.0, 0.39), crt_screen_mat, false)
	# 屏幕顶底警示条
	_add_box(crt, Vector3(6.82, 0.22, 0.76), Vector3(0.0, 1.56, 0.0), hazard_curb_mat, false)
	_add_box(crt, Vector3(6.82, 0.22, 0.76), Vector3(0.0, -1.56, 0.0), hazard_curb_mat, false)
	# 顶部两根钢索吊杆连至屋架
	for cx in [-2.6, 2.6]:
		_add_cyl(crt, 0.08, 0.08, 3.2, Vector3(float(cx), 3.1, -0.1), dark_steel_mat, 8, false)

	var raw_term_font = _mp_opt(MP_FONT)
	_crt_timer_lbl = Label3D.new()
	_crt_timer_lbl.text = "0:45"
	_crt_timer_lbl.position = Vector3(0.0, 0.24, 0.46)
	_crt_timer_lbl.pixel_size = 0.012
	_crt_timer_lbl.font_size = 112
	_crt_timer_lbl.modulate = Color("#ffd966")
	_crt_timer_lbl.outline_modulate = Color("#241104")
	_crt_timer_lbl.outline_size = 10
	if raw_term_font is Font:
		_crt_timer_lbl.font = raw_term_font as Font
	crt.add_child(_crt_timer_lbl)

	_crt_status_lbl = Label3D.new()
	_crt_status_lbl.text = "FURNACE PIT // ACTIVE"
	_crt_status_lbl.position = Vector3(0.0, -0.66, 0.46)
	_crt_status_lbl.pixel_size = 0.010
	_crt_status_lbl.font_size = 38
	_crt_status_lbl.modulate = Color("#7aff9c")
	_crt_status_lbl.outline_modulate = Color("#08180c")
	_crt_status_lbl.outline_size = 6
	if raw_term_font is Font:
		_crt_status_lbl.font = raw_term_font as Font
	crt.add_child(_crt_status_lbl)

	# --- 官方工业环境音与分级交互音效 ---
	_amb_player = _make_sfx_player(MP_AMB_FOUNDRY, -17.0, true)
	_sfx_pop = _make_sfx_player(MP_SFX_SHOVE, -6.0, false)
	_sfx_fire = _make_sfx_player(MP_SFX_FIRE, -7.0, false)
	_sfx_latch = _make_sfx_player(MP_SFX_LATCH, -5.0, false)
	_sfx_score = _make_sfx_player(MP_SFX_SCORE, -4.5, false)
	_sfx_buzz = _make_sfx_player(MP_SFX_BUZZ, -6.5, false)
	_sfx_explode = _make_sfx_player(MP_SFX_EXPLODE, -2.5, false)
	_sfx_clash = _make_sfx_player(MP_SFX_CLASH, -5.0, false)


func _make_sfx_player(path: String, vol_db: float, autoplay: bool) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var s = _mp_opt(path)
	if s is AudioStream:
		p.stream = s as AudioStream
		p.volume_db = vol_db
		p.autoplay = autoplay
	_arena_root.add_child(p)
	return p


func _play_sfx(player: AudioStreamPlayer, pitch_min: float = 0.94, pitch_max: float = 1.06) -> void:
	if player != null and player.stream != null and is_inside_tree():
		player.pitch_scale = randf_range(pitch_min, pitch_max)
		player.play()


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
# 3. 构建精工工业绞盘站台（官方角色 + 嵌入式工位灯环 + 液压钢缆绞盘 + 三爪工业抓钩）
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

	# 嵌入式工业站位金属领环 + 内侧高识别玩家 LED 灯带（取代粗糙霓虹大圈）
	var dark_mat := _tex_mat(MP_TEX_DARK_METAL, Color("#3e444e"), 0.48, 0.78, Vector3(0.55, 0.55, 0.55), true)
	var rust_mat := _tex_mat(MP_TEX_HEAVY_RUST, Color("#7c5c4a"), 0.72, 0.48, Vector3(0.55, 0.55, 0.55), true)
	var plate_mat := _tex_mat(MP_TEX_METAL_PLATE, Color("#636c77"), 0.50, 0.68, Vector3(0.6, 0.6, 0.6), true)
	var console_mat := _tex_mat(MP_TEX_CONSOLE, Color("#b8b4aa"), 0.58, 0.42, Vector3(1.0, 1.0, 1.0), false)
	var hazard_mat := _hazard_mat(Vector3(0.95, 0.95, 0.95), true)
	var brass_mat := _pbr_mat(Color("#b88d3e"), 0.34, 0.85)
	var steel_bright := _pbr_mat(Color("#b6c0cc"), 0.30, 0.88)

	_add_torus(visual, 0.76, 0.92, Vector3(0.0, 0.025, 0.0), dark_mat, 28, 8, false)
	var ring_led_mat := _pbr_mat(ring_col, 0.22, 0.15, ring_col, 2.0)
	_add_torus(visual, 0.67, 0.76, Vector3(0.0, 0.035, 0.0), ring_led_mat, 28, 8, false)

	# 固定螺栓底座 + 警示前防撞杠（位于角色正前方炉坑边缘）
	var base_plate := _add_box(root, Vector3(1.66, 0.18, 1.54), Vector3(0.0, 0.09, WINCH_OFFSET_FWD), dark_mat)
	base_plate.name = "WinchBasePlate"
	_add_box(root, Vector3(1.68, 0.14, 0.24), Vector3(0.0, 0.10, WINCH_OFFSET_FWD + 0.74), hazard_mat)
	for bx in [-0.72, 0.72]:
		for bz in [-0.62, 0.56]:
			_add_cyl(root, 0.06, 0.06, 0.08, Vector3(float(bx), 0.21, WINCH_OFFSET_FWD + float(bz)), steel_bright, 6, false)
	# 回转支承齿圈
	_add_cyl(root, 0.62, 0.68, 0.16, Vector3(0.0, 0.25, WINCH_OFFSET_FWD), rust_mat, 18)

	# 旋转绞盘塔体
	var turret := Node3D.new()
	turret.name = "WinchTurret"
	turret.position = Vector3(0.0, 0.0, WINCH_OFFSET_FWD)
	root.add_child(turret)

	var drum_mat := _pbr_mat(Color("#8c95a3"), 0.36, 0.84, ring_col, 0.35)
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = ring_col
	glow_mat.roughness = 0.22
	glow_mat.emission_enabled = true
	glow_mat.emission = ring_col
	glow_mat.emission_energy_multiplier = 1.8

	# 主机座 + 玩家识别色涂装护罩条
	_add_box(turret, Vector3(1.16, 0.36, 1.12), Vector3(0.0, 0.48, 0.0), dark_mat)
	_add_box(turret, Vector3(1.20, 0.10, 1.14), Vector3(0.0, 0.65, 0.0), _pbr_mat(ring_col.darkened(0.18), 0.42, 0.45, ring_col, 0.32), false)

	# 两侧 A 形加厚钢板支臂 + 轴承端盖
	for sx in [-0.48, 0.48]:
		_add_box(turret, Vector3(0.14, 0.76, 0.76), Vector3(float(sx), 0.94, 0.0), plate_mat)
		_add_box(turret, Vector3(0.18, 0.24, 0.84), Vector3(float(sx), 0.72, 0.0), rust_mat, false)
		var cap := _add_cyl(turret, 0.18, 0.18, 0.20, Vector3(float(sx) * 1.08, 1.04, 0.0), brass_mat, 10, false)
		cap.rotation_degrees.z = 90.0

	# 带两侧挡盘与绕缆肋纹的钢缆卷筒 + 侧置变速箱与手摇曲柄轮
	var drum := Node3D.new()
	drum.name = "WinchDrum"
	drum.position = Vector3(0.0, 1.04, 0.0)
	turret.add_child(drum)
	var core_cyl := _add_cyl(drum, 0.30, 0.30, 0.80, Vector3.ZERO, drum_mat, 16)
	core_cyl.rotation_degrees.z = 90.0
	for fx in [-0.36, 0.36]:
		var fl := _add_cyl(drum, 0.42, 0.42, 0.06, Vector3(float(fx), 0.0, 0.0), dark_mat, 16, false)
		fl.rotation_degrees.z = 90.0
	for rx in [-0.22, -0.07, 0.07, 0.22]:
		var rib := _add_cyl(drum, 0.33, 0.33, 0.05, Vector3(float(rx), 0.0, 0.0), steel_bright, 14, false)
		rib.rotation_degrees.z = 90.0
	# 右侧手摇轮（随卷筒联动旋转）
	var wheel_rim := _add_torus(drum, 0.19, 0.24, Vector3(0.64, 0.0, 0.0), brass_mat, 14, 6, false)
	wheel_rim.rotation_degrees.z = 90.0
	_add_box(drum, Vector3(0.05, 0.42, 0.06), Vector3(0.64, 0.0, 0.0), dark_mat, false)
	_add_box(drum, Vector3(0.05, 0.06, 0.42), Vector3(0.64, 0.0, 0.0), dark_mat, false)

	# 后倾式官方工业控制台面板（面向操作角色）
	var panel_box := _add_box(turret, Vector3(0.74, 0.34, 0.22), Vector3(0.0, 0.90, -0.46), console_mat)
	panel_box.rotation_degrees.x = -34.0

	# 顶部铁笼工业警示灯柱（过热时由玩家色转为红闪）
	_add_cyl(turret, 0.16, 0.18, 0.10, Vector3(0.0, 1.30, -0.18), dark_mat, 10, false)
	var heat_lamp := _add_cyl(turret, 0.13, 0.13, 0.24, Vector3(0.0, 1.46, -0.18), glow_mat, 12, false)
	_add_cyl(turret, 0.16, 0.16, 0.05, Vector3(0.0, 1.59, -0.18), dark_mat, 10, false)
	for c_i in range(4):
		var c_a: float = float(c_i) * TAU / 4.0
		_add_box(turret, Vector3(0.03, 0.28, 0.03), Vector3(cos(c_a) * 0.15, 1.46, -0.18 + sin(c_a) * 0.15), dark_mat, false)

	# 前伸双导轮钢缆导口（Fairlead Jaws）
	_add_box(turret, Vector3(0.36, 0.22, 0.88), Vector3(0.0, 0.96, 0.56), dark_mat)
	for jx in [-0.18, 0.18]:
		_add_cyl(turret, 0.07, 0.07, 0.28, Vector3(float(jx), 0.96, 0.98), steel_bright, 10, false)
	_add_box(turret, Vector3(0.46, 0.06, 0.18), Vector3(0.0, 1.11, 0.98), hazard_mat, false)
	_add_box(turret, Vector3(0.46, 0.06, 0.18), Vector3(0.0, 0.81, 0.98), hazard_mat, false)

	# 本地玩家激光准星线（柔和半透明脉冲光束，避免死硬白条）
	var aim_mat := _pbr_mat(Color(ring_col.r, ring_col.g, ring_col.b, 0.55), 0.2, 0.0, ring_col, 2.2, true, true)
	var aim_line := _add_box(turret, Vector3(0.045, 0.025, 9.6), Vector3(0.0, 0.52, 5.5), aim_mat, false)
	aim_line.visible = is_local

	# 钢缆（世界空间动态拉伸）与三爪精工工业抓钩
	var cable_mat := StandardMaterial3D.new()
	cable_mat.albedo_color = Color("#c8d1dc")
	cable_mat.metallic = 0.88
	cable_mat.roughness = 0.24
	cable_mat.emission_enabled = true
	cable_mat.emission = Color("#ff8a18")
	cable_mat.emission_energy_multiplier = 0.25

	var cable_mesh := _add_cyl(_fx_root, 0.085, 0.085, 1.0, Vector3.ZERO, cable_mat, 10, false)
	cable_mesh.visible = false

	var hook_node := Node3D.new()
	hook_node.name = "Hook_%d" % pid
	hook_node.scale = Vector3(1.42, 1.42, 1.42)
	hook_node.visible = false
	_fx_root.add_child(hook_node)
	var hook_body_mat := _pbr_mat(Color("#545d68"), 0.32, 0.86)
	var hook_tip_mat := _pbr_mat(Color("#e6edf5"), 0.22, 0.92, ring_col, 1.15)
	var hook_core_mat := _pbr_mat(ring_col, 0.20, 0.20, ring_col, 2.4)
	_add_cyl(hook_node, 0.14, 0.24, 0.34, Vector3(0.0, 0.0, -0.04), hook_body_mat, 10).rotation_degrees.x = 90.0
	_add_cyl(hook_node, 0.11, 0.11, 0.14, Vector3(0.0, 0.0, 0.14), hook_core_mat, 10, false).rotation_degrees.x = 90.0
	for ci in range(3):
		var ca: float = float(ci) * TAU / 3.0
		var arm_pivot := Node3D.new()
		arm_pivot.rotation.z = ca
		hook_node.add_child(arm_pivot)
		var base_claw := _add_box(arm_pivot, Vector3(0.075, 0.10, 0.34), Vector3(0.0, 0.21, 0.16), hook_body_mat, false)
		base_claw.rotation_degrees.x = -24.0
		var tip_claw := _add_box(arm_pivot, Vector3(0.065, 0.08, 0.28), Vector3(0.0, 0.23, 0.40), hook_tip_mat, false)
		tip_claw.rotation_degrees.x = 28.0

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
		"smoke_acc": 0.0,
	}


# ---------------------------------------------------------------------------
# 4. 精工熔炉废料（熔金反应核心 / 装甲金锭罐 / 重型工业齿轮 / 危险红油桶）
# ---------------------------------------------------------------------------
func _build_item_visual(kind: int) -> Node3D:
	var root := Node3D.new()
	var gold_mat := _pbr_mat(Color("#f2be2c"), 0.22, 0.90, Color("#ff9c00"), 1.35)
	var mega_core_mat := _pbr_mat(Color("#ffe57f"), 0.16, 0.85, Color("#ffb200"), 2.8)
	var dark_cage_mat := _tex_mat(MP_TEX_DARK_METAL, Color("#3a404a"), 0.45, 0.82, Vector3(0.8, 0.8, 0.8), true)
	var rust_mat := _tex_mat(MP_TEX_HEAVY_RUST, Color("#966549"), 0.70, 0.62, Vector3(0.8, 0.8, 0.8), true)
	var steel_mat := _pbr_mat(Color("#b6c0cb"), 0.30, 0.88)
	var hazard_mat := _hazard_mat(Vector3(1.2, 1.2, 1.2), true)

	if kind == ItemKind.MEGA_CORE:
		# 巨型熔金反应炉芯：炽热能量内球 + 暗铁约束笼 + 双层黄铜陀螺仪环 + 吊装耳
		var sph := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.84
		sm.height = 1.68
		sm.radial_segments = 20
		sm.rings = 12
		sph.mesh = sm
		sph.material_override = mega_core_mat
		root.add_child(sph)
		_add_cyl(root, 0.68, 0.76, 0.22, Vector3(0.0, 0.82, 0.0), dark_cage_mat, 12)
		_add_cyl(root, 0.76, 0.68, 0.22, Vector3(0.0, -0.82, 0.0), dark_cage_mat, 12)
		for ci in range(4):
			var ca: float = float(ci) * TAU / 4.0
			var rib := _add_box(root, Vector3(0.16, 1.66, 0.22), Vector3(cos(ca) * 0.84, 0.0, sin(ca) * 0.84), dark_cage_mat)
			rib.rotation.y = -ca
		var ring1 := _add_torus(root, 1.02, 1.20, Vector3.ZERO, gold_mat, 28, 8)
		ring1.name = "GyroRing1"
		var ring2 := _add_torus(root, 1.02, 1.20, Vector3.ZERO, gold_mat, 28, 8)
		ring2.name = "GyroRing2"
		ring2.rotation_degrees = Vector3(62.0, 45.0, 0.0)
	elif kind == ItemKind.GOLD_CORE:
		# 装甲黄金核心罐：八角铸金主体 + 暗铁紧固箍带 + 上下端盖与吊环
		_add_cyl(root, 0.58, 0.58, 0.96, Vector3.ZERO, gold_mat, 8)
		_add_cyl(root, 0.63, 0.63, 0.14, Vector3(0.0, 0.26, 0.0), dark_cage_mat, 8)
		_add_cyl(root, 0.63, 0.63, 0.14, Vector3(0.0, -0.26, 0.0), dark_cage_mat, 8)
		_add_cyl(root, 0.44, 0.56, 0.16, Vector3(0.0, 0.54, 0.0), dark_cage_mat, 8)
		_add_torus(root, 0.18, 0.26, Vector3(0.0, 0.68, 0.0), steel_mat, 14, 6, false).rotation_degrees.x = 90.0
		_add_torus(root, 0.62, 0.72, Vector3.ZERO, mega_core_mat, 20, 6, false)
	elif kind == ItemKind.GEAR:
		# 重型工业生锈齿轮：加厚外圈 + 凹陷内腹 + 10 枚倒角轮齿 + 黄铜螺栓轴毂
		_add_torus(root, 0.46, 0.66, Vector3.ZERO, rust_mat, 20, 8)
		_add_cyl(root, 0.50, 0.50, 0.14, Vector3.ZERO, dark_cage_mat, 16)
		_add_cyl(root, 0.24, 0.24, 0.34, Vector3.ZERO, gold_mat, 12)
		_add_cyl(root, 0.11, 0.11, 0.38, Vector3.ZERO, dark_cage_mat, 10, false)
		for gi in range(10):
			var ga: float = float(gi) * TAU / 10.0
			var tooth := _add_box(root, Vector3(0.24, 0.22, 0.20), Vector3(cos(ga) * 0.72, 0.0, sin(ga) * 0.72), rust_mat)
			tooth.rotation.y = -ga
	else:
		# 危险红色爆炸油桶：官方油桶贴图深红涂装 + 滚动钢箍 + 警示腰带 + 顶部爆闪雷管灯
		var barrel_mat := _tex_mat(MP_TEX_BARREL, Color("#d4261c"), 0.46, 0.38, Vector3(1.0, 1.0, 1.0), false)
		barrel_mat.emission_enabled = true
		barrel_mat.emission = Color("#991208")
		barrel_mat.emission_energy_multiplier = 0.65
		_add_cyl(root, 0.50, 0.50, 1.18, Vector3.ZERO, barrel_mat, 18)
		for hy in [-0.54, -0.22, 0.22, 0.54]:
			_add_torus(root, 0.48, 0.54, Vector3(0.0, float(hy), 0.0), dark_cage_mat, 18, 6, false)
		_add_cyl(root, 0.525, 0.525, 0.24, Vector3.ZERO, hazard_mat, 18, false)
		# 顶部注油口与红色危险爆闪盖
		_add_cyl(root, 0.08, 0.08, 0.10, Vector3(0.22, 0.62, 0.10), steel_mat, 8, false)
		var beacon := _add_cyl(root, 0.16, 0.20, 0.22, Vector3(0.0, 0.68, 0.0), _pbr_mat(Color("#ff3b30"), 0.2, 0.1, Color("#ff2414"), 3.2), 12, false)
		beacon.name = "DangerBeacon"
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
# 5. 工业 CRT 风格 HUD & 飘字/站台气泡/火花爆炸特效
# ---------------------------------------------------------------------------
func _make_badge_style(bg: Color, border: Color, rad: int = 6, border_w: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(rad)
	sb.set_content_margin_all(6)
	return sb


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "FurnaceHud"
	_hud_layer.layer = 12
	add_child(_hud_layer)

	var font: Font = _get_cjk_terminal_font()

	# 顶部中央标题 & 倒计时（工业深钢黑 + 暖琥珀边框）
	var top_bar := VBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_top = 8
	top_bar.offset_left = 18
	top_bar.offset_right = -18
	top_bar.add_theme_constant_override("separation", 6)
	_hud_layer.add_child(top_bar)

	var header_row := HBoxContainer.new()
	header_row.alignment = BoxContainer.ALIGNMENT_CENTER
	header_row.add_theme_constant_override("separation", 10)
	top_bar.add_child(header_row)

	var title_panel := PanelContainer.new()
	title_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.08, 0.07, 0.07, 0.90), Color("#d97a1e"), 6))
	header_row.add_child(title_panel)
	_title_badge_lbl = Label.new()
	_title_badge_lbl.text = "熔炉拔河 // FURNACE PIT"
	_title_badge_lbl.add_theme_font_size_override("font_size", 15)
	_title_badge_lbl.add_theme_color_override("font_color", Color("#ffd584"))
	_title_badge_lbl.add_theme_font_override("font", font)
	title_panel.add_child(_title_badge_lbl)

	var timer_panel := PanelContainer.new()
	timer_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.10, 0.08, 0.06, 0.94), Color("#f5c23b"), 6))
	header_row.add_child(timer_panel)
	_timer_lbl = Label.new()
	_timer_lbl.text = "0:45"
	_timer_lbl.add_theme_font_size_override("font_size", 24)
	_timer_lbl.add_theme_color_override("font_color", Color("#fff6de"))
	_timer_lbl.add_theme_font_override("font", font)
	timer_panel.add_child(_timer_lbl)

	# 顶部 12 人实时排名分数条
	_scoreboard_box = HBoxContainer.new()
	_scoreboard_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_scoreboard_box.add_theme_constant_override("separation", 5)
	top_bar.add_child(_scoreboard_box)

	# 底部：绞盘热量条 & 操控提示
	var bottom_panel := PanelContainer.new()
	bottom_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom_panel.offset_top = -52
	bottom_panel.offset_bottom = -10
	bottom_panel.offset_left = -350
	bottom_panel.offset_right = 350
	bottom_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.07, 0.07, 0.08, 0.88), Color("#586270"), 6))
	_hud_layer.add_child(bottom_panel)

	var b_hbox := HBoxContainer.new()
	b_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	b_hbox.add_theme_constant_override("separation", 12)
	bottom_panel.add_child(b_hbox)

	_heat_hint_lbl = Label.new()
	_heat_hint_lbl.text = "左键/Space 钩取·狂按拔河  |  右键/E 松钩油桶  |  绞盘温度:"
	_heat_hint_lbl.add_theme_font_size_override("font_size", 13)
	_heat_hint_lbl.add_theme_color_override("font_color", Color("#dce3ec"))
	_heat_hint_lbl.add_theme_font_override("font", font)
	b_hbox.add_child(_heat_hint_lbl)

	_heat_bar = ProgressBar.new()
	_heat_bar.custom_minimum_size = Vector2(148, 18)
	_heat_bar.max_value = 100.0
	_heat_bar.value = 0.0
	_heat_bar.show_percentage = false
	_heat_bar.add_theme_stylebox_override("background", _make_badge_style(Color(0.12, 0.13, 0.16, 0.96), Color("#596370"), 4, 1))
	_heat_fill_sb = _make_badge_style(Color("#e88414"), Color("#ffd646"), 3, 1)
	_heat_bar.add_theme_stylebox_override("fill", _heat_fill_sb)
	b_hbox.add_child(_heat_bar)

	# 中央倒计时/结束横幅
	_banner_lbl = Label.new()
	_banner_lbl.set_anchors_preset(Control.PRESET_CENTER)
	_banner_lbl.offset_left = -260
	_banner_lbl.offset_right = 260
	_banner_lbl.offset_top = -44
	_banner_lbl.offset_bottom = 44
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_lbl.add_theme_font_size_override("font_size", 46)
	_banner_lbl.add_theme_color_override("font_color", Color("#ffe066"))
	_banner_lbl.add_theme_color_override("font_outline_color", Color("#1a0c04"))
	_banner_lbl.add_theme_constant_override("outline_size", 9)
	_banner_lbl.add_theme_font_override("font", font)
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

	var font: Font = _get_cjk_terminal_font()
	for pid in _stations.keys():
		var st: Dictionary = _stations[pid]
		var col: Color = st["ring_color"] as Color
		var chip_panel := PanelContainer.new()
		chip_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.08, 0.08, 0.10, 0.90), col, 5))
		_scoreboard_box.add_child(chip_panel)
		var chip_lbl := Label.new()
		chip_lbl.add_theme_font_size_override("font_size", 12)
		chip_lbl.add_theme_color_override("font_color", Color("#f2f4f8"))
		chip_lbl.add_theme_font_override("font", font)
		chip_panel.add_child(chip_lbl)
		_score_chips[pid] = {"panel": chip_panel, "label": chip_lbl}

		var b_panel := PanelContainer.new()
		b_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b_panel.add_theme_stylebox_override("panel", _make_badge_style(Color(0.07, 0.07, 0.09, 0.84), col, 8))
		_hud_layer.add_child(b_panel)
		var b_lbl := Label.new()
		b_lbl.add_theme_font_size_override("font_size", 12)
		b_lbl.add_theme_color_override("font_color", Color("#f6f8fb"))
		b_lbl.add_theme_font_override("font", font)
		b_panel.add_child(b_lbl)
		_station_bubbles[pid] = {"panel": b_panel, "label": b_lbl}


func _spawn_fx_burst(world_pos: Vector3, col: Color, max_life: float = 0.55, is_explosion: bool = false) -> void:
	if _fx_root == null or not is_instance_valid(_fx_root) or _fx_bursts.size() >= 12:
		return
	var node := Node3D.new()
	node.position = world_pos
	_fx_root.add_child(node)

	var ring_key: String = "%s_%s" % [col.to_html(false), "1" if is_explosion else "0"]
	if not _fx_ring_mat_cache.has(ring_key):
		if _fx_ring_mat_cache.size() >= 24:
			_fx_ring_mat_cache.clear()
		_fx_ring_mat_cache[ring_key] = _pbr_mat(col, 0.2, 0.0, col, 3.2 if is_explosion else 2.2, true, true)
	var ring_mat: StandardMaterial3D = _fx_ring_mat_cache[ring_key] as StandardMaterial3D

	if _fx_ring_mesh == null:
		_fx_ring_mesh = TorusMesh.new()
		_fx_ring_mesh.inner_radius = 0.35
		_fx_ring_mesh.outer_radius = 0.52
		_fx_ring_mesh.rings = 20
		_fx_ring_mesh.ring_segments = 6
	var ring := MeshInstance3D.new()
	ring.mesh = _fx_ring_mesh
	ring.position = Vector3(0.0, 0.15, 0.0)
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(ring)

	var spark_key: String = col.to_html(false)
	if not _fx_spark_mat_cache.has(spark_key):
		if _fx_spark_mat_cache.size() >= 16:
			_fx_spark_mat_cache.clear()
		_fx_spark_mat_cache[spark_key] = _pbr_mat(Color("#fff2c2"), 0.15, 0.0, col, 3.8, true)
	var spark_mat: StandardMaterial3D = _fx_spark_mat_cache[spark_key] as StandardMaterial3D

	if _fx_spark_mesh_big == null:
		_fx_spark_mesh_big = BoxMesh.new()
		_fx_spark_mesh_big.size = Vector3(0.08, 0.08, 0.42)
	if _fx_spark_mesh_small == null:
		_fx_spark_mesh_small = BoxMesh.new()
		_fx_spark_mesh_small.size = Vector3(0.08, 0.08, 0.28)
	var spark_mesh: BoxMesh = _fx_spark_mesh_big if is_explosion else _fx_spark_mesh_small

	var sparks: Array = []
	var crowded: bool = _stations.size() > 8
	var count: int = (8 if crowded else 12) if is_explosion else (5 if crowded else 7)
	for i in range(count):
		var a: float = float(i) * TAU / float(count) + randf_range(-0.22, 0.22)
		var spd: float = randf_range(4.2, 8.8) if is_explosion else randf_range(2.6, 5.2)
		var sp := MeshInstance3D.new()
		sp.mesh = spark_mesh
		sp.position = Vector3(0.0, 0.2, 0.0)
		sp.material_override = spark_mat
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp.rotation.y = -a
		node.add_child(sp)
		sparks.append({
			"node": sp,
			"vel": Vector3(cos(a) * spd, randf_range(2.8, 6.2), sin(a) * spd),
		})

	_fx_bursts.append({
		"root": node,
		"ring": ring,
		"sparks": sparks,
		"life": max_life,
		"max_life": max_life,
		"is_explosion": is_explosion,
	})

	if is_explosion and _blast_flashes.size() < 3:
		var flash := OmniLight3D.new()
		flash.position = world_pos + Vector3.UP * 1.1
		flash.light_color = Color("#ff6e1a")
		flash.light_energy = 10.5
		flash.omni_range = 16.0
		_fx_root.add_child(flash)
		_blast_flashes.append({"light": flash, "life": 0.34, "max_life": 0.34, "base_energy": 10.5})


func _spawn_smoke_puff(world_pos: Vector3) -> void:
	if _fx_root == null or not is_instance_valid(_fx_root) or _smoke_puffs.size() >= 18:
		return
	if _fx_smoke_mat == null:
		_fx_smoke_mat = _pbr_mat(Color(0.24, 0.22, 0.21, 0.72), 0.95, 0.0, Color.BLACK, 0.0, false, true)
	if _fx_smoke_mesh == null:
		_fx_smoke_mesh = SphereMesh.new()
		_fx_smoke_mesh.radius = 0.22
		_fx_smoke_mesh.height = 0.44
		_fx_smoke_mesh.radial_segments = 8
		_fx_smoke_mesh.rings = 5
	var sph := MeshInstance3D.new()
	sph.mesh = _fx_smoke_mesh
	sph.position = world_pos + Vector3(randf_range(-0.18, 0.18), 0.0, randf_range(-0.18, 0.18))
	sph.material_override = _fx_smoke_mat
	sph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(sph)
	_smoke_puffs.append({
		"node": sph,
		"vel": Vector3(randf_range(-0.4, 0.4), randf_range(1.4, 2.2), randf_range(-0.4, 0.4)),
		"life": 0.78,
		"max_life": 0.78,
		"grow": randf_range(1.6, 2.4),
	})


func _spawn_popup(text: String, world_pos: Vector3, col: Color, dur: float = 1.25) -> void:
	if _hud_layer == null or not is_instance_valid(_hud_layer):
		return
	if _popups.size() >= 16:
		var oldest: Dictionary = _popups[0] as Dictionary
		var old_lbl = oldest.get("label", null)
		if old_lbl is Node and is_instance_valid(old_lbl):
			(old_lbl as Node).queue_free()
		_popups.remove_at(0)
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color("#100804"))
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.add_theme_font_override("font", _get_cjk_terminal_font())
	_hud_layer.add_child(lbl)
	_popups.append({"label": lbl, "world_pos": world_pos, "life": dur, "max_life": dur, "rise": 1.35})


@rpc("authority", "call_local", "reliable")
func _rpc_event_popup(text: String, world_pos: Vector3, col_html: String, shake: float) -> void:
	if not is_inside_tree():
		return
	var col := Color.from_string(col_html, Color("#ffd60a"))
	var is_boom: bool = text.contains("BOOM")
	_spawn_popup(text, world_pos, col, 1.35)
	_spawn_fx_burst(world_pos, col, 0.65 if is_boom else 0.48, is_boom)
	_shake_trauma = maxf(_shake_trauma, shake)
	if is_boom:
		_play_sfx(_sfx_explode, 0.90, 1.08)
	elif text.contains("OVERHEAT") or text.contains("SNAPPED") or text.contains("TANGLED"):
		_play_sfx(_sfx_buzz, 0.92, 1.12)
	elif text.contains("TUG-OF-WAR"):
		_play_sfx(_sfx_clash, 0.95, 1.10)
	elif text.contains("+"):
		_play_sfx(_sfx_score, 0.96, 1.14)
	elif shake >= 0.45:
		_play_sfx(_sfx_pop, 0.92, 1.08)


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
		if fx.get("root") is Node and is_instance_valid(fx["root"]):
			(fx["root"] as Node).queue_free()
	_fx_bursts.clear()
	for sp in _smoke_puffs:
		if sp.get("node") is Node and is_instance_valid(sp["node"]):
			(sp["node"] as Node).queue_free()
	_smoke_puffs.clear()
	for bf in _blast_flashes:
		if bf.get("light") is Node and is_instance_valid(bf["light"]):
			(bf["light"] as Node).queue_free()
	_blast_flashes.clear()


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
		return root.to_global(turret.position + Vector3(0.0, 0.96, 0.96))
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
	if bool(st["is_local"]):
		_play_sfx(_sfx_fire, 0.92, 1.12)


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
							if was_pulled:
								_emit_event("TUG-OF-WAR!", ipos + Vector3.UP * 1.1, "#ffe066", 0.35)
						else:
							st["state"] = HookState.REELING
							if bool(st["is_local"]):
								_play_sfx(_sfx_latch, 0.92, 1.12)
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
# 9. 每帧视觉表现 & 动态工业环境动画 & HUD 更新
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
		var base_snap: float = NET_SYNC_INTERVAL if _stations.size() <= 8 else 0.066
		var snap_iv: float = _get_mpgm_interval("get_snapshot_interval", base_snap)
		if _net_sync_acc >= snap_iv:
			_net_sync_acc = 0.0
			if (
				multiplayer != null
				and multiplayer.has_multiplayer_peer()
				and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
			):
				_rpc_sync_snapshot.rpc(_build_snapshot())
	else:
		_gather_local_aim_step(delta)
		_input_send_accum += delta
		var base_inp: float = 0.033 if _stations.size() <= 8 else 0.045
		var inp_iv: float = _get_mpgm_interval("get_input_interval", base_inp)
		var has_action: bool = _local_fire_queued or _local_mash_queued or _local_release_queued
		if (has_action and _input_send_accum >= 0.025) or _input_send_accum >= inp_iv:
			_input_send_accum = 0.0
			if multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_client_input.rpc_id(1, _local_aim_yaw, _local_fire_queued, _local_mash_queued, _local_release_queued)
			_local_fire_queued = false
			_local_mash_queued = false
			_local_release_queued = false

	_update_visuals(delta)
	_update_hud(delta)


static func _get_mpgm_interval(method_name: String, fallback: float) -> float:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary:
			var fn = (mp as Dictionary).get(method_name, null)
			if fn is Callable and (fn as Callable).is_valid():
				return float((fn as Callable).call(fallback))
	return fallback


func _update_visuals(delta: float) -> void:
	if _lava_shader_mat != null:
		_lava_shader_mat.set_shader_parameter("u_time", _sim_time)
	if _pour_shader_mat != null:
		_pour_shader_mat.set_shader_parameter("u_time", _sim_time)
	if _pit_swirl_root != null:
		_pit_swirl_root.rotation.y += 0.19 * delta
	if _pit_light != null:
		_pit_light.light_energy = 4.1 + sin(_sim_time * 2.2) * 0.25

	# 工业排风扇持续运转
	for fan in _exhaust_fans:
		if fan is Node3D and is_instance_valid(fan):
			(fan as Node3D).rotation.z += 4.2 * delta

	# 工业壁灯柔和暖光呼吸（避免高频频闪）
	if _flicker_lamp_mat != null:
		_flicker_lamp_mat.emission_energy_multiplier = 1.95 + sin(_sim_time * 3.2) * 0.20

	# 熔池上升火星微粒动画
	for em in _embers:
		var enode := em.get("node") as Node3D
		if enode == null or not is_instance_valid(enode):
			continue
		em["y"] = float(em["y"]) + float(em["rise"]) * delta
		em["ang"] = float(em["ang"]) + float(em["spd"]) * delta
		if float(em["y"]) > 6.5:
			em["y"] = PIT_FLOOR_Y + 0.25
			em["r"] = randf_range(0.6, PIT_RADIUS - 0.6)
			em["ang"] = randf_range(0.0, TAU)
		var r: float = float(em["r"]) + sin(_sim_time * 2.5 + float(em["wobble"])) * 0.22
		var ang: float = float(em["ang"])
		var y: float = float(em["y"])
		enode.position = Vector3(cos(ang) * r, y, sin(ang) * r)
		var sc: float = clampf(1.2 - (y - PIT_FLOOR_Y) / 7.2, 0.22, 1.15)
		enode.scale = Vector3(sc, sc * 1.4, sc)

	# 相机震屏
	if _cam != null:
		var shake_off := Vector3.ZERO
		if _shake_trauma > 0.001:
			_shake_trauma = maxf(0.0, _shake_trauma - 1.65 * delta)
			var mag: float = _shake_trauma * _shake_trauma * 0.65
			shake_off = Vector3(randf_range(-mag, mag), randf_range(-mag * 0.6, mag * 0.6), randf_range(-mag, mag))
		_cam.position = _cam_base_pos + shake_off
		_cam.look_at(_cam_look_target, Vector3.UP)

	# 废料浮动与自转（巨型金核陀螺仪环反旋，炸药桶爆闪）
	for iid in _items.keys():
		var it: Dictionary = _items[iid]
		var node := it.get("node") as Node3D
		if node != null and is_instance_valid(node):
			var kind: int = int(it["kind"])
			node.position = (it["pos"] as Vector3) + Vector3(0.0, sin(_sim_time * 3.1 + float(iid)) * 0.075, 0.0)
			node.rotation.y += (1.15 if kind == ItemKind.MEGA_CORE else 0.72) * delta
			if kind == ItemKind.MEGA_CORE:
				var g1 := node.get_node_or_null("GyroRing1") as Node3D
				var g2 := node.get_node_or_null("GyroRing2") as Node3D
				if g1 != null:
					g1.rotation.x += 1.8 * delta
				if g2 != null:
					g2.rotation.z -= 2.2 * delta
			elif kind == ItemKind.BOMB_BARREL:
				var bc := node.get_node_or_null("DangerBeacon") as MeshInstance3D
				if bc != null and bc.material_override is StandardMaterial3D:
					var pulse: float = 1.4 + 2.4 * (0.5 + 0.5 * sin(_sim_time * 10.5 + float(iid)))
					(bc.material_override as StandardMaterial3D).emission_energy_multiplier = pulse

	var any_tug: bool = false
	for pid in _stations.keys():
		var st: Dictionary = _stations[pid]
		var turret := st["turret"] as Node3D
		var drum := st["drum"] as Node3D
		var char_mod := st["char_mod"] as _WinchArmModifier
		var hs: int = int(st["state"])
		var heat: float = float(st["heat"])
		if hs == HookState.TUG_OF_WAR:
			any_tug = true

		if turret != null:
			var jitter: float = 0.0
			if hs == HookState.TUG_OF_WAR:
				jitter = sin(_sim_time * 42.0 + float(pid)) * 0.032
			elif hs == HookState.OVERHEAT:
				jitter = sin(_sim_time * 55.0 + float(pid)) * 0.045
			turret.rotation.y = float(st["aim_offset"]) + jitter

		if drum != null and (hs == HookState.REELING or hs == HookState.TUG_OF_WAR or hs == HookState.EXTENDING):
			drum.rotation.x += (9.5 if hs == HookState.TUG_OF_WAR else 6.2) * delta

		if char_mod != null:
			char_mod.stunned_weight = 1.0 if (hs == HookState.STUNNED or hs == HookState.OVERHEAT) else 0.0
			char_mod.pull_weight = 1.0 if (hs == HookState.TUG_OF_WAR or hs == HookState.REELING or hs == HookState.TANGLED) else 0.0
			char_mod.crank_phase += (12.0 if hs == HookState.TUG_OF_WAR else 6.0) * delta

		# 过热冒黑烟效果
		if hs == HookState.OVERHEAT or heat > 82.0:
			st["smoke_acc"] = float(st["smoke_acc"]) + delta
			if float(st["smoke_acc"]) >= (0.11 if hs == HookState.OVERHEAT else 0.24):
				st["smoke_acc"] = 0.0
				_spawn_smoke_puff(_get_nozzle_world(st) + Vector3(0.0, 0.55, 0.0))

		var gmat := st["glow_mat"] as StandardMaterial3D
		if gmat != null:
			if hs == HookState.OVERHEAT:
				var blink: float = 3.8 if int(_sim_time * 12.0) % 2 == 0 else 1.2
				gmat.emission = Color("#ff2a20")
				gmat.emission_energy_multiplier = blink
			elif heat > 68.0:
				gmat.emission = Color("#ff8814")
				gmat.emission_energy_multiplier = 2.6
			else:
				gmat.emission = st["ring_color"] as Color
				gmat.emission_energy_multiplier = 1.5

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
				var thick: float = 1.18 if hs == HookState.TUG_OF_WAR else 1.0
				cable.basis = Basis(q).scaled_local(Vector3(thick, length, thick))
				hook.position = end_p
				hook.look_at(start_p, Vector3.UP)
				var cmat := st["cable_mat"] as StandardMaterial3D
				if cmat != null:
					if hs == HookState.TUG_OF_WAR:
						cmat.emission = Color("#ff9d22")
						cmat.emission_energy_multiplier = 2.6
					elif hs == HookState.TANGLED:
						cmat.emission = Color("#ff5522")
						cmat.emission_energy_multiplier = 2.2
					else:
						cmat.emission = Color("#ff8a18")
						cmat.emission_energy_multiplier = 0.25

	# 刷新 3D 工业 CRT 大屏工况文本
	if _crt_status_lbl != null:
		if _ended:
			_crt_status_lbl.text = "SHIFT COMPLETE // SCORING"
			_crt_status_lbl.modulate = Color("#ffd966")
		elif any_tug:
			_crt_status_lbl.text = "!! TUG-OF-WAR CLASH !!"
			_crt_status_lbl.modulate = Color("#ff6e30")
		elif _time_left <= 10.0:
			_crt_status_lbl.text = "FINAL 10s // MAX HEAT"
			_crt_status_lbl.modulate = Color("#ff4c3b")
		else:
			_crt_status_lbl.text = "FURNACE PIT // ACTIVE"
			_crt_status_lbl.modulate = Color("#7aff9c")

	# 刷新冲击波与弹道火花特效
	for i in range(_fx_bursts.size() - 1, -1, -1):
		var fx: Dictionary = _fx_bursts[i]
		fx["life"] = float(fx["life"]) - delta
		var froot := fx.get("root") as Node3D
		if float(fx["life"]) <= 0.0 or froot == null or not is_instance_valid(froot):
			if froot != null and is_instance_valid(froot):
				froot.queue_free()
			_fx_bursts.remove_at(i)
		else:
			var t_rat: float = 1.0 - (float(fx["life"]) / float(fx["max_life"]))
			var ring := fx.get("ring") as Node3D
			if ring != null and is_instance_valid(ring):
				var rs: float = 0.6 + t_rat * (4.6 if bool(fx["is_explosion"]) else 2.2)
				ring.scale = Vector3(rs, 1.0 - t_rat * 0.7, rs)
			for sp in (fx["sparks"] as Array):
				var snode := sp["node"] as Node3D
				var svel: Vector3 = sp["vel"] as Vector3
				svel.y -= 14.0 * delta
				sp["vel"] = svel
				if snode != null and is_instance_valid(snode):
					snode.position += svel * delta
					var ss: float = maxf(0.15, 1.0 - t_rat)
					snode.scale = Vector3(ss, ss, ss)

	# 刷新过热黑烟
	for i in range(_smoke_puffs.size() - 1, -1, -1):
		var sp: Dictionary = _smoke_puffs[i]
		sp["life"] = float(sp["life"]) - delta
		var snode := sp.get("node") as Node3D
		if float(sp["life"]) <= 0.0 or snode == null or not is_instance_valid(snode):
			if snode != null and is_instance_valid(snode):
				snode.queue_free()
			_smoke_puffs.remove_at(i)
		else:
			var t_rat: float = 1.0 - (float(sp["life"]) / float(sp["max_life"]))
			snode.position += (sp["vel"] as Vector3) * delta
			var sc: float = 0.7 + t_rat * float(sp["grow"])
			snode.scale = Vector3.ONE * sc

	# 刷新爆炸闪光灯
	for i in range(_blast_flashes.size() - 1, -1, -1):
		var bf: Dictionary = _blast_flashes[i]
		bf["life"] = float(bf["life"]) - delta
		var lgt := bf.get("light") as OmniLight3D
		if float(bf["life"]) <= 0.0 or lgt == null or not is_instance_valid(lgt):
			if lgt != null and is_instance_valid(lgt):
				lgt.queue_free()
			_blast_flashes.remove_at(i)
		else:
			var frac: float = clampf(float(bf["life"]) / float(bf["max_life"]), 0.0, 1.0)
			lgt.light_energy = float(bf["base_energy"]) * frac * frac


func _update_hud(delta: float) -> void:
	var secs: int = ceili(maxf(0.0, _time_left))
	@warning_ignore("integer_division")
	var mm: int = secs / 60
	var ss: int = secs % 60
	var time_str: String = "%d:%02d" % [mm, ss]

	if _timer_lbl != null:
		_timer_lbl.text = time_str
		_timer_lbl.add_theme_color_override("font_color", Color("#ff5a45") if secs <= 10 else Color("#fff6de"))
	if _crt_timer_lbl != null:
		_crt_timer_lbl.text = time_str
		_crt_timer_lbl.modulate = Color("#ff5a45") if secs <= 10 else Color("#ffd966")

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
		var hval: float = clampf(float((_stations[_local_pid] as Dictionary)["heat"]), 0.0, 100.0)
		_heat_bar.value = hval
		if _heat_fill_sb != null:
			if hval >= 75.0:
				_heat_fill_sb.bg_color = Color("#ff3b30")
				_heat_fill_sb.border_color = Color("#ff9f80")
			elif hval >= 45.0:
				_heat_fill_sb.bg_color = Color("#ff8c1a")
				_heat_fill_sb.border_color = Color("#ffd646")
			else:
				_heat_fill_sb.bg_color = Color("#d99a1e")
				_heat_fill_sb.border_color = Color("#ffe082")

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
