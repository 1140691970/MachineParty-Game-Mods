extends Node3D

## 《60秒障碍冲刺》（play-dead-gatling）— 第一人称 68m 工业工厂躲避障碍冲刺关卡（单文件自包含）
##
## 操作（第一人称）：
##   - [W/S/A/D] 沿视线前进/后退/左右横移，[鼠标移动] 或 [←/→] 转向
##   - [Space] 跳跃躲避低矮横杆
##   - [Shift/Ctrl/C] 低姿滑铲钻过高位横梁（须起身后才能再次滑铲）
##   - [鼠标左键 / E] 近身推人
##   - [F/鼠标右键] 释放恶搞道具（延迟尖叫鸡 / 重油喷壶 / 马桶搋子钩 / 隐形弹射垫）
##
## 8–12 人动态扩容：<=8 人走 StandardMode，>8 人走 ExpandedMode。

signal round_finished(scores: Dictionary)

# ---------------------------------------------------------------------------
# 全局核心难度与空间参数（60s 障碍冲刺）
# ---------------------------------------------------------------------------
const ROUND_TIME := 60.0
const TRACK_DEPTH := 68.0           # 紧凑 68m 纵深
const ZONE_A_END := 10.0            # 起跑段 Z: 0~10
const ZONE_B_END := 36.0            # 中段冲刺区 Z: 10~36
const ZONE_C_END := 54.0            # 熔渣断桥深渊 Z: 36~54
const DOOR_Z := 66.0                # 终点防爆门 Z=66
const DOOR_OPEN_H := 3.1            # 防爆门常开高度

const BASE_RUN_SPEED := 5.2
const PLAYER_STAND_HEIGHT := 1.75
const PLAYER_SLIDE_HEIGHT := 0.75
const JUMP_VELOCITY := 8.8
const GRAVITY := -22.0
const SLIDE_DURATION := 0.65
const SLIDE_STANDUP_TIME := 0.26
const SLIDE_COOLDOWN := 0.0
const SLIDE_SPEED := 8.4
const SLIDE_OIL := 7.2
const INVULN_DURATION := 1.5
const SHOVE_COOLDOWN := 2.0

const OBS_SPAWN_Z := DOOR_Z - 1.5   # 障碍物从终点附近生成
const OBS_DESPAWN_Z := -2.0         # 越过起点后销毁
const OBS_INTERVAL_START := 2.30    # 初始生成间隔 (s)
const OBS_INTERVAL_END := 1.25      # 后期最短生成间隔 (s)
const OBS_SPEED_START := 8.5        # 初始推进速度 (m/s)
const OBS_SPEED_END := 13.5         # 后期推进速度 (m/s)
const OBS_GAP_WIDTH := 2.4          # 带缺口防爆墙通行宽度

const MODE_STANDARD := 0
const MODE_EXPANDED := 1

const MP_TEX_FLOOR := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba floor5.png"
const MP_TEX_WALL := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba walls1.png"
const MP_TEX_BRICK := "res://minigames/burn_recycle/models/burn recycle visuals6/burn recycle visuals6_burn and recycle brick wall bake.png"
const MP_TEX_HEAVY_RUST := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust2.png"
const MP_TEX_DARK_METAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_shotgun device metal darkened3.png"
const MP_TEX_METAL_PLATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_metal plate1.png"
const MP_TEX_PIPES := "res://minigames/forklift_certified/models/forklift certified visuals1/forklift certified visuals1_fc pipes2.png"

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

var _obstacles: Array = []
var _obs_spawn_timer: float = 0.8
var _obs_seq: int = 0
var _last_obs_type: String = ""
var _airdrop_timer: float = 8.0

var _gadgets: Array = []
var _airdrops: Array = []
var _tracers: Array = []

var _is_server_sim: bool = true
var _local_pid: int = 1
var _remote_inputs: Dictionary = {}
var _pending_jump: bool = false
var _pending_slide: bool = false
var _pending_shove: bool = false
var _pending_gadget: bool = false
var _prev_action_bits: int = 0
var _input_send_accum: float = 0.0
var _sync_send_accum: float = 0.0
var _mat_cache: Dictionary = {}

# 第一人称相机与 Viewmodel
var _cam: Camera3D = null
var _fp_yaw: float = 0.0            # 0 = 朝向 +Z（终点）
var _fp_pitch: float = -0.06
var _fp_eye_offset: float = 1.52
var _fp_roll: float = 0.0
var _fp_bob: float = 0.0
var _fp_kick_anim: float = 0.0
var _fp_hands: Node3D = null
var _fp_rig: Node3D = null
var _fp_skel: Skeleton3D = null
var _fp_held_item: Node3D = null
var _fp_last_gadget: String = "__init__"
var _shake_trauma: float = 0.0
var _lava_mat: ShaderMaterial = null

# HUD
var _timer_label: Label = null
var _hud_label: Label = null
var _breath_bar: ProgressBar = null
var _breath_box: PanelContainer = null
var _slide_label: Label = null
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


func _spawn_points(count: int) -> Array:
	var half_w: float = _layout["lane_half_width"]
	var points: Array = []
	if _mode == MODE_EXPANDED:
		var rows := [{"z": 3.8, "off": 0.0}, {"z": 2.0, "off": 0.55}]
		var idx := 0
		for r in rows:
			var n: int = mini(8, count - idx)
			for c in range(n):
				var x: float = r["off"] if n <= 1 else r["off"] + lerpf(-half_w + 0.9, half_w - 0.9, float(c) / float(n - 1))
				points.append({"x": x, "z": r["z"]})
				idx += 1
	else:
		for i in range(count):
			var x: float = 0.0 if count <= 1 else lerpf(-half_w + 0.9, half_w - 0.9, float(i) / float(count - 1))
			points.append({"x": x, "z": 2.8})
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


func _input(event: InputEvent) -> void:
	if not _active or _ended:
		return
	if is_inside_tree() and get_tree().paused:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_fp_yaw -= mm.relative.x * 0.0024
		_fp_pitch = clampf(_fp_pitch - mm.relative.y * 0.0022, deg_to_rad(-65.0), deg_to_rad(72.0))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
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
# 环境、第一人称相机与双手 Viewmodel
# ---------------------------------------------------------------------------
func _build_env() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	# 机械狂欢官方封闭暗暖重工业车间氛围
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.042, 0.036)

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.28, 0.22)
	env.ambient_light_energy = 0.62

	env.fog_enabled = true
	env.fog_light_color = Color(0.10, 0.075, 0.06)
	env.fog_density = 0.011

	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 1.4

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.30
	env.glow_bloom = 0.12
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -24.0, 0.0)
	sun.light_color = Color(1.0, 0.85, 0.66)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-34.0, 150.0, 0.0)
	rim.light_color = Color(0.76, 0.56, 0.38)
	rim.light_energy = 0.38
	add_child(rim)

	_cam = Camera3D.new()
	_cam.name = "FirstPersonCamera"
	_cam.fov = 74.0
	_cam.near = 0.08
	_cam.current = true
	add_child(_cam)
	_cam.position = Vector3(0.0, 1.52, 2.0)

	_build_fp_viewmodel()


func _build_fp_viewmodel() -> void:
	if _cam == null:
		return
	_fp_hands = Node3D.new()
	_fp_hands.name = "FPHands"
	_cam.add_child(_fp_hands)

	_fp_rig = null
	_fp_skel = null
	var packed := _mp_load_char_scene()
	if packed == null:
		push_error("[MPGM][play-dead-gatling] Official GLB missing for first-person hands; refusing placeholder fallback.")
		return

	var inst := packed.instantiate()
	if not (inst is Node3D):
		if inst != null:
			inst.free()
		push_error("[MPGM][play-dead-gatling] Official GLB root is not Node3D for first-person hands.")
		return

	_fp_rig = inst as Node3D
	_fp_rig.name = "OfficialFPHandsRig"
	_fp_rig.scale = Vector3(0.36, 0.36, 0.36)
	# Armature inside main character2.glb faces -Z by default; offset behind camera near plane so torso stays clipped behind eye while arms reach forward.
	_fp_rig.position = Vector3(0.0, -1.27, 0.46)
	_fp_hands.add_child(_fp_rig)

	var ap := _fp_rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap != null:
		ap.stop()
	for child in _fp_rig.find_children("*", "MeshInstance3D", true, false):
		(child as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_fp_skel = _fp_rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if _fp_skel == null:
		push_error("[MPGM][play-dead-gatling] Official FP GLB missing Armature/Skeleton3D.")
		return

	_pose_fp_hands()
	_apply_fp_suit_customization(0, [])

	_fp_held_item = Node3D.new()
	var hand_r_idx: int = _fp_skel.find_bone("hand.R")
	if hand_r_idx >= 0:
		var att := BoneAttachment3D.new()
		att.name = "FPRightHandItemAttachment"
		att.bone_name = &"hand.R"
		att.bone_idx = hand_r_idx
		_fp_skel.add_child(att)
		_fp_held_item.position = Vector3(0.02, 0.28, -0.10)
		_fp_held_item.rotation_degrees = Vector3(-82.0, 0.0, 0.0)
		_fp_held_item.scale = Vector3.ONE
		att.add_child(_fp_held_item)
	else:
		_fp_held_item.position = Vector3(0.25, -0.15, -0.44)
		_fp_hands.add_child(_fp_held_item)


func _pose_fp_hands() -> void:
	if _fp_skel == null:
		return
	for hide_bone in ["neck", "thigh.L", "thigh.R"]:
		var b_idx: int = _fp_skel.find_bone(hide_bone)
		if b_idx >= 0:
			_fp_skel.set_bone_pose_scale(b_idx, Vector3(0.0001, 0.0001, 0.0001))

	_set_fp_bone_rot("shoulder.L", Vector3(deg_to_rad(-10.0), 0.0, deg_to_rad(-22.0)))
	_set_fp_bone_rot("upper_arm.L", Vector3(deg_to_rad(-22.0), deg_to_rad(14.0), deg_to_rad(-74.0)))
	_set_fp_bone_rot("forearm.L", Vector3(deg_to_rad(22.0), 0.0, deg_to_rad(14.0)))
	_set_fp_bone_rot("hand.L", Vector3(deg_to_rad(10.0), deg_to_rad(-18.0), deg_to_rad(14.0)))
	_set_fp_bone_rot("fingers1.L", Vector3(0.0, 0.0, deg_to_rad(32.0)))
	_set_fp_bone_rot("fingers2.L", Vector3(0.0, 0.0, deg_to_rad(42.0)))
	_set_fp_bone_rot("fingers3.L", Vector3(0.0, 0.0, deg_to_rad(35.0)))
	_set_fp_bone_rot("thumb1.L", Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(24.0)))
	_set_fp_bone_rot("thumb2.L", Vector3(0.0, 0.0, deg_to_rad(25.0)))

	_set_fp_bone_rot("shoulder.R", Vector3(deg_to_rad(10.0), 0.0, deg_to_rad(-22.0)))
	_set_fp_bone_rot("upper_arm.R", Vector3(deg_to_rad(22.0), deg_to_rad(-14.0), deg_to_rad(-74.0)))
	_set_fp_bone_rot("forearm.R", Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(14.0)))
	_set_fp_bone_rot("hand.R", Vector3(deg_to_rad(-10.0), deg_to_rad(18.0), deg_to_rad(14.0)))
	_set_fp_bone_rot("fingers1.R", Vector3(0.0, 0.0, deg_to_rad(38.0)))
	_set_fp_bone_rot("fingers2.R", Vector3(0.0, 0.0, deg_to_rad(48.0)))
	_set_fp_bone_rot("fingers3.R", Vector3(0.0, 0.0, deg_to_rad(40.0)))
	_set_fp_bone_rot("thumb1.R", Vector3(deg_to_rad(22.0), 0.0, deg_to_rad(24.0)))
	_set_fp_bone_rot("thumb2.R", Vector3(0.0, 0.0, deg_to_rad(25.0)))


func _set_fp_bone_rot(bone_name: String, euler_rad: Vector3) -> void:
	if _fp_skel == null:
		return
	var idx: int = _fp_skel.find_bone(bone_name)
	if idx < 0:
		return
	var rest_q: Quaternion = _fp_skel.get_bone_rest(idx).basis.get_rotation_quaternion()
	var delta_q: Quaternion = Quaternion.from_euler(euler_rad)
	_fp_skel.set_bone_pose_rotation(idx, rest_q * delta_q)


func _apply_fp_suit_customization(idx: int, customization: Array) -> void:
	if _fp_rig == null:
		return
	var sk := _fp_rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if sk == null:
		return
	var cm := sk.get_node_or_null("character mesh") as MeshInstance3D
	if cm != null:
		_mp_apply_body_materials(cm, idx, customization)


func _refresh_fp_held_item(gadget_type: String) -> void:
	if _fp_held_item == null or gadget_type == _fp_last_gadget:
		return
	_fp_last_gadget = gadget_type
	for ch in _fp_held_item.get_children():
		ch.queue_free()
	if gadget_type.is_empty() or not MP_FP_GADGET_GLBS.has(gadget_type):
		return
	var cfg: Dictionary = MP_FP_GADGET_GLBS[gadget_type]
	var prop_path: String = str(cfg.get("path", ""))
	if not _mp_ensure_official_pck() or prop_path.is_empty():
		push_error("[MPGM][play-dead-gatling] Official gadget GLB unavailable: %s" % prop_path)
		return
	var packed = _mp_opt(prop_path)
	if not (packed is PackedScene):
		push_error("[MPGM][play-dead-gatling] Official gadget GLB missing: %s" % prop_path)
		return
	var inst := (packed as PackedScene).instantiate()
	if not (inst is Node3D):
		if inst != null:
			inst.free()
		push_error("[MPGM][play-dead-gatling] Official gadget GLB root is not Node3D: %s" % prop_path)
		return
	var prop_node: Node3D = inst as Node3D
	prop_node.name = "OfficialFPGadget_%s" % gadget_type
	prop_node.scale = cfg.get("scale", Vector3.ONE)
	prop_node.position = cfg.get("pos", Vector3.ZERO)
	prop_node.rotation_degrees = cfg.get("rot_deg", Vector3.ZERO)
	for child in prop_node.find_children("*", "MeshInstance3D", true, false):
		(child as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fp_held_item.add_child(prop_node)


# ---------------------------------------------------------------------------
# 第一人称 HUD（官方 Terminal F4 复古工业风格，无多余装饰卡片）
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

	# 受击红闪 / 无敌微光全屏晕影
	_danger_vignette = ColorRect.new()
	_danger_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_danger_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danger_vignette.color = Color(1.0, 0.08, 0.04, 0.0)
	root_ctrl.add_child(_danger_vignette)

	# 屏幕中心极简十字准星
	var cross_h := ColorRect.new()
	cross_h.set_anchors_preset(Control.PRESET_CENTER)
	cross_h.offset_left = -7
	cross_h.offset_right = 7
	cross_h.offset_top = -1
	cross_h.offset_bottom = 1
	cross_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross_h.color = Color(0.96, 0.92, 0.84, 0.65)
	root_ctrl.add_child(cross_h)

	var cross_v := ColorRect.new()
	cross_v.set_anchors_preset(Control.PRESET_CENTER)
	cross_v.offset_left = -1
	cross_v.offset_right = 1
	cross_v.offset_top = -7
	cross_v.offset_bottom = 7
	cross_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross_v.color = Color(0.96, 0.92, 0.84, 0.65)
	root_ctrl.add_child(cross_v)

	# 顶部中央粗体 Terminal F4 倒计时 + 紧凑状态行
	var top_box := VBoxContainer.new()
	top_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_box.offset_left = -220
	top_box.offset_right = 220
	top_box.offset_top = 12
	top_box.offset_bottom = 78
	top_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(top_box)

	_timer_label = Label.new()
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 34)
	_timer_label.add_theme_color_override("font_color", Color.WHITE)
	_timer_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_timer_label.add_theme_constant_override("outline_size", 7)
	_timer_label.text = "01:00"
	top_box.add_child(_timer_label)

	_hud_label = Label.new()
	_hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_label.add_theme_font_size_override("font_size", 15)
	_hud_label.add_theme_color_override("font_color", Color("#e8dfd2"))
	_hud_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud_label.add_theme_constant_override("outline_size", 4)
	_hud_label.text = "距终点 63m  |  通关 0/1"
	top_box.add_child(_hud_label)

	# 滑铲进度条（直角工业扁平条，仅滑铲时显示）
	_breath_box = PanelContainer.new()
	_breath_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_breath_box.offset_left = -120
	_breath_box.offset_right = 120
	_breath_box.offset_top = -110
	_breath_box.offset_bottom = -80
	_breath_box.visible = false
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color(0.05, 0.04, 0.035, 0.82)
	bstyle.border_color = Color(0.78, 0.56, 0.24, 0.85)
	bstyle.set_border_width_all(1)
	bstyle.set_corner_radius_all(0)
	bstyle.set_content_margin_all(4)
	_breath_box.add_theme_stylebox_override("panel", bstyle)
	root_ctrl.add_child(_breath_box)

	var slide_vbox := VBoxContainer.new()
	_breath_box.add_child(slide_vbox)

	_slide_label = Label.new()
	_slide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slide_label.add_theme_font_size_override("font_size", 12)
	_slide_label.add_theme_color_override("font_color", Color("#f2d29b"))
	_slide_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_slide_label.add_theme_constant_override("outline_size", 3)
	_slide_label.text = "滑铲"
	slide_vbox.add_child(_slide_label)

	_breath_bar = ProgressBar.new()
	_breath_bar.custom_minimum_size = Vector2(0, 6)
	_breath_bar.show_percentage = false
	_breath_bar.value = 100.0
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = Color(0.92, 0.66, 0.20)
	fill_sb.set_corner_radius_all(0)
	_breath_bar.add_theme_stylebox_override("fill", fill_sb)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.14, 0.11, 0.09)
	bg_sb.set_corner_radius_all(0)
	_breath_bar.add_theme_stylebox_override("background", bg_sb)
	slide_vbox.add_child(_breath_bar)

	# 事件横幅（直角工业底条）
	_alert_panel = PanelContainer.new()
	_alert_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_panel.offset_left = -250
	_alert_panel.offset_right = 250
	_alert_panel.offset_top = 84
	_alert_panel.offset_bottom = 118
	_alert_panel.visible = false
	var astyle := StyleBoxFlat.new()
	astyle.bg_color = Color(0.05, 0.04, 0.035, 0.84)
	astyle.border_color = Color(0.75, 0.52, 0.24, 0.78)
	astyle.set_border_width_all(1)
	astyle.set_corner_radius_all(0)
	astyle.set_content_margin_all(6)
	_alert_panel.add_theme_stylebox_override("panel", astyle)
	root_ctrl.add_child(_alert_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 16)
	_banner_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_banner_label.add_theme_constant_override("outline_size", 4)
	_alert_panel.add_child(_banner_label)

	# 右下角紧凑操作提示（无霓虹发光边框）
	var tip_panel := PanelContainer.new()
	tip_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tip_panel.offset_left = -390
	tip_panel.offset_right = -16
	tip_panel.offset_top = -62
	tip_panel.offset_bottom = -14
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = Color(0.04, 0.035, 0.03, 0.68)
	tstyle.border_color = Color(0.32, 0.26, 0.20, 0.65)
	tstyle.set_border_width_all(1)
	tstyle.set_corner_radius_all(0)
	tstyle.set_content_margin_all(6)
	tip_panel.add_theme_stylebox_override("panel", tstyle)
	root_ctrl.add_child(tip_panel)

	_gadget_label = Label.new()
	_gadget_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_gadget_label.add_theme_font_size_override("font_size", 14)
	_gadget_label.add_theme_color_override("font_color", Color("#e6dccf"))
	_gadget_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_gadget_label.add_theme_constant_override("outline_size", 3)
	tip_panel.add_child(_gadget_label)


func _show_banner(msg: String, tint: Color = Color("#ffe2b8"), duration: float = 2.0) -> void:
	if _banner_label == null or _alert_panel == null:
		return
	_banner_label.text = msg
	_banner_label.add_theme_color_override("font_color", tint)
	_alert_panel.visible = true
	_banner_timer = duration


# ---------------------------------------------------------------------------
# 关卡精细构建（凹凸纹理地面 + 钢桁架顶棚 + 开阔赛道 + GLSL 熔岩深渊）
# ---------------------------------------------------------------------------
func _clear_dynamic_fx() -> void:
	_gadgets.clear()
	_airdrops.clear()
	_tracers.clear()
	_obstacles.clear()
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
	_clear_dynamic_fx()

	var half_w: float = _layout["lane_half_width"]
	var ground_mat := _mp_tex_mat(MP_TEX_FLOOR, Color(0.28, 0.25, 0.22), 0.86, 0.10, Vector3(0.28, 0.28, 0.28))
	var concrete_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.32, 0.30, 0.28), 0.72, 0.28, Vector3(0.32, 0.32, 0.32))
	var wall_mat := _mp_tex_mat(MP_TEX_BRICK, Color(0.24, 0.17, 0.14), 0.82, 0.15, Vector3(0.22, 0.22, 0.22))
	var upper_wall_mat := _mp_tex_mat(MP_TEX_WALL, Color(0.20, 0.18, 0.16), 0.78, 0.22, Vector3(0.24, 0.24, 0.24))
	var girder_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.24, 0.16, 0.12), 0.56, 0.75, Vector3(0.35, 0.35, 0.35))
	var pipe_mat := _mp_tex_mat(MP_TEX_PIPES, Color(0.26, 0.20, 0.16), 0.48, 0.72, Vector3(0.4, 0.4, 0.4))
	var roof_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.11, 0.10, 0.09), 0.68, 0.65, Vector3(0.22, 0.22, 0.22))
	var hazard_mat := _pbr_mat(Color(0.84, 0.58, 0.12), 0.55, 0.20)
	var red_strip_mat := _pbr_mat(Color(0.72, 0.18, 0.12), 0.55, 0.20)

	# 1. 官方材质混凝土地面（36~54m 镂空熔岩深渊）
	_scene["ground_ab"] = _box(self, Vector3(half_w * 2.0, 0.7, ZONE_B_END), Vector3(0.0, -0.35, ZONE_B_END * 0.5), ground_mat, "Ground_AB")
	_scene["ground_d"] = _box(self, Vector3(half_w * 2.0, 0.7, TRACK_DEPTH - ZONE_C_END), Vector3(0.0, -0.35, (ZONE_C_END + TRACK_DEPTH) * 0.5), concrete_mat, "Ground_D")

	# 地面工业标线与断崖警示带
	var level_decor: Array = []
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.02, 0.25), Vector3(0.0, 0.01, 4.5), hazard_mat))
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.03, 0.45), Vector3(0.0, 0.015, ZONE_B_END - 0.22), hazard_mat))
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.03, 0.45), Vector3(0.0, 0.015, ZONE_C_END + 0.22), hazard_mat))
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.02, 0.32), Vector3(0.0, 0.01, DOOR_Z - 0.35), red_strip_mat))
	_scene["level_decor"] = level_decor

	# 封闭重工业砖墙 + 管线 + 钢桁架龙门架 + 顶棚 + 暖白工矿灯管
	var structure_nodes: Array = []
	var tube_mat := _pbr_mat(Color(1.0, 0.92, 0.74), 0.25, 0.0, 0, 0.1, 1.0, Color(1.0, 0.88, 0.66), 1.6)
	for side in [-1.0, 1.0]:
		structure_nodes.append(_box(self, Vector3(0.65, 3.8, TRACK_DEPTH + 4.0), Vector3(side * (half_w + 0.32), 1.9, TRACK_DEPTH * 0.5), wall_mat))
		structure_nodes.append(_box(self, Vector3(0.65, 3.4, TRACK_DEPTH + 4.0), Vector3(side * (half_w + 0.32), 5.5, TRACK_DEPTH * 0.5), upper_wall_mat))
		for py in [2.6, 3.4]:
			var pipe := _cyl(self, 0.14, 0.14, TRACK_DEPTH, Vector3(side * (half_w - 0.08), py, TRACK_DEPTH * 0.5), pipe_mat, "", 12)
			pipe.rotation_degrees.x = 90.0
			structure_nodes.append(pipe)
	# 工厂顶棚（封闭室内纵深）
	structure_nodes.append(_box(self, Vector3(half_w * 2.0 + 1.4, 0.35, TRACK_DEPTH + 4.0), Vector3(0.0, 7.05, TRACK_DEPTH * 0.5), roof_mat))

	for z_step in range(4, 68, 8):
		var fz := float(z_step)
		for side in [-1.0, 1.0]:
			structure_nodes.append(_box(self, Vector3(0.55, 6.9, 0.55), Vector3(side * (half_w + 0.15), 3.45, fz), girder_mat))
		structure_nodes.append(_box(self, Vector3(half_w * 2.0 + 0.8, 0.48, 0.48), Vector3(0.0, 6.65, fz), girder_mat))
		if z_step == 12 or z_step == 28 or z_step == 44 or z_step == 60:
			structure_nodes.append(_box(self, Vector3(2.8, 0.12, 0.22), Vector3(0.0, 6.32, fz), tube_mat))
			var fl := OmniLight3D.new()
			fl.position = Vector3(0.0, 5.7, fz)
			fl.light_color = Color(1.0, 0.88, 0.70)
			fl.light_energy = 1.65
			fl.omni_range = 16.0
			fl.shadow_enabled = false
			add_child(fl)
			structure_nodes.append(fl)
	_scene["structures"] = structure_nodes

	# 2. 侧边空投点与外墙装饰（赛道中央保持完全通畅，不放置固定掩体阻挡移动障碍）
	_build_covers_and_props()

	# 3. 区域 C：GLSL 逼真熔岩深渊 + 工字钢断桥
	_build_bridges_and_lava()

	# 4. 区域 D：常开防爆门框 + 透明安全屋
	_build_door()

	# 5. 多管转轮加特林无人机（配合加特林扫射激光波演出）
	_build_drones()


func _build_covers_and_props() -> void:
	var half_w: float = _layout["lane_half_width"]

	# 空投补给靶点（分列两侧通道附近，工业黄铜标圈）
	var pad_count: int = _layout["airdrop_count"]
	var pad_mat := _pbr_mat(Color(0.88, 0.65, 0.20), 0.45, 0.35, 0, 0.1, 1.0, Color(0.85, 0.58, 0.14), 0.75, 0.88)
	var pads: Array = []
	for i in range(pad_count):
		var side := -1.0 if (i % 2) == 0 else 1.0
		var px: float = side * (half_w - 1.55)
		var pz: float = lerpf(13.0, 32.0, float(i) / float(maxi(1, pad_count - 1)))
		pads.append(_cyl(self, 0.85, 0.85, 0.03, Vector3(px, 0.02, pz), pad_mat, "", 20))
	_scene["airdrop_pads"] = pads

	# 沿两侧围墙根部点缀倒下的机械狂欢工人（不挡主赛道，保留官方 GLB 氛围）
	var dummy_packed := _mp_load_char_scene()
	if dummy_packed != null:
		var decor_nodes: Array = []
		for i in range(4):
			var side := -1.0 if (i % 2) == 0 else 1.0
			var z: float = lerpf(11.0, 33.0, float(i) / 3.0)
			var x: float = side * (half_w - 0.55)
			var body := dummy_packed.instantiate() as Node3D
			if body == null:
				push_error("[MPGM][play-dead-gatling] Failed to instantiate downed worker GLB as Node3D")
				continue
			body.scale = Vector3(0.36, 0.36, 0.36)
			body.rotation_degrees = Vector3(0.0, 90.0 if side < 0.0 else -90.0, 90.0)
			body.position = Vector3(x, 0.36, z)
			add_child(body)
			_mp_customize(body, i, [])
			decor_nodes.append(body)
		_scene["decor_workers"] = decor_nodes


func _build_bridges_and_lava() -> void:
	var half_w: float = _layout["lane_half_width"]
	var bridge_len: float = ZONE_C_END - ZONE_B_END
	var mid_z: float = (ZONE_B_END + ZONE_C_END) * 0.5

	# 1. 高细分网格 + GLSL 实时龟裂熔岩深渊（Y = -3.4m）
	_lava_mat = _create_lava_shader_mat()
	var lava_mesh := PlaneMesh.new()
	lava_mesh.size = Vector2(half_w * 2.6, bridge_len + 6.0)
	lava_mesh.subdivide_width = 36
	lava_mesh.subdivide_depth = 48
	var lava_mi := MeshInstance3D.new()
	lava_mi.name = "MoltenLavaLake"
	lava_mi.mesh = lava_mesh
	lava_mi.material_override = _lava_mat
	lava_mi.position = Vector3(0.0, -3.4, mid_z)
	add_child(lava_mi)
	_scene["lava"] = lava_mi

	# 熔岩下方暖橙泛光点光源
	var lava_lights: Array = []
	for lz in [ZONE_B_END + 4.5, mid_z, ZONE_C_END - 4.5]:
		var ol := OmniLight3D.new()
		ol.position = Vector3(0.0, -1.6, lz)
		ol.light_color = Color(1.0, 0.36, 0.08)
		ol.light_energy = 3.2
		ol.omni_range = 14.0
		ol.shadow_enabled = false
		add_child(ol)
		lava_lights.append(ol)
	_scene["lava_lights"] = lava_lights

	# 熔渣上升火星粒子
	var embers := CPUParticles3D.new()
	embers.position = Vector3(0.0, -3.0, mid_z)
	embers.amount = 55
	embers.lifetime = 2.8
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	embers.emission_box_extents = Vector3(half_w, 0.2, bridge_len * 0.48)
	embers.direction = Vector3(0.0, 1.0, 0.0)
	embers.spread = 22.0
	embers.initial_velocity_min = 1.8
	embers.initial_velocity_max = 3.8
	embers.gravity = Vector3(0.0, 0.5, 0.0)
	var em_mesh := BoxMesh.new()
	em_mesh.size = Vector3(0.11, 0.11, 0.11)
	em_mesh.material = _pbr_mat(Color(1.0, 0.6, 0.12), 0.2, 0.0, 0, 0.1, 1.0, Color(1.0, 0.45, 0.05), 3.0)
	embers.mesh = em_mesh
	add_child(embers)
	_scene["slag_embers"] = embers

	# 2. 工业工字钢截面断桥（官方铁板与重锈材质）
	var xs := _bridge_xs()
	var steel_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.30, 0.29, 0.28), 0.48, 0.78, Vector3(0.35, 0.35, 0.35))
	var edge_mat := _pbr_mat(Color(0.86, 0.58, 0.12), 0.52, 0.30)
	var rust_beam_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.42, 0.24, 0.16), 0.58, 0.72, Vector3(0.4, 0.4, 0.4))
	var bridges: Array = []

	for bx in xs["main"]:
		var bw: float = _layout["main_bridge_width"]
		bridges.append(_box(self, Vector3(bw, 0.14, bridge_len), Vector3(bx, -0.07, mid_z), steel_mat))
		bridges.append(_box(self, Vector3(0.35, 0.55, bridge_len), Vector3(bx, -0.40, mid_z), steel_mat))
		bridges.append(_box(self, Vector3(bw * 0.75, 0.14, bridge_len), Vector3(bx, -0.70, mid_z), steel_mat))
		for s in [-1.0, 1.0]:
			bridges.append(_box(self, Vector3(0.11, 0.16, bridge_len), Vector3(float(bx) + s * (bw * 0.5 - 0.055), -0.06, mid_z), edge_mat))

	for sx in xs["short"]:
		var sw: float = _layout["shortcut_width"]
		bridges.append(_box(self, Vector3(sw, 0.14, bridge_len), Vector3(sx, -0.07, mid_z), rust_beam_mat))
		bridges.append(_box(self, Vector3(0.22, 0.45, bridge_len), Vector3(sx, -0.35, mid_z), rust_beam_mat))
		var pad_mat := _pbr_mat(Color(1.0, 0.42, 0.08), 0.3, 0.4, 0, 0.1, 1.0, Color(1.0, 0.4, 0.05), 1.4)
		bridges.append(_box(self, Vector3(sw * 0.88, 0.03, 1.2), Vector3(sx, 0.015, mid_z), pad_mat))

	_scene["bridges"] = bridges


func _build_door() -> void:
	var half_w: float = _layout["lane_half_width"]
	var door_mat := _pbr_mat(Color(0.24, 0.26, 0.28), 0.42, 0.82, 777, 0.16, 3.0)
	var stripe_mat := _pbr_mat(Color(0.18, 0.92, 0.48), 0.35, 0.25, 0, 0.1, 1.0, Color(0.14, 0.88, 0.45), 1.4)

	# 终点防爆门保持抬起常开，确保 90 秒内退回起点的玩家始终可冲线通关
	var door := Node3D.new()
	door.name = "BlastDoor"
	door.position = Vector3(0.0, 0.0, DOOR_Z)
	add_child(door)

	var door_mesh := _box(door, Vector3(_layout["door_width"], 0.65, 0.75), Vector3(0.0, DOOR_OPEN_H + 0.32, 0.0), door_mat)
	var lip_mesh := _box(door, Vector3(_layout["door_width"] + 0.1, 0.18, 0.82), Vector3(0.0, DOOR_OPEN_H + 0.02, 0.0), stripe_mat)
	_scene["door"] = door
	_scene["door_mesh"] = door_mesh
	_scene["door_lip"] = lip_mesh

	var frame_mat := _pbr_mat(Color(0.16, 0.16, 0.18), 0.45, 0.85)
	var dw_half: float = float(_layout["door_width"]) * 0.5
	var decor_extra: Array = _scene.get("level_decor", []) as Array
	for s in [-1.0, 1.0]:
		decor_extra.append(_box(self, Vector3(0.65, 4.0, 1.0), Vector3(s * (dw_half + 0.32), 2.0, DOOR_Z), frame_mat))
	var top_light_mat := _pbr_mat(Color(0.20, 0.95, 0.50), 0.2, 0.1, 0, 0.1, 1.0, Color(0.18, 0.92, 0.46), 2.4)
	_scene["door_beacon"] = _box(self, Vector3(_layout["door_width"], 0.28, 0.4), Vector3(0.0, 3.85, DOOR_Z - 0.3), top_light_mat)

	# 终点安全屋（温暖翠绿灯光 + 防弹玻璃观察窗）
	var safe_floor_mat := _pbr_mat(Color(0.14, 0.58, 0.36), 0.45, 0.2, 0, 0.1, 1.0, Color(0.12, 0.68, 0.40), 0.65)
	decor_extra.append(_box(self, Vector3(half_w * 2.0, 0.05, 2.0), Vector3(0.0, 0.03, 67.0), safe_floor_mat))
	_scene["level_decor"] = decor_extra

	var glass := _pbr_mat(Color(0.55, 0.86, 0.98), 0.10, 0.05, 0, 0.1, 1.0, Color(0.2, 0.65, 0.85), 0.3, 0.26)
	_scene["safe_glass"] = _box(self, Vector3(half_w * 2.0, 3.2, 0.22), Vector3(0.0, 1.6, 67.8), glass, "SafeRoomGlass")


func _build_drones() -> void:
	var half_w: float = _layout["lane_half_width"]
	var count: int = _layout["drone_count"]
	var drones: Array = []

	var body_mat := _pbr_mat(Color(0.14, 0.15, 0.17), 0.35, 0.85)
	var gun_mat := _pbr_mat(Color(0.08, 0.09, 0.10), 0.28, 0.90)
	var eye_mat := _pbr_mat(Color(1.0, 0.15, 0.08), 0.2, 0.0, 0, 0.1, 1.0, Color(1.0, 0.15, 0.08), 3.0)

	for i in range(count):
		var root := Node3D.new()
		root.name = "Drone_%d" % i
		var x: float = 0.0 if count == 1 else lerpf(-half_w * 0.55, half_w * 0.55, float(i) / float(count - 1))
		root.position = Vector3(x, 5.4, DOOR_Z - 3.5)
		add_child(root)

		# 无人机装甲机身 + 双旋翼支架 + 红色传感器眼
		_box(root, Vector3(1.35, 0.48, 0.95), Vector3.ZERO, body_mat)
		_box(root, Vector3(2.2, 0.10, 0.22), Vector3(0.0, 0.28, 0.0), body_mat)
		_box(root, Vector3(0.32, 0.18, 0.12), Vector3(0.0, -0.05, -0.48), eye_mat)

		# 真实六管旋转加特林机炮组（面向 -Z 赛道方向）
		var barrel_cluster := Node3D.new()
		barrel_cluster.position = Vector3(0.0, -0.35, -0.25)
		barrel_cluster.rotation_degrees.x = -76.0
		root.add_child(barrel_cluster)
		for b_idx in range(6):
			var ba := float(b_idx) * TAU / 6.0
			_cyl(barrel_cluster, 0.032, 0.032, 1.35, Vector3(cos(ba) * 0.10, 0.0, sin(ba) * 0.10), gun_mat, "", 8)
		_cyl(barrel_cluster, 0.14, 0.14, 0.12, Vector3(0.0, 0.45, 0.0), body_mat, "", 12)

		var spot := SpotLight3D.new()
		spot.position = Vector3(0.0, -0.3, -0.3)
		spot.rotation_degrees.x = -58.0
		spot.light_color = Color(1.0, 0.25, 0.14)
		spot.light_energy = 5.0
		spot.spot_range = 16.0
		spot.spot_angle = 32.0
		spot.shadow_enabled = false
		root.add_child(spot)

		drones.append({
			"node": root,
			"barrel": barrel_cluster,
			"spot": spot,
			"base_x": x,
			"phase": float(i) * 2.15,
		})
	_scene["drones"] = drones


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
	_pending_slide = false
	_pending_shove = false
	_pending_gadget = false
	_prev_action_bits = 0
	_input_send_accum = 0.0
	_sync_send_accum = 0.0

	_mode = _mode_for(roster.size())
	_layout = _layout_for(_mode)
	_build_level()

	_elapsed = 0.0
	_time_left = ROUND_TIME
	_ended = false
	_active = true
	_countdown = 2.8
	_lmb_shove_queued = false
	_obs_spawn_timer = 0.8
	_obs_seq = 0
	_last_obs_type = ""
	_airdrop_timer = 6.0
	_shake_trauma = 0.0

	_fp_yaw = 0.0
	_fp_pitch = -0.05
	_fp_eye_offset = 1.52
	_fp_roll = 0.0
	_fp_last_gadget = "__init__"
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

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

		# 角色放大至 0.36（约 1.75m 身高），第一人称下周围队友极具视觉冲击力
		var built: Dictionary = _mp_build_character(i, nick, 180.0, 0.36, cust)
		var actor: Node3D = built["root"]
		actor.position = Vector3(pt["x"], 0.0, pt["z"])
		add_child(actor)

		# 本地玩家第一人称视角隐藏自身第三人称身体与头顶名字牌，避免遮挡镜头，并同步第一人称服装涂装
		if is_local_player:
			actor.add_to_group("mpm_local_player")
			actor.set_meta("mpm_local_player", true)
			(built["visual"] as Node3D).visible = false
			(built["label"] as Label3D).visible = false
			if actor.get_child_count() > 0:
				(actor.get_child(0) as Node3D).visible = false
			_apply_fp_suit_customization(i, cust)

		var warn_lbl := Label3D.new()
		warn_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		warn_lbl.no_depth_test = true
		warn_lbl.font_size = 38
		warn_lbl.pixel_size = 0.0085
		warn_lbl.outline_size = 12
		warn_lbl.outline_modulate = Color.BLACK
		warn_lbl.position = Vector3(0.0, 2.45, 0.0)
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
			"escaped": false,
			"slide_timer": 0.0,
			"slide_standup": 0.0,
			"slide_cd": 0.0,
			"slide_dir": Vector2(0.0, 1.0),
			"oil_slide": 0.0,
			"invuln": 0.0,
			"shove_cd": 0.0,
			"gadget": GADGET_KEYS[i % GADGET_KEYS.size()],
			"finish_time": 0.0,
			"respawns": 0,
			"dir": Vector2.ZERO,
			"visual": built["visual"],
			"tag": built["label"],
			"anim": built["anim"],
			"warn_lbl": warn_lbl,
			"is_local": is_local_player,
			"is_bot": _is_bot_peer(pid, is_local_player),
			"yaw": 0.0,
			"bot_target_bx": _nearest_bridge_x(float(pt["x"])),
			"bot_gadget_timer": randf_range(4.0, 11.0),
		}

	_spawn_airdrop_crates()
	_show_banner("60秒障碍冲刺！Space跳 · Shift/C滑铲 · 左键推人", Color("#f2d29b"), 3.0)


func player_disconnected(network_id: int) -> void:
	if _meta.has(network_id):
		_meta[network_id]["disconnected"] = true
	if _meta.has(network_id) and bool(_meta[network_id]["alive"]):
		_meta[network_id]["alive"] = false
		var tag := _meta[network_id]["tag"] as Label3D
		if tag != null:
			tag.visible = false
		var warn_lbl := _meta[network_id]["warn_lbl"] as Label3D
		if warn_lbl != null:
			warn_lbl.visible = false
		var actor := _actors.get(network_id) as Node3D
		if actor != null:
			actor.visible = false


# ---------------------------------------------------------------------------
# 主物理帧循环
# ---------------------------------------------------------------------------
func _read_local_input(delta: float) -> Dictionary:
	if Input.is_key_pressed(KEY_LEFT):
		_fp_yaw += delta * 2.2
	if Input.is_key_pressed(KEY_RIGHT):
		_fp_yaw -= delta * 2.2

	var fwd_in := 0.0
	var right_in := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		fwd_in += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		fwd_in -= 1.0
	if Input.is_key_pressed(KEY_D):
		right_in += 1.0
	if Input.is_key_pressed(KEY_A):
		right_in -= 1.0

	var pad := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	right_in += pad.x
	fwd_in -= pad.y

	var local_in := Vector2(right_in, fwd_in).limit_length(1.0)
	var fwd_vec := Vector2(sin(_fp_yaw), cos(_fp_yaw))
	var right_vec := Vector2(-cos(_fp_yaw), sin(_fp_yaw))
	var move_world := fwd_vec * local_in.y + right_vec * local_in.x

	var want_jump := Input.is_key_pressed(KEY_SPACE)
	var want_slide := Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C)
	var want_shove := Input.is_key_pressed(KEY_E) or _lmb_shove_queued or (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	_lmb_shove_queued = false
	var want_gadget := Input.is_key_pressed(KEY_F) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	return {
		"dir": move_world,
		"jump": want_jump,
		"slide": want_slide,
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
	if (flags & 2) != 0:
		entry["slide"] = true
	if (flags & 4) != 0:
		entry["shove"] = true
	if (flags & 8) != 0:
		entry["gadget"] = true
	_remote_inputs[sender] = entry


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_obstacle(obs_id: int, pick: String, base_speed: float, gap_x: float, gap_width: float) -> void:
	if _is_server_sim:
		return
	_create_obstacle_visual(obs_id, pick, base_speed, gap_x, gap_width)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_state(elapsed: float, time_left: float, countdown: float, players_state: Dictionary) -> void:
	if _is_server_sim:
		return
	_elapsed = elapsed
	_time_left = time_left
	_countdown = countdown
	for pid_raw in players_state.keys():
		var pid: int = int(pid_raw)
		if not _meta.has(pid):
			continue
		var st_raw = players_state[pid_raw]
		if not (st_raw is Array) or (st_raw as Array).size() < 16:
			continue
		var st: Array = st_raw as Array
		var m: Dictionary = _meta[pid]
		var prev_respawns: int = int(m.get("respawns", 0))
		var prev_escaped: bool = bool(m.get("escaped", false))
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
		m["slide_timer"] = float(st[6])
		m["invuln"] = float(st[7])
		m["shove_cd"] = float(st[8])
		m["alive"] = bool(st[9])
		m["escaped"] = bool(st[10])
		m["respawns"] = int(st[11])
		m["gadget"] = str(st[12])
		m["grounded"] = bool(st[13])
		if not bool(m.get("is_local", false)):
			m["dir"] = Vector2(float(st[14]), float(st[15]))
		else:
			if int(m["respawns"]) > prev_respawns:
				_shake_trauma = maxf(_shake_trauma, 0.48)
				_fp_yaw = 0.0
				_fp_eye_offset = 1.52
				_fp_roll = 0.0
				_show_banner("撞到障碍或掉落深渊，已退回起点！", Color("#ff6b5b"), 2.2)
			if bool(m["escaped"]) and not prev_escaped:
				_show_banner("冲线通关成功（用时 %.1fs）！可在安全屋隔窗观战！" % _elapsed, Color("#6effa8"), 3.2)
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
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _broadcast_state_snapshot() -> void:
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	var players_state: Dictionary = {}
	for pid in _meta:
		var m: Dictionary = _meta[pid]
		var d: Vector2 = m.get("dir", Vector2.ZERO)
		var yaw: float = _fp_yaw if bool(m.get("is_local", false)) else float(m.get("yaw", 0.0))
		players_state[int(pid)] = [
			float(m["x"]),
			float(m["y"]),
			float(m["z"]),
			float(m["vx"]),
			float(m["vz"]),
			yaw,
			float(m["slide_timer"]),
			float(m["invuln"]),
			float(m["shove_cd"]),
			bool(m["alive"]),
			bool(m["escaped"]),
			int(m["respawns"]),
			str(m.get("gadget", "")),
			bool(m["grounded"]),
			d.x,
			d.y,
		]
	_rpc_sync_state.rpc(_elapsed, _time_left, _countdown, players_state)


func _physics_process(delta: float) -> void:
	if _lava_mat != null:
		_lava_mat.set_shader_parameter("u_time", _elapsed)

	_update_hud(delta)
	_step_fx(delta)

	if not _active or _ended:
		return
	if _countdown > 0.0:
		_countdown -= delta
		_update_fp_camera(delta, Vector2.ZERO, false)
		return

	if not _is_server_sim:
		var loc_in: Dictionary = _read_local_input(delta)
		var action_bits: int = (
			(1 if bool(loc_in["jump"]) else 0)
			| (2 if bool(loc_in["slide"]) else 0)
			| (4 if bool(loc_in["shove"]) else 0)
			| (8 if bool(loc_in["gadget"]) else 0)
		)
		var newly_pressed: int = action_bits & ~_prev_action_bits
		_prev_action_bits = action_bits
		if (newly_pressed & 1) != 0:
			_pending_jump = true
		if (newly_pressed & 2) != 0:
			_pending_slide = true
		if (newly_pressed & 4) != 0:
			_pending_shove = true
			_fp_kick_anim = 1.0
		if (newly_pressed & 8) != 0:
			_pending_gadget = true
		var move_v: Vector2 = loc_in["dir"]
		if _meta.has(_local_pid):
			_meta[_local_pid]["dir"] = move_v
		_input_send_accum += delta
		var has_new_action: bool = _pending_jump or _pending_slide or _pending_shove or _pending_gadget
		var inp_iv: float = 0.033 if _meta.size() <= 8 else (0.045 if _meta.size() <= 12 else 0.050)
		if has_new_action or _input_send_accum >= inp_iv:
			_input_send_accum = 0.0
			var flags: int = (
				(1 if (_pending_jump or bool(loc_in["jump"])) else 0)
				| (2 if (_pending_slide or bool(loc_in["slide"])) else 0)
				| (4 if (_pending_shove or bool(loc_in["shove"])) else 0)
				| (8 if (_pending_gadget or bool(loc_in["gadget"])) else 0)
			)
			_pending_jump = false
			_pending_slide = false
			_pending_shove = false
			_pending_gadget = false
			if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_client_input.rpc_id(1, move_v.x, move_v.y, _fp_yaw, flags)
		_step_drones(delta)
		_advance_obstacles(delta)
		var lerp_t: float = clampf(delta * 18.0, 0.0, 1.0)
		for pid in _meta:
			var pm: Dictionary = _meta[pid]
			var nx: float = float(pm.get("net_x", pm["x"])) + float(pm.get("vx", 0.0)) * delta * 0.35
			var ny: float = float(pm.get("net_y", pm["y"]))
			var nz: float = float(pm.get("net_z", pm["z"])) + float(pm.get("vz", 0.0)) * delta * 0.35
			pm["x"] = lerpf(float(pm["x"]), nx, lerp_t)
			pm["y"] = lerpf(float(pm["y"]), ny, lerp_t)
			pm["z"] = lerpf(float(pm["z"]), nz, lerp_t)
		var local_sliding: bool = _meta.has(_local_pid) and float(_meta[_local_pid].get("slide_timer", 0.0)) > 0.0
		_update_fp_camera(delta, move_v, local_sliding)
		for pid in _meta:
			if not bool(_meta[pid].get("is_local", false)):
				_update_visual(pid, delta)
		return

	_elapsed += delta
	_time_left = maxf(0.0, ROUND_TIME - _elapsed)

	_airdrop_timer -= delta
	if _airdrop_timer <= 0.0:
		_airdrop_timer = 14.0
		_spawn_airdrop_crates()

	_step_drones(delta)
	_step_obstacles(delta)
	_step_players(delta)
	_step_gadgets(delta)
	_check_obstacle_hits()
	_check_end()

	if not _ended and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_sync_send_accum += delta
		if _sync_send_accum >= 0.05:
			_sync_send_accum = 0.0
			_broadcast_state_snapshot()


func _update_hud(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _alert_panel != null:
			_alert_panel.visible = false

	var rem_secs := maxi(0, int(ceil(_time_left)))
	var mins := rem_secs / 60
	var secs := rem_secs % 60
	if _timer_label != null:
		_timer_label.text = "%02d:%02d" % [mins, secs]
		_timer_label.add_theme_color_override("font_color", Color("#ff5544") if _time_left <= 10.0 else Color.WHITE)

	var local_m: Dictionary = {}
	for pid in _meta:
		if bool(_meta[pid]["is_local"]):
			local_m = _meta[pid]
			break

	var dist_door := maxf(0.0, DOOR_Z - float(local_m.get("z", 0.0)))
	var escaped_n := _escaped_count()
	var total_n := _meta.size()

	if _hud_label != null:
		_hud_label.text = "距终点 %.0fm  |  通关 %d/%d" % [dist_door, escaped_n, total_n]

	# 受击红闪 / 无敌微光全屏晕影
	if _danger_vignette != null:
		var target_col := Color(1.0, 0.10, 0.06, 0.0)
		if _shake_trauma > 0.12:
			target_col = Color(1.0, 0.12, 0.06, minf(0.32, _shake_trauma * 0.55))
		elif float(local_m.get("invuln", 0.0)) > 0.0:
			target_col = Color(0.95, 0.72, 0.25, 0.08)
		_danger_vignette.color = _danger_vignette.color.lerp(target_col, clampf(delta * 10.0, 0.0, 1.0))

	# 滑铲进度条与右下角简洁按键提示
	if not local_m.is_empty():
		var s_timer: float = float(local_m.get("slide_timer", 0.0))
		var can_show_slide := bool(local_m.get("alive", false)) and not bool(local_m.get("escaped", false))
		if _breath_box != null and _breath_bar != null:
			_breath_box.visible = can_show_slide and s_timer > 0.0
			if _breath_box.visible:
				_breath_bar.value = clampf((s_timer / SLIDE_DURATION) * 100.0, 0.0, 100.0)
				if _slide_label != null:
					_slide_label.text = "滑铲"

		var g: String = str(local_m.get("gadget", ""))
		_refresh_fp_held_item(g)
		if _gadget_label != null:
			var g_txt: String = str(GADGET_NAMES.get(g, "空"))
			var cd: float = float(local_m.get("shove_cd", 0.0))
			var kick_txt := "推人" if cd <= 0.0 else "推人 %.1fs" % cd
			_gadget_label.text = "[WASD] 移动  [SPACE] 跳  [SHIFT/C] 滑铲\n[左键/E] %s  [F/右键] 道具：%s" % [kick_txt, g_txt]


func _escaped_count() -> int:
	var c := 0
	for pid in _meta:
		if bool(_meta[pid]["escaped"]):
			c += 1
	return c


func _spawn_airdrop_crates() -> void:
	var pads: Array = _scene.get("airdrop_pads", [])
	if pads.is_empty() or _fx_root == null:
		return
	var crate_mat := _pbr_mat(Color(0.18, 0.85, 1.0), 0.3, 0.4, 0, 0.1, 1.0, Color(0.15, 0.80, 1.0), 1.4)
	for pad in pads:
		if not is_instance_valid(pad):
			continue
		var ppos: Vector3 = (pad as Node3D).position
		var exists := false
		for ad in _airdrops:
			if is_instance_valid(ad["node"]) and (ad["node"] as Node3D).position.distance_to(ppos) < 1.2:
				exists = true
				break
		if exists:
			continue
		var box := _box(_fx_root, Vector3(0.68, 0.68, 0.68), Vector3(ppos.x, 0.45, ppos.z), crate_mat)
		_airdrops.append({"node": box, "x": ppos.x, "z": ppos.z})


# ---------------------------------------------------------------------------
# 迎面移动障碍系统（从终点向起点推进，随时间加速）
# ---------------------------------------------------------------------------
func _step_drones(delta: float) -> void:
	var half_w: float = _layout["lane_half_width"]
	var drones: Array = _scene.get("drones", [])
	for d in drones:
		var dnode: Node3D = d["node"]
		if not is_instance_valid(dnode):
			continue
		var phase: float = float(d["phase"]) + _elapsed * 1.15
		var target_x: float = float(d["base_x"]) + sin(phase) * half_w * 0.48
		var target_z: float = DOOR_Z - 3.5 + cos(phase * 0.7) * 2.2
		dnode.position.x = lerpf(dnode.position.x, target_x, delta * 3.0)
		dnode.position.z = lerpf(dnode.position.z, target_z, delta * 3.0)
		var barrel := d["barrel"] as Node3D
		if barrel != null:
			barrel.rotation.y += delta * 26.0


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
	var types: Array[String] = ["low_bar", "high_beam", "gap_wall"]
	var pick: String = types[randi() % types.size()]
	if pick == _last_obs_type:
		pick = types[(types.find(pick) + 1 + (randi() % 2)) % types.size()]
	_last_obs_type = pick
	_obs_seq += 1

	var half_w: float = _layout["lane_half_width"]
	var gap_x := 0.0
	if pick == "gap_wall":
		var xs := _bridge_xs()
		var main_xs: Array = xs["main"]
		if randf() < 0.45 and not main_xs.is_empty():
			gap_x = clampf(float(main_xs[randi() % main_xs.size()]), -half_w + 1.5, half_w - 1.5)
		else:
			gap_x = randf_range(-half_w + 1.5, half_w - 1.5)

	_create_obstacle_visual(_obs_seq, pick, base_speed, gap_x, OBS_GAP_WIDTH)
	if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_obstacle.rpc(_obs_seq, pick, base_speed, gap_x, OBS_GAP_WIDTH)


func _create_obstacle_visual(obs_id: int, pick: String, base_speed: float, gap_x: float, gap_width: float) -> void:
	if _fx_root == null:
		return
	var half_w: float = _layout["lane_half_width"]
	var root := Node3D.new()
	root.position = Vector3(0.0, 0.0, OBS_SPAWN_Z)
	_fx_root.add_child(root)

	var min_y := 0.0
	var max_y := 1.0
	var half_z := 0.32
	var speed := base_speed
	var has_gap := false

	if pick == "low_bar":
		min_y = 0.0
		max_y = 0.90
		half_z = 0.30
		if not _mat_cache.has("obs_bar"):
			_mat_cache["obs_bar"] = _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.55, 0.24, 0.14), 0.48, 0.72, Vector3(0.5, 0.5, 0.5))
		if not _mat_cache.has("obs_warn"):
			_mat_cache["obs_warn"] = _pbr_mat(Color(0.95, 0.62, 0.12), 0.32, 0.20, 0, 0.1, 1.0, Color(0.95, 0.50, 0.08), 1.4)
		if not _mat_cache.has("obs_post"):
			_mat_cache["obs_post"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.20, 0.18, 0.17), 0.50, 0.80, Vector3(0.4, 0.4, 0.4))
		var bar_mat: Material = _mat_cache["obs_bar"]
		var warn_tube: Material = _mat_cache["obs_warn"]
		var post_mat: Material = _mat_cache["obs_post"]
		_box(root, Vector3(half_w * 2.0, 0.18, 0.26), Vector3(0.0, 0.30, 0.0), bar_mat)
		_box(root, Vector3(half_w * 2.0, 0.14, 0.22), Vector3(0.0, 0.76, 0.0), warn_tube)
		for sx in [-half_w + 0.15, half_w - 0.15]:
			_box(root, Vector3(0.32, 1.05, 0.42), Vector3(sx, 0.52, 0.0), post_mat)

	elif pick == "high_beam":
		min_y = 0.95
		max_y = 2.60
		half_z = 0.35
		if not _mat_cache.has("obs_beam"):
			_mat_cache["obs_beam"] = _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.30, 0.20, 0.15), 0.55, 0.75, Vector3(0.35, 0.35, 0.35))
		if not _mat_cache.has("obs_strip"):
			_mat_cache["obs_strip"] = _pbr_mat(Color(0.90, 0.58, 0.12), 0.42, 0.25, 0, 0.1, 1.0, Color(0.85, 0.46, 0.08), 0.85)
		var beam_mat: Material = _mat_cache["obs_beam"]
		var strip_mat: Material = _mat_cache["obs_strip"]
		_box(root, Vector3(half_w * 2.0, 1.45, 0.56), Vector3(0.0, 1.85, 0.0), beam_mat)
		_box(root, Vector3(half_w * 2.0, 0.14, 0.60), Vector3(0.0, 1.04, 0.0), strip_mat)

	else: # gap_wall
		min_y = 0.0
		max_y = 2.80
		half_z = 0.42
		has_gap = true
		if not _mat_cache.has("obs_wall"):
			_mat_cache["obs_wall"] = _mp_tex_mat(MP_TEX_METAL_PLATE, Color(0.26, 0.23, 0.21), 0.56, 0.72, Vector3(0.32, 0.32, 0.32))
		if not _mat_cache.has("obs_edge"):
			_mat_cache["obs_edge"] = _pbr_mat(Color(0.22, 0.78, 0.42), 0.35, 0.2, 0, 0.1, 1.0, Color(0.18, 0.72, 0.36), 1.3)
		var wall_mat: Material = _mat_cache["obs_wall"]
		var edge_mat: Material = _mat_cache["obs_edge"]
		var gap_l := gap_x - gap_width * 0.5
		var gap_r := gap_x + gap_width * 0.5
		var left_w := gap_l - (-half_w)
		if left_w > 0.12:
			_box(root, Vector3(left_w, 2.8, 0.72), Vector3((-half_w + gap_l) * 0.5, 1.4, 0.0), wall_mat)
		var right_w := half_w - gap_r
		if right_w > 0.12:
			_box(root, Vector3(right_w, 2.8, 0.72), Vector3((gap_r + half_w) * 0.5, 1.4, 0.0), wall_mat)
		_box(root, Vector3(0.14, 2.8, 0.80), Vector3(gap_l, 1.4, 0.0), edge_mat)
		_box(root, Vector3(0.14, 2.8, 0.80), Vector3(gap_r, 1.4, 0.0), edge_mat)

	_obstacles.append({
		"id": obs_id,
		"node": root,
		"type": pick,
		"z": OBS_SPAWN_Z,
		"speed": speed,
		"min_y": min_y,
		"max_y": max_y,
		"half_z": half_z,
		"has_gap": has_gap,
		"gap_x": gap_x,
		"gap_width": gap_width,
	})


func _check_obstacle_hits() -> void:
	var half_w: float = _layout["lane_half_width"]
	var player_r := 0.28
	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]) or bool(m["escaped"]) or float(m["invuln"]) > 0.0:
			continue
		var px: float = float(m["x"])
		var pz: float = float(m["z"])
		var p_min_y: float = float(m["y"])
		var p_h: float = PLAYER_SLIDE_HEIGHT if float(m["slide_timer"]) > 0.0 else PLAYER_STAND_HEIGHT
		var p_max_y: float = p_min_y + p_h

		for obs in _obstacles:
			var oz: float = float(obs["z"])
			if absf(pz - oz) > float(obs["half_z"]) + player_r:
				continue
			if p_max_y <= float(obs["min_y"]) or p_min_y >= float(obs["max_y"]):
				continue
			var hit := false
			if bool(obs["has_gap"]):
				var gx: float = float(obs["gap_x"])
				var gw_half: float = float(obs["gap_width"]) * 0.5
				if absf(px - gx) > gw_half - player_r * 0.85:
					hit = true
			else:
				if px + player_r > -half_w and px - player_r < half_w:
					hit = true
			if hit:
				_respawn_at_start(pid, "撞到障碍，已退回起点！")
				break


# ---------------------------------------------------------------------------
# 玩家移动（第一人称视线相对 WASD）、跳跃、滑铲、飞踹与道具
# ---------------------------------------------------------------------------
func _step_players(delta: float) -> void:
	var half_w: float = _layout["lane_half_width"]

	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]):
			continue

		m["shove_cd"] = maxf(0.0, float(m["shove_cd"]) - delta)
		m["invuln"] = maxf(0.0, float(m["invuln"]) - delta)

		if float(m["slide_timer"]) > 0.0:
			var next_st: float = float(m["slide_timer"]) - delta
			if next_st <= 0.0:
				m["slide_timer"] = 0.0
				m["slide_standup"] = SLIDE_STANDUP_TIME
			else:
				m["slide_timer"] = next_st
		else:
			if float(m.get("slide_standup", 0.0)) > 0.0:
				m["slide_standup"] = maxf(0.0, float(m["slide_standup"]) - delta)
			if float(m["slide_cd"]) > 0.0:
				m["slide_cd"] = maxf(0.0, float(m["slide_cd"]) - delta)

		var move_world := Vector2.ZERO
		var want_jump := false
		var want_slide := false
		var want_shove := false
		var want_gadget := false

		if bool(m["is_local"]):
			var loc := _read_local_input(delta)
			move_world = loc["dir"]
			want_jump = bool(loc["jump"])
			want_slide = bool(loc["slide"])
			want_shove = bool(loc["shove"])
			want_gadget = bool(loc["gadget"])
		elif bool(m.get("is_bot", false)):
			var bot := _bot_think(pid, m, delta)
			move_world = bot["dir"]
			want_jump = bot["jump"]
			want_slide = bot["slide"]
			want_shove = bot["shove"]
			want_gadget = bot["gadget"]
		else:
			var r_in: Dictionary = _remote_inputs.get(pid, {})
			move_world = r_in.get("dir", Vector2.ZERO)
			m["yaw"] = float(r_in.get("yaw", float(m.get("yaw", 0.0))))
			want_jump = bool(r_in.get("jump", false))
			want_slide = bool(r_in.get("slide", false))
			want_shove = bool(r_in.get("shove", false))
			want_gadget = bool(r_in.get("gadget", false))
			if not r_in.is_empty():
				r_in["jump"] = false
				r_in["slide"] = false
				r_in["shove"] = false
				r_in["gadget"] = false
				_remote_inputs[pid] = r_in

		# 已通关进入安全屋后可自由散步隔窗观战
		if bool(m["escaped"]):
			m["z"] = clampf(float(m["z"]) + move_world.y * 3.2 * delta, DOOR_Z + 0.5, TRACK_DEPTH - 0.5)
			m["x"] = clampf(float(m["x"]) + move_world.x * 3.2 * delta, -half_w + 0.7, half_w - 0.7)
			m["dir"] = move_world
			if bool(m["is_local"]):
				_update_fp_camera(delta, move_world, false)
			else:
				_update_visual(pid, delta)
			continue

		if want_shove and float(m["shove_cd"]) <= 0.0 and float(m["slide_timer"]) <= 0.0:
			_do_shove(pid, m)
			if bool(m["is_local"]):
				_fp_kick_anim = 1.0
		if want_gadget and not str(m.get("gadget", "")).is_empty():
			_use_gadget(pid, m)

		# 触发滑铲：必须处于地面且已经完全起身（slide_standup == 0 且本地镜头高度恢复）
		var can_slide_pose := bool(m["grounded"]) and float(m["slide_timer"]) <= 0.0 and float(m.get("slide_standup", 0.0)) <= 0.0 and float(m["slide_cd"]) <= 0.0
		if bool(m["is_local"]) and _fp_eye_offset < 1.40:
			can_slide_pose = false
		if want_slide and can_slide_pose:
			m["slide_timer"] = SLIDE_DURATION
			var sdir := move_world
			if sdir.length_squared() < 0.05:
				var is_human: bool = bool(m["is_local"]) or not bool(m.get("is_bot", false))
				var yaw: float = _fp_yaw if bool(m["is_local"]) else float(m.get("yaw", 0.0))
				sdir = Vector2(sin(yaw), cos(yaw)) if is_human else Vector2(0.0, 1.0)
			m["slide_dir"] = sdir.normalized()

		# 触发跳跃（地面即可起跳，跳跃会取消当前滑铲）
		if want_jump and bool(m["grounded"]):
			m["vy"] = JUMP_VELOCITY
			m["grounded"] = false
			if float(m["slide_timer"]) > 0.0:
				m["slide_timer"] = 0.0
				m["slide_standup"] = 0.0
				m["slide_cd"] = SLIDE_COOLDOWN

		m["dir"] = move_world
		var is_sliding := float(m["slide_timer"]) > 0.0

		var dx: float = 0.0
		var dz: float = 0.0
		if is_sliding:
			var sdir_v: Vector2 = m.get("slide_dir", Vector2(0.0, 1.0))
			dx = (sdir_v.x * SLIDE_SPEED + move_world.x * 1.4) * delta
			dz = (sdir_v.y * SLIDE_SPEED + move_world.y * 1.4) * delta
		else:
			dx = move_world.x * BASE_RUN_SPEED * delta
			dz = move_world.y * BASE_RUN_SPEED * delta

		if float(m["oil_slide"]) > 0.0:
			var odir: Vector2 = m.get("slide_dir", Vector2(0.0, 1.0))
			dx += odir.x * float(m["oil_slide"]) * delta
			dz += odir.y * float(m["oil_slide"]) * delta
			m["oil_slide"] = maxf(0.0, float(m["oil_slide"]) - delta * 3.5)

		dx += float(m["vx"]) * delta
		dz += float(m["vz"]) * delta
		m["vx"] = lerpf(float(m["vx"]), 0.0, delta * 6.5)
		m["vz"] = lerpf(float(m["vz"]), 0.0, delta * 6.5)

		m["x"] = clampf(float(m["x"]) + dx, -half_w + 0.55, half_w - 0.55)
		m["z"] = clampf(float(m["z"]) + dz, 0.0, TRACK_DEPTH)

		# 垂直重力与地面/断桥支撑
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
			if float(m["y"]) <= -1.8:
				_respawn_at_start(pid, "掉落深渊，已退回起点！")
				continue

		_check_airdrop_pickup(m)

		if float(m["z"]) >= DOOR_Z - 0.35:
			var dw_half: float = float(_layout["door_width"]) * 0.5
			if absf(float(m["x"])) <= dw_half:
				_escape(pid)
			else:
				m["z"] = DOOR_Z - 0.40
				m["vz"] = -2.0

		if bool(m["is_local"]):
			_update_fp_camera(delta, move_world, is_sliding)
		else:
			_update_visual(pid, delta)


func _bot_think(pid: int, m: Dictionary, delta: float) -> Dictionary:
	var x: float = float(m["x"])
	var z: float = float(m["z"])
	var dir := Vector2(0.0, 1.0)
	var want_jump := false
	var want_slide := false

	# 断桥区域对准最近的主桥；临近终点对准大门中心
	if z >= 31.0 and z <= ZONE_C_END:
		var bx: float = float(m.get("bot_target_bx", 0.0))
		if absf(x - bx) > 0.35:
			dir.x = clampf((bx - x) * 1.8, -1.0, 1.0)
	elif z >= DOOR_Z - 6.0:
		var dw_half: float = float(_layout["door_width"]) * 0.42
		if absf(x) > dw_half:
			dir.x = clampf(-x * 1.6, -1.0, 1.0)

	# 扫描前方 6.0m 内最近的迎面障碍物
	var nearest_obs: Dictionary = {}
	var nearest_dz: float = 999.0
	for obs in _obstacles:
		var dz: float = float(obs["z"]) - z
		if dz >= -0.35 and dz <= 6.0 and dz < nearest_dz:
			nearest_dz = dz
			nearest_obs = obs

	if not nearest_obs.is_empty():
		if bool(nearest_obs["has_gap"]):
			var gx: float = float(nearest_obs["gap_x"])
			if absf(gx - x) > 0.30:
				dir.x = clampf((gx - x) * 2.4, -1.0, 1.0)
		elif float(nearest_obs["max_y"]) <= 0.95:
			if nearest_dz <= 4.0 and bool(m["grounded"]):
				want_jump = true
		elif float(nearest_obs["min_y"]) >= 0.90:
			if nearest_dz <= 4.6 and bool(m["grounded"]) and float(m["slide_timer"]) <= 0.0 and float(m.get("slide_standup", 0.0)) <= 0.0 and float(m["slide_cd"]) <= 0.0:
				want_slide = true

	m["bot_gadget_timer"] = float(m["bot_gadget_timer"]) - delta
	var want_gadget := false
	if float(m["bot_gadget_timer"]) <= 0.0 and z > 12.0 and not str(m.get("gadget", "")).is_empty():
		want_gadget = true

	var want_shove := false
	if float(m["shove_cd"]) <= 0.0 and not want_slide and randf() < 0.022:
		for opid in _meta:
			if opid == pid:
				continue
			var om: Dictionary = _meta[opid]
			if bool(om["alive"]) and not bool(om["escaped"]):
				if Vector2(x - float(om["x"]), z - float(om["z"])).length() < 1.55:
					want_shove = true
					break

	return {"dir": dir.limit_length(1.0), "jump": want_jump, "slide": want_slide, "shove": want_shove, "gadget": want_gadget}


func _respawn_at_start(pid: int, reason_msg: String = "撞到障碍，已退回起点！") -> void:
	if not _meta.has(pid):
		return
	var m: Dictionary = _meta[pid]
	if not bool(m["alive"]) or bool(m["escaped"]):
		return

	_spawn_burst(Vector3(float(m["x"]), maxf(0.4, float(m["y"]) + 0.8), float(m["z"])), Color(1.0, 0.35, 0.12), 20)
	m["x"] = float(m["spawn_x"])
	m["z"] = float(m["spawn_z"])
	m["y"] = 0.0
	m["vx"] = 0.0
	m["vz"] = 0.0
	m["vy"] = 0.0
	m["grounded"] = true
	m["slide_timer"] = 0.0
	m["slide_standup"] = 0.0
	m["slide_cd"] = 0.0
	m["oil_slide"] = 0.0
	m["invuln"] = INVULN_DURATION
	m["respawns"] = int(m["respawns"]) + 1
	_spawn_burst(Vector3(float(m["x"]), 0.9, float(m["z"])), Color(0.25, 0.85, 1.0), 12)

	if bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.48)
		_fp_yaw = 0.0
		_fp_eye_offset = 1.52
		_fp_roll = 0.0
		_show_banner(reason_msg, Color("#ff6b5b"), 2.2)
		_update_fp_camera(0.016, Vector2.ZERO, false)
	else:
		_update_visual(pid, 0.016)


func _do_shove(pid: int, m: Dictionary) -> void:
	m["shove_cd"] = SHOVE_COOLDOWN
	var sx: float = float(m["x"])
	var sz: float = float(m["z"])
	var is_human: bool = bool(m["is_local"]) or not bool(m.get("is_bot", false))
	var yaw: float = _fp_yaw if bool(m["is_local"]) else float(m.get("yaw", 0.0))
	var aim_dir: Vector2 = Vector2(sin(yaw), cos(yaw)) if is_human else m.get("dir", Vector2(0.0, 1.0))
	if aim_dir.length_squared() < 0.05:
		aim_dir = Vector2(0.0, 1.0)
	aim_dir = aim_dir.normalized()

	var hit_any := false
	for opid in _meta:
		if opid == pid:
			continue
		var om: Dictionary = _meta[opid]
		if not bool(om["alive"]) or bool(om["escaped"]):
			continue
		var delta_p := Vector2(float(om["x"]) - sx, float(om["z"]) - sz)
		if delta_p.length() <= 1.95:
			var push := delta_p.normalized() if delta_p.length() > 0.1 else aim_dir
			om["vx"] = float(om["vx"]) + push.x * 9.0
			om["vz"] = float(om["vz"]) + push.y * 9.0
			om["slide_timer"] = 0.0
			hit_any = true
			_spawn_burst(Vector3(float(om["x"]), float(om["y"]) + 1.0, float(om["z"])), Color(1.0, 0.85, 0.3), 12)

	if hit_any and bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.22)


func _use_gadget(pid: int, m: Dictionary) -> void:
	var gtype: String = str(m.get("gadget", ""))
	m["gadget"] = ""
	if _fx_root == null:
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	var is_human: bool = bool(m["is_local"]) or not bool(m.get("is_bot", false))
	var yaw: float = _fp_yaw if bool(m["is_local"]) else float(m.get("yaw", 0.0))
	var aim_dir: Vector2 = Vector2(sin(yaw), cos(yaw)) if is_human else Vector2(0.0, 1.0)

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
		var best_score: float = 11.0
		for opid in _meta:
			if opid == pid:
				continue
			var om: Dictionary = _meta[opid]
			if not bool(om["alive"]) or bool(om["escaped"]):
				continue
			var to_target := Vector2(float(om["x"]) - px, float(om["z"]) - pz)
			var dist := to_target.length()
			if dist > 0.5 and dist < best_score and to_target.normalized().dot(aim_dir) > 0.72:
				best_score = dist
				best_pid = opid
		if best_pid != -1:
			var target_m: Dictionary = _meta[best_pid]
			target_m["vx"] = -aim_dir.x * 11.5
			target_m["vz"] = -aim_dir.y * 11.5
			target_m["slide_timer"] = 0.0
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
				_spawn_burst(Vector3(gx, 0.8, gz), Color(1.0, 0.9, 0.1), 12)
			if bool(g["shrieking"]) and is_instance_valid(node):
				node.scale = Vector3.ONE * (1.0 + sin(_elapsed * 34.0) * 0.28)
			if float(g["timer"]) >= 4.8:
				if is_instance_valid(node):
					node.queue_free()
				_gadgets.remove_at(i)

		elif gtype == "oil":
			for pid in _meta:
				var m: Dictionary = _meta[pid]
				if bool(m["alive"]) and not bool(m["escaped"]) and bool(m["grounded"]):
					if Vector2(float(m["x"]) - gx, float(m["z"]) - gz).length() <= 1.85:
						m["oil_slide"] = maxf(float(m["oil_slide"]), SLIDE_OIL)
						var d: Vector2 = m.get("dir", Vector2(0.0, 1.0))
						if d.length_squared() > 0.05:
							m["slide_dir"] = d.normalized()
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
				if bool(m["alive"]) and not bool(m["escaped"]):
					if absf(float(m["x"]) - gx) < 0.85 and absf(float(m["z"]) - gz) < 0.85 and float(m["y"]) <= 0.6:
						m["slide_timer"] = 0.0
						m["vy"] = 10.5
						m["grounded"] = false
						m["vz"] = 7.5
						m["vx"] = randf_range(-4.0, 4.0)
						_spawn_burst(Vector3(gx, 0.4, gz), Color(1.0, 0.6, 0.15), 14)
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
			_spawn_burst(Vector3(px, 0.9, pz), Color(0.2, 0.9, 1.0), 10)
			break


func _on_bridge_or_ground(m: Dictionary) -> bool:
	var z: float = float(m["z"])
	if z < ZONE_B_END or z > ZONE_C_END:
		return true
	var x: float = float(m["x"])
	var xs := _bridge_xs()
	for bx in xs["main"]:
		if absf(x - float(bx)) <= float(_layout["main_bridge_width"]) * 0.5:
			return true
	for sx in xs["short"]:
		if absf(x - float(sx)) <= float(_layout["shortcut_width"]) * 0.5:
			return true
	return false


# ---------------------------------------------------------------------------
# 第一人称相机更新 & 其余玩家第三人称姿态更新
# ---------------------------------------------------------------------------
func _update_fp_camera(delta: float, move_world: Vector2, is_sliding: bool) -> void:
	if _cam == null:
		return
	var local_m: Dictionary = {}
	for pid in _meta:
		if bool(_meta[pid]["is_local"]):
			local_m = _meta[pid]
			break
	if local_m.is_empty():
		return

	var px := float(local_m["x"])
	var py := float(local_m.get("y", 0.0))
	var pz := float(local_m["z"])
	var alive := bool(local_m["alive"])
	var grounded := bool(local_m.get("grounded", true))

	var target_eye_offset := 3.6 if not alive else (0.62 if is_sliding else 1.52)
	_fp_eye_offset = lerpf(_fp_eye_offset, target_eye_offset, clampf(delta * 16.0, 0.0, 1.0))

	var speed_ratio := move_world.length()
	if alive and grounded and not is_sliding and speed_ratio > 0.1:
		_fp_bob += delta * 12.5
	var bob_y := sin(_fp_bob) * 0.045 * speed_ratio if (alive and grounded and not is_sliding) else 0.0

	_shake_trauma = maxf(0.0, _shake_trauma - delta * 1.45)
	var shake := Vector3.ZERO
	if _shake_trauma > 0.0:
		var mag := _shake_trauma * _shake_trauma * 0.42
		shake = Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)

	_cam.position = Vector3(px, py + _fp_eye_offset + bob_y, pz) + shake
	var target_roll := deg_to_rad(-8.0) if (alive and is_sliding) else 0.0
	_fp_roll = lerpf(_fp_roll, target_roll, clampf(delta * 12.0, 0.0, 1.0))
	_cam.rotation = Vector3(_fp_pitch, PI + _fp_yaw, _fp_roll)

	var target_fov := 83.0 if is_sliding else (78.0 if (not grounded or speed_ratio > 0.2) else 73.0)
	_cam.fov = lerpf(_cam.fov, target_fov, clampf(delta * 9.0, 0.0, 1.0))

	if _fp_hands != null:
		_fp_hands.visible = alive
		_fp_kick_anim = maxf(0.0, _fp_kick_anim - delta * 4.5)
		var hand_y := -0.22 + (sin(_fp_bob) * 0.015 * speed_ratio if grounded else -0.03) - (0.06 if is_sliding else 0.0)
		var hand_z := -0.36 - _fp_kick_anim * 0.22
		_fp_hands.position = Vector3(0.0, hand_y, hand_z)


func _update_visual(pid: int, delta: float) -> void:
	if not (_actors.get(pid) is Node3D):
		return
	var m: Dictionary = _meta[pid]
	var actor := _actors[pid] as Node3D
	actor.position = Vector3(float(m["x"]), float(m["y"]), float(m["z"]))

	var is_sliding := float(m["slide_timer"]) > 0.0
	var is_invuln := float(m["invuln"]) > 0.0
	var visual := m["visual"] as Node3D
	if visual != null:
		if not bool(m["is_local"]):
			visual.visible = (int(floor(_elapsed * 16.0)) % 2) == 0 if is_invuln else true

		var target_pitch: float = deg_to_rad(72.0) if is_sliding else 0.0
		var target_y: float = 0.32 if is_sliding else 0.0
		visual.rotation.x = lerp_angle(visual.rotation.x, target_pitch, clampf(delta * 14.0, 0.0, 1.0))
		visual.position.y = lerpf(visual.position.y, target_y, clampf(delta * 14.0, 0.0, 1.0))
		visual.position.x = 0.0

		var dir: Vector2 = m.get("dir", Vector2.ZERO)
		if dir.length_squared() > 0.01:
			var yaw := atan2(dir.x, dir.y)
			visual.rotation.y = lerp_angle(visual.rotation.y, yaw, clampf(delta * 12.0, 0.0, 1.0))

		var ap = m.get("anim", null)
		if ap is AnimationPlayer and is_instance_valid(ap):
			var player_ap := ap as AnimationPlayer
			var want_run := (dir.length_squared() > 0.02 and bool(m["grounded"]) and not is_sliding)
			var target_anim := &"mp_mod/run" if (want_run and player_ap.has_animation(&"mp_mod/run")) else &"mp_mod/idle"
			if player_ap.has_animation(target_anim) and player_ap.current_animation != target_anim:
				player_ap.play(target_anim)

	var tag := m["tag"] as Label3D
	if tag != null:
		tag.position.y = 1.20 if is_sliding else 2.15

	var warn_lbl := m["warn_lbl"] as Label3D
	if warn_lbl != null:
		if is_invuln:
			warn_lbl.visible = true
			warn_lbl.text = "无敌保护"
			warn_lbl.modulate = Color(0.35, 0.90, 1.0)
		else:
			warn_lbl.visible = false


func _escape(pid: int) -> void:
	if not _meta.has(pid) or bool(_meta[pid]["escaped"]):
		return
	_meta[pid]["escaped"] = true
	_meta[pid]["finish_time"] = _elapsed
	_meta[pid]["z"] = DOOR_Z + 1.0
	_meta[pid]["y"] = 0.0
	_meta[pid]["vy"] = 0.0
	_meta[pid]["grounded"] = true
	_meta[pid]["slide_timer"] = 0.0
	_spawn_burst(Vector3(float(_meta[pid]["x"]), 1.2, DOOR_Z + 1.0), Color(0.25, 1.0, 0.55), 18)
	if bool(_meta[pid]["is_local"]):
		_show_banner("冲线通关成功（用时 %.1fs）！可在安全屋隔窗观战！" % _elapsed, Color("#6effa8"), 3.2)


# ---------------------------------------------------------------------------
# 特效系统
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


func _spawn_burst(pos: Vector3, col: Color, count: int) -> void:
	if _fx_root == null:
		return
	var p := CPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = count
	p.lifetime = 0.48
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 85.0
	p.initial_velocity_min = 3.5
	p.initial_velocity_max = 8.5
	p.gravity = Vector3(0.0, -14.0, 0.0)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.14, 0.14)
	bm.material = _pbr_mat(col, 0.3, 0.2, 0, 0.1, 1.0, col, 2.2)
	p.mesh = bm
	_fx_root.add_child(p)
	p.emitting = true
	_tracers.append({"node": p, "life": 0.65})


func _step_fx(delta: float) -> void:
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
# 结算（结束时恢复鼠标光标）
# ---------------------------------------------------------------------------
func _check_end() -> void:
	if _time_left <= 0.0:
		_finish_round()
		return
	var all_done := true
	for pid in _meta:
		if bool(_meta[pid]["alive"]) and not bool(_meta[pid]["escaped"]):
			all_done = false
			break
	if all_done and not _meta.is_empty():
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
		var ae: bool = bool(ma["escaped"])
		var be: bool = bool(mb["escaped"])
		if ae != be:
			return ae
		if ae and be:
			return float(ma["finish_time"]) < float(mb["finish_time"])
		if bool(ma["alive"]) != bool(mb["alive"]):
			return bool(ma["alive"])
		return float(ma["z"]) > float(mb["z"])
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
				bool(ma["escaped"]) == bool(mb["escaped"])
				and bool(ma["alive"]) == bool(mb["alive"])
				and (
					(bool(ma["escaped"]) and absf(float(ma["finish_time"]) - float(mb["finish_time"])) < 0.05)
					or (not bool(ma["escaped"]) and absf(float(ma["z"]) - float(mb["z"])) < 0.05)
				)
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
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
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