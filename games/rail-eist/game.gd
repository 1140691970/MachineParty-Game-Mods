extends Node3D

## 《装死躲加特林 · 悬崖过山车夺盔战》（play-dead-gatling）— 悬崖栈道 + 过山车火炮夺盔关卡（单文件自包含）
##
## 玩法：
##   - 整条赛道架设在高空悬崖之上：中央为主跑道，左右两侧各有一条悬崖铁架过山车，过山车内侧与外侧均是万丈悬崖！
##   - 冲到最前方祭坛拾取官方【三角形障碍头盔】，再坐上左右两侧过山车缓慢驶回起点得分并继续前进。
##   - 乘坐过山车返回时，视角自动切换为面向跑道中央，可通过鼠标移动准心瞄准，使用车内火炮发射【全程仅 1 枚】炮弹击退跑道上的对手！
##   - 若过山车正忙则需等待且期间不刷新新头盔，其余玩家可通过官方推人动作（仅限正前方）抢夺头盔。
##   - 2 座巨型大摆锤：正面撞到仅阻挡前进，侧面撞到会将玩家狠狠撞下悬崖！
##   - 红/蓝高对比单线激光：高位红激光按 [Ctrl] 蹲下，贴地蓝激光按 [Space] 跳跃（命中留血迹倒地后回起点复活，无粒子特效）。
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
		# 角色在 visual 局部空间中严格面向 +Z：双臂平举伸直推向正前方（+Z）
		_aim_seg(sk, _u_l, _f_l, Vector3(0.14, 0.04, 1.0), 0.96 * w)
		_aim_seg(sk, _f_l, _h_l, Vector3(0.04, 0.06, 1.0), 0.98 * w)
		_aim_seg(sk, _u_r, _f_r, Vector3(-0.14, 0.04, 1.0), 0.96 * w)
		_aim_seg(sk, _f_r, _h_r, Vector3(-0.04, 0.06, 1.0), 0.98 * w)


# ---------------------------------------------------------------------------
# 全局核心参数（75s 悬崖过山车夺盔战）
# ---------------------------------------------------------------------------
const ROUND_TIME := 75.0
const TRACK_DEPTH := 48.0           # 紧凑 48m 纵深（2 座大摆锤距离）
const START_RETURN_Z := 5.8         # 起点平台边界 Z
const ZONE_A_END := 8.0             # 起跑段 Z: 0~8
const ZONE_B_END := 26.0            # 悬崖大摆锤栈道 Z: 8~26
const ZONE_C_END := 38.0            # 熔岩悬崖断桥 Z: 26~38
const DOOR_Z := 46.0                # 远端悬崖站台框 Z=46
const ITEM_PEDESTAL_Z := 44.6       # 对面放置三角形障碍头盔的祭坛 Z 坐标
const ITEM_PICKUP_RADIUS := 2.3     # 祭坛拾取半径

const COASTER_START_Z := 2.6        # 过山车起点下客位置
const COASTER_BOARD_Z := 43.2       # 过山车远端上车位置
const COASTER_BOARD_RADIUS := 2.35  # 坐上过山车判定半径
const COASTER_RIDE_SPEED := 4.8     # 载人慢慢驶回起点的速度 (m/s)
const COASTER_RETURN_SPEED := 10.5  # 空车返回远端接人的速度 (m/s)

const CANNON_SPEED := 16.0          # 过山车炮弹初速 (m/s)
const CANNON_GRAVITY := -6.5        # 轻微抛物线重力
const CANNON_HIT_RADIUS := 1.25     # 炮弹命中判定半径
const CANNON_KNOCKBACK := 12.0      # 炮弹命中后退击退力度

const BASE_RUN_SPEED := 5.5
const CARRY_RUN_SPEED := 5.05
const CROUCH_RUN_SPEED := 3.6
const CARRY_CROUCH_SPEED := 3.3
const PLAYER_STAND_HEIGHT := 1.75
const PLAYER_CROUCH_HEIGHT := 0.80
const JUMP_VELOCITY := 8.8
const GRAVITY := -22.0
const SLIDE_OIL := 7.2
const INVULN_DURATION := 1.5
const LASER_DEATH_TIME := 1.05
const STEAL_GRACE_TIME := 0.70

const SHOVE_COOLDOWN := 0.70
const SHOVE_RANGE := 2.65
const SHOVE_FORCE := 14.5
const SHOVE_STUN_DURATION := 0.55

const OBS_SPAWN_Z := 40.2
const OBS_DESPAWN_Z := 6.2
const OBS_INTERVAL_START := 4.80
const OBS_INTERVAL_END := 3.30
const OBS_SPEED_START := 6.4
const OBS_SPEED_END := 8.6

const PENDULUM_PIVOT_Y := 6.65
const PENDULUM_ARM_LEN := 5.45

const TP_CAM_DIST := 5.3
const TP_CAM_HEIGHT := 2.75
const TP_CAM_PITCH := -0.36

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
var _last_obs_type: String = ""
var _airdrop_timer: float = 8.0

var _pendulums: Array = []
var _side_coasters: Array = []      # 0 = 左侧悬崖过山车，1 = 右侧悬崖过山车
var _cannonballs: Array = []
var _cannon_seq: int = 0
var _blood_stains: Array = []
var _pedestal_core: Node3D = null
var _pedestal_lbl: Label3D = null
var _pedestal_available: bool = true
var _pedestal_cd: float = 0.0
var _start_line_mat: StandardMaterial3D = null

var _gadgets: Array = []
var _airdrops: Array = []
var _tracers: Array = []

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
	var half_w: float = _layout["lane_half_width"]
	if _mode == MODE_EXPANDED:
		return {
			"main": [-half_w * 0.58, 0.0, half_w * 0.58],
			"short": [-half_w * 0.85, half_w * 0.85],
		}
	return {
		"main": [-half_w * 0.48, half_w * 0.48],
		"short": [0.0],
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
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.fractal_octaves = 3
	fn.frequency = freq
	var tex := NoiseTexture2D.new()
	tex.width = 128
	tex.height = 128
	tex.seamless = true
	tex.as_normal_map = as_normal
	if as_normal:
		tex.bump_strength = bump
	tex.noise = fn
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
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back;

uniform float u_time = 0.0;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453123);
}

// Voronoi 熔岩龟裂玄武岩壳 + 炽热岩浆缝隙
float voronoi_cracks(vec2 x, float t) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	float md1 = 8.0;
	float md2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash2(n + g);
			o = 0.5 + 0.42 * sin(t * 0.7 + 6.2831 * o);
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
	float wave = sin(VERTEX.x * 1.3 + u_time * 1.9) * cos(VERTEX.z * 1.1 - u_time * 1.5);
	VERTEX.y += wave * 0.16;
}

void fragment() {
	vec2 uv = UV * vec2(7.0, 11.0);
	uv.y -= u_time * 0.18;
	uv.x += sin(uv.y * 0.8 + u_time * 0.5) * 0.25;

	float crack1 = voronoi_cracks(uv, u_time);
	float crack2 = voronoi_cracks(uv * 2.3 + vec2(3.1, -u_time * 0.25), u_time * 1.3);
	float heat = smoothstep(0.36, 0.02, crack1) * 0.85 + smoothstep(0.28, 0.02, crack2) * 0.45;
	heat = clamp(heat + 0.08 * sin(u_time * 3.0 + uv.x * 2.0), 0.0, 1.25);

	vec3 crust_col = vec3(0.08, 0.04, 0.03);
	vec3 red_magma = vec3(0.95, 0.18, 0.02);
	vec3 yellow_core = vec3(1.0, 0.78, 0.22);

	vec3 col = mix(crust_col, red_magma, smoothstep(0.12, 0.55, heat));
	col = mix(col, yellow_core, smoothstep(0.58, 1.05, heat));

	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.22, smoothstep(0.15, 0.7, heat));
	METALLIC = 0.05;
	EMISSION = col * (heat * 3.6);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	return sm


func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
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
	cm.radial_segments = segs
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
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
	# 高空暮色悬崖峡谷天空 + 远景深谷薄雾
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.11, 0.14, 0.22)
	sky_mat.sky_horizon_color = Color(0.56, 0.34, 0.24)
	sky_mat.ground_bottom_color = Color(0.06, 0.04, 0.04)
	sky_mat.ground_horizon_color = Color(0.28, 0.15, 0.12)
	sky_mat.sun_angle_max = 18.0
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.32, 0.28)
	env.ambient_light_energy = 0.72

	env.fog_enabled = true
	env.fog_light_color = Color(0.22, 0.14, 0.12)
	env.fog_density = 0.0085

	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 1.3

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_bloom = 0.12
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -32.0, 0.0)
	sun.light_color = Color(1.0, 0.84, 0.64)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-28.0, 145.0, 0.0)
	rim.light_color = Color(0.62, 0.72, 0.90)
	rim.light_energy = 0.45
	add_child(rim)

	_cam = Camera3D.new()
	_cam.name = "ThirdPersonCamera"
	_cam.fov = 72.0
	_cam.near = 0.08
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

	_danger_vignette = ColorRect.new()
	_danger_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_danger_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danger_vignette.color = Color(1.0, 0.08, 0.04, 0.0)
	root_ctrl.add_child(_danger_vignette)

	# 过山车火炮瞄准准心（仅乘车时显示）
	_crosshair_root = Control.new()
	_crosshair_root.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_root.visible = false
	root_ctrl.add_child(_crosshair_root)

	var ch_h := ColorRect.new()
	ch_h.offset_left = -12
	ch_h.offset_right = 12
	ch_h.offset_top = -1.5
	ch_h.offset_bottom = 1.5
	ch_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch_h.color = Color(1.0, 0.85, 0.25, 0.92)
	_crosshair_root.add_child(ch_h)

	var ch_v := ColorRect.new()
	ch_v.offset_left = -1.5
	ch_v.offset_right = 1.5
	ch_v.offset_top = -12
	ch_v.offset_bottom = 12
	ch_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch_v.color = Color(1.0, 0.85, 0.25, 0.92)
	_crosshair_root.add_child(ch_v)

	# 顶部中央仅保留倒计时（去除所有提示文字、趟数及横幅）
	var top_box := VBoxContainer.new()
	top_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_box.offset_left = -180
	top_box.offset_right = 180
	top_box.offset_top = 12
	top_box.offset_bottom = 64
	top_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(top_box)

	_timer_label = Label.new()
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 34)
	_timer_label.add_theme_color_override("font_color", Color.WHITE)
	_timer_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_timer_label.add_theme_constant_override("outline_size", 7)
	_timer_label.text = "01:15"
	top_box.add_child(_timer_label)

	_hud_label = null
	_coaster_hud_label = null
	_ammo_label = null
	_alert_panel = null
	_banner_label = null
	_gadget_label = null


func _show_banner(_msg: String, _tint: Color = Color("#ffe2b8"), _duration: float = 2.0) -> void:
	pass


# ---------------------------------------------------------------------------
# 高空悬崖关卡构建（中央悬崖栈道 + 内外双悬崖铁架过山车 + 2 座悬崖龙门大摆锤）
# ---------------------------------------------------------------------------
func _clear_dynamic_fx() -> void:
	_gadgets.clear()
	_airdrops.clear()
	_tracers.clear()
	_obstacles.clear()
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
	_side_coasters.clear()
	_pedestal_core = null
	_pedestal_lbl = null
	_start_line_mat = null
	_clear_dynamic_fx()

	var rw_half: float = _runway_half_w()
	var cx_abs: float = _coaster_x_abs()
	var deck_half: float = cx_abs + 0.95

	var ground_mat := _mp_tex_mat(MP_TEX_FLOOR, Color(0.28, 0.25, 0.22), 0.86, 0.10, Vector3(0.28, 0.28, 0.28))
	var concrete_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.32, 0.30, 0.28), 0.72, 0.28, Vector3(0.32, 0.32, 0.32))
	var cliff_rock_mat := _pbr_mat(Color(0.18, 0.14, 0.13), 0.92, 0.05, 404, 0.09, 5.5)
	var cliff_dark_mat := _pbr_mat(Color(0.11, 0.09, 0.09), 0.95, 0.04, 515, 0.07, 4.5)
	var girder_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.24, 0.16, 0.12), 0.56, 0.75, Vector3(0.35, 0.35, 0.35))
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

	# 2. 高空悬崖山体与深渊远景（起点/中段/远端下方巨型悬崖岩柱 + 铁架过山车外侧深渊峭壁）
	var cliff_nodes: Array = []
	# 起点与远端悬崖岩基
	cliff_nodes.append(_box(self, Vector3(deck_half * 2.05, 18.0, 7.0), Vector3(0.0, -9.8, 3.0), cliff_rock_mat))
	cliff_nodes.append(_box(self, Vector3(deck_half * 2.05, 18.0, 10.6), Vector3(0.0, -9.8, 43.2), cliff_rock_mat))
	# 中段跑道下方窄悬崖石脊（两侧留出明显深渊落差，一眼看出左右都是悬崖）
	cliff_nodes.append(_box(self, Vector3(rw_half * 1.75, 18.0, ZONE_B_END - 6.2), Vector3(0.0, -9.7, (6.2 + ZONE_B_END) * 0.5), cliff_rock_mat))
	# 铁架过山车靠外侧的远景峡谷峭壁与独立石峰（距离轨道外侧 9~15m，突出两边都是万丈深渊）
	for side in [-1.0, 1.0]:
		var fside: float = float(side)
		for k in range(5):
			var kz: float = -2.0 + float(k) * 12.5
			var dist_out: float = cx_abs + 11.5 + float(k % 2) * 3.5
			var peak_h: float = 22.0 + float((k * 7) % 11)
			cliff_nodes.append(_box(self, Vector3(6.5, peak_h, 9.0), Vector3(fside * dist_out, peak_h * 0.5 - 16.0, kz), cliff_dark_mat))
	# 峡谷深渊底部云雾岩床（Y = -16.5m）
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
	_build_bridges_and_lava()
	_build_item_pedestal()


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

	var cw := 1.24
	var cl := 1.48
	_box(cart, Vector3(cw, 0.14, cl), Vector3(0.0, 0.24, 0.0), steel_mat)
	for bz in [-cl * 0.5 - 0.05, cl * 0.5 + 0.05]:
		_box(cart, Vector3(cw * 0.82, 0.12, 0.10), Vector3(0.0, 0.24, float(bz)), frame_mat)
	for wx in [-cw * 0.46, cw * 0.46]:
		for wz in [-cl * 0.34, cl * 0.34]:
			var wh := _cyl(cart, 0.15, 0.15, 0.08, Vector3(float(wx), 0.15, float(wz)), wheel_mat, "", 14)
			wh.rotation_degrees.z = 90.0

	# 镂空过山车铁架防滚笼
	var cage_h := 0.84
	for cx in [-cw * 0.46, cw * 0.46]:
		for cz in [-cl * 0.45, cl * 0.45]:
			_cyl(cart, 0.036, 0.036, cage_h, Vector3(float(cx), 0.31 + cage_h * 0.5, float(cz)), frame_mat, "", 8)
	for cx in [-cw * 0.46, cw * 0.46]:
		var rail_z := _cyl(cart, 0.034, 0.034, cl * 0.92, Vector3(float(cx), 0.31 + cage_h, 0.0), frame_mat, "", 8)
		rail_z.rotation_degrees.x = 90.0
		var mid_z := _cyl(cart, 0.028, 0.028, cl * 0.92, Vector3(float(cx), 0.66, 0.0), frame_mat, "", 8)
		mid_z.rotation_degrees.x = 90.0
	for cz in [-cl * 0.45, cl * 0.45]:
		var bar_x := _cyl(cart, 0.034, 0.034, cw * 0.94, Vector3(0.0, 0.31 + cage_h, float(cz)), frame_mat, "", 8)
		bar_x.rotation_degrees.z = 90.0
		var low_x := _cyl(cart, 0.028, 0.028, cw * 0.94, Vector3(0.0, 0.56, float(cz)), frame_mat, "", 8)
		low_x.rotation_degrees.z = 90.0

	_box(cart, Vector3(cw * 0.78, 0.10, cl * 0.52), Vector3(0.0, 0.36, 0.08), seat_mat)
	_box(cart, Vector3(cw * 0.78, 0.42, 0.12), Vector3(0.0, 0.58, 0.34), seat_mat)
	var lap := _cyl(cart, 0.032, 0.032, cw * 0.74, Vector3(0.0, 0.66, -0.16), lap_mat, "", 8)
	lap.rotation_degrees.z = 90.0
	_box(cart, Vector3(0.07, 0.10, cl * 0.88), Vector3(facing_inward * (cw * 0.50), 0.32, 0.0), ind_mat)

	# 车内靠跑道一侧安装精细锻造黑铁火炮发射装置 + 装填可见的黑色铸铁炮弹
	var cannon_pivot := Node3D.new()
	cannon_pivot.name = "CoasterCannon"
	cannon_pivot.position = Vector3(facing_inward * 0.42, 1.06, 0.0)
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

	var plate_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.28, 0.27, 0.26), 0.52, 0.65, Vector3(0.35, 0.35, 0.35))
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


func _build_pendulums() -> void:
	var rw_half: float = _runway_half_w()
	var rod_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.18, 0.18, 0.20), 0.42, 0.85, Vector3(0.4, 0.4, 0.4))
	var head_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.44, 0.22, 0.15), 0.46, 0.78, Vector3(0.35, 0.35, 0.35))
	var stripe_mat := _pbr_mat(Color(0.98, 0.56, 0.10), 0.32, 0.25, 0, 0.1, 1.0, Color(0.95, 0.42, 0.06), 1.4)
	var strip_floor_mat := _pbr_mat(Color(0.85, 0.42, 0.10), 0.55, 0.20, 0, 0.1, 1.0, Color(0.75, 0.32, 0.06), 0.55, 0.65)

	# 2 座巨型工业大摆锤：正面撞仅阻挡，侧面撞会把玩家撞飞下悬崖！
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
		decor_nodes.append(_box(self, Vector3(rw_half * 1.92, 0.025, 0.55), Vector3(0.0, 0.015, pz), strip_floor_mat))

		var pivot := Node3D.new()
		pivot.name = "GiantPendulum_%d" % i
		pivot.position = Vector3(0.0, PENDULUM_PIVOT_Y, pz)
		add_child(pivot)

		var hub := _cyl(pivot, 0.34, 0.34, 0.90, Vector3.ZERO, rod_mat, "", 16)
		hub.rotation_degrees.x = 90.0

		_cyl(pivot, 0.13, 0.15, PENDULUM_ARM_LEN, Vector3(0.0, -PENDULUM_ARM_LEN * 0.5, 0.0), rod_mat, "", 14)

		var head_pos := Vector3(0.0, -PENDULUM_ARM_LEN, 0.0)
		_box(pivot, Vector3(head_w, head_h, head_d), head_pos, head_mat)
		_box(pivot, Vector3(head_w + 0.10, 0.18, head_d + 0.08), head_pos + Vector3(0.0, -head_h * 0.35, 0.0), stripe_mat)
		_box(pivot, Vector3(head_w + 0.10, 0.18, head_d + 0.08), head_pos + Vector3(0.0, head_h * 0.35, 0.0), stripe_mat)
		for side in [-1.0, 1.0]:
			_box(pivot, Vector3(0.18, head_h * 0.82, head_d * 0.82), head_pos + Vector3(float(side) * (head_w * 0.5 + 0.08), 0.0, 0.0), rod_mat)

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
		})
	_scene["pendulum_marks"] = decor_nodes
	_scene["pendulums"] = _pendulums


func _build_covers_and_props() -> void:
	var rw_half: float = _runway_half_w()
	_scene["airdrop_pads"] = []


func _build_bridges_and_lava() -> void:
	var rw_half: float = _runway_half_w()
	var bridge_len: float = ZONE_C_END - ZONE_B_END
	var mid_z: float = (ZONE_B_END + ZONE_C_END) * 0.5

	# 深谷底层熔岩河（Y = -12.0m，营造深邃高空悬崖感）
	_lava_mat = _create_lava_shader_mat()
	var lava_mesh := PlaneMesh.new()
	lava_mesh.size = Vector2(40.0, 72.0)
	lava_mesh.subdivide_width = 36
	lava_mesh.subdivide_depth = 48
	var lava_mi := MeshInstance3D.new()
	lava_mi.name = "MoltenLavaLake"
	lava_mi.mesh = lava_mesh
	lava_mi.material_override = _lava_mat
	lava_mi.position = Vector3(0.0, -12.0, 18.0)
	add_child(lava_mi)
	_scene["lava"] = lava_mi

	var lava_lights: Array = []
	for lz in [14.0, mid_z, 38.0]:
		var ol := OmniLight3D.new()
		ol.position = Vector3(0.0, -5.5, float(lz))
		ol.light_color = Color(1.0, 0.36, 0.08)
		ol.light_energy = 4.2
		ol.omni_range = 20.0
		ol.shadow_enabled = false
		add_child(ol)
		lava_lights.append(ol)
	_scene["lava_lights"] = lava_lights

	var xs := _bridge_xs()
	var steel_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.30, 0.29, 0.28), 0.48, 0.78, Vector3(0.35, 0.35, 0.35))
	var edge_mat := _pbr_mat(Color(0.86, 0.58, 0.12), 0.52, 0.30)
	var rust_beam_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.42, 0.24, 0.16), 0.58, 0.72, Vector3(0.4, 0.4, 0.4))
	var bridges: Array = []

	for bx in xs["main"]:
		var fbx: float = clampf(float(bx), -rw_half + 1.0, rw_half - 1.0)
		var bw: float = minf(float(_layout["main_bridge_width"]), rw_half * 0.78)
		bridges.append(_box(self, Vector3(bw, 0.14, bridge_len), Vector3(fbx, -0.07, mid_z), steel_mat))
		bridges.append(_box(self, Vector3(0.35, 0.55, bridge_len), Vector3(fbx, -0.40, mid_z), steel_mat))
		bridges.append(_box(self, Vector3(bw * 0.75, 0.14, bridge_len), Vector3(fbx, -0.70, mid_z), steel_mat))
		for s in [-1.0, 1.0]:
			bridges.append(_box(self, Vector3(0.11, 0.16, bridge_len), Vector3(fbx + float(s) * (bw * 0.5 - 0.055), -0.06, mid_z), edge_mat))

	for sx in xs["short"]:
		var fsx: float = clampf(float(sx), -rw_half + 0.6, rw_half - 0.6)
		var sw: float = _layout["shortcut_width"]
		bridges.append(_box(self, Vector3(sw, 0.14, bridge_len), Vector3(fsx, -0.07, mid_z), rust_beam_mat))
		bridges.append(_box(self, Vector3(0.22, 0.45, bridge_len), Vector3(fsx, -0.35, mid_z), rust_beam_mat))

	_scene["bridges"] = bridges


func _build_item_pedestal() -> void:
	var deck_half: float = _coaster_x_abs() + 0.95
	var nodes: Array = []

	var ped_mat := _pbr_mat(Color(0.22, 0.20, 0.18), 0.42, 0.82, 777, 0.15, 2.5)
	var ring_mat := _pbr_mat(Color(1.0, 0.56, 0.14), 0.25, 0.35, 0, 0.1, 1.0, Color(1.0, 0.48, 0.10), 1.8, 0.85)
	var beam_mat := _pbr_mat(Color(1.0, 0.60, 0.18), 0.1, 0.0, 0, 0.1, 1.0, Color(1.0, 0.52, 0.12), 2.0, 0.16)

	nodes.append(_cyl(self, ITEM_PICKUP_RADIUS, ITEM_PICKUP_RADIUS, 0.04, Vector3(0.0, 0.02, ITEM_PEDESTAL_Z), ring_mat, "ItemPickupRing", 32))
	nodes.append(_box(self, Vector3(1.55, 0.46, 1.55), Vector3(0.0, 0.23, ITEM_PEDESTAL_Z), ped_mat, "ItemPedestalBase"))
	nodes.append(_cyl(self, 0.85, 0.95, 5.5, Vector3(0.0, 2.85, ITEM_PEDESTAL_Z), beam_mat, "ItemBeaconBeam", 20))

	_pedestal_core = Node3D.new()
	_pedestal_core.name = "PedestalConeHelmet"
	_pedestal_core.position = Vector3(0.0, 1.35, ITEM_PEDESTAL_Z)
	add_child(_pedestal_core)
	_pedestal_core.add_child(_create_cone_visual(1.35))
	nodes.append(_pedestal_core)

	var ped_light := OmniLight3D.new()
	ped_light.position = Vector3(0.0, 2.2, ITEM_PEDESTAL_Z)
	ped_light.light_color = Color(1.0, 0.65, 0.22)
	ped_light.light_energy = 3.6
	ped_light.omni_range = 12.0
	ped_light.shadow_enabled = false
	add_child(ped_light)
	nodes.append(ped_light)

	_pedestal_lbl = null
	nodes.append(_pedestal_lbl)

	var wall_pad_mat := _pbr_mat(Color(0.28, 0.24, 0.20), 0.55, 0.45)
	nodes.append(_box(self, Vector3(deck_half * 1.9, 0.04, 3.4), Vector3(0.0, 0.02, ITEM_PEDESTAL_Z), wall_pad_mat))

	_scene["item_pedestal"] = nodes


# ---------------------------------------------------------------------------
# 回合初始化（start_round）
# ---------------------------------------------------------------------------
func _is_bot_peer(pid: int, is_local_player: bool) -> bool:
	if is_local_player:
		return false
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var bots = (meta as Dictionary).get("bots", {})
			if bots is Dictionary and (bots as Dictionary).has(pid):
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
	_obs_spawn_timer = 2.6
	_obs_seq = 0
	_cannon_seq = 0
	_last_obs_type = ""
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
	var is_online: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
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
			"bot_fire_delay": 1.2,
			"deliveries": 0,
			"last_delivery_order": 999999,
			"crouching": false,
			"oil_slide": 0.0,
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
		}

	_spawn_airdrop_crates()
	_show_banner("小心悬崖与大摆锤侧面撞击！红光 Ctrl 蹲 · 蓝光 Space 跳，乘过山车可发射 1 发炮弹！", Color("#ffcf70"), 4.2)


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

	var want_jump := Input.is_key_pressed(KEY_SPACE)
	var want_crouch := Input.is_key_pressed(KEY_CTRL)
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
	if (flags & 1) != 0:
		entry["jump"] = true
	entry["crouch"] = (flags & 2) != 0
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
func _rpc_spawn_obstacle(obs_id: int, pick: String, base_speed: float) -> void:
	if _is_server_sim:
		return
	_create_obstacle_visual(obs_id, pick, base_speed)


@rpc("authority", "call_remote", "reliable")
func _rpc_blood_stain(bx: float, bz: float) -> void:
	if _is_server_sim:
		return
	_spawn_blood_stain(bx, bz)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_state(elapsed: float, time_left: float, countdown: float, pedestal_avail: bool, coasters_state: Array, players_state: Dictionary) -> void:
	if _is_server_sim:
		return
	_elapsed = elapsed
	_time_left = time_left
	_countdown = countdown
	_pedestal_available = pedestal_avail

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
		m["coaster_ammo"] = int(st[22])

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
			int(m.get("coaster_ammo", 0)),
		]
	_rpc_sync_state.rpc(_elapsed, _time_left, _countdown, _pedestal_available, coasters_state, players_state)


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
	if rc < 0 or rc >= _side_coasters.size() or int(lm.get("coaster_ammo", 0)) <= 0:
		return
	var aim: Vector3 = _local_turret_aim_dir(rc)
	var c: Dictionary = _side_coasters[rc]
	var origin := Vector3(float(c["x"]) + float(c["facing_inward"]) * 0.42, 1.12, float(c["z"])) + aim * 1.05
	if _is_server_sim:
		_server_fire_cannon(_local_pid, origin, aim)
	elif is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		lm["coaster_ammo"] = 0
		_rpc_fire_cannon.rpc_id(1, origin, aim)
		_show_banner("炮弹已发射！(本趟剩余 0/1 发)", Color("#ffe066"), 1.8)


func _server_fire_cannon(pid: int, origin: Vector3, aim_dir: Vector3) -> void:
	if not _meta.has(pid):
		return
	var m: Dictionary = _meta[pid]
	var rc: int = int(m.get("riding_coaster", -1))
	if rc < 0 or int(m.get("coaster_ammo", 0)) <= 0:
		return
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
		_mat_cache["cannonball_iron"] = _pbr_mat(Color(0.048, 0.050, 0.056), 0.32, 0.92, 731, 0.24, 9.0)
		_mat_cache["cannonball_band"] = _pbr_mat(Color(0.025, 0.028, 0.032), 0.26, 0.95, 732, 0.16, 12.0)
		_mat_cache["cannonball_brass"] = _pbr_mat(Color(0.60, 0.46, 0.20), 0.28, 0.88, 0, 0.08, 1.0)
		_mat_cache["cannonball_fuse"] = _pbr_mat(Color(0.32, 0.24, 0.15), 0.92, 0.04, 0, 0.1, 1.0)
		_mat_cache["cannonball_ember"] = _pbr_mat(Color(1.0, 0.76, 0.26), 0.12, 0.0, 0, 0.1, 1.0, Color(1.0, 0.46, 0.08), 5.2)

	var holder := Node3D.new()
	holder.scale = Vector3(scale_mult, scale_mult, scale_mult)
	parent.add_child(holder)

	# 主体：高精度锻造黑铁球体（带微凹凸金属质感）
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.34
	sm.height = 0.68
	sm.radial_segments = 32
	sm.rings = 18
	core.mesh = sm
	core.material_override = _mat_cache["cannonball_iron"]
	holder.add_child(core)

	# 铸铁赤道加固箍环
	var band := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.318
	tm.outer_radius = 0.356
	tm.rings = 28
	tm.ring_segments = 12
	band.mesh = tm
	band.material_override = _mat_cache["cannonball_band"]
	holder.add_child(band)

	# 箍环四周 8 颗精细铆钉
	var rivet_mesh := SphereMesh.new()
	rivet_mesh.radius = 0.028
	rivet_mesh.height = 0.056
	rivet_mesh.radial_segments = 10
	rivet_mesh.rings = 6
	for ri in range(8):
		var ang: float = float(ri) * TAU / 8.0
		var rv := MeshInstance3D.new()
		rv.mesh = rivet_mesh
		rv.material_override = _mat_cache["cannonball_band"]
		rv.position = Vector3(cos(ang) * 0.348, 0.0, sin(ang) * 0.348)
		holder.add_child(rv)

	# 顶部引信底座（阶梯黑铁座 + 黄铜螺纹塞 + 金属提环）
	_cyl(holder, 0.115, 0.140, 0.055, Vector3(0.0, 0.320, 0.0), _mat_cache["cannonball_band"], "", 18)
	_cyl(holder, 0.078, 0.090, 0.068, Vector3(0.0, 0.362, 0.0), _mat_cache["cannonball_brass"], "", 18)

	# 弯曲麻绳引信（3 段折线）
	var f1 := _cyl(holder, 0.018, 0.021, 0.105, Vector3(0.018, 0.430, 0.0), _mat_cache["cannonball_fuse"], "", 8)
	f1.rotation_degrees = Vector3(0.0, 0.0, -18.0)
	var f2 := _cyl(holder, 0.017, 0.019, 0.095, Vector3(0.068, 0.492, 0.018), _mat_cache["cannonball_fuse"], "", 8)
	f2.rotation_degrees = Vector3(12.0, 0.0, -48.0)
	var f3 := _cyl(holder, 0.015, 0.017, 0.080, Vector3(0.125, 0.512, 0.038), _mat_cache["cannonball_fuse"], "", 8)
	f3.rotation_degrees = Vector3(18.0, 0.0, -78.0)

	# 燃烧引信火星 + 柔和暖光映照黑铁表面
	var ember := MeshInstance3D.new()
	var em_m := SphereMesh.new()
	em_m.radius = 0.042
	em_m.height = 0.084
	em_m.radial_segments = 12
	em_m.rings = 8
	ember.mesh = em_m
	ember.material_override = _mat_cache["cannonball_ember"]
	ember.position = Vector3(0.165, 0.516, 0.050)
	holder.add_child(ember)

	var ember_light := OmniLight3D.new()
	ember_light.position = Vector3(0.175, 0.525, 0.052)
	ember_light.light_color = Color(1.0, 0.58, 0.18)
	ember_light.light_energy = 1.8
	ember_light.omni_range = 3.0
	ember_light.shadow_enabled = false
	holder.add_child(ember_light)

	return {"holder": holder, "ember": ember}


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

	_cannonballs.append({
		"id": ball_id,
		"node": ball_root,
		"spin": spin_node,
		"ember": parts["ember"],
		"pos": origin,
		"vel": vel,
		"owner": owner_pid,
		"life": 3.5,
	})


func _step_cannonballs(delta: float, check_hits: bool) -> void:
	for i in range(_cannonballs.size() - 1, -1, -1):
		var b: Dictionary = _cannonballs[i]
		b["life"] = float(b["life"]) - delta
		var vel: Vector3 = b["vel"]
		vel.y += CANNON_GRAVITY * delta
		b["vel"] = vel
		var pos: Vector3 = (b["pos"] as Vector3) + vel * delta
		b["pos"] = pos
		var node := b["node"] as Node3D
		if is_instance_valid(node):
			node.position = pos
		var spin_node := b.get("spin", null) as Node3D
		if is_instance_valid(spin_node):
			spin_node.rotate_x(delta * 9.5)
			spin_node.rotate_z(delta * 4.2)
		var ember := b.get("ember", null) as Node3D
		if is_instance_valid(ember):
			var pulse: float = 0.85 + 0.30 * absf(sin(float(b["life"]) * 34.0))
			ember.scale = Vector3(pulse, pulse, pulse)

		var remove_me := float(b["life"]) <= 0.0 or pos.y < -12.0
		if check_hits and not remove_me:
			var owner_pid: int = int(b["owner"])
			for pid in _meta:
				if pid == owner_pid:
					continue
				var om: Dictionary = _meta[pid]
				if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0:
					continue
				var p3 := Vector3(float(om["x"]), float(om["y"]) + 0.9, float(om["z"]))
				if pos.distance_to(p3) <= CANNON_HIT_RADIUS:
					# 被炮弹击中：沿炮弹发射冲击方向后退数个身位
					var push_xz := Vector2(vel.x, vel.z)
					if push_xz.length_squared() < 0.01:
						push_xz = Vector2(0.0, -1.0)
					else:
						push_xz = push_xz.normalized()
					om["vx"] = float(om["vx"]) + push_xz.x * CANNON_KNOCKBACK
					om["vz"] = float(om["vz"]) + push_xz.y * CANNON_KNOCKBACK
					om["shoved_anim_t"] = 0.48
					if bool(om["is_local"]):
						_shake_trauma = maxf(_shake_trauma, 0.42)
						_show_banner("被过山车炮弹击中，向后击退！", Color("#ff8844"), 2.0)
					remove_me = true
					break
		if remove_me:
			if is_instance_valid(node):
				node.queue_free()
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
			var inp_iv: float = 0.033 if _meta.size() <= 8 else (0.045 if _meta.size() <= 12 else 0.050)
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
		_step_pendulums(delta)
		_advance_obstacles(delta)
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
	_step_obstacles(delta)
	_step_side_coasters(delta)
	_step_cannonballs(delta, true)
	_step_pedestal_refresh(delta)
	_step_players(delta)
	_step_gadgets(delta)
	_check_obstacle_hits()
	_check_end()

	if not _ended and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_sync_send_accum += delta
		if _sync_send_accum >= 0.05:
			_sync_send_accum = 0.0
			_broadcast_state_snapshot()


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
	if _any_coaster_busy():
		if _waiting_carriers_count() > 0 or _free_coaster_count() == 0:
			_pedestal_available = false
			return
	if not _pedestal_available:
		_pedestal_cd -= delta
		if _pedestal_cd <= 0.0 and _free_coaster_count() > 0:
			_pedestal_available = true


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
				# 人机乘过山车时瞄准跑道上的对手发射唯一 1 枚炮弹
				if bool(rm.get("is_bot", false)) and int(rm.get("coaster_ammo", 0)) > 0:
					rm["bot_fire_delay"] = float(rm.get("bot_fire_delay", 1.2)) - delta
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
	if bool(m["is_local"]):
		_exit_turret_mode()
		_show_banner("成功乘过山车回到起点！累计完成 %d 趟，继续前进！" % int(m["deliveries"]), Color("#6effa8"), 2.8)


func _update_hud(delta: float) -> void:
	var rem_secs := maxi(0, int(ceil(_time_left)))
	var mins := rem_secs / 60
	var secs := rem_secs % 60
	if _timer_label != null:
		_timer_label.text = "%02d:%02d" % [mins, secs]
		_timer_label.add_theme_color_override("font_color", Color("#ff5544") if _time_left <= 15.0 else Color.WHITE)

	var local_m: Dictionary = {}
	for pid in _meta:
		if bool(_meta[pid]["is_local"]):
			local_m = _meta[pid]
			break

	var local_has_item := bool(local_m.get("has_item", false))
	var local_riding := int(local_m.get("riding_coaster", -1))

	if _crosshair_root != null:
		_crosshair_root.visible = (local_riding >= 0)

	for i in range(_side_coasters.size()):
		var c: Dictionary = _side_coasters[i]
		var st: String = str(c["state"])
		var lb := c.get("loaded_ball", null) as Node3D
		if is_instance_valid(lb):
			var rpid: int = int(c.get("rider_pid", -1))
			if rpid >= 0 and _meta.has(rpid):
				lb.visible = (int(_meta[rpid].get("coaster_ammo", 0)) > 0)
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

	if _danger_vignette != null:
		var target_col := Color(1.0, 0.10, 0.06, 0.0)
		if bool(local_m.get("dying", false)):
			target_col = Color(0.75, 0.04, 0.04, 0.36)
		elif _shake_trauma > 0.12:
			target_col = Color(1.0, 0.12, 0.06, minf(0.32, _shake_trauma * 0.55))
		elif float(local_m.get("invuln", 0.0)) > 0.0:
			target_col = Color(0.95, 0.72, 0.25, 0.08)
		_danger_vignette.color = _danger_vignette.color.lerp(target_col, clampf(delta * 10.0, 0.0, 1.0))


func _spawn_airdrop_crates() -> void:
	pass

func _spawn_blood_stain(bx: float, bz: float) -> void:
	if _fx_root == null:
		return
	if not _mat_cache.has("blood_mat"):
		_mat_cache["blood_mat"] = _pbr_mat(Color(0.42, 0.015, 0.018), 0.14, 0.08, 0, 0.1, 1.0, Color(0.16, 0.005, 0.005), 0.25, 0.94)
	var bmat: Material = _mat_cache["blood_mat"]

	while _blood_stains.size() >= 24:
		var old: Dictionary = _blood_stains[0]
		if is_instance_valid(old["node"]):
			(old["node"] as Node).queue_free()
		_blood_stains.remove_at(0)

	var stain := Node3D.new()
	stain.position = Vector3(bx, 0.022, bz)
	_fx_root.add_child(stain)
	_cyl(stain, 0.68, 0.72, 0.014, Vector3.ZERO, bmat, "", 16)
	_cyl(stain, 0.36, 0.40, 0.014, Vector3(0.42, 0.0, 0.24), bmat, "", 12)
	_cyl(stain, 0.28, 0.32, 0.014, Vector3(-0.38, 0.0, -0.28), bmat, "", 12)
	_cyl(stain, 0.18, 0.20, 0.014, Vector3(0.22, 0.0, -0.46), bmat, "", 10)
	_blood_stains.append({"node": stain, "life": 22.0})


# ---------------------------------------------------------------------------
# 机关系统：2 座悬崖大摆锤（正面阻挡 / 侧面撞飞下悬崖）+ 红(蹲)/蓝(跳)单线激光
# ---------------------------------------------------------------------------
func _step_pendulums(_delta: float) -> void:
	for p in _pendulums:
		var spd: float = float(p["speed"])
		var ph: float = float(p["phase"])
		var max_a: float = float(p["max_angle"])
		var ang: float = sin(_elapsed * spd + ph) * max_a
		var ang_vel: float = cos(_elapsed * spd + ph) * max_a * spd
		var arm: float = float(p["arm_len"])
		p["angle"] = ang
		p["ang_vel"] = ang_vel
		p["hx"] = sin(ang) * arm
		p["hy"] = PENDULUM_PIVOT_Y - cos(ang) * arm
		var node := p["node"] as Node3D
		if is_instance_valid(node):
			node.rotation.z = ang


func _advance_obstacles(delta: float) -> void:
	for i in range(_obstacles.size() - 1, -1, -1):
		var obs: Dictionary = _obstacles[i]
		var spd := float(obs["speed"])
		var nz := float(obs["z"]) - spd * delta
		obs["z"] = nz
		var node := obs["node"] as Node3D
		if is_instance_valid(node):
			node.position.z = nz
		if nz < OBS_DESPAWN_Z:
			if is_instance_valid(node):
				node.queue_free()
			_obstacles.remove_at(i)


func _step_obstacles(delta: float) -> void:
	var t := clampf(_elapsed / ROUND_TIME, 0.0, 1.0)
	var cur_interval := lerpf(OBS_INTERVAL_START, OBS_INTERVAL_END, t)
	var cur_speed := lerpf(OBS_SPEED_START, OBS_SPEED_END, t)

	_obs_spawn_timer -= delta
	if _obs_spawn_timer <= 0.0:
		_obs_spawn_timer = cur_interval
		_spawn_obstacle(cur_speed)

	_advance_obstacles(delta)


func _spawn_obstacle(base_speed: float) -> void:
	if _fx_root == null:
		return
	var types: Array[String] = ["red_crouch", "cyan_jump"]
	var pick: String = types[randi() % types.size()]
	if pick == _last_obs_type and randf() < 0.72:
		pick = "cyan_jump" if pick == "red_crouch" else "red_crouch"
	_last_obs_type = pick
	_obs_seq += 1
	_create_obstacle_visual(_obs_seq, pick, base_speed)
	if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_obstacle.rpc(_obs_seq, pick, base_speed)


func _create_obstacle_visual(obs_id: int, pick: String, base_speed: float) -> void:
	if _fx_root == null:
		return
	var laser_half_w: float = _runway_half_w()
	var root := Node3D.new()
	root.position = Vector3(0.0, 0.0, OBS_SPAWN_Z)
	_fx_root.add_child(root)

	if not _mat_cache.has("laser_red"):
		_mat_cache["laser_red"] = _pbr_mat(Color(1.0, 0.02, 0.05), 0.12, 0.0, 0, 0.1, 1.0, Color(1.0, 0.02, 0.05), 2.7)
	if not _mat_cache.has("laser_cyan"):
		_mat_cache["laser_cyan"] = _pbr_mat(Color(0.04, 0.88, 1.0), 0.12, 0.0, 0, 0.1, 1.0, Color(0.02, 0.82, 1.0), 2.8)
	if not _mat_cache.has("laser_cyan_floor"):
		_mat_cache["laser_cyan_floor"] = _pbr_mat(Color(0.04, 0.88, 1.0), 0.2, 0.0, 0, 0.1, 1.0, Color(0.02, 0.82, 1.0), 1.6, 0.42)
	if not _mat_cache.has("laser_emitter"):
		_mat_cache["laser_emitter"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.18, 0.17, 0.16), 0.45, 0.85, Vector3(0.4, 0.4, 0.4))

	var emit_mat: Material = _mat_cache["laser_emitter"]
	var min_y: float = 1.12
	var max_y: float = 1.88
	var beam_y: float = 1.52
	var beam_mat: Material = _mat_cache["laser_red"]

	if pick == "cyan_jump":
		min_y = 0.0
		max_y = 0.68
		beam_y = 0.34
		beam_mat = _mat_cache["laser_cyan"]
		_box(root, Vector3(laser_half_w * 2.0, 0.02, 0.24), Vector3(0.0, 0.025, 0.0), _mat_cache["laser_cyan_floor"])
	else:
		min_y = 1.12
		max_y = 1.88
		beam_y = 1.52
		beam_mat = _mat_cache["laser_red"]

	var beam := _cyl(root, 0.072, 0.072, laser_half_w * 2.0, Vector3(0.0, beam_y, 0.0), beam_mat, "", 12)
	beam.rotation_degrees.z = 90.0
	for sx in [-laser_half_w, laser_half_w]:
		_box(root, Vector3(0.24, 0.28, 0.28), Vector3(float(sx), beam_y, 0.0), emit_mat)

	_obstacles.append({
		"id": obs_id,
		"node": root,
		"type": pick,
		"z": OBS_SPAWN_Z,
		"speed": base_speed,
		"min_y": min_y,
		"max_y": max_y,
		"half_z": 0.26,
		"half_w": laser_half_w,
	})


func _trigger_laser_death(pid: int, m: Dictionary) -> void:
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
	m["has_item"] = false

	if _on_bridge_or_ground(m):
		_spawn_blood_stain(px, pz)
		if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
			_rpc_blood_stain.rpc(px, pz)

	if bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.45)
		_show_banner("被激光击中倒地！即将返回起点复活...", Color("#ff5555"), 1.6)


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

		# 2. 红/蓝单线激光
		if float(m["invuln"]) > 0.0 or bool(m.get("has_item", false)):
			continue
		for obs in _obstacles:
			var oz: float = float(obs["z"])
			if absf(pz - oz) > float(obs["half_z"]) + player_r:
				continue
			if p_max_y <= float(obs["min_y"]) or p_min_y >= float(obs["max_y"]):
				continue
			var obs_hw: float = float(obs.get("half_w", 3.3))
			if px + player_r > -obs_hw and px - player_r < obs_hw:
				_trigger_laser_death(pid, m)
				break


# ---------------------------------------------------------------------------
# 玩家移动、悬崖坠落、拿头盔、坐过山车与正前方推搡抢夺
# ---------------------------------------------------------------------------
func _step_players(delta: float) -> void:
	var outer_x_bound: float = _coaster_x_abs() + 6.5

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

		if want_jump and bool(m["grounded"]):
			m["vy"] = JUMP_VELOCITY
			m["grounded"] = false
			m["crouching"] = false
		else:
			m["crouching"] = want_crouch and bool(m["grounded"])

		m["dir"] = move_world
		if move_world.length_squared() > 0.01:
			var fdir: Vector2 = move_world.normalized()
			m["facing_dir"] = fdir
			m["yaw"] = atan2(fdir.x, fdir.y)

		var is_crouching := bool(m["crouching"])
		var carrying := bool(m.get("has_item", false))
		var cur_spd: float = (CARRY_CROUCH_SPEED if carrying else CROUCH_RUN_SPEED) if is_crouching else (CARRY_RUN_SPEED if carrying else BASE_RUN_SPEED)

		var dx: float = move_world.x * cur_spd * delta
		var dz: float = move_world.y * cur_spd * delta

		if float(m["oil_slide"]) > 0.0:
			var odir: Vector2 = m.get("oil_dir", Vector2(0.0, 1.0))
			dx += odir.x * float(m["oil_slide"]) * delta
			dz += odir.y * float(m["oil_slide"]) * delta
			m["oil_slide"] = maxf(0.0, float(m["oil_slide"]) - delta * 3.5)

		dx += float(m["vx"]) * delta
		dz += float(m["vz"]) * delta
		m["vx"] = lerpf(float(m["vx"]), 0.0, delta * 5.2)
		m["vz"] = lerpf(float(m["vz"]), 0.0, delta * 5.2)

		# 不再在主跑道边强行阻挡 X，允许被大摆锤侧面撞飞或走偏时掉下悬崖！
		m["x"] = clampf(float(m["x"]) + dx, -outer_x_bound, outer_x_bound)
		m["z"] = clampf(float(m["z"]) + dz, 0.5, TRACK_DEPTH - 0.6)

		m["vy"] = float(m["vy"]) + GRAVITY * delta
		m["y"] = float(m["y"]) + float(m["vy"]) * delta
		if _on_bridge_or_ground(m):
			if float(m["y"]) <= 0.0:
				m["y"] = 0.0
				m["vy"] = 0.0
				m["grounded"] = true
		else:
			if float(m["y"]) < 0.0:
				m["grounded"] = false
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
		_pedestal_cd = 0.75
		if bool(m["is_local"]):
			if _free_coaster_count() > 0:
				_show_banner("拿到三角障碍头盔！快坐上左右两侧悬崖过山车！", Color("#ffcf70"), 2.6)
			else:
				_show_banner("拿到头盔！过山车正忙，请等待空车并防备他人推搡抢盔！", Color("#ff9d47"), 2.8)


func _check_coaster_boarding(pid: int, m: Dictionary) -> void:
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
			m["bot_fire_delay"] = randf_range(1.0, 2.6)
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
	var dir := Vector2(0.0, 1.0)
	var want_jump := false
	var want_crouch := false
	var want_shove := false

	if has_item:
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
			var wait_p := Vector2(sin(_elapsed * 1.4 + float(pid)) * 2.2, COASTER_BOARD_Z - 0.5)
			var to_w := wait_p - Vector2(x, z)
			dir = to_w.normalized() if to_w.length() > 0.4 else Vector2.ZERO
	else:
		if z >= 22.0 and z <= ZONE_C_END + 1.0:
			var bx: float = clampf(float(m.get("bot_target_bx", 0.0)), -rw_half + 0.9, rw_half - 0.9)
			if absf(x - bx) > 0.35:
				dir.x = clampf((bx - x) * 1.9, -1.0, 1.0)
		elif z >= 38.5:
			if _pedestal_available:
				var to_ped := Vector2(-x, ITEM_PEDESTAL_Z - z)
				dir = to_ped.normalized() if to_ped.length() > 0.2 else Vector2.ZERO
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
					dir = to_t.normalized() if to_t.length() > 0.2 else Vector2.ZERO
					if best_d <= SHOVE_RANGE - 0.15 and float(m["shove_cd"]) <= 0.0:
						want_shove = true
				else:
					var idle_p := Vector2(sin(float(pid) * 1.7) * 1.8, ITEM_PEDESTAL_Z - 1.5)
					var to_i := idle_p - Vector2(x, z)
					dir = to_i.normalized() if to_i.length() > 0.5 else Vector2.ZERO

		# 保持远离悬崖边缘
		if z > 6.0 and z < ZONE_B_END:
			if x > rw_half - 0.85:
				dir.x = -0.8
			elif x < -rw_half + 0.85:
				dir.x = 0.8

		for obs in _obstacles:
			var dz: float = float(obs["z"]) - z
			if dz >= -0.40 and dz <= 3.6 and bool(m["grounded"]):
				if str(obs.get("type", "")) == "cyan_jump":
					want_jump = true
				else:
					want_crouch = true
				break

	# 躲避大摆锤侧面撞击
	for p in _pendulums:
		var pdz: float = float(p["z"]) - z
		if pdz > -0.5 and pdz < 4.2:
			var pred_ang: float = sin((_elapsed + 0.25) * float(p["speed"]) + float(p["phase"])) * float(p["max_angle"])
			var pred_hx: float = sin(pred_ang) * float(p["arm_len"])
			var pred_hy: float = PENDULUM_PIVOT_Y - cos(pred_ang) * float(p["arm_len"])
			if pred_hy < 2.25 and absf(x - pred_hx) < float(p["half_w"]) + 1.0:
				var evade_side := 1.0 if (x >= pred_hx and pred_hx < rw_half - 1.2) or (pred_hx <= -rw_half + 1.2) else -1.0
				dir.x = clampf(evade_side * 0.9, -1.0, 1.0)
				break

	m["bot_gadget_timer"] = float(m["bot_gadget_timer"]) - delta
	var want_gadget := false
	if float(m["bot_gadget_timer"]) <= 0.0 and z > 10.0 and not str(m.get("gadget", "")).is_empty():
		want_gadget = true

	if not want_shove and float(m["shove_cd"]) <= 0.0:
		for opid in _meta:
			if opid == pid:
				continue
			var om: Dictionary = _meta[opid]
			if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0 or float(om.get("invuln", 0.0)) > 0.0:
				continue
			var dist := Vector2(float(om["x"]) - x, float(om["z"]) - z).length()
			if bool(om.get("has_item", false)) and dist <= SHOVE_RANGE - 0.1 and randf() < 0.55:
				want_shove = true
				break
			elif dist <= 1.75 and randf() < 0.03:
				want_shove = true
				break

	return {"dir": dir.limit_length(1.0), "jump": want_jump, "crouch": want_crouch, "shove": want_shove, "gadget": want_gadget}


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
	m["crouching"] = false
	m["oil_slide"] = 0.0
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
	if bool(m["is_local"]) and _sfx_shove != null:
		_sfx_shove.play()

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

	# 推人瞬间轻微向前发力
	m["vx"] = float(m["vx"]) + aim_dir.x * 2.8
	m["vz"] = float(m["vz"]) + aim_dir.y * 2.8

	var hit_any := false
	var stolen_msg := ""

	for opid in _meta:
		if opid == pid:
			continue
		var om: Dictionary = _meta[opid]
		if not bool(om["alive"]) or bool(om.get("dying", false)) or int(om.get("riding_coaster", -1)) >= 0 or float(om.get("invuln", 0.0)) > 0.0:
			continue
		var delta_p := Vector2(float(om["x"]) - sx, float(om["z"]) - sz)
		var dist := delta_p.length()
		if dist <= SHOVE_RANGE and dist > 0.05:
			var to_target: Vector2 = delta_p / dist
			# 严格正前方判定（dot >= 0.78 约 ±38° 且横向偏差 <= 0.95m），必须正对着才能推到
			var lat_off: float = absf(aim_dir.x * delta_p.y - aim_dir.y * delta_p.x)
			if to_target.dot(aim_dir) < 0.78 or lat_off > 0.95:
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

	# 中段临崖栈道：超出左右边缘即坠落悬崖！
	if z < ZONE_B_END:
		return absf(x) <= rw_half

	# 熔岩断桥段
	var xs := _bridge_xs()
	var bw_half: float = minf(float(_layout["main_bridge_width"]), rw_half * 0.78) * 0.5
	for bx in xs["main"]:
		var fbx: float = clampf(float(bx), -rw_half + 1.0, rw_half - 1.0)
		if absf(x - fbx) <= bw_half:
			return true
	for sx in xs["short"]:
		var fsx: float = clampf(float(sx), -rw_half + 0.6, rw_half - 0.6)
		if absf(x - fsx) <= float(_layout["shortcut_width"]) * 0.5:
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
		var mag := _shake_trauma * _shake_trauma * 0.34
		shake = Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)

	var rc: int = int(local_m.get("riding_coaster", -1))
	if rc >= 0 and rc < _side_coasters.size():
		# 乘坐过山车时：相机位于炮台后上方，视野正对跑道中央且能清晰看到车内黑铁火炮与待发黑铁炮弹
		var c: Dictionary = _side_coasters[rc]
		var aim: Vector3 = _local_turret_aim_dir(rc)
		var cam_pos := Vector3(float(c["x"]) - float(c["facing_inward"]) * 0.35, 1.68, float(c["z"]))
		_cam.position = _cam.position.lerp(cam_pos, clampf(delta * 14.0, 0.0, 1.0)) + shake
		_cam.look_at(_cam.position + aim * 12.0, Vector3.UP)

		# 同步旋转过山车上的 3D 炮管朝向准心，并控制待发黑色炮弹显隐
		var cannon := c.get("cannon", null) as Node3D
		if is_instance_valid(cannon):
			var base_yaw: float = PI * 0.5 if rc == 0 else -PI * 0.5
			cannon.rotation.y = base_yaw + _turret_yaw_off
			cannon.rotation.x = -_turret_pitch
		var loaded_ball := c.get("loaded_ball", null) as Node3D
		if is_instance_valid(loaded_ball):
			loaded_ball.visible = (int(local_m.get("coaster_ammo", 0)) > 0)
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
	var visual := m["visual"] as Node3D
	if visual != null:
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

	var carry_node := m.get("carry_node", null) as Node3D
	if carry_node != null:
		carry_node.visible = has_item and not is_dying
		if carry_node.visible:
			carry_node.position.y = (1.16 if is_crouching else (1.55 if is_riding else 1.88)) + sin(_elapsed * 5.0 + float(pid)) * 0.05
			carry_node.rotation.y += delta * 2.4

	var tag := m["tag"] as Label3D
	if tag != null:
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


func _step_fx(delta: float) -> void:
	if is_instance_valid(_pedestal_core):
		_pedestal_core.rotation.y += delta * 2.2
		_pedestal_core.position.y = 1.35 + sin(_elapsed * 3.0) * 0.14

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
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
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
		push_error("[MPGM][play-dead-gatling] Official character GLB missing (%s); MP_PCK_PATH='%s'. Refusing placeholder fallback." % [MP_CHAR_GLB, OS.get_environment("MP_PCK_PATH")])
		return null
	var res = ResourceLoader.load(MP_CHAR_GLB)
	if not (res is PackedScene):
		push_error("[MPGM][play-dead-gatling] Failed to load official character GLB as PackedScene: %s (got %s)" % [MP_CHAR_GLB, str(res)])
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
		push_error("[MPGM][play-dead-gatling] Official character rig missing Armature/Skeleton3D")
		return
	var has_custom: bool = not customization.is_empty()
	var cm := sk.get_node_or_null("character mesh") as MeshInstance3D
	if cm != null:
		_mp_apply_body_materials(cm, idx, customization)
	else:
		push_error("[MPGM][play-dead-gatling] Official character Skeleton3D missing 'character mesh'")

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
	var shadow := MeshInstance3D.new()
	var shm := CylinderMesh.new()
	shm.top_radius = 0.50
	shm.bottom_radius = 0.50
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
			rig.scale = Vector3(char_scale, char_scale, char_scale)
			visual.add_child(rig)
			_mp_customize(rig, idx, customization)
			anim = _mp_anim(rig)
		else:
			if inst != null:
				inst.free()
			push_error("[MPGM][play-dead-gatling] Official GLB root is not Node3D for player %d (%s)" % [idx + 1, nick])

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
