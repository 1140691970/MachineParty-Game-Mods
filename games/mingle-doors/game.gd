extends Node3D

## 《绝命抢房 / Mingle Doors》
## 机械狂欢 × 鱿鱼游戏三部曲（第一作 · 纯粹规则平衡版）
## 核心玩法：
## 1. 鼠标 360° 环顾四周，每扇亮灯防爆门上方都会随机显示【允许进入的人数】（如 1 / 2 / 3）。
## 2. 倒计时结束关门结算：房内人数必须【正好等于门上数字】才存活！多了、少了或留在门外全部淘汰！
## 3. 结算存活后安全门重新开启【5 秒撤离时间】：必须走出房间回到大厅，5 秒后门彻底关闭，滞留房内直接出局！
## 4. 随后重新随机开门与门上数字，循环博弈，直至仅剩最后 1 人存活或全员出局，游戏结束！

signal round_finished(scores: Dictionary)

# ---------------------------------------------------------------------------
# Godot 4.5 骨骼修改器：在 AnimationPlayer 之后执行，确保推人时双臂严格朝正前方平推
# ---------------------------------------------------------------------------
class _ShoveArmModifier extends SkeletonModifier3D:
	var visual_ref: Node3D = null
	var shove_weight: float = 0.0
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
		if shove_weight <= 0.005:
			return
		var sk: Skeleton3D = get_skeleton()
		if sk == null or visual_ref == null or not is_instance_valid(visual_ref):
			return
		if not sk.is_inside_tree() or not visual_ref.is_inside_tree():
			return
		_cache_bones(sk)
		var w: float = clampf(shove_weight, 0.0, 1.0)
		_aim_seg(sk, _u_l, _f_l, Vector3(0.14, 0.04, 1.0), 0.96 * w)
		_aim_seg(sk, _f_l, _h_l, Vector3(0.04, 0.06, 1.0), 0.98 * w)
		_aim_seg(sk, _u_r, _f_r, Vector3(-0.14, 0.04, 1.0), 0.96 * w)
		_aim_seg(sk, _f_r, _h_r, Vector3(-0.04, 0.06, 1.0), 0.98 * w)


# ---------------------------------------------------------------------------
# 回合、视角与物理常量
# ---------------------------------------------------------------------------
const COUNTDOWN_TIME := 3.0
const SPIN_DURATION := 4.2        # 转盘转动 + 随机重置房间数字
const SCRAMBLE_DURATION := 9.0    # 环顾四周看数字 + 抢房凑人数
const RESOLVE_DURATION := 1.4     # 无人淘汰时的短暂结算缓冲
const EVACUATE_DURATION := 5.0    # 存活者必须在 5 秒内离开房间并回到中央圆盘！
const TURRET_RAIL_R := 11.4       # 顶部环形激光炮轨道半径
const TURRET_Y := 10.2            # 顶部激光炮悬吊高度
const EXEC_LEAD_IN := 0.65        # 切到激光枪视角后的瞄准锁定前摇
const EXEC_HOLD_OUT := 0.85       # 最后一枪倒地后的停留时间
const NET_SYNC_INTERVAL := 0.05

# 鼠标 360° 环绕第三人称视角参数
const TP_CAM_DIST := 6.4
const TP_CAM_PIVOT_Y := 1.52
const TP_CAM_PITCH := -0.28
const MOUSE_SENS := 0.0032

# 场地几何参数（严格解析碰撞，零穿墙零卡角）
const R_DISC := 8.6
const R_HUB := 1.96       # 转盘中心机械底座半径（不可穿过）
const R_WALL := 13.4
const R_ROOM_BACK := 18.4
const ROOM_COUNT := 8
const ROOM_HALF_W := 2.25
const DOOR_HALF_W := 1.32
const PLAYER_R := 0.44
const BODY_MIN_DIST := 0.88      # 角色实体最小水平间距（严禁重叠）
const BODY_HEIGHT_GAP := 1.45    # 跳跃高度差超过此值时空中不互相阻挡
const CROWD_NUDGE_FACTOR := 0.30 # 挤人时传递给被挤玩家的柔和速度比例（参考扫雷挤人手感）
const CROWD_NUDGE_MAX := 2.6     # 单次挤人最大附加挪动速度（避免把人直接撞飞）

# 房内风扇风力参数（防止长期贴后墙龟缩，同时照顾刚进房的新人更容易冲入推人）
const WIND_BASE_SPEED := 4.35    # 基础向外吹风速度（低于跑步速度 8.4，按住前进仍可顶风深入）
const WIND_ENTRY_RAMP := 2.20    # 刚进房间时的风力缓升时长（秒）：前 2.2s 风劲由弱渐强
const WIND_ENTRY_MIN_MULT := 0.22 # 刚进门瞬间仅受 22% 风劲，方便后来者顺畅冲入推人
const WIND_DEPTH_MIN_MULT := 0.65 # 靠近门口处的风力倍率
const WIND_DEPTH_MAX_MULT := 1.55 # 紧贴后墙风扇口处的强风倍率（杜绝贴最内层龟缩）
const WIND_EVAC_SPEED := 14.5     # 撤离阶段风扇强力吹风速度（直接把房内存活玩家吹出房间门）

# 移动与推人手感
const MOVE_SPEED := 8.4
const GRAVITY := 25.0
const SHOVE_RANGE := 1.85
const SHOVE_LAT_MAX := 0.72
const SHOVE_MIN_DOT := 0.72
const SHOVE_MAX_DY := 1.25
const SHOVE_COOLDOWN := 0.68
const SHOVE_IMPULSE := 13.6
const STUN_TIME := 0.55

# 积分常量（按存活轮数 + 最终胜者精准排名）
const PTS_SURVIVE_ROUND := 100
const PTS_EVACUATE_OK := 30
const PTS_SHOVE_HIT := 10
const PTS_LAST_SURVIVOR := 200

# 官方《机械狂欢》资产路径
const MP_TEX_FLOOR := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba floor5.png"
const MP_TEX_WALL := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba walls1.png"
const MP_TEX_BRICK := "res://minigames/burn_recycle/models/burn recycle visuals6/burn recycle visuals6_burn and recycle brick wall bake.png"
const MP_TEX_HEAVY_RUST := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust2.png"
const MP_TEX_DARK_METAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_shotgun device metal darkened3.png"
const MP_TEX_METAL_PLATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_metal plate1.png"
const MP_TEX_PIPES := "res://minigames/forklift_certified/models/forklift certified visuals1/forklift certified visuals1_fc pipes2.png"

const MP_SFX_SHOVE := "res://audio/unique/disco dodge/dd shove.ogg"
const MP_SFX_SCORE := "res://audio/sfx/ding.wav"
const MP_SFX_GEAR := "res://audio/sfx/manufacture_gun_pickup_gear.ogg"

const MP_CHAR_GLB := "res://minigames/exploding_collar_race/models/main character2/main character2.glb"
const MP_GLB_FAN := "res://minigames/smoke_break/models/smoke break fan1/smoke break fan1.glb"
const MP_IDLE := "res://animations/standing_idle_dynamic.res"
const MP_RUN_FALLBACK := "res://minigames/knife_at_the_office/animations/infected_running.res"
const MP_FONT := "res://fonts/Terminal F4.ttf"
const MP_HANDS_TEX := "res://minigames/exploding_collar_race/models/main character2/main character2_main character hands boots.png"
const MP_EYES_TEX := "res://minigames/exploding_collar_race/models/main character2/main character2_main character eye open.png"
const MP_SUIT_COLOR_NAMES := ["red", "blue", "green", "yellow", "purple"]
const MP_SUIT_TEX := [
	"res://modules/character_customization/character_customization_textures/main character painted blue.png",
	"res://modules/character_customization/character_customization_textures/main character painted purple.png",
	"res://modules/character_customization/character_customization_textures/main character painted green.png",
	"res://modules/character_customization/character_customization_textures/main character painted red.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://models/intermission intro2/intermission intro2_main character2_main character white.png",
	"res://modules/character_customization/character_customization_textures/main character painted yellow.png",
]
const MP_SUIT_TINTS := [
	Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE,
	Color.WHITE, Color(1.0, 0.62, 0.26), Color(0.32, 0.92, 0.96), Color.WHITE,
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
	"tophat": 0, "traffic_cone": 1, "rubiks_cube": 2, "maska_helmet": 3,
	"beer_hat": 4, "cap_blade": 5, "drill_sgt_hat": 6, "hard_hat": 7,
}
const MP_GLASSES_MAP := {
	0: {"path": "res://models/character cosmetics/cosmetic_glasses sunglasses/cosmetic_glasses sunglasses.glb", "tf": Transform3D(Basis(Vector3(-0.000494335, -0.00512526, 0.999987), Vector3(-0.0133705, 0.999898, 0.00511819), Vector3(-0.99991, -0.0133678, -0.000562828)), Vector3(0.249448, 0.222335, 6.0644e-05))},
	5: {"path": "res://models/character cosmetics/cosmetic_reading glasses/cosmetic_reading glasses.glb", "tf": Transform3D(Basis(Vector3(0.00952975, -0.0227329, 0.999696), Vector3(-0.141247, 0.989687, 0.0238517), Vector3(-0.989929, -0.141432, 0.00622053)), Vector3(0.253487, 0.231504, -0.0139316))},
}
const MP_GLASSES_BY_NAME := {"sunglasses": 0, "reading_glasses": 5}

# 核心状态机：开局 -> 转盘重置 -> 抢房 -> 激光枪处决 -> 5秒撤离回圆盘 -> 激光枪处决 -> 循环直至剩 1 人或全灭
enum Phase { INTRO, SPIN, SCRAMBLE, RESOLVE, EXECUTION, EVACUATE, ENDED }

# 场景节点与缓存
var _arena_root: Node3D = null
var _disc_node: Node3D = null
var _players_root: Node3D = null
var _props_root: Node3D = null
var _fx_root: Node3D = null
var _cam: Camera3D = null
var _center_gantry: Node3D = null
var _center_sign_num: Label3D = null
var _guide_arrow: Node3D = null
var _disc_rim_mat: StandardMaterial3D = null
var _disc_barrier: MeshInstance3D = null
var _disc_barrier_mat: ShaderMaterial = null
var _disc_barrier_frac: float = 1.0
var _turret_carriage: Node3D = null
var _turret_head: Node3D = null
var _turret_muzzle: Node3D = null
var _turret_beacon_mat: StandardMaterial3D = null
var _laser_beam: Node3D = null
var _laser_muzzle_light: OmniLight3D = null
var _laser_hit_light: OmniLight3D = null

var _res_cache: Dictionary = {}
var _mat_cache: Dictionary = {}
var _mp_pck_ready: int = -1
var _mp_char_scene_cache: PackedScene = null
var _cjk_font: Font = null

var _sfx_shove: AudioStreamPlayer = null
var _sfx_score: AudioStreamPlayer = null
var _sfx_gear: AudioStreamPlayer = null
var _sfx_laser: AudioStreamPlayer = null

# 对局状态
var _actors: Dictionary = {}        # pid -> Node3D (官方 GLB 校验必需)
var _players: Dictionary = {}       # pid -> Dictionary
var _scores: Dictionary = {}        # pid -> int
var _rooms: Array = []              # 8 间工业安全房（每间独立目标人数 target！）
var _fx_rings: Array = []
var _popups: Array = []
var _flash_lights: Array = []

var _active: bool = false
var _ended: bool = false
var _is_server_sim: bool = true
var _local_pid: int = 1
var _phase: int = Phase.INTRO
var _phase_t: float = COUNTDOWN_TIME
var _round_idx: int = 1
var _open_door_count: int = 0
var _total_safe_slots: int = 0
var _disc_yaw: float = 0.0
var _net_disc_yaw: float = 0.0
var _disc_ang_vel: float = 0.0
var _sim_time: float = 0.0
var _net_sync_acc: float = 0.0
var _input_send_acc: float = 0.0
var _last_top_lbl_txt: String = ""
var _last_top_border_col: Color = Color.TRANSPARENT
var _last_disc_rim_phase: int = -1
var _score_hud_acc: float = 0.0
var _fx_ring_mesh: TorusMesh = null
var _last_center_txt: String = ""
var _last_center_col: Color = Color.TRANSPARENT
var _shake_trauma: float = 0.0
var _cam_yaw: float = 0.0
var _cam_pitch: float = TP_CAM_PITCH
var _cam_eff_dist: float = TP_CAM_DIST
var _cam_view_room_idx: int = -1
var _spectate_pid: int = -1
var _exec_steps: Array = []         # 逐房核查 + 门外处决步骤队列
var _exec_cur_step: Dictionary = {} # 当前正在核查的房间或大厅处决步骤
var _exec_next_phase: int = Phase.EVACUATE
var _exec_shot_timer: float = 0.0
var _exec_shot_interval: float = 0.45
var _exec_hold_t: float = 0.0
var _exec_aim_pos: Vector3 = Vector3(0.0, 1.0, 0.0)
var _exec_cam_mode: int = 0         # 0=顶部180°全景俯射视角, 1=房间内部无遮挡视角
var _exec_room_idx: int = -1        # 当前核查的房间索引
var _exec_hall_dir: Vector2 = Vector2.RIGHT  # 当前 180° 方位朝向
var _exec_banner: String = ""       # 同步给全员的核查/处决状态文案
var _turret_angle: float = 0.0
var _laser_beam_t: float = 0.0
var _laser_beam_from: Vector3 = Vector3.ZERO
var _laser_beam_to: Vector3 = Vector3.ZERO

# 输入缓冲
var _pending_shove: bool = false
var _remote_inputs: Dictionary = {}

# HUD
var _hud_layer: CanvasLayer = null
var _danger_vignette: ColorRect = null
var _danger_vignette_mat: ShaderMaterial = null
var _danger_strength: float = 0.0
var _danger_tint: Color = Color(0.92, 0.12, 0.24, 1.0)
var _top_lbl: Label = null
var _top_style: StyleBoxFlat = null
var _score_panel: PanelContainer = null
var _score_vbox: VBoxContainer = null
var _score_rows: Array = []
var _score_sig: String = ""


func _ready() -> void:
	_build_environment()
	_build_audio()
	_build_hud()


func _teardown_game() -> void:
	_active = false
	_ended = true
	_disc_ang_vel = 0.0
	set_process(false)
	set_physics_process(false)
	set_process_unhandled_input(false)
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _cam != null and is_instance_valid(_cam):
		_cam.current = false
	_clear_dynamic_nodes()
	for n in [_disc_node, _arena_root, _hud_layer, _players_root, _props_root, _fx_root, _sfx_shove, _sfx_score, _sfx_gear, _sfx_laser]:
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	_disc_node = null
	_arena_root = null
	_hud_layer = null
	_players_root = null
	_props_root = null
	_fx_root = null
	_cam = null
	_center_gantry = null
	_center_sign_num = null
	_guide_arrow = null
	_disc_rim_mat = null
	_disc_barrier = null
	_disc_barrier_mat = null
	_disc_barrier_frac = 0.0
	_turret_carriage = null
	_turret_head = null
	_turret_muzzle = null
	_turret_beacon_mat = null
	_laser_beam = null
	_laser_muzzle_light = null
	_laser_hit_light = null
	_top_lbl = null
	_top_style = null
	_score_panel = null
	_score_vbox = null
	_danger_vignette = null
	_danger_vignette_mat = null
	_sfx_shove = null
	_sfx_score = null
	_sfx_gear = null
	_sfx_laser = null
	_rooms.clear()
	_score_rows.clear()
	_remote_inputs.clear()
	_exec_steps.clear()
	_exec_cur_step.clear()
	_mat_cache.clear()
	_res_cache.clear()
	_fx_ring_mesh = null
	_mp_char_scene_cache = null
	_cjk_font = null


func _exit_tree() -> void:
	_teardown_game()


# ---------------------------------------------------------------------------
# 官方资产与字体加载工具
# ---------------------------------------------------------------------------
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
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	for c in [exe_dir.path_join("Machine Party.pck")]:
		if FileAccess.file_exists(c) and ProjectSettings.load_resource_pack(c, false):
			if ResourceLoader.exists(MP_CHAR_GLB):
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
	var r = _mp_opt(MP_CHAR_GLB)
	if r is PackedScene:
		_mp_char_scene_cache = r as PackedScene
		return _mp_char_scene_cache
	return null


func _get_font() -> Font:
	if _cjk_font != null:
		return _cjk_font
	var ff := FontFile.new()
	var loaded := false
	for p in [
		"C:/Windows/Fonts/msyhbd.ttc",
		"C:/Windows/Fonts/msyh.ttc",
		"C:/Windows/Fonts/simhei.ttf",
		"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
		"/usr/share/fonts/truetype/noto/NotoSansCJK-Bold.ttc",
	]:
		if FileAccess.file_exists(p) and ff.load_dynamic_font(p) == OK:
			loaded = true
			break
	if loaded:
		var base = _mp_opt(MP_FONT)
		if base is Font:
			var fv := FontVariation.new()
			fv.base_font = base as Font
			fv.fallbacks = [ff]
			_cjk_font = fv
			return _cjk_font
		_cjk_font = ff
		return _cjk_font
	var fb = _mp_opt(MP_FONT)
	_cjk_font = (fb as Font) if fb is Font else ThemeDB.fallback_font
	return _cjk_font


func _is_bot_peer(pid: int, is_local: bool) -> bool:
	if is_local:
		return false
	if pid >= 2147480000 or pid < 0:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var bots = (meta as Dictionary).get("bots", {})
			if bots is Dictionary and ((bots as Dictionary).has(pid) or (bots as Dictionary).has(str(pid))):
				return true
	var is_online: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	if not is_online:
		return true
	var peers := multiplayer.get_peers()
	if pid != 1 and not peers.has(pid):
		return true
	return false


# ---------------------------------------------------------------------------
# 写实 PBR 材质与官方三平面贴图构建器
# ---------------------------------------------------------------------------
func _make_noise_tex(seed_val: int, freq: float, as_normal: bool = false, bump: float = 3.5) -> NoiseTexture2D:
	var key := "noise_%d_%d_%s_%d" % [seed_val, int(round(freq * 100.0)), "n" if as_normal else "r", int(round(bump * 10.0))]
	if _mat_cache.has(key):
		return _mat_cache[key] as NoiseTexture2D
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.fractal_octaves = 2
	fn.frequency = freq
	var tex := NoiseTexture2D.new()
	tex.width = 64
	tex.height = 64
	tex.seamless = true
	tex.as_normal_map = as_normal
	if as_normal:
		tex.bump_strength = bump
	tex.noise = fn
	_mat_cache[key] = tex
	return tex


func _pbr_mat(col: Color, rough: float = 0.62, metal: float = 0.20, noise_seed: int = 0, freq: float = 0.08, bump: float = 2.8, emit: Color = Color.BLACK, emit_e: float = 0.0, alpha: float = 1.0, unique: bool = false) -> StandardMaterial3D:
	var key := "%s_%.2f_%.2f_%d_%s_%.2f_%.2f" % [col.to_html(), rough, metal, noise_seed, emit.to_html(), emit_e, alpha]
	if not unique and _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.roughness = rough
	m.metallic = metal
	if noise_seed != 0:
		m.normal_enabled = true
		m.normal_texture = _make_noise_tex(noise_seed, freq, true, bump)
		m.roughness_texture = _make_noise_tex(noise_seed + 77, freq * 0.8, false)
	if alpha < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emit_e > 0.001:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	if not unique:
		_mat_cache[key] = m
	return m


func _mp_tex_mat(tex_path: String, fallback_col: Color, rough: float, metal: float, uv_scale: Vector3 = Vector3(0.32, 0.32, 0.32), tint: Color = Color.WHITE, noise_seed: int = 0, unique: bool = false) -> StandardMaterial3D:
	var key := "mpt_%s_%s_%.2f_%.2f_%d" % [tex_path, tint.to_html(), rough, metal, noise_seed]
	if not unique and _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	var tex = _mp_opt(tex_path)
	if tex is Texture2D:
		m.albedo_texture = tex as Texture2D
		m.albedo_color = tint
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = uv_scale
	else:
		m.albedo_color = fallback_col
	m.roughness = rough
	m.metallic = metal
	if noise_seed != 0:
		m.normal_enabled = true
		m.normal_texture = _make_noise_tex(noise_seed, 0.12, true, 2.4)
		m.normal_scale = 0.55
	if not unique:
		_mat_cache[key] = m
	return m


func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, top_r: float, bot_r: float, h: float, pos: Vector3, mat: Material, segs: int = 24, shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_torus(parent: Node3D, inner_r: float, outer_r: float, pos: Vector3, mat: Material, rings: int = 32, ring_segs: int = 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner_r
	tm.outer_radius = outer_r
	tm.rings = rings
	tm.ring_segments = ring_segs
	mi.mesh = tm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------------------
# 1. 写实工业综艺转盘大厅（官方贴图 + 8 扇独立数字防爆安全门 + 悬吊钢架）
# ---------------------------------------------------------------------------
func _create_carousel_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;

uniform float u_radius = 8.6;
varying vec3 v_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void vertex() {
	v_pos = VERTEX;
}

void fragment() {
	vec2 p = v_pos.xz;
	float r = length(p);
	float rn = clamp(r / max(u_radius, 0.1), 0.0, 1.0);
	float ang = atan(p.y, p.x);
	float sector = floor(mod((ang + 3.14159265) / 6.2831853 * 8.0, 8.0));
	float even_sec = mod(sector, 2.0);

	float grit = hash21(floor(p * 10.0)) * 0.04;
	vec3 plate_a = vec3(0.24, 0.27, 0.31) + grit;
	vec3 plate_b = vec3(0.29, 0.32, 0.36) + grit;
	vec3 col = mix(plate_a, plate_b, even_sec);

	float hazard_band = step(0.90, rn) * step(rn, 0.985);
	float stripe = step(0.5, fract((ang * 16.0 / 3.14159265) + rn * 4.0));
	vec3 hazard_col = mix(vec3(0.12, 0.13, 0.15), vec3(0.84, 0.62, 0.12), stripe);
	col = mix(col, hazard_col, hazard_band);

	float seam = smoothstep(0.016, 0.0, abs(fract(rn * 4.0) - 0.5));
	float spoke = smoothstep(0.024, 0.0, abs(sin(ang * 4.0))) * step(0.26, rn) * (1.0 - hazard_band);
	float pink_ring = smoothstep(0.018, 0.0, abs(rn - 0.86));
	float teal_ring = smoothstep(0.016, 0.0, abs(rn - 0.34));

	col = mix(col, vec3(0.11, 0.13, 0.15), seam * 0.65 + spoke * 0.60);
	col = mix(col, vec3(0.92, 0.24, 0.50), pink_ring * 0.90);
	col = mix(col, vec3(0.16, 0.80, 0.72), teal_ring * 0.90);

	ALBEDO = col;
	ROUGHNESS = mix(0.62, 0.42, even_sec * 0.5 + hazard_band * 0.5);
	METALLIC = mix(0.38, 0.12, hazard_band);
	EMISSION = vec3(0.92, 0.24, 0.50) * (pink_ring * 0.30) + vec3(0.16, 0.80, 0.72) * (teal_ring * 0.25);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter("u_radius", R_DISC)
	return sm


func _strip_prop_collisions(node: Node) -> void:
	if node == null:
		return
	for ch in node.get_children():
		if ch is CollisionObject3D or ch is CollisionShape3D:
			ch.queue_free()
		else:
			_strip_prop_collisions(ch)


func _create_disc_barrier_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform vec3 u_color : source_color = vec3(0.18, 0.90, 0.74);
uniform float u_alpha = 0.42;
void fragment() {
	float y = 1.0 - UV.y;
	float base_glow = smoothstep(0.28, 0.0, y);
	float top_fade = smoothstep(1.0, 0.55, y);
	float scan = 0.72 + 0.28 * sin(y * 34.0 - TIME * 4.5);
	float diag = step(0.55, fract(UV.x * 24.0 + y * 2.2 - TIME * 0.25));
	float stripe_band = smoothstep(0.22, 0.02, y) * diag * 0.45;
	float alpha = (0.16 * top_fade * scan + base_glow * 0.36 + stripe_band) * u_alpha;
	ALBEDO = u_color + vec3(0.18) * base_glow;
	ALPHA = clamp(alpha, 0.0, 0.72);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


func _build_environment() -> void:
	_arena_root = Node3D.new()
	_arena_root.name = "Arena"
	add_child(_arena_root)

	_players_root = Node3D.new()
	_players_root.name = "Players"
	add_child(_players_root)

	_props_root = Node3D.new()
	_props_root.name = "Props"
	add_child(_props_root)

	_fx_root = Node3D.new()
	_fx_root.name = "FX"
	add_child(_fx_root)

	# 写实通透的工业片场光照
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.22, 0.32)
	sky_mat.sky_horizon_color = Color(0.36, 0.42, 0.50)
	sky_mat.ground_bottom_color = Color(0.12, 0.13, 0.15)
	sky_mat.ground_horizon_color = Color(0.24, 0.27, 0.31)
	sky_mat.sun_angle_max = 12.0
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.75
	env.ambient_light_color = Color(0.76, 0.82, 0.90)
	env.ambient_light_energy = 0.78
	env.fog_enabled = true
	env.fog_light_color = Color(0.26, 0.30, 0.36)
	env.fog_density = 0.0022
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.02
	env.glow_enabled = false
	env.ssr_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.sdfgi_enabled = false
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.02
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.04
	var we := WorldEnvironment.new()
	we.environment = env
	_arena_root.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_color = Color(1.0, 0.94, 0.86)
	sun.light_energy = 1.32
	sun.shadow_enabled = true
	sun.shadow_blur = 1.25
	sun.directional_shadow_max_distance = 62.0
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.3
	_arena_root.add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-34.0, 145.0, 0.0)
	rim.light_color = Color(0.68, 0.82, 1.0)
	rim.light_energy = 0.56
	_arena_root.add_child(rim)

	_cam = Camera3D.new()
	_cam.name = "ThirdPersonCamera"
	_cam.fov = 62.0
	_cam.near = 0.12
	_cam.far = 120.0
	_cam.position = Vector3(0.0, 3.6, -6.4)
	_arena_root.add_child(_cam)
	_cam.current = true

	var floor_mat := _mp_tex_mat(MP_TEX_FLOOR, Color("#3a404a"), 0.78, 0.14, Vector3(0.28, 0.28, 0.28), Color(0.84, 0.88, 0.92), 101)
	var wall_brick_mat := _mp_tex_mat(MP_TEX_BRICK, Color("#3e3836"), 0.86, 0.06, Vector3(0.24, 0.24, 0.24), Color(0.82, 0.80, 0.78), 202)
	var wall_panel_mat := _mp_tex_mat(MP_TEX_WALL, Color("#363d48"), 0.72, 0.22, Vector3(0.30, 0.30, 0.30), Color(0.86, 0.90, 0.95), 303)
	var dark_steel := _mp_tex_mat(MP_TEX_DARK_METAL, Color("#2b313a"), 0.48, 0.65, Vector3(0.45, 0.45, 0.45), Color(0.90, 0.92, 0.96), 404)
	var rust_steel := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color("#5a3b2c"), 0.72, 0.45, Vector3(0.40, 0.40, 0.40), Color(0.85, 0.82, 0.78), 505)
	var metal_plate := _mp_tex_mat(MP_TEX_METAL_PLATE, Color("#49525e"), 0.50, 0.58, Vector3(0.40, 0.40, 0.40), Color(0.88, 0.91, 0.96), 606)
	var pipe_mat := _mp_tex_mat(MP_TEX_PIPES, Color("#485460"), 0.52, 0.55, Vector3(0.45, 0.45, 0.45), Color.WHITE, 707)
	var hazard_yellow := _pbr_mat(Color("#d9a224"), 0.50, 0.22, 808, 0.12, 2.0, Color("#d9a224"), 0.12)
	var lamp_warm := _pbr_mat(Color("#ffe2a8"), 0.22, 0.05, 0, 0.1, 1.0, Color("#ffd078"), 1.35)
	var squid_pink := _pbr_mat(Color("#e82e74"), 0.32, 0.20, 0, 0.1, 1.0, Color("#ff3884"), 0.55)

	# 1. 外圈混凝土地板 + 中央圆盘安全区边缘光环
	_add_cyl(_arena_root, R_WALL + 0.6, R_WALL + 1.2, 1.2, Vector3(0.0, -0.62, 0.0), floor_mat, 48, false)
	_disc_rim_mat = _pbr_mat(Color("#2ce8b5"), 0.28, 0.35, 0, 0.1, 1.0, Color("#2ce8b5"), 0.25, 1.0, true)
	_add_torus(_arena_root, R_DISC - 0.06, R_DISC + 0.30, Vector3(0.0, 0.03, 0.0), _disc_rim_mat, 48, 8)
	# 倒计时封锁光幕护栏（单 Mesh + 极简透明 Shader，倒计时结束自动收起隐藏，游戏结束随 _arena_root 销毁）
	_disc_barrier_mat = _create_disc_barrier_shader()
	var bm := CylinderMesh.new()
	bm.top_radius = R_DISC + 0.04
	bm.bottom_radius = R_DISC + 0.04
	bm.height = 2.55
	bm.radial_segments = 48
	bm.rings = 1
	bm.cap_top = false
	bm.cap_bottom = false
	_disc_barrier = MeshInstance3D.new()
	_disc_barrier.name = "DiscLockBarrier"
	_disc_barrier.mesh = bm
	_disc_barrier.material_override = _disc_barrier_mat
	_disc_barrier.position = Vector3(0.0, 1.275, 0.0)
	_disc_barrier.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arena_root.add_child(_disc_barrier)
	_disc_barrier_frac = 1.0
	_add_torus(_arena_root, R_WALL - 0.18, R_WALL + 0.10, Vector3(0.0, 0.02, 0.0), hazard_yellow, 48, 8)

	# 2. 中央机械旋转转盘
	_disc_node = Node3D.new()
	_disc_node.name = "CarouselDisc"
	_arena_root.add_child(_disc_node)
	_add_cyl(_disc_node, R_DISC, R_DISC, 0.7, Vector3(0.0, -0.35, 0.0), _create_carousel_shader(), 48, false)
	_add_cyl(_disc_node, 1.55, 1.90, 0.38, Vector3(0.0, 0.19, 0.0), dark_steel, 24, true)
	_add_cyl(_disc_node, 1.15, 1.35, 0.52, Vector3(0.0, 0.55, 0.0), metal_plate, 20, true)
	_add_torus(_disc_node, 1.48, 1.66, Vector3(0.0, 0.40, 0.0), squid_pink, 24, 8)
	for k in range(8):
		var ka: float = float(k) * TAU / 8.0
		var rib := _add_box(_disc_node, Vector3(0.28, 0.09, 6.2), Vector3(cos(ka) * 4.8, 0.04, sin(ka) * 4.8), dark_steel, false)
		rib.rotation.y = -ka + PI * 0.5
		_add_cyl(_disc_node, 0.14, 0.16, 0.24, Vector3(cos(ka) * 1.45, 0.46, sin(ka) * 1.45), rust_steel, 8, false)

	# 3. 空中悬吊工业钢架大屏
	var gantry := Node3D.new()
	gantry.position = Vector3(0.0, 5.4, 0.0)
	_arena_root.add_child(gantry)
	_center_gantry = gantry
	_add_torus(gantry, 2.35, 2.65, Vector3(0.0, 1.45, 0.0), dark_steel, 28, 8)
	_add_torus(gantry, 2.58, 2.74, Vector3(0.0, 1.45, 0.0), squid_pink, 28, 6)
	for ci in range(4):
		var ca: float = float(ci) * TAU / 4.0 + PI * 0.25
		_add_cyl(gantry, 0.07, 0.07, 10.0, Vector3(cos(ca) * 2.5, 6.45, sin(ca) * 2.5), dark_steel, 8, false)
		_add_box(gantry, Vector3(0.32, 0.18, 0.32), Vector3(cos(ca) * 2.5, 1.30, sin(ca) * 2.5), lamp_warm, false)

	_center_sign_num = Label3D.new()
	_center_sign_num.text = ""
	_center_sign_num.visible = false
	_center_sign_num.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_center_sign_num.font_size = 96
	_center_sign_num.pixel_size = 0.012
	_center_sign_num.outline_size = 16
	_center_sign_num.outline_modulate = Color(0.04, 0.05, 0.08, 0.98)
	_center_sign_num.modulate = Color("#ffe066")
	_center_sign_num.position = Vector3(0.0, -2.15, 0.0)
	_center_sign_num.font = _get_font()
	gantry.add_child(_center_sign_num)

	# 4. 高空环形工业管道、桁架与顶部处决激光枪轨道
	_add_torus(_arena_root, R_WALL + 0.35, R_WALL + 0.72, Vector3(0.0, 6.2, 0.0), pipe_mat, 40, 8)
	_add_torus(_arena_root, R_WALL + 0.80, R_WALL + 1.05, Vector3(0.0, 5.6, 0.0), dark_steel, 40, 8)
	_add_torus(_arena_root, TURRET_RAIL_R - 0.24, TURRET_RAIL_R + 0.24, Vector3(0.0, TURRET_Y + 0.58, 0.0), dark_steel, 48, 10)
	_add_torus(_arena_root, TURRET_RAIL_R - 0.08, TURRET_RAIL_R + 0.08, Vector3(0.0, TURRET_Y + 0.36, 0.0), squid_pink, 48, 6)

	# 顶部可滑行工业处决激光枪
	_turret_carriage = Node3D.new()
	_turret_carriage.name = "OverheadLaserTurret"
	_turret_carriage.position = Vector3(TURRET_RAIL_R, TURRET_Y, 0.0)
	_arena_root.add_child(_turret_carriage)
	_add_box(_turret_carriage, Vector3(1.10, 0.42, 1.10), Vector3(0.0, 0.42, 0.0), dark_steel, true)
	_add_cyl(_turret_carriage, 0.55, 0.68, 0.48, Vector3(0.0, 0.02, 0.0), metal_plate, 16, true)
	_turret_beacon_mat = _pbr_mat(Color("#ff2a5f"), 0.22, 0.15, 0, 0.1, 1.0, Color("#ff2a5f"), 0.85, 1.0, true)
	_add_torus(_turret_carriage, 0.58, 0.72, Vector3(0.0, -0.18, 0.0), _turret_beacon_mat, 20, 6)

	_turret_head = Node3D.new()
	_turret_head.position = Vector3(0.0, -0.62, 0.0)
	_turret_carriage.add_child(_turret_head)
	_add_box(_turret_head, Vector3(0.86, 0.62, 1.28), Vector3(0.0, 0.0, 0.0), dark_steel, true)
	_add_box(_turret_head, Vector3(1.06, 0.34, 0.84), Vector3(0.0, 0.06, 0.14), rust_steel, false)
	_add_box(_turret_head, Vector3(0.20, 0.20, 0.92), Vector3(-0.48, -0.05, -0.25), hazard_yellow, false)
	_add_box(_turret_head, Vector3(0.20, 0.20, 0.92), Vector3(0.48, -0.05, -0.25), hazard_yellow, false)
	var barrel_outer := _add_cyl(_turret_head, 0.18, 0.23, 1.45, Vector3(0.0, -0.04, -1.25), metal_plate, 14, true)
	barrel_outer.rotation_degrees.x = 90.0
	var barrel_core := _add_cyl(_turret_head, 0.09, 0.11, 1.68, Vector3(0.0, -0.04, -1.38), _turret_beacon_mat, 12, false)
	barrel_core.rotation_degrees.x = 90.0
	var optic_lens := _add_cyl(_turret_head, 0.14, 0.14, 0.12, Vector3(0.0, 0.28, -0.62), _turret_beacon_mat, 12, false)
	optic_lens.rotation_degrees.x = 90.0
	_turret_muzzle = Node3D.new()
	_turret_muzzle.position = Vector3(0.0, -0.04, -2.22)
	_turret_head.add_child(_turret_muzzle)

	# 高能红色处决激光束（沿 -Z 方向长度为 1.0，发射时按实际距离缩放）
	_laser_beam = Node3D.new()
	_laser_beam.name = "LaserBeam"
	_laser_beam.visible = false
	_arena_root.add_child(_laser_beam)
	var beam_core_mat := StandardMaterial3D.new()
	beam_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_core_mat.albedo_color = Color(1.0, 0.94, 0.96, 1.0)
	var beam_core := _add_cyl(_laser_beam, 0.06, 0.06, 1.0, Vector3(0.0, 0.0, -0.5), beam_core_mat, 10, false)
	beam_core.rotation_degrees.x = 90.0
	var beam_glow_mat := StandardMaterial3D.new()
	beam_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_glow_mat.albedo_color = Color(1.0, 0.14, 0.36, 0.72)
	var beam_glow := _add_cyl(_laser_beam, 0.20, 0.20, 1.0, Vector3(0.0, 0.0, -0.5), beam_glow_mat, 12, false)
	beam_glow.rotation_degrees.x = 90.0

	_laser_muzzle_light = OmniLight3D.new()
	_laser_muzzle_light.light_color = Color("#ff2a5f")
	_laser_muzzle_light.light_energy = 0.0
	_laser_muzzle_light.omni_range = 8.5
	_arena_root.add_child(_laser_muzzle_light)

	_laser_hit_light = OmniLight3D.new()
	_laser_hit_light.light_color = Color("#ff2a5f")
	_laser_hit_light.light_energy = 0.0
	_laser_hit_light.omni_range = 10.5
	_arena_root.add_child(_laser_hit_light)

	# 5. 外圈 8 扇液压工业防爆安全门（每扇门独立大号 LED 数字牌 + 后墙官方排风扇）
	var fan_packed = _mp_opt(MP_GLB_FAN)
	var fan_back_mesh := CylinderMesh.new()
	fan_back_mesh.top_radius = 1.04
	fan_back_mesh.bottom_radius = 1.04
	fan_back_mesh.height = 0.06
	fan_back_mesh.radial_segments = 20
	var fan_back_mat := _pbr_mat(Color("#1a0e0e"), 0.92, 0.05)
	var fan_rim_mesh := TorusMesh.new()
	fan_rim_mesh.inner_radius = 0.96
	fan_rim_mesh.outer_radius = 1.18
	fan_rim_mesh.rings = 24
	fan_rim_mesh.ring_segments = 10
	_rooms.clear()
	for ri in range(ROOM_COUNT):
		var ang: float = float(ri) * TAU / float(ROOM_COUNT)
		var rdir := Vector2(cos(ang), sin(ang))
		var rright := Vector2(-sin(ang), cos(ang))

		var rnode := Node3D.new()
		rnode.rotation.y = -ang
		_arena_root.add_child(rnode)

		var room_depth: float = R_ROOM_BACK - R_WALL
		var rmid_x: float = R_WALL + room_depth * 0.5

		var rfloor_mat := _mp_tex_mat(MP_TEX_FLOOR, Color("#3a404a"), 0.78, 0.14, Vector3(0.32, 0.32, 0.32), Color(0.80, 0.84, 0.88), 101)
		_add_box(rnode, Vector3(room_depth, 0.30, ROOM_HALF_W * 2.0), Vector3(rmid_x, -0.14, 0.0), rfloor_mat, false)

		var thresh_mat := _pbr_mat(Color("#556677"), 0.32, 0.25, 0, 0.1, 1.0, Color("#556677"), 0.25, 1.0, true)
		_add_box(rnode, Vector3(0.28, 0.07, DOOR_HALF_W * 2.0), Vector3(R_WALL + 0.12, 0.03, 0.0), thresh_mat, false)

		# 每间房独立可透明材质组（仅在本地玩家进房/遮挡视线时开启半透明，平时保持不透明零额外开销）
		var rm_left_wall_mat := wall_panel_mat.duplicate() as StandardMaterial3D
		var rm_left_beam_mat := dark_steel.duplicate() as StandardMaterial3D
		var rm_right_wall_mat := wall_panel_mat.duplicate() as StandardMaterial3D
		var rm_right_beam_mat := dark_steel.duplicate() as StandardMaterial3D
		var rm_back_wall_mat := wall_brick_mat.duplicate() as StandardMaterial3D
		var rm_front_steel_mat := dark_steel.duplicate() as StandardMaterial3D
		var rm_front_rust_mat := rust_steel.duplicate() as StandardMaterial3D
		var rm_door_plate_mat := metal_plate.duplicate() as StandardMaterial3D
		var rm_door_hazard_mat := hazard_yellow.duplicate() as StandardMaterial3D

		_add_box(rnode, Vector3(room_depth, 3.10, 0.30), Vector3(rmid_x, 1.55, -ROOM_HALF_W - 0.15), rm_left_wall_mat, true)
		_add_box(rnode, Vector3(room_depth, 3.10, 0.30), Vector3(rmid_x, 1.55, ROOM_HALF_W + 0.15), rm_right_wall_mat, true)
		_add_box(rnode, Vector3(0.36, 3.25, ROOM_HALF_W * 2.0 + 0.60), Vector3(R_ROOM_BACK + 0.18, 1.62, 0.0), rm_back_wall_mat, true)

		# 后墙正中安装官方抽烟小游戏工业风扇（深色风道底板 + 中空外圈 + 突出前侧的5叶扇叶）+ 轻量级风流条纹
		var fan_back := MeshInstance3D.new()
		fan_back.mesh = fan_back_mesh
		fan_back.material_override = fan_back_mat
		fan_back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fan_back.rotation_degrees.z = 90.0
		fan_back.position = Vector3(R_ROOM_BACK - 0.04, 1.56, 0.0)
		rnode.add_child(fan_back)

		var fan_rim := MeshInstance3D.new()
		fan_rim.mesh = fan_rim_mesh
		fan_rim.material_override = rust_steel
		fan_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fan_rim.rotation_degrees.z = 90.0
		fan_rim.position = Vector3(R_ROOM_BACK - 0.14, 1.56, 0.0)
		rnode.add_child(fan_rim)

		var fan_mount := Node3D.new()
		fan_mount.position = Vector3(R_ROOM_BACK - 0.22, 1.56, 0.0)
		fan_mount.rotation_degrees.y = 90.0
		fan_mount.scale = Vector3(0.92, 0.92, 0.92)
		rnode.add_child(fan_mount)

		var fan_spinner: Node3D = null
		if fan_packed is PackedScene:
			var fan_inst := (fan_packed as PackedScene).instantiate() as Node3D
			_strip_prop_collisions(fan_inst)
			var fan_mesh := fan_inst.get_node_or_null("fan_002") as MeshInstance3D
			if fan_mesh != null:
				fan_mesh.position = Vector3(-0.034, 0.021, 0.0)
			fan_mount.add_child(fan_inst)
			fan_spinner = fan_inst
		else:
			var fb_fan := Node3D.new()
			for bi in range(5):
				var b := _add_box(fb_fan, Vector3(0.26, 0.88, 0.06), Vector3.ZERO, rust_steel, false)
				b.rotation_degrees.z = float(bi) * 72.0
			fan_mount.add_child(fb_fan)
			fan_spinner = fb_fan

		_add_box(rnode, Vector3(room_depth + 0.2, 0.24, 0.28), Vector3(rmid_x, 3.20, -ROOM_HALF_W), rm_left_beam_mat, false)
		_add_box(rnode, Vector3(room_depth + 0.2, 0.24, 0.28), Vector3(rmid_x, 3.20, ROOM_HALF_W), rm_right_beam_mat, false)

		# 液压门框 + 发光门楣灯箱
		_add_box(rnode, Vector3(0.48, 3.30, 0.42), Vector3(R_WALL, 1.65, -DOOR_HALF_W - 0.21), rm_front_steel_mat, true)
		_add_box(rnode, Vector3(0.48, 3.30, 0.42), Vector3(R_WALL, 1.65, DOOR_HALF_W + 0.21), rm_front_steel_mat, true)
		_add_cyl(rnode, 0.12, 0.14, 3.10, Vector3(R_WALL - 0.18, 1.55, -DOOR_HALF_W - 0.36), rm_front_rust_mat, 10, false)
		_add_cyl(rnode, 0.12, 0.14, 3.10, Vector3(R_WALL - 0.18, 1.55, DOOR_HALF_W + 0.36), rm_front_rust_mat, 10, false)
		var front_top_group := Node3D.new()
		rnode.add_child(front_top_group)
		_add_box(front_top_group, Vector3(0.62, 0.56, DOOR_HALF_W * 2.0 + 0.96), Vector3(R_WALL, 3.36, 0.0), rm_front_steel_mat, true)
		var lintel_mat := _pbr_mat(Color("#445566"), 0.25, 0.20, 0, 0.1, 1.0, Color("#445566"), 0.25, 1.0, true)
		_add_box(front_top_group, Vector3(0.68, 0.24, DOOR_HALF_W * 2.0 + 0.40), Vector3(R_WALL - 0.04, 3.14, 0.0), lintel_mat, false)

		var door_pivot := Node3D.new()
		door_pivot.position = Vector3(R_WALL, 1.45, 0.0)
		rnode.add_child(door_pivot)
		_add_box(door_pivot, Vector3(0.22, 2.86, DOOR_HALF_W * 2.0), Vector3.ZERO, rm_door_plate_mat, true)
		_add_box(door_pivot, Vector3(0.28, 0.18, DOOR_HALF_W * 1.92), Vector3(0.0, -0.95, 0.0), rm_door_hazard_mat, false)
		_add_box(door_pivot, Vector3(0.28, 0.14, DOOR_HALF_W * 1.92), Vector3(0.0, 0.0, 0.0), rm_front_steel_mat, false)
		_add_box(door_pivot, Vector3(0.28, 0.18, DOOR_HALF_W * 1.92), Vector3(0.0, 0.95, 0.0), rm_door_hazard_mat, false)

		# 超大高对比黑底 LED 门顶数字牌（独立 sign_group，进房后直接整块隐藏，出房恢复）
		var sign_group := Node3D.new()
		front_top_group.add_child(sign_group)
		var sign_bg_mat := _pbr_mat(Color("#0c1018"), 0.85, 0.05, 0, 0.08, 2.8, Color.BLACK, 0.0, 1.0, true)
		_add_box(sign_group, Vector3(0.14, 1.92, 2.76), Vector3(R_WALL - 0.42, 4.30, 0.0), sign_bg_mat, false)
		_add_box(sign_group, Vector3(0.10, 2.04, 2.88), Vector3(R_WALL - 0.36, 4.30, 0.0), lintel_mat, false)

		# 贴合黑底 LED 牌面朝向大厅（关闭 billboard 彻底杜绝斜角/仰视时文字穿进黑板被截断）
		var num_lbl := Label3D.new()
		num_lbl.text = "--"
		num_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		num_lbl.double_sided = false
		num_lbl.shaded = false
		num_lbl.font_size = 138
		num_lbl.pixel_size = 0.0135
		num_lbl.outline_size = 22
		num_lbl.outline_modulate = Color(0.02, 0.02, 0.04, 1.0)
		num_lbl.modulate = Color("#5a6674")
		num_lbl.position = Vector3(R_WALL - 0.55, 4.30, 0.0)
		num_lbl.rotation_degrees.y = -90.0
		num_lbl.font = _get_font()
		sign_group.add_child(num_lbl)

		var sub_lbl := Label3D.new()
		sub_lbl.text = ""
		sub_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		sub_lbl.double_sided = false
		sub_lbl.shaded = false
		sub_lbl.font_size = 44
		sub_lbl.pixel_size = 0.0092
		sub_lbl.outline_size = 12
		sub_lbl.outline_modulate = Color(0.02, 0.02, 0.04, 1.0)
		sub_lbl.modulate = Color("#5a6674")
		sub_lbl.position = Vector3(R_WALL - 0.55, 3.60, 0.0)
		sub_lbl.rotation_degrees.y = -90.0
		sub_lbl.font = _get_font()
		sign_group.add_child(sub_lbl)

		var wall_a: float = ang + TAU / float(ROOM_COUNT * 2)
		var wx: float = cos(wall_a) * (R_WALL + 0.20)
		var wz: float = sin(wall_a) * (R_WALL + 0.20)
		var rm_outer_brick_mat := wall_brick_mat.duplicate() as StandardMaterial3D
		var rm_outer_trim_mat := dark_steel.duplicate() as StandardMaterial3D
		var wseg := _add_box(_arena_root, Vector3(0.45, 4.40, 7.2), Vector3(wx, 2.20, wz), rm_outer_brick_mat, true)
		wseg.rotation.y = -wall_a
		var wtrim := _add_box(_arena_root, Vector3(0.55, 0.28, 7.2), Vector3(wx, 4.46, wz), rm_outer_trim_mat, false)
		wtrim.rotation.y = -wall_a
		var col_p := _add_box(_arena_root, Vector3(0.56, 6.40, 0.56), Vector3(cos(wall_a) * (R_WALL + 0.05), 3.20, sin(wall_a) * (R_WALL + 0.05)), rm_outer_trim_mat, true)
		col_p.rotation.y = -wall_a
		_add_box(_arena_root, Vector3(0.55, 0.22, 0.72), Vector3(cos(wall_a) * (R_WALL - 0.25), 5.65, sin(wall_a) * (R_WALL - 0.25)), lamp_warm, false)

		_rooms.append({
			"idx": ri,
			"ang": ang,
			"dir": rdir,
			"right": rright,
			"is_open": false,
			"target": 0,              # 本房间独立允许人数（0 = 本轮关闭）
			"door_open_frac": 0.0,
			"occupants": [],
			"status": 0,              # 0=关, 1=缺人, 2=正好达标, 3=超员, 4=撤离中
			"evac_open": false,       # 撤离阶段是否开启让存活者走出
			"door_mesh": door_pivot,
			"fan_spinner": fan_spinner,
			"floor_mat": rfloor_mat,
			"thresh_mat": thresh_mat,
			"lintel_mat": lintel_mat,
			"front_top_group": front_top_group,
			"sign_group": sign_group,
			"num_label": num_lbl,
			"sub_label": sub_lbl,
			"front_mats": [rm_front_steel_mat, rm_front_rust_mat, lintel_mat, rm_door_plate_mat, rm_door_hazard_mat, sign_bg_mat],
			"left_mats": [rm_left_wall_mat, rm_left_beam_mat],
			"right_mats": [rm_right_wall_mat, rm_right_beam_mat],
			"back_mats": [rm_back_wall_mat],
			"outer_mats": [rm_outer_brick_mat, rm_outer_trim_mat],
			"alpha_front": 1.0,
			"alpha_left": 1.0,
			"alpha_right": 1.0,
			"alpha_back": 1.0,
			"alpha_outer": 1.0,
		})

	# 6. 本地玩家脚下 3D 指引箭头（抢房时指向最近亮灯缺人门；撤离时指向大厅中心！）
	_guide_arrow = Node3D.new()
	var arr_mat := _pbr_mat(Color("#2ce8b5"), 0.25, 0.15, 0, 0.1, 1.0, Color("#2ce8b5"), 0.75, 1.0, true)
	var tip := _add_cyl(_guide_arrow, 0.01, 0.28, 0.54, Vector3(0.0, 0.18, -1.35), arr_mat, 3, false)
	tip.rotation_degrees.x = -90.0
	_add_box(_guide_arrow, Vector3(0.15, 0.06, 0.34), Vector3(0.0, 0.18, -0.96), arr_mat, false)
	_guide_arrow.set_meta("mat", arr_mat)
	_guide_arrow.visible = false
	_arena_root.add_child(_guide_arrow)


func _build_audio() -> void:
	_sfx_shove = _make_sfx(MP_SFX_SHOVE, -4.0)
	_sfx_score = _make_sfx(MP_SFX_SCORE, -6.0)
	_sfx_gear = _make_sfx(MP_SFX_GEAR, -5.0)
	_sfx_laser = AudioStreamPlayer.new()
	_sfx_laser.stream = _make_laser_wav()
	_sfx_laser.volume_db = -3.0
	add_child(_sfx_laser)


func _make_laser_wav() -> AudioStreamWAV:
	var sr := 22050
	var dur := 0.28
	var count := int(sr * dur)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	for i in range(count):
		var t := float(i) / float(count)
		var env := pow(1.0 - t, 1.8)
		var freq := lerpf(1450.0, 95.0, pow(t, 0.45))
		phase += TAU * freq / float(sr)
		var sig := sin(phase) * 0.58 + sin(phase * 2.02) * 0.22 + randf_range(-0.22, 0.22) * pow(1.0 - t, 2.6)
		var s16 := clampi(int(sig * env * 28000.0), -32767, 32767)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.data = data
	return wav


func _make_sfx(path: String, vol_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var s = _mp_opt(path)
	if s is AudioStream:
		p.stream = s as AudioStream
	p.volume_db = vol_db
	add_child(p)
	return p


func _play_sfx(p: AudioStreamPlayer, pitch: float = 1.0) -> void:
	if p == null or p.stream == null or DisplayServer.get_name() == "headless":
		return
	p.pitch_scale = pitch
	p.play()


# ---------------------------------------------------------------------------
# 2. 暗钢磨砂工业 HUD + 边缘红屏预警
# ---------------------------------------------------------------------------
func _create_vignette_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 u_tint : source_color = vec4(0.92, 0.12, 0.24, 1.0);
uniform float u_strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 d = (UV - vec2(0.5)) * vec2(1.12, 1.28);
	float r = length(d);
	float edge = smoothstep(0.38, 0.88, r);
	float alpha = pow(edge, 1.65) * u_strength;
	COLOR = vec4(u_tint.rgb, alpha);
}
"""
	return sh


func _make_panel_style(bg: Color, border: Color, rad: int = 6, bw: int = 2, pad_x: int = 12, pad_y: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = bw
	sb.border_width_right = bw
	sb.border_width_top = bw
	sb.border_width_bottom = bw + 1
	sb.set_corner_radius_all(rad)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_size = 8
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	return sb


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 12
	add_child(_hud_layer)
	var font := _get_font()

	var root_ctrl := Control.new()
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root_ctrl)

	_danger_vignette = ColorRect.new()
	_danger_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_danger_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danger_vignette.color = Color.WHITE
	_danger_vignette_mat = ShaderMaterial.new()
	_danger_vignette_mat.shader = _create_vignette_shader()
	_danger_vignette_mat.set_shader_parameter("u_tint", _danger_tint)
	_danger_vignette_mat.set_shader_parameter("u_strength", 0.0)
	_danger_vignette.material = _danger_vignette_mat
	root_ctrl.add_child(_danger_vignette)

	# 顶部中央：高醒目关门倒计时横幅（无需抬头即可清晰看到）
	var top_panel := PanelContainer.new()
	top_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_panel.offset_left = -290
	top_panel.offset_right = 290
	top_panel.offset_top = 14
	top_panel.offset_bottom = 78
	top_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_style = _make_panel_style(Color(0.06, 0.07, 0.10, 0.84), Color(0.36, 0.40, 0.48, 0.92), 10, 3, 18, 6)
	top_panel.add_theme_stylebox_override("panel", _top_style)
	root_ctrl.add_child(top_panel)

	_top_lbl = Label.new()
	_top_lbl.text = "准备开始  3s"
	_top_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_lbl.add_theme_font_size_override("font_size", 34)
	_top_lbl.add_theme_color_override("font_color", Color("#ffe066"))
	_top_lbl.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.06, 0.98))
	_top_lbl.add_theme_constant_override("outline_size", 7)
	_top_lbl.add_theme_font_override("font", font)
	top_panel.add_child(_top_lbl)

	# 左上角精简生存积分榜
	_score_panel = PanelContainer.new()
	_score_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_score_panel.offset_left = 12
	_score_panel.offset_top = 12
	_score_panel.offset_right = 12
	_score_panel.offset_bottom = 12
	_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_panel.visible = false
	_score_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.09, 0.11, 0.64), Color(0.32, 0.36, 0.42, 0.72), 5, 1, 8, 5))
	root_ctrl.add_child(_score_panel)

	_score_vbox = VBoxContainer.new()
	_score_vbox.add_theme_constant_override("separation", 2)
	_score_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_panel.add_child(_score_vbox)

	var stitle := Label.new()
	stitle.text = "存活榜单"
	stitle.add_theme_font_size_override("font_size", 12)
	stitle.add_theme_color_override("font_color", Color("#ff7ba8"))
	stitle.add_theme_font_override("font", font)
	_score_vbox.add_child(stitle)


# ---------------------------------------------------------------------------
# 3. 官方角色构建（0.36 比例 + 官方服饰 + _ShoveArmModifier 推人骨骼）
# ---------------------------------------------------------------------------
func _mp_apply_body_materials(cm: MeshInstance3D, idx: int, customization: Array = []) -> void:
	var has_custom: bool = not customization.is_empty()
	var suit = null
	var suit_tint := Color.WHITE
	var suit_key := ""
	if has_custom and customization.size() >= 3:
		var suit_name: String = str(customization[2]).strip_edges().to_lower()
		if MP_SUIT_COLOR_NAMES.has(suit_name):
			suit_key = "name:" + suit_name
			suit = _mp_opt("res://modules/character_customization/character_customization_textures/main character painted %s.png" % suit_name)
	if suit == null:
		var fallback_idx: int = idx % MP_SUIT_TEX.size()
		suit_key = "idx:%d" % fallback_idx
		suit = _mp_opt(MP_SUIT_TEX[fallback_idx])
		suit_tint = MP_SUIT_TINTS[fallback_idx]
	if suit is Texture2D:
		var skey := "char_suit_" + suit_key
		var sm := _mat_cache.get(skey) as StandardMaterial3D
		if sm == null:
			sm = StandardMaterial3D.new()
			sm.cull_mode = BaseMaterial3D.CULL_DISABLED
			sm.albedo_texture = suit as Texture2D
			sm.albedo_color = suit_tint
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			_mat_cache[skey] = sm
		cm.set_surface_override_material(0, sm)
	var hands = _mp_opt(MP_HANDS_TEX)
	if hands is Texture2D:
		var hm := _mat_cache.get("char_hands") as StandardMaterial3D
		if hm == null:
			hm = StandardMaterial3D.new()
			hm.cull_mode = BaseMaterial3D.CULL_DISABLED
			hm.albedo_texture = hands as Texture2D
			hm.roughness = 0.76
			hm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			_mat_cache["char_hands"] = hm
		cm.set_surface_override_material(1, hm)
	var eyes = _mp_opt(MP_EYES_TEX)
	if eyes is Texture2D:
		var em := _mat_cache.get("char_eyes") as StandardMaterial3D
		if em == null:
			em = StandardMaterial3D.new()
			em.cull_mode = BaseMaterial3D.CULL_DISABLED
			em.albedo_texture = eyes as Texture2D
			em.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			_mat_cache["char_eyes"] = em
		cm.set_surface_override_material(2, em)


func _mp_customize(rig: Node3D, visual: Node3D, idx: int, customization: Array = []) -> _ShoveArmModifier:
	var sk := rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if sk == null:
		return null
	var has_custom: bool = not customization.is_empty()
	var cm := sk.get_node_or_null("character mesh") as MeshInstance3D
	if cm != null:
		_mp_apply_body_materials(cm, idx, customization)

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

	var mod := _ShoveArmModifier.new()
	mod.name = "ShoveArmModifier"
	mod.visual_ref = visual
	sk.add_child(mod)
	return mod


func _mp_anim(rig: Node3D) -> AnimationPlayer:
	var ap := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap == null:
		ap = rig.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null:
		return null
	var lib := AnimationLibrary.new()
	var idle = _mp_opt(MP_IDLE)
	if idle is Animation:
		var dup_idle: Animation = (idle as Animation).duplicate()
		dup_idle.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"idle", dup_idle)
	else:
		for raw_idle in ap.get_animation_list():
			var iname: String = str(raw_idle).to_lower()
			if iname == "standing idle" or iname.ends_with("/standing idle") or "idle" in iname:
				var bi_cand := ap.get_animation(raw_idle)
				if bi_cand is Animation:
					var bi := bi_cand.duplicate() as Animation
					bi.loop_mode = Animation.LOOP_LINEAR
					lib.add_animation(&"idle", bi)
					break

	# 优先复用官方模型内置跑步动画，找不到时回退加载官方骨骼奔跑动画 infected_running.res（与其他小游戏一致）
	var anim_run: Animation = null
	for raw_name in ap.get_animation_list():
		var aname: String = str(raw_name).to_lower()
		if aname == "running" or aname.ends_with("/running") or "run" in aname:
			var candidate := ap.get_animation(raw_name)
			if candidate is Animation:
				anim_run = candidate
				break
	if anim_run == null:
		var fallback_run = _mp_opt(MP_RUN_FALLBACK)
		if fallback_run is Animation:
			anim_run = fallback_run as Animation
	if anim_run != null:
		var dup_run := anim_run.duplicate() as Animation
		dup_run.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"run", dup_run)

	var shoved_res = _mp_opt("res://minigames/disco_dodge/animations/shoved_main2.res")
	if shoved_res == null:
		shoved_res = _mp_opt("res://minigames/disco_dodge/animations/shoved_main.res")
	if shoved_res is Animation:
		lib.add_animation(&"shoved", (shoved_res as Animation).duplicate())
	if not lib.get_animation_list().is_empty():
		ap.add_animation_library(&"mp_mod", lib)
		if ap.has_animation(&"mp_mod/idle"):
			ap.play(&"mp_mod/idle")
	elif ap.has_animation(&"standing idle"):
		ap.play(&"standing idle")
	return ap


func _build_character(idx: int, nick: String, cust: Array, is_local: bool) -> Dictionary:
	var root := Node3D.new()
	root.name = "Player_%d" % (idx + 1)
	if is_local:
		root.add_to_group("mpm_local_player")
		root.set_meta("mpm_local_player", true)
	var visual := Node3D.new()
	visual.name = "Visual"
	root.add_child(visual)

	var anim_player: AnimationPlayer = null
	var shove_mod: _ShoveArmModifier = null
	var scene := _mp_load_char_scene()
	if scene != null:
		var inst = scene.instantiate()
		if inst is Node3D:
			var rig := inst as Node3D
			rig.name = "OfficialCharacterRig"
			rig.rotation_degrees.y = 180.0
			rig.scale = Vector3(0.36, 0.36, 0.36)
			visual.add_child(rig)
			shove_mod = _mp_customize(rig, visual, idx, cust)
			anim_player = _mp_anim(rig)

	var shown := nick.left(11) + "-" if nick.length() > 11 else nick
	var lbl := Label3D.new()
	lbl.name = "NicknameLabel"
	lbl.text = shown
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 34
	lbl.pixel_size = 0.0078
	lbl.outline_size = 10
	lbl.outline_modulate = Color.BLACK
	lbl.modulate = Color("#ffe680") if is_local else Color.WHITE
	lbl.position = Vector3(0.0, 2.08, 0.0)
	lbl.font = _get_font()
	root.add_child(lbl)

	return {"root": root, "visual": visual, "anim": anim_player, "shove_mod": shove_mod, "label": lbl}


func _spawn_flash_light(pos: Vector3, col: Color, energy: float, rng: float, max_life: float) -> void:
	if _fx_root == null or not is_instance_valid(_fx_root):
		return
	while _flash_lights.size() >= 3:
		var oldest: Dictionary = _flash_lights.pop_front() as Dictionary
		if is_instance_valid(oldest.get("light")):
			(oldest["light"] as Node).queue_free()
	var lt := OmniLight3D.new()
	lt.position = pos
	lt.light_color = col
	lt.light_energy = energy
	lt.omni_range = rng
	lt.shadow_enabled = false
	_fx_root.add_child(lt)
	_flash_lights.append({"light": lt, "base_e": energy, "life": 0.0, "max_life": max_life})


func _spawn_fx_ring(pos: Vector3, col: Color, max_scale: float = 3.0) -> void:
	if _fx_root == null or not is_instance_valid(_fx_root):
		return
	while _fx_rings.size() >= 6:
		var oldest: Dictionary = _fx_rings.pop_front() as Dictionary
		if is_instance_valid(oldest.get("node")):
			(oldest["node"] as Node).queue_free()
	if _fx_ring_mesh == null:
		_fx_ring_mesh = TorusMesh.new()
		_fx_ring_mesh.inner_radius = 0.76
		_fx_ring_mesh.outer_radius = 0.96
		_fx_ring_mesh.rings = 20
		_fx_ring_mesh.ring_segments = 6
	var mat := _pbr_mat(col, 0.2, 0.0, 0, 0.1, 1.0, col, 1.2, 0.76, true)
	var ring := MeshInstance3D.new()
	ring.mesh = _fx_ring_mesh
	ring.material_override = mat
	ring.position = pos + Vector3(0.0, 0.14, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(0.25, 1.0, 0.25)
	_fx_root.add_child(ring)
	_fx_rings.append({"node": ring, "mat": mat, "life": 0.0, "max_life": 0.45, "max_scale": max_scale})


func _spawn_popup(msg: String, pos: Vector3, col: Color) -> void:
	if _fx_root == null or not is_instance_valid(_fx_root):
		return
	while _popups.size() >= 12:
		var oldest: Dictionary = _popups.pop_front() as Dictionary
		if is_instance_valid(oldest.get("label")):
			(oldest["label"] as Node).queue_free()
	var lbl := Label3D.new()
	lbl.text = msg
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 38
	lbl.pixel_size = 0.0085
	lbl.outline_size = 10
	lbl.outline_modulate = Color(0.03, 0.04, 0.06, 0.96)
	lbl.modulate = col
	lbl.position = pos
	lbl.font = _get_font()
	_fx_root.add_child(lbl)
	_popups.append({"label": lbl, "vel_y": 2.3, "life": 0.0, "max_life": 1.05})


# ---------------------------------------------------------------------------
# 4. 回合生命周期
# ---------------------------------------------------------------------------
func _clear_dynamic_nodes() -> void:
	for a in _actors.values():
		if is_instance_valid(a):
			(a as Node).queue_free()
	_actors.clear()
	_players.clear()
	_scores.clear()
	for fx in _fx_rings:
		if is_instance_valid(fx.get("node")):
			(fx["node"] as Node).queue_free()
	_fx_rings.clear()
	for pp in _popups:
		if is_instance_valid(pp.get("label")):
			(pp["label"] as Node).queue_free()
	_popups.clear()
	for fl in _flash_lights:
		if is_instance_valid(fl.get("light")):
			(fl["light"] as Node).queue_free()
	_flash_lights.clear()


@rpc("authority", "call_local", "reliable")
func start_round(roster: Array) -> void:
	if _arena_root == null or not is_instance_valid(_arena_root):
		_build_environment()
		_build_audio()
		_build_hud()
	set_process(true)
	set_physics_process(true)
	set_process_unhandled_input(true)
	_clear_dynamic_nodes()
	_active = true
	_ended = false
	_last_disc_rim_phase = -1
	_score_hud_acc = 0.0
	_phase = Phase.INTRO
	_phase_t = COUNTDOWN_TIME
	_round_idx = 1
	_open_door_count = 0
	_total_safe_slots = 0
	_disc_yaw = 0.0
	_net_disc_yaw = 0.0
	_disc_ang_vel = 0.0
	_sim_time = 0.0
	_last_top_lbl_txt = ""
	_last_top_border_col = Color.TRANSPARENT
	_last_center_txt = ""
	_last_center_col = Color.TRANSPARENT
	_shake_trauma = 0.0
	_cam_yaw = 0.0
	_cam_pitch = TP_CAM_PITCH
	_cam_eff_dist = TP_CAM_DIST
	_cam_view_room_idx = -1
	_danger_strength = 0.0
	_spectate_pid = -1
	_exec_steps.clear()
	_exec_cur_step = {}
	_exec_next_phase = Phase.EVACUATE
	_exec_shot_timer = 0.0
	_exec_hold_t = 0.0
	_exec_aim_pos = Vector3(0.0, 1.0, 0.0)
	_exec_cam_mode = 0
	_exec_room_idx = -1
	_exec_hall_dir = Vector2.RIGHT
	_exec_banner = ""
	_laser_beam_t = 0.0
	if _laser_beam != null:
		_laser_beam.visible = false
	if _cam != null and is_instance_valid(_cam):
		_cam.current = true
	_pending_shove = false
	_remote_inputs.clear()
	_score_sig = ""

	for rm in _rooms:
		rm["is_open"] = false
		rm["target"] = 0
		rm["door_open_frac"] = 0.0
		rm["net_door_frac"] = 0.0
		rm["vis_state"] = ""
		rm["vis_num"] = ""
		rm["vis_sub"] = ""
		rm["occupants"] = []
		rm["status"] = 0
		rm["evac_open"] = false

	var local_id: int = 1
	var is_online: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	if is_online:
		local_id = multiplayer.get_unique_id()
	_local_pid = local_id
	_is_server_sim = (not is_online) or multiplayer.is_server()

	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if roster.is_empty():
		if _is_server_sim:
			_finish_round()
		return
	var n: int = maxi(1, roster.size())
	for i in range(roster.size()):
		var entry: Dictionary = roster[i] as Dictionary
		var pid: int = int(entry.get("network_id", i + 1))
		var nick: String = str(entry.get("nickname", "P%d" % (i + 1)))
		var cust_raw = entry.get("customization", [])
		var cust: Array = cust_raw if cust_raw is Array else []
		var is_local := (pid == local_id)
		var is_bot := _is_bot_peer(pid, is_local)

		var ang: float = float(i) * TAU / float(n)
		var sp := Vector3(cos(ang) * 5.6, 0.0, sin(ang) * 5.6)
		var built := _build_character(i, nick, cust, is_local)
		var actor := built["root"] as Node3D
		actor.position = sp
		_players_root.add_child(actor)

		_actors[pid] = actor
		_scores[pid] = 0
		_players[pid] = {
			"pid": pid,
			"id": i,
			"nick": nick,
			"is_local": is_local,
			"is_bot": is_bot,
			"disconnected": false,
			"alive": true,
			"pos": sp,
			"net_pos": sp,
			"vel": Vector3.ZERO,
			"anim_speed": 0.0,
			"net_speed": -1.0,
			"yaw": 0.0,
			"net_yaw": 0.0,
			"grounded": true,
			"shove_cd": 0.0,
			"shove_anim": 0.0,
			"stun": 0.0,
			"room_idx": -1,
			"room_stay_t": 0.0,
			"fall_prog": 0.0,
			"fall_dir": 1.0 if (i % 2 == 0) else -1.0,
			"dead_lbl_set": false,
			"visual": built["visual"],
			"anim": built["anim"],
			"shove_mod": built["shove_mod"],
			"label": built["label"],
			"bot_wander_ang": randf_range(0.0, TAU),
			"bot_wander_t": randf_range(0.4, 1.4),
		}

	_update_score_hud()


func player_disconnected(network_id: int) -> void:
	if _players.has(network_id):
		var p: Dictionary = _players[network_id] as Dictionary
		p["disconnected"] = true
		p["is_bot"] = true
		p["alive"] = false
		p["vel"] = Vector3.ZERO
		var actor := _actors.get(network_id) as Node3D
		if is_instance_valid(actor):
			actor.visible = false
		_remote_inputs.erase(network_id)
		if _is_server_sim:
			_recompute_rooms()
			if not _ended:
				_check_match_end()


# ---------------------------------------------------------------------------
# 5. 输入与联机同步（鼠标 360° 环顾 + 镜头朝向移动）
# ---------------------------------------------------------------------------
func _is_pause_menu_open() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	if get_tree().paused:
		return true
	var root_node: Node = get_tree().root
	if root_node != null:
		var pm: Node = root_node.get_node_or_null("PauseMenu")
		if pm != null and bool(pm.get("active")):
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if not _active or _ended:
		return
	if _is_pause_menu_open():
		if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var mm := event as InputEventMouseMotion
			_cam_yaw = wrapf(_cam_yaw - mm.relative.x * MOUSE_SENS, -PI, PI)
			_cam_pitch = clampf(_cam_pitch - mm.relative.y * MOUSE_SENS, deg_to_rad(-58.0), deg_to_rad(38.0))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if DisplayServer.get_name() != "headless" and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if _is_local_alive():
				_pending_shove = true
	elif event is InputEventKey:
		var ek := event as InputEventKey
		if ek.pressed and not ek.echo:
			if ek.keycode == KEY_ESCAPE:
				if DisplayServer.get_name() != "headless":
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
			elif ek.keycode == KEY_SPACE:
				if not _is_local_alive():
					_cycle_spectate_target()


func _read_local_move_dir() -> Vector2:
	var fwd_in := 0.0
	var right_in := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		fwd_in += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		fwd_in -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		right_in += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		right_in -= 1.0
	var pad := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	right_in += pad.x
	fwd_in -= pad.y
	var cam_fwd := Vector2(sin(_cam_yaw), cos(_cam_yaw))
	var cam_right := Vector2(-cos(_cam_yaw), sin(_cam_yaw))
	return (cam_fwd * fwd_in + cam_right * right_in).limit_length(1.0)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_client_input(dx: float, dz: float, cam_yaw: float) -> void:
	if not _is_server_sim or not _active or _ended:
		return
	if not (is_finite(dx) and is_finite(dz) and is_finite(cam_yaw)):
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _players.has(sender):
		return
	var prev: Dictionary = _remote_inputs.get(sender, {"dir": Vector2.ZERO, "cam_yaw": 0.0, "shove": false})
	_remote_inputs[sender] = {
		"dir": Vector2(clampf(dx, -1.0, 1.0), clampf(dz, -1.0, 1.0)),
		"cam_yaw": wrapf(cam_yaw, -PI, PI),
		"shove": bool(prev.get("shove", false)),
	}


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_shove(cam_yaw: float) -> void:
	if not _is_server_sim or not _active or _ended:
		return
	if not is_finite(cam_yaw):
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _players.has(sender):
		return
	var prev: Dictionary = _remote_inputs.get(sender, {"dir": Vector2.ZERO, "cam_yaw": 0.0, "shove": false})
	_remote_inputs[sender] = {
		"dir": prev.get("dir", Vector2.ZERO),
		"cam_yaw": wrapf(cam_yaw, -PI, PI),
		"shove": true,
	}


@rpc("authority", "call_local", "reliable")
func _rpc_event_fx(kind: String, pos: Vector3, col: Color, msg: String, from_pos: Vector3 = Vector3.INF) -> void:
	if not _active or _ended:
		return
	if kind == "shove":
		_play_sfx(_sfx_shove, randf_range(0.94, 1.08))
	elif kind == "laser_kill":
		if from_pos.is_finite():
			_laser_beam_from = from_pos
		elif _turret_muzzle != null:
			_laser_beam_from = _turret_muzzle.global_position
		else:
			_laser_beam_from = Vector3(0.0, TURRET_Y, 0.0)
		_laser_beam_to = pos + Vector3(0.0, 0.85, 0.0)
		_exec_aim_pos = pos + Vector3(0.0, 0.95, 0.0)
		_laser_beam_t = 0.28
		_play_sfx(_sfx_laser, randf_range(0.92, 1.08))
		_spawn_fx_ring(pos, col, 3.2)
		_spawn_flash_light(pos + Vector3(0.0, 1.1, 0.0), col, 5.2, 9.5, 0.42)
		_spawn_popup(msg, pos + Vector3(0.0, 2.1, 0.0), col)
		_danger_strength = maxf(_danger_strength, 0.48)
		_shake_trauma = maxf(_shake_trauma, 0.55)
	elif kind == "elim":
		_spawn_fx_ring(pos, col, 3.0)
		_spawn_flash_light(pos + Vector3(0.0, 1.4, 0.0), col, 3.8, 8.5, 0.42)
		_spawn_popup(msg, pos + Vector3(0.0, 2.2, 0.0), col)
		_danger_strength = maxf(_danger_strength, 0.55)
		_shake_trauma = maxf(_shake_trauma, 0.48)
	elif kind == "safe":
		_spawn_popup(msg, pos + Vector3(0.0, 2.2, 0.0), col)
		_play_sfx(_sfx_score, 1.15)
	elif kind == "door_open":
		_play_sfx(_sfx_gear, 1.05)
	elif kind == "evac_open":
		_play_sfx(_sfx_gear, 1.25)


func _emit_fx(kind: String, pos: Vector3, col: Color, msg: String = "", from_pos: Vector3 = Vector3.INF) -> void:
	if multiplayer != null and multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		_rpc_event_fx.rpc(kind, pos, col, msg, from_pos)
	else:
		_rpc_event_fx(kind, pos, col, msg, from_pos)


# ---------------------------------------------------------------------------
# 6. 房间几何解析碰撞
# ---------------------------------------------------------------------------
func _nearest_room_idx(xz: Vector2) -> int:
	var ang := atan2(xz.y, xz.x)
	if ang < 0.0:
		ang += TAU
	var step := TAU / float(ROOM_COUNT)
	return int(floor((ang + step * 0.5) / step)) % ROOM_COUNT


func _detect_player_room(pos: Vector3) -> int:
	var xz := Vector2(pos.x, pos.z)
	if xz.length() < R_WALL + 0.05:
		return -1
	var ri := _nearest_room_idx(xz)
	var rm: Dictionary = _rooms[ri]
	var depth := xz.dot(rm["dir"] as Vector2)
	var side := xz.dot(rm["right"] as Vector2)
	if depth >= R_WALL + 0.12 and absf(side) <= ROOM_HALF_W:
		return ri
	return -1


func _resolve_arena_collision(prev_pos: Vector3, next_pos: Vector3) -> Vector3:
	var pxz := Vector2(prev_pos.x, prev_pos.z)
	var nxz := Vector2(next_pos.x, next_pos.z)
	# 转盘中央机械底座实体碰撞：禁止任何人从圆心底座穿过，撞边顺滑绕行
	var hub_lim: float = R_HUB + PLAYER_R
	if nxz.length_squared() < hub_lim * hub_lim:
		var out_dir := nxz.normalized() if nxz.length_squared() > 0.0001 else (pxz.normalized() if pxz.length_squared() > 0.0001 else Vector2.RIGHT)
		var clamped_h := out_dir * hub_lim
		return Vector3(clamped_h.x, next_pos.y, clamped_h.y)
	# 开局准备与转盘倒计时结束前，禁止走出中央转盘（允许在盘内走动和互相推人，撞边顺滑贴墙不穿出）
	if _phase == Phase.INTRO or _phase == Phase.SPIN:
		var disc_lim: float = R_DISC - PLAYER_R
		if nxz.length() > disc_lim:
			var clamped_d := nxz.normalized() * disc_lim
			return Vector3(clamped_d.x, next_pos.y, clamped_d.y)
		return next_pos
	if nxz.length() <= R_WALL - PLAYER_R:
		return next_pos

	var ri := _nearest_room_idx(nxz)
	var rm: Dictionary = _rooms[ri]
	var rdir: Vector2 = rm["dir"] as Vector2
	var rright: Vector2 = rm["right"] as Vector2

	var prev_depth := pxz.dot(rdir)
	var depth := nxz.dot(rdir)
	var side := nxz.dot(rright)
	var door_passable := float(rm["door_open_frac"]) > 0.35

	var was_inside := (prev_depth >= R_WALL + 0.05 and absf(pxz.dot(rright)) <= ROOM_HALF_W)
	if was_inside:
		side = clampf(side, -ROOM_HALF_W + PLAYER_R, ROOM_HALF_W - PLAYER_R)
		depth = minf(depth, R_ROOM_BACK - PLAYER_R)
		if not door_passable:
			depth = maxf(depth, R_WALL + PLAYER_R + 0.08)
		elif depth < R_WALL + PLAYER_R and absf(side) > DOOR_HALF_W - PLAYER_R:
			depth = R_WALL + PLAYER_R
		var final_xz := rdir * depth + rright * side
		return Vector3(final_xz.x, next_pos.y, final_xz.y)
	else:
		if door_passable and absf(side) <= DOOR_HALF_W - PLAYER_R:
			side = clampf(side, -DOOR_HALF_W + PLAYER_R, DOOR_HALF_W - PLAYER_R)
			depth = minf(depth, R_ROOM_BACK - PLAYER_R)
			var final_xz := rdir * depth + rright * side
			return Vector3(final_xz.x, next_pos.y, final_xz.y)
		elif door_passable and depth >= R_WALL - PLAYER_R and absf(side) > DOOR_HALF_W - PLAYER_R:
			depth = R_WALL - PLAYER_R
			var post_xz := rdir * depth + rright * side
			return Vector3(post_xz.x, next_pos.y, post_xz.y)
		else:
			var clamped := nxz.normalized() * (R_WALL - PLAYER_R)
			return Vector3(clamped.x, next_pos.y, clamped.y)


# ---------------------------------------------------------------------------
# 7. 服务器权威逻辑（2–12 人平衡独立门数字 + 5 秒撤离淘汰 + 循环至唯一幸存者或全灭）
# ---------------------------------------------------------------------------
func _alive_pids() -> Array:
	var out: Array = []
	for pid in _players.keys():
		if bool((_players[pid] as Dictionary)["alive"]):
			out.append(int(pid))
	return out


func _build_balanced_door_plan(alive_n: int) -> Array:
	# 严格平衡 2–12 人每扇门独立人数数组（总席位永远严格少于存活人数 1–3 席，保证每轮必有淘汰且节奏平滑）
	var pools: Dictionary = {
		2: [[1]],
		3: [[1, 1]],
		4: [[2, 1], [1, 1, 1]],
		5: [[2, 2], [2, 1, 1]],
		6: [[2, 2], [2, 1, 1]],
		7: [[2, 2, 1], [3, 2]],
		8: [[3, 2, 1], [2, 2, 2]],
		9: [[3, 2, 2], [2, 2, 2, 1]],
		10: [[3, 3, 2], [2, 2, 2, 2]],
		11: [[3, 3, 2], [3, 2, 2, 1]],
		12: [[3, 3, 2, 1], [3, 2, 2, 2]],
	}
	var clamped: int = clampi(alive_n, 2, 12)
	var options: Array = pools[clamped]
	var plan: Array = (options[randi() % options.size()] as Array).duplicate()
	plan.shuffle()
	return plan


func _configure_scramble_round() -> void:
	var alive := _alive_pids()
	var plan := _build_balanced_door_plan(alive.size())
	var m: int = clampi(plan.size(), 1, ROOM_COUNT)

	for rm in _rooms:
		rm["is_open"] = false
		rm["target"] = 0
		rm["occupants"] = []
		rm["status"] = 0
		rm["evac_open"] = false

	# 圆周均匀分散开门（随机起始偏角 + 等间隔排布，彻底消除扎堆不公）
	var offset: int = randi() % ROOM_COUNT
	var chosen: Array = []
	for j in range(m):
		var slot: int = (offset + int(floor(float(j) * float(ROOM_COUNT) / float(m)))) % ROOM_COUNT
		while chosen.has(slot):
			slot = (slot + 1) % ROOM_COUNT
		chosen.append(slot)

	_open_door_count = m
	_total_safe_slots = 0
	for j in range(m):
		var ri := int(chosen[j])
		var cap := int(plan[j])
		_rooms[ri]["is_open"] = true
		_rooms[ri]["target"] = cap
		_total_safe_slots += cap

	_emit_fx("door_open", Vector3.ZERO, Color("#ff6ea0"), "")


func _start_spin_phase() -> void:
	if _check_match_end():
		return
	_phase = Phase.SPIN
	_phase_t = SPIN_DURATION
	_disc_ang_vel = (1.15 if _round_idx % 2 == 1 else -1.15) * (1.0 + float(mini(_round_idx - 1, 4)) * 0.12)
	_open_door_count = 0
	_total_safe_slots = 0
	for rm in _rooms:
		rm["is_open"] = false
		rm["target"] = 0
		rm["occupants"] = []
		rm["status"] = 0
		rm["evac_open"] = false
	var safe_r: float = R_DISC - PLAYER_R - 0.15
	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		if not bool(p["alive"]):
			continue
		var pos: Vector3 = p["pos"] as Vector3
		var xz := Vector2(pos.x, pos.z)
		if xz.length() > safe_r:
			var pulled := xz.normalized() * safe_r
			p["pos"] = Vector3(pulled.x, pos.y, pulled.y)


func _recompute_rooms() -> void:
	for rm in _rooms:
		rm["occupants"] = []

	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		if not bool(p["alive"]):
			p["room_idx"] = -1
			continue
		var prev_ri := int(p["room_idx"])
		var ri := _detect_player_room(p["pos"] as Vector3)
		if ri != prev_ri:
			p["room_stay_t"] = 0.0
		p["room_idx"] = ri
		if ri >= 0:
			(_rooms[ri]["occupants"] as Array).append(int(pid))

	for rm in _rooms:
		if _phase == Phase.EVACUATE:
			rm["status"] = 4 if bool(rm["evac_open"]) else 0
			continue
		var cap := int(rm["target"])
		if not bool(rm["is_open"]) or cap <= 0:
			rm["status"] = 0
			continue
		var cnt: int = (rm["occupants"] as Array).size()
		if cnt == cap:
			rm["status"] = 2  # 正好达标
		elif cnt < cap:
			rm["status"] = 1  # 人数不足
		else:
			rm["status"] = 3  # 超员警报


func _resolve_scramble_round() -> void:
	# 边缘门缝玩家柔和归位，消除判定争议
	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		if not bool(p["alive"]):
			continue
		var pos: Vector3 = p["pos"] as Vector3
		var xz := Vector2(pos.x, pos.z)
		if xz.length() >= R_WALL - 0.35 and xz.length() <= R_WALL + 0.35:
			var ri := _nearest_room_idx(xz)
			var rm: Dictionary = _rooms[ri]
			var rdir: Vector2 = rm["dir"] as Vector2
			if bool(rm["is_open"]) and xz.dot(rdir) >= R_WALL:
				pos.x += rdir.x * 0.45
				pos.z += rdir.y * 0.45
			else:
				pos.x -= rdir.x * 0.55
				pos.z -= rdir.y * 0.55
			p["pos"] = pos

	_recompute_rooms()

	for rm in _rooms:
		rm["evac_open"] = false

	# 按房间顺序构建“逐房核查队列”：只核查本轮打开且里面有人的房间！
	var steps: Array = []
	for ri in range(ROOM_COUNT):
		var rm: Dictionary = _rooms[ri]
		if not bool(rm["is_open"]):
			continue
		var occ: Array = (rm["occupants"] as Array).duplicate()
		if occ.is_empty():
			continue
		var cap := int(rm["target"])
		var is_safe := (occ.size() == cap)
		var fail_reason := "人数不足射杀!" if occ.size() < cap else "房间超员射杀!"
		var victims: Array = []
		if not is_safe:
			for opid in occ:
				victims.append({"pid": int(opid), "reason": fail_reason})
		steps.append({
			"kind": "room",
			"ri": ri,
			"cap": cap,
			"cnt": occ.size(),
			"occupants": occ,
			"safe": is_safe,
			"victims": victims,
			"stage": "inspect",
		})

	# 没进入任何开启房间的门外玩家：按 180° 半区最多分 2 个方位，从最顶上俯射处决！
	var outside_victims: Array = []
	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		if not bool(p["alive"]):
			continue
		var ri := int(p["room_idx"])
		if ri < 0 or not bool(_rooms[ri]["is_open"]):
			outside_victims.append({"pid": int(pid), "reason": "门外射杀!"})
	for hstep in _build_hemisphere_hall_steps(outside_victims):
		steps.append(hstep)

	if not steps.is_empty():
		_start_execution_steps(steps, Phase.EVACUATE)
	else:
		_phase = Phase.RESOLVE
		_phase_t = RESOLVE_DURATION


func _start_evacuate_phase() -> void:
	for rm in _rooms:
		rm["is_open"] = false
	_phase = Phase.EVACUATE
	_phase_t = EVACUATE_DURATION
	_exec_cam_mode = 0
	_exec_room_idx = -1
	_exec_banner = ""
	_emit_fx("evac_open", Vector3.ZERO, Color("#ffd86b"), "")


func _resolve_evacuate_phase() -> void:
	# 5 秒撤离结束：门彻底关闭，必须离开房间且回到中央圆盘上，否则顶部激光枪处决！
	for rm in _rooms:
		rm["evac_open"] = false
		rm["is_open"] = false
		rm["target"] = 0

	var room_trapped: Dictionary = {}  # ri -> Array of victim dicts
	var outside_condemned: Array = []
	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		if not bool(p["alive"]):
			continue
		var pos: Vector3 = p["pos"] as Vector3
		var ri := _detect_player_room(pos)
		var on_disc := (ri < 0 and Vector2(pos.x, pos.z).length() <= R_DISC + 0.20)
		if not on_disc:
			if ri >= 0:
				if not room_trapped.has(ri):
					room_trapped[ri] = []
				(room_trapped[ri] as Array).append({"pid": int(pid), "reason": "滞留房内射杀!"})
			else:
				outside_condemned.append({"pid": int(pid), "reason": "未回圆盘射杀!"})
		else:
			_scores[pid] = int(_scores.get(pid, 0)) + PTS_EVACUATE_OK
			_emit_fx("safe", pos, Color("#4be39c"), "+%d 安全回盘!" % PTS_EVACUATE_OK)

	var steps: Array = []
	for ri in range(ROOM_COUNT):
		if room_trapped.has(ri):
			var rvictims: Array = room_trapped[ri] as Array
			steps.append({
				"kind": "room",
				"ri": ri,
				"cap": 0,
				"cnt": rvictims.size(),
				"occupants": [],
				"safe": false,
				"victims": rvictims,
				"stage": "shoot",
			})
	for hstep in _build_hemisphere_hall_steps(outside_condemned):
		steps.append(hstep)

	if not steps.is_empty():
		_start_execution_steps(steps, Phase.SPIN)
	else:
		if _check_match_end():
			return
		_round_idx += 1
		_start_spin_phase()


func _build_hemisphere_hall_steps(victims: Array) -> Array:
	if victims.is_empty():
		return []
	# 以首位目标方位为基准划分两个互补 180° 半区：仅当两个半区都有人时才切换 2 次！
	var dir1 := Vector2.RIGHT
	for v in victims:
		var pid: int = int((v as Dictionary)["pid"])
		if _players.has(pid):
			var vp: Vector3 = (_players[pid] as Dictionary)["pos"] as Vector3
			var xz := Vector2(vp.x, vp.z)
			if xz.length() > 0.25:
				dir1 = xz.normalized()
				break
	var half1: Array = []
	var half2: Array = []
	for v in victims:
		var pid: int = int((v as Dictionary)["pid"])
		var xz := Vector2.ZERO
		if _players.has(pid):
			var vp: Vector3 = (_players[pid] as Dictionary)["pos"] as Vector3
			xz = Vector2(vp.x, vp.z)
		if xz.dot(dir1) >= 0.0:
			half1.append(v)
		else:
			half2.append(v)

	var out: Array = []
	var total_halves := (1 if not half1.is_empty() else 0) + (1 if not half2.is_empty() else 0)
	var hidx := 0
	if not half1.is_empty():
		hidx += 1
		out.append({"kind": "hall", "dir": dir1, "victims": half1, "stage": "shoot", "hidx": hidx, "htotal": total_halves})
	if not half2.is_empty():
		hidx += 1
		out.append({"kind": "hall", "dir": -dir1, "victims": half2, "stage": "shoot", "hidx": hidx, "htotal": total_halves})
	return out


func _start_execution_steps(steps: Array, next_phase: int) -> void:
	_phase = Phase.EXECUTION
	_exec_steps = steps.duplicate()
	_exec_cur_step = {}
	_exec_next_phase = next_phase
	_exec_hold_t = 0.0
	_advance_exec_step()


func _advance_exec_step() -> void:
	if _exec_steps.is_empty():
		_exec_cur_step = {}
		_exec_hold_t = EXEC_HOLD_OUT
		return

	_exec_cur_step = _exec_steps.pop_front() as Dictionary
	var kind := str(_exec_cur_step["kind"])
	if kind == "room":
		var ri := int(_exec_cur_step["ri"])
		var cap := int(_exec_cur_step["cap"])
		var cnt := int(_exec_cur_step["cnt"])
		_exec_cam_mode = 1
		_exec_room_idx = ri
		var rdir: Vector2 = _rooms[ri]["dir"] as Vector2
		_exec_aim_pos = Vector3(rdir.x * (R_WALL + 2.4), 0.95, rdir.y * (R_WALL + 2.4))
		if str(_exec_cur_step["stage"]) == "shoot":
			# 撤离超时滞留房内：直接切房内视角射杀！
			var victims: Array = _exec_cur_step["victims"] as Array
			_exec_shot_interval = clampf(1.4 / maxf(1.0, float(victims.size())), 0.28, 0.50)
			_exec_shot_timer = 0.45
			if not victims.is_empty():
				var fpid: int = int((victims[0] as Dictionary)["pid"])
				if _players.has(fpid):
					_exec_aim_pos = ((_players[fpid] as Dictionary)["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
			_exec_banner = "%d 号门滞留未撤离！激光枪射杀！" % (ri + 1)
			_play_sfx(_sfx_gear, 0.78)
		else:
			_exec_cur_step["stage"] = "inspect"
			_exec_shot_timer = 0.95
			_exec_banner = "正在核查 %d 号门：门上要求 %d 人 · 房内实有 %d 人..." % [ri + 1, cap, cnt]
			_play_sfx(_sfx_gear, 1.05)
	else:
		_exec_cam_mode = 0
		_exec_room_idx = -1
		_exec_hall_dir = _exec_cur_step["dir"] as Vector2
		var victims: Array = _exec_cur_step["victims"] as Array
		_exec_shot_interval = clampf(1.8 / maxf(1.0, float(victims.size())), 0.26, 0.50)
		_exec_shot_timer = EXEC_LEAD_IN
		if not victims.is_empty():
			var fpid: int = int((victims[0] as Dictionary)["pid"])
			if _players.has(fpid):
				_exec_aim_pos = ((_players[fpid] as Dictionary)["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
		var hidx := int(_exec_cur_step.get("hidx", 1))
		var htotal := int(_exec_cur_step.get("htotal", 1))
		if htotal > 1:
			_exec_banner = "顶部全景激光处决（方位 %d/%d · 180° 扇区扫射）！" % [hidx, htotal]
		else:
			_exec_banner = "顶部全景激光处决（180° 扇区扫射）！"
		_play_sfx(_sfx_gear, 0.72)


func _step_execution(delta: float) -> void:
	# 处决/核查阶段同步把所有门平滑关闭
	for rm in _rooms:
		rm["door_open_frac"] = lerpf(float(rm["door_open_frac"]), 0.0, clampf(delta * 11.0, 0.0, 1.0))

	if _exec_cur_step.is_empty():
		_exec_hold_t -= delta
		if _exec_hold_t <= 0.0:
			_exec_cam_mode = 0
			_exec_room_idx = -1
			_exec_banner = ""
			if _check_match_end():
				return
			if _exec_next_phase == Phase.EVACUATE:
				_start_evacuate_phase()
			else:
				_round_idx += 1
				_start_spin_phase()
		return

	var kind := str(_exec_cur_step["kind"])
	var stage := str(_exec_cur_step["stage"])

	if kind == "room":
		var ri := int(_exec_cur_step["ri"])
		var cap := int(_exec_cur_step["cap"])
		var cnt := int(_exec_cur_step["cnt"])
		var safe := bool(_exec_cur_step["safe"])
		if stage == "inspect":
			_exec_shot_timer -= delta
			if _exec_shot_timer <= 0.0:
				if safe:
					# 人数正好对应！本房全员存活并标记撤离开门
					_rooms[ri]["evac_open"] = true
					for opid in (_exec_cur_step["occupants"] as Array):
						var pid_i := int(opid)
						if _players.has(pid_i) and bool((_players[pid_i] as Dictionary)["alive"]):
							_scores[pid_i] = int(_scores.get(pid_i, 0)) + PTS_SURVIVE_ROUND
							_emit_fx("safe", (_players[pid_i] as Dictionary)["pos"] as Vector3, Color("#4be39c"), "+%d 达标存活!" % PTS_SURVIVE_ROUND)
					_exec_banner = "%d 号门核查通过！（%d/%d 人达标存活）" % [ri + 1, cnt, cap]
					_exec_cur_step["stage"] = "post"
					_exec_shot_timer = 0.78
				else:
					# 人数不对应！顶部激光枪逐一射杀房内玩家
					var victims: Array = _exec_cur_step["victims"] as Array
					_exec_shot_interval = clampf(1.5 / maxf(1.0, float(victims.size())), 0.30, 0.52)
					_exec_banner = "%d 号门人数不符（%d/%d）！激光枪射杀！" % [ri + 1, cnt, cap]
					_exec_cur_step["stage"] = "shoot"
					_exec_shot_timer = 0.16
					if not victims.is_empty():
						var fpid: int = int((victims[0] as Dictionary)["pid"])
						if _players.has(fpid):
							_exec_aim_pos = ((_players[fpid] as Dictionary)["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
		elif stage == "shoot":
			var victims: Array = _exec_cur_step["victims"] as Array
			while not victims.is_empty():
				var chk_pid: int = int((victims[0] as Dictionary)["pid"])
				if _players.has(chk_pid) and bool((_players[chk_pid] as Dictionary)["alive"]) and not bool((_players[chk_pid] as Dictionary).get("disconnected", false)):
					break
				victims.pop_front()
			if not victims.is_empty():
				var front: Dictionary = victims[0]
				var fpid: int = int(front["pid"])
				_exec_aim_pos = ((_players[fpid] as Dictionary)["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
				_exec_shot_timer -= delta
				if _exec_shot_timer <= 0.0:
					victims.pop_front()
					var vp: Dictionary = _players[fpid]
					vp["alive"] = false
					vp["vel"] = Vector3.ZERO
					var muzzle_p: Vector3 = _turret_muzzle.global_position if _turret_muzzle != null else Vector3(0.0, TURRET_Y, 0.0)
					_emit_fx("laser_kill", vp["pos"] as Vector3, Color("#ff2a5f"), str(front["reason"]), muzzle_p)
					while not victims.is_empty():
						var npid: int = int((victims[0] as Dictionary)["pid"])
						if _players.has(npid) and bool((_players[npid] as Dictionary)["alive"]) and not bool((_players[npid] as Dictionary).get("disconnected", false)):
							_exec_aim_pos = ((_players[npid] as Dictionary)["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
							break
						victims.pop_front()
					if not victims.is_empty():
						_exec_shot_timer = _exec_shot_interval
					else:
						_exec_cur_step["stage"] = "post"
						_exec_shot_timer = 0.65
			else:
				_exec_cur_step["stage"] = "post"
				_exec_shot_timer = 0.55
		else:
			_exec_shot_timer -= delta
			if _exec_shot_timer <= 0.0:
				_advance_exec_step()
	else:
		# 门外 / 未回圆盘玩家处决（顶部激光枪视角）
		var victims: Array = _exec_cur_step["victims"] as Array
		while not victims.is_empty():
			var chk_pid2: int = int((victims[0] as Dictionary)["pid"])
			if _players.has(chk_pid2) and bool((_players[chk_pid2] as Dictionary)["alive"]) and not bool((_players[chk_pid2] as Dictionary).get("disconnected", false)):
				break
			victims.pop_front()
		if not victims.is_empty():
			var front: Dictionary = victims[0]
			var fpid: int = int(front["pid"])
			_exec_aim_pos = ((_players[fpid] as Dictionary)["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
			_exec_shot_timer -= delta
			if _exec_shot_timer <= 0.0:
				victims.pop_front()
				var vp: Dictionary = _players[fpid]
				vp["alive"] = false
				vp["vel"] = Vector3.ZERO
				var muzzle_p2: Vector3 = _turret_muzzle.global_position if _turret_muzzle != null else Vector3(0.0, TURRET_Y, 0.0)
				_emit_fx("laser_kill", vp["pos"] as Vector3, Color("#ff2a5f"), str(front["reason"]), muzzle_p2)
				while not victims.is_empty():
					var npid: int = int((victims[0] as Dictionary)["pid"])
					if _players.has(npid) and bool((_players[npid] as Dictionary)["alive"]) and not bool((_players[npid] as Dictionary).get("disconnected", false)):
						_exec_aim_pos = ((_players[npid] as Dictionary)["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
						break
					victims.pop_front()
				if not victims.is_empty():
					_exec_shot_timer = _exec_shot_interval
				else:
					_advance_exec_step()
		else:
			_advance_exec_step()


func _do_shove(attacker_pid: int) -> void:
	if not _players.has(attacker_pid):
		return
	var a: Dictionary = _players[attacker_pid]
	if not bool(a["alive"]):
		return

	if float(a["shove_cd"]) > 0.0 or float(a["stun"]) > 0.0:
		return
	a["shove_cd"] = SHOVE_COOLDOWN
	a["shove_anim"] = 0.36

	var apos: Vector3 = a["pos"] as Vector3
	# 使用权威朝向 a["yaw"] 并立即同步视觉节点朝向，避免原地转向/快速追人时读取到上一帧旧朝向导致推空
	var ayaw: float = float(a["yaw"])
	var vis_node := a.get("visual") as Node3D
	if vis_node != null and is_instance_valid(vis_node):
		vis_node.rotation.y = ayaw
	var aim_dir := Vector2(sin(ayaw), cos(ayaw)).normalized()
	var fwd := Vector3(aim_dir.x, 0.0, aim_dir.y)
	_emit_fx("shove", apos + fwd * 0.85, Color("#ff8a3d"), "")

	for pid in _players.keys():
		if int(pid) == attacker_pid:
			continue
		var b: Dictionary = _players[pid]
		if not bool(b["alive"]):
			continue
		var bpos: Vector3 = b["pos"] as Vector3
		if absf(bpos.y - apos.y) > SHOVE_MAX_DY:
			continue
		var delta_p := Vector2(bpos.x - apos.x, bpos.z - apos.z)
		var dist := delta_p.length()
		if dist > SHOVE_RANGE or dist <= 0.05:
			continue
		var to_target: Vector2 = delta_p / dist
		# 严格近身正前方判定（距离 <= 1.35m、dot >= 0.82 约 ±35°、横向偏差 <= 0.55m）
		var lat_off: float = absf(aim_dir.x * delta_p.y - aim_dir.y * delta_p.x)
		if to_target.dot(aim_dir) < SHOVE_MIN_DOT or lat_off > SHOVE_LAT_MAX:
			continue
		b["vel"] = Vector3(aim_dir.x * SHOVE_IMPULSE, 3.8, aim_dir.y * SHOVE_IMPULSE)
		b["grounded"] = false
		b["stun"] = STUN_TIME
		_scores[attacker_pid] = int(_scores.get(attacker_pid, 0)) + PTS_SHOVE_HIT
		if bool(a["is_local"]) or bool(b["is_local"]):
			_shake_trauma = maxf(_shake_trauma, 0.24)


func _bot_decide(pid: int, p: Dictionary, delta: float) -> Dictionary:
	if not bool(p["alive"]):
		return {"dir": Vector2.ZERO, "shove": false}

	var pos: Vector3 = p["pos"] as Vector3
	var shove := false
	var target_xz := Vector2.ZERO

	if _phase == Phase.EVACUATE:
		# 5 秒撤离阶段：AI 先对准门框中心离开房间，再冲回中央圆盘（R_DISC 内）！
		var my_ri := int(p["room_idx"])
		var cur_xz := Vector2(pos.x, pos.z)
		if my_ri >= 0 and my_ri < _rooms.size():
			var rm_e: Dictionary = _rooms[my_ri]
			var rdir: Vector2 = rm_e["dir"] as Vector2
			var side_e: float = absf(cur_xz.dot(rm_e["right"] as Vector2))
			var depth_e: float = cur_xz.dot(rdir)
			if depth_e > R_WALL - 0.5 and side_e > DOOR_HALF_W - 0.55:
				target_xz = rdir * (R_WALL + 0.35)
			elif depth_e > R_WALL - 1.2:
				target_xz = rdir * (R_WALL - 2.2)
			else:
				target_xz = rdir * (R_DISC - 2.4)
		elif cur_xz.length() > R_DISC - 1.4:
			target_xz = cur_xz.normalized() * (R_DISC - 2.6)
		else:
			target_xz = cur_xz
	elif _phase == Phase.SPIN:
		p["bot_wander_t"] = float(p["bot_wander_t"]) - delta
		if float(p["bot_wander_t"]) <= 0.0:
			p["bot_wander_t"] = randf_range(0.6, 1.5)
			p["bot_wander_ang"] = randf_range(0.0, TAU)
		var wa := float(p["bot_wander_ang"])
		target_xz = Vector2(cos(wa) * 6.2, sin(wa) * 6.2)
	elif _phase == Phase.SCRAMBLE:
		var my_ri := int(p["room_idx"])
		var cur_xz_s := Vector2(pos.x, pos.z)
		var in_valid_room: bool = my_ri >= 0 and my_ri < _rooms.size()
		if in_valid_room and (not bool(_rooms[my_ri]["is_open"]) or (cur_xz_s.dot(_rooms[my_ri]["dir"] as Vector2) > R_WALL - 0.4 and absf(cur_xz_s.dot(_rooms[my_ri]["right"] as Vector2)) > DOOR_HALF_W - 0.55 and int(_rooms[my_ri]["status"]) == 3)):
			var rm_cur: Dictionary = _rooms[my_ri]
			target_xz = (rm_cur["dir"] as Vector2) * (R_WALL - 1.8)
		elif in_valid_room and bool(_rooms[my_ri]["is_open"]):
			var rm: Dictionary = _rooms[my_ri]
			var st := int(rm["status"])
			var rdir: Vector2 = rm["dir"] as Vector2
			if st == 2:
				target_xz = rdir * (R_WALL + 2.4)
			elif st == 3:
				var nearest_enemy := Vector3.ZERO
				var nd := 9999.0
				for opid in (rm["occupants"] as Array):
					if int(opid) == pid or not _players.has(opid):
						continue
					var opos: Vector3 = (_players[opid] as Dictionary)["pos"] as Vector3
					var d := pos.distance_to(opos)
					if d < nd:
						nd = d
						nearest_enemy = opos
				if nd < 999.0:
					target_xz = Vector2(nearest_enemy.x, nearest_enemy.z)
					if nd < SHOVE_RANGE * 0.95 and float(p["shove_cd"]) <= 0.0:
						var e_dir := Vector2(nearest_enemy.x - pos.x, nearest_enemy.z - pos.z).normalized()
						var byaw := float(p["yaw"])
						if e_dir.dot(Vector2(sin(byaw), cos(byaw))) >= 0.78:
							shove = true
				else:
					target_xz = rdir * (R_WALL + 2.2)
			else:
				target_xz = rdir * (R_WALL + 2.2)
		else:
			var best_ri := -1
			var best_score := -9999.0
			for rm in _rooms:
				if not bool(rm["is_open"]):
					continue
				var rdir: Vector2 = rm["dir"] as Vector2
				var door_pt := rdir * (R_WALL + 1.4)
				var dist := Vector2(pos.x, pos.z).distance_to(door_pt)
				var st := int(rm["status"])
				var bonus := 20.0 if st == 1 else (5.0 if st == 3 else -6.0)
				var sc := bonus - dist
				if sc > best_score:
					best_score = sc
					best_ri = int(rm["idx"])
			if best_ri >= 0:
				var rdir: Vector2 = _rooms[best_ri]["dir"] as Vector2
				var my_xz := Vector2(pos.x, pos.z)
				var depth := my_xz.dot(rdir)
				var side := absf(my_xz.dot(_rooms[best_ri]["right"] as Vector2))
				if depth < R_WALL - 0.8 and side > 1.0:
					target_xz = rdir * (R_WALL - 1.5)
				else:
					target_xz = rdir * (R_WALL + 2.2)
			else:
				target_xz = Vector2.ZERO
	else:
		target_xz = Vector2(pos.x, pos.z)

	var cur_b := Vector2(pos.x, pos.z)
	var d2 := target_xz - cur_b
	var dir := d2.normalized() if d2.length() > 0.35 else Vector2.ZERO
	if dir != Vector2.ZERO and cur_b.length() < R_HUB + PLAYER_R + 0.95 and cur_b.length() > 0.05:
		var rad_out := cur_b.normalized()
		if dir.dot(-rad_out) > 0.35:
			var tang := Vector2(-rad_out.y, rad_out.x)
			if tang.dot(dir) < 0.0:
				tang = -tang
			dir = (dir + tang * 1.15).normalized()
	return {"dir": dir, "shove": shove}


func _check_match_end() -> bool:
	var alive := _alive_pids()
	if alive.size() <= 1:
		if alive.size() == 1:
			var win_pid: int = int(alive[0])
			_scores[win_pid] = int(_scores.get(win_pid, 0)) + PTS_LAST_SURVIVOR
		_finish_round()
		return true
	return false


func _step_server(delta: float) -> void:
	if _ended:
		return

	_phase_t -= delta
	if _phase == Phase.INTRO:
		if _phase_t <= 0.0:
			_start_spin_phase()
		return
	# 开局倒计时结束后，中央转盘在整个对局期间持续旋转（抢房/核查/撤离全程保持趣味惯性，游戏结束立即停转销毁）
	if absf(_disc_ang_vel) > 0.001:
		_disc_yaw = wrapf(_disc_yaw + _disc_ang_vel * delta, -PI, PI)
	if _phase == Phase.SPIN:
		if _phase_t <= 0.0:
			_phase = Phase.SCRAMBLE
			_phase_t = SCRAMBLE_DURATION
			_configure_scramble_round()
	elif _phase == Phase.SCRAMBLE:
		if _phase_t <= 0.0:
			_resolve_scramble_round()
	elif _phase == Phase.RESOLVE:
		if _phase_t <= 0.0:
			if _check_match_end():
				return
			_start_evacuate_phase()
	elif _phase == Phase.EXECUTION:
		_step_execution(delta)
		return
	elif _phase == Phase.EVACUATE:
		if _phase_t <= 0.0:
			_resolve_evacuate_phase()
			return

	# 平滑更新 8 扇防爆门开关比例
	for rm in _rooms:
		var target_open := 0.0
		if _phase == Phase.SCRAMBLE and bool(rm["is_open"]):
			target_open = clampf(_phase_t / 1.2, 0.0, 1.0) if _phase_t < 1.2 else 1.0
		elif _phase == Phase.EVACUATE and bool(rm["evac_open"]):
			target_open = clampf(_phase_t / 1.0, 0.0, 1.0) if _phase_t < 1.0 else 1.0
		rm["door_open_frac"] = lerpf(float(rm["door_open_frac"]), target_open, clampf(delta * 9.5, 0.0, 1.0))

	var disc_spinning: bool = absf(_disc_ang_vel) > 0.001
	var disc_rot_step: float = _disc_ang_vel * delta * 0.65 if disc_spinning else 0.0
	var disc_cos: float = cos(disc_rot_step) if disc_spinning else 1.0
	var disc_sin: float = sin(disc_rot_step) if disc_spinning else 0.0
	var disc_r_sq: float = R_DISC * R_DISC

	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		p["shove_cd"] = maxf(0.0, float(p["shove_cd"]) - delta)
		p["shove_anim"] = maxf(0.0, float(p["shove_anim"]) - delta)
		p["stun"] = maxf(0.0, float(p["stun"]) - delta)

		var inp := {"dir": Vector2.ZERO, "shove": false}
		if bool(p["is_local"]) and not _is_pause_menu_open():
			inp["dir"] = _read_local_move_dir()
			inp["cam_yaw"] = _cam_yaw
			inp["shove"] = _pending_shove
			_pending_shove = false
		elif bool(p["is_local"]):
			_pending_shove = false
		elif bool(p["is_bot"]):
			inp = _bot_decide(int(pid), p, delta)
		elif _remote_inputs.has(pid):
			inp = _remote_inputs[pid]
			_remote_inputs[pid] = {"dir": inp["dir"], "cam_yaw": float(inp.get("cam_yaw", p["yaw"])), "shove": false}

		if not bool(p["alive"]):
			# 倒在中央圆盘上的玩家尸体随圆盘同步旋转
			if disc_spinning:
				var cpos: Vector3 = p["pos"] as Vector3
				if cpos.x * cpos.x + cpos.z * cpos.z <= disc_r_sq:
					p["pos"] = Vector3(cpos.x * disc_cos + cpos.z * disc_sin, cpos.y, -cpos.x * disc_sin + cpos.z * disc_cos)
					p["yaw"] = wrapf(float(p["yaw"]) + disc_rot_step, -PI, PI)
			continue

		var prev_pos: Vector3 = p["pos"] as Vector3
		var pos: Vector3 = prev_pos
		var vel: Vector3 = p["vel"] as Vector3
		var dir2: Vector2 = inp["dir"] as Vector2

		if float(p["stun"]) <= 0.0:
			vel.x = lerpf(vel.x, dir2.x * MOVE_SPEED, clampf(delta * 14.0, 0.0, 1.0))
			vel.z = lerpf(vel.z, dir2.y * MOVE_SPEED, clampf(delta * 14.0, 0.0, 1.0))
			if dir2.length_squared() > 0.02:
				p["yaw"] = lerp_angle(float(p["yaw"]), atan2(dir2.x, dir2.y), clampf(delta * 15.0, 0.0, 1.0))
			if bool(inp["shove"]):
				if dir2.length_squared() <= 0.02 and inp.has("cam_yaw"):
					p["yaw"] = float(inp["cam_yaw"])
				_do_shove(int(pid))
		else:
			vel.x = lerpf(vel.x, 0.0, clampf(delta * 4.5, 0.0, 1.0))
			vel.z = lerpf(vel.z, 0.0, clampf(delta * 4.5, 0.0, 1.0))

		if disc_spinning and bool(p["grounded"]) and (pos.x * pos.x + pos.z * pos.z <= disc_r_sq):
			var nx := pos.x * disc_cos + pos.z * disc_sin
			var nz := -pos.x * disc_sin + pos.z * disc_cos
			pos.x = nx
			pos.z = nz

		# 房间后墙风扇吹风：仅在抢房阶段对开启房间内的玩家生效
		# 刚进房的前 2.2s 风劲较小（方便后来者冲进去推人），贴近后墙风扇口风劲最强（杜绝贴最内层龟缩）
		var cur_ri := int(p["room_idx"])
		if _phase == Phase.SCRAMBLE and cur_ri >= 0 and cur_ri < _rooms.size() and bool(_rooms[cur_ri]["is_open"]):
			var stay_t: float = float(p.get("room_stay_t", 0.0)) + delta
			p["room_stay_t"] = stay_t
			var rm_w: Dictionary = _rooms[cur_ri]
			var rdir_w: Vector2 = rm_w["dir"] as Vector2
			var depth_w: float = Vector2(pos.x, pos.z).dot(rdir_w)
			var depth_norm: float = clampf((depth_w - R_WALL) / maxf(R_ROOM_BACK - R_WALL, 0.1), 0.0, 1.0)
			var entry_mult: float = lerpf(WIND_ENTRY_MIN_MULT, 1.0, clampf(stay_t / WIND_ENTRY_RAMP, 0.0, 1.0))
			var depth_mult: float = lerpf(WIND_DEPTH_MIN_MULT, WIND_DEPTH_MAX_MULT, depth_norm * depth_norm * 0.45 + depth_norm * 0.55)
			var wind_spd: float = clampf(WIND_BASE_SPEED * entry_mult * depth_mult, 0.75, 6.6)
			pos.x -= rdir_w.x * wind_spd * delta
			pos.z -= rdir_w.y * wind_spd * delta
		elif _phase == Phase.EVACUATE and cur_ri >= 0 and cur_ri < _rooms.size() and bool(_rooms[cur_ri]["evac_open"]):
			p["room_stay_t"] = 0.0
			var rm_ev: Dictionary = _rooms[cur_ri]
			if float(rm_ev["door_open_frac"]) > 0.25:
				var rdir_ev: Vector2 = rm_ev["dir"] as Vector2
				var rright_ev: Vector2 = rm_ev["right"] as Vector2
				# 撤离强风：直接把房内存活玩家吹出房门，同时轻微向门洞中心收束防止卡门框
				var side_ev: float = Vector2(pos.x, pos.z).dot(rright_ev)
				var center_pull: float = clampf(-side_ev * 4.5, -5.5, 5.5)
				pos.x += (-rdir_ev.x * WIND_EVAC_SPEED + rright_ev.x * center_pull) * delta
				pos.z += (-rdir_ev.y * WIND_EVAC_SPEED + rright_ev.y * center_pull) * delta
		else:
			p["room_stay_t"] = 0.0

		vel.y -= GRAVITY * delta
		var next_pos := pos + vel * delta
		if next_pos.y <= 0.0:
			next_pos.y = 0.0
			vel.y = 0.0
			p["grounded"] = true

		var pre_col_xz := Vector2(next_pos.x, next_pos.z)
		next_pos = _resolve_arena_collision(prev_pos, next_pos)
		if pre_col_xz.length() < R_HUB + PLAYER_R:
			var hub_nrm := Vector2(next_pos.x, next_pos.z).normalized()
			var in_v: float = vel.x * hub_nrm.x + vel.z * hub_nrm.y
			if in_v < 0.0:
				vel.x -= hub_nrm.x * in_v
				vel.z -= hub_nrm.y * in_v
		if (_phase == Phase.INTRO or _phase == Phase.SPIN) and pre_col_xz.length() > R_DISC - PLAYER_R:
			var nrm := pre_col_xz.normalized()
			var out_v: float = vel.x * nrm.x + vel.z * nrm.y
			if out_v > 0.0:
				vel.x -= nrm.x * out_v
				vel.z -= nrm.y * out_v
		p["pos"] = next_pos
		p["vel"] = vel

	_resolve_player_collisions(delta)
	_recompute_rooms()


func _resolve_player_collisions(delta: float) -> void:
	var alive_ids: Array = []
	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		if bool(p["alive"]) and not bool(p.get("disconnected", false)):
			alive_ids.append(pid)
	var n := alive_ids.size()
	if n < 2:
		return

	# 3 次迭代位置分离 + 柔和挤人速度传递（参考机械狂欢扫雷：角色严禁重叠，主动挤人可把对方轻微挪开）
	for iter in range(3):
		for i in range(n - 1):
			var pid_a = alive_ids[i]
			var pa: Dictionary = _players[pid_a]
			for j in range(i + 1, n):
				var pid_b = alive_ids[j]
				var pb: Dictionary = _players[pid_b]
				var pos_a: Vector3 = pa["pos"] as Vector3
				var pos_b: Vector3 = pb["pos"] as Vector3
				if absf(pos_a.y - pos_b.y) >= BODY_HEIGHT_GAP:
					continue

				var dx := pos_b.x - pos_a.x
				var dz := pos_b.z - pos_a.z
				var dist_sq := dx * dx + dz * dz
				if dist_sq >= BODY_MIN_DIST * BODY_MIN_DIST:
					continue

				var nx := 0.0
				var nz := 0.0
				var dist := sqrt(dist_sq)
				if dist > 0.0005:
					nx = dx / dist
					nz = dz / dist
				else:
					var seed_ang := fposmod(float(int(pid_a) * 37 + int(pid_b) * 73), TAU)
					nx = cos(seed_ang)
					nz = sin(seed_ang)
					dist = 0.0

				var overlap := BODY_MIN_DIST - dist
				var vel_a: Vector3 = pa["vel"] as Vector3
				var vel_b: Vector3 = pb["vel"] as Vector3
				var push_a := maxf(0.0, vel_a.x * nx + vel_a.z * nz)
				var push_b := maxf(0.0, -(vel_b.x * nx + vel_b.z * nz))

				# 主动走过来挤人的那一方占优，对方会顺着被挤方向轻微挪动让位
				var wa := 0.50
				var wb := 0.50
				var stun_a := float(pa.get("stun", 0.0))
				var stun_b := float(pb.get("stun", 0.0))
				if stun_a > 0.0 and stun_b <= 0.0:
					wa = 0.70
					wb = 0.30
				elif stun_b > 0.0 and stun_a <= 0.0:
					wa = 0.30
					wb = 0.70
				elif push_a > push_b + 0.35:
					wa = 0.36
					wb = 0.64
				elif push_b > push_a + 0.35:
					wa = 0.64
					wb = 0.36

				var new_a := Vector3(pos_a.x - nx * overlap * wa, pos_a.y, pos_a.z - nz * overlap * wa)
				var new_b := Vector3(pos_b.x + nx * overlap * wb, pos_b.y, pos_b.z + nz * overlap * wb)
				pa["pos"] = _resolve_arena_collision(pos_a, new_a)
				pb["pos"] = _resolve_arena_collision(pos_b, new_b)

				# 仅在首次迭代传递柔和挤动速度，避免多轮叠加抖动
				if iter == 0:
					var rel_approach := (vel_a.x - vel_b.x) * nx + (vel_a.z - vel_b.z) * nz
					if rel_approach > 0.15:
						var nudge := minf(rel_approach * CROWD_NUDGE_FACTOR, CROWD_NUDGE_MAX)
						var damp := clampf(delta * 18.0, 0.25, 1.0)
						vel_a.x -= nx * nudge * wa * damp
						vel_a.z -= nz * nudge * wa * damp
						vel_b.x += nx * nudge * wb * damp
						vel_b.z += nz * nudge * wb * damp
						pa["vel"] = vel_a
						pb["vel"] = vel_b


func _finish_round() -> void:
	if _ended:
		return
	_ended = true
	_phase = Phase.ENDED
	var out: Dictionary = {}
	var ranked_pids: Array = []
	for pid in _players.keys():
		if bool((_players[pid] as Dictionary).get("disconnected", false)):
			out[pid] = 0
		else:
			ranked_pids.append(pid)
	ranked_pids.sort_custom(func(a, b) -> bool:
		var pa: Dictionary = _players[a] as Dictionary
		var pb: Dictionary = _players[b] as Dictionary
		var aa: int = 1 if bool(pa["alive"]) else 0
		var ab: int = 1 if bool(pb["alive"]) else 0
		if aa != ab:
			return aa > ab
		return int(_scores.get(a, 0)) > int(_scores.get(b, 0))
	)
	var bal = Engine.get_meta(&"mpgm_score_balancer") if Engine.has_meta(&"mpgm_score_balancer") else null
	var n: int = ranked_pids.size()
	var cur_rank: int = 1
	for i in range(n):
		var pid = ranked_pids[i]
		if i > 0:
			var prev_p = ranked_pids[i - 1]
			var same_alive: bool = bool((_players[prev_p] as Dictionary)["alive"]) == bool((_players[pid] as Dictionary)["alive"])
			if not (same_alive and int(_scores.get(prev_p, 0)) == int(_scores.get(pid, 0))):
				cur_rank = i + 1
		if bal != null:
			out[pid] = int(bal.call("ranked_score_1based", cur_rank, n))
		else:
			out[pid] = int(_scores.get(pid, 0))
	if multiplayer != null and multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		_rpc_round_over.rpc(out)
	else:
		_rpc_round_over(out)


@rpc("authority", "call_local", "reliable")
func _rpc_round_over(final_scores: Dictionary) -> void:
	_active = false
	_ended = true
	_phase = Phase.ENDED
	_disc_ang_vel = 0.0
	set_physics_process(false)
	set_process_unhandled_input(false)
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _guide_arrow != null and is_instance_valid(_guide_arrow):
		_guide_arrow.visible = false
	if _top_lbl != null and is_instance_valid(_top_lbl):
		var alive_n := _alive_pids().size()
		_top_lbl.text = "唯一幸存者" if alive_n == 1 else "全员出局"
	if _is_server_sim:
		round_finished.emit(final_scores)


func _build_snapshot() -> Dictionary:
	var plist: Array = []
	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		var pv: Vector3 = p["vel"] as Vector3
		var spd: float = roundf(Vector2(pv.x, pv.z).length() * 100.0) * 0.01
		plist.append([
			int(pid), p["pos"], float(p["yaw"]), bool(p["alive"]),
			float(p["stun"]), float(p["shove_anim"]), int(_scores.get(pid, 0)),
			int(p["room_idx"]), spd, bool(p.get("disconnected", false)),
		])
	var rlist: Array = []
	for rm in _rooms:
		rlist.append([
			bool(rm["is_open"]), int(rm["target"]), float(rm["door_open_frac"]),
			int(rm["status"]), (rm["occupants"] as Array).size(), bool(rm["evac_open"]),
		])
	return {
		"ph": _phase, "pt": _phase_t, "ri": _round_idx, "od": _open_door_count,
		"ts": _total_safe_slots, "dy": _disc_yaw, "ex": _exec_aim_pos,
		"em": _exec_cam_mode, "er": _exec_room_idx, "ed": _exec_hall_dir, "es": _exec_banner,
		"p": plist, "r": rlist,
	}


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_snapshot(snap: Dictionary) -> void:
	if _is_server_sim or not _active or _ended:
		return
	_phase = int(snap.get("ph", _phase))
	_phase_t = float(snap.get("pt", _phase_t))
	_round_idx = int(snap.get("ri", _round_idx))
	_open_door_count = int(snap.get("od", _open_door_count))
	_total_safe_slots = int(snap.get("ts", _total_safe_slots))
	_net_disc_yaw = float(snap.get("dy", _net_disc_yaw))
	if snap.has("ex"):
		_exec_aim_pos = snap["ex"] as Vector3
	_exec_cam_mode = int(snap.get("em", _exec_cam_mode))
	_exec_room_idx = int(snap.get("er", _exec_room_idx))
	if snap.has("ed"):
		_exec_hall_dir = snap["ed"] as Vector2
	_exec_banner = str(snap.get("es", _exec_banner))
	for row in snap.get("p", []):
		var pid: int = int(row[0])
		if _players.has(pid):
			var p: Dictionary = _players[pid]
			p["net_pos"] = row[1] as Vector3
			p["net_yaw"] = float(row[2])
			p["alive"] = bool(row[3])
			p["stun"] = float(row[4])
			p["shove_anim"] = float(row[5])
			_scores[pid] = int(row[6])
			p["room_idx"] = int(row[7])
			if row.size() > 8:
				p["net_speed"] = float(row[8])
			if row.size() > 9:
				p["disconnected"] = bool(row[9])
	var rlist: Array = snap.get("r", [])
	for i in range(mini(rlist.size(), _rooms.size())):
		var rr: Array = rlist[i]
		_rooms[i]["is_open"] = bool(rr[0])
		_rooms[i]["target"] = int(rr[1])
		_rooms[i]["net_door_frac"] = float(rr[2])
		_rooms[i]["status"] = int(rr[3])
		_rooms[i]["net_cnt"] = int(rr[4])
		_rooms[i]["evac_open"] = bool(rr[5])


# ---------------------------------------------------------------------------
# 8. 主循环、鼠标环绕相机、骨骼推人动画与 HUD 更新
# ---------------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	if not _active:
		return
	var step_dt := minf(delta, 0.05)
	if _is_server_sim:
		_step_server(step_dt)
		_net_sync_acc += step_dt
		if _net_sync_acc >= NET_SYNC_INTERVAL:
			_net_sync_acc = 0.0
			if multiplayer != null and multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
				_rpc_sync_snapshot.rpc(_build_snapshot())
	else:
		_phase_t = maxf(0.0, _phase_t - step_dt)
		_disc_yaw = lerp_angle(_disc_yaw, _net_disc_yaw, clampf(step_dt * 14.0, 0.0, 1.0))
		for rm in _rooms:
			rm["door_open_frac"] = lerpf(float(rm["door_open_frac"]), float(rm.get("net_door_frac", rm["door_open_frac"])), clampf(step_dt * 14.0, 0.0, 1.0))
		if _is_pause_menu_open():
			_pending_shove = false
			return
		var can_act := _is_local_alive() and _phase != Phase.EXECUTION and _phase != Phase.ENDED
		if _pending_shove:
			if can_act and multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_client_shove.rpc_id(1, _cam_yaw)
			_pending_shove = false
		_input_send_acc += step_dt
		if _input_send_acc >= 0.033:
			_input_send_acc = 0.0
			if can_act and multiplayer != null and multiplayer.has_multiplayer_peer():
				var dir := _read_local_move_dir()
				_rpc_client_input.rpc_id(1, dir.x, dir.y, _cam_yaw)


func _process(raw_delta: float) -> void:
	if not _active:
		return
	if _is_pause_menu_open() and DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var delta := minf(raw_delta, 0.05)
	_sim_time += delta
	_update_visuals(delta)
	_update_tp_camera(delta)
	_update_hud(delta)


func _is_local_alive() -> bool:
	return _players.has(_local_pid) and bool((_players[_local_pid] as Dictionary)["alive"])


func _sorted_alive_pids() -> Array:
	var alive := _alive_pids()
	alive.sort()
	return alive


func _ensure_spectate_target() -> int:
	var alive := _sorted_alive_pids()
	if alive.is_empty():
		_spectate_pid = -1
		return -1
	if _spectate_pid in alive and _players.has(_spectate_pid):
		return _spectate_pid
	_spectate_pid = int(alive[0])
	_cam_yaw = float((_players[_spectate_pid] as Dictionary)["yaw"])
	_score_sig = ""
	return _spectate_pid


func _cycle_spectate_target() -> void:
	var alive := _sorted_alive_pids()
	if alive.is_empty():
		_spectate_pid = -1
		return
	var idx := alive.find(_spectate_pid)
	var next_idx := (idx + 1) % alive.size() if idx >= 0 else 0
	_spectate_pid = int(alive[next_idx])
	if _players.has(_spectate_pid):
		_cam_yaw = float((_players[_spectate_pid] as Dictionary)["yaw"])
	_score_sig = ""
	_play_sfx(_sfx_gear, 1.45)



func _apply_mat_group_alpha(mats: Array, alpha: float) -> void:
	var transparent: bool = alpha < 0.98
	for m in mats:
		var sm := m as StandardMaterial3D
		if sm == null:
			continue
		var want_mode := BaseMaterial3D.TRANSPARENCY_ALPHA if transparent else BaseMaterial3D.TRANSPARENCY_DISABLED
		if sm.transparency != want_mode:
			sm.transparency = want_mode
		if absf(sm.albedo_color.a - alpha) > 0.005:
			var c := sm.albedo_color
			c.a = alpha
			sm.albedo_color = c

func _clip_tp_camera(focus: Vector3, desired: Vector3, room_idx: int) -> Vector3:
	var f_xz := Vector2(focus.x, focus.z)
	var d_xz := Vector2(desired.x, desired.z)
	var ray := desired - focus

	# 方案 A：进房后不再对门框/侧墙硬裁剪贴脸（由半透明遮挡处理），仅防相机穿出房间后墙外侧
	if room_idx >= 0 and room_idx < _rooms.size():
		var rm: Dictionary = _rooms[room_idx]
		var rdir: Vector2 = rm["dir"] as Vector2
		var f_d := f_xz.dot(rdir)
		var d_d := d_xz.dot(rdir)
		var dd := d_d - f_d
		var t_max := 1.0
		var back_lim := R_ROOM_BACK - 0.35
		if dd > 0.001 and d_d > back_lim:
			t_max = minf(t_max, maxf(0.28, (back_lim - f_d) / dd))
		var clipped := focus + ray * t_max
		clipped.y = clampf(clipped.y, 1.05, 4.60)
		return clipped

	# 大厅内防止相机穿出外墙
	var hall_lim := R_WALL - 0.42
	if d_xz.length() > hall_lim and f_xz.length() < hall_lim:
		var r2 := d_xz - f_xz
		var a := r2.dot(r2)
		if a > 0.0001:
			var b := 2.0 * f_xz.dot(r2)
			var c := f_xz.dot(f_xz) - hall_lim * hall_lim
			var disc := b * b - 4.0 * a * c
			if disc >= 0.0:
				var t_hit := clampf((-b + sqrt(disc)) / (2.0 * a), 0.18, 1.0)
				return focus + ray * t_hit
	return desired


func _safe_cam_look_at(focus: Vector3) -> void:
	if _cam == null or not is_instance_valid(_cam):
		return
	var to_f := focus - _cam.position
	if to_f.length() > 0.15 and absf(to_f.normalized().dot(Vector3.UP)) < 0.998:
		_cam.look_at(focus, Vector3.UP)


func _update_tp_camera(delta: float) -> void:
	if _cam == null:
		return
	var lp: Dictionary = _players.get(_local_pid, {}) as Dictionary
	_shake_trauma = maxf(0.0, _shake_trauma - delta * 1.6)
	var shake := Vector3.ZERO
	if _shake_trauma > 0.0:
		var mag := _shake_trauma * _shake_trauma * 0.16
		shake = Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)

	# 逐房核查 / 激光处决阶段：
	# 模式 1：视角依次切到每个有人的开启房间上方，同时看清门上数字与房内人数，不合格当场射杀倒地！
	# 模式 0：视角切到顶部激光枪后上方，射杀门外或未回圆盘的玩家！
	var is_outside_exec := (_phase == Phase.EXECUTION and not (_exec_cam_mode == 1 and _exec_room_idx >= 0 and _exec_room_idx < _rooms.size()))
	if _center_gantry != null:
		_center_gantry.visible = not is_outside_exec
	var target_fov := 68.0 if _phase == Phase.EXECUTION else 62.0
	_cam.fov = lerpf(_cam.fov, target_fov, clampf(delta * 8.0, 0.0, 1.0))

	if _phase == Phase.EXECUTION:
		if _exec_cam_mode == 1 and _exec_room_idx >= 0 and _exec_room_idx < _rooms.size():
			# 房间后墙正上方俯拍机位（完全位于后墙以内且高于墙顶），100%覆盖门边至后墙全角落，零死角零遮挡！
			var rm_e: Dictionary = _rooms[_exec_room_idx]
			var rdir: Vector2 = rm_e["dir"] as Vector2
			var cam_xz := rdir * (R_ROOM_BACK - 0.30)
			var foc_xz := rdir * (R_WALL + 2.25)
			var cam_r := Vector3(cam_xz.x, 6.00, cam_xz.y)
			var focus_r := Vector3(foc_xz.x, 0.40, foc_xz.y)
			_cam.position = _cam.position.lerp(cam_r, clampf(delta * 10.0, 0.0, 1.0)) + shake
			_safe_cam_look_at(focus_r)
			return
		else:
			# 顶部激光轨道内侧下方 180° 俯射视角（避开中控悬吊环与顶部圆环轨道），零遮挡覆盖整个半区，最多只切换 2 次！
			var hdir := _exec_hall_dir.normalized() if _exec_hall_dir.length() > 0.01 else Vector2.RIGHT
			var cam_top := Vector3(-hdir.x * 9.8, 9.4, -hdir.y * 9.8)
			var focus_top := Vector3(hdir.x * 6.5, 0.6, hdir.y * 6.5)
			_cam.position = _cam.position.lerp(cam_top, clampf(delta * 8.0, 0.0, 1.0)) + shake
			_safe_cam_look_at(focus_top)
			return

	var cam_fwd := Vector2(sin(_cam_yaw), cos(_cam_yaw))
	var follow_p: Dictionary = {}
	if not lp.is_empty() and bool(lp.get("alive", false)):
		_spectate_pid = -1
		follow_p = lp
	else:
		var spid := _ensure_spectate_target()
		if spid != -1 and _players.has(spid):
			follow_p = _players[spid]

	_cam_view_room_idx = -1
	if not follow_p.is_empty():
		var pos: Vector3 = follow_p["pos"] as Vector3
		var pivot := Vector3(pos.x, pos.y + TP_CAM_PIVOT_Y, pos.z)
		var ri := int(follow_p["room_idx"])
		var in_room := ri >= 0
		_cam_view_room_idx = ri if in_room else -1
		# 方案 A：进房平滑微调距离（取消硬切贴脸），并保持舒适俯视高度
		var target_dist: float = 4.55 if in_room else TP_CAM_DIST
		_cam_eff_dist = lerpf(_cam_eff_dist, target_dist, clampf(delta * 8.0, 0.0, 1.0))
		var eff_pitch: float = minf(_cam_pitch, -0.34) if in_room else _cam_pitch
		var horiz_dist: float = _cam_eff_dist * cos(eff_pitch)
		var raw_cam_y: float = pivot.y - sin(eff_pitch) * _cam_eff_dist
		var min_cam_y: float = 1.05 if in_room else 0.85
		var max_cam_y: float = 4.60 if in_room else 7.20
		var cam_y: float = clampf(raw_cam_y, min_cam_y, max_cam_y)
		var lift_y: float = maxf(0.0, cam_y - raw_cam_y)
		var focus := Vector3(pos.x, pivot.y + lift_y, pos.z)
		var desired := Vector3(
			pos.x - cam_fwd.x * horiz_dist,
			cam_y,
			pos.z - cam_fwd.y * horiz_dist
		)
		desired = _clip_tp_camera(pivot, desired, ri)
		_cam.position = _cam.position.lerp(desired, clampf(delta * 14.0, 0.0, 1.0)) + shake
		_safe_cam_look_at(focus)
	else:
		var desired_o := Vector3(-cam_fwd.x * 15.5, 11.5, -cam_fwd.y * 15.5)
		var focus_o := Vector3(0.0, 1.2, 0.0)
		_cam.position = _cam.position.lerp(desired_o, clampf(delta * 8.0, 0.0, 1.0)) + shake
		_safe_cam_look_at(focus_o)


func _update_visuals(delta: float) -> void:
	if _disc_node != null:
		_disc_node.rotation.y = _disc_yaw
	if _disc_barrier != null:
		var lock_disc: bool = (_phase == Phase.INTRO or _phase == Phase.SPIN)
		var target_bf: float = 1.0 if lock_disc else 0.0
		_disc_barrier_frac = lerpf(_disc_barrier_frac, target_bf, clampf(delta * (10.0 if lock_disc else 14.0), 0.0, 1.0))
		if _disc_barrier_frac <= 0.02 and not lock_disc:
			_disc_barrier_frac = 0.0
			_disc_barrier.visible = false
		else:
			_disc_barrier.visible = true
			_disc_barrier.scale.y = maxf(0.02, _disc_barrier_frac)
			_disc_barrier.position.y = 1.275 * _disc_barrier_frac
			if _disc_barrier_mat != null:
				var bcol := Color(1.0, 0.62, 0.18) if (_phase == Phase.SPIN and _phase_t <= 1.5) else Color(0.18, 0.90, 0.74)
				_disc_barrier_mat.set_shader_parameter("u_color", bcol)
				_disc_barrier_mat.set_shader_parameter("u_alpha", 0.45 * _disc_barrier_frac)

	# 中央圆盘边缘安全光环：仅在阶段切换或撤离闪烁时更新材质，减少每帧 GPU 状态写入
	if _disc_rim_mat != null:
		if _phase != _last_disc_rim_phase:
			_last_disc_rim_phase = _phase
			if _phase == Phase.EVACUATE:
				_disc_rim_mat.albedo_color = Color("#4be39c")
				_disc_rim_mat.emission = Color("#2ce8a2")
			elif _phase == Phase.EXECUTION:
				_disc_rim_mat.albedo_color = Color("#ff385c")
				_disc_rim_mat.emission = Color("#ff2a5f")
				_disc_rim_mat.emission_energy_multiplier = 0.85
			else:
				_disc_rim_mat.albedo_color = Color("#2ce8b5")
				_disc_rim_mat.emission = Color("#2ce8b5")
				_disc_rim_mat.emission_energy_multiplier = 0.25
		if _phase == Phase.EVACUATE:
			_disc_rim_mat.emission_energy_multiplier = 1.25 * (0.65 + 0.35 * sin(_sim_time * 14.0))

	# 顶部激光枪滑行、瞄准与高能激光束渲染
	if _turret_carriage != null and _turret_head != null:
		var desired_ang := _turret_angle
		if _phase == Phase.EXECUTION:
			var aim_xz := Vector2(_exec_aim_pos.x, _exec_aim_pos.z)
			if aim_xz.length() > 0.6:
				desired_ang = atan2(aim_xz.y, aim_xz.x)
			_turret_angle = lerp_angle(_turret_angle, desired_ang, clampf(delta * 8.5, 0.0, 1.0))
		else:
			_turret_angle = wrapf(_turret_angle + delta * 0.45, -PI, PI)
		_turret_carriage.position = Vector3(cos(_turret_angle) * TURRET_RAIL_R, TURRET_Y, sin(_turret_angle) * TURRET_RAIL_R)

		var look_target := _exec_aim_pos if _phase == Phase.EXECUTION else Vector3(0.0, 0.5, 0.0)
		var head_pos := _turret_head.global_position
		var to_t := look_target - head_pos
		if to_t.length() > 0.2:
			var up_v := Vector3.UP if absf(to_t.normalized().dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
			_turret_head.look_at(look_target, up_v)

		if _turret_beacon_mat != null:
			if _phase == Phase.EXECUTION:
				_turret_beacon_mat.emission_energy_multiplier = 1.65 + 0.65 * sin(_sim_time * 24.0)
			elif _phase == Phase.EVACUATE:
				_turret_beacon_mat.emission_energy_multiplier = 0.95 + 0.35 * sin(_sim_time * 12.0)
			else:
				_turret_beacon_mat.emission_energy_multiplier = 0.45

	if _laser_beam != null:
		if _laser_beam_t > 0.0:
			_laser_beam_t = maxf(0.0, _laser_beam_t - delta)
			var frac := clampf(_laser_beam_t / 0.28, 0.0, 1.0)
			var dist := _laser_beam_from.distance_to(_laser_beam_to)
			if dist > 0.15:
				_laser_beam.visible = true
				_laser_beam.position = _laser_beam_from
				var dir_b := (_laser_beam_to - _laser_beam_from).normalized()
				var up_b := Vector3.UP if absf(dir_b.dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
				_laser_beam.look_at(_laser_beam_to, up_b)
				var w := lerpf(0.25, 1.45, frac)
				_laser_beam.scale = Vector3(w, w, dist)
				if _laser_muzzle_light != null:
					_laser_muzzle_light.visible = true
					_laser_muzzle_light.position = _laser_beam_from
					_laser_muzzle_light.light_energy = 5.5 * frac
				if _laser_hit_light != null:
					_laser_hit_light.visible = true
					_laser_hit_light.position = _laser_beam_to
					_laser_hit_light.light_energy = 6.5 * frac
		else:
			_laser_beam.visible = false
			if _laser_muzzle_light != null and _laser_muzzle_light.visible:
				_laser_muzzle_light.visible = false
				_laser_muzzle_light.light_energy = 0.0
			if _laser_hit_light != null and _laser_hit_light.visible:
				_laser_hit_light.visible = false
				_laser_hit_light.light_energy = 0.0

	if _center_sign_num != null:
		var ctxt := ""
		var ccol := Color.WHITE
		if _phase == Phase.INTRO:
			ctxt = "%d" % maxi(1, ceili(_phase_t))
			ccol = Color("#ffe066")
		elif _phase == Phase.SCRAMBLE:
			ctxt = "%ds" % maxi(0, ceili(_phase_t))
			ccol = Color("#ff3b5c") if _phase_t <= 3.0 else Color("#ffe066")
		elif _phase == Phase.RESOLVE:
			ctxt = "✓"
			ccol = Color("#4be39c")
		elif _phase == Phase.EXECUTION:
			ctxt = "✕"
			ccol = Color("#ff2a5f")
		elif _phase == Phase.EVACUATE:
			ctxt = "%ds" % maxi(0, ceili(_phase_t))
			ccol = Color("#ff3b5c") if _phase_t <= 2.0 else Color("#ff9436")
		_center_sign_num.visible = not ctxt.is_empty()
		if ctxt != _last_center_txt:
			_last_center_txt = ctxt
			_center_sign_num.text = ctxt
		if not ccol.is_equal_approx(_last_center_col):
			_last_center_col = ccol
			_center_sign_num.modulate = ccol

	for rm in _rooms:
		var dm := rm["door_mesh"] as Node3D
		dm.position.y = lerpf(1.45, 4.35, float(rm["door_open_frac"]))
		var fan_sp := rm.get("fan_spinner") as Node3D
		var evac_wind: bool = (_phase == Phase.EVACUATE and bool(rm["evac_open"]))
		var wind_active: bool = (_phase == Phase.SCRAMBLE and bool(rm["is_open"])) or evac_wind
		if fan_sp != null and is_instance_valid(fan_sp):
			var fan_spd := 24.0 if evac_wind else (11.5 if wind_active else 1.6)
			fan_sp.rotate_z(delta * fan_spd)

		var st := int(rm["status"])
		var cap := int(rm["target"])
		var tmat := rm["thresh_mat"] as StandardMaterial3D
		var lmat := rm["lintel_mat"] as StandardMaterial3D
		var nlbl := rm["num_label"] as Label3D
		var slbl := rm["sub_label"] as Label3D

		var want_num := ""
		var want_num_col := Color.WHITE
		var want_sub := ""
		var want_sub_col := Color.WHITE
		if _phase == Phase.EVACUATE and bool(rm["evac_open"]):
			var blink_e := 0.55 + 0.45 * sin(_sim_time * 16.0)
			if str(rm.get("vis_state", "")) != "evac":
				rm["vis_state"] = "evac"
				tmat.albedo_color = Color("#ffae33")
				tmat.emission_enabled = true
				tmat.emission = Color("#ffae33")
				lmat.albedo_color = Color("#ffae33")
				lmat.emission_enabled = true
				lmat.emission = Color("#ffae33")
			tmat.emission_energy_multiplier = 0.80 * blink_e
			lmat.emission_energy_multiplier = 0.80 * blink_e
			want_num = "--"
			want_num_col = Color("#5a6674")
			want_sub = ""
			want_sub_col = Color("#6c7a8a")
		elif st == 0 or cap <= 0 or (not bool(rm["is_open"]) and _phase != Phase.RESOLVE and _phase != Phase.EXECUTION):
			if str(rm.get("vis_state", "")) != "closed":
				rm["vis_state"] = "closed"
				tmat.albedo_color = Color("#3a4554")
				tmat.emission_enabled = false
				lmat.albedo_color = Color("#3a4554")
				lmat.emission_enabled = false
			want_num = "--"
			want_num_col = Color("#5a6674")
			want_sub = ""
			want_sub_col = Color("#6c7a8a")
		elif st == 2:
			if str(rm.get("vis_state", "")) != "ok":
				rm["vis_state"] = "ok"
				tmat.albedo_color = Color("#2ce8a2")
				tmat.emission_enabled = true
				tmat.emission = Color("#2ce8a2")
				tmat.emission_energy_multiplier = 0.70
				lmat.albedo_color = Color("#2ce8a2")
				lmat.emission_enabled = true
				lmat.emission = Color("#2ce8a2")
				lmat.emission_energy_multiplier = 0.75
			want_num = "%d" % cap
			want_num_col = Color("#ff2442")
			want_sub = ""
			want_sub_col = Color("#5cffbe")
		elif st == 3:
			var blink := 0.55 + 0.45 * sin(_sim_time * 18.0)
			if str(rm.get("vis_state", "")) != "over":
				rm["vis_state"] = "over"
				tmat.albedo_color = Color("#ff385c")
				tmat.emission_enabled = true
				tmat.emission = Color("#ff385c")
				lmat.albedo_color = Color("#ff385c")
				lmat.emission_enabled = true
				lmat.emission = Color("#ff385c")
			tmat.emission_energy_multiplier = 0.85 * blink
			lmat.emission_energy_multiplier = 0.90 * blink
			want_num = "%d" % cap
			want_num_col = Color("#ff2442")
			want_sub = ""
			want_sub_col = Color("#ff5c78")
		else:
			if str(rm.get("vis_state", "")) != "need":
				rm["vis_state"] = "need"
				tmat.albedo_color = Color("#ffd86b")
				tmat.emission_enabled = true
				tmat.emission = Color("#ffd86b")
				tmat.emission_energy_multiplier = 0.58
				lmat.albedo_color = Color("#ffd86b")
				lmat.emission_enabled = true
				lmat.emission = Color("#ffd86b")
				lmat.emission_energy_multiplier = 0.58
			want_num = "%d" % cap
			want_num_col = Color("#ff2442")
			want_sub = ""
			want_sub_col = Color("#ffe44d")
		# 方案 A 优化：进房时同步淡出本房门框/侧墙，以及门左右两侧相邻的外围大厅砖墙与立柱，彻底消除斜向遮挡
		var r_idx := int(rm["idx"])
		var is_my_room: bool = (_phase != Phase.EXECUTION and _cam_view_room_idx >= 0 and r_idx == _cam_view_room_idx)
		var prev_room_idx: int = (_cam_view_room_idx - 1 + ROOM_COUNT) % ROOM_COUNT if _cam_view_room_idx >= 0 else -1
		var is_adj_outer_wall: bool = (_phase != Phase.EXECUTION and _cam_view_room_idx >= 0 and (r_idx == _cam_view_room_idx or r_idx == prev_room_idx))
		var want_front_a: float = 0.14 if is_my_room else 1.0
		var want_side_a: float = 0.20 if is_my_room else 1.0
		var want_outer_a: float = 0.12 if is_adj_outer_wall else 1.0
		var fade_step := clampf(delta * 12.0, 0.0, 1.0)
		var prev_fa: float = float(rm.get("alpha_front", 1.0))
		var prev_sa: float = float(rm.get("alpha_left", 1.0))
		var prev_oa: float = float(rm.get("alpha_outer", 1.0))
		var fa: float = lerpf(prev_fa, want_front_a, fade_step)
		var sa: float = lerpf(prev_sa, want_side_a, fade_step)
		var oa: float = lerpf(prev_oa, want_outer_a, fade_step)
		if absf(fa - want_front_a) < 0.01:
			fa = want_front_a
		if absf(sa - want_side_a) < 0.01:
			sa = want_side_a
		if absf(oa - want_outer_a) < 0.01:
			oa = want_outer_a
		if absf(fa - prev_fa) > 0.0005:
			rm["alpha_front"] = fa
			_apply_mat_group_alpha(rm["front_mats"] as Array, fa)
		if absf(sa - prev_sa) > 0.0005:
			rm["alpha_left"] = sa
			rm["alpha_right"] = sa
			_apply_mat_group_alpha(rm["left_mats"] as Array, sa)
			_apply_mat_group_alpha(rm["right_mats"] as Array, sa)
		if absf(oa - prev_oa) > 0.0005:
			rm["alpha_outer"] = oa
			_apply_mat_group_alpha(rm["outer_mats"] as Array, oa)
		var ftg := rm.get("front_top_group") as Node3D
		if ftg != null:
			ftg.visible = not is_my_room
		dm.visible = not (is_my_room and float(rm["door_open_frac"]) > 0.45)
		if want_num != str(rm.get("vis_num", "")):
			rm["vis_num"] = want_num
			nlbl.text = want_num
		if not nlbl.modulate.is_equal_approx(want_num_col):
			nlbl.modulate = want_num_col
		if want_sub != str(rm.get("vis_sub", "")):
			rm["vis_sub"] = want_sub
			slbl.text = want_sub
			nlbl.position.y = 4.30 if want_sub.is_empty() else 4.55
		if not slbl.modulate.is_equal_approx(want_sub_col):
			slbl.modulate = want_sub_col

	for pid in _players.keys():
		var p: Dictionary = _players[pid]
		var actor := _actors.get(pid) as Node3D
		if actor == null:
			continue
		var alive := bool(p["alive"])
		actor.visible = not bool(p.get("disconnected", false))

		if not _is_server_sim:
			var cur_p: Vector3 = p["pos"] as Vector3
			var target_p: Vector3 = p["net_pos"] as Vector3
			if cur_p.distance_squared_to(target_p) > 25.0:
				p["pos"] = target_p
			else:
				p["pos"] = cur_p.lerp(target_p, clampf(delta * 16.0, 0.0, 1.0))
			p["yaw"] = lerp_angle(float(p["yaw"]), float(p.get("net_yaw", p["yaw"])), clampf(delta * 16.0, 0.0, 1.0))
		var pos: Vector3 = p["pos"] as Vector3
		var prev_pos := actor.position
		var vis := p.get("visual") as Node3D
		var ap := p.get("anim") as AnimationPlayer

		if not alive:
			# 被激光枪射杀后平滑倒地并留在地面上
			var prev_fp: float = float(p["fall_prog"])
			if prev_fp < 1.0:
				var fp: float = minf(1.0, prev_fp + delta * 5.2)
				p["fall_prog"] = fp
				var ease_fp := 1.0 - pow(1.0 - fp, 2.0)
				actor.position = Vector3(pos.x, lerpf(pos.y, 0.16, ease_fp), pos.z)
				if vis != null:
					vis.rotation.y = float(p["yaw"])
					vis.rotation.x = lerpf(0.0, PI * 0.48, ease_fp)
					vis.rotation.z = lerpf(0.0, 0.26 * float(p["fall_dir"]), ease_fp)
				var plbl := p.get("label") as Label3D
				if plbl != null:
					plbl.position.y = lerpf(2.38, 0.85, ease_fp)
			else:
				var target_dead_pos := Vector3(pos.x, 0.16, pos.z)
				if actor.position.distance_squared_to(target_dead_pos) > 0.0001:
					actor.position = target_dead_pos
				if vis != null and absf(vis.rotation.y - float(p["yaw"])) > 0.002:
					vis.rotation.y = float(p["yaw"])
			if ap != null and ap.is_playing():
				ap.stop()
			if not bool(p.get("dead_lbl_set", false)):
				p["dead_lbl_set"] = true
				var plbl2 := p.get("label") as Label3D
				if plbl2 != null:
					plbl2.text = "✕ " + str(p["nick"])
					plbl2.modulate = Color(0.75, 0.26, 0.34, 0.60)
			continue

		actor.position = pos
		if vis != null:
			vis.rotation.y = float(p["yaw"])
			vis.rotation.x = lerpf(vis.rotation.x, 0.0, clampf(delta * 12.0, 0.0, 1.0))
			if float(p["stun"]) > 0.0:
				vis.rotation.z = sin(_sim_time * 32.0) * 0.24
			else:
				vis.rotation.z = lerpf(vis.rotation.z, 0.0, clampf(delta * 12.0, 0.0, 1.0))

		var smod := p.get("shove_mod") as _ShoveArmModifier
		if smod != null:
			var sa := float(p["shove_anim"])
			smod.shove_weight = clampf(sa / 0.22, 0.0, 1.0) if sa > 0.0 else 0.0
		if ap != null and is_instance_valid(ap):
			var raw_speed: float = 0.0
			if _is_server_sim:
				var pv: Vector3 = p["vel"] as Vector3
				raw_speed = Vector2(pv.x, pv.z).length()
			elif float(p.get("net_speed", -1.0)) >= 0.0:
				raw_speed = float(p["net_speed"])
			else:
				raw_speed = Vector2(pos.x - prev_pos.x, pos.z - prev_pos.z).length() / maxf(delta, 0.001)
			var move_speed: float = lerpf(float(p.get("anim_speed", 0.0)), raw_speed, clampf(delta * 18.0, 0.0, 1.0))
			p["anim_speed"] = move_speed
			var desired_anim: StringName = &"mp_mod/idle"
			var desired_speed: float = 1.0
			var blend_time: float = 0.12
			if float(p["stun"]) > 0.1 and ap.has_animation(&"mp_mod/shoved"):
				desired_anim = &"mp_mod/shoved"
				desired_speed = 1.0
				blend_time = 0.06
			elif move_speed > 0.45 and ap.has_animation(&"mp_mod/run"):
				desired_anim = &"mp_mod/run"
				desired_speed = clampf(move_speed / MOVE_SPEED, 0.60, 1.35)
				blend_time = 0.10
			ap.speed_scale = desired_speed
			if ap.has_animation(desired_anim):
				if ap.current_animation != desired_anim or (desired_anim != &"mp_mod/shoved" and not ap.is_playing()):
					ap.play(desired_anim, blend_time)

	# 脚下 3D 指引箭头：抢房阶段取消指引让玩家自行寻房；仅撤离阶段若仍滞留房内/门外时以橙红箭头指向中央大厅
	if _guide_arrow != null and _players.has(_local_pid):
		var lp: Dictionary = _players[_local_pid]
		var lpos: Vector3 = lp["pos"] as Vector3
		var amat := _guide_arrow.get_meta("mat") as StandardMaterial3D
		if _phase == Phase.EVACUATE and bool(lp["alive"]) and (int(lp["room_idx"]) >= 0 or Vector2(lpos.x, lpos.z).length() > R_DISC - 0.15):
			_guide_arrow.visible = true
			_guide_arrow.position = Vector3(lpos.x, lpos.y + 0.06, lpos.z)
			_guide_arrow.rotation.y = atan2(lpos.x, lpos.z)
			if amat != null:
				amat.albedo_color = Color("#ff8a2e")
				amat.emission = Color("#ff8a2e")
		else:
			_guide_arrow.visible = false

	for i in range(_fx_rings.size() - 1, -1, -1):
		var fx: Dictionary = _fx_rings[i]
		fx["life"] = float(fx["life"]) + delta
		var t := float(fx["life"]) / float(fx["max_life"])
		if t >= 1.0:
			if is_instance_valid(fx["node"]):
				(fx["node"] as Node).queue_free()
			_fx_rings.remove_at(i)
		else:
			var sc := lerpf(0.25, float(fx["max_scale"]), t)
			(fx["node"] as Node3D).scale = Vector3(sc, 1.0, sc)
			(fx["mat"] as StandardMaterial3D).albedo_color.a = (1.0 - t) * 0.76

	for i in range(_popups.size() - 1, -1, -1):
		var pp: Dictionary = _popups[i]
		pp["life"] = float(pp["life"]) + delta
		var t := float(pp["life"]) / float(pp["max_life"])
		if t >= 1.0:
			if is_instance_valid(pp["label"]):
				(pp["label"] as Node).queue_free()
			_popups.remove_at(i)
		else:
			var lbl := pp["label"] as Label3D
			lbl.position.y += float(pp["vel_y"]) * delta
			lbl.modulate.a = 1.0 - t * t

	for i in range(_flash_lights.size() - 1, -1, -1):
		var fl: Dictionary = _flash_lights[i]
		fl["life"] = float(fl["life"]) + delta
		var t := float(fl["life"]) / float(fl["max_life"])
		if t >= 1.0:
			if is_instance_valid(fl["light"]):
				(fl["light"] as Node).queue_free()
			_flash_lights.remove_at(i)
		else:
			(fl["light"] as OmniLight3D).light_energy = float(fl["base_e"]) * (1.0 - t)


func _update_hud(delta: float) -> void:
	# 边缘径向红屏预警
	var target_vig := 0.0
	if _players.has(_local_pid):
		var lp_v: Dictionary = _players[_local_pid]
		if bool(lp_v["alive"]):
			var my_ri := int(lp_v["room_idx"])
			if _phase == Phase.SCRAMBLE:
				if my_ri >= 0 and my_ri < _rooms.size() and int(_rooms[my_ri]["status"]) == 3:
					target_vig = 0.42 + 0.16 * sin(_sim_time * 14.0)
				elif _phase_t <= 2.5 and (my_ri < 0 or my_ri >= _rooms.size() or int(_rooms[my_ri]["status"]) != 2):
					target_vig = 0.36
			elif _phase == Phase.EVACUATE and (my_ri >= 0 or Vector2((lp_v["pos"] as Vector3).x, (lp_v["pos"] as Vector3).z).length() > R_DISC + 0.15):
				target_vig = 0.38 + 0.16 * sin(_sim_time * 16.0)
	_danger_strength = lerpf(_danger_strength, maxf(_danger_strength - delta * 1.4, target_vig), clampf(delta * 10.0, 0.0, 1.0))
	if _danger_vignette_mat != null:
		_danger_vignette_mat.set_shader_parameter("u_strength", clampf(_danger_strength, 0.0, 0.65))

	var alive_n := _alive_pids().size()
	if _top_lbl != null and _top_style != null:
		var sec := maxi(0, ceili(_phase_t))
		var top_txt := ""
		var top_col := Color.WHITE
		if _phase == Phase.INTRO:
			top_txt = "准备开始  %ds" % sec
			top_col = Color("#ffe066")
		elif _phase == Phase.SPIN:
			top_txt = "第 %d 轮 · 存活 %d · %ds" % [_round_idx, alive_n, sec]
			top_col = Color("#2ce8b5")
		elif _phase == Phase.SCRAMBLE:
			top_txt = "关门倒计时  %ds" % sec
			top_col = Color("#ff385c") if _phase_t <= 3.0 else Color("#ffe066")
		elif _phase == Phase.RESOLVE:
			top_txt = "第 %d 轮 · 全员存活" % _round_idx
			top_col = Color("#2ce8b5")
		elif _phase == Phase.EXECUTION:
			top_txt = "核查中" if _exec_cam_mode == 1 else "处决中"
			top_col = Color("#2ce8b5") if "通过" in _exec_banner else Color("#ff2a5f")
		elif _phase == Phase.EVACUATE:
			var on_disc_now := false
			if _players.has(_local_pid):
				var lp_h: Dictionary = _players[_local_pid]
				var lpos_h: Vector3 = lp_h["pos"] as Vector3
				on_disc_now = bool(lp_h["alive"]) and int(lp_h["room_idx"]) < 0 and Vector2(lpos_h.x, lpos_h.z).length() <= R_DISC - 0.15
			if on_disc_now:
				top_txt = "已回到轮盘 · 等待下一波  %ds" % sec
				top_col = Color("#2ce8b5")
			else:
				top_txt = "请回到轮盘开启下一波  %ds" % sec
				top_col = Color("#ff385c") if _phase_t <= 2.0 else Color("#ff9436")
		else:
			top_txt = "唯一幸存者" if alive_n == 1 else "全员出局"
			top_col = Color("#ff2a5f")
		if top_txt != _last_top_lbl_txt:
			_last_top_lbl_txt = top_txt
			_top_lbl.text = top_txt
		if not top_col.is_equal_approx(_last_top_border_col):
			_last_top_border_col = top_col
			_top_style.border_color = top_col
			_top_lbl.add_theme_color_override("font_color", top_col)

	_score_hud_acc += delta
	if _score_sig.is_empty() or _score_hud_acc >= 0.25:
		_score_hud_acc = 0.0
		_update_score_hud()


func _update_score_hud() -> void:
	if _score_panel == null or _score_vbox == null or _players.is_empty():
		return
	var ordered: Array = _players.keys()
	for i in range(1, ordered.size()):
		var kp = ordered[i]
		var ks := int(_scores.get(kp, 0)) + (10000 if bool((_players[kp] as Dictionary)["alive"]) else 0)
		var j := i - 1
		while j >= 0:
			var kj = ordered[j]
			var kjs := int(_scores.get(kj, 0)) + (10000 if bool((_players[kj] as Dictionary)["alive"]) else 0)
			if kjs >= ks:
				break
			ordered[j + 1] = ordered[j]
			j -= 1
		ordered[j + 1] = kp

	var sig := "sp:%d|" % _spectate_pid
	for pid in ordered:
		var p: Dictionary = _players[pid]
		sig += "%d:%d:%d|" % [int(pid), int(_scores.get(pid, 0)), 1 if bool(p["alive"]) else 0]
	if sig == _score_sig and _score_panel.visible:
		return
	_score_sig = sig
	_score_panel.visible = true

	var font := _get_font()
	while _score_rows.size() < ordered.size():
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 6)
		hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var nl := Label.new()
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.custom_minimum_size = Vector2(124.0, 0.0)
		nl.clip_text = true
		nl.add_theme_font_size_override("font_size", 12)
		nl.add_theme_font_override("font", font)
		hbox.add_child(nl)
		var pl := Label.new()
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pl.custom_minimum_size = Vector2(44.0, 0.0)
		pl.add_theme_font_size_override("font_size", 12)
		pl.add_theme_font_override("font", font)
		hbox.add_child(pl)
		_score_vbox.add_child(hbox)
		_score_rows.append({"row": hbox, "name": nl, "pts": pl})

	for idx in range(_score_rows.size()):
		var r: Dictionary = _score_rows[idx]
		var hb := r["row"] as HBoxContainer
		if idx >= ordered.size():
			hb.visible = false
			continue
		hb.visible = true
		var pid: int = int(ordered[idx])
		var p: Dictionary = _players[pid]
		var alive := bool(p["alive"])
		var is_spec := (alive and not _is_local_alive() and pid == _spectate_pid)
		var tag := "[观战] " if is_spec else ("" if alive else "[淘汰] ")
		(r["name"] as Label).text = "%d. %s%s" % [idx + 1, tag, str(p["nick"])]
		(r["pts"] as Label).text = "%d分" % int(_scores.get(pid, 0))
		var col := Color("#8896a4") if not alive else (Color("#5ce1ff") if is_spec else (Color("#ffe066") if bool(p["is_local"]) else Color("#edf4fa")))
		(r["name"] as Label).add_theme_color_override("font_color", col)
		(r["pts"] as Label).add_theme_color_override("font_color", col)
