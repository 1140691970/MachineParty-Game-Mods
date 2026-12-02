extends Node3D

## 《装死躲加特林》— 第一人称 68m 极限废墟逃生关卡（单文件自包含）
##
## 操作（第一人称）：
##   - [W/S/A/D] 沿视线前进/后退/左右横移，[鼠标移动] 或 [←/→] 转向
##   - [Shift/Ctrl/C] 扑倒装死（带惯性滑铲；红光内必须保持静止，屏息超 3.8s 会打喷嚏暴露）
##   - [Space/E] 近身飞踹（踢飞队友或踢爆红油桶）
##   - [F/鼠标右键] 释放恶搞道具（延迟尖叫鸡 / 重油喷壶 / 马桶搋子钩 / 隐形弹射垫）
##
## 8–16 人动态扩容：<=8 人走 StandardMode，>8 人走 ExpandedMode。

signal round_finished(scores: Dictionary)

# ---------------------------------------------------------------------------
# 全局核心难度与空间参数（收紧比例 + 高压节奏）
# ---------------------------------------------------------------------------
const ROUND_TIME := 52.0
const TRACK_DEPTH := 68.0           # 紧凑 68m 纵深（人物存在感大幅增强）
const ZONE_A_END := 10.0            # 装卸台 Z: 0~10
const ZONE_B_END := 36.0            # 拆车废墟场 Z: 10~36
const ZONE_C_END := 54.0            # 熔渣断桥深渊 Z: 36~54
const DOOR_Z := 66.0                # 终点防爆门 Z=66
const DOOR_OPEN_H := 3.1            # 防爆门初始开启高度
const DOOR_CLOSE_SEC := 9.5         # 快速落闸耗时（比旧版更快）
const DOOR_GAP_H := 0.85            # 滑铲门缝高度
const DOOR_GAP_WINDOW := 2.2        # 仅最后 2.2s 留出滑铲缝隙，之后彻底锁死
const DOOR_COUNTDOWN := 18.0        # 剩余 18s 或有人跨过 Z=56 触发落闸

const CRUSHER_START_Z := -1.8       # 后方旋转齿辊粉碎墙起点
const CRUSHER_DELAY := 3.5          # 开局 3.5s 立即启动
const CRUSHER_SPEED := 2.25         # 高压推进速度 m/s
const SLOPE_Z0 := 20.0              # 生锈铁皮斜坡 Z ∈ [20, 25.5]
const SLOPE_Z1 := 25.5
const SAFE_Z_END := 7.0             # 起点探照灯安全区 Z ∈ [0, 7]

const SLIDE_NORMAL := 2.6           # 扑倒滑铲初速
const SLIDE_SLOPE := 5.8            # 斜坡滑铲加速
const SLIDE_OIL := 7.2              # 踩中废机油打滑速度
const PRONE_MAX_HOLD := 3.8         # 屏息装死上限（超时打喷嚏弹起）
const PRONE_WARN_TIME := 2.3        # 开始发抖屏息警告
const LOCKON_DELAY := 0.34          # 0.34s 极速锁定开火（高难度）
const SHOVE_COOLDOWN := 2.0

# 无人机节奏：2.3s 极短散热窗 -> 9.5s 多机扫射巡逻 -> 3.2s 全屏红灯警报
const PHASE_COOL_DUR := 2.3
const PHASE_PATROL_DUR := 9.5
const PHASE_ALERT_DUR := 3.2

const MODE_STANDARD := 0
const MODE_EXPANDED := 1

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

var _crusher_z: float = CRUSHER_START_Z
var _door_progress: float = 0.0
var _door_closing: bool = false
var _door_sealed: bool = false
var _fence_broken: bool = false

var _drone_phase: String = "cool"
var _last_drone_phase: String = ""
var _airdrop_cycle_spawned: int = -1

var _gadgets: Array = []
var _airdrops: Array = []
var _tracers: Array = []
var _scraps: Array = []

# 第一人称相机与 Viewmodel
var _cam: Camera3D = null
var _fp_yaw: float = 0.0            # 0 = 朝向 +Z（终点）
var _fp_pitch: float = -0.06
var _fp_eye_y: float = 1.52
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
var _hud_label: Label = null
var _phase_bar: ProgressBar = null
var _breath_bar: ProgressBar = null
var _breath_box: PanelContainer = null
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
			"mode_name": "16人高压扩容",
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
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_fp_yaw -= mm.relative.x * 0.0024
		_fp_pitch = clampf(_fp_pitch - mm.relative.y * 0.0022, deg_to_rad(-65.0), deg_to_rad(72.0))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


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
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.08, 0.10, 0.14)
	sky_mat.sky_horizon_color = Color(0.24, 0.18, 0.15)
	sky_mat.ground_bottom_color = Color(0.10, 0.06, 0.04)
	sky_mat.ground_horizon_color = Color(0.22, 0.15, 0.12)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.44, 0.50)
	env.ambient_light_energy = 0.58

	env.fog_enabled = true
	env.fog_light_color = Color(0.22, 0.18, 0.16)
	env.fog_density = 0.012

	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.22
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.89, 0.76)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-30.0, 150.0, 0.0)
	rim.light_color = Color(0.48, 0.68, 0.96)
	rim.light_energy = 0.45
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
# 第一人称 HUD（准星、节奏进度条、屏息条、红光边缘警报）
# ---------------------------------------------------------------------------
func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# 红光/警报全屏边缘晕影
	_danger_vignette = ColorRect.new()
	_danger_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_danger_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danger_vignette.color = Color(1.0, 0.08, 0.04, 0.0)
	layer.add_child(_danger_vignette)

	# 屏幕中心极简工业准星（方便第一人称飞踹和发射马桶搋子瞄准）
	var cross_h := ColorRect.new()
	cross_h.set_anchors_preset(Control.PRESET_CENTER)
	cross_h.offset_left = -8
	cross_h.offset_right = 8
	cross_h.offset_top = -1
	cross_h.offset_bottom = 1
	cross_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross_h.color = Color(1.0, 1.0, 1.0, 0.65)
	layer.add_child(cross_h)

	var cross_v := ColorRect.new()
	cross_v.set_anchors_preset(Control.PRESET_CENTER)
	cross_v.offset_left = -1
	cross_v.offset_right = 1
	cross_v.offset_top = -8
	cross_v.offset_bottom = 8
	cross_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cross_v.color = Color(1.0, 1.0, 1.0, 0.65)
	layer.add_child(cross_v)

	# 顶部状态栏 + 无人机阶段倒计时条
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	panel.offset_left = 24
	panel.offset_right = -24
	panel.offset_top = 12
	panel.offset_bottom = 66
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.08, 0.11, 0.84)
	style.border_color = Color(0.95, 0.36, 0.20, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	_hud_label = Label.new()
	_hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_label.add_theme_font_size_override("font_size", 16)
	_hud_label.add_theme_color_override("font_color", Color("#f6efe8"))
	_hud_label.text = "装死躲加特林 · 第一人称极限逃生"
	vbox.add_child(_hud_label)

	_phase_bar = ProgressBar.new()
	_phase_bar.custom_minimum_size = Vector2(0, 8)
	_phase_bar.show_percentage = false
	_phase_bar.value = 100.0
	vbox.add_child(_phase_bar)

	# 装死屏息极限条（仅趴下时显示）
	_breath_box = PanelContainer.new()
	_breath_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_breath_box.offset_left = -150
	_breath_box.offset_right = 150
	_breath_box.offset_top = -125
	_breath_box.offset_bottom = -92
	_breath_box.visible = false
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color(0.08, 0.08, 0.10, 0.86)
	bstyle.border_color = Color(1.0, 0.82, 0.2, 0.9)
	bstyle.set_border_width_all(1)
	bstyle.set_corner_radius_all(6)
	_breath_box.add_theme_stylebox_override("panel", bstyle)
	layer.add_child(_breath_box)

	_breath_bar = ProgressBar.new()
	_breath_bar.show_percentage = false
	_breath_bar.value = 100.0
	_breath_box.add_child(_breath_bar)

	# 动态事件横幅
	_alert_panel = PanelContainer.new()
	_alert_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_panel.offset_left = -240
	_alert_panel.offset_right = 240
	_alert_panel.offset_top = 74
	_alert_panel.offset_bottom = 112
	_alert_panel.visible = false
	var astyle := StyleBoxFlat.new()
	astyle.bg_color = Color(0.14, 0.05, 0.05, 0.90)
	astyle.border_color = Color(1.0, 0.25, 0.16, 0.95)
	astyle.set_border_width_all(2)
	astyle.set_corner_radius_all(8)
	_alert_panel.add_theme_stylebox_override("panel", astyle)
	layer.add_child(_alert_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 17)
	_alert_panel.add_child(_banner_label)

	# 右下角操作与道具状态
	var tip_panel := PanelContainer.new()
	tip_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tip_panel.offset_left = -360
	tip_panel.offset_right = -18
	tip_panel.offset_top = -76
	tip_panel.offset_bottom = -16
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = Color(0.06, 0.08, 0.11, 0.82)
	tstyle.border_color = Color(0.45, 0.65, 0.85, 0.6)
	tstyle.set_border_width_all(1)
	tstyle.set_corner_radius_all(8)
	tstyle.set_content_margin_all(8)
	tip_panel.add_theme_stylebox_override("panel", tstyle)
	layer.add_child(tip_panel)

	_gadget_label = Label.new()
	_gadget_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_gadget_label.add_theme_font_size_override("font_size", 14)
	_gadget_label.add_theme_color_override("font_color", Color("#dceeff"))
	tip_panel.add_child(_gadget_label)


func _show_banner(msg: String, tint: Color = Color("#ffe2b8"), duration: float = 2.0) -> void:
	if _banner_label == null or _alert_panel == null:
		return
	_banner_label.text = msg
	_banner_label.add_theme_color_override("font_color", tint)
	_alert_panel.visible = true
	_banner_timer = duration


# ---------------------------------------------------------------------------
# 关卡精细构建（凹凸纹理地面 + 钢桁架顶棚 + 复合废车掩体 + GLSL 熔岩深渊）
# ---------------------------------------------------------------------------
func _clear_dynamic_fx() -> void:
	_gadgets.clear()
	_airdrops.clear()
	_tracers.clear()
	_scraps.clear()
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
	var ground_mat := _pbr_mat(Color(0.28, 0.27, 0.26), 0.88, 0.08, 101, 0.14, 3.2)
	var concrete_mat := _pbr_mat(Color(0.34, 0.34, 0.36), 0.78, 0.15, 202, 0.18, 2.5)
	var wall_mat := _pbr_mat(Color(0.20, 0.19, 0.19), 0.65, 0.62, 303, 0.10, 4.0)
	var girder_mat := _pbr_mat(Color(0.14, 0.15, 0.17), 0.48, 0.82, 404, 0.12, 2.5)
	var hazard_mat := _pbr_mat(Color(0.92, 0.66, 0.10), 0.50, 0.25)
	var red_strip_mat := _pbr_mat(Color(0.88, 0.18, 0.12), 0.50, 0.25)

	# 1. 分段凹凸混凝土地面（36~54m 彻底镂空露出发光岩浆深渊）
	_scene["ground_ab"] = _box(self, Vector3(half_w * 2.0, 0.7, ZONE_B_END), Vector3(0.0, -0.35, ZONE_B_END * 0.5), ground_mat, "Ground_AB")
	_scene["ground_d"] = _box(self, Vector3(half_w * 2.0, 0.7, TRACK_DEPTH - ZONE_C_END), Vector3(0.0, -0.35, (ZONE_C_END + TRACK_DEPTH) * 0.5), concrete_mat, "Ground_D")

	# 地面工业标线与断崖警示带
	_box(self, Vector3(half_w * 2.0, 0.02, 0.25), Vector3(0.0, 0.01, 4.5), hazard_mat)
	_box(self, Vector3(half_w * 2.0, 0.02, 0.32), Vector3(0.0, 0.01, SAFE_Z_END), red_strip_mat)
	_box(self, Vector3(half_w * 2.0, 0.03, 0.45), Vector3(0.0, 0.015, ZONE_B_END - 0.22), hazard_mat)
	_box(self, Vector3(half_w * 2.0, 0.03, 0.45), Vector3(0.0, 0.015, ZONE_C_END + 0.22), hazard_mat)
	_box(self, Vector3(half_w * 2.0, 0.02, 0.32), Vector3(0.0, 0.01, DOOR_Z - 0.35), red_strip_mat)

	# 两侧锈铁围墙 + 工业钢桁架龙门架（极大增强第一人称穿梭速度感与机械狂欢工业质感）
	var structure_nodes: Array = []
	for side in [-1.0, 1.0]:
		structure_nodes.append(_box(self, Vector3(0.65, 3.4, TRACK_DEPTH), Vector3(side * (half_w + 0.32), 1.7, TRACK_DEPTH * 0.5), wall_mat))
	for z_step in range(4, 68, 8):
		var fz := float(z_step)
		for side in [-1.0, 1.0]:
			structure_nodes.append(_box(self, Vector3(0.55, 6.8, 0.55), Vector3(side * (half_w + 0.15), 3.4, fz), girder_mat))
		# 顶部横梁（Y = 6.6m，无人机在 Y = 5.4m 下方轨道巡逻）
		structure_nodes.append(_box(self, Vector3(half_w * 2.0 + 0.8, 0.45, 0.45), Vector3(0.0, 6.6, fz), girder_mat))
	_scene["structures"] = structure_nodes

	# 2. 后方旋转齿辊粉碎墙（压迫感极强的工业绞肉机）
	var crusher := Node3D.new()
	crusher.name = "Crusher"
	crusher.position = Vector3(0.0, 0.0, CRUSHER_START_Z)
	add_child(crusher)
	var cm := _pbr_mat(Color(0.15, 0.13, 0.13), 0.50, 0.78, 505, 0.15, 3.5)
	_box(crusher, Vector3(half_w * 2.0, 3.8, 1.2), Vector3(0.0, 1.9, 0.0), cm)
	_box(crusher, Vector3(half_w * 2.0, 0.32, 1.35), Vector3(0.0, 2.8, 0.1), hazard_mat)

	# 双排带钢齿的旋转滚筒
	var roller_pivot := Node3D.new()
	roller_pivot.position = Vector3(0.0, 0.85, 0.58)
	crusher.add_child(roller_pivot)
	var main_cyl := _cyl(roller_pivot, 0.55, 0.55, half_w * 1.95, Vector3.ZERO, girder_mat, "", 16)
	main_cyl.rotation_degrees.z = 90.0
	var tooth_mat := _pbr_mat(Color(0.75, 0.22, 0.14), 0.35, 0.85)
	var teeth_count := int(half_w * 3.0)
	for ti in range(teeth_count):
		var tx := lerpf(-half_w + 0.5, half_w - 0.5, float(ti) / float(maxi(1, teeth_count - 1)))
		var ang := float(ti) * 0.9
		_box(roller_pivot, Vector3(0.18, 0.28, 0.28), Vector3(tx, sin(ang) * 0.58, cos(ang) * 0.58), tooth_mat)
	_scene["crusher"] = crusher
	_scene["crusher_roller"] = roller_pivot

	# 3. 起跑木栅栏（Z=9m）
	var fence_mat := _pbr_mat(Color(0.48, 0.34, 0.18), 0.78, 0.05, 606, 0.2, 2.5)
	_scene["fence"] = _box(self, Vector3(half_w * 2.0, 0.75, 0.16), Vector3(0.0, 0.38, 9.0), fence_mat, "StartFence")
	_fence_broken = false

	# 4. 区域 B：复合废车掩体 + 货箱 + 红油桶 + 斜坡 + 倒下工人
	_build_covers_and_props()

	var slope_mat := _pbr_mat(Color(0.42, 0.28, 0.18), 0.34, 0.78, 707, 0.18, 2.0)
	var slope := _box(self, Vector3(half_w * 2.0 - 0.2, 0.24, SLOPE_Z1 - SLOPE_Z0), Vector3(0.0, 0.05, (SLOPE_Z0 + SLOPE_Z1) * 0.5), slope_mat, "Slope")
	slope.rotation_degrees.x = 6.5
	_scene["slope"] = slope

	# 5. 区域 C：GLSL 逼真熔岩深渊 + 工字钢断桥 + 摆动铁球 + 岩浆间歇喷泉
	_build_bridges_and_lava()

	# 6. 区域 D：液压落闸防爆门 + 透明安全屋
	_build_door()

	# 7. 多管转轮加特林无人机
	_build_drones()


func _build_covers_and_props() -> void:
	var half_w: float = _layout["lane_half_width"]
	var total: int = _layout["cover_total"]
	var car_body_mat := _pbr_mat(Color(0.28, 0.32, 0.36), 0.52, 0.65, 111, 0.15, 3.0)
	var rust_trim := _pbr_mat(Color(0.55, 0.28, 0.15), 0.75, 0.45)
	var tire_mat := _pbr_mat(Color(0.09, 0.09, 0.10), 0.90, 0.05)
	var crate_mat := _pbr_mat(Color(0.52, 0.35, 0.19), 0.76, 0.10, 222, 0.22, 3.0)
	var iron_band := _pbr_mat(Color(0.22, 0.22, 0.24), 0.45, 0.80)

	var covers: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261130 + total
	var guard := 0
	while covers.size() < total and guard < 600:
		guard += 1
		var x: float = rng.randf_range(-half_w + 1.5, half_w - 1.5)
		var z: float = rng.randf_range(ZONE_A_END + 1.8, ZONE_B_END - 1.8)
		var ok := true
		for c in covers:
			var dx: float = absf(c.position.x - x)
			var dz: float = absf(c.position.z - z)
			if sqrt(dx * dx + dz * dz) < 2.9:
				ok = false
				break
		if not ok:
			continue
		var is_hard: bool = (covers.size() % 5) < 2
		var cov := Node3D.new()
		cov.position = Vector3(x, 0.0, z)
		cov.set_meta("is_hard", is_hard)
		cov.set_meta("broken", false)
		add_child(cov)

		if is_hard:
			# 复合报废小汽车壳（车身 + 车顶棚 + 四轮 + 保险杠，第一人称躲在车后质感十足）
			_box(cov, Vector3(2.1, 0.68, 1.05), Vector3(0.0, 0.48, 0.0), car_body_mat)
			_box(cov, Vector3(1.15, 0.46, 0.95), Vector3(-0.1, 1.02, 0.0), rust_trim)
			for wx in [-0.68, 0.68]:
				for wz in [-0.52, 0.52]:
					var wheel := _cyl(cov, 0.26, 0.26, 0.16, Vector3(wx, 0.26, wz), tire_mat, "", 14)
					wheel.rotation_degrees.x = 90.0
		else:
			# 加固木质弹药箱堆（木箱主体 + 四角钢箍）
			_box(cov, Vector3(1.15, 1.05, 1.05), Vector3(0.0, 0.525, 0.0), crate_mat)
			_box(cov, Vector3(1.20, 0.12, 1.10), Vector3(0.0, 0.98, 0.0), iron_band)
			_box(cov, Vector3(1.20, 0.12, 1.10), Vector3(0.0, 0.08, 0.0), iron_band)
		covers.append(cov)
	_scene["covers"] = covers

	# 高危爆炸红油桶
	var barrel_total: int = _layout["barrel_total"]
	var barrel_mat := _pbr_mat(Color(0.90, 0.15, 0.10), 0.35, 0.50, 333, 0.2, 1.5, Color(0.65, 0.06, 0.02), 0.35)
	var band_mat := _pbr_mat(Color(0.98, 0.80, 0.14), 0.4, 0.3)
	var barrels: Array = []
	for i in range(barrel_total):
		var bx: float = lerpf(-half_w + 1.6, half_w - 1.6, float(i + 0.5) / float(barrel_total))
		var bz: float = lerpf(13.0, 33.5, fposmod(float(i) * 0.618 + 0.15, 1.0))
		var bnode := Node3D.new()
		bnode.position = Vector3(bx, 0.0, bz)
		bnode.set_meta("exploded", false)
		add_child(bnode)
		_cyl(bnode, 0.40, 0.40, 1.15, Vector3(0.0, 0.58, 0.0), barrel_mat, "", 16)
		_cyl(bnode, 0.42, 0.42, 0.15, Vector3(0.0, 0.62, 0.0), band_mat, "", 16)
		barrels.append(bnode)
	_scene["barrels"] = barrels

	# 空投补给靶点
	var pad_count: int = _layout["airdrop_count"]
	var pad_mat := _pbr_mat(Color(0.15, 0.85, 1.0), 0.3, 0.2, 0, 0.1, 1.0, Color(0.15, 0.85, 1.0), 1.5, 0.85)
	var pads: Array = []
	for i in range(pad_count):
		var px: float = lerpf(-half_w + 2.0, half_w - 2.0, float(i + 0.5) / float(pad_count))
		var pz: float = lerpf(15.0, 32.0, fposmod(float(i) * 0.414 + 0.3, 1.0))
		pads.append(_cyl(self, 0.95, 0.95, 0.03, Vector3(px, 0.02, pz), pad_mat, "", 20))
	_scene["airdrop_pads"] = pads

	# 废墟中倒下的机械狂欢工人（强制使用官方 GLB，严禁占位模型）
	var dummy_packed := _mp_load_char_scene()
	if dummy_packed != null:
		for i in range(9):
			var z: float = ZONE_A_END + 1.4 + fposmod(float(i) * 1.618, 1.0) * (ZONE_B_END - ZONE_A_END - 2.8)
			var x: float = lerpf(-half_w + 1.3, half_w - 1.3, fposmod(float(i) * 0.754, 1.0))
			var body := dummy_packed.instantiate() as Node3D
			if body == null:
				push_error("[MPGM][play-dead-gatling] Failed to instantiate downed worker GLB as Node3D")
				continue
			body.scale = Vector3(0.36, 0.36, 0.36)
			body.rotation_degrees = Vector3(0.0, float((i * 53) % 360), 90.0)
			body.position = Vector3(x, 0.40, z)
			add_child(body)
			_mp_customize(body, i, [])


func _build_bridges_and_lava() -> void:
	var half_w: float = _layout["lane_half_width"]
	var bridge_len: float = ZONE_C_END - ZONE_B_END
	var mid_z: float = (ZONE_B_END + ZONE_C_END) * 0.5

	# 1. 高细分网格 + GLSL 实时龟裂熔岩深渊（Y = -3.4m，第一人称低头看极其震撼）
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

	# 熔岩下方暖橙泛光点光源（把岩浆火光真实映照到断桥底面与玩家身上）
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

	# 熔渣上升火星 + 热浪黑烟粒子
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

	# 2. 工业工字钢截面断桥（上翼缘 + 腹板 + 下翼缘，不再是单薄木板）
	var xs := _bridge_xs()
	var steel_mat := _pbr_mat(Color(0.32, 0.33, 0.36), 0.42, 0.80, 444, 0.22, 2.5)
	var edge_mat := _pbr_mat(Color(0.92, 0.64, 0.10), 0.48, 0.35)
	var rust_beam_mat := _pbr_mat(Color(0.46, 0.28, 0.18), 0.52, 0.72, 555, 0.25, 3.0)
	var bridges: Array = []

	for bx in xs["main"]:
		var bw: float = _layout["main_bridge_width"]
		# 上翼缘踏板
		bridges.append(_box(self, Vector3(bw, 0.14, bridge_len), Vector3(bx, -0.07, mid_z), steel_mat))
		# 中央竖向工字钢腹板 + 下翼缘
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

	# 3. 3 根横向摆动拆楼大铁球锁链（高难度障碍）
	var chains: Array = []
	var chain_mat := _pbr_mat(Color(0.16, 0.16, 0.18), 0.38, 0.88)
	var ball_mat := _pbr_mat(Color(0.85, 0.22, 0.10), 0.38, 0.70, 666, 0.2, 2.5, Color(0.8, 0.18, 0.04), 0.7)
	var chain_zs := [40.5, 45.0, 49.5]
	for i in range(chain_zs.size()):
		var pivot := Node3D.new()
		pivot.position = Vector3(0.0, 6.4, chain_zs[i])
		add_child(pivot)
		_cyl(pivot, 0.07, 0.07, 5.4, Vector3(0.0, -2.7, 0.0), chain_mat, "", 10)
		_cyl(pivot, 0.46, 0.46, 0.85, Vector3(0.0, -5.45, 0.0), ball_mat, "", 16)
		chains.append({"node": pivot, "z": chain_zs[i], "phase": float(i) * 2.1})
	_scene["chains"] = chains


func _build_door() -> void:
	var half_w: float = _layout["lane_half_width"]
	var door_mat := _pbr_mat(Color(0.24, 0.26, 0.28), 0.42, 0.82, 777, 0.16, 3.0)
	var stripe_mat := _pbr_mat(Color(0.95, 0.68, 0.10), 0.45, 0.35)

	var door := Node3D.new()
	door.name = "BlastDoor"
	door.position = Vector3(0.0, 0.0, DOOR_Z)
	add_child(door)

	var door_mesh := _box(door, Vector3(_layout["door_width"], DOOR_OPEN_H, 0.75), Vector3(0.0, DOOR_OPEN_H * 0.5, 0.0), door_mat)
	var lip_mesh := _box(door, Vector3(_layout["door_width"] + 0.1, 0.22, 0.82), Vector3(0.0, 0.11, 0.0), stripe_mat)
	_scene["door"] = door
	_scene["door_mesh"] = door_mesh
	_scene["door_lip"] = lip_mesh

	var frame_mat := _pbr_mat(Color(0.16, 0.16, 0.18), 0.45, 0.85)
	var dw_half: float = float(_layout["door_width"]) * 0.5
	for s in [-1.0, 1.0]:
		_box(self, Vector3(0.65, 3.8, 1.0), Vector3(s * (dw_half + 0.32), 1.9, DOOR_Z), frame_mat)
	var top_light_mat := _pbr_mat(Color(1.0, 0.18, 0.08), 0.2, 0.1, 0, 0.1, 1.0, Color(1.0, 0.18, 0.08), 2.5)
	_scene["door_beacon"] = _box(self, Vector3(_layout["door_width"], 0.28, 0.4), Vector3(0.0, 3.65, DOOR_Z - 0.3), top_light_mat)

	# 终点安全屋（温暖翠绿灯光 + 防弹玻璃观察窗）
	var safe_floor_mat := _pbr_mat(Color(0.14, 0.58, 0.36), 0.45, 0.2, 0, 0.1, 1.0, Color(0.12, 0.68, 0.40), 0.65)
	_box(self, Vector3(half_w * 2.0, 0.05, 2.0), Vector3(0.0, 0.03, 67.0), safe_floor_mat)

	var glass := _pbr_mat(Color(0.55, 0.86, 0.98), 0.10, 0.05, 0, 0.1, 1.0, Color(0.2, 0.65, 0.85), 0.3, 0.26)
	_scene["safe_glass"] = _box(self, Vector3(half_w * 2.0, 3.2, 0.22), Vector3(0.0, 1.6, 67.8), glass, "SafeRoomGlass")


func _build_drones() -> void:
	var half_w: float = _layout["lane_half_width"]
	var count: int = _layout["drone_count"]
	var spot_r: float = _layout["spot_radius"]
	var drones: Array = []

	var body_mat := _pbr_mat(Color(0.14, 0.15, 0.17), 0.35, 0.85)
	var gun_mat := _pbr_mat(Color(0.08, 0.09, 0.10), 0.28, 0.90)
	var eye_mat := _pbr_mat(Color(1.0, 0.1, 0.05), 0.2, 0.0, 0, 0.1, 1.0, Color(1.0, 0.1, 0.05), 3.0)

	for i in range(count):
		var root := Node3D.new()
		root.name = "Drone_%d" % i
		var x: float = 0.0 if count == 1 else lerpf(-half_w * 0.52, half_w * 0.52, float(i) / float(count - 1))
		root.position = Vector3(x, 5.4, 22.0)
		add_child(root)

		# 无人机装甲机身 + 双旋翼支架 + 红色传感器眼
		_box(root, Vector3(1.35, 0.48, 0.95), Vector3.ZERO, body_mat)
		_box(root, Vector3(2.2, 0.10, 0.22), Vector3(0.0, 0.28, 0.0), body_mat)
		_box(root, Vector3(0.32, 0.18, 0.12), Vector3(0.0, -0.05, -0.48), eye_mat)

		# 真实六管旋转加特林机炮组
		var barrel_cluster := Node3D.new()
		barrel_cluster.position = Vector3(0.0, -0.35, 0.25)
		barrel_cluster.rotation_degrees.x = 72.0
		root.add_child(barrel_cluster)
		for b_idx in range(6):
			var ba := float(b_idx) * TAU / 6.0
			_cyl(barrel_cluster, 0.032, 0.032, 1.35, Vector3(cos(ba) * 0.10, 0.0, sin(ba) * 0.10), gun_mat, "", 8)
		_cyl(barrel_cluster, 0.14, 0.14, 0.12, Vector3(0.0, 0.45, 0.0), body_mat, "", 12)

		# 真实聚光灯 SpotLight3D（在地面和障碍物上投射动态光斑，第一人称抬头/低头极清晰）
		var spot := SpotLight3D.new()
		spot.position = Vector3(0.0, -0.3, 0.0)
		spot.rotation_degrees.x = -90.0
		spot.light_color = Color(1.0, 0.18, 0.12)
		spot.light_energy = 6.5
		spot.spot_range = 8.5
		spot.spot_angle = 26.0
		spot.shadow_enabled = false
		root.add_child(spot)

		# 地面平贴红色危险光圈 + 外圈黄色预警环 + 半透明探照光锥
		var ring_mat := _pbr_mat(Color(1.0, 0.08, 0.04), 0.2, 0.0, 0, 0.1, 1.0, Color(1.0, 0.06, 0.03), 2.4, 0.46)
		var ring := _cyl(root, spot_r, spot_r, 0.03, Vector3(0.0, -5.37, 0.0), ring_mat, "", 28)

		var warn_mat := _pbr_mat(Color(1.0, 0.82, 0.12), 0.3, 0.0, 0, 0.1, 1.0, Color(1.0, 0.78, 0.10), 1.5, 0.34)
		var warn_ring := _cyl(root, spot_r + 0.65, spot_r + 0.65, 0.02, Vector3(0.0, -5.38, 0.0), warn_mat, "", 28)

		var cone_mat := _pbr_mat(Color(1.0, 0.14, 0.08), 0.1, 0.0, 0, 0.1, 1.0, Color(1.0, 0.10, 0.05), 1.2, 0.13)
		var cone := _cyl(root, 0.28, spot_r, 5.35, Vector3(0.0, -2.7, 0.0), cone_mat, "", 24)

		drones.append({
			"node": root,
			"barrel": barrel_cluster,
			"spot": spot,
			"ring": ring,
			"ring_mat": ring_mat,
			"warn_ring": warn_ring,
			"warn_mat": warn_mat,
			"cone": cone,
			"cone_mat": cone_mat,
			"base_x": x,
			"phase": float(i) * 2.15,
			"spot_x": x,
			"spot_z": 22.0,
		})
	_scene["drones"] = drones


# ---------------------------------------------------------------------------
# 回合初始化（start_round）
# ---------------------------------------------------------------------------
@rpc("authority", "call_local", "reliable")
func start_round(roster: Array) -> void:
	for a in _actors.values():
		if is_instance_valid(a):
			(a as Node).queue_free()
	_actors.clear()
	_meta.clear()
	_scores.clear()

	_mode = _mode_for(roster.size())
	_layout = _layout_for(_mode)
	_build_level()

	_elapsed = 0.0
	_time_left = ROUND_TIME
	_ended = false
	_active = true
	_countdown = 2.8
	_crusher_z = CRUSHER_START_Z
	_door_progress = 0.0
	_door_closing = false
	_door_sealed = false
	_drone_phase = "cool"
	_last_drone_phase = ""
	_airdrop_cycle_spawned = -1
	_shake_trauma = 0.0

	_fp_yaw = 0.0
	_fp_pitch = -0.05
	_fp_eye_y = 1.52
	_fp_last_gadget = "__init__"
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var points := _spawn_points(roster.size())
	var local_id: int = 1
	if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		local_id = multiplayer.get_unique_id()

	for i in range(roster.size()):
		var entry: Dictionary = roster[i] as Dictionary
		var pid: int = int(entry.get("network_id", i + 1))
		var nick: String = str(entry.get("nickname", "P%d" % (i + 1)))
		var cust_raw = entry.get("customization", [])
		var cust: Array = cust_raw if cust_raw is Array else []
		var pt: Dictionary = points[i]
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
			actor.get_child(0).visible = false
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
			"x": float(pt["x"]),
			"z": float(pt["z"]),
			"vx": 0.0,
			"vz": 0.0,
			"alive": true,
			"escaped": false,
			"prone": false,
			"prone_hold": 0.0,
			"sneeze_stun": 0.0,
			"slide": 0.0,
			"slide_dir": Vector2(0.0, 1.0),
			"shove_cd": 0.0,
			"lockon": 0.0,
			"gadget": GADGET_KEYS[i % GADGET_KEYS.size()],
			"survival": 0.0,
			"visual": built["visual"],
			"tag": built["label"],
			"anim": built["anim"],
			"warn_lbl": warn_lbl,
			"is_local": is_local_player,
			"bot_target_bx": _nearest_bridge_x(float(pt["x"])),
			"bot_gadget_timer": randf_range(4.0, 11.0),
		}

	_show_banner("第一人称极限逃生！红光内必须完全静止装死！", Color("#9be7ff"), 3.0)


func player_disconnected(network_id: int) -> void:
	if _meta.has(network_id) and bool(_meta[network_id]["alive"]):
		_eliminate(network_id, false)


# ---------------------------------------------------------------------------
# 主物理帧循环
# ---------------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	if _lava_mat != null:
		_lava_mat.set_shader_parameter("u_time", _elapsed)

	_update_hud(delta)
	_step_fx(delta)

	if not _active or _ended:
		return
	if _countdown > 0.0:
		_countdown -= delta
		_update_fp_camera(delta, Vector2.ZERO, false, false)
		return

	_elapsed += delta
	_time_left = maxf(0.0, ROUND_TIME - _elapsed)

	_update_drone_phase()
	_step_crusher(delta)
	_step_chains(delta)
	_step_door(delta)
	_step_drones(delta)
	_step_players(delta)
	_step_gadgets(delta)
	_step_scan(delta)
	_check_end()


func _update_hud(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _alert_panel != null:
			_alert_panel.visible = false

	var cycle_len: float = PHASE_COOL_DUR + PHASE_PATROL_DUR + PHASE_ALERT_DUR
	var t_in_cycle: float = fposmod(_elapsed, cycle_len)
	var phase_cn := "散热冲刺"
	var bar_pct := 100.0
	if _drone_phase == "cool":
		phase_cn = "散热冲刺"
		bar_pct = (1.0 - t_in_cycle / PHASE_COOL_DUR) * 100.0
	elif _drone_phase == "patrol":
		phase_cn = "探照扫描"
		bar_pct = (1.0 - (t_in_cycle - PHASE_COOL_DUR) / PHASE_PATROL_DUR) * 100.0
	else:
		phase_cn = "全屏红灯!"
		bar_pct = (1.0 - (t_in_cycle - PHASE_COOL_DUR - PHASE_PATROL_DUR) / PHASE_ALERT_DUR) * 100.0

	if _phase_bar != null:
		_phase_bar.value = clampf(bar_pct, 0.0, 100.0)

	var local_m: Dictionary = {}
	for pid in _meta:
		if bool(_meta[pid]["is_local"]):
			local_m = _meta[pid]
			break

	var dist_door := maxf(0.0, DOOR_Z - float(local_m.get("z", 0.0)))
	var dist_crush := maxf(0.0, float(local_m.get("z", 0.0)) - (_crusher_z + 0.85))

	if _hud_label != null:
		_hud_label.text = "%s · 存活 %d · %s · 距终点 %.0fm · 粉碎墙 %.0fm · 剩余 %.1fs" % [
			str(_layout.get("mode_name", "")),
			_alive_count(),
			phase_cn,
			dist_door,
			dist_crush,
			maxf(0.0, _time_left),
		]

	# 第一人称屏幕边缘危险晕影（红灯警报 / 粉碎墙贴脸 / 锁定预警）
	if _danger_vignette != null:
		var target_a := 0.0
		if _drone_phase == "alert":
			target_a = 0.16
		if dist_crush < 5.0 and _elapsed >= CRUSHER_DELAY:
			target_a = maxf(target_a, (1.0 - dist_crush / 5.0) * 0.25)
		if float(local_m.get("lockon", 0.0)) > 0.02:
			target_a = maxf(target_a, 0.34)
		_danger_vignette.color.a = lerpf(_danger_vignette.color.a, target_a, delta * 10.0)

	# 屏息进度条与道具状态
	if not local_m.is_empty():
		var is_prone := bool(local_m.get("prone", false))
		if _breath_box != null and _breath_bar != null:
			_breath_box.visible = is_prone and bool(local_m.get("alive", false)) and not bool(local_m.get("escaped", false))
			if _breath_box.visible:
				var hold := float(local_m.get("prone_hold", 0.0))
				_breath_bar.value = clampf((1.0 - hold / PRONE_MAX_HOLD) * 100.0, 0.0, 100.0)

		var g: String = str(local_m.get("gadget", ""))
		_refresh_fp_held_item(g)
		if _gadget_label != null:
			var g_txt: String = str(GADGET_NAMES.get(g, "空（抢空投箱）"))
			var cd: float = float(local_m.get("shove_cd", 0.0))
			var kick_txt := "飞踹就绪" if cd <= 0.0 else "飞踹 %.1fs" % cd
			_gadget_label.text = "[WASD+鼠标] 移动环视   [Shift/C] 扑倒装死\n[Space/E] %s   [F/右键] 道具：%s" % [kick_txt, g_txt]


func _alive_count() -> int:
	var c := 0
	for pid in _meta:
		if bool(_meta[pid]["alive"]) and not bool(_meta[pid]["escaped"]):
			c += 1
	return c


# ---------------------------------------------------------------------------
# 无人机三段式节奏 + 空投刷新
# ---------------------------------------------------------------------------
func _update_drone_phase() -> void:
	var cycle_len: float = PHASE_COOL_DUR + PHASE_PATROL_DUR + PHASE_ALERT_DUR
	var cycle_idx: int = int(floor(_elapsed / cycle_len))
	var t_in_cycle: float = fposmod(_elapsed, cycle_len)

	if t_in_cycle < PHASE_COOL_DUR:
		_drone_phase = "cool"
		if _airdrop_cycle_spawned != cycle_idx:
			_airdrop_cycle_spawned = cycle_idx
			_spawn_airdrop_crates()
	elif t_in_cycle < PHASE_COOL_DUR + PHASE_PATROL_DUR:
		_drone_phase = "patrol"
	else:
		_drone_phase = "alert"

	if _drone_phase != _last_drone_phase:
		_last_drone_phase = _drone_phase
		if _drone_phase == "cool":
			_show_banner("枪管过热冷却（2.3s）！全速冲刺！", Color("#7ef2b8"), 1.6)
		elif _drone_phase == "patrol":
			_show_banner("探照灯扫射开始！红圈内禁止任何移动！", Color("#ffd478"), 1.8)
		elif _drone_phase == "alert":
			_show_banner("全屏红灯警报！立刻装死停稳或躲进废车后！", Color("#ff5242"), 2.0)
			_shake_trauma = maxf(_shake_trauma, 0.25)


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
# 机关步进：旋转齿辊粉碎墙 / 摆动铁链 / 防爆门 / 无人机巡逻
# ---------------------------------------------------------------------------
func _step_crusher(delta: float) -> void:
	if _scene.get("crusher_roller") is Node3D:
		(_scene["crusher_roller"] as Node3D).rotation.x += delta * 6.5

	if _elapsed < CRUSHER_DELAY:
		return
	_crusher_z += CRUSHER_SPEED * delta
	if _scene.get("crusher") is Node3D:
		(_scene["crusher"] as Node3D).position.z = _crusher_z
	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if bool(m["alive"]) and not bool(m["escaped"]) and float(m["z"]) <= _crusher_z + 0.9:
			_spawn_burst(Vector3(float(m["x"]), 0.9, float(m["z"])), Color(1.0, 0.25, 0.1), 18)
			_eliminate(pid, false)


func _step_chains(_delta: float) -> void:
	var chains: Array = _scene.get("chains", [])
	for ch in chains:
		var node: Node3D = ch["node"]
		if not is_instance_valid(node):
			continue
		var ang: float = sin(_elapsed * 2.35 + float(ch["phase"])) * 0.72
		node.rotation.z = ang
		var ball_x: float = sin(ang) * 5.45
		var cz: float = float(ch["z"])
		for pid in _meta:
			var m: Dictionary = _meta[pid]
			if not bool(m["alive"]) or bool(m["escaped"]) or bool(m["prone"]):
				continue
			if absf(float(m["z"]) - cz) < 0.85 and absf(float(m["x"]) - ball_x) < 0.85:
				var push_dir: float = 1.0 if float(m["x"]) >= ball_x else -1.0
				m["vx"] = float(m["vx"]) + push_dir * 8.5
				if bool(m["is_local"]):
					_shake_trauma = maxf(_shake_trauma, 0.28)


func _step_door(delta: float) -> void:
	if _door_closing:
		_door_progress = minf(1.0, _door_progress + delta / DOOR_CLOSE_SEC)
	else:
		var trigger_close := false
		for pid in _meta:
			var m: Dictionary = _meta[pid]
			# 只要有人踏入最终冲刺段 Z >= 56m 或倒计时剩余 18s，防爆门立即开始下落！
			if bool(m["alive"]) and not bool(m["escaped"]) and float(m["z"]) >= ZONE_C_END + 2.0:
				trigger_close = true
				break
		if trigger_close or _time_left <= DOOR_COUNTDOWN:
			_door_closing = true
			_show_banner("防爆门启动落闸！最后 2.2 秒底部留缝 0.85m 滑铲钻入！", Color("#ffb347"), 2.8)

	_update_door_visual()
	if _door_closing:
		var rem_time := (1.0 - _door_progress) * DOOR_CLOSE_SEC
		if rem_time <= 0.0:
			_door_sealed = true
		elif rem_time <= DOOR_GAP_WINDOW:
			_check_gap_escape()


func _update_door_visual() -> void:
	if not (_scene.get("door_mesh") is MeshInstance3D):
		return
	var m := _scene["door_mesh"] as MeshInstance3D
	var bottom: float = 0.0 if _door_sealed else lerpf(0.0, DOOR_GAP_H, _door_progress)
	var top: float = lerpf(DOOR_OPEN_H, DOOR_GAP_H + 0.12, _door_progress)
	var h: float = maxf(0.12, top - bottom)
	var mesh := m.mesh as BoxMesh
	if mesh != null:
		mesh.size.y = h
	m.position.y = bottom + h * 0.5
	if _scene.get("door_lip") is MeshInstance3D:
		(_scene["door_lip"] as MeshInstance3D).position.y = bottom + 0.11


func _check_gap_escape() -> void:
	if _door_sealed:
		return
	var dw_half: float = float(_layout["door_width"]) * 0.5
	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]) or bool(m["escaped"]):
			continue
		var z: float = float(m["z"])
		if absf(float(m["x"])) <= dw_half and z >= DOOR_Z - 0.55 and z <= DOOR_Z + 0.65:
			if bool(m["prone"]) or float(m["slide"]) > 0.08:
				_escape(pid)


func _step_drones(delta: float) -> void:
	var half_w: float = _layout["lane_half_width"]
	var drones: Array = _scene.get("drones", [])

	var lure_pos := Vector2.ZERO
	var has_lure := false
	for g in _gadgets:
		if str(g["type"]) == "chicken" and bool(g.get("shrieking", false)):
			lure_pos = Vector2(float(g["x"]), float(g["z"]))
			has_lure = true
			break

	for d in drones:
		var dnode: Node3D = d["node"]
		if not is_instance_valid(dnode):
			continue
		var phase: float = float(d["phase"]) + _elapsed * 0.85
		var target_x: float = float(d["base_x"]) + sin(phase) * half_w * 0.65
		var target_z: float = lerpf(11.0, 61.0, (sin(phase * 0.58) + 1.0) * 0.5)
		if has_lure:
			target_x = lure_pos.x
			target_z = lure_pos.y

		dnode.position.x = lerpf(dnode.position.x, target_x, delta * (4.8 if has_lure else 2.8))
		dnode.position.z = lerpf(dnode.position.z, target_z, delta * (4.8 if has_lure else 2.8))
		d["spot_x"] = dnode.position.x
		d["spot_z"] = dnode.position.z

		var barrel := d["barrel"] as Node3D
		if barrel != null and _drone_phase != "cool":
			barrel.rotation.y += delta * 24.0

		var rmat := d["ring_mat"] as StandardMaterial3D
		var wmat := d["warn_mat"] as StandardMaterial3D
		var cmat := d["cone_mat"] as StandardMaterial3D
		var spot := d["spot"] as SpotLight3D
		if rmat != null and cmat != null and wmat != null:
			if _drone_phase == "cool":
				rmat.albedo_color = Color(0.2, 0.85, 0.95, 0.22)
				rmat.emission = Color(0.15, 0.75, 0.9)
				rmat.emission_energy_multiplier = 0.7
				wmat.albedo_color.a = 0.10
				cmat.albedo_color = Color(0.2, 0.85, 0.95, 0.04)
				cmat.emission = Color(0.15, 0.75, 0.9)
				if spot != null:
					spot.light_color = Color(0.3, 0.85, 1.0)
					spot.light_energy = 2.5
			elif _drone_phase == "alert":
				rmat.albedo_color = Color(1.0, 0.05, 0.02, 0.68)
				rmat.emission = Color(1.0, 0.04, 0.02)
				rmat.emission_energy_multiplier = 3.2
				wmat.albedo_color.a = 0.48
				cmat.albedo_color = Color(1.0, 0.10, 0.05, 0.22)
				cmat.emission = Color(1.0, 0.08, 0.04)
				if spot != null:
					spot.light_color = Color(1.0, 0.1, 0.05)
					spot.light_energy = 8.5
			else:
				rmat.albedo_color = Color(1.0, 0.08, 0.04, 0.48)
				rmat.emission = Color(1.0, 0.06, 0.03)
				rmat.emission_energy_multiplier = 2.4
				wmat.albedo_color.a = 0.35
				cmat.albedo_color = Color(1.0, 0.14, 0.08, 0.13)
				cmat.emission = Color(1.0, 0.10, 0.05)
				if spot != null:
					spot.light_color = Color(1.0, 0.16, 0.10)
					spot.light_energy = 6.5


# ---------------------------------------------------------------------------
# 玩家移动（第一人称视线相对 WASD）、装死滑铲、飞踹与道具
# ---------------------------------------------------------------------------
func _step_players(delta: float) -> void:
	var base_speed: float = 4.55
	var half_w: float = _layout["lane_half_width"]

	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]):
			continue

		m["survival"] = float(m["survival"]) + delta
		m["shove_cd"] = maxf(0.0, float(m["shove_cd"]) - delta)
		m["sneeze_stun"] = maxf(0.0, float(m["sneeze_stun"]) - delta)

		var move_world := Vector2.ZERO
		var want_prone := false
		var want_shove := false
		var want_gadget := false

		if bool(m["is_local"]):
			# 键盘方向键左右作为纯键盘转向辅助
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
			# 将第一人称局部前后左右映射到世界 (X, Z) 平面（yaw=0 时 forward=(0,1), right=(-1,0)）
			var fwd_vec := Vector2(sin(_fp_yaw), cos(_fp_yaw))
			var right_vec := Vector2(-cos(_fp_yaw), sin(_fp_yaw))
			move_world = fwd_vec * local_in.y + right_vec * local_in.x

			want_prone = Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C)
			want_shove = Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_E)
			want_gadget = Input.is_key_pressed(KEY_F) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		else:
			var bot := _bot_think(pid, m, delta)
			move_world = bot["dir"]
			want_prone = bot["prone"]
			want_shove = bot["shove"]
			want_gadget = bot["gadget"]

		# 已逃进安全屋后可自由散步隔窗观战
		if bool(m["escaped"]):
			m["prone"] = want_prone
			m["z"] = clampf(float(m["z"]) + move_world.y * 3.0 * delta, DOOR_Z + 0.5, TRACK_DEPTH - 0.5)
			m["x"] = clampf(float(m["x"]) + move_world.x * 3.0 * delta, -half_w + 0.7, half_w - 0.7)
			m["dir"] = move_world
			if bool(m["is_local"]):
				_update_fp_camera(delta, move_world, want_prone, false)
			else:
				_update_visual(pid, delta)
			continue

		if want_shove and float(m["shove_cd"]) <= 0.0 and not bool(m["prone"]):
			_do_shove(pid, m)
			if bool(m["is_local"]):
				_fp_kick_anim = 1.0
		if want_gadget and not str(m.get("gadget", "")).is_empty():
			_use_gadget(pid, m)

		var was_prone := bool(m["prone"])
		if float(m["sneeze_stun"]) > 0.0:
			want_prone = false

		if want_prone:
			m["prone"] = true
			m["prone_hold"] = float(m["prone_hold"]) + delta
			if not was_prone and move_world.length_squared() > 0.05:
				var on_slope_now: bool = float(m["z"]) >= SLOPE_Z0 and float(m["z"]) <= SLOPE_Z1
				m["slide"] = SLIDE_SLOPE if on_slope_now else SLIDE_NORMAL
				m["slide_dir"] = move_world.normalized()
			if float(m["prone_hold"]) >= PRONE_MAX_HOLD:
				m["prone"] = false
				m["prone_hold"] = 0.0
				m["sneeze_stun"] = 0.85
				m["vz"] = float(m["vz"]) + 1.6
				_spawn_burst(Vector3(float(m["x"]), 1.2, float(m["z"])), Color(1.0, 0.95, 0.4), 8)
				if bool(m["is_local"]):
					_shake_trauma = maxf(_shake_trauma, 0.30)
		else:
			m["prone"] = false
			m["prone_hold"] = maxf(0.0, float(m["prone_hold"]) - delta * 2.0)

		m["dir"] = move_world

		# 趴下后缓慢蠕动（高难度下在红光内蠕动依然会被识别为活物！）
		var ms: float = base_speed * (0.24 if bool(m["prone"]) else 1.0)
		var dx: float = move_world.x * ms * delta
		var dz: float = move_world.y * ms * delta

		if float(m["slide"]) > 0.0:
			var sdir: Vector2 = m.get("slide_dir", Vector2(0.0, 1.0))
			dx += sdir.x * float(m["slide"]) * delta
			dz += sdir.y * float(m["slide"]) * delta
			m["slide"] = maxf(0.0, float(m["slide"]) - delta * 3.5)

		dx += float(m["vx"]) * delta
		dz += float(m["vz"]) * delta
		m["vx"] = lerpf(float(m["vx"]), 0.0, delta * 6.5)
		m["vz"] = lerpf(float(m["vz"]), 0.0, delta * 6.5)

		var next_x: float = clampf(float(m["x"]) + dx, -half_w + 0.55, half_w - 0.55)
		var next_z: float = clampf(float(m["z"]) + dz, 0.0, TRACK_DEPTH)

		var resolved := _resolve_cover_collision(float(m["x"]), float(m["z"]), next_x, next_z)
		m["x"] = resolved.x
		m["z"] = resolved.y

		if not _fence_broken and float(m["z"]) >= 9.0:
			_fence_broken = true
			if _scene.get("fence") is Node3D:
				(_scene["fence"] as Node3D).visible = false
				_spawn_burst(Vector3(float(m["x"]), 0.5, 9.0), Color(0.65, 0.45, 0.25), 14)

		_check_airdrop_pickup(m)

		if not _on_bridge_or_ground(m):
			_spawn_burst(Vector3(float(m["x"]), -0.8, float(m["z"])), Color(1.0, 0.45, 0.08), 18)
			_eliminate(pid, false)
			continue

		if float(m["z"]) >= DOOR_Z - 0.35:
			var dw_half: float = float(_layout["door_width"]) * 0.5
			var in_doorway := absf(float(m["x"])) <= dw_half
			if not _door_closing and in_doorway:
				_escape(pid)
			elif _door_closing and not _door_sealed:
				var gap_ready := _door_progress >= 1.0 - (DOOR_GAP_WINDOW / DOOR_CLOSE_SEC)
				var low_pose := bool(m["prone"]) or float(m["slide"]) > 0.08
				if in_doorway and gap_ready and low_pose:
					_escape(pid)
				else:
					m["z"] = DOOR_Z - 0.42
					m["vz"] = -2.2
			else:
				m["z"] = DOOR_Z - 0.42
				m["vz"] = -2.2

		if bool(m["is_local"]):
			_update_fp_camera(delta, move_world, bool(m["prone"]), float(m["slide"]) > 0.3)
		else:
			_update_visual(pid, delta)


func _bot_think(pid: int, m: Dictionary, delta: float) -> Dictionary:
	var x: float = float(m["x"])
	var z: float = float(m["z"])
	var spot_r: float = _layout["spot_radius"]

	var in_danger := (_drone_phase == "alert" and z >= SAFE_Z_END)
	if not in_danger and _drone_phase == "patrol" and z >= SAFE_Z_END:
		for d in _scene.get("drones", []):
			var dist := Vector2(x - float(d["spot_x"]), z - float(d["spot_z"])).length()
			if dist <= spot_r + 1.05:
				in_danger = true
				break

	var want_prone := false
	if in_danger and not _behind_hard_cover(m) and float(m["prone_hold"]) < PRONE_MAX_HOLD - 0.5:
		want_prone = true

	# 高难度下机器人一旦决定装死就会立刻停脚，绝不在红光内瞎爬
	var dir := Vector2.ZERO if want_prone else Vector2(0.0, 1.0)
	if not want_prone and z >= 32.0 and z <= ZONE_C_END:
		var bx: float = float(m.get("bot_target_bx", 0.0))
		if absf(x - bx) > 0.35:
			dir.x = clampf((bx - x) * 1.8, -1.0, 1.0)

	if _door_closing and not _door_sealed and z >= DOOR_Z - 2.6:
		want_prone = true
		dir = Vector2(0.0, 1.0)

	m["bot_gadget_timer"] = float(m["bot_gadget_timer"]) - delta
	var want_gadget := false
	if float(m["bot_gadget_timer"]) <= 0.0 and z > 12.0 and not str(m.get("gadget", "")).is_empty():
		want_gadget = true

	var want_shove := false
	if float(m["shove_cd"]) <= 0.0 and not want_prone and randf() < 0.022:
		for opid in _meta:
			if opid == pid:
				continue
			var om: Dictionary = _meta[opid]
			if bool(om["alive"]) and not bool(om["escaped"]):
				if Vector2(x - float(om["x"]), z - float(om["z"])).length() < 1.55:
					want_shove = true
					break

	return {"dir": dir.limit_length(1.0), "prone": want_prone, "shove": want_shove, "gadget": want_gadget}


func _resolve_cover_collision(old_x: float, old_z: float, nx: float, nz: float) -> Vector2:
	var rx := nx
	var rz := nz
	for c in _scene.get("covers", []):
		if not (c is Node3D) or bool(c.get_meta("broken", false)):
			continue
		var is_hard := bool(c.get_meta("is_hard", false))
		var hx: float = 1.18 if is_hard else 0.72
		var hz: float = 0.68
		if absf(rx - c.position.x) < hx and absf(rz - c.position.z) < hz:
			if absf(old_x - c.position.x) >= hx:
				rx = old_x
			if absf(old_z - c.position.z) >= hz:
				rz = old_z
	return Vector2(rx, rz)


func _do_shove(pid: int, m: Dictionary) -> void:
	m["shove_cd"] = SHOVE_COOLDOWN
	var sx: float = float(m["x"])
	var sz: float = float(m["z"])
	var aim_dir: Vector2 = Vector2(sin(_fp_yaw), cos(_fp_yaw)) if bool(m["is_local"]) else m.get("dir", Vector2(0.0, 1.0))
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
			om["prone"] = false
			om["prone_hold"] = 0.0
			hit_any = true
			_spawn_burst(Vector3(float(om["x"]), 1.0, float(om["z"])), Color(1.0, 0.85, 0.3), 12)

	for b in _scene.get("barrels", []):
		if not (b is Node3D) or bool(b.get_meta("exploded", false)):
			continue
		var bpos: Vector3 = (b as Node3D).position
		if Vector2(bpos.x - sx, bpos.z - sz).length() <= 1.9:
			_explode_barrel(b as Node3D)
			hit_any = true

	if hit_any and bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.22)


func _use_gadget(pid: int, m: Dictionary) -> void:
	var gtype: String = str(m.get("gadget", ""))
	m["gadget"] = ""
	if _fx_root == null:
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	var aim_dir: Vector2 = Vector2(sin(_fp_yaw), cos(_fp_yaw)) if bool(m["is_local"]) else Vector2(0.0, 1.0)

	if gtype == "chicken":
		var mat := _pbr_mat(Color(1.0, 0.88, 0.1), 0.3, 0.1, 0, 0.08, 2.0, Color(1.0, 0.8, 0.0), 1.5)
		var drop_p := Vector2(px, pz) + aim_dir * 0.9
		var node := _cyl(_fx_root, 0.24, 0.30, 0.65, Vector3(drop_p.x, 0.35, drop_p.y), mat, "", 14)
		_gadgets.append({"type": "chicken", "node": node, "x": drop_p.x, "z": drop_p.y, "timer": 0.0, "shrieking": false, "owner": pid})

	elif gtype == "oil":
		var mat := _pbr_mat(Color(0.05, 0.06, 0.08), 0.10, 0.88, 808, 0.2, 1.0, Color(0.14, 0.12, 0.24), 0.35, 0.92)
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
			target_m["prone"] = false
			target_m["prone_hold"] = 0.0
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
				if bool(m["alive"]) and not bool(m["escaped"]):
					if Vector2(float(m["x"]) - gx, float(m["z"]) - gz).length() <= 1.85:
						m["slide"] = maxf(float(m["slide"]), SLIDE_OIL)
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
					if absf(float(m["x"]) - gx) < 0.85 and absf(float(m["z"]) - gz) < 0.85:
						m["prone"] = false
						m["prone_hold"] = 0.0
						m["vz"] = 10.5
						m["vx"] = randf_range(-5.0, 5.0)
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


# ---------------------------------------------------------------------------
# 加特林高精度扫射判定（高难度：红光内趴下蠕动同样会被处决！）
# ---------------------------------------------------------------------------
func _step_scan(delta: float) -> void:
	var spot_r: float = _layout["spot_radius"]
	var drones: Array = _scene.get("drones", [])

	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]) or bool(m["escaped"]):
			continue

		var x: float = float(m["x"])
		var z: float = float(m["z"])
		var exposed := false
		var shooter_pos := Vector3(x, 5.4, z)

		# 判定是否真正“静止装死”：必须处于 prone 且滑铲结束且没有输入位移
		var d: Vector2 = m.get("dir", Vector2.ZERO)
		var is_still_dead := bool(m["prone"]) and float(m["slide"]) <= 0.35 and d.length() < 0.08

		if z >= SAFE_Z_END and not is_still_dead and not _behind_hard_cover(m):
			if _drone_phase == "alert":
				exposed = true
				if not drones.is_empty():
					shooter_pos = (drones[0]["node"] as Node3D).position
			elif _drone_phase == "patrol":
				for dr in drones:
					var dist := Vector2(x - float(dr["spot_x"]), z - float(dr["spot_z"])).length()
					if dist <= spot_r:
						exposed = true
						shooter_pos = (dr["node"] as Node3D).position
						break

		if exposed:
			m["lockon"] = float(m["lockon"]) + delta
			if float(m["lockon"]) >= LOCKON_DELAY:
				m["lockon"] = 0.0
				_fire_gatling_at(pid, m, shooter_pos)
		else:
			m["lockon"] = maxf(0.0, float(m["lockon"]) - delta * 2.2)


func _fire_gatling_at(pid: int, m: Dictionary, shooter_pos: Vector3) -> void:
	var tx: float = float(m["x"])
	var tz: float = float(m["z"])
	var hit_pos := Vector3(tx, 0.75, tz)

	for k in range(5):
		var jitter := Vector3(randf_range(-0.4, 0.4), 0.0, randf_range(-0.4, 0.4))
		_spawn_tracer(shooter_pos, hit_pos + jitter, Color(1.0, 0.85, 0.25))
	_spawn_burst(hit_pos, Color(1.0, 0.55, 0.12), 22)
	_shake_trauma = maxf(_shake_trauma, 0.44)

	for c in _scene.get("covers", []):
		if not (c is Node3D) or bool(c.get_meta("is_hard", false)) or bool(c.get_meta("broken", false)):
			continue
		if Vector2(c.position.x - tx, c.position.z - tz).length() <= 2.2:
			c.set_meta("broken", true)
			(c as Node3D).visible = false
			_spawn_burst(c.position + Vector3(0.0, 0.6, 0.0), Color(0.65, 0.45, 0.25), 14)

	for b in _scene.get("barrels", []):
		if not (b is Node3D) or bool(b.get_meta("exploded", false)):
			continue
		if Vector2(b.position.x - tx, b.position.z - tz).length() <= 2.4:
			_explode_barrel(b as Node3D)

	# 多米诺气浪连坐
	for opid in _meta:
		if opid == pid:
			continue
		var om: Dictionary = _meta[opid]
		if bool(om["alive"]) and not bool(om["escaped"]):
			var diff := Vector2(float(om["x"]) - tx, float(om["z"]) - tz)
			if diff.length() <= 1.55:
				var push := diff.normalized() if diff.length() > 0.05 else Vector2(1.0, 0.0)
				om["vx"] = float(om["vx"]) + push.x * 6.8
				om["vz"] = float(om["vz"]) + push.y * 6.8
				om["prone"] = false
				om["prone_hold"] = 0.0

	_eliminate(pid, true)


func _explode_barrel(barrel: Node3D) -> void:
	if bool(barrel.get_meta("exploded", false)):
		return
	barrel.set_meta("exploded", true)
	barrel.visible = false
	var bpos := barrel.position
	_spawn_burst(bpos + Vector3(0.0, 0.7, 0.0), Color(1.0, 0.35, 0.05), 28)
	_shake_trauma = maxf(_shake_trauma, 0.48)

	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if bool(m["alive"]) and not bool(m["escaped"]):
			var diff := Vector2(float(m["x"]) - bpos.x, float(m["z"]) - bpos.z)
			if diff.length() <= 2.8:
				var push := diff.normalized() if diff.length() > 0.05 else Vector2(0.0, -1.0)
				m["vx"] = float(m["vx"]) + push.x * 11.5
				m["vz"] = float(m["vz"]) + push.y * 11.5
				m["prone"] = false
				m["prone_hold"] = 0.0


func _behind_hard_cover(m: Dictionary) -> bool:
	for c in _scene.get("covers", []):
		if not (c is Node3D) or not bool(c.get_meta("is_hard", false)):
			continue
		if absf(float(m["x"]) - c.position.x) < 1.25 and absf(float(m["z"]) - c.position.z) < 1.05:
			return true
	return false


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
func _update_fp_camera(delta: float, move_world: Vector2, is_prone: bool, is_sliding: bool) -> void:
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
	var pz := float(local_m["z"])
	var alive := bool(local_m["alive"])

	# 淘汰后变成自由幽灵/观战高度，方便看兄弟翻车
	var target_eye_y := 3.6 if not alive else (0.42 if is_prone else 1.52)
	var stun := float(local_m.get("sneeze_stun", 0.0))
	if alive and stun > 0.0:
		target_eye_y += sin(stun * PI / 0.85) * 0.55

	_fp_eye_y = lerpf(_fp_eye_y, target_eye_y, clampf(delta * 13.0, 0.0, 1.0))

	# 奔跑脚步起伏
	var speed_ratio := move_world.length()
	if alive and not is_prone and speed_ratio > 0.1:
		_fp_bob += delta * 12.5
	var bob_y := sin(_fp_bob) * 0.045 * speed_ratio if (alive and not is_prone) else 0.0

	# 屏息/锁定微颤 + 爆炸震屏
	_shake_trauma = maxf(0.0, _shake_trauma - delta * 1.45)
	var shake := Vector3.ZERO
	if _shake_trauma > 0.0:
		var mag := _shake_trauma * _shake_trauma * 0.42
		shake = Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)
	if alive and float(local_m.get("lockon", 0.0)) > 0.02:
		shake.x += sin(_elapsed * 70.0) * 0.035

	_cam.position = Vector3(px, _fp_eye_y + bob_y, pz) + shake
	# 相机基准朝向：yaw=0 时朝 +Z（rotation.y = PI）
	_cam.rotation = Vector3(_fp_pitch, PI + _fp_yaw, 0.0)
	if alive and is_sliding:
		_cam.rotation.z = lerpf(_cam.rotation.z, deg_to_rad(-7.5), delta * 10.0)

	# 滑铲与冲刺动态 FOV 视觉速度感
	var target_fov := 82.0 if is_sliding else (77.0 if (speed_ratio > 0.2 and not is_prone) else 73.0)
	_cam.fov = lerpf(_cam.fov, target_fov, delta * 9.0)

	# 第一人称双手动画
	if _fp_hands != null:
		_fp_hands.visible = alive
		_fp_kick_anim = maxf(0.0, _fp_kick_anim - delta * 4.5)
		var hand_y := -0.22 + sin(_fp_bob) * 0.015 * speed_ratio - (0.06 if is_prone else 0.0)
		var hand_z := -0.36 - _fp_kick_anim * 0.22
		_fp_hands.position = Vector3(0.0, hand_y, hand_z)


func _update_visual(pid: int, delta: float) -> void:
	if not (_actors.get(pid) is Node3D):
		return
	var m: Dictionary = _meta[pid]
	var actor := _actors[pid] as Node3D
	var stun_hop: float = sin(float(m["sneeze_stun"]) * PI / 0.85) * 0.60 if float(m["sneeze_stun"]) > 0.0 else 0.0
	actor.position = Vector3(float(m["x"]), stun_hop, float(m["z"]))

	var visual := m["visual"] as Node3D
	if visual != null:
		var is_prone := bool(m["prone"])
		var target_pitch: float = deg_to_rad(85.0) if is_prone else 0.0
		var target_y: float = 0.34 if is_prone else 0.0
		visual.rotation.x = lerp_angle(visual.rotation.x, target_pitch, clampf(delta * 14.0, 0.0, 1.0))
		visual.position.y = lerpf(visual.position.y, target_y, clampf(delta * 14.0, 0.0, 1.0))

		var jitter_x := 0.0
		if is_prone and float(m["prone_hold"]) >= PRONE_WARN_TIME:
			jitter_x = sin(_elapsed * 55.0) * 0.08
		elif float(m["lockon"]) > 0.05:
			jitter_x = sin(_elapsed * 65.0) * 0.12
		visual.position.x = jitter_x

		var dir: Vector2 = m.get("dir", Vector2.ZERO)
		if dir.length_squared() > 0.01 and not is_prone:
			var yaw := atan2(dir.x, dir.y)
			visual.rotation.y = lerp_angle(visual.rotation.y, yaw, clampf(delta * 12.0, 0.0, 1.0))

		var ap = m.get("anim", null)
		if ap is AnimationPlayer and is_instance_valid(ap):
			var player_ap := ap as AnimationPlayer
			var want_run := (dir.length_squared() > 0.02 and not is_prone)
			var target_anim := &"mp_mod/run" if (want_run and player_ap.has_animation(&"mp_mod/run")) else &"mp_mod/idle"
			if player_ap.has_animation(target_anim) and player_ap.current_animation != target_anim:
				player_ap.play(target_anim)

	var tag := m["tag"] as Label3D
	if tag != null:
		tag.position.y = 1.05 if bool(m["prone"]) else 2.15

	var warn_lbl := m["warn_lbl"] as Label3D
	if warn_lbl != null:
		if float(m["lockon"]) > 0.04:
			warn_lbl.visible = true
			warn_lbl.text = "【加特林锁定!】"
			warn_lbl.modulate = Color(1.0, 0.2, 0.15)
		elif bool(m["prone"]) and float(m["prone_hold"]) >= PRONE_WARN_TIME:
			warn_lbl.visible = true
			warn_lbl.text = "憋不住要打喷嚏了!"
			warn_lbl.modulate = Color(1.0, 0.88, 0.25)
		else:
			warn_lbl.visible = false


func _eliminate(pid: int, spawn_scrap: bool = true) -> void:
	if not _meta.has(pid) or not bool(_meta[pid]["alive"]):
		return
	_meta[pid]["alive"] = false
	var tag := _meta[pid]["tag"] as Label3D
	if tag != null:
		tag.visible = false
	var warn_lbl := _meta[pid]["warn_lbl"] as Label3D
	if warn_lbl != null:
		warn_lbl.visible = false

	var actor := _actors.get(pid) as Node3D
	if actor != null:
		actor.visible = false

	if bool(_meta[pid]["is_local"]):
		_show_banner("你已被打成废铁！拖动鼠标自由视角围观队友吧！", Color("#ff6b5b"), 3.2)

	if spawn_scrap and _fx_root != null and _on_bridge_or_ground(_meta[pid]):
		var sx: float = float(_meta[pid]["x"])
		var sz: float = float(_meta[pid]["z"])
		var scrap := Node3D.new()
		scrap.position = Vector3(sx, 0.0, sz)
		_fx_root.add_child(scrap)
		var char_mat := _pbr_mat(Color(0.14, 0.13, 0.13), 0.85, 0.45)
		_box(scrap, Vector3(0.95, 0.28, 0.62), Vector3(0.0, 0.14, 0.0), char_mat)
		_cyl(scrap, 0.20, 0.24, 0.20, Vector3(0.24, 0.28, -0.1), char_mat, "", 12)
		var sign_lbl := Label3D.new()
		sign_lbl.text = "已报废"
		sign_lbl.font_size = 32
		sign_lbl.pixel_size = 0.0075
		sign_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sign_lbl.modulate = Color(1.0, 0.45, 0.2)
		sign_lbl.outline_modulate = Color.BLACK
		sign_lbl.outline_size = 9
		sign_lbl.position = Vector3(0.0, 0.72, 0.0)
		scrap.add_child(sign_lbl)
		_scraps.append(scrap)


func _escape(pid: int) -> void:
	if not _meta.has(pid) or bool(_meta[pid]["escaped"]):
		return
	_meta[pid]["escaped"] = true
	_meta[pid]["z"] = DOOR_Z + 1.0
	_spawn_burst(Vector3(float(_meta[pid]["x"]), 1.2, DOOR_Z + 1.0), Color(0.25, 1.0, 0.55), 18)
	if bool(_meta[pid]["is_local"]):
		_show_banner("极限逃生成功！转身隔着防弹玻璃围观门外惨状！", Color("#6effa8"), 3.2)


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
	_tracers.append({"node": line, "life": 0.15})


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
	var pids: Array = _meta.keys()
	pids.sort_custom(func(a, b):
		var ma: Dictionary = _meta[a]
		var mb: Dictionary = _meta[b]
		var ae: bool = bool(ma["escaped"])
		var be: bool = bool(mb["escaped"])
		if ae != be:
			return ae
		if ae and be:
			return float(ma["survival"]) < float(mb["survival"])
		if bool(ma["alive"]) != bool(mb["alive"]):
			return bool(ma["alive"])
		return float(ma["z"]) > float(mb["z"])
	)
	var out: Array = []
	var n: int = pids.size()
	for i in range(n):
		var pid = pids[i]
		var rank: int = i + 1
		_scores[pid] = maxi(1, n - rank + 1)
		out.append({"pid": pid, "rank": rank})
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