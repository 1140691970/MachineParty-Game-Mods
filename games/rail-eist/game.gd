extends Node3D

## 《铁轨夺宝 · 悬崖过山车夺盔战》（rail-eist）— 悬崖栈道 + 过山车火炮夺盔关卡（单文件自包含）
##
## 玩法：
##   - 整条赛道架设在高空悬崖之上：中央为主跑道，左右两侧各有一条悬崖铁架过山车，过山车内侧与外侧均是万丈悬崖！
##   - 冲到最前方祭坛拾取官方【三角形障碍头盔】，再坐上左右两侧过山车缓慢驶回起点得分并继续前进。
##   - 乘坐过山车返回时，视角自动切换为面向跑道中央，可通过鼠标移动准心瞄准，使用车内火炮发射【全程仅 1 枚】炮弹击退跑道上的对手！
##   - 若过山车正忙则需等待且期间不刷新新头盔，其余玩家可通过官方推人动作（仅限正前方）抢夺头盔。
##   - 2 座巨型大摆锤：正面撞到仅阻挡前进，侧面撞到会将玩家狠狠撞下悬崖！
##   - 失控工业大齿轮：从远端高空砸落→原地空转磨出机械火花→沿单列高速滚向起点，撞击首名玩家后碎裂消失（无需跳/蹲，纯靠横向换道躲避）。
##   - 步行时完全固定第三人称默认视角（鼠标不旋转视角）；乘过山车时自动开启鼠标准心瞄准。
##
## 8–12 人动态扩容：<=8 人走 StandardMode，>8 人走 ExpandedMode。

signal round_finished(scores: Dictionary)

# ---------------------------------------------------------------------------
# Godot 4.5 骨骼修改器：在 AnimationPlayer 之后执行，确保双手严格朝角色正前方平推
# ---------------------------------------------------------------------------
class _ShoveArmModifier extends SkeletonModifier3D:
	var visual_ref: Node3D = null
	var shove_weight: float = 0.0
	var carry_weight: float = 0.0
	var cannon_hold_weight: float = 0.0
	var hand_mid_world: Vector3 = Vector3.ZERO
	var has_hand_mid: bool = false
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
		if shove_weight <= 0.005 and carry_weight <= 0.005 and cannon_hold_weight <= 0.005:
			return
		var sk: Skeleton3D = get_skeleton()
		if sk == null or visual_ref == null or not is_instance_valid(visual_ref):
			return
		if not sk.is_inside_tree() or not visual_ref.is_inside_tree():
			return
		_cache_bones(sk)
		if shove_weight > 0.005:
			var w: float = clampf(shove_weight, 0.0, 1.0)
			# 角色在 visual 局部空间中严格面向 +Z：双臂平举伸直推向正前方（+Z）
			_aim_seg(sk, _u_l, _f_l, Vector3(0.14, 0.04, 1.0), 0.96 * w)
			_aim_seg(sk, _f_l, _h_l, Vector3(0.04, 0.06, 1.0), 0.98 * w)
			_aim_seg(sk, _u_r, _f_r, Vector3(-0.14, 0.04, 1.0), 0.96 * w)
			_aim_seg(sk, _f_r, _h_r, Vector3(-0.04, 0.06, 1.0), 0.98 * w)
		elif cannon_hold_weight > 0.005:
			var cw: float = clampf(cannon_hold_weight, 0.0, 1.0)
			# 乘过山车时双手向前扶住火炮与炮弹
			_aim_seg(sk, _u_l, _f_l, Vector3(0.06, -0.10, 0.98), 0.92 * cw)
			_aim_seg(sk, _f_l, _h_l, Vector3(-0.12, 0.08, 0.98), 0.95 * cw)
			_aim_seg(sk, _u_r, _f_r, Vector3(-0.06, -0.10, 0.98), 0.92 * cw)
			_aim_seg(sk, _f_r, _h_r, Vector3(0.12, 0.08, 0.98), 0.95 * cw)
		elif carry_weight > 0.005:
			var hw: float = clampf(carry_weight, 0.0, 1.0)
			# 步行携带装备时双臂前伸微弯，双手紧抱胸前的三角路障两侧
			_aim_seg(sk, _u_l, _f_l, Vector3(0.10, -0.22, 0.97), 0.94 * hw)
			_aim_seg(sk, _f_l, _h_l, Vector3(-0.42, 0.14, 0.90), 0.96 * hw)
			_aim_seg(sk, _u_r, _f_r, Vector3(-0.10, -0.22, 0.97), 0.94 * hw)
			_aim_seg(sk, _f_r, _h_r, Vector3(0.42, 0.14, 0.90), 0.96 * hw)
		if _h_l >= 0 and _h_r >= 0:
			var hl_w: Vector3 = sk.global_transform * sk.get_bone_global_pose(_h_l).origin
			var hr_w: Vector3 = sk.global_transform * sk.get_bone_global_pose(_h_r).origin
			hand_mid_world = (hl_w + hr_w) * 0.5
			has_hand_mid = true


# ---------------------------------------------------------------------------
# 全局核心参数（75s 悬崖过山车夺盔战）
# ---------------------------------------------------------------------------
const ROUND_TIME := 120.0
const TRACK_DEPTH := 48.0           # 紧凑 48m 纵深（2 座大摆锤距离）
const START_RETURN_Z := 5.8         # 起点平台边界 Z
const ZONE_A_END := 8.0             # 起跑段 Z: 0~8
const ZONE_B_END := 26.0            # 悬崖大摆锤栈道 Z: 8~26
const ZONE_C_END := 38.0            # 熔岩悬崖断桥 Z: 26~38
const DOOR_Z := 46.0                # 远端悬崖站台框 Z=46
const ITEM_PEDESTAL_Z := 44.6       # 对面放置三角形障碍头盔的祭坛 Z 坐标
const ITEM_PICKUP_RADIUS := 2.3     # 祭坛拾取半径
const PEDESTAL_RESPAWN_TIME := 3.0  # 装备被拿取后 3 秒原位刷新新装备
const DROPPED_ITEM_LIFE := 12.0     # 受击掉落装备在地面存在时长 (秒)
const DROPPED_ITEM_PROTECT := 0.55  # 装备落地后的短暂拾取保护 (秒)
const DROPPED_ITEM_PICKUP_R := 1.45 # 地面掉落装备拾取半径
const BOOST_SWITCH_INTERVAL := 4.5  # 中段加速钢板左右轮换周期 (秒)
const BOOST_DURATION := 1.35        # 踩中加速钢板后的移速爆发时长 (秒)
const BOOST_SPEED_MULT := 1.55      # 加速钢板移速倍率
const CONVEYOR_DRIFT_SPEED := 4.10  # 尽头三横传送带向左右边缘高速推移速度 (m/s)
const COYOTE_TIME := 0.20           # 走出边缘后仍可按 Space 起跳救回的土狼时间 (秒)
const SPRING_PUNCH_CYCLE := 3.60    # 终点拳击弹簧完整伸缩周期 (秒)
const SPRING_PUNCH_FORCE := 13.5    # 拳击弹簧击飞力度

const COASTER_START_Z := 2.6        # 过山车起点下客位置
const COASTER_BOARD_Z := 43.2       # 过山车远端上车位置
const COASTER_BOARD_RADIUS := 2.35  # 坐上过山车判定半径
const COASTER_RIDE_SPEED := 7.2     # 载人驶回起点的速度 (m/s)
const COASTER_RETURN_SPEED := 18.5  # 空车高速返回远端接人的速度 (m/s)

const CANNON_SPEED := 16.0          # 过山车炮弹初速 (m/s)
const CANNON_GRAVITY := -6.5        # 轻微抛物线重力
const CANNON_HIT_RADIUS := 1.25     # 炮弹命中判定半径
const CANNON_KNOCKBACK := 12.0      # 炮弹命中后退击退力度
const CANNON_COOLDOWN := 1.0        # 炮弹发射冷却时间（发射后隔 1 秒可继续发射）
const OBS_WARN_LEAD := 1.25         # 激光发射前提前预警时长 (秒)

const BASE_RUN_SPEED := 5.5
const CARRY_RUN_SPEED := 6.65
const CROUCH_RUN_SPEED := 3.6
const CARRY_CROUCH_SPEED := 4.35
const PLAYER_STAND_HEIGHT := 1.75
const PLAYER_CROUCH_HEIGHT := 0.80
const JUMP_VELOCITY := 7.6
const GRAVITY := -28.0
const SLIDE_OIL := 7.2
const INVULN_DURATION := 1.5
const LASER_DEATH_TIME := 1.05
const STEAL_GRACE_TIME := 0.70

const SHOVE_COOLDOWN := 0.70
const SHOVE_RANGE := 1.25
const SHOVE_LAT_MAX := 0.55
const SHOVE_MIN_DOT := 0.82
const SHOVE_MAX_DY := 1.15
const SHOVE_FORCE := 7.25
const SHOVE_STUN_DURATION := 0.55

const OBS_SPAWN_Z := 40.2
const OBS_DESPAWN_Z := 6.2
const GEAR_RADIUS := 0.84
const GEAR_THICKNESS := 0.32
const GEAR_DROP_START_Y := 8.5
const GEAR_DROP_DUR := 0.42
const GEAR_REV_DUR := 0.75
const GEAR_INTERVAL_MIN_START := 3.20
const GEAR_INTERVAL_MAX_START := 5.20
const GEAR_INTERVAL_MIN_END := 2.60
const GEAR_INTERVAL_MAX_END := 4.40
const GEAR_SPEED_START := 11.0
const GEAR_SPEED_END := 13.5
const MAX_GEAR_SPARKS := 200

const PENDULUM_PIVOT_Y := 6.65
const PENDULUM_ARM_LEN := 5.45

const TP_CAM_DIST := 6.2
const TP_CAM_HEIGHT := 3.35
const TP_CAM_PITCH := -0.42

const MODE_STANDARD := 0
const MODE_EXPANDED := 1

const MP_TEX_FLOOR := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba floor5.png"
const MP_TEX_WALL := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba walls1.png"
const MP_TEX_BRICK := "res://minigames/burn_recycle/models/burn recycle visuals6/burn recycle visuals6_burn and recycle brick wall bake.png"
const MP_TEX_HEAVY_RUST := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust2.png"
const MP_TEX_DARK_METAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_shotgun device metal darkened3.png"
const MP_TEX_METAL_PLATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_metal plate1.png"
const MP_TEX_PIPES := "res://minigames/forklift_certified/models/forklift certified visuals1/forklift certified visuals1_fc pipes2.png"
const MP_TRAFFIC_CONE_GLB := "res://models/character cosmetics/cosmetic_traffic cone/cosmetic_traffic cone.glb"
const MP_TEX_CIRCULAR_SAW := "res://minigames/dvd_roomba/models/dvd roomba visuals1_circular saw2.png"
const MP_TEX_CIRCULAR_SAW_BLOODY := "res://minigames/dvd_roomba/models/dvd roomba visuals1_circular saw bloody.png"
const MP_SFX_GEAR := "res://audio/sfx/manufacture_gun_pickup_gear.ogg"

const GADGET_NAMES := {
	"chicken": "延迟尖叫鸡",
	"oil": "重油喷壶",
	"plunger": "马桶搋子钩",
	"spring": "隐形弹射垫",
}
const GADGET_KEYS := ["chicken", "oil", "plunger", "spring"]

# ---------------------------------------------------------------------------
# 运行时状态
# ---------------------------------------------------------------------------
var _actors: Dictionary = {}
var _meta: Dictionary = {}
var _scores: Dictionary = {}
var _mode: int = MODE_STANDARD
var _layout: Dictionary = {}
var _scene: Dictionary = {}
var _fx_root: Node3D = null

var _elapsed: float = 0.0
var _time_left: float = ROUND_TIME
var _active: bool = false
var _ended: bool = false
var _countdown: float = 0.0
var _lmb_shove_queued: bool = false
var _lmb_fire_queued: bool = false
var _delivery_seq: int = 0

var _obstacles: Array = []
var _obs_spawn_timer: float = 2.6
var _obs_seq: int = 0
var _last_gear_lane: int = -1
var _gear_spark_mmi: MultiMeshInstance3D = null
var _gear_spark_mm: MultiMesh = null
var _gear_sparks: Array = []
var _gear_mesh_cache: Dictionary = {}
var _fading_warns: Array = []
var _soft_puffs: Array = []
var _blast_waves: Array = []
var _flash_lights: Array = []
var _scorch_marks: Array = []
var _sfx_gear: AudioStreamPlayer = null
var _airdrop_timer: float = 8.0

var _pendulums: Array = []
var _side_coasters: Array = []      # 0 = 左侧悬崖过山车，1 = 右侧悬崖过山车
var _cannonballs: Array = []
var _cannon_seq: int = 0
var _blood_stains: Array = []
var _pedestal_core: Node3D = null
var _pedestal_lbl: Label3D = null
var _pedestal_lift: Node3D = null
var _pedestal_claws: Array = []
var _pedestal_strobe_mats: Array = []
var _pedestal_light: OmniLight3D = null
var _pedestal_available: bool = true
var _pedestal_cd: float = 0.0
var _bridge_blocks: Array = []
var _start_line_mat: StandardMaterial3D = null

var _gadgets: Array = []
var _airdrops: Array = []
var _tracers: Array = []
var _dropped_items: Array = []
var _drop_seq: int = 0
var _boost_pads: Array = []
var _boxing_springs: Array = []

var _is_server_sim: bool = true
var _local_pid: int = 1
var _remote_inputs: Dictionary = {}
var _pending_jump: bool = false
var _pending_shove: bool = false
var _pending_gadget: bool = false
var _prev_action_bits: int = 0
var _input_send_accum: float = 0.0
var _sync_send_accum: float = 0.0
var _mat_cache: Dictionary = {}

# 相机（步行固定默认视角；乘过山车时自动转向跑道中央并开启鼠标准心瞄准）
var _cam: Camera3D = null
var _turret_yaw_off: float = 0.0
var _turret_pitch: float = -0.14
var _shake_trauma: float = 0.0
var _lava_mat: ShaderMaterial = null
var _sfx_shove: AudioStreamPlayer = null
var _mp_shove_anim_cache: Animation = null
var _mp_shove_anim_checked: bool = false

# HUD
var _timer_label: Label = null
var _hud_label: Label = null
var _coaster_hud_label: Label = null
var _ammo_label: Label = null
var _crosshair_root: Control = null
var _banner_label: Label = null
var _banner_timer: float = 0.0
var _alert_panel: PanelContainer = null
var _gadget_label: Label = null
var _danger_vignette: ColorRect = null
var _danger_vignette_mat: ShaderMaterial = null
var _danger_strength: float = 0.0
var _danger_tint: Color = Color(0.95, 0.08, 0.04, 1.0)
var _timer_panel: PanelContainer = null
var _timer_style: StyleBoxFlat = null
var _banner_accent: ColorRect = null
var _banner_max_dur: float = 2.0
var _ch_ticks: Array = []
var _ch_dot: ColorRect = null
var _ch_reload_bg: ColorRect = null
var _ch_reload_fill: ColorRect = null
var _score_list_panel: PanelContainer = null
var _score_list_vbox: VBoxContainer = null
var _score_list_rows: Array = []
var _score_list_sig: String = ""


# ---------------------------------------------------------------------------
# 模式布局（紧凑人体比例：总宽 9.6m / 14.4m）
# ---------------------------------------------------------------------------
func _mode_for(count: int) -> int:
	return MODE_EXPANDED if count > 8 else MODE_STANDARD


func _layout_for(mode: int) -> Dictionary:
	if mode == MODE_EXPANDED:
		return {
			"mode_name": "12人高压扩容",
			"lane_half_width": 7.2,     # 总宽 14.4m（原 24m，人显得大很多）
			"cover_total": 16,
			"barrel_total": 8,
			"airdrop_count": 4,
			"main_bridges": 3,
			"main_bridge_width": 2.8,   # 更窄更有压迫感
			"shortcut_beams": 2,
			"shortcut_width": 0.95,
			"door_width": 5.6,
			"drone_count": 3,           # 3 架交叉扫射
			"spot_radius": 2.35,
		}
	return {
		"mode_name": "8人高压标准",
		"lane_half_width": 4.8,         # 总宽 9.6m（原 16m）
		"cover_total": 11,
		"barrel_total": 6,
		"airdrop_count": 3,
		"main_bridges": 2,
		"main_bridge_width": 2.7,
		"shortcut_beams": 1,
		"shortcut_width": 0.95,
		"door_width": 3.6,
		"drone_count": 2,               # 标准局也配置 2 架交叉巡逻
		"spot_radius": 2.2,
	}


func _runway_half_w() -> float:
	# 中央悬崖跑道宽度（两侧直接临崖，与左右铁架过山车之间隔着深邃悬崖沟壑）
	return 4.6 if _mode == MODE_EXPANDED else 3.3


func _coaster_x_abs() -> float:
	# 铁架过山车位于悬崖外侧高架轨上（靠内是跑道悬崖，靠外也是无底悬崖）
	return _runway_half_w() + 2.55


func _spawn_points(count: int) -> Array:
	var runway_half: float = _runway_half_w() - 0.65
	var points: Array = []
	if count > 6 or _mode == MODE_EXPANDED:
		var rows := [{"z": 4.0, "off": 0.0}, {"z": 2.1, "off": 0.35}]
		var idx := 0
		var per_row: int = maxi(1, int(ceil(float(count) / 2.0)))
		for r in rows:
			var n: int = mini(per_row, count - idx)
			for c in range(n):
				var x: float = r["off"] if n <= 1 else clampf(r["off"] + lerpf(-runway_half, runway_half, float(c) / float(n - 1)), -runway_half, runway_half)
				points.append({"x": x, "z": r["z"]})
				idx += 1
	else:
		for i in range(count):
			var x: float = 0.0 if count <= 1 else lerpf(-runway_half, runway_half, float(i) / float(count - 1))
			points.append({"x": x, "z": 3.0})
	return points


func _bridge_xs() -> Dictionary:
	var rw_half: float = _runway_half_w()
	var col_off: float = rw_half * 0.66
	return {
		"main": [-col_off, 0.0, col_off],
		"short": [],
	}


func _nearest_bridge_x(x: float) -> float:
	var xs := _bridge_xs()
	var best_x: float = 0.0
	var best_d: float = 999.0
	for bx in xs["main"]:
		var d := absf(x - float(bx))
		if d < best_d:
			best_d = d
			best_x = float(bx)
	return best_x


# ---------------------------------------------------------------------------
# 生命周期与鼠标输入（第一人称自由环视）
# ---------------------------------------------------------------------------
func _ready() -> void:
	_layout = _layout_for(MODE_STANDARD)
	_build_env()
	_build_hud()
	_build_level()


func _exit_tree() -> void:
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE



func _is_local_riding() -> bool:
	return _meta.has(_local_pid) and int(_meta[_local_pid].get("riding_coaster", -1)) >= 0


func _input(event: InputEvent) -> void:
	if not _active or _ended:
		return
	if is_inside_tree() and get_tree().paused:
		return
	var riding: bool = _is_local_riding()
	if riding:
		# 乘坐过山车时：鼠标移动准心瞄准跑道中央，左键直接发射唯一一枚黑色炮弹
		if event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			_turret_yaw_off = clampf(_turret_yaw_off - mm.relative.x * 0.0026, deg_to_rad(-68.0), deg_to_rad(68.0))
			_turret_pitch = clampf(_turret_pitch - mm.relative.y * 0.0022, deg_to_rad(-32.0), deg_to_rad(16.0))
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				_lmb_fire_queued = true
	else:
		# 步行时：完全固定默认视角，鼠标不能切换/旋转视角，左键直接推人
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_lmb_shove_queued = true


# ---------------------------------------------------------------------------
# 程序化 PBR 纹理与 GLSL 逼真熔岩着色器
# ---------------------------------------------------------------------------
func _make_noise_tex(seed_val: int, freq: float, as_normal: bool = false, bump: float = 4.0) -> NoiseTexture2D:
	var key: String = "noise_%d_%d_%s_%d" % [seed_val, int(round(freq * 100.0)), "n" if as_normal else "r", int(round(bump * 10.0))]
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


func _pbr_mat(color: Color, rough: float, metal: float, noise_seed: int = 0, freq: float = 0.08, bump: float = 3.0, glow: Color = Color.BLACK, energy: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.roughness = rough
	m.metallic = metal
	if noise_seed != 0:
		m.normal_enabled = true
		m.normal_texture = _make_noise_tex(noise_seed, freq, true, bump)
		m.roughness_texture = _make_noise_tex(noise_seed + 77, freq * 0.8, false)
	if alpha < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = glow
		m.emission_energy_multiplier = energy
	return m


func _load_local_concrete_wall_mat(tint: Color = Color(0.72, 0.72, 0.74), rough: float = 0.88, uv_s: float = 0.16) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = rough
	mat.metallic = 0.04
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(uv_s, uv_s, uv_s)
	var tex_path: String = ""
	var dbg_gd: String = OS.get_environment("MPGM_DEBUG_GAME_GD")
	if not dbg_gd.is_empty():
		var cand1: String = dbg_gd.get_base_dir().path_join("concrete_wall.png")
		if FileAccess.file_exists(cand1):
			tex_path = cand1
	if tex_path.is_empty():
		var ml = get_node_or_null("/root/ModLoader")
		if ml != null and ml.has_method("dir_of"):
			var cand2: String = str(ml.call("dir_of", "rail-eist")).path_join("concrete_wall.png")
			if FileAccess.file_exists(cand2):
				tex_path = cand2
	if tex_path.is_empty():
		var self_sc: Script = get_script()
		if self_sc != null and not self_sc.resource_path.is_empty():
			var cand3: String = ProjectSettings.globalize_path(self_sc.resource_path.get_base_dir()).path_join("concrete_wall.png")
			if FileAccess.file_exists(cand3):
				tex_path = cand3
	if not tex_path.is_empty():
		if not _mat_cache.has("concrete_wall_img_tex"):
			var img := Image.load_from_file(tex_path)
			if img != null and not img.is_empty():
				img.generate_mipmaps()
				_mat_cache["concrete_wall_img_tex"] = ImageTexture.create_from_image(img)
		if _mat_cache.has("concrete_wall_img_tex"):
			mat.albedo_texture = _mat_cache["concrete_wall_img_tex"] as Texture2D
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	else:
		var fb = _mp_opt(MP_TEX_FLOOR)
		if fb is Texture2D:
			mat.albedo_texture = fb as Texture2D
	mat.normal_enabled = true
	mat.normal_texture = _make_noise_tex(419, 0.14, true, 2.2)
	mat.normal_scale = 0.45
	return mat


func _mp_tex_mat(tex_path: String, fallback_col: Color, rough: float, metal: float, uv_scale: Vector3 = Vector3(0.35, 0.35, 0.35), glow: Color = Color.BLACK, energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var tex = _mp_opt(tex_path)
	if tex is Texture2D:
		m.albedo_texture = tex as Texture2D
		m.albedo_color = Color.WHITE
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = uv_scale
	else:
		m.albedo_color = fallback_col
	m.roughness = rough
	m.metallic = metal
	if energy > 0.0:
		m.emission_enabled = true
		m.emission = glow
		m.emission_energy_multiplier = energy
	return m


func _create_lava_shader_mat() -> ShaderMaterial:
	if not _mat_cache.has("sh_lava_fast"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, cull_back;

uniform float u_time = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
	           mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	float wave = sin(VERTEX.x * 0.6 + u_time * 1.6) * cos(VERTEX.z * 0.5 - u_time * 1.2);
	VERTEX.y += wave * 0.14;
}

void fragment() {
	vec2 uv = UV * vec2(7.5, 11.5);
	uv.y -= u_time * 0.16;
	float n1 = vnoise(uv + vec2(sin(uv.y * 0.6 + u_time * 0.4) * 0.35, 0.0));
	float n2 = vnoise(uv * 2.3 + vec2(3.1, -u_time * 0.22));
	float ridge = 1.0 - abs(n1 * 2.0 - 1.0);
	float ridge2 = 1.0 - abs(n2 * 2.0 - 1.0);
	float heat = pow(ridge, 3.2) * 0.85 + pow(ridge2, 3.6) * 0.45;
	heat = clamp(heat + 0.05 * sin(u_time * 2.0 + uv.x * 1.4), 0.0, 1.05);

	vec3 crust_col = vec3(0.14, 0.10, 0.09);
	vec3 red_magma = vec3(0.86, 0.24, 0.04);
	vec3 ember_core = vec3(1.0, 0.62, 0.16);

	vec3 col = mix(crust_col, red_magma, smoothstep(0.18, 0.60, heat));
	col = mix(col, ember_core, smoothstep(0.62, 1.0, heat));
	ALBEDO = col * (1.0 + heat * 0.55);
}
"""
		_mat_cache["sh_lava_fast"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_lava_fast"] as Shader
	return sm


func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	if maxf(size.x, maxf(size.y, size.z)) < 0.48 or minf(size.x, minf(size.y, size.z)) < 0.08:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not node_name.is_empty():
		mi.name = node_name
	parent.add_child(mi)
	return mi


func _cyl(parent: Node, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, node_name: String = "", segs: int = 20) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = mini(segs, 14)
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	if maxf(maxf(r_top, r_bot) * 2.0, h) < 0.50:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not node_name.is_empty():
		mi.name = node_name
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# 开放式高空悬崖峡谷环境与相机
# ---------------------------------------------------------------------------
func _build_env() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	# 明亮通透的高空晴日峡谷天光 + 极轻远景薄雾（彻底消除暗沉压抑与死黑阴影）
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.56, 0.80)
	sky_mat.sky_horizon_color = Color(0.82, 0.86, 0.92)
	sky_mat.ground_bottom_color = Color(0.28, 0.26, 0.25)
	sky_mat.ground_horizon_color = Color(0.64, 0.61, 0.58)
	sky_mat.sun_angle_max = 14.0
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.ambient_light_color = Color(0.88, 0.90, 0.95)
	env.ambient_light_energy = 1.18

	env.fog_enabled = true
	env.fog_light_color = Color(0.78, 0.82, 0.88)
	env.fog_light_energy = 1.0
	env.fog_density = 0.0018

	env.ssao_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.12
	env.glow_enabled = false
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.05
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.02
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, -32.0, 0.0)
	sun.light_color = Color(1.0, 0.96, 0.90)
	sun.light_energy = 1.75
	sun.shadow_enabled = true
	sun.shadow_blur = 1.15
	sun.directional_shadow_max_distance = 64.0
	add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-34.0, 145.0, 0.0)
	rim.light_color = Color(0.78, 0.86, 1.0)
	rim.light_energy = 0.85
	add_child(rim)

	_cam = Camera3D.new()
	_cam.name = "ThirdPersonCamera"
	_cam.fov = 62.0
	_cam.near = 0.12
	_cam.far = 115.0
	_cam.current = true
	add_child(_cam)
	_cam.position = Vector3(0.0, 2.8, -2.5)

	var shove_stream = _mp_opt("res://audio/unique/disco dodge/dd shove.ogg")
	if shove_stream is AudioStream:
		_sfx_shove = AudioStreamPlayer.new()
		_sfx_shove.stream = shove_stream as AudioStream
		_sfx_shove.volume_db = -4.0
		add_child(_sfx_shove)


# ---------------------------------------------------------------------------
# 官方三角形障碍头盔（Traffic Cone Helmet）实例化辅助
# ---------------------------------------------------------------------------
func _create_cone_visual(scale_mult: float = 1.0) -> Node3D:
	var holder := Node3D.new()
	holder.name = "TrafficConeHelmet"
	var packed = _mp_opt(MP_TRAFFIC_CONE_GLB)
	if packed is PackedScene:
		var inst = (packed as PackedScene).instantiate()
		if inst is Node3D:
			var cone_node: Node3D = inst as Node3D
			cone_node.scale = Vector3.ONE * (0.48 * scale_mult)
			cone_node.position = Vector3(0.0, -0.05 * scale_mult, 0.0)
			holder.add_child(cone_node)
			return holder
		elif inst != null:
			inst.free()

	var orange_mat := _pbr_mat(Color(1.0, 0.42, 0.06), 0.35, 0.08, 0, 0.1, 1.0, Color(1.0, 0.36, 0.04), 0.75)
	var white_mat := _pbr_mat(Color(0.96, 0.96, 0.98), 0.25, 0.10, 0, 0.1, 1.0, Color(0.95, 0.95, 1.0), 0.90)
	_box(holder, Vector3(0.60 * scale_mult, 0.08 * scale_mult, 0.60 * scale_mult), Vector3(0.0, 0.04 * scale_mult, 0.0), orange_mat)
	_cyl(holder, 0.05 * scale_mult, 0.26 * scale_mult, 0.64 * scale_mult, Vector3(0.0, 0.38 * scale_mult, 0.0), orange_mat, "", 16)
	_cyl(holder, 0.14 * scale_mult, 0.19 * scale_mult, 0.16 * scale_mult, Vector3(0.0, 0.42 * scale_mult, 0.0), white_mat, "", 16)
	return holder


# ---------------------------------------------------------------------------
# 第三人称 HUD + 过山车炮台瞄准准心（仅乘车时显示）
# ---------------------------------------------------------------------------
func _create_vignette_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 u_tint : source_color = vec4(0.92, 0.08, 0.05, 1.0);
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


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var root_ctrl := Control.new()
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var term_font = _mp_opt(MP_FONT)
	if term_font is Font:
		var hud_theme := Theme.new()
		hud_theme.default_font = term_font as Font
		root_ctrl.theme = hud_theme
	layer.add_child(root_ctrl)

	# 边缘径向暗角受击遮罩（仅屏幕四周压暗泛红，不遮挡中央视野）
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

	# 过山车火炮四向分段工业准心 + 装填进度条（仅乘车时显示）
	_crosshair_root = Control.new()
	_crosshair_root.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_root.visible = false
	root_ctrl.add_child(_crosshair_root)

	_ch_ticks.clear()
	var tick_col := Color(1.0, 0.88, 0.36, 0.94)
	# 0: 上, 1: 下, 2: 左, 3: 右
	var tick_rects: Array = [
		Rect2(-1.25, -16.0, 2.5, 10.0),
		Rect2(-1.25, 6.0, 2.5, 10.0),
		Rect2(-16.0, -1.25, 10.0, 2.5),
		Rect2(6.0, -1.25, 10.0, 2.5),
	]
	for tr in tick_rects:
		var r := tr as Rect2
		var tk := ColorRect.new()
		tk.offset_left = r.position.x
		tk.offset_top = r.position.y
		tk.offset_right = r.position.x + r.size.x
		tk.offset_bottom = r.position.y + r.size.y
		tk.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tk.color = tick_col
		_crosshair_root.add_child(tk)
		_ch_ticks.append(tk)

	_ch_dot = ColorRect.new()
	_ch_dot.offset_left = -1.5
	_ch_dot.offset_top = -1.5
	_ch_dot.offset_right = 1.5
	_ch_dot.offset_bottom = 1.5
	_ch_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ch_dot.color = Color(1.0, 0.96, 0.82, 0.96)
	_crosshair_root.add_child(_ch_dot)

	_ch_reload_bg = ColorRect.new()
	_ch_reload_bg.offset_left = -36.0
	_ch_reload_bg.offset_right = 36.0
	_ch_reload_bg.offset_top = 24.0
	_ch_reload_bg.offset_bottom = 29.0
	_ch_reload_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ch_reload_bg.color = Color(0.06, 0.07, 0.09, 0.78)
	_crosshair_root.add_child(_ch_reload_bg)

	_ch_reload_fill = ColorRect.new()
	_ch_reload_fill.offset_left = -35.0
	_ch_reload_fill.offset_right = 35.0
	_ch_reload_fill.offset_top = 25.0
	_ch_reload_fill.offset_bottom = 28.0
	_ch_reload_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ch_reload_fill.color = Color(0.98, 0.82, 0.28, 0.95)
	_crosshair_root.add_child(_ch_reload_fill)

	_ammo_label = Label.new()
	_ammo_label.offset_left = -120
	_ammo_label.offset_right = 120
	_ammo_label.offset_top = 33
	_ammo_label.offset_bottom = 58
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ammo_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ammo_label.add_theme_font_size_override("font_size", 15)
	_ammo_label.add_theme_color_override("font_color", Color("#ffe48a"))
	_ammo_label.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.08, 0.95))
	_ammo_label.add_theme_constant_override("outline_size", 4)
	_ammo_label.text = "火炮就绪 [左键发射]"
	_crosshair_root.add_child(_ammo_label)

	# 顶部中央工业暗钢磨砂倒计时面板
	_timer_panel = PanelContainer.new()
	_timer_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_timer_panel.offset_left = -94
	_timer_panel.offset_right = 94
	_timer_panel.offset_top = 12
	_timer_panel.offset_bottom = 64
	_timer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_timer_style = StyleBoxFlat.new()
	_timer_style.bg_color = Color(0.08, 0.09, 0.11, 0.80)
	_timer_style.border_color = Color(0.34, 0.38, 0.44, 0.88)
	_timer_style.border_width_left = 2
	_timer_style.border_width_right = 2
	_timer_style.border_width_top = 2
	_timer_style.border_width_bottom = 3
	_timer_style.corner_radius_top_left = 6
	_timer_style.corner_radius_top_right = 6
	_timer_style.corner_radius_bottom_left = 6
	_timer_style.corner_radius_bottom_right = 6
	_timer_style.content_margin_left = 18
	_timer_style.content_margin_right = 18
	_timer_style.content_margin_top = 4
	_timer_style.content_margin_bottom = 4
	_timer_style.shadow_size = 8
	_timer_style.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	_timer_panel.add_theme_stylebox_override("panel", _timer_style)
	root_ctrl.add_child(_timer_panel)

	_timer_label = Label.new()
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 32)
	_timer_label.add_theme_color_override("font_color", Color("#f2f5f8"))
	_timer_label.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.07, 0.95))
	_timer_label.add_theme_constant_override("outline_size", 5)
	_timer_label.text = "02:00"
	_timer_panel.add_child(_timer_label)

	# 顶部事件文字横幅已按需求统一关闭，不再创建显示
	_alert_panel = null
	_banner_accent = null
	_banner_label = null

	# 左上角小字排列玩家分数榜（轻量化半透明暗钢面板，仅分数变化时刷新）
	_score_list_panel = PanelContainer.new()
	_score_list_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_score_list_panel.offset_left = 14
	_score_list_panel.offset_top = 14
	_score_list_panel.offset_right = 14
	_score_list_panel.offset_bottom = 14
	_score_list_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_list_panel.visible = false

	var score_style := StyleBoxFlat.new()
	score_style.bg_color = Color(0.08, 0.09, 0.11, 0.72)
	score_style.border_color = Color(0.32, 0.36, 0.42, 0.78)
	score_style.border_width_left = 1
	score_style.border_width_right = 1
	score_style.border_width_top = 1
	score_style.border_width_bottom = 2
	score_style.corner_radius_top_left = 5
	score_style.corner_radius_top_right = 5
	score_style.corner_radius_bottom_left = 5
	score_style.corner_radius_bottom_right = 5
	score_style.content_margin_left = 10
	score_style.content_margin_right = 10
	score_style.content_margin_top = 6
	score_style.content_margin_bottom = 6
	score_style.shadow_size = 5
	score_style.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	_score_list_panel.add_theme_stylebox_override("panel", score_style)
	root_ctrl.add_child(_score_list_panel)

	_score_list_vbox = VBoxContainer.new()
	_score_list_vbox.add_theme_constant_override("separation", 2)
	_score_list_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_list_panel.add_child(_score_list_vbox)

	var score_title := Label.new()
	score_title.text = "玩家分数"
	score_title.add_theme_font_size_override("font_size", 12)
	score_title.add_theme_color_override("font_color", Color("#a9b8cc"))
	score_title.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.07, 0.92))
	score_title.add_theme_constant_override("outline_size", 3)
	score_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_list_vbox.add_child(score_title)

	_hud_label = null
	_coaster_hud_label = null
	_gadget_label = null


func _show_banner(_msg: String, _tint: Color = Color("#ffe2b8"), _duration: float = 2.0) -> void:
	# 统一隐藏顶部文字提示横幅
	_banner_timer = 0.0
	if _alert_panel != null:
		_alert_panel.visible = false


# ---------------------------------------------------------------------------
# 高空悬崖关卡构建（中央悬崖栈道 + 内外双悬崖铁架过山车 + 2 座悬崖龙门大摆锤）
# ---------------------------------------------------------------------------
func _clear_dynamic_fx() -> void:
	_gadgets.clear()
	_airdrops.clear()
	_tracers.clear()
	_obstacles.clear()
	_gear_sparks.clear()
	_gear_spark_mmi = null
	_gear_spark_mm = null
	_fading_warns.clear()
	_soft_puffs.clear()
	_blast_waves.clear()
	_flash_lights.clear()
	_scorch_marks.clear()
	_cannonballs.clear()
	_blood_stains.clear()
	if is_instance_valid(_fx_root):
		_fx_root.queue_free()
	_fx_root = Node3D.new()
	_fx_root.name = "DynamicFX"
	add_child(_fx_root)


func _build_level() -> void:
	for key in _scene.keys():
		var v = _scene[key]
		if v is Array:
			for n in v:
				if n is Dictionary:
					if is_instance_valid(n.get("node", null)):
						(n["node"] as Node).queue_free()
				elif is_instance_valid(n):
					(n as Node).queue_free()
		elif is_instance_valid(v):
			(v as Node).queue_free()
	_scene.clear()
	_pendulums.clear()
	_boost_pads.clear()
	_boxing_springs.clear()
	_dropped_items.clear()
	_side_coasters.clear()
	_pedestal_core = null
	_pedestal_lbl = null
	_pedestal_lift = null
	_pedestal_claws.clear()
	_pedestal_strobe_mats.clear()
	_pedestal_light = null
	_bridge_blocks.clear()
	_start_line_mat = null
	_clear_dynamic_fx()

	var rw_half: float = _runway_half_w()
	var cx_abs: float = _coaster_x_abs()
	var deck_half: float = cx_abs + 0.95

	var ground_mat := _mp_tex_mat(MP_TEX_FLOOR, Color(0.64, 0.62, 0.59), 0.84, 0.08, Vector3(0.28, 0.28, 0.28))
	var concrete_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.70, 0.68, 0.65), 0.72, 0.22, Vector3(0.32, 0.32, 0.32))
	var cliff_rock_mat := _pbr_mat(Color(0.44, 0.40, 0.38), 0.90, 0.04, 404, 0.09, 4.0)
	var cliff_dark_mat := _pbr_mat(Color(0.32, 0.29, 0.28), 0.92, 0.04, 515, 0.07, 3.5)
	var girder_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.56, 0.44, 0.36), 0.56, 0.55, Vector3(0.35, 0.35, 0.35))
	var hazard_mat := _pbr_mat(Color(0.88, 0.60, 0.12), 0.52, 0.20)
	var gold_strip_mat := _pbr_mat(Color(1.0, 0.55, 0.14), 0.38, 0.30, 0, 0.1, 1.0, Color(0.95, 0.46, 0.10), 1.1)

	# 1. 起点悬崖大平台（Z: 0~6.2）+ 中段临崖栈道（Z: 6.2~26.0，两侧无护栏直落悬崖）+ 远端夺盔大平台（Z: 38.0~48.0）
	_scene["start_deck"] = _box(self, Vector3(deck_half * 2.0, 0.8, 6.2), Vector3(0.0, -0.40, 3.1), ground_mat, "StartCliffDeck")
	_scene["mid_runway"] = _box(self, Vector3(rw_half * 2.0, 0.7, ZONE_B_END - 6.2), Vector3(0.0, -0.35, (6.2 + ZONE_B_END) * 0.5), ground_mat, "MidCliffRunway")
	_scene["far_deck"] = _box(self, Vector3(deck_half * 2.0, 0.8, TRACK_DEPTH - ZONE_C_END), Vector3(0.0, -0.40, (ZONE_C_END + TRACK_DEPTH) * 0.5), concrete_mat, "FarCliffDeck")

	# 临崖边缘黄黑警示边线（清晰标出悬崖边）
	var level_decor: Array = []
	for side in [-1.0, 1.0]:
		var fside: float = float(side)
		level_decor.append(_box(self, Vector3(0.20, 0.04, ZONE_B_END - 6.2), Vector3(fside * (rw_half - 0.10), 0.02, (6.2 + ZONE_B_END) * 0.5), hazard_mat))
	level_decor.append(_box(self, Vector3(rw_half * 2.0, 0.03, 0.42), Vector3(0.0, 0.015, ZONE_B_END - 0.22), hazard_mat))
	level_decor.append(_box(self, Vector3(deck_half * 2.0, 0.03, 0.42), Vector3(0.0, 0.015, ZONE_C_END + 0.22), hazard_mat))
	level_decor.append(_box(self, Vector3(rw_half * 2.0, 0.02, 0.30), Vector3(0.0, 0.012, ITEM_PEDESTAL_Z - 3.6), gold_strip_mat))
	_scene["level_decor"] = level_decor

	# 2. 重工业写实混凝土峡谷护墙（加载高清无缝 concrete_wall.png PBR 贴图 + 扶壁柱 + 钢横梁，已移除路灯）
	var cliff_nodes: Array = []
	var wall_main_mat := _load_local_concrete_wall_mat(Color(0.88, 0.89, 0.91), 0.84, 0.16)
	var wall_dark_mat := _load_local_concrete_wall_mat(Color(0.72, 0.74, 0.77), 0.88, 0.14)
	var wall_trim_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.44, 0.47, 0.51), 0.48, 0.62, Vector3(0.4, 0.4, 0.4))

	# 起点与远端混凝土基座 + 中段跑道混凝土桥墩
	cliff_nodes.append(_box(self, Vector3(deck_half * 1.98, 18.0, 6.8), Vector3(0.0, -9.8, 3.0), wall_dark_mat))
	cliff_nodes.append(_box(self, Vector3(deck_half * 1.98, 18.0, 10.4), Vector3(0.0, -9.8, 43.2), wall_dark_mat))
	for sp_z in [10.0, 16.5, 23.0]:
		cliff_nodes.append(_box(self, Vector3(rw_half * 1.38, 16.0, 2.2), Vector3(0.0, -8.8, float(sp_z)), wall_main_mat))
		cliff_nodes.append(_box(self, Vector3(rw_half * 1.76, 1.4, 2.8), Vector3(0.0, -1.35, float(sp_z)), wall_trim_mat))

	# 左右两侧：承托过山车轨道的混凝土挡墙 + 外侧高耸重工业混凝土峡谷墙体（带建筑扶壁柱与伸缩钢梁）
	for side_idx in range(2):
		var fside: float = -1.0 if side_idx == 0 else 1.0
		# 轨道下方垂直混凝土悬崖挡土墙（顶面紧贴轨道底部，直落深渊）
		cliff_nodes.append(_box(self, Vector3(5.6, 17.5, 62.0), Vector3(fside * (cx_abs + 1.98), -8.82, 24.0), wall_main_mat, "TrackConcreteLedge_%d" % side_idx))
		cliff_nodes.append(_box(self, Vector3(0.26, 0.32, 62.0), Vector3(fside * (cx_abs - 0.78), -0.18, 24.0), wall_trim_mat))

		# 轨道外侧紧贴站台边缘的厚重混凝土峡谷大墙（内表面齐平 cx_abs + 0.98，无缝封边、绝不穿模露空）
		var outer_x: float = fside * (cx_abs + 3.48)
		cliff_nodes.append(_box(self, Vector3(5.0, 26.0, 68.0), Vector3(outer_x, 8.6, 24.0), wall_main_mat, "OuterConcreteWall_%d" % side_idx))
		# 墙体横向钢制伸缩梁
		for hy in [0.18, 4.2, 8.8, 13.6]:
			cliff_nodes.append(_box(self, Vector3(0.18, 0.28, 68.0), Vector3(fside * (cx_abs + 0.94), float(hy), 24.0), wall_trim_mat))
		# 间隔 8m 的混凝土垂直扶壁立柱与轨道下方加劲肋
		for pz_i in range(-4, 56, 8):
			var pz_f: float = float(pz_i)
			cliff_nodes.append(_box(self, Vector3(0.42, 22.0, 1.05), Vector3(fside * (cx_abs + 0.90), 8.2, pz_f), wall_dark_mat))
			cliff_nodes.append(_box(self, Vector3(0.50, 0.32, 1.18), Vector3(fside * (cx_abs + 0.90), 4.20, pz_f), wall_trim_mat))
			cliff_nodes.append(_box(self, Vector3(0.48, 17.0, 0.88), Vector3(fside * (cx_abs - 0.72), -8.6, pz_f), wall_dark_mat))

	# 峡谷深渊底部暗岩床（Y = -16.5m）
	cliff_nodes.append(_box(self, Vector3(68.0, 1.0, 80.0), Vector3(0.0, -16.5, 24.0), cliff_dark_mat))

	# 开放式高空钢桁架门框（仅在大摆锤位置立起，不封闭墙顶，保留开阔悬崖视野）
	var tube_mat := _pbr_mat(Color(1.0, 0.90, 0.72), 0.25, 0.0, 0, 0.1, 1.0, Color(1.0, 0.85, 0.62), 1.5)
	for gz in [13.5, 21.5]:
		var fgz: float = float(gz)
		for side in [-1.0, 1.0]:
			var fside: float = float(side)
			cliff_nodes.append(_box(self, Vector3(0.45, 7.2, 0.45), Vector3(fside * (rw_half + 0.25), 3.4, fgz), girder_mat))
		cliff_nodes.append(_box(self, Vector3(rw_half * 2.0 + 1.0, 0.45, 0.45), Vector3(0.0, 6.85, fgz), girder_mat))
		cliff_nodes.append(_box(self, Vector3(2.4, 0.12, 0.20), Vector3(0.0, 6.52, fgz), tube_mat))
	_scene["cliffs"] = cliff_nodes

	_build_start_zone()
	_build_side_coasters()
	_build_covers_and_props()
	_build_pendulums()
	_build_boost_pads()
	_build_bridges_and_lava()
	_build_item_pedestal()
	_build_boxing_springs()


func _build_coaster_cart(parent: Node, pos: Vector3, facing_inward: float, cart_idx: int) -> Dictionary:
	var steel_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.20, 0.22, 0.24), 0.42, 0.85, Vector3(0.4, 0.4, 0.4))
	var frame_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.32, 0.25, 0.20), 0.48, 0.78, Vector3(0.4, 0.4, 0.4))
	var wheel_mat := _pbr_mat(Color(0.14, 0.15, 0.16), 0.35, 0.90)
	var seat_mat := _pbr_mat(Color(0.18, 0.14, 0.12), 0.75, 0.12)
	var lap_mat := _pbr_mat(Color(0.95, 0.48, 0.10), 0.35, 0.30, 0, 0.1, 1.0, Color(0.90, 0.42, 0.08), 0.55)
	var ind_mat := _pbr_mat(Color(0.18, 0.96, 0.52), 0.20, 0.20, 0, 0.1, 1.0, Color(0.16, 0.98, 0.50), 1.8)
	var cannon_mat := _pbr_mat(Color(0.15, 0.16, 0.18), 0.30, 0.92)
	var muzzle_mat := _pbr_mat(Color(1.0, 0.65, 0.14), 0.25, 0.4, 0, 0.1, 1.0, Color(1.0, 0.55, 0.10), 1.4)

	var cart := Node3D.new()
	cart.name = "SideCoaster_%d" % cart_idx
	cart.position = pos
	parent.add_child(cart)

	# 还原参考图风格：重工业外倾梯形铆接铁皮矿车（带强化纵肋、翻边顶框、铸铁轴箱与双轮缘钢轮）
	var cw := 1.18
	var cl := 1.62
	var hull_h := 0.78
	var top_w := cw + 0.34
	var top_l := cl + 0.28

	# 重型铸铁底盘大梁 + 前后防撞铁栓 + 双轮缘铁轨车轮与车轴
	_box(cart, Vector3(cw * 0.92, 0.15, cl * 0.96), Vector3(0.0, 0.25, 0.0), steel_mat)
	for bz in [-cl * 0.50, cl * 0.50]:
		_box(cart, Vector3(cw * 0.86, 0.14, 0.12), Vector3(0.0, 0.25, float(bz)), frame_mat)
	for wz in [-cl * 0.32, cl * 0.32]:
		var axle := _cyl(cart, 0.055, 0.055, cw * 0.96, Vector3(0.0, 0.16, float(wz)), wheel_mat, "", 10)
		axle.rotation_degrees.z = 90.0
		for wx in [-0.48, 0.48]:
			var wh := _cyl(cart, 0.16, 0.16, 0.08, Vector3(float(wx), 0.16, float(wz)), wheel_mat, "", 16)
			wh.rotation_degrees.z = 90.0
			var flange := _cyl(cart, 0.195, 0.195, 0.025, Vector3(float(wx) * 0.90, 0.16, float(wz)), steel_mat, "", 16)
			flange.rotation_degrees.z = 90.0
			_box(cart, Vector3(0.14, 0.16, 0.20), Vector3(float(wx) * 0.98, 0.22, float(wz)), steel_mat)

	# 4 面外倾梯形锈蚀铁皮斗壁
	for sx in [-1.0, 1.0]:
		var side_wall := _box(cart, Vector3(0.08, hull_h, cl + 0.12), Vector3(float(sx) * (cw * 0.5 + 0.07), 0.30 + hull_h * 0.48, 0.0), frame_mat)
		side_wall.rotation_degrees.z = -float(sx) * 13.0
		# 侧壁 3 条铆接垂直加强钢肋
		for rz in [-0.52, 0.0, 0.52]:
			var rib := _box(cart, Vector3(0.06, hull_h * 0.98, 0.09), Vector3(float(sx) * (cw * 0.5 + 0.11), 0.30 + hull_h * 0.48, float(rz)), steel_mat)
			rib.rotation_degrees.z = -float(sx) * 13.0
	for sz in [-1.0, 1.0]:
		var end_wall := _box(cart, Vector3(cw + 0.18, hull_h, 0.08), Vector3(0.0, 0.30 + hull_h * 0.48, float(sz) * (cl * 0.5 + 0.05)), frame_mat)
		end_wall.rotation_degrees.x = float(sz) * 11.0
		for rx in [-0.36, 0.36]:
			var erib := _box(cart, Vector3(0.09, hull_h * 0.98, 0.06), Vector3(float(rx), 0.30 + hull_h * 0.48, float(sz) * (cl * 0.5 + 0.09)), steel_mat)
			erib.rotation_degrees.x = float(sz) * 11.0

	# 车斗顶部厚重钢制翻边围框 + 四角铆钉护角
	var rim_y: float = 0.30 + hull_h * 0.96
	for sx in [-1.0, 1.0]:
		_box(cart, Vector3(0.11, 0.09, top_l), Vector3(float(sx) * (top_w * 0.5 - 0.04), rim_y, 0.0), steel_mat)
	for sz in [-1.0, 1.0]:
		_box(cart, Vector3(top_w, 0.09, 0.11), Vector3(0.0, rim_y, float(sz) * (top_l * 0.5 - 0.04)), steel_mat)

	# 车内厚木/铁板座椅 + 内侧状态指示灯条
	_box(cart, Vector3(cw * 0.72, 0.10, cl * 0.46), Vector3(0.0, 0.36, 0.10), seat_mat)
	_box(cart, Vector3(0.06, 0.08, top_l * 0.76), Vector3(facing_inward * (top_w * 0.5 + 0.02), rim_y - 0.14, 0.0), ind_mat)

	# 车内靠跑道一侧安装精细锻造黑铁火炮发射装置 + 装填可见的黑色铸铁炮弹
	var cannon_pivot := Node3D.new()
	cannon_pivot.name = "CoasterCannon"
	cannon_pivot.position = Vector3(facing_inward * 0.56, 1.14, 0.0)
	cart.add_child(cannon_pivot)
	var iron_dark_mat := _pbr_mat(Color(0.055, 0.058, 0.064), 0.34, 0.92, 731, 0.20, 9.0)
	var brass_ring_mat := _pbr_mat(Color(0.58, 0.44, 0.18), 0.30, 0.88)
	var bore_mat := _pbr_mat(Color(0.015, 0.015, 0.018), 0.95, 0.05)
	# 炮架底座与左右耳轴支架
	_box(cannon_pivot, Vector3(0.30, 0.22, 0.30), Vector3(0.0, -0.06, 0.0), cannon_mat)
	for ts in [-1.0, 1.0]:
		_box(cannon_pivot, Vector3(0.05, 0.24, 0.18), Vector3(float(ts) * 0.16, 0.02, 0.02), iron_dark_mat)
	# 锥形锻造黑铁炮管 + 黄铜加固箍环 + 炮口内膛
	var barrel := _cyl(cannon_pivot, 0.105, 0.148, 0.96, Vector3(0.0, 0.04, 0.42), iron_dark_mat, "", 20)
	barrel.rotation_degrees.x = 90.0
	var breech := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.148
	bm.height = 0.296
	breech.mesh = bm
	breech.material_override = iron_dark_mat
	breech.position = Vector3(0.0, 0.04, -0.06)
	cannon_pivot.add_child(breech)
	for rz in [0.16, 0.48, 0.80]:
		var ring := _cyl(cannon_pivot, 0.132, 0.132, 0.045, Vector3(0.0, 0.04, float(rz)), brass_ring_mat, "", 20)
		ring.rotation_degrees.x = 90.0
	var muzzle := _cyl(cannon_pivot, 0.135, 0.120, 0.10, Vector3(0.0, 0.04, 0.90), iron_dark_mat, "", 20)
	muzzle.rotation_degrees.x = 90.0
	var bore := _cyl(cannon_pivot, 0.088, 0.088, 0.04, Vector3(0.0, 0.04, 0.94), bore_mat, "", 16)
	bore.rotation_degrees.x = 90.0
	cannon_pivot.rotation.y = PI * 0.5 if facing_inward > 0.0 else -PI * 0.5

	# 炮管旁/炮口可见的待发黑色铸铁炮弹（有弹药时清晰可见，发射后隐藏）
	var loaded_ball := Node3D.new()
	loaded_ball.name = "LoadedCannonball"
	loaded_ball.position = Vector3(0.0, 0.14, 0.88)
	cannon_pivot.add_child(loaded_ball)
	_build_detailed_cannonball_parts(loaded_ball, 0.72)
	loaded_ball.visible = true

	var status_lbl: Label3D = null

	return {
		"idx": cart_idx,
		"node": cart,
		"cannon": cannon_pivot,
		"loaded_ball": loaded_ball,
		"facing_inward": facing_inward,
		"x": pos.x,
		"z": pos.z,
		"state": "idle_far",
		"rider_pid": -1,
		"ind_mat": ind_mat,
		"status_lbl": status_lbl,
	}


func _build_side_coasters() -> void:
	# 悬崖两侧高空铁架过山车轨道：内侧与主跑道隔着深崖，外侧也是无底深渊
	var rail_x: float = _coaster_x_abs()
	var track_len: float = COASTER_BOARD_Z - COASTER_START_Z + 2.4
	var mid_z: float = (COASTER_BOARD_Z + COASTER_START_Z) * 0.5

	var rail_mat := _pbr_mat(Color(0.24, 0.26, 0.28), 0.35, 0.88)
	var girder_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.28, 0.18, 0.14), 0.54, 0.78, Vector3(0.35, 0.35, 0.35))
	var sleeper_mat := _pbr_mat(Color(0.15, 0.12, 0.10), 0.82, 0.15)
	var bumper_mat := _pbr_mat(Color(0.92, 0.52, 0.10), 0.45, 0.35)
	var board_ring_mat := _pbr_mat(Color(0.18, 0.95, 0.52), 0.25, 0.20, 0, 0.1, 1.0, Color(0.16, 0.92, 0.48), 1.4, 0.75)
	var track_nodes: Array = []

	for idx in range(2):
		var fside: float = -1.0 if idx == 0 else 1.0
		var cx: float = fside * rail_x
		# 悬空钢桁架轨道主梁 + 深入悬崖的高架铁支架立柱
		track_nodes.append(_box(self, Vector3(1.42, 0.18, track_len), Vector3(cx, -0.05, mid_z), girder_mat))
		for pz_i in range(6, int(COASTER_BOARD_Z), 7):
			track_nodes.append(_box(self, Vector3(0.28, 16.0, 0.28), Vector3(cx - 0.52, -8.1, float(pz_i)), girder_mat))
			track_nodes.append(_box(self, Vector3(0.28, 16.0, 0.28), Vector3(cx + 0.52, -8.1, float(pz_i)), girder_mat))
		for rx_off in [-0.48, 0.48]:
			track_nodes.append(_box(self, Vector3(0.08, 0.08, track_len), Vector3(cx + float(rx_off), 0.08, mid_z), rail_mat))
		for tz_i in range(2, int(COASTER_BOARD_Z) + 2, 1):
			track_nodes.append(_box(self, Vector3(1.26, 0.03, 0.13), Vector3(cx, 0.055, float(tz_i)), sleeper_mat))
		for end_z in [COASTER_START_Z - 1.15, COASTER_BOARD_Z + 1.15]:
			track_nodes.append(_box(self, Vector3(1.28, 0.48, 0.18), Vector3(cx, 0.28, float(end_z)), bumper_mat))
		track_nodes.append(_cyl(self, 1.25, 1.25, 0.03, Vector3(cx - fside * 0.40, 0.03, COASTER_BOARD_Z), board_ring_mat, "", 24))

		var coaster_info: Dictionary = _build_coaster_cart(self, Vector3(cx, 0.08, COASTER_BOARD_Z), -fside, idx)
		_side_coasters.append(coaster_info)

	_scene["coaster_tracks"] = track_nodes
	_scene["side_coasters"] = _side_coasters


func _build_start_zone() -> void:
	var rw_half: float = _runway_half_w()
	var nodes: Array = []

	var plate_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.60, 0.60, 0.62), 0.54, 0.45, Vector3(0.35, 0.35, 0.35))
	var yellow_mat := _pbr_mat(Color(0.92, 0.68, 0.10), 0.48, 0.20)
	var black_mat := _pbr_mat(Color(0.08, 0.08, 0.09), 0.55, 0.25)

	nodes.append(_box(self, Vector3(rw_half * 2.0, 0.04, 5.4), Vector3(0.0, 0.02, 2.8), plate_mat, "StartRunwayPlate"))
	for side in [-1.0, 1.0]:
		var fside: float = float(side)
		for k in range(11):
			var hz := 0.45 + float(k) * 0.48
			var smat := yellow_mat if (k % 2) == 0 else black_mat
			nodes.append(_box(self, Vector3(0.20, 0.045, 0.44), Vector3(fside * (rw_half + 0.10), 0.024, hz), smat))

	_start_line_mat = _pbr_mat(Color(0.20, 1.0, 0.56), 0.18, 0.10, 0, 0.1, 1.0, Color(0.16, 0.98, 0.52), 2.2)
	nodes.append(_box(self, Vector3(rw_half * 2.0, 0.04, 0.34), Vector3(0.0, 0.026, START_RETURN_Z), _start_line_mat, "StartGreenLine"))
	# 起点后缘断崖警示条（Z = 0.14），复活时一眼可见后方悬崖断口
	var rear_w: float = (_coaster_x_abs() + 0.95) * 2.0
	var rear_segs: int = 16
	var seg_w: float = rear_w / float(rear_segs)
	for rk in range(rear_segs):
		var rx: float = -rear_w * 0.5 + seg_w * (float(rk) + 0.5)
		var rmat := yellow_mat if (rk % 2) == 0 else black_mat
		nodes.append(_box(self, Vector3(seg_w * 0.96, 0.045, 0.26), Vector3(rx, 0.025, 0.14), rmat))
	_scene["start_zone"] = nodes


func _create_pendulum_floor_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform float u_hx_uv = 0.5;
uniform float u_height_factor = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;
	float edge_x = smoothstep(0.0, 0.06, uv.x) * smoothstep(1.0, 0.94, uv.x);
	float edge_y = smoothstep(0.0, 0.14, uv.y) * smoothstep(1.0, 0.86, uv.y);
	float border_line = step(abs(uv.y - 0.5), 0.42) - step(abs(uv.y - 0.5), 0.35);

	float stripe = step(0.5, fract((uv.x * 16.0 + uv.y * 1.45)));
	vec3 ochre = vec3(0.68, 0.44, 0.12);
	vec3 slate = vec3(0.11, 0.12, 0.14);
	vec3 col = mix(slate, ochre, stripe);

	float wear = hash21(floor(uv * vec2(84.0, 22.0)));
	float chip = smoothstep(0.66, 0.92, wear);
	col = mix(col, vec3(0.18, 0.19, 0.21), chip * 0.45);
	col = mix(col, ochre * 1.15, clamp(border_line, 0.0, 1.0) * 0.65);

	float dist_h = abs(uv.x - u_hx_uv);
	float prox = exp(-dist_h * dist_h * 42.0) * u_height_factor;
	col += vec3(0.42, 0.16, 0.04) * prox;

	float alpha = edge_x * edge_y * (0.58 + 0.18 * prox) * (1.0 - chip * 0.25);
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.82);
}
"""
	return sh


func _build_pendulums() -> void:
	var rw_half: float = _runway_half_w()
	var rod_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.18, 0.19, 0.21), 0.42, 0.86, Vector3(0.4, 0.4, 0.4))
	var head_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.40, 0.21, 0.15), 0.50, 0.78, Vector3(0.35, 0.35, 0.35))
	var plate_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.28, 0.30, 0.33), 0.38, 0.88, Vector3(0.35, 0.35, 0.35))
	var hazard_paint_mat := _pbr_mat(Color(0.74, 0.46, 0.11), 0.68, 0.16, 17, 0.14, 1.6)
	var beacon_mat := _pbr_mat(Color(0.95, 0.42, 0.08), 0.22, 0.15, 0, 0.1, 1.0, Color(0.95, 0.36, 0.06), 1.65)
	var floor_shader := _create_pendulum_floor_shader()

	# 2 座巨型工业大摆锤：带悬崖锚固龙门架、双臂、倒角重钢锤头、磨损警示漆与实时投影
	var zs := [13.5, 21.5]
	var speeds := [1.55, 1.85]
	var phases := [0.0, 2.2]
	var max_ang: float = deg_to_rad(44.0 if _mode == MODE_STANDARD else 52.0)
	var head_w: float = 1.90 if _mode == MODE_STANDARD else 2.20
	var head_h: float = 1.25
	var head_d: float = 0.85
	var decor_nodes: Array = []

	for i in range(zs.size()):
		var pz: float = float(zs[i])

		# 1. 地面磨损斜纹警示带（随摆锤横坐标动态高亮）
		var floor_mi := MeshInstance3D.new()
		var floor_pm := PlaneMesh.new()
		floor_pm.size = Vector2(rw_half * 1.96, 1.08)
		floor_mi.mesh = floor_pm
		var floor_mat := ShaderMaterial.new()
		floor_mat.shader = floor_shader
		floor_mat.set_shader_parameter("u_hx_uv", 0.5)
		floor_mat.set_shader_parameter("u_height_factor", 1.0)
		floor_mi.material_override = floor_mat
		floor_mi.position = Vector3(0.0, 0.018, pz)
		floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(floor_mi)
		decor_nodes.append(floor_mi)

		# 2. 摆锤实时动态软阴影
		var shadow_mi := _make_soft_shadow_quad(head_w * 1.38)
		shadow_mi.position = Vector3(0.0, 0.024, pz)
		add_child(shadow_mi)
		decor_nodes.append(shadow_mi)

		# 3. 悬崖锚固重型工字钢龙门架（彻底消除悬浮感）
		var gantry := Node3D.new()
		gantry.name = "PendulumGantry_%d" % i
		gantry.position = Vector3(0.0, 0.0, pz)
		add_child(gantry)
		decor_nodes.append(gantry)

		var pillar_x: float = rw_half + 0.58
		var gantry_top_y: float = PENDULUM_PIVOT_Y + 0.42
		var pillar_h: float = gantry_top_y + 5.8
		var pillar_cy: float = gantry_top_y - pillar_h * 0.5
		for side in [-1.0, 1.0]:
			var sx: float = float(side) * pillar_x
			# 工字钢立柱（腹板 + 前后翼缘 + 桥面锚固座）
			_box(gantry, Vector3(0.24, pillar_h, 0.42), Vector3(sx, pillar_cy, 0.0), rod_mat)
			_box(gantry, Vector3(0.46, pillar_h, 0.10), Vector3(sx, pillar_cy, 0.24), head_mat)
			_box(gantry, Vector3(0.46, pillar_h, 0.10), Vector3(sx, pillar_cy, -0.24), head_mat)
			_box(gantry, Vector3(0.68, 0.44, 0.78), Vector3(sx, 0.16, 0.0), plate_mat)
			# 顶部斜撑角钢
			var brace := _box(gantry, Vector3(1.15, 0.18, 0.22), Vector3(sx - float(side) * 0.52, gantry_top_y - 0.62, 0.0), rod_mat)
			brace.rotation_degrees.z = 42.0 * float(side)

		# 顶部重型桁架横梁 + 中央轴承座 + 警示灯
		var span_w: float = pillar_x * 2.0 + 0.72
		_box(gantry, Vector3(span_w, 0.44, 0.62), Vector3(0.0, gantry_top_y, 0.0), rod_mat)
		_box(gantry, Vector3(span_w + 0.16, 0.12, 0.78), Vector3(0.0, gantry_top_y + 0.24, 0.0), head_mat)
		_box(gantry, Vector3(1.12, 0.76, 0.94), Vector3(0.0, PENDULUM_PIVOT_Y + 0.08, 0.0), plate_mat)
		_cyl(gantry, 0.13, 0.15, 0.22, Vector3(0.0, gantry_top_y + 0.42, 0.0), beacon_mat, "", 12)

		# 4. 摆锤本体（双平行钢臂 + 横撑 + 倒角重钢锤头 + 磨损哑光警示漆 + 侧面撞击钢板）
		var pivot := Node3D.new()
		pivot.name = "GiantPendulum_%d" % i
		pivot.position = Vector3(0.0, PENDULUM_PIVOT_Y, pz)
		add_child(pivot)

		var hub := _cyl(pivot, 0.36, 0.36, 1.06, Vector3.ZERO, plate_mat, "", 18)
		hub.rotation_degrees.x = 90.0
		var hub_cap := _cyl(pivot, 0.20, 0.20, 1.18, Vector3.ZERO, head_mat, "", 14)
		hub_cap.rotation_degrees.x = 90.0

		# 双平行主摆臂 + 3 道横向加强连杆
		for arm_side in [-1.0, 1.0]:
			_box(pivot, Vector3(0.14, PENDULUM_ARM_LEN, 0.22), Vector3(float(arm_side) * 0.26, -PENDULUM_ARM_LEN * 0.5, 0.0), rod_mat)
		for rung_i in range(3):
			var ry: float = -1.25 - float(rung_i) * 1.35
			_box(pivot, Vector3(0.56, 0.12, 0.16), Vector3(0.0, ry, 0.0), head_mat)

		var head_pos := Vector3(0.0, -PENDULUM_ARM_LEN, 0.0)
		# 重钢主锤体 + 上下倒角钢盖 + 哑光磨损警示漆带（非荧光塑料）
		_box(pivot, Vector3(head_w, head_h * 0.78, head_d), head_pos, head_mat)
		_box(pivot, Vector3(head_w - 0.18, head_h * 0.16, head_d - 0.10), head_pos + Vector3(0.0, head_h * 0.44, 0.0), rod_mat)
		_box(pivot, Vector3(head_w - 0.18, head_h * 0.16, head_d - 0.10), head_pos + Vector3(0.0, -head_h * 0.44, 0.0), rod_mat)
		_box(pivot, Vector3(head_w + 0.04, 0.16, head_d + 0.04), head_pos + Vector3(0.0, -head_h * 0.24, 0.0), hazard_paint_mat)
		_box(pivot, Vector3(head_w + 0.04, 0.16, head_d + 0.04), head_pos + Vector3(0.0, head_h * 0.24, 0.0), hazard_paint_mat)
		# 锤面竖向加强筋
		for rib_x in [-0.45, 0.0, 0.45]:
			_box(pivot, Vector3(0.10, head_h * 0.86, head_d + 0.08), head_pos + Vector3(float(rib_x) * head_w * 0.62, 0.0, 0.0), plate_mat)
		# 左右加厚铆接撞击侧板
		for side in [-1.0, 1.0]:
			_box(pivot, Vector3(0.16, head_h * 0.82, head_d * 0.84), head_pos + Vector3(float(side) * (head_w * 0.5 + 0.07), 0.0, 0.0), plate_mat)
			_box(pivot, Vector3(0.08, head_h * 0.58, head_d * 0.62), head_pos + Vector3(float(side) * (head_w * 0.5 + 0.15), 0.0, 0.0), rod_mat)

		_pendulums.append({
			"node": pivot,
			"z": pz,
			"speed": float(speeds[i]),
			"phase": float(phases[i]),
			"max_angle": max_ang,
			"arm_len": PENDULUM_ARM_LEN,
			"half_w": head_w * 0.5 + 0.12,
			"half_h": head_h * 0.5,
			"half_z": head_d * 0.5,
			"hx": 0.0,
			"hy": PENDULUM_PIVOT_Y - PENDULUM_ARM_LEN,
			"angle": 0.0,
			"ang_vel": 0.0,
			"floor_mat": floor_mat,
			"shadow_mi": shadow_mi,
			"rw_half": rw_half,
		})
	_scene["pendulum_marks"] = decor_nodes
	_scene["pendulums"] = _pendulums


func _build_covers_and_props() -> void:
	var rw_half: float = _runway_half_w()
	_scene["airdrop_pads"] = []


func _create_boost_pad_shader() -> Shader:
	if _mat_cache.has("sh_boost_pad"):
		return _mat_cache["sh_boost_pad"] as Shader
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;

uniform float u_time = 0.0;
uniform float u_flash = 0.0;

void fragment() {
	vec2 uv = UV;
	// 暗钢格栅底座纹理
	float slat = smoothstep(0.18, 0.30, abs(fract(uv.y * 22.0) - 0.5));
	float side_rail = smoothstep(0.06, 0.10, uv.x) * smoothstep(0.94, 0.90, uv.x);
	vec3 metal_base = mix(vec3(0.07, 0.08, 0.09), vec3(0.14, 0.16, 0.18), slat);

	// 沿 +Z（跑道前进方向）尖端朝前流动的青绿加速箭头（+cx 使中轴尖端指向 +Z 前方）
	float cx = abs(uv.x - 0.5) * 2.0;
	float flow = fract(uv.y * 3.0 - u_time * 1.45 + cx * 0.48);
	float chev = smoothstep(0.08, 0.18, flow) * (1.0 - smoothstep(0.32, 0.44, flow));
	chev *= smoothstep(0.92, 0.72, cx) * side_rail;

	// 透过钢格栅缝隙透出的嵌入式流光
	float grate_mask = mix(0.35, 1.0, slat);
	float pulse = 0.72 + 0.28 * sin(u_time * 5.0) + u_flash * 1.35;
	vec3 cyan_col = mix(vec3(0.10, 0.82, 0.58), vec3(0.55, 1.0, 0.84), clamp(u_flash, 0.0, 1.0));

	ALBEDO = mix(metal_base, cyan_col * 0.55, chev * 0.55);
	METALLIC = mix(0.76, 0.25, chev);
	ROUGHNESS = mix(0.46, 0.24, chev);
	EMISSION = cyan_col * chev * grate_mask * (1.15 * pulse);
}
"""
	_mat_cache["sh_boost_pad"] = sh
	return sh


func _build_boost_pads() -> void:
	var rw_half: float = _runway_half_w()
	var lane_off: float = rw_half * 0.52
	var pad_w: float = 1.12
	var pad_l: float = 2.68
	var frame_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.15, 0.16, 0.18), 0.42, 0.86, Vector3(0.4, 0.4, 0.4))
	var bolt_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.34, 0.36, 0.39), 0.34, 0.90, Vector3(0.4, 0.4, 0.4))
	var boost_shader := _create_boost_pad_shader()
	var pad_zs := [10.0, 17.5]
	var nodes: Array = []

	for g_idx in range(pad_zs.size()):
		var pz: float = float(pad_zs[g_idx])
		for side_idx in range(2):
			var sx: float = -lane_off if side_idx == 0 else lane_off
			var pad_root := Node3D.new()
			pad_root.name = "BoostPad_%d_%d" % [g_idx, side_idx]
			pad_root.position = Vector3(sx, 0.0, pz)
			add_child(pad_root)
			nodes.append(pad_root)

			# 铆接暗钢外框 + 四角螺栓 + 前后防绊倒斜边
			_box(pad_root, Vector3(pad_w + 0.18, 0.042, pad_l + 0.18), Vector3(0.0, 0.016, 0.0), frame_mat)
			for bx in [-1.0, 1.0]:
				for bz in [-1.0, 1.0]:
					_cyl(pad_root, 0.045, 0.045, 0.055, Vector3(float(bx) * (pad_w * 0.5 + 0.03), 0.028, float(bz) * (pad_l * 0.5 + 0.03)), bolt_mat, "", 8)
			for end_s in [-1.0, 1.0]:
				var lip := _box(pad_root, Vector3(pad_w + 0.16, 0.022, 0.12), Vector3(0.0, 0.012, float(end_s) * (pad_l * 0.5 + 0.12)), frame_mat)
				lip.rotation_degrees.x = float(end_s) * 14.0

			# 嵌入式格栅流光板（UV.y 沿 +Z 方向前进）
			var deck_mi := MeshInstance3D.new()
			var deck_pm := PlaneMesh.new()
			deck_pm.size = Vector2(pad_w, pad_l)
			deck_mi.mesh = deck_pm
			var pad_smat := ShaderMaterial.new()
			pad_smat.shader = boost_shader
			pad_smat.set_shader_parameter("u_time", 0.0)
			pad_smat.set_shader_parameter("u_flash", 0.0)
			deck_mi.material_override = pad_smat
			deck_mi.position = Vector3(0.0, 0.040, 0.0)
			pad_root.add_child(deck_mi)

			_boost_pads.append({
				"group": g_idx,
				"side": side_idx,
				"x": sx,
				"z": pz,
				"half_w": pad_w * 0.56,
				"half_l": pad_l * 0.54,
				"shader_mat": pad_smat,
				"flash": 0.0,
				"active": true,
			})

	_scene["boost_pads"] = nodes


func _build_bridges_and_lava() -> void:
	var rw_half: float = _runway_half_w()
	var bridge_len: float = ZONE_C_END - ZONE_B_END
	var mid_z: float = (ZONE_B_END + ZONE_C_END) * 0.5

	# 深谷底层熔岩河（Y = -12.0m，营造深邃高空悬崖感）
	_lava_mat = _create_lava_shader_mat()
	var lava_mesh := PlaneMesh.new()
	lava_mesh.size = Vector2(96.0, 110.0)
	lava_mesh.subdivide_width = 10
	lava_mesh.subdivide_depth = 14
	var lava_mi := MeshInstance3D.new()
	lava_mi.name = "MoltenLavaLake"
	lava_mi.mesh = lava_mesh
	lava_mi.material_override = _lava_mat
	lava_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lava_mi.position = Vector3(0.0, -12.0, 18.0)
	add_child(lava_mi)
	_scene["lava"] = lava_mi

	var lava_lights: Array = []
	var ol := OmniLight3D.new()
	ol.position = Vector3(0.0, -5.5, mid_z)
	ol.light_color = Color(1.0, 0.60, 0.30)
	ol.light_energy = 1.8
	ol.omni_range = 18.0
	ol.shadow_enabled = false
	add_child(ol)
	lava_lights.append(ol)
	_scene["lava_lights"] = lava_lights

	# 尽头前 12m（Z: 26~38）：3 条无缝衔接的横向工业传送带平台，无需跳跃，站上去会持续往左/右岩浆悬崖边推移！
	var belt_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.44, 0.48, 0.53), 0.54, 0.48, Vector3(0.50, 0.50, 0.50))
	var frame_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.62, 0.64, 0.68), 0.48, 0.55, Vector3(0.4, 0.4, 0.4))
	var edge_mat := _pbr_mat(Color(0.96, 0.68, 0.16), 0.42, 0.25)
	var rust_pillar_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.58, 0.42, 0.34), 0.58, 0.56, Vector3(0.4, 0.4, 0.4))
	var bridges: Array = []

	var strip_w: float = rw_half * 2.0
	var strip_l: float = 4.00
	var row_zs := [28.00, 32.00, 36.00]
	var row_dirs := [-1.0, 1.0, -1.0] # 第 1、3 条向左推，第 2 条向右推（站着不动就会被带向岩浆边缘）

	for row_i in range(row_zs.size()):
		var bz: float = float(row_zs[row_i])
		var push_dir: float = float(row_dirs[row_i])
		var bnode := Node3D.new()
		bnode.name = "LateralBelt_%d" % row_i
		bnode.position = Vector3(0.0, 0.0, bz)
		add_child(bnode)
		bridges.append(bnode)

		# 横向传送带厚重钢槽底座 + 两侧滚筒轴 + 前后警示黄边 + 悬崖支撑柱
		_box(bnode, Vector3(strip_w, 0.24, strip_l), Vector3(0.0, -0.12, 0.0), belt_mat)
		_box(bnode, Vector3(strip_w * 0.94, 0.34, strip_l * 0.80), Vector3(0.0, -0.40, 0.0), frame_mat)
		for s in [-1.0, 1.0]:
			var roller := _cyl(bnode, 0.16, 0.16, strip_l + 0.12, Vector3(float(s) * (rw_half - 0.06), -0.12, 0.0), frame_mat, "", 14)
			roller.rotation_degrees.x = 90.0
			_box(bnode, Vector3(strip_w, 0.05, 0.12), Vector3(0.0, 0.014, float(s) * (strip_l * 0.5 - 0.06)), edge_mat)
			_box(bnode, Vector3(0.28, 11.5, 0.28), Vector3(float(s) * (rw_half * 0.58), -6.25, 0.0), rust_pillar_mat)

		# 横向流光方向箭头（<<< 或 >>>），清晰指示该传送带往哪侧悬崖推人
		var arrow_mats: Array = []
		var num_arrows: int = 5 if _mode == MODE_STANDARD else 7
		var span_x: float = strip_w - 1.2
		for k in range(num_arrows):
			var ax: float = -span_x * 0.5 + (float(k) / float(maxi(1, num_arrows - 1))) * span_x
			var amat := _pbr_mat(Color(1.0, 0.62, 0.14), 0.18, 0.12, 0, 0.1, 1.0, Color(1.0, 0.52, 0.08), 2.0)
			arrow_mats.append(amat)
			# 指向 push_dir (+X 或 -X) 的横置 V 型箭头
			var arm_t := _box(bnode, Vector3(0.14, 0.026, 0.72), Vector3(ax, 0.018, -0.24), amat)
			arm_t.rotation_degrees.y = 32.0 * push_dir
			var arm_b := _box(bnode, Vector3(0.14, 0.026, 0.72), Vector3(ax, 0.018, 0.24), amat)
			arm_b.rotation_degrees.y = -32.0 * push_dir

		_bridge_blocks.append({
			"row": row_i,
			"x": 0.0,
			"z": bz,
			"half_w": rw_half,
			"half_l": strip_l * 0.5,
			"push_dir": push_dir,
			"arrow_mats": arrow_mats,
		})

	_scene["bridges"] = bridges


func _build_item_pedestal() -> void:
	var deck_half: float = _coaster_x_abs() + 0.95
	var nodes: Array = []

	var dark_steel := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.16, 0.17, 0.19), 0.40, 0.88, Vector3(0.45, 0.45, 0.45))
	var plate_steel := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.28, 0.27, 0.26), 0.48, 0.78, Vector3(0.40, 0.40, 0.40))
	var rust_iron := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.36, 0.22, 0.15), 0.56, 0.76, Vector3(0.40, 0.40, 0.40))
	var chrome_mat := _pbr_mat(Color(0.70, 0.72, 0.75), 0.18, 0.96)
	var hazard_mat := _pbr_mat(Color(0.86, 0.54, 0.10), 0.46, 0.26)
	var shaft_mat := _pbr_mat(Color(0.04, 0.04, 0.05), 0.92, 0.10)
	var led_box_mat := _pbr_mat(Color(0.06, 0.07, 0.08), 0.35, 0.60)

	var station := Node3D.new()
	station.name = "IndustrialEquipmentStation"
	station.position = Vector3(0.0, 0.0, ITEM_PEDESTAL_Z)
	add_child(station)
	nodes.append(station)

	# 1. 多层铆接重钢基座 + 四角防撞立柱 + 内凹升降井口
	_box(station, Vector3(2.85, 0.10, 2.55), Vector3(0.0, 0.05, 0.0), dark_steel)
	_box(station, Vector3(2.35, 0.18, 2.05), Vector3(0.0, 0.19, 0.0), plate_steel)
	for sx in [-1.0, 1.0]:
		_box(station, Vector3(0.10, 0.04, 2.48), Vector3(float(sx) * 1.37, 0.11, 0.0), hazard_mat)
	for sz in [-1.0, 1.0]:
		_box(station, Vector3(2.78, 0.04, 0.10), Vector3(0.0, 0.11, float(sz) * 1.22), hazard_mat)
	# 四角防撞栓
	for cx in [-1.26, 1.26]:
		for cz in [-1.10, 1.10]:
			_cyl(station, 0.085, 0.10, 0.54, Vector3(float(cx), 0.32, float(cz)), dark_steel, "", 12)
			_cyl(station, 0.092, 0.092, 0.09, Vector3(float(cx), 0.48, float(cz)), hazard_mat, "", 12)

	# 中央内凹液压升降井口与防护围框
	_cyl(station, 0.72, 0.72, 0.04, Vector3(0.0, 0.285, 0.0), shaft_mat, "", 24)
	var rim_mi := MeshInstance3D.new()
	var rim_tm := TorusMesh.new()
	rim_tm.inner_radius = 0.66
	rim_tm.outer_radius = 0.78
	rim_tm.rings = 24
	rim_tm.ring_segments = 12
	rim_mi.mesh = rim_tm
	rim_mi.material_override = dark_steel
	rim_mi.position = Vector3(0.0, 0.30, 0.0)
	station.add_child(rim_mi)

	# 2. 液压升降托盘 + 镀铬顶杆 + 四爪机械卡箍（实时响应 5 秒刷新升降动画）
	_pedestal_lift = Node3D.new()
	_pedestal_lift.name = "HydraulicLiftPlate"
	_pedestal_lift.position = Vector3(0.0, 0.54, 0.0)
	station.add_child(_pedestal_lift)

	_cyl(_pedestal_lift, 0.14, 0.14, 0.70, Vector3(0.0, -0.38, 0.0), chrome_mat, "", 16)
	_cyl(_pedestal_lift, 0.56, 0.60, 0.12, Vector3(0.0, -0.04, 0.0), plate_steel, "", 24)
	_cyl(_pedestal_lift, 0.48, 0.50, 0.04, Vector3(0.0, 0.03, 0.0), dark_steel, "", 24)

	for claw_i in range(4):
		var ang: float = float(claw_i) * PI * 0.5 + PI * 0.25
		var pivot := Node3D.new()
		pivot.position = Vector3(cos(ang) * 0.46, 0.04, sin(ang) * 0.46)
		pivot.rotation.y = -ang + PI * 0.5
		_pedestal_lift.add_child(pivot)
		_box(pivot, Vector3(0.11, 0.28, 0.08), Vector3(0.0, 0.14, -0.02), rust_iron)
		_box(pivot, Vector3(0.09, 0.14, 0.07), Vector3(0.0, 0.30, -0.06), hazard_mat)
		_pedestal_claws.append(pivot)

	# 装备本体直接坐落在液压托盘中央，不再凭空漂浮
	_pedestal_core = Node3D.new()
	_pedestal_core.name = "PedestalConeHelmet"
	_pedestal_core.position = Vector3(0.0, 0.08, 0.0)
	_pedestal_lift.add_child(_pedestal_core)
	_pedestal_core.add_child(_create_cone_visual(1.18))

	# 3. 双柱重工业龙门吊架 + 斜撑 + 顶部双笼式琥珀警示灯
	for sx in [-1.32, 1.32]:
		var fsx: float = float(sx)
		_box(station, Vector3(0.24, 3.05, 0.28), Vector3(fsx, 1.56, 0.12), rust_iron)
		_box(station, Vector3(0.32, 0.16, 0.36), Vector3(fsx, 0.14, 0.12), dark_steel)
		# 内侧加固斜撑
		var strut := _box(station, Vector3(0.12, 0.85, 0.14), Vector3(fsx * 0.76, 2.74, 0.12), dark_steel)
		strut.rotation_degrees.z = 42.0 if fsx < 0.0 else -42.0
	_box(station, Vector3(3.04, 0.28, 0.34), Vector3(0.0, 3.04, 0.12), dark_steel)
	_box(station, Vector3(2.70, 0.06, 0.38), Vector3(0.0, 2.89, 0.12), hazard_mat)

	# 顶部双笼式工业警示灯（刷新倒计时最后 1.5s 高频闪烁提示）
	for sx in [-1.10, 1.10]:
		var fsx: float = float(sx)
		_cyl(station, 0.11, 0.13, 0.08, Vector3(fsx, 3.22, 0.12), dark_steel, "", 12)
		var smat := _pbr_mat(Color(1.0, 0.62, 0.12), 0.15, 0.10, 0, 0.1, 1.0, Color(1.0, 0.56, 0.08), 1.4)
		_pedestal_strobe_mats.append(smat)
		_cyl(station, 0.085, 0.085, 0.18, Vector3(fsx, 3.34, 0.12), smat, "", 12)
		_cyl(station, 0.105, 0.105, 0.04, Vector3(fsx, 3.44, 0.12), dark_steel, "", 12)

	# 4. 龙门横梁正面的嵌入式工业数码倒计时屏（面朝跑道，简洁清晰）
	_box(station, Vector3(1.18, 0.44, 0.14), Vector3(0.0, 3.04, -0.09), led_box_mat)
	_pedestal_lbl = Label3D.new()
	_pedestal_lbl.name = "PedestalCountdownLabel"
	_pedestal_lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_pedestal_lbl.no_depth_test = false
	_pedestal_lbl.font_size = 44
	_pedestal_lbl.pixel_size = 0.0085
	_pedestal_lbl.outline_size = 8
	_pedestal_lbl.outline_modulate = Color.BLACK
	_pedestal_lbl.modulate = Color("#6effa8")
	_pedestal_lbl.position = Vector3(0.0, 3.04, -0.175)
	_pedestal_lbl.rotation_degrees.y = 180.0
	_pedestal_lbl.text = "READY"
	var font = _mp_opt(MP_FONT)
	if font is Font:
		_pedestal_lbl.font = font as Font
	station.add_child(_pedestal_lbl)

	# 井口暖琥珀局部补光
	_pedestal_light = OmniLight3D.new()
	_pedestal_light.position = Vector3(0.0, 1.45, -0.15)
	_pedestal_light.light_color = Color(1.0, 0.68, 0.28)
	_pedestal_light.light_energy = 2.6
	_pedestal_light.omni_range = 8.5
	_pedestal_light.shadow_enabled = false
	station.add_child(_pedestal_light)

	var wall_pad_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.24, 0.22, 0.20), 0.62, 0.48, Vector3(0.35, 0.35, 0.35))
	nodes.append(_box(self, Vector3(deck_half * 1.9, 0.03, 3.4), Vector3(0.0, 0.015, ITEM_PEDESTAL_Z), wall_pad_mat))

	_scene["item_pedestal"] = nodes


func _build_boxing_springs() -> void:
	var rw_half: float = _runway_half_w()
	var housing_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.17, 0.18, 0.20), 0.42, 0.86, Vector3(0.4, 0.4, 0.4))
	var rust_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.36, 0.21, 0.15), 0.54, 0.78, Vector3(0.4, 0.4, 0.4))
	var chrome_mat := _pbr_mat(Color(0.80, 0.83, 0.87), 0.16, 0.96)
	var sleeve_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.28, 0.30, 0.34), 0.36, 0.88, Vector3(0.4, 0.4, 0.4))
	var rubber_mat := _pbr_mat(Color(0.12, 0.12, 0.13), 0.82, 0.05, 29, 0.18, 1.8)
	var hazard_mat := _pbr_mat(Color(0.78, 0.48, 0.10), 0.64, 0.18, 11, 0.14, 1.4)
	var nodes: Array = []

	# 4 座有规律伸缩的终点重型液压撞锤（保留原布局、伸出距离与撞击判定）：
	# - 后墙左右各 1 座（朝 -Z 方向直推，覆盖装备台通往左右过山车的通道）
	# - 远端平台入口左右各 1 座（朝跑道中央横推，拦截刚通过三横传送带冲上来的玩家）
	var specs: Array = [
		{"pos": Vector3(-2.35, 0.92, 47.35), "dir": Vector2(0.0, -1.0), "reach": 3.1, "phase": 0.0},
		{"pos": Vector3(2.35, 0.92, 47.35), "dir": Vector2(0.0, -1.0), "reach": 3.1, "phase": 1.8},
		{"pos": Vector3(-(rw_half + 0.55), 0.92, 40.35), "dir": Vector2(1.0, 0.0), "reach": 2.7, "phase": 0.9},
		{"pos": Vector3(rw_half + 0.55, 0.92, 40.35), "dir": Vector2(-1.0, 0.0), "reach": 2.7, "phase": 2.7},
	]

	for i in range(specs.size()):
		var sp: Dictionary = specs[i]
		var base_pos: Vector3 = sp["pos"]
		var pdir: Vector2 = (sp["dir"] as Vector2).normalized()
		var reach: float = float(sp["reach"])
		var phase: float = float(sp["phase"])
		var yaw: float = atan2(pdir.x, pdir.y)

		var root := Node3D.new()
		root.name = "BoxingSpring_%d" % i
		root.position = base_pos
		root.rotation.y = yaw
		add_child(root)
		nodes.append(root)

		# 重型液压缸机匣 + 锚固底座 + 两侧气压管路 + 法兰套筒口
		_box(root, Vector3(0.96, 0.94, 0.84), Vector3(0.0, 0.0, -0.34), housing_mat)
		_box(root, Vector3(0.62, 0.96, 0.62), Vector3(0.0, -0.46, -0.34), rust_mat)
		for side in [-1.0, 1.0]:
			_cyl(root, 0.06, 0.06, 0.72, Vector3(float(side) * 0.52, 0.16, -0.32), rust_mat, "", 10).rotation_degrees.x = 90.0
			_box(root, Vector3(0.12, 0.20, 0.16), Vector3(float(side) * 0.50, 0.16, 0.04), sleeve_mat)
		_cyl(root, 0.34, 0.36, 0.18, Vector3(0.0, 0.0, 0.09), sleeve_mat, "", 16).rotation_degrees.x = 90.0

		# 顶部护笼预警灯（弹出前 0.65s 高频红闪）
		var lamp_mat := _pbr_mat(Color(1.0, 0.32, 0.12), 0.18, 0.10, 0, 0.1, 1.0, Color(1.0, 0.20, 0.08), 0.25)
		_cyl(root, 0.15, 0.16, 0.08, Vector3(0.0, 0.49, -0.28), sleeve_mat, "", 12)
		_cyl(root, 0.11, 0.11, 0.16, Vector3(0.0, 0.59, -0.28), lamp_mat, "", 12)

		# 两级实心伸缩液压活塞杆（外级枪钢套筒 + 内级镀铬油压杆，彻底告别悬浮钢圈）
		var piston_outer := _cyl(root, 0.16, 0.16, 1.0, Vector3(0.0, 0.0, 0.20), sleeve_mat, "PistonOuter", 16)
		piston_outer.rotation_degrees.x = 90.0
		var piston_inner := _cyl(root, 0.105, 0.105, 1.0, Vector3(0.0, 0.0, 0.28), chrome_mat, "PistonInner", 16)
		piston_inner.rotation_degrees.x = 90.0

		# 重型钢铁橡胶撞锤头（倒角钢板 + 耐磨橡胶缓冲块 + 哑光警示漆边 + 四角铆钉）
		var glove := Node3D.new()
		glove.name = "HydraulicRamHead"
		glove.position = Vector3(0.0, 0.0, 0.42)
		root.add_child(glove)
		_cyl(glove, 0.22, 0.24, 0.16, Vector3(0.0, 0.0, -0.14), sleeve_mat, "", 14).rotation_degrees.x = 90.0
		_box(glove, Vector3(0.76, 0.64, 0.22), Vector3(0.0, 0.0, 0.04), rust_mat)
		_box(glove, Vector3(0.80, 0.10, 0.24), Vector3(0.0, 0.29, 0.04), hazard_mat)
		_box(glove, Vector3(0.80, 0.10, 0.24), Vector3(0.0, -0.29, 0.04), hazard_mat)
		# 正面三道厚重耐磨橡胶撞击条 + 四角钢栓
		for rb_y in [-0.17, 0.0, 0.17]:
			_box(glove, Vector3(0.68, 0.11, 0.10), Vector3(0.0, float(rb_y), 0.18), rubber_mat)
		for bx in [-1.0, 1.0]:
			for by in [-1.0, 1.0]:
				_cyl(glove, 0.036, 0.036, 0.08, Vector3(float(bx) * 0.30, float(by) * 0.22, 0.14), chrome_mat, "", 8).rotation_degrees.x = 90.0

		_boxing_springs.append({
			"node": root,
			"glove": glove,
			"piston_outer": piston_outer,
			"piston_inner": piston_inner,
			"lamp_mat": lamp_mat,
			"base_x": base_pos.x,
			"base_y": base_pos.y,
			"base_z": base_pos.z,
			"dir": pdir,
			"reach": reach,
			"phase": phase,
			"ext": 0.0,
			"active_punch": false,
			"was_punching": false,
		})

	_scene["boxing_springs"] = nodes


# ---------------------------------------------------------------------------
# 回合初始化（start_round）
# ---------------------------------------------------------------------------
func _is_bot_peer(pid: int, is_local_player: bool) -> bool:
	if is_local_player:
		return false
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var bots = (meta as Dictionary).get("bots", {})
			if bots is Dictionary and (bots as Dictionary).has(pid):
				return true
	if multiplayer.is_server():
		var active_peers: PackedInt32Array = multiplayer.get_peers()
		if not active_peers.has(pid):
			return true
	return false


func _build_carry_badge(parent: Node3D) -> Node3D:
	var carry := Node3D.new()
	carry.name = "CarryConeVisual"
	carry.position = Vector3(0.0, 1.88, 0.0)
	carry.visible = false
	carry.add_child(_create_cone_visual(0.92))
	parent.add_child(carry)
	return carry


@rpc("authority", "call_local", "reliable")
func start_round(roster: Array) -> void:
	for a in _actors.values():
		if is_instance_valid(a):
			(a as Node).queue_free()
	_actors.clear()
	_meta.clear()
	_scores.clear()
	_remote_inputs.clear()
	_pending_jump = false
	_pending_shove = false
	_pending_gadget = false
	_prev_action_bits = 0
	_input_send_accum = 0.0
	_sync_send_accum = 0.0
	_delivery_seq = 0

	_mode = _mode_for(roster.size())
	_layout = _layout_for(_mode)
	_build_level()

	_elapsed = 0.0
	_time_left = ROUND_TIME
	_ended = false
	_active = true
	_countdown = 2.8
	_lmb_shove_queued = false
	_lmb_fire_queued = false
	_obs_spawn_timer = randf_range(2.2, 3.2)
	_obs_seq = 0
	_cannon_seq = 0
	_drop_seq = 0
	_last_gear_lane = -1
	_airdrop_timer = 6.0
	_pedestal_available = true
	_pedestal_cd = 0.0
	_shake_trauma = 0.0
	_turret_yaw_off = 0.0
	_turret_pitch = -0.14

	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var points := _spawn_points(roster.size())
	var local_id: int = 1
	var is_online: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	if is_online:
		local_id = multiplayer.get_unique_id()
	_local_pid = local_id
	_is_server_sim = (not is_online) or multiplayer.is_server()

	for i in range(roster.size()):
		var entry: Dictionary = roster[i] as Dictionary
		var pid: int = int(entry.get("network_id", i + 1))
		var nick: String = str(entry.get("nickname", "P%d" % (i + 1)))
		var cust_raw = entry.get("customization", [])
		var cust: Array = cust_raw if cust_raw is Array else []
		var pt: Dictionary = points[i % maxi(1, points.size())]
		var is_local_player := (pid == local_id)

		var built: Dictionary = _mp_build_character(i, nick, 180.0, 0.36, cust)
		var actor: Node3D = built["root"]
		actor.position = Vector3(pt["x"], 0.0, pt["z"])
		add_child(actor)

		var carry_node := _build_carry_badge(actor)
		if is_local_player:
			actor.add_to_group("mpm_local_player")
			actor.set_meta("mpm_local_player", true)

		var warn_lbl := Label3D.new()
		warn_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		warn_lbl.no_depth_test = true
		warn_lbl.font_size = 38
		warn_lbl.pixel_size = 0.0085
		warn_lbl.outline_size = 12
		warn_lbl.outline_modulate = Color.BLACK
		warn_lbl.position = Vector3(0.0, 2.58, 0.0)
		warn_lbl.visible = false
		actor.add_child(warn_lbl)

		_actors[pid] = actor
		_scores[pid] = 0
		_meta[pid] = {
			"id": i,
			"nickname": nick,
			"spawn_x": float(pt["x"]),
			"spawn_z": float(pt["z"]),
			"x": float(pt["x"]),
			"z": float(pt["z"]),
			"y": 0.0,
			"net_x": float(pt["x"]),
			"net_y": 0.0,
			"net_z": float(pt["z"]),
			"vy": 0.0,
			"grounded": true,
			"coyote_timer": 0.0,
			"air_move_vel": Vector2.ZERO,
			"spring_cd": 0.0,
			"vx": 0.0,
			"vz": 0.0,
			"alive": true,
			"disconnected": false,
			"dying": false,
			"death_timer": 0.0,
			"has_item": false,
			"steal_grace": 0.0,
			"pendulum_cd": 0.0,
			"riding_coaster": -1,
			"coaster_ammo": 0,
			"cannon_cd": 0.0,
			"bot_fire_delay": 1.2,
			"deliveries": 0,
			"last_delivery_order": 999999,
			"crouching": false,
			"oil_slide": 0.0,
			"boost_timer": 0.0,
			"oil_dir": Vector2(0.0, 1.0),
			"invuln": 0.0,
			"shove_cd": 0.0,
			"shove_anim_t": 0.0,
			"shoved_anim_t": 0.0,
			"stun_timer": 0.0,
			"gadget": GADGET_KEYS[i % GADGET_KEYS.size()],
			"respawns": 0,
			"dir": Vector2.ZERO,
			"visual": built["visual"],
			"tag": built["label"],
			"anim": built["anim"],
			"warn_lbl": warn_lbl,
			"carry_node": carry_node,
			"is_local": is_local_player,
			"is_bot": _is_bot_peer(pid, is_local_player),
			"yaw": 0.0,
			"facing_dir": Vector2(0.0, 1.0),
			"bot_target_bx": _nearest_bridge_x(float(pt["x"])),
			"bot_gadget_timer": randf_range(4.0, 11.0),
			"bot_skill": randf_range(0.48, 0.92),
			"bot_lane_x": clampf(float(pt["x"]) + randf_range(-0.9, 0.9), -_runway_half_w() + 0.9, _runway_half_w() - 0.9),
			"bot_lane_timer": randf_range(1.4, 3.6),
			"bot_react_jitter": randf_range(-0.22, 0.30),
			"bot_jump_cd": 0.0,
		}

	_score_list_sig = ""
	_update_score_list_hud()
	_spawn_airdrop_crates()
	_show_banner("小心悬崖、大摆锤与空投大齿轮！看清红色警示列横向换道，乘过山车可发射炮弹！", Color("#ffcf70"), 4.2)


func player_disconnected(network_id: int) -> void:
	if _meta.has(network_id):
		var m: Dictionary = _meta[network_id]
		m["disconnected"] = true
		var rc: int = int(m.get("riding_coaster", -1))
		if rc >= 0 and rc < _side_coasters.size():
			_side_coasters[rc]["rider_pid"] = -1
			_side_coasters[rc]["state"] = "returning_far"
		m["riding_coaster"] = -1
		m["coaster_ammo"] = 0
		m["has_item"] = false
		if bool(m["alive"]):
			m["alive"] = false
			var tag := m["tag"] as Label3D
			if tag != null:
				tag.visible = false
			var warn_lbl := m["warn_lbl"] as Label3D
			if warn_lbl != null:
				warn_lbl.visible = false
			var carry_node := m.get("carry_node", null) as Node3D
			if carry_node != null:
				carry_node.visible = false
			var actor := _actors.get(network_id) as Node3D
			if actor != null:
				actor.visible = false


# ---------------------------------------------------------------------------
# 主物理帧循环、网络同步与过山车火炮发射
# ---------------------------------------------------------------------------
func _read_local_input(_delta: float) -> Dictionary:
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

	var local_in := Vector2(right_in, fwd_in).limit_length(1.0)
	var move_world := Vector2(-local_in.x, local_in.y)

	var want_jump := false
	var want_crouch := false
	var want_shove := _lmb_shove_queued or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	_lmb_shove_queued = false
	var want_gadget := Input.is_key_pressed(KEY_F) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	return {
		"dir": move_world,
		"jump": want_jump,
		"crouch": want_crouch,
		"shove": want_shove,
		"gadget": want_gadget,
	}


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_client_input(move_x: float, move_z: float, yaw: float, flags: int) -> void:
	if not _is_server_sim or not multiplayer.has_multiplayer_peer():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		return
	var entry: Dictionary = _remote_inputs.get(sender, {})
	entry["dir"] = Vector2(clampf(move_x, -1.0, 1.0), clampf(move_z, -1.0, 1.0)).limit_length(1.0)
	entry["yaw"] = yaw
	entry["jump"] = false
	entry["crouch"] = false
	if (flags & 4) != 0:
		entry["shove"] = true
	if (flags & 8) != 0:
		entry["gadget"] = true
	_remote_inputs[sender] = entry


@rpc("any_peer", "call_remote", "reliable")
func _rpc_fire_cannon(origin: Vector3, aim_dir: Vector3) -> void:
	if not _is_server_sim or not multiplayer.has_multiplayer_peer():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0 or not _meta.has(sender):
		return
	_server_fire_cannon(sender, origin, aim_dir)


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_cannonball(ball_id: int, origin: Vector3, vel: Vector3, owner_pid: int) -> void:
	if _is_server_sim:
		return
	_create_cannonball_visual(ball_id, origin, vel, owner_pid)


@rpc("authority", "call_remote", "reliable")
func _rpc_detonate_cannonball(ball_id: int, bx: float, by: float, bz: float) -> void:
	if _is_server_sim:
		return
	_detonate_cannonball_by_id(ball_id, Vector3(bx, by, bz))


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_gear(obs_id: int, lane_x: float, base_speed: float, bloody: bool) -> void:
	if _is_server_sim:
		return
	_create_gear_obstacle_visual(obs_id, lane_x, base_speed, bloody)


@rpc("authority", "call_remote", "reliable")
func _rpc_destroy_gear(obs_id: int, hit_x: float, hit_z: float) -> void:
	if _is_server_sim:
		return
	_destroy_gear_obstacle(obs_id, true, Vector3(hit_x, GEAR_RADIUS, hit_z))


@rpc("authority", "call_remote", "reliable")
func _rpc_blood_stain(bx: float, bz: float) -> void:
	if _is_server_sim:
		return
	_spawn_blood_stain(bx, bz)


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_dropped_item(drop_id: int, dx: float, dz: float) -> void:
	if _is_server_sim:
		return
	_create_dropped_item_visual(drop_id, dx, dz)


@rpc("authority", "call_remote", "reliable")
func _rpc_remove_dropped_item(drop_id: int) -> void:
	if _is_server_sim:
		return
	_remove_dropped_item_by_id(drop_id)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_state(elapsed: float, time_left: float, countdown: float, pedestal_avail: bool, pedestal_cd: float, coasters_state: Array, players_state: Dictionary) -> void:
	if _is_server_sim:
		return
	_elapsed = elapsed
	_time_left = time_left
	_countdown = countdown
	_pedestal_available = pedestal_avail
	_pedestal_cd = maxf(0.0, pedestal_cd)

	for ci in range(mini(coasters_state.size(), _side_coasters.size())):
		var cst: Array = coasters_state[ci] as Array
		if cst.size() >= 3:
			_side_coasters[ci]["z"] = float(cst[0])
			_side_coasters[ci]["state"] = str(cst[1])
			_side_coasters[ci]["rider_pid"] = int(cst[2])
			var cnode := _side_coasters[ci]["node"] as Node3D
			if is_instance_valid(cnode):
				cnode.position.z = float(cst[0])

	for pid_raw in players_state.keys():
		var pid: int = int(pid_raw)
		if not _meta.has(pid):
			continue
		var st_raw = players_state[pid_raw]
		if not (st_raw is Array) or (st_raw as Array).size() < 23:
			continue
		var st: Array = st_raw as Array
		var m: Dictionary = _meta[pid]
		var prev_dying: bool = bool(m.get("dying", false))
		var prev_has_item: bool = bool(m.get("has_item", false))
		var prev_riding: int = int(m.get("riding_coaster", -1))
		var prev_deliveries: int = int(m.get("deliveries", 0))

		m["net_x"] = float(st[0])
		m["net_y"] = float(st[1])
		m["net_z"] = float(st[2])
		m["vx"] = float(st[3])
		m["vz"] = float(st[4])
		if Vector3(float(m["x"]) - float(st[0]), float(m["y"]) - float(st[1]), float(m["z"]) - float(st[2])).length_squared() > 6.25:
			m["x"] = float(st[0])
			m["y"] = float(st[1])
			m["z"] = float(st[2])
		m["yaw"] = float(st[5])
		m["facing_dir"] = Vector2(sin(float(st[5])), cos(float(st[5])))
		m["crouching"] = bool(st[6])
		m["invuln"] = float(st[7])
		m["shove_cd"] = float(st[8])
		m["alive"] = bool(st[9])
		m["dying"] = bool(st[10])
		m["respawns"] = int(st[11])
		m["gadget"] = str(st[12])
		m["grounded"] = bool(st[13])
		m["has_item"] = bool(st[16])
		m["riding_coaster"] = int(st[17])
		m["deliveries"] = int(st[18])
		m["last_delivery_order"] = int(st[19])
		m["shove_anim_t"] = maxf(float(m.get("shove_anim_t", 0.0)), float(st[20]))
		m["shoved_anim_t"] = maxf(float(m.get("shoved_anim_t", 0.0)), float(st[21]))
		m["cannon_cd"] = float(st[22])
		m["coaster_ammo"] = 1 if float(st[22]) <= 0.0 else 0

		if not bool(m.get("is_local", false)):
			m["dir"] = Vector2(float(st[14]), float(st[15]))
		else:
			if int(m["riding_coaster"]) >= 0 and prev_riding < 0:
				_enter_turret_mode()
				_show_banner("已坐上过山车！移动鼠标瞄准跑道，左键发射唯一 1 枚炮弹！", Color("#7affb4"), 3.2)
			elif int(m["riding_coaster"]) < 0 and prev_riding >= 0:
				_exit_turret_mode()
			if bool(m["dying"]) and not prev_dying:
				_shake_trauma = maxf(_shake_trauma, 0.45)
				_show_banner("被激光击中倒地！即将返回起点复活...", Color("#ff5555"), 1.6)
			if int(m["deliveries"]) > prev_deliveries:
				_show_banner("成功乘过山车返回起点！累计完成 %d 趟，继续前进！" % int(m["deliveries"]), Color("#6effa8"), 2.8)
			elif bool(m["has_item"]) and not prev_has_item:
				_show_banner("拿到三角障碍头盔！快坐上左右两侧悬崖过山车！", Color("#ffcf70"), 2.6)
			elif prev_has_item and not bool(m["has_item"]) and int(m["deliveries"]) == prev_deliveries and not bool(m["dying"]):
				_shake_trauma = maxf(_shake_trauma, 0.36)
				_show_banner("头盔被对手推搡抢走了！快抢回来！", Color("#ff8844"), 2.2)
		if not bool(m["alive"]):
			var actor := _actors.get(pid) as Node3D
			if actor != null:
				actor.visible = false


@rpc("authority", "call_remote", "reliable")
func _rpc_round_end() -> void:
	if _is_server_sim or _ended:
		return
	_ended = true
	_active = false
	_exit_turret_mode()


func _broadcast_state_snapshot() -> void:
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	var coasters_state: Array = []
	for c in _side_coasters:
		coasters_state.append([float(c["z"]), str(c["state"]), int(c["rider_pid"])])

	var players_state: Dictionary = {}
	for pid in _meta:
		var m: Dictionary = _meta[pid]
		var d: Vector2 = m.get("dir", Vector2.ZERO)
		var yaw: float = float(m.get("yaw", 0.0))
		players_state[int(pid)] = [
			float(m["x"]),
			float(m["y"]),
			float(m["z"]),
			float(m["vx"]),
			float(m["vz"]),
			yaw,
			bool(m.get("crouching", false)),
			float(m["invuln"]),
			float(m["shove_cd"]),
			bool(m["alive"]),
			bool(m.get("dying", false)),
			int(m["respawns"]),
			str(m.get("gadget", "")),
			bool(m["grounded"]),
			d.x,
			d.y,
			bool(m.get("has_item", false)),
			int(m.get("riding_coaster", -1)),
			int(m.get("deliveries", 0)),
			int(m.get("last_delivery_order", 999999)),
			float(m.get("shove_anim_t", 0.0)),
			float(m.get("shoved_anim_t", 0.0)),
			float(m.get("cannon_cd", 0.0)),
		]
	_rpc_sync_state.rpc(_elapsed, _time_left, _countdown, _pedestal_available, _pedestal_cd, coasters_state, players_state)


func _enter_turret_mode() -> void:
	_turret_yaw_off = 0.0
	_turret_pitch = -0.14
	_lmb_fire_queued = false
	if _crosshair_root != null:
		_crosshair_root.visible = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_turret_mode() -> void:
	_lmb_fire_queued = false
	if _crosshair_root != null:
		_crosshair_root.visible = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _local_turret_aim_dir(coaster_idx: int) -> Vector3:
	var base_yaw: float = PI * 0.5 if coaster_idx == 0 else -PI * 0.5
	var yaw: float = base_yaw + _turret_yaw_off
	var cp: float = cos(_turret_pitch)
	return Vector3(sin(yaw) * cp, sin(_turret_pitch), cos(yaw) * cp).normalized()


func _try_local_fire_cannon() -> void:
	if not _lmb_fire_queued:
		return
	_lmb_fire_queued = false
	if not _meta.has(_local_pid):
		return
	var lm: Dictionary = _meta[_local_pid]
	var rc: int = int(lm.get("riding_coaster", -1))
	if rc < 0 or rc >= _side_coasters.size() or float(lm.get("cannon_cd", 0.0)) > 0.0:
		return
	var aim: Vector3 = _local_turret_aim_dir(rc)
	var c: Dictionary = _side_coasters[rc]
	var origin := Vector3(float(c["x"]) + float(c["facing_inward"]) * 0.42, 1.12, float(c["z"])) + aim * 1.05
	if _is_server_sim:
		_server_fire_cannon(_local_pid, origin, aim)
	elif is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		lm["cannon_cd"] = CANNON_COOLDOWN
		lm["coaster_ammo"] = 0
		_rpc_fire_cannon.rpc_id(1, origin, aim)
		_shake_trauma = maxf(_shake_trauma, 0.25)
		if _sfx_shove != null:
			_sfx_shove.play()


func _server_fire_cannon(pid: int, origin: Vector3, aim_dir: Vector3) -> void:
	if not _meta.has(pid):
		return
	var m: Dictionary = _meta[pid]
	var rc: int = int(m.get("riding_coaster", -1))
	if rc < 0 or float(m.get("cannon_cd", 0.0)) > 0.0:
		return
	m["cannon_cd"] = CANNON_COOLDOWN
	m["coaster_ammo"] = 0
	var dir_n: Vector3 = aim_dir.normalized() if aim_dir.length_squared() > 0.01 else Vector3(1.0 if rc == 0 else -1.0, -0.1, 0.0).normalized()
	var vel: Vector3 = dir_n * CANNON_SPEED
	_cannon_seq += 1
	_create_cannonball_visual(_cannon_seq, origin, vel, pid)
	if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_cannonball.rpc(_cannon_seq, origin, vel, pid)
	if bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.25)
		_show_banner("炮弹已发射！(本趟剩余 0/1 发)", Color("#ffe066"), 1.8)
		if _sfx_shove != null:
			_sfx_shove.play()


func _build_detailed_cannonball_parts(parent: Node3D, scale_mult: float = 1.0) -> Dictionary:
	if not _mat_cache.has("cannonball_iron"):
		_mat_cache["cannonball_iron"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.20, 0.21, 0.23), 0.42, 0.88, Vector3(0.85, 0.85, 0.85))
		_mat_cache["cannonball_band"] = _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.36, 0.24, 0.17), 0.56, 0.78, Vector3(0.75, 0.75, 0.75))
		_mat_cache["cannonball_hazard"] = _pbr_mat(Color(0.82, 0.56, 0.12), 0.62, 0.22, 733, 0.14, 4.0)
		_mat_cache["cannonball_brass"] = _pbr_mat(Color(0.66, 0.50, 0.22), 0.30, 0.88, 0, 0.08, 1.0)
		_mat_cache["cannonball_fuse"] = _pbr_mat(Color(0.34, 0.26, 0.17), 0.92, 0.04, 0, 0.1, 1.0)
		_mat_cache["cannonball_ember"] = _pbr_mat(Color(1.0, 0.92, 0.72), 0.10, 0.0, 0, 0.1, 1.0, Color(1.0, 0.55, 0.14), 4.5)

	var holder := Node3D.new()
	holder.scale = Vector3(scale_mult, scale_mult, scale_mult)
	parent.add_child(holder)

	# 主体：带官方暗金属纹理的铸铁破片弹体
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.34
	sm.height = 0.68
	sm.radial_segments = 28
	sm.rings = 16
	core.mesh = sm
	core.material_override = _mat_cache["cannonball_iron"]
	holder.add_child(core)

	# 锈铁赤道箍环 + 剥落工业警示黄窄环
	var band := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.318
	tm.outer_radius = 0.358
	tm.rings = 24
	tm.ring_segments = 10
	band.mesh = tm
	band.material_override = _mat_cache["cannonball_band"]
	holder.add_child(band)

	var h_ring := _cyl(holder, 0.344, 0.344, 0.055, Vector3(0.0, 0.11, 0.0), _mat_cache["cannonball_hazard"], "", 24)
	h_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 箍环四周 8 颗重钢铆钉
	var rivet_mesh := SphereMesh.new()
	rivet_mesh.radius = 0.026
	rivet_mesh.height = 0.052
	rivet_mesh.radial_segments = 8
	rivet_mesh.rings = 5
	for ri in range(8):
		var ang: float = float(ri) * TAU / 8.0
		var rv := MeshInstance3D.new()
		rv.mesh = rivet_mesh
		rv.material_override = _mat_cache["cannonball_band"]
		rv.position = Vector3(cos(ang) * 0.350, 0.0, sin(ang) * 0.350)
		holder.add_child(rv)

	# 顶部引信底座（阶梯暗铁座 + 黄铜螺纹塞）
	_cyl(holder, 0.115, 0.140, 0.055, Vector3(0.0, 0.320, 0.0), _mat_cache["cannonball_band"], "", 16)
	_cyl(holder, 0.078, 0.090, 0.068, Vector3(0.0, 0.362, 0.0), _mat_cache["cannonball_brass"], "", 16)

	# 弯曲麻绳引信（3 段折线）
	var f1 := _cyl(holder, 0.017, 0.020, 0.105, Vector3(0.018, 0.430, 0.0), _mat_cache["cannonball_fuse"], "", 8)
	f1.rotation_degrees = Vector3(0.0, 0.0, -18.0)
	var f2 := _cyl(holder, 0.016, 0.018, 0.095, Vector3(0.068, 0.492, 0.018), _mat_cache["cannonball_fuse"], "", 8)
	f2.rotation_degrees = Vector3(12.0, 0.0, -48.0)
	var f3 := _cyl(holder, 0.014, 0.016, 0.080, Vector3(0.125, 0.512, 0.038), _mat_cache["cannonball_fuse"], "", 8)
	f3.rotation_degrees = Vector3(18.0, 0.0, -78.0)

	# 微小灼热引信尖端（不再使用大纯黄球，火星粒子从该挂载点实时喷射）
	var fuse_tip := Node3D.new()
	fuse_tip.name = "FuseTip"
	fuse_tip.position = Vector3(0.162, 0.515, 0.048)
	holder.add_child(fuse_tip)

	var ember := MeshInstance3D.new()
	var em_m := SphereMesh.new()
	em_m.radius = 0.018
	em_m.height = 0.036
	em_m.radial_segments = 8
	em_m.rings = 5
	ember.mesh = em_m
	ember.material_override = _mat_cache["cannonball_ember"]
	fuse_tip.add_child(ember)

	# 引信火点已自带高自发光，不再为每颗炮弹叠加动态 OmniLight3D 以防多人炮战掉帧

	return {"holder": holder, "ember": ember, "fuse_tip": fuse_tip}


func _create_cannonball_visual(ball_id: int, origin: Vector3, vel: Vector3, owner_pid: int) -> void:
	if _fx_root == null:
		return
	var ball_root := Node3D.new()
	ball_root.name = "Cannonball_%d" % ball_id
	ball_root.position = origin
	_fx_root.add_child(ball_root)

	var spin_node := Node3D.new()
	ball_root.add_child(spin_node)
	var parts: Dictionary = _build_detailed_cannonball_parts(spin_node, 1.0)

	# 飞行中的动态贴地圆影，让跑道上的玩家能直观预判炸弹落点
	var shadow := _make_soft_shadow_quad(1.15)
	shadow.position = Vector3(origin.x, 0.022, origin.z)
	shadow.visible = _pos_has_ground(origin.x, origin.z)
	_fx_root.add_child(shadow)

	# 出膛瞬间反馈：瞬态暖橙炮口火光 + 扩散硝烟 + 短火星
	var shot_dir: Vector3 = vel.normalized() if vel.length_squared() > 0.01 else Vector3(0.0, 0.2, -1.0)
	_spawn_flash_light(origin, Color(1.0, 0.62, 0.22), 4.2, 5.5, 0.09)
	_spawn_gear_sparks(origin, shot_dir, 12, 5.5, 13.5, 1.25)
	for _si in range(3):
		_spawn_soft_puff(origin + shot_dir * 0.25, shot_dir * randf_range(1.2, 2.8) + Vector3(randf_range(-0.8, 0.8), randf_range(0.4, 1.4), randf_range(-0.8, 0.8)), 0.34, 1.05, Color(0.24, 0.22, 0.21, 0.58), randf_range(0.32, 0.52))

	_cannonballs.append({
		"id": ball_id,
		"node": ball_root,
		"spin": spin_node,
		"ember": parts["ember"],
		"fuse_tip": parts["fuse_tip"],
		"shadow": shadow,
		"spark_acc": 0.0,
		"smoke_acc": 0.0,
		"pos": origin,
		"vel": vel,
		"owner": owner_pid,
		"life": 6.5,
	})


func _detonate_cannonball_by_id(ball_id: int, blast_pos: Vector3) -> void:
	for i in range(_cannonballs.size() - 1, -1, -1):
		var b: Dictionary = _cannonballs[i]
		if int(b["id"]) == ball_id:
			var node := b.get("node", null) as Node3D
			var sh := b.get("shadow", null) as Node3D
			if is_instance_valid(node):
				node.queue_free()
			if is_instance_valid(sh):
				sh.queue_free()
			_cannonballs.remove_at(i)
			break
	_spawn_bomb_explosion_fx(blast_pos)


func _spawn_bomb_explosion_fx(pos: Vector3) -> void:
	if _fx_root == null:
		return
	_spawn_flash_light(pos + Vector3(0.0, 0.45, 0.0), Color(1.0, 0.58, 0.18), 6.2, 8.5, 0.16)
	_spawn_blast_wave(pos + Vector3(0.0, 0.25, 0.0), 0.35, 2.35, 0.24)
	_spawn_gear_sparks(pos + Vector3(0.0, 0.22, 0.0), Vector3(0.0, 0.72, 0.0), 32, 6.0, 16.0, 1.5)
	for _i in range(5):
		var sv := Vector3(randf_range(-2.6, 2.6), randf_range(1.4, 3.8), randf_range(-2.6, 2.6))
		var dark_t: float = randf_range(0.10, 0.22)
		_spawn_soft_puff(pos + Vector3(randf_range(-0.25, 0.25), 0.2, randf_range(-0.25, 0.25)), sv, 0.45, 1.65, Color(dark_t, dark_t * 0.94, dark_t * 0.90, 0.72), randf_range(0.55, 0.92))
	if _pos_has_ground(pos.x, pos.z):
		_spawn_scorch_mark(pos.x, pos.z)
	_play_gear_sfx()


func _pos_has_ground(px: float, pz: float) -> bool:
	var deck_half: float = _coaster_x_abs() + 0.95
	var rw_half: float = _runway_half_w()
	if pz < 0.0 or pz > TRACK_DEPTH:
		return false
	if pz <= 6.2 or pz >= ZONE_C_END:
		return absf(px) <= deck_half
	if pz < ZONE_B_END:
		return absf(px) <= rw_half
	for blk in _bridge_blocks:
		if absf(px) <= float(blk["half_w"]) and absf(pz - float(blk["z"])) <= float(blk["half_l"]) + 0.06:
			return true
	return false


func _step_cannonballs(delta: float, check_hits: bool) -> void:
	var ball_r := 0.28
	var wall_x_limit: float = _coaster_x_abs() + 0.72
	for i in range(_cannonballs.size() - 1, -1, -1):
		var b: Dictionary = _cannonballs[i]
		b["life"] = float(b["life"]) - delta
		var prev_pos: Vector3 = b["pos"] as Vector3
		var vel: Vector3 = b["vel"]
		vel.y += CANNON_GRAVITY * delta
		var pos: Vector3 = prev_pos + vel * delta

		# 撞到两侧固定混凝土外墙时反弹，并带出摩擦火花
		if absf(pos.x) > wall_x_limit and pos.y > -2.0:
			pos.x = clampf(pos.x, -wall_x_limit, wall_x_limit)
			vel.x = -vel.x * 0.45
			_spawn_gear_sparks(pos, Vector3(-signf(pos.x), 0.4, 0.0), 8, 4.0, 9.0, 1.1)

		# 真实落地弹跳、地面滚动摩擦与灰尘火星反馈
		var over_ground: bool = _pos_has_ground(pos.x, pos.z)
		if over_ground and prev_pos.y >= ball_r - 0.18 and pos.y <= ball_r:
			pos.y = ball_r
			if vel.y < -1.8:
				_spawn_gear_sparks(Vector3(pos.x, 0.05, pos.z), Vector3(0.0, 0.65, 0.0), 8, 3.8, 8.5, 1.15)
				for _di in range(2):
					_spawn_soft_puff(Vector3(pos.x, 0.08, pos.z), Vector3(randf_range(-1.4, 1.4), randf_range(0.5, 1.3), randf_range(-1.4, 1.4)), 0.26, 0.82, Color(0.42, 0.39, 0.35, 0.44), 0.36)
				vel.y = -vel.y * 0.42
				vel.x *= 0.78
				vel.z *= 0.78
			else:
				vel.y = 0.0
				vel.x = lerpf(vel.x, 0.0, clampf(delta * 1.95, 0.0, 1.0))
				vel.z = lerpf(vel.z, 0.0, clampf(delta * 1.95, 0.0, 1.0))
				if Vector2(vel.x, vel.z).length() < 0.18:
					vel.x = 0.0
					vel.z = 0.0
				for blk in _bridge_blocks:
					if absf(pos.z - float(blk["z"])) <= float(blk["half_l"]) + 0.06:
						pos.x += float(blk.get("push_dir", 0.0)) * CONVEYOR_DRIFT_SPEED * 0.65 * delta
						break

		b["vel"] = vel
		b["pos"] = pos
		var node := b["node"] as Node3D
		if is_instance_valid(node):
			node.position = pos
		var spin_node := b.get("spin", null) as Node3D
		if is_instance_valid(spin_node):
			var h_spd: float = Vector2(vel.x, vel.z).length()
			if h_spd > 0.15:
				spin_node.rotate_x(delta * h_spd * 1.25)
				spin_node.rotate_z(delta * h_spd * 0.65)
		var ember := b.get("ember", null) as Node3D
		if is_instance_valid(ember):
			var pulse: float = 0.85 + 0.30 * absf(sin(float(b["life"]) * 38.0))
			ember.scale = Vector3(pulse, pulse, pulse)

		# 更新贴地动态圆影（随离地高度缩放并衰减）
		var sh := b.get("shadow", null) as MeshInstance3D
		if is_instance_valid(sh):
			if over_ground and pos.y >= -0.1:
				sh.visible = true
				sh.position = Vector3(pos.x, 0.024, pos.z)
				var h_fac: float = clampf((pos.y - ball_r) / 6.5, 0.0, 1.0)
				var sc_sh: float = lerpf(0.75, 1.55, h_fac)
				sh.scale = Vector3(sc_sh, 1.0, sc_sh)
				var smat := sh.material_override as ShaderMaterial
				if smat != null:
					smat.set_shader_parameter("u_alpha", lerpf(0.58, 0.16, h_fac))
			else:
				sh.visible = false

		# 引信滋滋火星流 + 淡灰细烟尾迹
		var fuse_tip := b.get("fuse_tip", null) as Node3D
		var tip_pos: Vector3 = fuse_tip.global_position if is_instance_valid(fuse_tip) else (pos + Vector3(0.0, 0.35, 0.0))
		b["spark_acc"] = float(b.get("spark_acc", 0.0)) + delta * 18.0
		if float(b["spark_acc"]) >= 1.0:
			b["spark_acc"] = 0.0
			_spawn_gear_sparks(tip_pos, Vector3(randf_range(-0.4, 0.4), 0.9, randf_range(-0.4, 0.4)), 2, 2.2, 5.2, 1.05)
		b["smoke_acc"] = float(b.get("smoke_acc", 0.0)) + delta * 9.0
		if float(b["smoke_acc"]) >= 1.0:
			b["smoke_acc"] = 0.0
			_spawn_soft_puff(tip_pos, Vector3(randf_range(-0.35, 0.35), randf_range(0.7, 1.3), randf_range(-0.35, 0.35)), 0.16, 0.56, Color(0.28, 0.27, 0.26, 0.38), 0.34)

		var fell_out: bool = pos.y < -12.0
		var timed_out: bool = float(b["life"]) <= 0.0
		var hit_explode: bool = false
		var ball_speed: float = vel.length()
		if check_hits and not fell_out and not timed_out and ball_speed > 1.2:
			var owner_pid: int = int(b["owner"])
			for pid in _meta:
				if pid == owner_pid:
					continue
				var om: Dictionary = _meta[pid]
				if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0:
					continue
				var p3 := Vector3(float(om["x"]), float(om["y"]) + 0.9, float(om["z"]))
				if pos.distance_to(p3) <= CANNON_HIT_RADIUS:
					var push_xz := Vector2(vel.x, vel.z)
					if push_xz.length_squared() < 0.01:
						push_xz = Vector2(0.0, -1.0)
					else:
						push_xz = push_xz.normalized()
					var kb_scale: float = clampf(ball_speed / CANNON_SPEED, 0.65, 1.15)
					om["vx"] = float(om["vx"]) + push_xz.x * CANNON_KNOCKBACK * kb_scale
					om["vz"] = float(om["vz"]) + push_xz.y * CANNON_KNOCKBACK * kb_scale
					om["shoved_anim_t"] = 0.48
					if bool(om.get("has_item", false)):
						_drop_player_item(om)
					if bool(om["is_local"]):
						_shake_trauma = maxf(_shake_trauma, 0.48)
						_show_banner("被过山车炸弹击中，震飞击退！", Color("#ff8844"), 2.0)
					hit_explode = true
					break

		if hit_explode or (timed_out and not fell_out):
			var bid: int = int(b["id"])
			if is_instance_valid(node):
				node.queue_free()
			if is_instance_valid(sh):
				sh.queue_free()
			_cannonballs.remove_at(i)
			_spawn_bomb_explosion_fx(pos)
			if check_hits and _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_detonate_cannonball.rpc(bid, pos.x, pos.y, pos.z)
		elif fell_out:
			if is_instance_valid(node):
				node.queue_free()
			if is_instance_valid(sh):
				sh.queue_free()
			_cannonballs.remove_at(i)


func _physics_process(delta: float) -> void:
	if _lava_mat != null:
		_lava_mat.set_shader_parameter("u_time", _elapsed)

	_update_hud(delta)
	_step_fx(delta)

	if not _active or _ended:
		return
	if _countdown > 0.0:
		_countdown -= delta
		for pid in _meta:
			_update_visual(pid, delta)
		_update_tp_camera(delta)
		return

	if _is_local_riding():
		_try_local_fire_cannon()

	if not _is_server_sim:
		var loc_in: Dictionary = _read_local_input(delta)
		if not _is_local_riding():
			var action_bits: int = (
				(1 if bool(loc_in["jump"]) else 0)
				| (2 if bool(loc_in["crouch"]) else 0)
				| (4 if bool(loc_in["shove"]) else 0)
				| (8 if bool(loc_in["gadget"]) else 0)
			)
			var newly_pressed: int = action_bits & ~_prev_action_bits
			_prev_action_bits = action_bits
			if (newly_pressed & 1) != 0:
				_pending_jump = true
			if (newly_pressed & 4) != 0:
				_pending_shove = true
				if _meta.has(_local_pid) and float(_meta[_local_pid].get("shove_cd", 0.0)) <= 0.0 and not bool(_meta[_local_pid].get("dying", false)):
					_meta[_local_pid]["shove_anim_t"] = 0.36
			if (newly_pressed & 8) != 0:
				_pending_gadget = true
			var move_v: Vector2 = loc_in["dir"]
			if _meta.has(_local_pid):
				_meta[_local_pid]["dir"] = move_v
			_input_send_accum += delta
			var has_new_action: bool = _pending_jump or _pending_shove or _pending_gadget
			var base_inp: float = 0.033 if _meta.size() <= 8 else (0.045 if _meta.size() <= 12 else 0.050)
			var inp_iv: float = _get_mpgm_interval("get_input_interval", base_inp)
			if has_new_action or _input_send_accum >= inp_iv:
				_input_send_accum = 0.0
				var flags: int = (
					(1 if (_pending_jump or bool(loc_in["jump"])) else 0)
					| (2 if bool(loc_in["crouch"]) else 0)
					| (4 if (_pending_shove or bool(loc_in["shove"])) else 0)
					| (8 if (_pending_gadget or bool(loc_in["gadget"])) else 0)
				)
				_pending_jump = false
				_pending_shove = false
				_pending_gadget = false
				if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
					var cur_yaw: float = float(_meta[_local_pid].get("yaw", 0.0)) if _meta.has(_local_pid) else 0.0
					_rpc_client_input.rpc_id(1, move_v.x, move_v.y, cur_yaw, flags)
		if _meta.has(_local_pid):
			var lm_cd: float = maxf(0.0, float(_meta[_local_pid].get("cannon_cd", 0.0)) - delta)
			_meta[_local_pid]["cannon_cd"] = lm_cd
			_meta[_local_pid]["coaster_ammo"] = 1 if lm_cd <= 0.0 else 0
		_step_pendulums(delta)
		_step_boost_pads(delta, false)
		_step_boxing_springs(delta, false)
		_step_dropped_items(delta, false)
		if not _pedestal_available:
			_pedestal_cd = maxf(0.0, _pedestal_cd - delta)
		_advance_obstacles(delta)
		_step_gear_sparks(delta)
		_step_cannonballs(delta, false)
		var lerp_t: float = clampf(delta * 18.0, 0.0, 1.0)
		for pid in _meta:
			var pm: Dictionary = _meta[pid]
			var nx: float = float(pm.get("net_x", pm["x"])) + float(pm.get("vx", 0.0)) * delta * 0.35
			var ny: float = float(pm.get("net_y", pm["y"]))
			var nz: float = float(pm.get("net_z", pm["z"])) + float(pm.get("vz", 0.0)) * delta * 0.35
			pm["x"] = lerpf(float(pm["x"]), nx, lerp_t)
			pm["y"] = lerpf(float(pm["y"]), ny, lerp_t)
			pm["z"] = lerpf(float(pm["z"]), nz, lerp_t)
			_update_visual(pid, delta)
		_update_tp_camera(delta)
		return

	_elapsed += delta
	_time_left = maxf(0.0, ROUND_TIME - _elapsed)

	_airdrop_timer -= delta
	if _airdrop_timer <= 0.0:
		_airdrop_timer = 14.0
		_spawn_airdrop_crates()

	_step_pendulums(delta)
	_step_boost_pads(delta, true)
	_step_boxing_springs(delta, true)
	_step_dropped_items(delta, true)
	_step_obstacles(delta)
	_step_gear_sparks(delta)
	_step_side_coasters(delta)
	_step_cannonballs(delta, true)
	_step_pedestal_refresh(delta)
	_step_players(delta)
	_step_gadgets(delta)
	_check_obstacle_hits()
	_check_end()

	if not _ended and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_sync_send_accum += delta
		var base_snap: float = 0.05 if _meta.size() <= 8 else 0.066
		var snap_iv: float = _get_mpgm_interval("get_snapshot_interval", base_snap)
		if _sync_send_accum >= snap_iv:
			_sync_send_accum = 0.0
			_broadcast_state_snapshot()


static func _get_mpgm_interval(method_name: String, fallback: float) -> float:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary:
			var fn = (mp as Dictionary).get(method_name, null)
			if fn is Callable and (fn as Callable).is_valid():
				return float((fn as Callable).call(fallback))
	return fallback


# ---------------------------------------------------------------------------
# 左右双过山车运行逻辑 & 祭坛等待期不刷新机制
# ---------------------------------------------------------------------------
func _any_coaster_busy() -> bool:
	for c in _side_coasters:
		if str(c["state"]) != "idle_far":
			return true
	return false


func _free_coaster_count() -> int:
	var n := 0
	for c in _side_coasters:
		if str(c["state"]) == "idle_far":
			n += 1
	return n


func _waiting_carriers_count() -> int:
	var n := 0
	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if bool(m["alive"]) and bool(m.get("has_item", false)) and int(m.get("riding_coaster", -1)) < 0:
			n += 1
	return n


func _step_pedestal_refresh(delta: float) -> void:
	if not _pedestal_available:
		_pedestal_cd = maxf(0.0, _pedestal_cd - delta)
		if _pedestal_cd <= 0.0:
			_pedestal_available = true
			_pedestal_cd = 0.0


func _step_side_coasters(delta: float) -> void:
	for i in range(_side_coasters.size()):
		var c: Dictionary = _side_coasters[i]
		var st: String = str(c["state"])
		var cz: float = float(c["z"])

		if st == "riding_back":
			cz = maxf(COASTER_START_Z, cz - COASTER_RIDE_SPEED * delta)
			c["z"] = cz
			var rpid: int = int(c["rider_pid"])
			if _meta.has(rpid) and bool(_meta[rpid]["alive"]):
				var rm: Dictionary = _meta[rpid]
				rm["x"] = float(c["x"])
				rm["z"] = cz
				rm["y"] = 0.38
				rm["vx"] = 0.0
				rm["vz"] = 0.0
				rm["vy"] = 0.0
				rm["grounded"] = true
				rm["crouching"] = false
				rm["dir"] = Vector2(0.0, -1.0)
				var cur_ccd: float = maxf(0.0, float(rm.get("cannon_cd", 0.0)) - delta)
				rm["cannon_cd"] = cur_ccd
				rm["coaster_ammo"] = 1 if cur_ccd <= 0.0 else 0
				# 人机乘过山车时瞄准跑道上的对手开炮（发射后隔 2 秒可再次发射）
				if bool(rm.get("is_bot", false)) and cur_ccd <= 0.0:
					rm["bot_fire_delay"] = float(rm.get("bot_fire_delay", 0.8)) - delta
					if float(rm["bot_fire_delay"]) <= 0.0:
						for opid in _meta:
							if opid == rpid:
								continue
							var om: Dictionary = _meta[opid]
							if bool(om["alive"]) and not bool(om.get("dying", false)) and int(om.get("riding_coaster", -1)) < 0:
								var origin := Vector3(float(c["x"]) + float(c["facing_inward"]) * 0.65, 1.05, cz)
								var target_p := Vector3(float(om["x"]), float(om["y"]) + 0.9, float(om["z"]))
								if origin.distance_to(target_p) <= 18.0:
									_server_fire_cannon(rpid, origin, (target_p - origin).normalized())
									rm["bot_fire_delay"] = randf_range(0.35, 0.95)
									break
			if cz <= COASTER_START_Z + 0.05:
				if _meta.has(rpid) and bool(_meta[rpid]["alive"]):
					_complete_coaster_trip(rpid, i)
				c["rider_pid"] = -1
				c["state"] = "returning_far"

		elif st == "returning_far":
			cz = minf(COASTER_BOARD_Z, cz + COASTER_RETURN_SPEED * delta)
			c["z"] = cz
			if cz >= COASTER_BOARD_Z - 0.05:
				c["z"] = COASTER_BOARD_Z
				c["state"] = "idle_far"

		var cnode := c["node"] as Node3D
		if is_instance_valid(cnode):
			cnode.position.z = float(c["z"])


func _complete_coaster_trip(pid: int, coaster_idx: int) -> void:
	if not _meta.has(pid):
		return
	var m: Dictionary = _meta[pid]
	_delivery_seq += 1
	m["deliveries"] = int(m.get("deliveries", 0)) + 1
	m["last_delivery_order"] = _delivery_seq
	m["has_item"] = false
	m["riding_coaster"] = -1
	m["coaster_ammo"] = 0
	m["cannon_cd"] = 0.0
	m["facing_dir"] = Vector2(0.0, 1.0)
	m["yaw"] = 0.0
	m["invuln"] = 1.2
	# 下车放到起点中央大平台，玩家可继续往前冲下一趟
	var side_sign: float = -1.0 if coaster_idx == 0 else 1.0
	m["x"] = side_sign * (_runway_half_w() - 0.9)
	m["z"] = COASTER_START_Z + 0.8
	m["y"] = 0.0
	m["vy"] = 0.0
	m["vx"] = 0.0
	m["vz"] = 0.0
	m["grounded"] = true
	m["coyote_timer"] = 0.0
	m["air_move_vel"] = Vector2.ZERO
	m["spring_cd"] = 0.0
	if bool(m["is_local"]):
		_exit_turret_mode()
		_show_banner("成功乘过山车回到起点！累计完成 %d 趟，继续前进！" % int(m["deliveries"]), Color("#6effa8"), 2.8)


func _update_score_list_hud() -> void:
	if _score_list_panel == null or _score_list_vbox == null:
		return
	var pids: Array = _meta.keys()
	if pids.is_empty():
		_score_list_panel.visible = false
		return

	# 零 Lambda 插入排序：按得分降序 -> 达成顺序升序 -> 初始编号升序（平分时顺序稳定不闪烁）
	var ordered: Array = []
	for pid in pids:
		ordered.append(pid)
	for i in range(1, ordered.size()):
		var key_pid = ordered[i]
		var km: Dictionary = _meta[key_pid]
		var kd: int = int(km.get("deliveries", 0))
		var ko: int = int(km.get("last_delivery_order", 999999))
		var ki: int = int(km.get("id", 0))
		var j: int = i - 1
		while j >= 0:
			var jm: Dictionary = _meta[ordered[j]]
			var jd: int = int(jm.get("deliveries", 0))
			var jo: int = int(jm.get("last_delivery_order", 999999))
			var ji: int = int(jm.get("id", 0))
			var should_swap := false
			if kd != jd:
				should_swap = kd > jd
			elif ko != jo:
				should_swap = ko < jo
			else:
				should_swap = ki < ji
			if should_swap:
				ordered[j + 1] = ordered[j]
				j -= 1
			else:
				break
		ordered[j + 1] = key_pid

	# 仅当排名、分数或离线状态变化时才更新 UI 文本，避免每帧重排字体
	var sig := ""
	for pid in ordered:
		var m: Dictionary = _meta[pid]
		sig += "%d:%d:%d|" % [int(pid), int(m.get("deliveries", 0)), 1 if bool(m.get("disconnected", false)) else 0]
	if sig == _score_list_sig and _score_list_panel.visible:
		return
	_score_list_sig = sig
	_score_list_panel.visible = true

	while _score_list_rows.size() < ordered.size():
		var row_hbox := HBoxContainer.new()
		row_hbox.add_theme_constant_override("separation", 8)
		row_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var name_lbl := Label.new()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.custom_minimum_size = Vector2(118.0, 0.0)
		name_lbl.clip_text = true
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.07, 0.94))
		name_lbl.add_theme_constant_override("outline_size", 3)
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_hbox.add_child(name_lbl)

		var pts_lbl := Label.new()
		pts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pts_lbl.custom_minimum_size = Vector2(36.0, 0.0)
		pts_lbl.add_theme_font_size_override("font_size", 13)
		pts_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.07, 0.94))
		pts_lbl.add_theme_constant_override("outline_size", 3)
		pts_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_hbox.add_child(pts_lbl)

		_score_list_vbox.add_child(row_hbox)
		_score_list_rows.append({"row": row_hbox, "name": name_lbl, "pts": pts_lbl})

	for idx in range(_score_list_rows.size()):
		var entry: Dictionary = _score_list_rows[idx] as Dictionary
		var row_hbox := entry["row"] as HBoxContainer
		if idx >= ordered.size():
			row_hbox.visible = false
			continue
		row_hbox.visible = true
		var pid = ordered[idx]
		var m: Dictionary = _meta[pid]
		var nick: String = str(m.get("nickname", "P%d" % (int(m.get("id", idx)) + 1)))
		var pts: int = int(m.get("deliveries", 0))
		var is_loc: bool = bool(m.get("is_local", false))
		var is_dc: bool = bool(m.get("disconnected", false))

		var name_lbl := entry["name"] as Label
		var pts_lbl := entry["pts"] as Label
		name_lbl.text = "%d. %s" % [idx + 1, nick]
		pts_lbl.text = "%d分" % pts

		if is_dc:
			name_lbl.add_theme_color_override("font_color", Color(0.55, 0.58, 0.64, 0.72))
			pts_lbl.add_theme_color_override("font_color", Color(0.55, 0.58, 0.64, 0.72))
		elif is_loc:
			name_lbl.add_theme_color_override("font_color", Color("#ffe07a"))
			pts_lbl.add_theme_color_override("font_color", Color("#ffe07a"))
		elif idx == 0 and pts > 0:
			name_lbl.add_theme_color_override("font_color", Color("#eef4fa"))
			pts_lbl.add_theme_color_override("font_color", Color("#7affb4"))
		else:
			name_lbl.add_theme_color_override("font_color", Color("#dce4ee"))
			pts_lbl.add_theme_color_override("font_color", Color("#b8c8dc"))


func _update_hud(delta: float) -> void:
	var rem_secs := maxi(0, int(ceil(_time_left)))
	var mins := rem_secs / 60
	var secs := rem_secs % 60
	if _timer_label != null:
		_timer_label.text = "%02d:%02d" % [mins, secs]
		if _time_left <= 20.0:
			var urgent_p: float = 0.5 + 0.5 * sin(_elapsed * 7.5)
			_timer_label.add_theme_color_override("font_color", Color("#ff9884").lerp(Color("#ff3b30"), urgent_p))
			if _timer_style != null:
				_timer_style.border_color = Color(0.68, 0.22, 0.18, 0.90).lerp(Color(1.0, 0.32, 0.24, 0.98), urgent_p)
		else:
			_timer_label.add_theme_color_override("font_color", Color("#f2f5f8"))
			if _timer_style != null:
				_timer_style.border_color = Color(0.34, 0.38, 0.44, 0.88)

	if _alert_panel != null and _alert_panel.visible:
		_banner_timer -= delta
		if _banner_timer <= 0.0:
			_alert_panel.visible = false
			_alert_panel.modulate.a = 0.0
		elif _banner_timer < 0.45:
			_alert_panel.modulate.a = clampf(_banner_timer / 0.45, 0.0, 1.0)
		else:
			_alert_panel.modulate.a = 1.0

	_update_score_list_hud()

	var local_m: Dictionary = {}
	for pid in _meta:
		if bool(_meta[pid]["is_local"]):
			local_m = _meta[pid]
			break

	var local_has_item := bool(local_m.get("has_item", false))
	var local_riding := int(local_m.get("riding_coaster", -1))

	if _crosshair_root != null:
		_crosshair_root.visible = (local_riding >= 0)
		if local_riding >= 0:
			var l_ccd: float = float(local_m.get("cannon_cd", 0.0))
			var cd_frac: float = clampf(l_ccd / CANNON_COOLDOWN, 0.0, 1.0)
			var ready_frac: float = 1.0 - cd_frac
			var gap: float = 6.0 + cd_frac * 11.0
			var tick_col: Color = Color(1.0, 0.88, 0.36, 0.94) if l_ccd <= 0.0 else Color(1.0, 0.58, 0.30, 0.82)
			if _ch_ticks.size() == 4:
				var tk_t := _ch_ticks[0] as ColorRect
				tk_t.offset_top = -(gap + 10.0)
				tk_t.offset_bottom = -gap
				tk_t.color = tick_col
				var tk_b := _ch_ticks[1] as ColorRect
				tk_b.offset_top = gap
				tk_b.offset_bottom = gap + 10.0
				tk_b.color = tick_col
				var tk_l := _ch_ticks[2] as ColorRect
				tk_l.offset_left = -(gap + 10.0)
				tk_l.offset_right = -gap
				tk_l.color = tick_col
				var tk_r := _ch_ticks[3] as ColorRect
				tk_r.offset_left = gap
				tk_r.offset_right = gap + 10.0
				tk_r.color = tick_col
			if _ch_reload_fill != null:
				_ch_reload_fill.offset_right = -35.0 + 70.0 * ready_frac
				_ch_reload_fill.color = Color(0.98, 0.84, 0.30, 0.95) if l_ccd <= 0.0 else Color(0.96, 0.52, 0.24, 0.92)
			if _ammo_label != null:
				if l_ccd <= 0.0:
					_ammo_label.text = "火炮就绪 [左键发射]"
					_ammo_label.add_theme_color_override("font_color", Color("#ffe48a"))
				else:
					_ammo_label.text = "装填中 %.1fs" % l_ccd
					_ammo_label.add_theme_color_override("font_color", Color("#ff9d5c"))

	for i in range(_side_coasters.size()):
		var c: Dictionary = _side_coasters[i]
		var st: String = str(c["state"])
		var lb := c.get("loaded_ball", null) as Node3D
		if is_instance_valid(lb):
			var rpid: int = int(c.get("rider_pid", -1))
			if rpid >= 0 and _meta.has(rpid):
				lb.visible = (float(_meta[rpid].get("cannon_cd", 0.0)) <= 0.0)
			else:
				lb.visible = (st == "idle_far")
		var imat := c.get("ind_mat", null) as StandardMaterial3D
		if imat == null:
			continue
		if st == "idle_far":
			imat.emission = Color(0.16, 0.98, 0.50)
			imat.emission_energy_multiplier = 2.6 if local_has_item else 1.4
		elif st == "riding_back":
			imat.emission = Color(1.0, 0.65, 0.14)
			imat.emission_energy_multiplier = 2.4
		else:
			imat.emission = Color(0.24, 0.88, 1.0)
			imat.emission_energy_multiplier = 1.8

	if is_instance_valid(_pedestal_core):
		_pedestal_core.visible = _pedestal_available
	var ped_prog: float = 1.0 if _pedestal_available else clampf(1.0 - _pedestal_cd / PEDESTAL_RESPAWN_TIME, 0.0, 1.0)
	var ped_imminent := (not _pedestal_available) and (_pedestal_cd <= 1.0)
	var ped_flash: float = 0.5 + 0.5 * sin(_elapsed * (26.0 if ped_imminent else 8.0))
	if is_instance_valid(_pedestal_lift):
		var target_ly: float = 0.54 if _pedestal_available else lerpf(0.10, 0.52, ped_prog)
		_pedestal_lift.position.y = lerpf(_pedestal_lift.position.y, target_ly, clampf(delta * 10.0, 0.0, 1.0))
	for cl in _pedestal_claws:
		if is_instance_valid(cl):
			var claw_n := cl as Node3D
			var target_tilt: float = deg_to_rad(-10.0) if _pedestal_available else deg_to_rad(lerpf(36.0, -6.0, ped_prog))
			claw_n.rotation.x = lerp_angle(claw_n.rotation.x, target_tilt, clampf(delta * 10.0, 0.0, 1.0))
	for smat_raw in _pedestal_strobe_mats:
		var smat := smat_raw as StandardMaterial3D
		if smat != null:
			if _pedestal_available:
				smat.emission_energy_multiplier = 1.2
			elif ped_imminent:
				smat.emission_energy_multiplier = 5.2 if ped_flash > 0.4 else 0.3
			else:
				smat.emission_energy_multiplier = 2.0 if ped_flash > 0.5 else 0.35
	if is_instance_valid(_pedestal_light):
		_pedestal_light.light_energy = 2.6 if _pedestal_available else ((4.2 if ped_flash > 0.4 else 1.2) if ped_imminent else lerpf(0.8, 2.2, ped_prog))
	if is_instance_valid(_pedestal_lbl):
		_pedestal_lbl.visible = true
		if _pedestal_available:
			_pedestal_lbl.text = "READY"
			_pedestal_lbl.modulate = Color("#6effa8")
		else:
			_pedestal_lbl.text = "%.1fs" % maxf(0.0, _pedestal_cd)
			_pedestal_lbl.modulate = Color("#fff08a") if (ped_imminent and ped_flash > 0.45) else Color("#ff8833")

	if _danger_vignette_mat != null:
		var target_str: float = 0.0
		var target_tint := Color(0.95, 0.10, 0.06, 1.0)
		if bool(local_m.get("dying", false)):
			target_str = 0.78
			target_tint = Color(0.75, 0.04, 0.04, 1.0)
		elif _shake_trauma > 0.08:
			target_str = minf(0.68, _shake_trauma * 0.92)
			target_tint = Color(0.98, 0.14, 0.06, 1.0)
		elif float(local_m.get("invuln", 0.0)) > 0.0:
			target_str = 0.22
			target_tint = Color(0.95, 0.72, 0.25, 1.0)
		_danger_strength = lerpf(_danger_strength, target_str, clampf(delta * 10.0, 0.0, 1.0))
		_danger_tint = _danger_tint.lerp(target_tint, clampf(delta * 10.0, 0.0, 1.0))
		_danger_vignette_mat.set_shader_parameter("u_strength", _danger_strength * 0.45)
		_danger_vignette_mat.set_shader_parameter("u_tint", _danger_tint)


func _spawn_airdrop_crates() -> void:
	pass

func _spawn_blood_stain(bx: float, bz: float) -> void:
	if _fx_root == null:
		return
	while _blood_stains.size() >= 24:
		var old: Dictionary = _blood_stains[0]
		if is_instance_valid(old["node"]):
			(old["node"] as Node).queue_free()
		_blood_stains.remove_at(0)

	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	var sz: float = randf_range(1.65, 2.25)
	pm.size = Vector2(sz, sz)
	mi.mesh = pm
	var smat: ShaderMaterial = _create_blood_splat_shader()
	smat.set_shader_parameter("u_seed", randf() * 97.0)
	mi.material_override = smat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(bx, 0.020, bz)
	mi.rotation.y = randf() * TAU
	_fx_root.add_child(mi)
	_blood_stains.append({"node": mi, "life": 22.0})


# ---------------------------------------------------------------------------
# 机关系统：2 座悬崖大摆锤（正面阻挡 / 侧面撞飞下悬崖）+ 红(蹲)/蓝(跳)单线激光
# ---------------------------------------------------------------------------
func _drop_player_item(m: Dictionary) -> void:
	if not bool(m.get("has_item", false)):
		return
	m["has_item"] = false
	var rw_half: float = _runway_half_w()
	var dx: float = clampf(float(m["x"]), -rw_half + 0.55, rw_half - 0.55)
	var dz: float = clampf(float(m["z"]), 6.6, TRACK_DEPTH - 1.2)
	_drop_seq += 1
	var did: int = _drop_seq
	_create_dropped_item_visual(did, dx, dz)
	if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_dropped_item.rpc(did, dx, dz)


func _create_dropped_item_visual(drop_id: int, dx: float, dz: float) -> void:
	if _fx_root == null:
		return
	var root := Node3D.new()
	root.name = "DroppedCone_%d" % drop_id
	root.position = Vector3(dx, 0.0, dz)
	_fx_root.add_child(root)

	var cone := _create_cone_visual(0.95)
	cone.position = Vector3(0.0, 0.65, 0.0)
	root.add_child(cone)

	var ring := MeshInstance3D.new()
	var rpm := PlaneMesh.new()
	rpm.size = Vector2(2.15, 2.15)
	ring.mesh = rpm
	ring.material_override = _create_pickup_ring_shader()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0.0, 0.026, 0.0)
	root.add_child(ring)

	_dropped_items.append({
		"id": drop_id,
		"node": root,
		"cone": cone,
		"ring": ring,
		"x": dx,
		"z": dz,
		"age": 0.0,
		"life": DROPPED_ITEM_LIFE,
	})


func _remove_dropped_item_by_id(drop_id: int) -> void:
	for i in range(_dropped_items.size() - 1, -1, -1):
		if int(_dropped_items[i]["id"]) == drop_id:
			var n := _dropped_items[i]["node"] as Node3D
			if is_instance_valid(n):
				n.queue_free()
			_dropped_items.remove_at(i)
			return


func _step_dropped_items(delta: float, check_pickups: bool) -> void:
	for i in range(_dropped_items.size() - 1, -1, -1):
		var d: Dictionary = _dropped_items[i]
		d["age"] = float(d["age"]) + delta
		d["life"] = float(d["life"]) - delta
		var age: float = float(d["age"])
		var life: float = float(d["life"])
		var cone := d.get("cone", null) as Node3D
		var root := d.get("node", null) as Node3D

		if is_instance_valid(cone):
			# 掉落弹跳落地 + 缓慢旋转吸引注意
			var bounce_y: float = 0.0
			if age < 0.45:
				var p := age / 0.45
				bounce_y = sin(p * PI) * 0.78 + (1.0 - p) * 0.25
			else:
				bounce_y = 0.08 + absf(sin(age * 4.2)) * 0.10
			cone.position.y = bounce_y
			cone.rotation.y += delta * 2.8
			if age < DROPPED_ITEM_PROTECT or life < 2.0:
				cone.visible = (int(floor(_elapsed * 16.0)) % 2) == 0
			else:
				cone.visible = true

		var removed := false
		if check_pickups and age >= DROPPED_ITEM_PROTECT and life > 0.0:
			var dx: float = float(d["x"])
			var dz: float = float(d["z"])
			for pid in _meta:
				var m: Dictionary = _meta[pid]
				if not bool(m["alive"]) or bool(m.get("dying", false)) or int(m.get("riding_coaster", -1)) >= 0:
					continue
				if bool(m.get("has_item", false)):
					continue
				if Vector2(float(m["x"]) - dx, float(m["z"]) - dz).length() <= DROPPED_ITEM_PICKUP_R:
					m["has_item"] = true
					m["steal_grace"] = STEAL_GRACE_TIME
					var drop_id: int = int(d["id"])
					if is_instance_valid(root):
						root.queue_free()
					_dropped_items.remove_at(i)
					if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
						_rpc_remove_dropped_item.rpc(drop_id)
					removed = true
					break

		if not removed and life <= 0.0:
			var drop_id2: int = int(d["id"])
			if is_instance_valid(root):
				root.queue_free()
			_dropped_items.remove_at(i)
			if check_pickups and _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_remove_dropped_item.rpc(drop_id2)


func _step_boost_pads(_delta: float, apply_boost: bool) -> void:
	if _boost_pads.is_empty():
		return
	for pad in _boost_pads:
		pad["active"] = true
		var cur_flash: float = maxf(0.0, float(pad.get("flash", 0.0)) - _delta * 2.8)
		pad["flash"] = cur_flash
		var smat := pad.get("shader_mat", null) as ShaderMaterial
		if smat != null:
			smat.set_shader_parameter("u_time", _elapsed)
			smat.set_shader_parameter("u_flash", cur_flash)

		if apply_boost:
			var px_pad: float = float(pad["x"])
			var pz_pad: float = float(pad["z"])
			var hw: float = float(pad["half_w"])
			var hl: float = float(pad["half_l"])
			for pid in _meta:
				var m: Dictionary = _meta[pid]
				if not bool(m["alive"]) or bool(m.get("dying", false)) or int(m.get("riding_coaster", -1)) >= 0 or not bool(m.get("grounded", true)):
					continue
				if absf(float(m["x"]) - px_pad) <= hw and absf(float(m["z"]) - pz_pad) <= hl:
					var prev_bt: float = float(m.get("boost_timer", 0.0))
					m["boost_timer"] = BOOST_DURATION
					if prev_bt < BOOST_DURATION - 0.30:
						pad["flash"] = 1.0
						_spawn_gear_sparks(Vector3(float(m["x"]), 0.14, float(m["z"])), Vector3(0.0, 0.35, -1.0).normalized(), 6, 2.5, 6.2, 0.95)

	# 尽头 3 条横向传送带：流光箭头沿推移方向滚动，且站在带上的玩家持续被往左/右悬崖边推去
	for blk in _bridge_blocks:
		var pdir: float = float(blk.get("push_dir", 0.0))
		var b_amats: Array = blk.get("arrow_mats", []) as Array
		for k in range(b_amats.size()):
			var amat2 := b_amats[k] as StandardMaterial3D
			if amat2 != null:
				var phase_k: float = float(k) * (1.15 if pdir > 0.0 else -1.15)
				var wave2: float = 0.5 + 0.5 * sin(_elapsed * 15.0 - phase_k)
				amat2.emission_energy_multiplier = 0.9 + 2.4 * wave2
		if apply_boost and absf(pdir) > 0.1:
			var bz_b: float = float(blk["z"])
			var hw_b: float = float(blk["half_w"])
			var hl_b: float = float(blk["half_l"]) + 0.10
			for pid in _meta:
				var m: Dictionary = _meta[pid]
				if not bool(m["alive"]) or bool(m.get("dying", false)) or int(m.get("riding_coaster", -1)) >= 0 or not bool(m.get("grounded", true)):
					continue
				if absf(float(m["x"])) <= hw_b and absf(float(m["z"]) - bz_b) <= hl_b:
					m["x"] = float(m["x"]) + pdir * CONVEYOR_DRIFT_SPEED * _delta


func _step_boxing_springs(_delta: float, check_hits: bool) -> void:
	if _boxing_springs.is_empty():
		return
	for sp in _boxing_springs:
		var phase: float = float(sp["phase"])
		var reach: float = float(sp["reach"])
		var t_cyc: float = fmod(_elapsed + phase, SPRING_PUNCH_CYCLE)
		var ext: float = 0.0
		var telegraphing := false
		var punching_out := false

		if t_cyc < 2.00:
			ext = 0.0
		elif t_cyc < 2.65:
			telegraphing = true
			ext = 0.03 * absf(sin(_elapsed * 42.0))
		elif t_cyc < 2.88:
			punching_out = true
			var p: float = (t_cyc - 2.65) / 0.23
			ext = 1.0 - pow(1.0 - clampf(p, 0.0, 1.0), 3.0)
		elif t_cyc < 3.12:
			ext = 1.0
		else:
			var r: float = (t_cyc - 3.12) / (SPRING_PUNCH_CYCLE - 3.12)
			ext = 1.0 - clampf(r, 0.0, 1.0)

		var prev_punching := bool(sp.get("was_punching", false))
		sp["was_punching"] = punching_out
		sp["ext"] = ext
		sp["active_punch"] = punching_out or (ext >= 0.85 and t_cyc < 3.05)

		# 液压冲出瞬间在缸口两侧喷出高压白汽
		if punching_out and not prev_punching:
			var pdir_s: Vector2 = sp["dir"]
			var side_v := Vector3(-pdir_s.y, 0.0, pdir_s.x)
			var vent_o := Vector3(float(sp["base_x"]) + pdir_s.x * 0.16, float(sp.get("base_y", 0.92)), float(sp["base_z"]) + pdir_s.y * 0.16)
			for sv in [-1.0, 1.0]:
				for _pk in range(2):
					var pvel: Vector3 = side_v * float(sv) * randf_range(1.6, 3.0) + Vector3(pdir_s.x * 0.9, randf_range(0.3, 1.1), pdir_s.y * 0.9)
					_spawn_soft_puff(vent_o + side_v * float(sv) * 0.34, pvel, 0.18, 0.62, Color(0.84, 0.87, 0.90, 0.42), randf_range(0.32, 0.52))

		var dist_out: float = 0.42 + ext * reach
		var glove := sp.get("glove", null) as Node3D
		if is_instance_valid(glove):
			glove.position.z = dist_out

		# 两级伸缩液压杆无缝贴合：外筒伸展前半段，内镀铬杆覆盖全程直至撞锤头
		var p_outer := sp.get("piston_outer", null) as Node3D
		if is_instance_valid(p_outer):
			var outer_len: float = maxf(0.18, (dist_out - 0.12) * 0.56)
			p_outer.scale.y = outer_len
			p_outer.position.z = 0.08 + outer_len * 0.5
		var p_inner := sp.get("piston_inner", null) as Node3D
		if is_instance_valid(p_inner):
			var inner_len: float = maxf(0.22, dist_out - 0.12)
			p_inner.scale.y = inner_len
			p_inner.position.z = 0.08 + inner_len * 0.5

		var lmat := sp.get("lamp_mat", null) as StandardMaterial3D
		if lmat != null:
			if telegraphing:
				var flash_s: float = 0.5 + 0.5 * sin(_elapsed * 32.0)
				lmat.emission_energy_multiplier = 4.8 if flash_s > 0.35 else 0.4
			elif punching_out or ext > 0.5:
				lmat.emission_energy_multiplier = 3.2
			else:
				lmat.emission_energy_multiplier = 0.25

		if check_hits and bool(sp["active_punch"]):
			var pdir: Vector2 = sp["dir"]
			var gx: float = float(sp["base_x"]) + pdir.x * (dist_out + 0.16)
			var gz: float = float(sp["base_z"]) + pdir.y * (dist_out + 0.16)
			for pid in _meta:
				var m: Dictionary = _meta[pid]
				if not bool(m["alive"]) or bool(m.get("dying", false)) or int(m.get("riding_coaster", -1)) >= 0:
					continue
				if float(m.get("spring_cd", 0.0)) > 0.0:
					continue
				var py: float = float(m.get("y", 0.0))
				if py < -0.5 or py > 1.85:
					continue
				if Vector2(float(m["x"]) - gx, float(m["z"]) - gz).length() <= 0.92:
					m["vx"] = pdir.x * SPRING_PUNCH_FORCE
					m["vz"] = pdir.y * SPRING_PUNCH_FORCE
					m["vy"] = 3.8
					m["grounded"] = false
					m["spring_cd"] = 0.65
					m["stun_timer"] = 0.42
					m["shoved_anim_t"] = 0.45
					if bool(m.get("has_item", false)):
						_drop_player_item(m)
					if bool(m["is_local"]):
						_shake_trauma = maxf(_shake_trauma, 0.38)
						if _sfx_shove != null:
							_sfx_shove.play()


func _step_pendulums(_delta: float) -> void:
	for p in _pendulums:
		var spd: float = float(p["speed"])
		var ph: float = float(p["phase"])
		var max_a: float = float(p["max_angle"])
		var ang: float = sin(_elapsed * spd + ph) * max_a
		var ang_vel: float = cos(_elapsed * spd + ph) * max_a * spd
		var arm: float = float(p["arm_len"])
		var hx: float = sin(ang) * arm
		var hy: float = PENDULUM_PIVOT_Y - cos(ang) * arm
		p["angle"] = ang
		p["ang_vel"] = ang_vel
		p["hx"] = hx
		p["hy"] = hy
		var node := p["node"] as Node3D
		if is_instance_valid(node):
			node.rotation.z = ang

		var h_factor: float = clampf(1.0 - (hy - 1.15) / 2.6, 0.18, 1.0)
		var fmat := p.get("floor_mat", null) as ShaderMaterial
		if fmat != null:
			var rw_h: float = float(p.get("rw_half", 3.3))
			var hx_uv: float = clampf((hx / (rw_h * 1.96)) + 0.5, 0.0, 1.0)
			fmat.set_shader_parameter("u_hx_uv", hx_uv)
			fmat.set_shader_parameter("u_height_factor", h_factor)

		var smi := p.get("shadow_mi", null) as MeshInstance3D
		if is_instance_valid(smi):
			smi.position.x = hx
			var s_sc: float = lerpf(1.28, 0.88, h_factor)
			smi.scale = Vector3(s_sc, 1.0, s_sc * 0.72)
			var sh_mat := smi.material_override as ShaderMaterial
			if sh_mat != null:
				sh_mat.set_shader_parameter("u_alpha", lerpf(0.18, 0.56, h_factor))


func _gear_lane_xs() -> Array[float]:
	if _mode == MODE_EXPANDED:
		return [-3.45, -1.15, 1.15, 3.45]
	return [-2.2, 0.0, 2.2]


func _pick_next_gear_lane() -> int:
	var lanes: Array[float] = _gear_lane_xs()
	var idx: int = randi() % lanes.size()
	if idx == _last_gear_lane and lanes.size() > 1 and randf() < 0.78:
		idx = (idx + 1 + (randi() % (lanes.size() - 1))) % lanes.size()
	_last_gear_lane = idx
	return idx


func _play_gear_sfx() -> void:
	if _sfx_gear == null:
		var stream = _mp_opt(MP_SFX_GEAR)
		if stream is AudioStream:
			_sfx_gear = AudioStreamPlayer.new()
			_sfx_gear.stream = stream as AudioStream
			_sfx_gear.volume_db = -5.0
			add_child(_sfx_gear)
	if _sfx_gear != null:
		_sfx_gear.pitch_scale = randf_range(0.78, 0.96)
		_sfx_gear.play()


func _build_gear_spark_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = 0.5
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, 0.5, 0.0))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(hw, 0.5, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(hw, -0.5, 0.0))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, 0.5, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(hw, -0.5, 0.0))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(-hw, -0.5, 0.0))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, 0.5, -hw))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(0.0, 0.5, hw))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0, -0.5, hw))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, 0.5, -hw))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0, -0.5, hw))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(0.0, -0.5, -hw))
	return st.commit()


func _create_gear_spark_shader() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	float rx = abs(UV.x - 0.5) * 2.0;
	float core = exp(-rx * rx * 18.0);
	float halo = exp(-rx * rx * 2.8) * 0.40;
	float head = smoothstep(0.0, 0.12, UV.y);
	float tail = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.65);
	float shape = (core + halo) * head * tail;

	float age = clamp(v_custom.r, 0.0, 1.0);
	float seed = v_custom.g;
	float boost = v_custom.b;

	vec3 c_white = vec3(1.0, 0.97, 0.92);
	vec3 c_amber = vec3(1.0, 0.48, 0.10);
	vec3 c_red   = vec3(0.85, 0.14, 0.02);
	vec3 col = mix(c_white, c_amber, smoothstep(0.05, 0.35, age));
	col = mix(col, c_red, smoothstep(0.38, 0.84, age));

	float flicker = 0.78 + 0.22 * sin(TIME * 52.0 + seed * 43.0 + age * 12.0);
	float life_a = 1.0 - smoothstep(0.58, 1.0, age);
	ALBEDO = col * mix(4.4, 1.2, age) * boost * flicker;
	ALPHA = clamp(shape * life_a * 1.1, 0.0, 1.0);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	return sm


func _ensure_gear_spark_system() -> bool:
	if _fx_root == null:
		return false
	if not is_instance_valid(_gear_spark_mmi):
		if not _gear_mesh_cache.has("spark_streak"):
			_gear_mesh_cache["spark_streak"] = _build_gear_spark_mesh()
		if not _mat_cache.has("gear_spark_shader"):
			_mat_cache["gear_spark_shader"] = _create_gear_spark_shader()
		_gear_spark_mm = MultiMesh.new()
		_gear_spark_mm.transform_format = MultiMesh.TRANSFORM_3D
		_gear_spark_mm.use_custom_data = true
		_gear_spark_mm.mesh = _gear_mesh_cache["spark_streak"] as ArrayMesh
		_gear_spark_mm.instance_count = MAX_GEAR_SPARKS
		_gear_spark_mm.visible_instance_count = 0
		_gear_spark_mmi = MultiMeshInstance3D.new()
		_gear_spark_mmi.name = "GearSparkMultiMesh"
		_gear_spark_mmi.multimesh = _gear_spark_mm
		_gear_spark_mmi.material_override = _mat_cache["gear_spark_shader"] as Material
		_gear_spark_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gear_spark_mmi.custom_aabb = AABB(Vector3(-25.0, -5.0, -5.0), Vector3(50.0, 25.0, 65.0))
		_fx_root.add_child(_gear_spark_mmi)
	return true


func _spawn_gear_sparks(pos: Vector3, dir: Vector3, count: int, speed_min: float, speed_max: float, boost: float = 1.1) -> void:
	if not _ensure_gear_spark_system():
		return
	var n_dir: Vector3 = dir.normalized() if dir.length_squared() > 0.001 else Vector3(0.0, 0.5, 0.85).normalized()
	for _i in range(count):
		if _gear_sparks.size() >= MAX_GEAR_SPARKS:
			break
		var jitter := Vector3(randf_range(-0.65, 0.65), randf_range(-0.15, 0.72), randf_range(-0.65, 0.65))
		var v: Vector3 = (n_dir + jitter).normalized() * randf_range(speed_min, speed_max)
		_gear_sparks.append({
			"pos": pos + Vector3(randf_range(-0.14, 0.14), randf_range(0.0, 0.12), randf_range(-0.14, 0.14)),
			"vel": v,
			"life": 0.0,
			"max_life": randf_range(0.18, 0.42),
			"width": randf_range(0.045, 0.082),
			"seed": randf(),
			"boost": boost,
		})


func _step_gear_sparks(delta: float) -> void:
	var drag_k: float = exp(-delta * 2.4)
	for i in range(_gear_sparks.size() - 1, -1, -1):
		var sp: Dictionary = _gear_sparks[i]
		var l_new: float = float(sp["life"]) + delta
		if l_new >= float(sp["max_life"]):
			var last_i: int = _gear_sparks.size() - 1
			if i != last_i:
				_gear_sparks[i] = _gear_sparks[last_i]
			_gear_sparks.pop_back()
			continue
		sp["life"] = l_new
		var vel: Vector3 = sp["vel"] as Vector3
		vel.y -= 16.5 * delta
		vel *= drag_k
		var pos: Vector3 = (sp["pos"] as Vector3) + vel * delta
		if pos.y <= 0.03 and vel.y < 0.0:
			pos.y = 0.03
			vel.y = -vel.y * randf_range(0.28, 0.48)
			vel.x = vel.x * 0.78 + randf_range(-1.1, 1.1)
			vel.z = vel.z * 0.78 + randf_range(-1.1, 1.1)
		sp["pos"] = pos
		sp["vel"] = vel

	if is_instance_valid(_gear_spark_mm):
		var cnt: int = mini(_gear_sparks.size(), MAX_GEAR_SPARKS)
		_gear_spark_mm.visible_instance_count = cnt
		for idx in range(cnt):
			var sp: Dictionary = _gear_sparks[idx]
			var vel: Vector3 = sp["vel"] as Vector3
			var spd: float = vel.length()
			var dir: Vector3 = (vel / spd) if spd > 0.001 else Vector3.UP
			var ref_v: Vector3 = Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
			var right_v: Vector3 = dir.cross(ref_v).normalized()
			var fwd_v: Vector3 = right_v.cross(dir).normalized()
			var len_s: float = clampf(spd * 0.032, 0.06, 0.72)
			var wid_s: float = float(sp["width"])
			var b := Basis(right_v * wid_s, dir * len_s, fwd_v * wid_s)
			_gear_spark_mm.set_instance_transform(idx, Transform3D(b, (sp["pos"] as Vector3) - dir * (len_s * 0.35)))
			var age_n: float = clampf(float(sp["life"]) / maxf(float(sp["max_life"]), 0.001), 0.0, 1.0)
			_gear_spark_mm.set_instance_custom_data(idx, Color(age_n, float(sp["seed"]), float(sp["boost"]), 1.0))


func _build_big_gear_visual(parent: Node3D, bloody: bool) -> Node3D:
	# 机械狂欢工业巨型立式大齿轮：外圈厚重齿环 + 官方圆锯纹理内腹 + 12 枚重钢轮齿 + 中心轴承法兰
	var wheel := Node3D.new()
	wheel.name = "SpinWheel"
	parent.add_child(wheel)

	var mat_key: String = "big_gear_saw_bloody" if bloody else "big_gear_saw"
	if not _mat_cache.has(mat_key):
		var saw_path: String = MP_TEX_CIRCULAR_SAW_BLOODY if bloody else MP_TEX_CIRCULAR_SAW
		var saw_col: Color = Color(0.86, 0.76, 0.74) if bloody else Color(0.82, 0.78, 0.70)
		_mat_cache[mat_key] = _mp_tex_mat(saw_path, saw_col, 0.38, 0.86, Vector3(0.65, 0.65, 0.65))
	if not _mat_cache.has("big_gear_rim"):
		_mat_cache["big_gear_rim"] = _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.46, 0.34, 0.24), 0.52, 0.82, Vector3(0.55, 0.55, 0.55))
	if not _mat_cache.has("big_gear_dark"):
		_mat_cache["big_gear_dark"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.18, 0.19, 0.21), 0.40, 0.90, Vector3(0.5, 0.5, 0.5))
	if not _mat_cache.has("big_gear_brass"):
		_mat_cache["big_gear_brass"] = _pbr_mat(Color(0.76, 0.56, 0.24), 0.34, 0.86)
	if not _mat_cache.has("big_gear_core_glow"):
		_mat_cache["big_gear_core_glow"] = _pbr_mat(Color(1.0, 0.34, 0.10), 0.22, 0.10, 0, 0.1, 1.0, Color(1.0, 0.28, 0.06), 2.4)

	var saw_mat: Material = _mat_cache[mat_key]
	var rim_mat: Material = _mat_cache["big_gear_rim"]
	var dark_mat: Material = _mat_cache["big_gear_dark"]
	var brass_mat: Material = _mat_cache["big_gear_brass"]
	var glow_mat: Material = _mat_cache["big_gear_core_glow"]

	# 1. 主钢盘内腹（官方圆锯贴图，竖直立于 YZ 平面）
	var disc := _cyl(wheel, GEAR_RADIUS * 0.82, GEAR_RADIUS * 0.82, GEAR_THICKNESS * 0.52, Vector3.ZERO, saw_mat, "GearDisc", 24)
	disc.rotation_degrees.z = 90.0

	# 2. 外圈厚重钢铁轮缘（Torus 竖立于 YZ 平面）
	var rim_mi := MeshInstance3D.new()
	var rim_tm := TorusMesh.new()
	rim_tm.inner_radius = GEAR_RADIUS * 0.66
	rim_tm.outer_radius = GEAR_RADIUS * 0.88
	rim_tm.rings = 24
	rim_tm.ring_segments = 10
	rim_mi.mesh = rim_tm
	rim_mi.material_override = rim_mat
	rim_mi.rotation_degrees.z = 90.0
	wheel.add_child(rim_mi)

	# 3. 12 枚厚重梯形外轮齿（均匀分布在 YZ 平面外圆周）
	var tooth_cnt: int = 12
	for ti in range(tooth_cnt):
		var ang: float = float(ti) * TAU / float(tooth_cnt)
		var ty: float = cos(ang) * (GEAR_RADIUS * 0.90)
		var tz: float = sin(ang) * (GEAR_RADIUS * 0.90)
		var tooth := _box(wheel, Vector3(GEAR_THICKNESS * 0.86, 0.24, 0.21), Vector3(0.0, ty, tz), rim_mat if ti % 2 == 0 else dark_mat)
		tooth.rotation.x = ang

	# 4. 两侧加固十字辐条
	for si in range(2):
		var spoke := _box(wheel, Vector3(GEAR_THICKNESS * 0.72, GEAR_RADIUS * 1.42, 0.13), Vector3.ZERO, dark_mat)
		spoke.rotation_degrees.x = float(si) * 90.0 + 45.0

	# 5. 中心重型轴承 + 黄铜法兰盘 + 暗红高温核心轴
	var hub := _cyl(wheel, 0.26, 0.26, GEAR_THICKNESS * 1.12, Vector3.ZERO, dark_mat, "GearHub", 16)
	hub.rotation_degrees.z = 90.0
	var flange := _cyl(wheel, 0.18, 0.18, GEAR_THICKNESS * 1.24, Vector3.ZERO, brass_mat, "GearFlange", 14)
	flange.rotation_degrees.z = 90.0
	var core_axle := _cyl(wheel, 0.085, 0.085, GEAR_THICKNESS * 1.34, Vector3.ZERO, glow_mat, "GearCore", 12)
	core_axle.rotation_degrees.z = 90.0

	return wheel


func _advance_obstacles(delta: float) -> void:
	for i in range(_obstacles.size() - 1, -1, -1):
		var obs: Dictionary = _obstacles[i]
		var node := obs.get("node", null) as Node3D
		var wheel := obs.get("wheel", null) as Node3D
		var warn_node := obs.get("warn_node", null) as Node3D
		var phase: String = str(obs.get("phase", "roll"))
		var pt: float = float(obs.get("phase_t", 0.0)) + delta
		obs["phase_t"] = pt
		var gx: float = float(obs["x"])
		var gz: float = float(obs["z"])
		var spd: float = float(obs["speed"])

		var strip_mat := obs.get("strip_mat", null) as ShaderMaterial
		var ring_mat := obs.get("ring_mat", null) as ShaderMaterial
		var warn_light := obs.get("warn_light", null) as OmniLight3D
		var g_shadow := obs.get("shadow", null) as MeshInstance3D

		if phase == "drop":
			var frac: float = clampf(pt / GEAR_DROP_DUR, 0.0, 1.0)
			var gy: float = lerpf(GEAR_DROP_START_Y, GEAR_RADIUS, frac * frac)
			obs["y"] = gy
			if is_instance_valid(node):
				node.position = Vector3(gx, gy, gz)
			if is_instance_valid(wheel):
				wheel.rotate_x(-delta * 3.5)
			if is_instance_valid(g_shadow):
				g_shadow.position = Vector3(gx, 0.024, gz)
				var sc_d: float = lerpf(1.75, 0.92, frac)
				g_shadow.scale = Vector3(sc_d * 0.72, 1.0, sc_d * 1.15)
				var dsm := g_shadow.material_override as ShaderMaterial
				if dsm != null:
					dsm.set_shader_parameter("u_alpha", lerpf(0.16, 0.68, frac))
			if strip_mat != null:
				strip_mat.set_shader_parameter("u_alpha", lerpf(0.28, 0.72, frac))
			if ring_mat != null:
				ring_mat.set_shader_parameter("u_progress", frac * 0.45)
				ring_mat.set_shader_parameter("u_alpha", lerpf(0.45, 0.90, frac))
			if is_instance_valid(warn_light):
				warn_light.light_energy = lerpf(0.8, 2.2, frac)
			if pt >= GEAR_DROP_DUR:
				obs["phase"] = "rev"
				obs["phase_t"] = 0.0
				obs["y"] = GEAR_RADIUS
				if is_instance_valid(node):
					node.position = Vector3(gx, GEAR_RADIUS, gz)
				_spawn_gear_sparks(Vector3(gx, 0.08, gz), Vector3(0.0, 0.55, 0.65), 18, 4.5, 10.5, 1.25)
				for _di in range(3):
					_spawn_soft_puff(Vector3(gx, 0.12, gz), Vector3(randf_range(-1.8, 1.8), randf_range(0.5, 1.4), randf_range(-1.8, 1.8)), 0.30, 0.95, Color(0.38, 0.35, 0.32, 0.46), 0.38)
				_play_gear_sfx()
				_shake_trauma = maxf(_shake_trauma, 0.14)
		elif phase == "rev":
			var rfrac: float = clampf(pt / GEAR_REV_DUR, 0.0, 1.0)
			var bounce_y: float = absf(sin(minf(rfrac * 2.8, 1.0) * PI)) * 0.24 * (1.0 - rfrac)
			var jitter_x: float = sin(_elapsed * 65.0 + float(obs["id"])) * 0.035 * rfrac
			obs["y"] = GEAR_RADIUS + bounce_y
			if is_instance_valid(node):
				node.position = Vector3(gx + jitter_x, GEAR_RADIUS + bounce_y, gz)
			if is_instance_valid(wheel):
				var spin_w: float = lerpf(4.0, (spd / GEAR_RADIUS) * 1.45, rfrac)
				wheel.rotate_x(-spin_w * delta)
			var breath: float = 0.72 + 0.28 * sin(_elapsed * 16.0)
			if strip_mat != null:
				strip_mat.set_shader_parameter("u_alpha", lerpf(0.68, 0.95, rfrac) * breath)
			if ring_mat != null:
				ring_mat.set_shader_parameter("u_progress", 0.45 + rfrac * 0.55)
				ring_mat.set_shader_parameter("u_alpha", 0.92 * breath)
			if is_instance_valid(warn_light):
				warn_light.light_energy = (2.0 + rfrac * 1.8) * (0.75 + 0.25 * sin(_elapsed * 28.0))
			var sp_acc: float = float(obs.get("spark_acc", 0.0)) + delta * (14.0 + rfrac * 20.0)
			if sp_acc >= 1.0:
				sp_acc = 0.0
				_spawn_gear_sparks(Vector3(gx, 0.06, gz + 0.22), Vector3(0.0, 0.35, 1.0), 3, 5.5, 12.0, 1.15)
			obs["spark_acc"] = sp_acc
			if pt >= GEAR_REV_DUR:
				obs["phase"] = "roll"
				obs["phase_t"] = 0.0
				obs["y"] = GEAR_RADIUS
				if is_instance_valid(warn_node):
					_fading_warns.append({
						"node": warn_node,
						"strip_mat": strip_mat,
						"ring_mat": ring_mat,
						"light": warn_light,
						"life": 0.28,
						"max_life": 0.28,
					})
				obs["warn_node"] = null
				obs["strip_mat"] = null
				obs["ring_mat"] = null
				obs["warn_light"] = null
				_spawn_gear_sparks(Vector3(gx, 0.08, gz + 0.3), Vector3(0.0, 0.42, 1.0), 14, 6.0, 13.5, 1.3)
		else:
			gz -= spd * delta
			obs["z"] = gz
			obs["y"] = GEAR_RADIUS
			if is_instance_valid(node):
				node.position = Vector3(gx, GEAR_RADIUS, gz)
			if is_instance_valid(wheel):
				wheel.rotate_x(-(spd / GEAR_RADIUS) * delta)
			if is_instance_valid(g_shadow):
				g_shadow.position = Vector3(gx, 0.024, gz)
				g_shadow.scale = Vector3(0.72, 1.0, 1.18)
			var r_acc: float = float(obs.get("spark_acc", 0.0)) + delta * 12.0
			if r_acc >= 1.0:
				r_acc = 0.0
				_spawn_gear_sparks(Vector3(gx, 0.05, gz + 0.32), Vector3(0.0, 0.32, 1.0), 2, 4.0, 8.5, 1.0)
			obs["spark_acc"] = r_acc
			if gz < OBS_DESPAWN_Z:
				_spawn_gear_sparks(Vector3(gx, 0.35, OBS_DESPAWN_Z), Vector3(0.0, 0.65, 0.4), 12, 4.0, 9.0, 1.1)
				if is_instance_valid(node):
					node.queue_free()
				if is_instance_valid(warn_node):
					warn_node.queue_free()
				if is_instance_valid(g_shadow):
					g_shadow.queue_free()
				_obstacles.remove_at(i)


func _step_obstacles(delta: float) -> void:
	var t := clampf(_elapsed / ROUND_TIME, 0.0, 1.0)
	var min_iv := lerpf(GEAR_INTERVAL_MIN_START, GEAR_INTERVAL_MIN_END, t)
	var max_iv := lerpf(GEAR_INTERVAL_MAX_START, GEAR_INTERVAL_MAX_END, t)
	var cur_speed := lerpf(GEAR_SPEED_START, GEAR_SPEED_END, t)

	_obs_spawn_timer -= delta
	if _obs_spawn_timer <= 0.0:
		_obs_spawn_timer = randf_range(min_iv, max_iv)
		_spawn_gear_obstacle(cur_speed)

	_advance_obstacles(delta)


func _spawn_gear_obstacle(base_speed: float) -> void:
	if _fx_root == null:
		return
	var lanes: Array[float] = _gear_lane_xs()
	var lane_idx: int = _pick_next_gear_lane()
	var lane_x: float = lanes[lane_idx]
	var bloody: bool = (randf() < 0.45)
	_obs_seq += 1
	_create_gear_obstacle_visual(_obs_seq, lane_x, base_speed, bloody)
	if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_gear.rpc(_obs_seq, lane_x, base_speed, bloody)


func _create_gear_obstacle_visual(obs_id: int, lane_x: float, base_speed: float, bloody: bool) -> void:
	if _fx_root == null:
		return
	var root := Node3D.new()
	root.name = "BigGear_%d" % obs_id
	root.position = Vector3(lane_x, GEAR_DROP_START_Y, OBS_SPAWN_Z)
	_fx_root.add_child(root)

	var wheel: Node3D = _build_big_gear_visual(root, bloody)

	# 工业激光投影警戒轨道（流动斜纹箭头 + 柔边羽化）+ 双层空心旋转准星 + 动态高度落影 + 局部暖红补光
	var warn_root := Node3D.new()
	warn_root.name = "GearWarnLane_%d" % obs_id
	_fx_root.add_child(warn_root)

	var strip_len: float = OBS_SPAWN_Z - OBS_DESPAWN_Z
	var strip_mid_z: float = (OBS_SPAWN_Z + OBS_DESPAWN_Z) * 0.5
	var strip_mi := MeshInstance3D.new()
	var strip_pm := PlaneMesh.new()
	strip_pm.size = Vector2(1.55, strip_len)
	strip_mi.mesh = strip_pm
	var strip_mat: ShaderMaterial = _create_gear_warn_strip_shader()
	strip_mi.material_override = strip_mat
	strip_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	strip_mi.position = Vector3(lane_x, 0.026, strip_mid_z)
	warn_root.add_child(strip_mi)

	var ring_mi := MeshInstance3D.new()
	var ring_pm := PlaneMesh.new()
	ring_pm.size = Vector2(2.30, 2.30)
	ring_mi.mesh = ring_pm
	var ring_mat: ShaderMaterial = _create_gear_warn_ring_shader()
	ring_mi.material_override = ring_mat
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_mi.position = Vector3(lane_x, 0.032, OBS_SPAWN_Z)
	warn_root.add_child(ring_mi)

	# 滚轮齿轮已有高亮加色地面警戒带与收缩环，移除每颗齿轮的动态 OmniLight3D 降低光照负载
	var warn_light: OmniLight3D = null

	var g_shadow := _make_soft_shadow_quad(1.95)
	g_shadow.position = Vector3(lane_x, 0.024, OBS_SPAWN_Z)
	_fx_root.add_child(g_shadow)

	_obstacles.append({
		"id": obs_id,
		"node": root,
		"wheel": wheel,
		"warn_node": warn_root,
		"strip_mat": strip_mat,
		"ring_mat": ring_mat,
		"warn_light": warn_light,
		"shadow": g_shadow,
		"phase": "drop",
		"phase_t": 0.0,
		"spark_acc": 0.0,
		"x": lane_x,
		"y": GEAR_DROP_START_Y,
		"z": OBS_SPAWN_Z,
		"speed": base_speed,
		"half_x": 0.62,
		"half_z": GEAR_RADIUS,
	})


func _destroy_gear_obstacle(obs_id: int, burst_sparks: bool, burst_pos: Vector3 = Vector3.ZERO) -> void:
	for i in range(_obstacles.size() - 1, -1, -1):
		var obs: Dictionary = _obstacles[i]
		if int(obs["id"]) == obs_id:
			var gx: float = float(obs["x"])
			var gz: float = float(obs["z"])
			var node := obs.get("node", null) as Node3D
			var warn_node := obs.get("warn_node", null) as Node3D
			var g_shadow := obs.get("shadow", null) as Node3D
			if is_instance_valid(node):
				node.queue_free()
			if is_instance_valid(warn_node):
				warn_node.queue_free()
			if is_instance_valid(g_shadow):
				g_shadow.queue_free()
			_obstacles.remove_at(i)
			if burst_sparks:
				var bp: Vector3 = burst_pos if burst_pos != Vector3.ZERO else Vector3(gx, GEAR_RADIUS, gz)
				_spawn_gear_sparks(bp, Vector3(0.0, 0.65, 0.25), 34, 5.5, 14.5, 1.45)
				_play_gear_sfx()
			break


func _trigger_gear_death(pid: int, m: Dictionary) -> void:
	if bool(m.get("dying", false)):
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	m["dying"] = true
	m["death_timer"] = LASER_DEATH_TIME
	m["vx"] = 0.0
	m["vz"] = 0.0
	m["vy"] = 0.0
	m["crouching"] = false
	m["dir"] = Vector2.ZERO
	if bool(m.get("has_item", false)):
		_drop_player_item(m)

	if _on_bridge_or_ground(m):
		_spawn_blood_stain(px, pz)
		if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
			_rpc_blood_stain.rpc(px, pz)

	if bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.52)
		_show_banner("被失控大齿轮撞飞！即将返回起点复活...", Color("#ff5555"), 1.6)


func _check_obstacle_hits() -> void:
	var player_r := 0.28
	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]) or bool(m.get("dying", false)) or int(m.get("riding_coaster", -1)) >= 0:
			continue
		var px: float = float(m["x"])
		var pz: float = float(m["z"])
		var p_min_y: float = float(m["y"])
		var p_h: float = PLAYER_CROUCH_HEIGHT if bool(m.get("crouching", false)) else PLAYER_STAND_HEIGHT
		var p_max_y: float = p_min_y + p_h

		# 1. 巨型大摆锤：区分【侧面撞击】与【正面撞击】
		if float(m.get("pendulum_cd", 0.0)) <= 0.0:
			for p in _pendulums:
				var pen_z: float = float(p["z"])
				var limit_z: float = float(p["half_z"]) + player_r
				if absf(pz - pen_z) <= limit_z:
					var hx: float = float(p["hx"])
					var hy: float = float(p["hy"])
					var limit_x: float = float(p["half_w"]) + player_r
					var h_min_y: float = hy - float(p["half_h"])
					var h_max_y: float = hy + float(p["half_h"])
					if absf(px - hx) <= limit_x and p_max_y > h_min_y and p_min_y < h_max_y:
						var hv_x: float = float(p.get("ang_vel", 0.0)) * float(p["arm_len"]) * cos(float(p["angle"]))
						var dx_hit: float = px - hx
						var is_side_hit: bool = (absf(pz - pen_z) < float(p["half_z"]) * 0.85) or ((dx_hit * hv_x) > 0.0 and absf(dx_hit) > float(p["half_w"]) * 0.45)
						if is_side_hit and absf(hv_x) > 1.2:
							# 侧面撞击：沿摆锤扫动方向大力横扫，直接把玩家撞下悬崖！
							var swing_dir: float = 1.0 if hv_x >= 0.0 else -1.0
							m["vx"] = swing_dir * 14.8
							m["vy"] = 3.2
							m["grounded"] = false
							m["pendulum_cd"] = 0.55
							m["shoved_anim_t"] = 0.45
							_spawn_gear_sparks(Vector3(px, p_min_y + 0.85, pz), Vector3(swing_dir, 0.35, 0.0).normalized(), 14, 4.5, 11.5, 1.35)
							if bool(m.get("has_item", false)):
								_drop_player_item(m)
							if bool(m["is_local"]):
								_shake_trauma = maxf(_shake_trauma, 0.40)
								_show_banner("被大摆锤侧面撞飞，小心跌落悬崖！", Color("#ff8844"), 1.8)
						else:
							# 正面撞击：仅阻挡前进，不会把人撞下悬崖
							var push_z: float = -1.0 if pz <= pen_z else 1.0
							m["z"] = pen_z + push_z * (limit_z + 0.08)
							m["vz"] = push_z * 2.2
							pz = float(m["z"])
						break

		# 2. 失控工业大齿轮（触碰首名玩家即将其送回出生点，持装原地掉落，且大齿轮当场碎裂消失）
		if float(m["invuln"]) > 0.0:
			continue
		for gi in range(_obstacles.size() - 1, -1, -1):
			var obs: Dictionary = _obstacles[gi]
			if str(obs.get("phase", "roll")) == "drop" and float(obs.get("y", 9.0)) > p_max_y + GEAR_RADIUS * 0.65:
				continue
			var gx: float = float(obs["x"])
			var gz: float = float(obs["z"])
			if absf(px - gx) > float(obs.get("half_x", 0.62)) + player_r:
				continue
			if absf(pz - gz) > float(obs.get("half_z", GEAR_RADIUS)) + player_r:
				continue
			var hit_obs_id: int = int(obs["id"])
			_trigger_gear_death(pid, m)
			_destroy_gear_obstacle(hit_obs_id, true, Vector3(gx, GEAR_RADIUS, gz))
			if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_destroy_gear.rpc(hit_obs_id, gx, gz)
			break


# ---------------------------------------------------------------------------
# 玩家移动、悬崖坠落、拿头盔、坐过山车与正前方推搡抢夺
# ---------------------------------------------------------------------------
func _step_players(delta: float) -> void:
	var outer_x_bound: float = _coaster_x_abs() - 0.85

	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]):
			continue

		m["shove_cd"] = maxf(0.0, float(m["shove_cd"]) - delta)
		m["invuln"] = maxf(0.0, float(m["invuln"]) - delta)
		m["steal_grace"] = maxf(0.0, float(m.get("steal_grace", 0.0)) - delta)
		m["pendulum_cd"] = maxf(0.0, float(m.get("pendulum_cd", 0.0)) - delta)
		m["shove_anim_t"] = maxf(0.0, float(m.get("shove_anim_t", 0.0)) - delta)
		m["shoved_anim_t"] = maxf(0.0, float(m.get("shoved_anim_t", 0.0)) - delta)
		m["stun_timer"] = maxf(0.0, float(m.get("stun_timer", 0.0)) - delta)
		m["boost_timer"] = maxf(0.0, float(m.get("boost_timer", 0.0)) - delta)
		m["spring_cd"] = maxf(0.0, float(m.get("spring_cd", 0.0)) - delta)
		m["coyote_timer"] = maxf(0.0, float(m.get("coyote_timer", 0.0)) - delta)

		if bool(m.get("dying", false)):
			m["death_timer"] = float(m.get("death_timer", 0.0)) - delta
			if float(m["death_timer"]) <= 0.0:
				_respawn_at_start(pid, "")
			else:
				_update_visual(pid, delta)
			continue

		if int(m.get("riding_coaster", -1)) >= 0:
			_update_visual(pid, delta)
			continue

		var move_world := Vector2.ZERO
		var want_jump := false
		var want_crouch := false
		var want_shove := false
		var want_gadget := false

		if bool(m["is_local"]):
			var loc := _read_local_input(delta)
			move_world = loc["dir"]
			want_jump = bool(loc["jump"])
			want_crouch = bool(loc["crouch"])
			want_shove = bool(loc["shove"])
			want_gadget = bool(loc["gadget"])
		elif bool(m.get("is_bot", false)):
			var bot := _bot_think(pid, m, delta)
			move_world = bot["dir"]
			want_jump = bot["jump"]
			want_crouch = bot["crouch"]
			want_shove = bot["shove"]
			want_gadget = bot["gadget"]
		else:
			var r_in: Dictionary = _remote_inputs.get(pid, {})
			move_world = r_in.get("dir", Vector2.ZERO)
			m["yaw"] = float(r_in.get("yaw", float(m.get("yaw", 0.0))))
			want_jump = bool(r_in.get("jump", false))
			want_crouch = bool(r_in.get("crouch", false))
			want_shove = bool(r_in.get("shove", false))
			want_gadget = bool(r_in.get("gadget", false))
			if not r_in.is_empty():
				r_in["jump"] = false
				r_in["shove"] = false
				r_in["gadget"] = false
				_remote_inputs[pid] = r_in

		var is_stunned: bool = float(m.get("stun_timer", 0.0)) > 0.0
		if is_stunned:
			move_world = Vector2.ZERO
			want_jump = false
			want_crouch = false
			want_shove = false
			want_gadget = false

		if want_shove and float(m["shove_cd"]) <= 0.0:
			_do_shove(pid, m)
		if want_gadget and not str(m.get("gadget", "")).is_empty():
			_use_gadget(pid, m)

		want_jump = false
		want_crouch = false
		m["crouching"] = false
		var is_crouching_pre: bool = false
		var carrying := bool(m.get("has_item", false))
		var cur_spd: float = (CARRY_CROUCH_SPEED if carrying else CROUCH_RUN_SPEED) if is_crouching_pre else (CARRY_RUN_SPEED if carrying else BASE_RUN_SPEED)
		if float(m.get("boost_timer", 0.0)) > 0.0:
			cur_spd *= BOOST_SPEED_MULT

		var can_jump: bool = bool(m["grounded"]) or float(m.get("coyote_timer", 0.0)) > 0.0
		var just_jumped := false
		if want_jump and can_jump:
			m["vy"] = JUMP_VELOCITY
			m["grounded"] = false
			m["coyote_timer"] = 0.0
			m["crouching"] = false
			# 起跳瞬间锁定水平惯性速度，空中无法反向拉回控制
			var jump_spd: float = (CARRY_RUN_SPEED if carrying else BASE_RUN_SPEED) * (BOOST_SPEED_MULT if float(m.get("boost_timer", 0.0)) > 0.0 else 1.0)
			m["air_move_vel"] = move_world * jump_spd
			just_jumped = true
		else:
			m["crouching"] = want_crouch and bool(m["grounded"])

		var eff_move_vel: Vector2
		if bool(m["grounded"]):
			eff_move_vel = move_world * cur_spd
			m["air_move_vel"] = eff_move_vel
			m["dir"] = move_world
			if move_world.length_squared() > 0.01:
				var fdir: Vector2 = move_world.normalized()
				m["facing_dir"] = fdir
				m["yaw"] = atan2(fdir.x, fdir.y)
		else:
			# 空中保持起跳/离地时的水平惯性，禁止空中变向或倒回
			eff_move_vel = m.get("air_move_vel", Vector2.ZERO) as Vector2
			if just_jumped and move_world.length_squared() > 0.01:
				var jfdir: Vector2 = move_world.normalized()
				m["facing_dir"] = jfdir
				m["yaw"] = atan2(jfdir.x, jfdir.y)
			m["dir"] = eff_move_vel.normalized() if eff_move_vel.length_squared() > 0.05 else Vector2.ZERO

		var dx: float = eff_move_vel.x * delta
		var dz: float = eff_move_vel.y * delta

		if float(m["oil_slide"]) > 0.0:
			var odir: Vector2 = m.get("oil_dir", Vector2(0.0, 1.0))
			dx += odir.x * float(m["oil_slide"]) * delta
			dz += odir.y * float(m["oil_slide"]) * delta
			m["oil_slide"] = maxf(0.0, float(m["oil_slide"]) - delta * 3.5)

		dx += float(m["vx"]) * delta
		dz += float(m["vz"]) * delta
		m["vx"] = lerpf(float(m["vx"]), 0.0, delta * 5.2)
		m["vz"] = lerpf(float(m["vz"]), 0.0, delta * 5.2)

		var prev_x: float = float(m["x"])
		var prev_z: float = float(m["z"])
		var prev_y: float = float(m["y"])
		var was_grounded: bool = bool(m["grounded"])

		var cand_x: float = clampf(prev_x + dx, -outer_x_bound, outer_x_bound)
		var cand_z: float = clampf(prev_z + dz, 0.5, TRACK_DEPTH - 0.6)

		# 正常平台物理：若已跌落到台面以下（y < -0.18），不能横向穿墙走回岩壁/地板内部；但在台面高度附近仍可正常跳跃救回！
		if prev_y < -0.18:
			m["x"] = cand_x
			m["z"] = cand_z
			if _on_bridge_or_ground(m):
				m["x"] = prev_x
				m["z"] = prev_z
		else:
			m["x"] = cand_x
			m["z"] = cand_z

		m["vy"] = float(m["vy"]) + GRAVITY * delta
		m["y"] = prev_y + float(m["vy"]) * delta
		var on_ground: bool = _on_bridge_or_ground(m)
		if on_ground and prev_y >= -0.15 and float(m["vy"]) <= 0.0:
			if float(m["y"]) <= 0.0:
				m["y"] = 0.0
				m["vy"] = 0.0
				m["grounded"] = true
				m["coyote_timer"] = COYOTE_TIME
		else:
			if was_grounded and not on_ground and float(m["vy"]) <= 0.0:
				m["coyote_timer"] = COYOTE_TIME
			m["grounded"] = false
			if float(m["y"]) < -0.65 and bool(m.get("has_item", false)):
				_drop_player_item(m)
			if float(m["y"]) <= -3.6:
				_respawn_at_start(pid, "跌落悬崖，已返回起点！")
				continue

		_check_airdrop_pickup(m)
		_check_item_pickup(pid, m)
		_check_coaster_boarding(pid, m)

		_update_visual(pid, delta)

	_update_tp_camera(delta)


func _check_item_pickup(_pid: int, m: Dictionary) -> void:
	if not _pedestal_available or bool(m.get("has_item", false)):
		return
	var dist := Vector2(float(m["x"]), float(m["z"]) - ITEM_PEDESTAL_Z).length()
	if dist <= ITEM_PICKUP_RADIUS:
		m["has_item"] = true
		m["steal_grace"] = STEAL_GRACE_TIME
		_pedestal_available = false
		_pedestal_cd = PEDESTAL_RESPAWN_TIME
		if bool(m["is_local"]):
			if _free_coaster_count() > 0:
				_show_banner("拿到三角障碍头盔！快坐上左右两侧悬崖过山车！", Color("#ffcf70"), 2.6)
			else:
				_show_banner("拿到头盔！过山车正忙，请等待空车并防备他人推搡抢盔！", Color("#ff9d47"), 2.8)


func _check_coaster_boarding(pid: int, m: Dictionary) -> void:
	if not bool(m.get("alive", true)) or bool(m.get("dying", false)):
		return
	if not bool(m.get("has_item", false)) or int(m.get("riding_coaster", -1)) >= 0:
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	if pz < COASTER_BOARD_Z - 3.2:
		return
	for i in range(_side_coasters.size()):
		var c: Dictionary = _side_coasters[i]
		if str(c["state"]) != "idle_far":
			continue
		var d := Vector2(px - float(c["x"]), pz - float(c["z"])).length()
		if d <= COASTER_BOARD_RADIUS:
			c["state"] = "riding_back"
			c["rider_pid"] = pid
			m["riding_coaster"] = i
			m["coaster_ammo"] = 1
			m["cannon_cd"] = 0.0
			m["bot_fire_delay"] = randf_range(0.8, 1.8)
			m["x"] = float(c["x"])
			m["z"] = float(c["z"])
			m["y"] = 0.38
			m["vx"] = 0.0
			m["vz"] = 0.0
			m["crouching"] = false
			if bool(m["is_local"]):
				_enter_turret_mode()
				_show_banner("已坐上过山车！移动鼠标瞄准跑道，左键发射唯一 1 枚炮弹！", Color("#7affb4"), 3.2)
			break


func _bot_think(pid: int, m: Dictionary, delta: float) -> Dictionary:
	var x: float = float(m["x"])
	var z: float = float(m["z"])
	var rw_half: float = _runway_half_w()
	var has_item: bool = bool(m.get("has_item", false))
	var skill: float = float(m.get("bot_skill", 0.72))
	var jitter: float = float(m.get("bot_react_jitter", 0.0))
	m["bot_jump_cd"] = maxf(0.0, float(m.get("bot_jump_cd", 0.0)) - delta)
	m["bot_lane_timer"] = float(m.get("bot_lane_timer", 2.0)) - delta
	if float(m["bot_lane_timer"]) <= 0.0:
		m["bot_lane_timer"] = randf_range(1.6, 3.8)
		m["bot_lane_x"] = randf_range(-rw_half + 0.95, rw_half - 0.95)
		m["bot_react_jitter"] = randf_range(-0.22, 0.28)

	var dir := Vector2(0.0, 1.0)
	var want_jump := false
	var want_crouch := false
	var want_shove := false

	if has_item:
		# 拿到装备后：优先冲向最近空闲悬崖过山车；若过山车忙碌则在安全区绕圈风筝追兵
		var target_c: Dictionary = {}
		var best_cd := 999.0
		for c in _side_coasters:
			if str(c["state"]) == "idle_far":
				var d := Vector2(float(c["x"]) - x, float(c["z"]) - z).length()
				if d < best_cd:
					best_cd = d
					target_c = c
		if not target_c.is_empty():
			var to_c := Vector2(float(target_c["x"]) - x, float(target_c["z"]) - z)
			dir = to_c.normalized() if to_c.length() > 0.1 else Vector2.ZERO
		else:
			# 躲开最近的无装备追兵，同时保持在远端站台安全范围内
			var evade := Vector2.ZERO
			for opid in _meta:
				if opid == pid:
					continue
				var om: Dictionary = _meta[opid]
				if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0:
					continue
				var away := Vector2(x - float(om["x"]), z - float(om["z"]))
				var dist_o := away.length()
				if dist_o > 0.05 and dist_o < 3.6:
					evade += away.normalized() * (3.6 - dist_o)
			var wait_p := Vector2(sin(_elapsed * 1.35 + float(pid) * 1.3) * (rw_half * 0.65), COASTER_BOARD_Z - 0.6)
			var to_w := wait_p - Vector2(x, z)
			var comb := (to_w.normalized() if to_w.length() > 0.35 else Vector2.ZERO) + evade * 0.65
			dir = comb.normalized() if comb.length() > 0.1 else Vector2.ZERO
	else:
		# 优先抢捡附近掉落在地上的装备
		var grabbed_drop := false
		var best_drop_d := 9.0
		var best_drop_pos := Vector2.ZERO
		for d_item in _dropped_items:
			if float(d_item.get("age", 0.0)) < DROPPED_ITEM_PROTECT * 0.5:
				continue
			var dp_i := Vector2(float(d_item["x"]) - x, float(d_item["z"]) - z)
			var dd := dp_i.length()
			if dd < best_drop_d:
				best_drop_d = dd
				best_drop_pos = dp_i
				grabbed_drop = true
		if grabbed_drop:
			dir = best_drop_pos.normalized() if best_drop_pos.length() > 0.12 else Vector2.ZERO
		# 前进段：优先贴近前方亮起的加速钢板，否则沿各自偏好车道推进
		var lane_x: float = float(m.get("bot_lane_x", 0.0))
		if not grabbed_drop and z < 38.5:
			var target_x: float = lane_x
			for pad in _boost_pads:
				if not bool(pad.get("active", false)):
					continue
				var pdz_b: float = float(pad["z"]) - z
				if pdz_b > -0.5 and pdz_b < 5.5 and skill > 0.55:
					target_x = float(pad["x"])
					break
			if absf(x - target_x) > 0.35:
				dir.x = clampf((target_x - x) * 0.95, -0.85, 0.85)
			if z >= 25.0 and z <= ZONE_C_END + 0.5:
				# 在 3 条无缝横向传送带上：主动反向微调抵消侧推（无需跳跃）
				for blk in _bridge_blocks:
					if absf(z - float(blk["z"])) <= float(blk["half_l"]) + 0.15:
						var pdir_b: float = float(blk.get("push_dir", 0.0))
						dir.x = clampf(dir.x - pdir_b * (0.68 + skill * 0.26), -1.0, 1.0)
						break
		else:
			# 抵达远端祭坛区：有装备冲祭坛，无装备则追击持盔者并贴身正前方推搡抢夺
			if _pedestal_available:
				var to_ped := Vector2(-x, ITEM_PEDESTAL_Z - z)
				dir = to_ped.normalized() if to_ped.length() > 0.18 else Vector2.ZERO
			else:
				var best_carrier: Dictionary = {}
				var best_d := 14.0
				for opid in _meta:
					if opid == pid:
						continue
					var om: Dictionary = _meta[opid]
					if bool(om["alive"]) and not bool(om.get("dying", false)) and bool(om.get("has_item", false)) and int(om.get("riding_coaster", -1)) < 0:
						var od := Vector2(float(om["x"]) - x, float(om["z"]) - z).length()
						if od < best_d:
							best_d = od
							best_carrier = om
				if not best_carrier.is_empty():
					var to_t := Vector2(float(best_carrier["x"]) - x, float(best_carrier["z"]) - z)
					dir = to_t.normalized() if to_t.length() > 0.15 else Vector2.ZERO
					var f_dir: Vector2 = (m.get("facing_dir", Vector2(0.0, 1.0)) as Vector2).normalized()
					if best_d <= SHOVE_RANGE - 0.08 and float(m["shove_cd"]) <= 0.0 and dir.dot(f_dir) >= 0.72:
						want_shove = true
				else:
					var idle_p := Vector2(sin(_elapsed * 0.9 + float(pid) * 1.7) * 1.9, ITEM_PEDESTAL_Z - 1.4)
					var to_i := idle_p - Vector2(x, z)
					dir = to_i.normalized() if to_i.length() > 0.45 else Vector2.ZERO

		# 保持远离悬崖边缘（模拟真人不敢贴崖边走）
		if z > 6.0 and z < ZONE_C_END + 1.0:
			if x > rw_half - 0.90:
				dir.x = minf(dir.x, -0.75)
			elif x < -rw_half + 0.90:
				dir.x = maxf(dir.x, 0.75)

	# 躲避同列空投/滚来的工业大齿轮（提前向相邻安全列横向变道，保留拟人化反应距离）
	var gear_react_z: float = 13.0 + skill * 9.0
	for obs in _obstacles:
		var gx: float = float(obs["x"])
		var gz: float = float(obs["z"])
		var dz: float = gz - z
		if dz < -1.1 or dz > gear_react_z:
			continue
		if absf(x - gx) < 1.38:
			var evade_dir: float = 1.0 if (x >= gx and gx < rw_half - 1.45) or (gx <= -rw_half + 1.45) else -1.0
			dir.x = clampf(evade_dir * 0.98, -1.0, 1.0)
			break

	# 躲避大摆锤侧面撞击：预判摆锤扫过位置，必要时短暂停步或侧移绕开
	for p in _pendulums:
		var pdz: float = float(p["z"]) - z
		if pdz > -0.6 and pdz < 4.4:
			var lookahead: float = 0.22 + (1.0 - skill) * 0.12
			var pred_ang: float = sin((_elapsed + lookahead) * float(p["speed"]) + float(p["phase"])) * float(p["max_angle"])
			var pred_hx: float = sin(pred_ang) * float(p["arm_len"])
			var pred_hy: float = PENDULUM_PIVOT_Y - cos(pred_ang) * float(p["arm_len"])
			if pred_hy < 2.35 and absf(x - pred_hx) < float(p["half_w"]) + 1.05:
				var evade_side := 1.0 if (x >= pred_hx and pred_hx < rw_half - 1.3) or (pred_hx <= -rw_half + 1.3) else -1.0
				dir.x = clampf(evade_side * 0.95, -1.0, 1.0)
				if pdz > 0.6 and pdz < 2.2:
					dir.y *= 0.25
				break

	# 近身贴脸正前方推搡抢盔或骚扰对手
	if not want_shove and float(m["shove_cd"]) <= 0.0:
		var f_dir2: Vector2 = (m.get("facing_dir", Vector2(0.0, 1.0)) as Vector2).normalized()
		for opid in _meta:
			if opid == pid:
				continue
			var om: Dictionary = _meta[opid]
			if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0 or float(om.get("invuln", 0.0)) > 0.0:
				continue
			var dp := Vector2(float(om["x"]) - x, float(om["z"]) - z)
			var dist := dp.length()
			if dist > 0.05 and dist <= SHOVE_RANGE - 0.08 and (dp / dist).dot(f_dir2) >= 0.78:
				if bool(om.get("has_item", false)) and randf() < 0.65:
					want_shove = true
					break
				elif randf() < 0.04:
					want_shove = true
					break

	return {"dir": dir.limit_length(1.0), "jump": want_jump, "crouch": want_crouch, "shove": want_shove, "gadget": false}


func _respawn_at_start(pid: int, reason_msg: String = "") -> void:
	if not _meta.has(pid):
		return
	var m: Dictionary = _meta[pid]
	if not bool(m["alive"]):
		return

	m["dying"] = false
	m["death_timer"] = 0.0
	m["has_item"] = false
	m["riding_coaster"] = -1
	m["coaster_ammo"] = 0
	m["x"] = float(m["spawn_x"])
	m["z"] = float(m["spawn_z"])
	m["y"] = 0.0
	m["vx"] = 0.0
	m["vz"] = 0.0
	m["vy"] = 0.0
	m["grounded"] = true
	m["coyote_timer"] = 0.0
	m["air_move_vel"] = Vector2.ZERO
	m["spring_cd"] = 0.0
	m["crouching"] = false
	m["oil_slide"] = 0.0
	m["boost_timer"] = 0.0
	m["pendulum_cd"] = 0.0
	m["facing_dir"] = Vector2(0.0, 1.0)
	m["yaw"] = 0.0
	m["invuln"] = INVULN_DURATION
	m["respawns"] = int(m["respawns"]) + 1

	_update_visual(pid, 0.016)
	if bool(m["is_local"]):
		_exit_turret_mode()
		if not reason_msg.is_empty():
			_shake_trauma = maxf(_shake_trauma, 0.40)
			_show_banner(reason_msg, Color("#ff6b5b"), 2.0)
		_update_tp_camera(0.016)


func _do_shove(pid: int, m: Dictionary) -> void:
	m["shove_cd"] = SHOVE_COOLDOWN
	m["shove_anim_t"] = 0.36

	var sx: float = float(m["x"])
	var sz: float = float(m["z"])
	# 直接读取角色视觉节点当前真实的朝向角，确保推人方向与角色正面对准完全一致
	var aim_dir: Vector2 = m.get("facing_dir", Vector2(0.0, 1.0))
	var vis_node := m.get("visual", null) as Node3D
	if vis_node != null and is_instance_valid(vis_node):
		var vyaw: float = vis_node.rotation.y
		aim_dir = Vector2(sin(vyaw), cos(vyaw))
	elif aim_dir.length_squared() < 0.05:
		var fyaw: float = float(m.get("yaw", 0.0))
		aim_dir = Vector2(sin(fyaw), cos(fyaw))
	aim_dir = aim_dir.normalized()

	var hit_any := false
	var stolen_msg := ""

	for opid in _meta:
		if opid == pid:
			continue
		var om: Dictionary = _meta[opid]
		if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0 or float(om.get("invuln", 0.0)) > 0.0:
			continue
		var sy: float = float(m.get("y", 0.0))
		var oy: float = float(om.get("y", 0.0))
		if absf(oy - sy) > SHOVE_MAX_DY:
			continue
		var delta_p := Vector2(float(om["x"]) - sx, float(om["z"]) - sz)
		var dist := delta_p.length()
		if dist <= SHOVE_RANGE and dist > 0.05:
			var to_target: Vector2 = delta_p / dist
			# 严格近身正前方判定（距离 <= 1.25m、dot >= 0.82 约 ±35°、横向偏差 <= 0.55m）
			var lat_off: float = absf(aim_dir.x * delta_p.y - aim_dir.y * delta_p.x)
			if to_target.dot(aim_dir) < SHOVE_MIN_DOT or lat_off > SHOVE_LAT_MAX:
				continue
			var push: Vector2 = aim_dir
			om["vx"] = push.x * SHOVE_FORCE
			om["vz"] = push.y * SHOVE_FORCE
			om["stun_timer"] = SHOVE_STUN_DURATION
			om["shoved_anim_t"] = SHOVE_STUN_DURATION
			hit_any = true

			if bool(om.get("has_item", false)) and not bool(m.get("has_item", false)) and float(om.get("steal_grace", 0.0)) <= 0.0:
				om["has_item"] = false
				m["has_item"] = true
				m["steal_grace"] = STEAL_GRACE_TIME
				stolen_msg = "成功推搡抢到三角障碍头盔！快坐上过山车！"
				if bool(om["is_local"]):
					_shake_trauma = maxf(_shake_trauma, 0.42)
					_show_banner("头盔被对手推搡抢走了！快抢回来！", Color("#ff7744"), 2.2)
			else:
				if bool(om["is_local"]):
					_shake_trauma = maxf(_shake_trauma, 0.22)

	if hit_any and bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.22)
		if not stolen_msg.is_empty():
			_show_banner(stolen_msg, Color("#6effa8"), 2.4)


func _use_gadget(pid: int, m: Dictionary) -> void:
	var gtype: String = str(m.get("gadget", ""))
	m["gadget"] = ""
	if _fx_root == null:
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	var aim_dir: Vector2 = m.get("facing_dir", Vector2(0.0, 1.0))
	if aim_dir.length_squared() < 0.05:
		aim_dir = Vector2(0.0, 1.0)
	aim_dir = aim_dir.normalized()

	if gtype == "chicken":
		var mat := _pbr_mat(Color(1.0, 0.88, 0.1), 0.3, 0.1, 0, 0.08, 2.0, Color(1.0, 0.8, 0.0), 1.5)
		var drop_p := Vector2(px, pz) + aim_dir * 0.9
		var node := _cyl(_fx_root, 0.24, 0.30, 0.65, Vector3(drop_p.x, 0.35, drop_p.y), mat, "", 14)
		_gadgets.append({"type": "chicken", "node": node, "x": drop_p.x, "z": drop_p.y, "timer": 0.0, "shrieking": false, "owner": pid})

	elif gtype == "oil":
		if not _mat_cache.has("gadget_oil"):
			_mat_cache["gadget_oil"] = _pbr_mat(Color(0.05, 0.06, 0.08), 0.10, 0.88, 808, 0.2, 1.0, Color(0.14, 0.12, 0.24), 0.35, 0.92)
		var mat: Material = _mat_cache["gadget_oil"]
		var drop_p := Vector2(px, pz) - aim_dir * 0.7
		var node := _cyl(_fx_root, 1.9, 1.9, 0.02, Vector3(drop_p.x, 0.02, drop_p.y), mat, "", 24)
		_gadgets.append({"type": "oil", "node": node, "x": drop_p.x, "z": drop_p.y, "timer": 0.0, "owner": pid})

	elif gtype == "spring":
		var mat := _pbr_mat(Color(0.36, 0.34, 0.33), 0.4, 0.75, 0, 0.1, 1.0, Color(0.95, 0.45, 0.1), 0.6, 0.8)
		var node := _box(_fx_root, Vector3(1.35, 0.05, 1.35), Vector3(px, 0.03, pz), mat)
		_gadgets.append({"type": "spring", "node": node, "x": px, "z": pz, "timer": 0.0, "owner": pid})

	elif gtype == "plunger":
		var best_pid: int = -1
		var best_score: float = 11.5
		for opid in _meta:
			if opid == pid:
				continue
			var om: Dictionary = _meta[opid]
			if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0:
				continue
			var to_target := Vector2(float(om["x"]) - px, float(om["z"]) - pz)
			var dist := to_target.length()
			if dist > 0.5 and dist < best_score and to_target.normalized().dot(aim_dir) > 0.70:
				best_score = dist
				best_pid = opid
		if best_pid != -1:
			var target_m: Dictionary = _meta[best_pid]
			target_m["vx"] = -aim_dir.x * 11.5
			target_m["vz"] = -aim_dir.y * 11.5
			_spawn_tracer(Vector3(px, 1.1, pz), Vector3(float(target_m["x"]), 1.1, float(target_m["z"])), Color(0.95, 0.32, 0.22))
		else:
			var end_p := Vector2(px, pz) + aim_dir * 8.5
			_spawn_tracer(Vector3(px, 1.1, pz), Vector3(end_p.x, 1.1, end_p.y), Color(0.95, 0.32, 0.22))


func _step_gadgets(delta: float) -> void:
	for i in range(_gadgets.size() - 1, -1, -1):
		var g: Dictionary = _gadgets[i]
		g["timer"] = float(g["timer"]) + delta
		var gtype: String = str(g["type"])
		var gx: float = float(g["x"])
		var gz: float = float(g["z"])
		var node: Node3D = g["node"]

		if gtype == "chicken":
			if float(g["timer"]) >= 1.2 and not bool(g["shrieking"]):
				g["shrieking"] = true
			if bool(g["shrieking"]) and is_instance_valid(node):
				node.scale = Vector3.ONE * (1.0 + sin(_elapsed * 34.0) * 0.28)
			if float(g["timer"]) >= 4.8:
				if is_instance_valid(node):
					node.queue_free()
				_gadgets.remove_at(i)

		elif gtype == "oil":
			for pid in _meta:
				var m: Dictionary = _meta[pid]
				if bool(m["alive"]) and not bool(m.get("dying", false)) and int(m.get("riding_coaster", -1)) < 0 and bool(m["grounded"]):
					if Vector2(float(m["x"]) - gx, float(m["z"]) - gz).length() <= 1.85:
						m["oil_slide"] = maxf(float(m["oil_slide"]), SLIDE_OIL)
						var d: Vector2 = m.get("dir", Vector2(0.0, 1.0))
						if d.length_squared() > 0.05:
							m["oil_dir"] = d.normalized()
			if float(g["timer"]) >= 9.0:
				if is_instance_valid(node):
					node.queue_free()
				_gadgets.remove_at(i)

		elif gtype == "spring":
			var triggered := false
			for pid in _meta:
				if pid == int(g["owner"]) and float(g["timer"]) < 1.2:
					continue
				var m: Dictionary = _meta[pid]
				if bool(m["alive"]) and not bool(m.get("dying", false)) and int(m.get("riding_coaster", -1)) < 0:
					if absf(float(m["x"]) - gx) < 0.85 and absf(float(m["z"]) - gz) < 0.85 and float(m["y"]) <= 0.6:
						m["crouching"] = false
						m["vy"] = 10.5
						m["grounded"] = false
						m["vz"] = 7.5
						m["vx"] = randf_range(-4.0, 4.0)
						triggered = true
						break
			if triggered or float(g["timer"]) >= 14.0:
				if is_instance_valid(node):
					node.queue_free()
				_gadgets.remove_at(i)


func _check_airdrop_pickup(m: Dictionary) -> void:
	if not str(m.get("gadget", "")).is_empty():
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	for i in range(_airdrops.size() - 1, -1, -1):
		var ad: Dictionary = _airdrops[i]
		if Vector2(px - float(ad["x"]), pz - float(ad["z"])).length() <= 1.2:
			m["gadget"] = GADGET_KEYS[randi() % GADGET_KEYS.size()]
			if is_instance_valid(ad["node"]):
				(ad["node"] as Node).queue_free()
			_airdrops.remove_at(i)
			break


func _on_bridge_or_ground(m: Dictionary) -> bool:
	var x: float = float(m["x"])
	var z: float = float(m["z"])
	var deck_half: float = _coaster_x_abs() + 0.95
	var rw_half: float = _runway_half_w()

	# 起点悬崖大平台 & 远端夺盔大平台（含连接两侧过山车登车台）
	if z <= 6.2 or z >= ZONE_C_END:
		return absf(x) <= deck_half

	# 中段临崖栈道：对齐实际跑道边缘，走出边缘进入正常下坠（土狼时间内可跳回）
	if z < ZONE_B_END:
		return absf(x) <= rw_half

	# 尽头前 3 条横向传送带段：对齐实际带面边缘，踏入前后缝隙或滑出左右边即自然下坠
	for blk in _bridge_blocks:
		if absf(x) <= float(blk["half_w"]) and absf(z - float(blk["z"])) <= float(blk["half_l"]) + 0.06:
			return true
	return false


# ---------------------------------------------------------------------------
# 相机控制：步行固定默认视角 / 乘过山车切换为面向跑道中央的鼠标瞄准炮台视角
# ---------------------------------------------------------------------------
func _update_tp_camera(delta: float) -> void:
	if _cam == null:
		return
	var local_m: Dictionary = {}
	for pid in _meta:
		if bool(_meta[pid]["is_local"]):
			local_m = _meta[pid]
			break
	if local_m.is_empty():
		return

	_shake_trauma = maxf(0.0, _shake_trauma - delta * 1.45)
	var shake := Vector3.ZERO
	if _shake_trauma > 0.0:
		var mag := _shake_trauma * _shake_trauma * 0.14
		shake = Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)

	var rc: int = int(local_m.get("riding_coaster", -1))
	if rc >= 0 and rc < _side_coasters.size():
		# 乘坐过山车时：第一人称炮手视角（隐藏本地角色背影），相机位于黑铁火炮正上方便于无遮挡瞄准
		var c: Dictionary = _side_coasters[rc]
		var aim: Vector3 = _local_turret_aim_dir(rc)
		var cam_pos := Vector3(float(c["x"]) + float(c["facing_inward"]) * 0.12, 1.56, float(c["z"]))
		_cam.position = _cam.position.lerp(cam_pos, clampf(delta * 14.0, 0.0, 1.0)) + shake
		_cam.look_at(_cam.position + aim * 12.0, Vector3.UP)

		# 同步旋转过山车上的 3D 炮管朝向准心，并控制待发黑色炮弹显隐（冷却完毕重新装填显示）
		var cannon := c.get("cannon", null) as Node3D
		if is_instance_valid(cannon):
			var base_yaw: float = PI * 0.5 if rc == 0 else -PI * 0.5
			cannon.rotation.y = base_yaw + _turret_yaw_off
			cannon.rotation.x = -_turret_pitch
		var loaded_ball := c.get("loaded_ball", null) as Node3D
		if is_instance_valid(loaded_ball):
			loaded_ball.visible = (float(local_m.get("cannon_cd", 0.0)) <= 0.0)
		return

	# 步行状态：完全固定默认第三人称视角（鼠标不能切换视角）
	var px := float(local_m["x"])
	var py := float(local_m.get("y", 0.0))
	var pz := float(local_m["z"])
	var is_crouching := bool(local_m.get("crouching", false))

	var look_y := py + (0.95 if is_crouching else 1.40)
	var focus := Vector3(px, look_y, pz)
	var horiz_dist: float = TP_CAM_DIST * cos(TP_CAM_PITCH)
	var vert_off: float = TP_CAM_HEIGHT - sin(TP_CAM_PITCH) * TP_CAM_DIST * 0.50
	var desired := Vector3(px, maxf(1.20, py + vert_off), pz - horiz_dist)

	_cam.position = _cam.position.lerp(desired, clampf(delta * 14.0, 0.0, 1.0)) + shake
	if _cam.position.distance_to(focus) > 0.15:
		_cam.look_at(focus, Vector3.UP)


func _update_visual(pid: int, delta: float) -> void:
	if not (_actors.get(pid) is Node3D):
		return
	var m: Dictionary = _meta[pid]
	var actor := _actors[pid] as Node3D
	actor.position = Vector3(float(m["x"]), float(m["y"]), float(m["z"]))

	var is_dying := bool(m.get("dying", false))
	var is_riding := int(m.get("riding_coaster", -1)) >= 0
	var is_crouching := bool(m.get("crouching", false))
	var is_invuln := float(m["invuln"]) > 0.0
	var has_item := bool(m.get("has_item", false))
	var is_local := bool(m.get("is_local", false))
	var visual := m["visual"] as Node3D
	if visual != null:
		if is_riding and is_local:
			visual.visible = false
		else:
			visual.visible = (int(floor(_elapsed * 16.0)) % 2) == 0 if (is_invuln and not is_dying) else true

		if is_dying:
			visual.scale.y = lerpf(visual.scale.y, 1.0, clampf(delta * 12.0, 0.0, 1.0))
			visual.rotation.x = lerp_angle(visual.rotation.x, deg_to_rad(88.0), clampf(delta * 16.0, 0.0, 1.0))
			visual.position.y = lerpf(visual.position.y, 0.22, clampf(delta * 16.0, 0.0, 1.0))
		elif is_riding:
			visual.scale.y = lerpf(visual.scale.y, 0.80, clampf(delta * 14.0, 0.0, 1.0))
			visual.rotation.x = lerp_angle(visual.rotation.x, 0.0, clampf(delta * 14.0, 0.0, 1.0))
			var rc_i: int = int(m.get("riding_coaster", 0))
			var look_in_yaw: float = PI * 0.5 if rc_i == 0 else -PI * 0.5
			visual.rotation.y = lerp_angle(visual.rotation.y, look_in_yaw, clampf(delta * 14.0, 0.0, 1.0))
			visual.position.y = 0.0
		else:
			var target_scale_y: float = 0.56 if is_crouching else 1.0
			var target_pitch: float = deg_to_rad(14.0) if is_crouching else 0.0
			visual.scale.y = lerpf(visual.scale.y, target_scale_y, clampf(delta * 16.0, 0.0, 1.0))
			visual.rotation.x = lerp_angle(visual.rotation.x, target_pitch, clampf(delta * 16.0, 0.0, 1.0))
			visual.position.y = 0.0
			visual.position.x = 0.0

			var dir: Vector2 = m.get("dir", Vector2.ZERO)
			if dir.length_squared() > 0.01:
				var yaw := atan2(dir.x, dir.y)
				m["yaw"] = yaw
				m["facing_dir"] = dir.normalized()
				visual.rotation.y = lerp_angle(visual.rotation.y, yaw, clampf(delta * 14.0, 0.0, 1.0))
			else:
				visual.rotation.y = lerp_angle(visual.rotation.y, float(m.get("yaw", 0.0)), clampf(delta * 10.0, 0.0, 1.0))

		if not _is_server_sim:
			m["shove_anim_t"] = maxf(0.0, float(m.get("shove_anim_t", 0.0)) - delta)
			m["shoved_anim_t"] = maxf(0.0, float(m.get("shoved_anim_t", 0.0)) - delta)
		var shove_t: float = float(m.get("shove_anim_t", 0.0))
		var shoved_t: float = float(m.get("shoved_anim_t", 0.0))

		var ap = m.get("anim", null)
		if ap is AnimationPlayer and is_instance_valid(ap):
			var player_ap := ap as AnimationPlayer
			if is_dying or is_riding:
				player_ap.speed_scale = 1.0
				if player_ap.has_animation(&"mp_mod/idle") and player_ap.current_animation != &"mp_mod/idle":
					player_ap.play(&"mp_mod/idle", 0.08)
			elif shoved_t > 0.0 and player_ap.has_animation(&"mp_mod/shoved"):
				player_ap.speed_scale = 1.0
				if player_ap.current_animation != &"mp_mod/shoved":
					player_ap.play(&"mp_mod/shoved", 0.06)
			else:
				player_ap.speed_scale = 1.0
				var d_vec: Vector2 = m.get("dir", Vector2.ZERO)
				var want_run := (d_vec.length_squared() > 0.02 and bool(m["grounded"]))
				var target_anim := &"mp_mod/run" if (want_run and player_ap.has_animation(&"mp_mod/run")) else &"mp_mod/idle"
				if player_ap.has_animation(target_anim) and player_ap.current_animation != target_anim:
					player_ap.play(target_anim, 0.08)

		# 通过 Godot 4.5 SkeletonModifier3D 在 AnimationPlayer 之后强制驱动双臂正前方平推，绝不被覆盖
		var rig_node := visual.get_node_or_null("OfficialCharacterRig") as Node3D
		if rig_node != null:
			var sk_p := rig_node.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
			if sk_p != null:
				var smod := sk_p.get_node_or_null("ShoveArmModifier") as _ShoveArmModifier
				if smod == null:
					smod = _ShoveArmModifier.new()
					smod.name = "ShoveArmModifier"
					smod.visual_ref = visual
					sk_p.add_child(smod)
				smod.shove_weight = sin(clampf(shove_t / 0.36, 0.0, 1.0) * PI) if (shove_t > 0.0 and not is_dying and not is_riding) else 0.0
				smod.cannon_hold_weight = 1.0 if (is_riding and not is_dying) else 0.0
				smod.carry_weight = 1.0 if (has_item and not is_dying and not is_riding and shove_t <= 0.0) else 0.0

	var carry_node := m.get("carry_node", null) as Node3D
	if carry_node != null:
		carry_node.visible = has_item and not is_dying
		if carry_node.visible:
			carry_node.scale = Vector3(0.76, 0.76, 0.76)
			if is_riding:
				# 进入过山车后：装备稳稳放在过山车左侧（以乘车人面朝跑道视角为准），双手扶住炮弹/炮台
				var rc_idx: int = int(m.get("riding_coaster", 0))
				var f_in: float = 1.0 if rc_idx == 0 else -1.0
				var left_z: float = -f_in
				var look_yaw: float = PI * 0.5 if rc_idx == 0 else -PI * 0.5
				carry_node.position = Vector3(f_in * 0.10, 0.10, left_z * 0.46)
				carry_node.rotation = Vector3(0.0, look_yaw, 0.0)
			else:
				# 步行携带：精确吸附在角色左右手掌骨骼中点，双臂紧握装备
				var f_yaw: float = visual.rotation.y if visual != null else float(m.get("yaw", 0.0))
				carry_node.scale = Vector3(0.64, 0.64, 0.64)
				var placed_by_bone := false
				if visual != null:
					var rig_c := visual.get_node_or_null("OfficialCharacterRig") as Node3D
					if rig_c != null:
						var sk_c := rig_c.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
						if sk_c != null:
							var smod_c := sk_c.get_node_or_null("ShoveArmModifier") as _ShoveArmModifier
							if smod_c != null and smod_c.has_hand_mid:
								carry_node.global_position = smod_c.hand_mid_world + Vector3(0.0, 0.04, 0.0)
								placed_by_bone = true
				if not placed_by_bone:
					var bob: float = sin(_elapsed * 8.0 + float(pid)) * 0.02 if (m.get("dir", Vector2.ZERO) as Vector2).length_squared() > 0.02 else 0.0
					carry_node.position = Vector3(sin(f_yaw) * 0.30, (0.76 if is_crouching else 1.08) + bob, cos(f_yaw) * 0.30)
				carry_node.rotation = Vector3(0.0, f_yaw, 0.0)

	var tag := m["tag"] as Label3D
	if tag != null:
		tag.visible = bool(m.get("alive", true)) and not (is_riding and is_local)
		tag.position.y = 0.85 if is_dying else (1.35 if is_crouching else 2.15)

	var warn_lbl := m["warn_lbl"] as Label3D
	if warn_lbl != null:
		warn_lbl.visible = false


# ---------------------------------------------------------------------------
# 简洁特效步进
# ---------------------------------------------------------------------------
func _spawn_tracer(from_p: Vector3, to_p: Vector3, col: Color) -> void:
	if _fx_root == null:
		return
	var diff := to_p - from_p
	var len_d := diff.length()
	if len_d < 0.05:
		return
	var mat := _pbr_mat(col, 0.2, 0.0, 0, 0.1, 1.0, col, 3.2, 0.92)
	var line := _cyl(_fx_root, 0.045, 0.045, len_d, (from_p + to_p) * 0.5, mat, "", 8)
	line.look_at(to_p, Vector3.UP)
	line.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	_tracers.append({"node": line, "life": 0.18})


func _create_gear_warn_strip_shader() -> ShaderMaterial:
	if not _mat_cache.has("sh_gear_warn_strip"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform float u_alpha = 0.65;

void fragment() {
	float ex = abs(UV.x - 0.5) * 2.0;
	float edge_fade = 1.0 - smoothstep(0.68, 1.0, ex);
	float rail_line = exp(-pow((ex - 0.78) * 14.0, 2.0)) * 0.85;
	float chev = fract(UV.y * 18.0 + ex * 0.45 + TIME * 2.6);
	float stripe = smoothstep(0.18, 0.28, chev) * (1.0 - smoothstep(0.46, 0.58, chev));
	float center_mask = 1.0 - smoothstep(0.42, 0.78, ex);
	float end_fade = smoothstep(0.0, 0.05, UV.y) * (1.0 - smoothstep(0.95, 1.0, UV.y));

	float pattern = (stripe * center_mask * 0.65 + rail_line + edge_fade * 0.14) * end_fade;
	vec3 col = mix(vec3(0.95, 0.22, 0.06), vec3(1.0, 0.52, 0.16), rail_line * 0.7 + stripe * 0.35);
	ALBEDO = col * 1.9;
	ALPHA = clamp(pattern * u_alpha, 0.0, 0.92);
}
"""
		_mat_cache["sh_gear_warn_strip"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_gear_warn_strip"] as Shader
	return sm


func _create_gear_warn_ring_shader() -> ShaderMaterial:
	if not _mat_cache.has("sh_gear_warn_ring"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform float u_progress = 0.0;
uniform float u_alpha = 0.85;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	float outer_ring = exp(-pow((r - 0.84) * 26.0, 2.0));
	float dashes = smoothstep(-0.15, 0.25, sin(ang * 12.0 - TIME * 4.5));
	float target_r = mix(0.76, 0.24, clamp(u_progress, 0.0, 1.0));
	float inner_ring = exp(-pow((r - target_r) * 22.0, 2.0));
	float cross_h = exp(-pow(p.y * 36.0, 2.0)) * smoothstep(0.28, 0.36, r) * (1.0 - smoothstep(0.68, 0.76, r));
	float cross_v = exp(-pow(p.x * 36.0, 2.0)) * smoothstep(0.28, 0.36, r) * (1.0 - smoothstep(0.68, 0.76, r));

	float mask = outer_ring * (0.28 + 0.72 * dashes) + inner_ring * 1.1 + (cross_h + cross_v) * 0.45;
	vec3 col = mix(vec3(1.0, 0.24, 0.08), vec3(1.0, 0.68, 0.24), inner_ring);
	ALBEDO = col * 2.1;
	ALPHA = clamp(mask * u_alpha, 0.0, 0.95);
}
"""
		_mat_cache["sh_gear_warn_ring"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_gear_warn_ring"] as Shader
	return sm


func _create_soft_shadow_shader() -> ShaderMaterial:
	if not _mat_cache.has("sh_soft_shadow"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform float u_alpha = 0.48;

void fragment() {
	float r = length((UV - 0.5) * 2.0);
	float a = exp(-r * r * 3.4) * (1.0 - smoothstep(0.78, 1.0, r));
	ALBEDO = vec3(0.02, 0.02, 0.025);
	ALPHA = clamp(a * u_alpha, 0.0, 0.85);
}
"""
		_mat_cache["sh_soft_shadow"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_soft_shadow"] as Shader
	return sm


func _make_soft_shadow_quad(size_xz: float) -> MeshInstance3D:
	if not _gear_mesh_cache.has("fx_unit_plane"):
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.0, 1.0)
		_gear_mesh_cache["fx_unit_plane"] = pm
	var mi := MeshInstance3D.new()
	mi.mesh = _gear_mesh_cache["fx_unit_plane"] as Mesh
	mi.scale = Vector3(size_xz, 1.0, size_xz)
	mi.material_override = _create_soft_shadow_shader()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _create_soft_smoke_shader(col: Color) -> ShaderMaterial:
	if not _mat_cache.has("sh_soft_smoke"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform vec4 u_color : source_color = vec4(0.22, 0.20, 0.19, 0.55);
uniform float u_alpha = 1.0;
uniform float u_seed = 0.0;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz) * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz) * length(MODEL_MATRIX[1].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz) * length(MODEL_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float wob = 0.12 * sin(ang * 3.0 + u_seed) + 0.08 * cos(ang * 5.0 - u_seed * 1.7);
	float soft = 1.0 - smoothstep(0.18, 0.92 + wob, r);
	float puff = soft * soft;
	ALBEDO = u_color.rgb;
	ALPHA = clamp(puff * u_color.a * u_alpha, 0.0, 0.88);
}
"""
		_mat_cache["sh_soft_smoke"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_soft_smoke"] as Shader
	sm.set_shader_parameter("u_color", col)
	sm.set_shader_parameter("u_seed", randf() * 31.4)
	return sm


func _create_blast_wave_shader() -> ShaderMaterial:
	if not _mat_cache.has("sh_blast_wave"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform float u_alpha = 0.9;

void fragment() {
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.2);
	vec3 col = mix(vec3(1.0, 0.45, 0.10), vec3(1.0, 0.90, 0.65), fres);
	ALBEDO = col * 2.8;
	ALPHA = clamp((0.18 + fres * 0.92) * u_alpha, 0.0, 0.95);
}
"""
		_mat_cache["sh_blast_wave"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_blast_wave"] as Shader
	return sm


func _create_scorch_shader() -> ShaderMaterial:
	if not _mat_cache.has("sh_scorch"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform float u_alpha = 0.72;
uniform float u_seed = 0.0;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float jagged = 0.16 * sin(a * 6.0 + u_seed) + 0.10 * sin(a * 11.0 - u_seed * 2.1);
	float core = 1.0 - smoothstep(0.15, 0.85 + jagged, r);
	ALBEDO = vec3(0.03, 0.025, 0.022);
	ALPHA = clamp(core * core * u_alpha, 0.0, 0.82);
}
"""
		_mat_cache["sh_scorch"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_scorch"] as Shader
	sm.set_shader_parameter("u_seed", randf() * 50.0)
	return sm


func _create_pickup_ring_shader() -> ShaderMaterial:
	if not _mat_cache.has("sh_pickup_ring"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float ring1 = exp(-pow((r - 0.78) * 22.0, 2.0));
	float dash = 0.45 + 0.55 * smoothstep(-0.2, 0.3, sin(ang * 8.0 + TIME * 3.2));
	float glow = exp(-pow((r - 0.78) * 6.5, 2.0)) * 0.32;
	float breath = 0.78 + 0.22 * sin(TIME * 4.5);
	ALBEDO = vec3(1.0, 0.62, 0.18) * 2.0;
	ALPHA = clamp((ring1 * dash + glow) * breath, 0.0, 0.90);
}
"""
		_mat_cache["sh_pickup_ring"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_pickup_ring"] as Shader
	return sm


func _create_blood_splat_shader() -> ShaderMaterial:
	if not _mat_cache.has("sh_blood_splat"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;

uniform float u_seed = 0.0;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float lobes = 0.22 * sin(a * 4.0 + u_seed) + 0.14 * cos(a * 7.0 - u_seed * 1.4) + 0.08 * sin(a * 13.0 + u_seed * 2.3);
	float edge = 0.56 + lobes;
	float body = 1.0 - smoothstep(edge - 0.10, edge + 0.04, r);
	float drop1 = 1.0 - smoothstep(0.08, 0.14, length(p - vec2(cos(u_seed) * 0.62, sin(u_seed) * 0.58)));
	float drop2 = 1.0 - smoothstep(0.06, 0.11, length(p - vec2(-sin(u_seed * 1.3) * 0.55, cos(u_seed * 1.3) * 0.64)));
	float m = clamp(body + drop1 + drop2, 0.0, 1.0);
	ALBEDO = mix(vec3(0.11, 0.022, 0.025), vec3(0.22, 0.035, 0.038), body);
	ROUGHNESS = 0.24;
	METALLIC = 0.04;
	ALPHA = m * 0.80;
}
"""
		_mat_cache["sh_blood_splat"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["sh_blood_splat"] as Shader
	return sm


func _spawn_soft_puff(pos: Vector3, vel: Vector3, start_sc: float, end_sc: float, col: Color, max_life: float) -> void:
	if _fx_root == null or _soft_puffs.size() >= 20:
		return
	if not _gear_mesh_cache.has("fx_puff_quad"):
		var qm := QuadMesh.new()
		qm.size = Vector2(1.0, 1.0)
		_gear_mesh_cache["fx_puff_quad"] = qm
	var mi := MeshInstance3D.new()
	mi.mesh = _gear_mesh_cache["fx_puff_quad"] as Mesh
	var smat: ShaderMaterial = _create_soft_smoke_shader(col)
	mi.material_override = smat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3(start_sc, start_sc, start_sc)
	_fx_root.add_child(mi)
	_soft_puffs.append({
		"node": mi,
		"mat": smat,
		"vel": vel,
		"start_sc": start_sc,
		"end_sc": end_sc,
		"life": 0.0,
		"max_life": max_life,
	})


func _spawn_blast_wave(pos: Vector3, start_sc: float, end_sc: float, max_life: float) -> void:
	if _fx_root == null or _blast_waves.size() >= 4:
		return
	if not _gear_mesh_cache.has("fx_blast_sphere"):
		var sm := SphereMesh.new()
		sm.radius = 0.5
		sm.height = 1.0
		sm.radial_segments = 10
		sm.rings = 6
		_gear_mesh_cache["fx_blast_sphere"] = sm
	var mi := MeshInstance3D.new()
	mi.mesh = _gear_mesh_cache["fx_blast_sphere"] as Mesh
	var smat: ShaderMaterial = _create_blast_wave_shader()
	mi.material_override = smat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3(start_sc, start_sc, start_sc)
	_fx_root.add_child(mi)
	_blast_waves.append({
		"node": mi,
		"mat": smat,
		"start_sc": start_sc,
		"end_sc": end_sc,
		"life": 0.0,
		"max_life": max_life,
	})


func _spawn_flash_light(pos: Vector3, col: Color, energy: float, rng: float, max_life: float) -> void:
	if _fx_root == null or _flash_lights.size() >= 2:
		return
	var ol := OmniLight3D.new()
	ol.position = pos
	ol.light_color = col
	ol.light_energy = energy
	ol.omni_range = rng
	ol.shadow_enabled = false
	_fx_root.add_child(ol)
	_flash_lights.append({"light": ol, "energy": energy, "life": 0.0, "max_life": max_life})


func _spawn_scorch_mark(sx: float, sz: float) -> void:
	if _fx_root == null:
		return
	while _scorch_marks.size() >= 8:
		var old: Dictionary = _scorch_marks[0]
		if is_instance_valid(old["node"]):
			(old["node"] as Node).queue_free()
		_scorch_marks.remove_at(0)
	if not _gear_mesh_cache.has("fx_unit_plane"):
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.0, 1.0)
		_gear_mesh_cache["fx_unit_plane"] = pm
	var mi := MeshInstance3D.new()
	mi.mesh = _gear_mesh_cache["fx_unit_plane"] as Mesh
	var d: float = randf_range(1.45, 1.95)
	mi.scale = Vector3(d, 1.0, d)
	var smat: ShaderMaterial = _create_scorch_shader()
	mi.material_override = smat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(sx, 0.021, sz)
	mi.rotation.y = randf() * TAU
	_fx_root.add_child(mi)
	_scorch_marks.append({"node": mi, "mat": smat, "life": 12.0, "max_life": 12.0})


func _step_fx(delta: float) -> void:
	for i in range(_fading_warns.size() - 1, -1, -1):
		var fw: Dictionary = _fading_warns[i]
		fw["life"] = float(fw["life"]) - delta
		var fn := fw.get("node", null) as Node3D
		if float(fw["life"]) <= 0.0 or not is_instance_valid(fn):
			if is_instance_valid(fn):
				fn.queue_free()
			_fading_warns.remove_at(i)
		else:
			var frac: float = clampf(float(fw["life"]) / maxf(float(fw["max_life"]), 0.001), 0.0, 1.0)
			var sm := fw.get("strip_mat", null) as ShaderMaterial
			if sm != null:
				sm.set_shader_parameter("u_alpha", frac * 0.72)
			var rm := fw.get("ring_mat", null) as ShaderMaterial
			if rm != null:
				rm.set_shader_parameter("u_alpha", frac * 0.85)
			var fl := fw.get("light", null) as OmniLight3D
			if is_instance_valid(fl):
				fl.light_energy = frac * 2.4

	for i in range(_soft_puffs.size() - 1, -1, -1):
		var pf: Dictionary = _soft_puffs[i]
		pf["life"] = float(pf["life"]) + delta
		var pn := pf.get("node", null) as Node3D
		if float(pf["life"]) >= float(pf["max_life"]) or not is_instance_valid(pn):
			if is_instance_valid(pn):
				pn.queue_free()
			_soft_puffs.remove_at(i)
		else:
			var f: float = clampf(float(pf["life"]) / maxf(float(pf["max_life"]), 0.001), 0.0, 1.0)
			var v: Vector3 = pf["vel"] as Vector3
			v *= exp(-delta * 2.6)
			pf["vel"] = v
			pn.position += v * delta
			var sc: float = lerpf(float(pf["start_sc"]), float(pf["end_sc"]), sqrt(f))
			pn.scale = Vector3(sc, sc, sc)
			var pm := pf.get("mat", null) as ShaderMaterial
			if pm != null:
				pm.set_shader_parameter("u_alpha", 1.0 - f * f)

	for i in range(_blast_waves.size() - 1, -1, -1):
		var bw: Dictionary = _blast_waves[i]
		bw["life"] = float(bw["life"]) + delta
		var bn := bw.get("node", null) as Node3D
		if float(bw["life"]) >= float(bw["max_life"]) or not is_instance_valid(bn):
			if is_instance_valid(bn):
				bn.queue_free()
			_blast_waves.remove_at(i)
		else:
			var f: float = clampf(float(bw["life"]) / maxf(float(bw["max_life"]), 0.001), 0.0, 1.0)
			var sc: float = lerpf(float(bw["start_sc"]), float(bw["end_sc"]), 1.0 - pow(1.0 - f, 2.5))
			bn.scale = Vector3(sc, sc, sc)
			var bm := bw.get("mat", null) as ShaderMaterial
			if bm != null:
				bm.set_shader_parameter("u_alpha", (1.0 - f) * (1.0 - f))

	for i in range(_flash_lights.size() - 1, -1, -1):
		var fl: Dictionary = _flash_lights[i]
		fl["life"] = float(fl["life"]) + delta
		var ol := fl.get("light", null) as OmniLight3D
		if float(fl["life"]) >= float(fl["max_life"]) or not is_instance_valid(ol):
			if is_instance_valid(ol):
				ol.queue_free()
			_flash_lights.remove_at(i)
		else:
			var f: float = clampf(float(fl["life"]) / maxf(float(fl["max_life"]), 0.001), 0.0, 1.0)
			ol.light_energy = float(fl["energy"]) * (1.0 - f) * (1.0 - f)

	for i in range(_scorch_marks.size() - 1, -1, -1):
		var sc: Dictionary = _scorch_marks[i]
		sc["life"] = float(sc["life"]) - delta
		var sn := sc.get("node", null) as Node3D
		if float(sc["life"]) <= 0.0 or not is_instance_valid(sn):
			if is_instance_valid(sn):
				sn.queue_free()
			_scorch_marks.remove_at(i)
		else:
			var sm := sc.get("mat", null) as ShaderMaterial
			if sm != null:
				sm.set_shader_parameter("u_alpha", clampf(float(sc["life"]) / 3.0, 0.0, 1.0) * 0.72)

	if is_instance_valid(_pedestal_core):
		_pedestal_core.rotation.y += delta * 1.4
		_pedestal_core.position.y = 0.08

	for i in range(_blood_stains.size() - 1, -1, -1):
		var b: Dictionary = _blood_stains[i]
		b["life"] = float(b["life"]) - delta
		if float(b["life"]) <= 0.0:
			if is_instance_valid(b["node"]):
				(b["node"] as Node).queue_free()
			_blood_stains.remove_at(i)

	for i in range(_tracers.size() - 1, -1, -1):
		var item: Dictionary = _tracers[i]
		item["life"] = float(item["life"]) - delta
		if float(item["life"]) <= 0.0:
			if is_instance_valid(item["node"]):
				(item["node"] as Node).queue_free()
			_tracers.remove_at(i)

	for ad in _airdrops:
		if is_instance_valid(ad["node"]):
			var n := ad["node"] as Node3D
			n.rotation.y += delta * 2.4
			n.position.y = 0.5 + sin(_elapsed * 3.5 + float(ad["x"])) * 0.12


# ---------------------------------------------------------------------------
# 结算（按完成过山车返程次数降序 -> 先完成者排前 -> 未完成者按进度排名）
# ---------------------------------------------------------------------------
func _progress_score(m: Dictionary) -> float:
	var z: float = clampf(float(m.get("z", 0.0)), 0.0, ITEM_PEDESTAL_Z)
	if int(m.get("riding_coaster", -1)) >= 0:
		return ITEM_PEDESTAL_Z + (ITEM_PEDESTAL_Z - z) + 20.0
	if bool(m.get("has_item", false)):
		return ITEM_PEDESTAL_Z + 10.0
	return z


func _check_end() -> void:
	if _time_left <= 0.0:
		_finish_round()


func _rankings() -> Array:
	var pids: Array = []
	for pid in _meta.keys():
		var m: Dictionary = _meta[pid]
		if bool(m.get("disconnected", false)):
			_scores[pid] = 0
		else:
			pids.append(pid)
	pids.sort_custom(func(a, b):
		var ma: Dictionary = _meta[a]
		var mb: Dictionary = _meta[b]
		var da: int = int(ma.get("deliveries", 0))
		var db: int = int(mb.get("deliveries", 0))
		if da != db:
			return da > db
		if da > 0:
			var oa: int = int(ma.get("last_delivery_order", 999999))
			var ob: int = int(mb.get("last_delivery_order", 999999))
			if oa != ob:
				return oa < ob
		return _progress_score(ma) > _progress_score(mb)
	)
	var out: Array = []
	var n: int = pids.size()
	var sb = Engine.get_meta(&"mpgm_score_balancer") if Engine.has_meta(&"mpgm_score_balancer") else null
	var cur_rank: int = 1
	for i in range(n):
		var pid = pids[i]
		if i > 0:
			var ma: Dictionary = _meta[pids[i - 1]]
			var mb: Dictionary = _meta[pid]
			var same_tie: bool = (
				int(ma.get("deliveries", 0)) == 0
				and int(mb.get("deliveries", 0)) == 0
				and absf(_progress_score(ma) - _progress_score(mb)) < 0.05
			)
			if not same_tie:
				cur_rank = i + 1
		if sb != null:
			_scores[pid] = int(sb.call("ranked_score_1based", cur_rank, n))
		elif n <= 4:
			_scores[pid] = maxi(1, n - cur_rank + 1)
		else:
			var cap: int = 4 if n <= 8 else 5
			var idx_from_bot: int = n - cur_rank
			var b_sc: int = cap if idx_from_bot == n - 1 else mini(cap - 1, roundi(float(idx_from_bot) / float(maxi(1, n - 1)) * float(cap)))
			_scores[pid] = 1 + b_sc
		out.append({"pid": pid, "rank": cur_rank})
	return out


func _finish_round() -> void:
	if _ended:
		return
	_ended = true
	_active = false
	_exit_turret_mode()
	_rankings()
	var is_server: bool = true
	if is_inside_tree() and multiplayer != null:
		is_server = (not multiplayer.has_multiplayer_peer()) or multiplayer.is_server()
	if is_server:
		if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
			_rpc_round_end.rpc()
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
const MP_FP_GADGET_GLBS := {
	"chicken": {"path": "res://minigames/chisel_gauntlet_multiplayer/models/exploding collar radio1/exploding collar radio1.glb", "scale": Vector3(0.60, 0.60, 0.60), "pos": Vector3(0.0, 0.0, 0.0), "rot_deg": Vector3(0.0, 15.0, 0.0)},
	"oil": {"path": "res://minigames/knife_at_the_office/models/kato flashlight1/kato flashlight1.glb", "scale": Vector3(0.085, 0.085, 0.085), "pos": Vector3(0.0, 0.0, 0.0), "rot_deg": Vector3.ZERO},
	"plunger": {"path": "res://minigames/knife_at_the_office/models/kato syringe2/kato syringe2.glb", "scale": Vector3(0.22, 0.22, 0.22), "pos": Vector3(0.0, 0.0, 0.0), "rot_deg": Vector3(90.0, 0.0, 0.0)},
	"spring": {"path": "res://models/manufacture gun prop spring1/manufacture gun prop spring1.glb", "scale": Vector3(0.32, 0.32, 0.32), "pos": Vector3(0.0, -0.15, 0.0), "rot_deg": Vector3.ZERO},
}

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
		push_error("[MPGM][rail-eist] Official character GLB missing (%s); MP_PCK_PATH='%s'. Refusing placeholder fallback." % [MP_CHAR_GLB, OS.get_environment("MP_PCK_PATH")])
		return null
	var res = ResourceLoader.load(MP_CHAR_GLB)
	if not (res is PackedScene):
		push_error("[MPGM][rail-eist] Failed to load official character GLB as PackedScene: %s (got %s)" % [MP_CHAR_GLB, str(res)])
		return null
	_mp_char_scene_cache = res as PackedScene
	return _mp_char_scene_cache


func _mp_toon(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	return m


func _mp_apply_body_materials(cm: MeshInstance3D, idx: int, customization: Array = []) -> void:
	var has_custom: bool = not customization.is_empty()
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


func _mp_customize(rig: Node3D, idx: int, customization: Array = []) -> void:
	var sk := rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if sk == null:
		push_error("[MPGM][rail-eist] Official character rig missing Armature/Skeleton3D")
		return
	var has_custom: bool = not customization.is_empty()
	var cm := sk.get_node_or_null("character mesh") as MeshInstance3D
	if cm != null:
		_mp_apply_body_materials(cm, idx, customization)
	else:
		push_error("[MPGM][rail-eist] Official character Skeleton3D missing 'character mesh'")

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
	var lib := AnimationLibrary.new()
	var idle = _mp_opt(MP_IDLE)
	if idle is Animation:
		var dup_idle: Animation = (idle as Animation).duplicate()
		dup_idle.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"idle", dup_idle)
	elif ap.has_animation(&"standing idle"):
		var builtin_idle := ap.get_animation(&"standing idle").duplicate() as Animation
		builtin_idle.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"idle", builtin_idle)
	if ap.has_animation(&"running"):
		var dup_run := ap.get_animation(&"running").duplicate() as Animation
		dup_run.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(&"run", dup_run)
	var shove_anim: Animation = _mp_load_or_build_shove_anim(ap, rig)
	if shove_anim != null:
		lib.add_animation(&"shove", shove_anim)
	var shoved_res = _mp_opt("res://minigames/disco_dodge/animations/shoved_main2.res")
	if shoved_res == null:
		shoved_res = _mp_opt("res://minigames/disco_dodge/animations/shoved_main.res")
	if shoved_res is Animation:
		lib.add_animation(&"shoved", (shoved_res as Animation).duplicate())
	if not lib.get_animation_list().is_empty():
		ap.add_animation_library(&"mp_mod", lib)
		if lib.has_animation(&"idle"):
			ap.play(&"mp_mod/idle")
	elif ap.has_animation(&"standing idle"):
		ap.play(&"standing idle")
	return ap


func _mp_build_character(idx: int, nick: String, face_deg: float = 180.0, char_scale: float = 0.36, customization: Array = []) -> Dictionary:
	var root := Node3D.new()
	root.name = "Player_%d" % (idx + 1)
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
			rig.scale = Vector3(char_scale, char_scale, char_scale)
			visual.add_child(rig)
			_mp_customize(rig, idx, customization)
			anim = _mp_anim(rig)
		else:
			if inst != null:
				inst.free()
			push_error("[MPGM][rail-eist] Official GLB root is not Node3D for player %d (%s)" % [idx + 1, nick])

	var shown := nick.left(11) + "-" if nick.length() > 11 else nick
	var label := Label3D.new()
	label.name = "NicknameLabel"
	label.text = shown
	label.font_size = 38
	label.pixel_size = 0.0085
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = Color.WHITE
	label.outline_modulate = Color.BLACK
	label.outline_size = 12
	var font = _mp_opt(MP_FONT)
	if font is Font:
		label.font = font as Font
	label.position = Vector3(0.0, 2.15, 0.0)
	root.add_child(label)
	return {"root": root, "visual": visual, "label": label, "anim": anim}

func _aim_shove_bone(sk: Skeleton3D, visual: Node3D, idx: int, child_idx: int, desired_dir_vis: Vector3, blend: float) -> void:
	if idx < 0 or child_idx < 0 or blend <= 0.001:
		return
	var dir_sk: Vector3 = (sk.global_transform.basis.inverse() * visual.global_transform.basis * desired_dir_vis).normalized()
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


func _apply_forward_shove_arms_ik(sk: Skeleton3D, visual: Node3D, w: float) -> void:
	var u_l: int = sk.find_bone("upper_arm.L")
	var f_l: int = sk.find_bone("forearm.L")
	var h_l: int = sk.find_bone("hand.L")
	var u_r: int = sk.find_bone("upper_arm.R")
	var f_r: int = sk.find_bone("forearm.R")
	var h_r: int = sk.find_bone("hand.R")
	# 在 visual 局部空间中，角色正前方恒为 +Z：将左右上臂与前臂严格伸直推向正前方
	_aim_shove_bone(sk, visual, u_l, f_l, Vector3(0.16, 0.04, 1.0), 0.92 * w)
	_aim_shove_bone(sk, visual, f_l, h_l, Vector3(0.06, 0.06, 1.0), 0.96 * w)
	_aim_shove_bone(sk, visual, u_r, f_r, Vector3(-0.16, 0.04, 1.0), 0.92 * w)
	_aim_shove_bone(sk, visual, f_r, h_r, Vector3(-0.06, 0.06, 1.0), 0.96 * w)


func _mp_load_or_build_shove_anim(_ap: AnimationPlayer, _rig: Node3D) -> Animation:
	if _mp_shove_anim_checked:
		return _mp_shove_anim_cache
	_mp_shove_anim_checked = true
	# 复用本仓库 bomb-cart / core-heist / spike-ring 验证通过的官方标准双手向前推人骨骼动画
	var anim := Animation.new()
	anim.length = 0.34
	anim.loop_mode = Animation.LOOP_NONE
	var tracks: Array = [
		["Armature/Skeleton3D:spine", Quaternion(0.0, 0.0, 0.0, 1.0), Quaternion(0.14, 0.0, 0.0, 0.99)],
		["Armature/Skeleton3D:chest", Quaternion(0.0, 0.0, 0.0, 1.0), Quaternion(0.18, 0.0, 0.0, 0.98)],
		["Armature/Skeleton3D:shoulder.L", Quaternion(-0.45, 0.04, 0.03, 0.89), Quaternion(-0.73, 0.05, 0.04, 0.68)],
		["Armature/Skeleton3D:upper_arm.L", Quaternion(-0.25, 0.02, -0.06, 0.96), Quaternion(-0.57, 0.03, -0.10, 0.82)],
		["Armature/Skeleton3D:forearm.L", Quaternion(-0.35, 0.02, -0.10, 0.93), Quaternion(-0.08, 0.02, -0.10, 0.99)],
		["Armature/Skeleton3D:shoulder.R", Quaternion(0.45, -0.05, 0.04, 0.89), Quaternion(0.74, -0.07, 0.06, 0.66)],
		["Armature/Skeleton3D:upper_arm.R", Quaternion(0.25, -0.01, -0.05, 0.96), Quaternion(0.56, -0.01, -0.07, 0.82)],
		["Armature/Skeleton3D:forearm.R", Quaternion(0.35, 0.05, -0.10, 0.93), Quaternion(0.16, 0.06, -0.12, 0.97)],
	]
	for tr in tracks:
		var idx: int = anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(idx, NodePath(str(tr[0])))
		var q_rest: Quaternion = (tr[1] as Quaternion).normalized()
		var q_push: Quaternion = (tr[2] as Quaternion).normalized()
		anim.rotation_track_insert_key(idx, 0.0, q_rest)
		anim.rotation_track_insert_key(idx, 0.09, q_push)
		anim.rotation_track_insert_key(idx, 0.21, q_push)
		anim.rotation_track_insert_key(idx, 0.34, q_rest)
	_mp_shove_anim_cache = anim
	return _mp_shove_anim_cache
