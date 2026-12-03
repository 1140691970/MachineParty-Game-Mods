extends Node3D

## 《装死躲加特林 · 夺宝折返跑》（play-dead-gatling）— 第三人称 48m 紧凑工业工厂往返夺宝关卡（单文件自包含）
##
## 玩法：
##   - 所有玩家以第三人称跟随自身视角出发，冲到尽头祭坛拿取目标物品，再携物返回起点区域即算胜利！
##   - 赛道上的激光束位置较高，去程无物品时需按住 [Ctrl] 下蹲躲避（被激光击中将退回起点）。
##   - 拿到物品后，回程将全程【免疫激光】！但途中需躲避 2 座巨型大摆锤与对手推搡：
##     · 被大摆锤击中：向后击退几步，手中物品掉落在身旁地面（其他玩家可直接捡起带回起点获胜），
##       同时触发【首道激光保护】：受击后迎面而来的第一道激光可自动免疫，随后失效。
##     · 持物被玩家累计推搡 5 次：物品脱手并飞回最初对面放置点（推人无粒子特效）。
##
## 操作（第三人称，以自身角色为中心）：
##   - [W/S/A/D] 沿视角前进/后退/左右移动，[鼠标移动] 或 [←/→] 旋转视角
##   - [Space] 跳跃
##   - [Ctrl] 按住下蹲躲避高位激光
##   - [鼠标左键 / E] 近身推人
##   - [F / 鼠标右键] 释放恶搞道具（延迟尖叫鸡 / 重油喷壶 / 马桶搋子钩 / 隐形弹射垫）
##
## 8–12 人动态扩容：<=8 人走 StandardMode，>8 人走 ExpandedMode。

signal round_finished(scores: Dictionary)

# ---------------------------------------------------------------------------
# 全局核心难度与空间参数（75s 第三人称紧凑往返夺宝）
# ---------------------------------------------------------------------------
const ROUND_TIME := 75.0
const TRACK_DEPTH := 48.0           # 紧凑 48m 纵深（2 座大摆锤距离）
const START_RETURN_Z := 5.0         # 起点交付/胜利区域 Z <= 5.0
const ZONE_A_END := 8.0             # 起跑段 Z: 0~8
const ZONE_B_END := 26.0            # 中段大摆锤区 Z: 8~26
const ZONE_C_END := 38.0            # 熔渣断桥深渊 Z: 26~38
const DOOR_Z := 46.0                # 终点防爆门框 Z=46
const ITEM_PEDESTAL_Z := 44.5       # 对面放置目标物品的祭坛 Z 坐标
const ITEM_PICKUP_RADIUS := 2.4     # 祭坛拾取半径
const DROPPED_PICKUP_RADIUS := 1.65 # 地面掉落物品拾取半径
const ITEM_DROP_SHOVES := 5         # 持物被推搡 5 次掉落并飞回对面

const BASE_RUN_SPEED := 5.5
const CARRY_RUN_SPEED := 4.85       # 持物略微减速，保留追击推搡博弈空间
const CROUCH_RUN_SPEED := 3.6       # 下蹲移动速度
const CARRY_CROUCH_SPEED := 3.2
const PLAYER_STAND_HEIGHT := 1.75
const PLAYER_CROUCH_HEIGHT := 0.80  # 下蹲碰撞高度，顺利钻过高位激光（min_y=0.95）
const JUMP_VELOCITY := 8.8
const GRAVITY := -22.0
const SLIDE_OIL := 7.2
const INVULN_DURATION := 1.5
const SHOVE_COOLDOWN := 0.85
const SHOVE_RANGE := 2.25
const SHOVE_FORCE := 9.2

const OBS_SPAWN_Z := 41.0           # 激光在祭坛前方生成（拿物品区域内不刷激光）
const OBS_DESPAWN_Z := 6.0          # 到达起点安全区前销毁
const OBS_INTERVAL_START := 4.80    # 初始激光间隔 (s)，避免高频重复下蹲
const OBS_INTERVAL_END := 3.30      # 后期最短激光间隔 (s)
const OBS_SPEED_START := 6.4        # 初始推进速度 (m/s)
const OBS_SPEED_END := 8.6          # 后期推进速度 (m/s)

const PENDULUM_PIVOT_Y := 6.65      # 大摆锤顶部悬挂轴高度
const PENDULUM_ARM_LEN := 5.45      # 摆杆长度
const PENDULUM_HIT_CD := 1.10       # 单次被大摆锤击中后的防连击冷却

const TP_CAM_DIST := 5.2            # 第三人称相机跟随距离
const TP_CAM_HEIGHT := 2.65         # 第三人称相机基础高度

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
var _obs_spawn_timer: float = 2.6
var _obs_seq: int = 0
var _airdrop_timer: float = 8.0

var _pendulums: Array = []
var _dropped_items: Array = []
var _drop_seq: int = 0
var _return_orbs: Array = []
var _pedestal_core: Node3D = null
var _start_beacon_mat: StandardMaterial3D = null
var _start_pad_mat: StandardMaterial3D = null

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

# 第三人称跟随相机（以每个玩家自身角色为中心）
var _cam: Camera3D = null
var _cam_yaw: float = 0.0           # 0 = 朝向 +Z（对面物品祭坛）
var _cam_pitch: float = -0.26       # 轻微俯视角色
var _shake_trauma: float = 0.0
var _lava_mat: ShaderMaterial = null

# HUD
var _timer_label: Label = null
var _hud_label: Label = null
var _shield_label: Label = null
var _carry_box: PanelContainer = null
var _carry_label: Label = null
var _carry_bar: ProgressBar = null
var _carry_fill_sb: StyleBoxFlat = null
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
		_cam_yaw -= mm.relative.x * 0.0024
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * 0.0020, deg_to_rad(-42.0), deg_to_rad(14.0))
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
	_cam.name = "ThirdPersonCamera"
	_cam.fov = 72.0
	_cam.near = 0.08
	_cam.current = true
	add_child(_cam)
	_cam.position = Vector3(0.0, 2.8, -2.5)


# ---------------------------------------------------------------------------
# 第三人称 HUD（官方 Terminal F4 复古工业风格）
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

	# 顶部中央粗体 Terminal F4 倒计时 + 目标进度行 + 激光护盾提示
	var top_box := VBoxContainer.new()
	top_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_box.offset_left = -300
	top_box.offset_right = 300
	top_box.offset_top = 12
	top_box.offset_bottom = 104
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

	_hud_label = Label.new()
	_hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_label.add_theme_font_size_override("font_size", 15)
	_hud_label.add_theme_color_override("font_color", Color("#e8dfd2"))
	_hud_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud_label.add_theme_constant_override("outline_size", 4)
	_hud_label.text = "目标：前往尽头拿物品 (42m)  |  已胜利 0/1"
	top_box.add_child(_hud_label)

	_shield_label = Label.new()
	_shield_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shield_label.add_theme_font_size_override("font_size", 14)
	_shield_label.add_theme_color_override("font_color", Color("#5ef2ff"))
	_shield_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_shield_label.add_theme_constant_override("outline_size", 4)
	_shield_label.visible = false
	_shield_label.text = "首道激光保护生效中（可免疫 1 次激光）"
	top_box.add_child(_shield_label)

	# 持物稳固度条（仅持物期间显示：免疫激光 + 被推搡 X/5 次）
	_carry_box = PanelContainer.new()
	_carry_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_carry_box.offset_left = -220
	_carry_box.offset_right = 220
	_carry_box.offset_top = -112
	_carry_box.offset_bottom = -70
	_carry_box.visible = false
	var cstyle := StyleBoxFlat.new()
	cstyle.bg_color = Color(0.06, 0.05, 0.03, 0.86)
	cstyle.border_color = Color(0.98, 0.78, 0.22, 0.90)
	cstyle.set_border_width_all(2)
	cstyle.set_corner_radius_all(0)
	cstyle.set_content_margin_all(5)
	_carry_box.add_theme_stylebox_override("panel", cstyle)
	root_ctrl.add_child(_carry_box)

	var carry_vbox := VBoxContainer.new()
	_carry_box.add_child(carry_vbox)

	_carry_label = Label.new()
	_carry_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_carry_label.add_theme_font_size_override("font_size", 13)
	_carry_label.add_theme_color_override("font_color", Color("#ffe082"))
	_carry_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_carry_label.add_theme_constant_override("outline_size", 3)
	_carry_label.text = "携物中（免疫激光）· 被推搡 0/5 次"
	carry_vbox.add_child(_carry_label)

	_carry_bar = ProgressBar.new()
	_carry_bar.custom_minimum_size = Vector2(0, 8)
	_carry_bar.show_percentage = false
	_carry_bar.value = 100.0
	_carry_fill_sb = StyleBoxFlat.new()
	_carry_fill_sb.bg_color = Color(0.98, 0.78, 0.18)
	_carry_fill_sb.set_corner_radius_all(0)
	_carry_bar.add_theme_stylebox_override("fill", _carry_fill_sb)
	var cbg_sb := StyleBoxFlat.new()
	cbg_sb.bg_color = Color(0.18, 0.12, 0.10)
	cbg_sb.set_corner_radius_all(0)
	_carry_bar.add_theme_stylebox_override("background", cbg_sb)
	carry_vbox.add_child(_carry_bar)

	# 事件横幅（直角工业底条）
	_alert_panel = PanelContainer.new()
	_alert_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_panel.offset_left = -300
	_alert_panel.offset_right = 300
	_alert_panel.offset_top = 104
	_alert_panel.offset_bottom = 140
	_alert_panel.visible = false
	var astyle := StyleBoxFlat.new()
	astyle.bg_color = Color(0.05, 0.04, 0.035, 0.86)
	astyle.border_color = Color(0.75, 0.52, 0.24, 0.80)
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

	# 右下角紧凑操作提示
	var tip_panel := PanelContainer.new()
	tip_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tip_panel.offset_left = -410
	tip_panel.offset_right = -16
	tip_panel.offset_top = -62
	tip_panel.offset_bottom = -14
	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = Color(0.04, 0.035, 0.03, 0.70)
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
# 关卡精细构建（起点交付区 + 2 座巨型大摆锤 + 熔岩断桥 + 对面夺宝祭坛）
# ---------------------------------------------------------------------------
func _clear_dynamic_fx() -> void:
	_gadgets.clear()
	_airdrops.clear()
	_tracers.clear()
	_obstacles.clear()
	_dropped_items.clear()
	_return_orbs.clear()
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
	_pedestal_core = null
	_start_beacon_mat = null
	_start_pad_mat = null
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
	var gold_strip_mat := _pbr_mat(Color(0.95, 0.76, 0.18), 0.38, 0.30, 0, 0.1, 1.0, Color(0.92, 0.68, 0.12), 1.1)

	# 1. 官方材质混凝土地面（26~38m 镂空熔岩深渊）
	_scene["ground_ab"] = _box(self, Vector3(half_w * 2.0, 0.7, ZONE_B_END), Vector3(0.0, -0.35, ZONE_B_END * 0.5), ground_mat, "Ground_AB")
	_scene["ground_d"] = _box(self, Vector3(half_w * 2.0, 0.7, TRACK_DEPTH - ZONE_C_END), Vector3(0.0, -0.35, (ZONE_C_END + TRACK_DEPTH) * 0.5), concrete_mat, "Ground_D")

	# 地面工业标线与断崖警示带
	var level_decor: Array = []
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.02, 0.32), Vector3(0.0, 0.012, START_RETURN_Z), hazard_mat))
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.03, 0.45), Vector3(0.0, 0.015, ZONE_B_END - 0.22), hazard_mat))
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.03, 0.45), Vector3(0.0, 0.015, ZONE_C_END + 0.22), hazard_mat))
	level_decor.append(_box(self, Vector3(half_w * 2.0, 0.02, 0.32), Vector3(0.0, 0.012, ITEM_PEDESTAL_Z - 3.0), gold_strip_mat))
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
	structure_nodes.append(_box(self, Vector3(half_w * 2.0 + 1.4, 7.2, 0.6), Vector3(0.0, 3.6, -0.4), wall_mat))
	structure_nodes.append(_box(self, Vector3(half_w * 2.0 + 1.4, 7.2, 0.6), Vector3(0.0, 3.6, TRACK_DEPTH + 0.4), wall_mat))
	structure_nodes.append(_box(self, Vector3(half_w * 2.0 + 1.4, 0.35, TRACK_DEPTH + 4.0), Vector3(0.0, 7.05, TRACK_DEPTH * 0.5), roof_mat))

	for z_step in range(4, 48, 8):
		var fz := float(z_step)
		for side in [-1.0, 1.0]:
			structure_nodes.append(_box(self, Vector3(0.55, 6.9, 0.55), Vector3(side * (half_w + 0.15), 3.45, fz), girder_mat))
		structure_nodes.append(_box(self, Vector3(half_w * 2.0 + 0.8, 0.48, 0.48), Vector3(0.0, 6.65, fz), girder_mat))
		if z_step == 12 or z_step == 20 or z_step == 36 or z_step == 44:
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

	_build_start_zone()
	_build_covers_and_props()
	_build_pendulums()
	_build_bridges_and_lava()
	_build_item_pedestal()


func _build_start_zone() -> void:
	var half_w: float = _layout["lane_half_width"]
	var nodes: Array = []

	_start_pad_mat = _pbr_mat(Color(0.14, 0.52, 0.34), 0.45, 0.25, 0, 0.1, 1.0, Color(0.12, 0.72, 0.42), 0.45)
	nodes.append(_box(self, Vector3(half_w * 1.92, 0.04, 4.4), Vector3(0.0, 0.02, 2.5), _start_pad_mat, "StartReturnPad"))

	var arch_mat := _pbr_mat(Color(0.18, 0.20, 0.22), 0.45, 0.82)
	for s in [-1.0, 1.0]:
		nodes.append(_box(self, Vector3(0.48, 4.1, 0.48), Vector3(s * (half_w - 0.35), 2.05, START_RETURN_Z), arch_mat))
	_start_beacon_mat = _pbr_mat(Color(0.22, 0.92, 0.52), 0.22, 0.15, 0, 0.1, 1.0, Color(0.18, 0.95, 0.50), 1.4)
	nodes.append(_box(self, Vector3(half_w * 1.92, 0.32, 0.38), Vector3(0.0, 3.95, START_RETURN_Z), _start_beacon_mat, "StartReturnBeacon"))

	var lbl := Label3D.new()
	lbl.text = "起点 · 携物返回此处胜利"
	lbl.font_size = 56
	lbl.pixel_size = 0.0085
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lbl.modulate = Color("#7affb4")
	lbl.outline_modulate = Color.BLACK
	lbl.outline_size = 14
	var font = _mp_opt(MP_FONT)
	if font is Font:
		lbl.font = font as Font
	lbl.position = Vector3(0.0, 4.55, START_RETURN_Z + 0.1)
	lbl.rotation_degrees.y = 0.0
	add_child(lbl)
	nodes.append(lbl)

	_scene["start_zone"] = nodes


func _build_pendulums() -> void:
	var half_w: float = _layout["lane_half_width"]
	var rod_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.18, 0.18, 0.20), 0.42, 0.85, Vector3(0.4, 0.4, 0.4))
	var head_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color(0.44, 0.22, 0.15), 0.46, 0.78, Vector3(0.35, 0.35, 0.35))
	var stripe_mat := _pbr_mat(Color(0.98, 0.56, 0.10), 0.32, 0.25, 0, 0.1, 1.0, Color(0.95, 0.42, 0.06), 1.4)
	var strip_floor_mat := _pbr_mat(Color(0.85, 0.42, 0.10), 0.55, 0.20, 0, 0.1, 1.0, Color(0.75, 0.32, 0.06), 0.55, 0.65)

	# 2 座巨型工业大摆锤：分布在中段机关区（13.5m, 21.5m）
	var zs := [13.5, 21.5]
	var speeds := [1.55, 1.85]
	var phases := [0.0, 2.2]
	var max_ang: float = deg_to_rad(52.0 if _mode == MODE_STANDARD else 62.0)
	var head_w: float = 1.90 if _mode == MODE_STANDARD else 2.25
	var head_h: float = 1.25
	var head_d: float = 0.85
	var decor_nodes: Array = []

	for i in range(zs.size()):
		var pz: float = float(zs[i])
		decor_nodes.append(_box(self, Vector3(half_w * 1.86, 0.025, 0.55), Vector3(0.0, 0.015, pz), strip_floor_mat))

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
			_box(pivot, Vector3(0.18, head_h * 0.82, head_d * 0.82), head_pos + Vector3(side * (head_w * 0.5 + 0.08), 0.0, 0.0), rod_mat)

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
	var half_w: float = _layout["lane_half_width"]

	var pad_count: int = _layout["airdrop_count"]
	var pad_mat := _pbr_mat(Color(0.88, 0.65, 0.20), 0.45, 0.35, 0, 0.1, 1.0, Color(0.85, 0.58, 0.14), 0.75, 0.88)
	var pads: Array = []
	for i in range(pad_count):
		var side := -1.0 if (i % 2) == 0 else 1.0
		var px: float = side * (half_w - 1.55)
		var pz: float = lerpf(9.5, 24.0, float(i) / float(maxi(1, pad_count - 1)))
		pads.append(_cyl(self, 0.85, 0.85, 0.03, Vector3(px, 0.02, pz), pad_mat, "", 20))
	_scene["airdrop_pads"] = pads

	var dummy_packed := _mp_load_char_scene()
	if dummy_packed != null:
		var decor_nodes: Array = []
		for i in range(4):
			var side := -1.0 if (i % 2) == 0 else 1.0
			var z: float = lerpf(9.5, 24.5, float(i) / 3.0)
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

	var lava_lights: Array = []
	for lz in [ZONE_B_END + 3.0, mid_z, ZONE_C_END - 3.0]:
		var ol := OmniLight3D.new()
		ol.position = Vector3(0.0, -1.6, lz)
		ol.light_color = Color(1.0, 0.36, 0.08)
		ol.light_energy = 3.2
		ol.omni_range = 14.0
		ol.shadow_enabled = false
		add_child(ol)
		lava_lights.append(ol)
	_scene["lava_lights"] = lava_lights

	var embers := CPUParticles3D.new()
	embers.position = Vector3(0.0, -3.0, mid_z)
	embers.amount = 48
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


func _build_item_pedestal() -> void:
	var half_w: float = _layout["lane_half_width"]
	var nodes: Array = []

	var frame_mat := _pbr_mat(Color(0.16, 0.16, 0.18), 0.45, 0.85)
	var dw_half: float = float(_layout["door_width"]) * 0.5
	for s in [-1.0, 1.0]:
		nodes.append(_box(self, Vector3(0.60, 4.2, 0.90), Vector3(s * (dw_half + 0.35), 2.1, DOOR_Z + 0.6), frame_mat))
	var top_light_mat := _pbr_mat(Color(1.0, 0.80, 0.18), 0.2, 0.15, 0, 0.1, 1.0, Color(1.0, 0.74, 0.14), 2.2)
	nodes.append(_box(self, Vector3(_layout["door_width"] + 1.2, 0.30, 0.42), Vector3(0.0, 4.05, DOOR_Z + 0.4), top_light_mat))

	var ped_mat := _pbr_mat(Color(0.22, 0.20, 0.18), 0.42, 0.82, 777, 0.15, 2.5)
	var ring_mat := _pbr_mat(Color(1.0, 0.78, 0.16), 0.25, 0.35, 0, 0.1, 1.0, Color(1.0, 0.72, 0.10), 1.8, 0.85)
	var beam_mat := _pbr_mat(Color(1.0, 0.82, 0.22), 0.1, 0.0, 0, 0.1, 1.0, Color(1.0, 0.76, 0.16), 2.4, 0.20)
	var core_mat := _pbr_mat(Color(1.0, 0.84, 0.18), 0.18, 0.65, 0, 0.1, 1.0, Color(1.0, 0.78, 0.12), 2.8)
	var trim_mat := _pbr_mat(Color(0.18, 0.95, 0.85), 0.20, 0.75, 0, 0.1, 1.0, Color(0.15, 0.92, 0.82), 2.0)

	nodes.append(_cyl(self, ITEM_PICKUP_RADIUS, ITEM_PICKUP_RADIUS, 0.04, Vector3(0.0, 0.02, ITEM_PEDESTAL_Z), ring_mat, "ItemPickupRing", 32))
	nodes.append(_box(self, Vector3(1.55, 0.46, 1.55), Vector3(0.0, 0.23, ITEM_PEDESTAL_Z), ped_mat, "ItemPedestalBase"))
	nodes.append(_cyl(self, 0.95, 1.05, 5.8, Vector3(0.0, 3.0, ITEM_PEDESTAL_Z), beam_mat, "ItemBeaconBeam", 20))

	_pedestal_core = Node3D.new()
	_pedestal_core.name = "PedestalObjectiveCore"
	_pedestal_core.position = Vector3(0.0, 1.48, ITEM_PEDESTAL_Z)
	add_child(_pedestal_core)
	_box(_pedestal_core, Vector3(0.62, 0.62, 0.62), Vector3.ZERO, core_mat)
	_box(_pedestal_core, Vector3(0.84, 0.14, 0.84), Vector3.ZERO, trim_mat)
	nodes.append(_pedestal_core)

	var ped_light := OmniLight3D.new()
	ped_light.position = Vector3(0.0, 2.2, ITEM_PEDESTAL_Z)
	ped_light.light_color = Color(1.0, 0.82, 0.25)
	ped_light.light_energy = 3.6
	ped_light.omni_range = 12.0
	ped_light.shadow_enabled = false
	add_child(ped_light)
	nodes.append(ped_light)

	var lbl := Label3D.new()
	lbl.text = "目标物品放置点 · 拾取后免疫激光"
	lbl.font_size = 54
	lbl.pixel_size = 0.0085
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color("#ffe066")
	lbl.outline_modulate = Color.BLACK
	lbl.outline_size = 14
	var font = _mp_opt(MP_FONT)
	if font is Font:
		lbl.font = font as Font
	lbl.position = Vector3(0.0, 3.15, ITEM_PEDESTAL_Z)
	add_child(lbl)
	nodes.append(lbl)

	var wall_pad_mat := _pbr_mat(Color(0.28, 0.24, 0.20), 0.55, 0.45)
	nodes.append(_box(self, Vector3(half_w * 2.0, 0.04, 3.2), Vector3(0.0, 0.02, ITEM_PEDESTAL_Z), wall_pad_mat))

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
	carry.name = "CarryObjectiveVisual"
	carry.position = Vector3(0.0, 2.02, 0.0)
	carry.visible = false
	var core_mat := _pbr_mat(Color(1.0, 0.84, 0.16), 0.20, 0.60, 0, 0.1, 1.0, Color(1.0, 0.76, 0.12), 2.5)
	var trim_mat := _pbr_mat(Color(0.20, 0.96, 0.85), 0.22, 0.70, 0, 0.1, 1.0, Color(0.16, 0.92, 0.80), 1.8)
	_box(carry, Vector3(0.42, 0.42, 0.42), Vector3.ZERO, core_mat)
	_box(carry, Vector3(0.58, 0.09, 0.58), Vector3.ZERO, trim_mat)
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

	_mode = _mode_for(roster.size())
	_layout = _layout_for(_mode)
	_build_level()

	_elapsed = 0.0
	_time_left = ROUND_TIME
	_ended = false
	_active = true
	_countdown = 2.8
	_lmb_shove_queued = false
	_obs_spawn_timer = 2.6
	_obs_seq = 0
	_drop_seq = 0
	_airdrop_timer = 6.0
	_shake_trauma = 0.0

	_cam_yaw = 0.0
	_cam_pitch = -0.26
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

		# 第三人称视角下所有玩家（含本地玩家自身）均完整显示角色模型与持物特效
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
			"escaped": false,
			"has_item": false,
			"shove_hits": 0,
			"laser_shield": 0,
			"laser_shield_obs_id": -1,
			"pendulum_cd": 0.0,
			"crouching": false,
			"oil_slide": 0.0,
			"oil_dir": Vector2(0.0, 1.0),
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
			"carry_node": carry_node,
			"is_local": is_local_player,
			"is_bot": _is_bot_peer(pid, is_local_player),
			"yaw": 0.0,
			"bot_target_bx": _nearest_bridge_x(float(pt["x"])),
			"bot_gadget_timer": randf_range(4.0, 11.0),
		}

	_spawn_airdrop_crates()
	_show_banner("按 Ctrl 蹲躲高位激光！拿物品后免疫激光，躲开大摆锤跑回起点获胜！", Color("#ffe082"), 3.8)


func player_disconnected(network_id: int) -> void:
	if _meta.has(network_id):
		var m: Dictionary = _meta[network_id]
		m["disconnected"] = true
		if bool(m.get("has_item", false)):
			_spawn_item_return_orb(Vector3(float(m["x"]), float(m["y"]) + 1.4, float(m["z"])))
			m["has_item"] = false
			m["shove_hits"] = 0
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
# 主物理帧循环与网络同步
# ---------------------------------------------------------------------------
func _read_local_input(delta: float) -> Dictionary:
	if Input.is_key_pressed(KEY_LEFT):
		_cam_yaw += delta * 2.2
	if Input.is_key_pressed(KEY_RIGHT):
		_cam_yaw -= delta * 2.2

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
	var fwd_vec := Vector2(sin(_cam_yaw), cos(_cam_yaw))
	var right_vec := Vector2(-cos(_cam_yaw), sin(_cam_yaw))
	var move_world := fwd_vec * local_in.y + right_vec * local_in.x

	var want_jump := Input.is_key_pressed(KEY_SPACE)
	var want_crouch := Input.is_key_pressed(KEY_CTRL)
	var want_shove := Input.is_key_pressed(KEY_E) or _lmb_shove_queued or (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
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


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_obstacle(obs_id: int, base_speed: float) -> void:
	if _is_server_sim:
		return
	_create_obstacle_visual(obs_id, base_speed)


@rpc("authority", "call_remote", "reliable")
func _rpc_drop_item(drop_id: int, dx: float, dz: float) -> void:
	if _is_server_sim:
		return
	_create_dropped_item_visual(drop_id, dx, dz, -1)


@rpc("authority", "call_remote", "reliable")
func _rpc_remove_dropped_item(drop_id: int) -> void:
	if _is_server_sim:
		return
	_remove_dropped_item_by_id(drop_id)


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
		if not (st_raw is Array) or (st_raw as Array).size() < 19:
			continue
		var st: Array = st_raw as Array
		var m: Dictionary = _meta[pid]
		var prev_respawns: int = int(m.get("respawns", 0))
		var prev_escaped: bool = bool(m.get("escaped", false))
		var prev_has_item: bool = bool(m.get("has_item", false))
		var prev_shove_hits: int = int(m.get("shove_hits", 0))
		var prev_shield: int = int(m.get("laser_shield", 0))
		var prev_pos := Vector3(float(m["x"]), float(m["y"]) + 1.4, float(m["z"]))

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
		m["crouching"] = bool(st[6])
		m["invuln"] = float(st[7])
		m["shove_cd"] = float(st[8])
		m["alive"] = bool(st[9])
		m["escaped"] = bool(st[10])
		m["respawns"] = int(st[11])
		m["gadget"] = str(st[12])
		m["grounded"] = bool(st[13])
		m["has_item"] = bool(st[16])
		m["shove_hits"] = int(st[17])
		m["laser_shield"] = int(st[18])

		var pendulum_hit_detected: bool = (int(m["laser_shield"]) > prev_shield)
		if prev_has_item and not bool(m["has_item"]) and not bool(m["escaped"]) and not pendulum_hit_detected:
			_spawn_item_return_orb(prev_pos)

		if not bool(m.get("is_local", false)):
			m["dir"] = Vector2(float(st[14]), float(st[15]))
		else:
			if int(m["respawns"]) > prev_respawns:
				_shake_trauma = maxf(_shake_trauma, 0.48)
				_cam_yaw = 0.0
				if prev_has_item:
					_show_banner("掉落熔岩深渊，退回起点且物品已飞回对面！", Color("#ff6b5b"), 2.5)
				else:
					_show_banner("被激光击中或掉落深渊，已退回起点！", Color("#ff6b5b"), 2.2)
			elif pendulum_hit_detected:
				_shake_trauma = maxf(_shake_trauma, 0.45)
				if prev_has_item and not bool(m["has_item"]):
					_show_banner("被大摆锤击退！物品掉落身旁，且获得 1 次激光免疫保护！", Color("#ff8a47"), 2.8)
				else:
					_show_banner("被大摆锤击退！获得 1 次首道激光免疫保护！", Color("#5ef2ff"), 2.4)
			elif prev_shield > 0 and int(m["laser_shield"]) == 0 and not bool(m["has_item"]) and not bool(m["escaped"]):
				_show_banner("保护生效：已免疫第一道激光！后续激光请按 Ctrl 下蹲躲避！", Color("#5ef2ff"), 2.4)
			elif prev_has_item and not bool(m["has_item"]) and not bool(m["escaped"]):
				_shake_trauma = maxf(_shake_trauma, 0.52)
				_show_banner("已被推搡5次！物品掉落并飞回对面放置点！", Color("#ff5a4a"), 2.8)
			elif not prev_has_item and bool(m["has_item"]):
				_spawn_burst(Vector3(float(m["x"]), 1.2, float(m["z"])), Color(1.0, 0.85, 0.2), 16)
				_show_banner("已拿到物品（回程免疫激光）！快躲开大摆锤跑回起点！", Color("#ffe066"), 2.8)
			elif bool(m["has_item"]) and int(m["shove_hits"]) > prev_shove_hits:
				_shake_trauma = maxf(_shake_trauma, 0.30)
				var hits: int = int(m["shove_hits"])
				_show_banner("被推搡！（%d/%d 次，满5次物品飞回对面）" % [hits, ITEM_DROP_SHOVES], Color("#ff9d47"), 1.8)
			if bool(m["escaped"]) and not prev_escaped:
				_show_banner("成功带回物品胜利（用时 %.1fs）！" % _elapsed, Color("#6effa8"), 3.4)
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
		var yaw: float = _cam_yaw if bool(m.get("is_local", false)) else float(m.get("yaw", 0.0))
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
			bool(m["escaped"]),
			int(m["respawns"]),
			str(m.get("gadget", "")),
			bool(m["grounded"]),
			d.x,
			d.y,
			bool(m.get("has_item", false)),
			int(m.get("shove_hits", 0)),
			int(m.get("laser_shield", 0)),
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
		for pid in _meta:
			_update_visual(pid, delta)
		_update_tp_camera(delta)
		return

	if not _is_server_sim:
		var loc_in: Dictionary = _read_local_input(delta)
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
				_rpc_client_input.rpc_id(1, move_v.x, move_v.y, _cam_yaw, flags)
		_step_pendulums(delta)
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
	_step_dropped_items(delta)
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
		_timer_label.add_theme_color_override("font_color", Color("#ff5544") if _time_left <= 15.0 else Color.WHITE)

	var local_m: Dictionary = {}
	for pid in _meta:
		if bool(_meta[pid]["is_local"]):
			local_m = _meta[pid]
			break

	var escaped_n := _escaped_count()
	var total_n := _meta.size()
	var local_z := float(local_m.get("z", 0.0))
	var local_has_item := bool(local_m.get("has_item", false))
	var local_escaped := bool(local_m.get("escaped", false))
	var local_hits := int(local_m.get("shove_hits", 0))
	var local_shield := int(local_m.get("laser_shield", 0))

	if _hud_label != null:
		if local_escaped:
			_hud_label.text = "已带回物品胜利！  |  已胜利 %d/%d" % [escaped_n, total_n]
			_hud_label.add_theme_color_override("font_color", Color("#7affb4"))
		elif local_has_item:
			var dist_start := maxf(0.0, local_z - START_RETURN_Z)
			_hud_label.text = "目标：携物返回起点（免疫激光·距起点 %.0fm） |  已胜利 %d/%d" % [dist_start, escaped_n, total_n]
			_hud_label.add_theme_color_override("font_color", Color("#ffe066"))
		else:
			var dist_item := maxf(0.0, ITEM_PEDESTAL_Z - local_z)
			_hud_label.text = "目标：跑到尽头拿物品 (距物品 %.0fm)  |  已胜利 %d/%d" % [dist_item, escaped_n, total_n]
			_hud_label.add_theme_color_override("font_color", Color("#e8dfd2"))

	if _shield_label != null:
		_shield_label.visible = (local_shield > 0) and not local_has_item and not local_escaped and bool(local_m.get("alive", false))

	if _start_beacon_mat != null:
		_start_beacon_mat.emission_energy_multiplier = 3.2 + sin(_elapsed * 7.0) * 0.8 if local_has_item else 1.2
	if _start_pad_mat != null:
		_start_pad_mat.emission_energy_multiplier = 1.25 if local_has_item else 0.35

	# 持物被推搡 5 次稳固度条
	if _carry_box != null and _carry_bar != null and _carry_label != null:
		_carry_box.visible = local_has_item and not local_escaped and bool(local_m.get("alive", false))
		if _carry_box.visible:
			var remain := maxi(0, ITEM_DROP_SHOVES - local_hits)
			_carry_bar.value = (float(remain) / float(ITEM_DROP_SHOVES)) * 100.0
			_carry_label.text = "携物中（免疫激光）· 被推搡 %d/%d 次（满5次飞回对面）" % [local_hits, ITEM_DROP_SHOVES]
			if _carry_fill_sb != null:
				if remain <= 1:
					_carry_fill_sb.bg_color = Color(1.0, 0.24, 0.18)
				elif remain <= 2:
					_carry_fill_sb.bg_color = Color(1.0, 0.56, 0.14)
				else:
					_carry_fill_sb.bg_color = Color(0.98, 0.78, 0.18)

	# 受击红闪 / 无敌微光全屏晕影
	if _danger_vignette != null:
		var target_col := Color(1.0, 0.10, 0.06, 0.0)
		if _shake_trauma > 0.12:
			target_col = Color(1.0, 0.12, 0.06, minf(0.32, _shake_trauma * 0.55))
		elif float(local_m.get("invuln", 0.0)) > 0.0:
			target_col = Color(0.95, 0.72, 0.25, 0.08)
		_danger_vignette.color = _danger_vignette.color.lerp(target_col, clampf(delta * 10.0, 0.0, 1.0))

	# 右下角简洁按键提示
	if not local_m.is_empty():
		var g: String = str(local_m.get("gadget", ""))
		if _gadget_label != null:
			var g_txt: String = str(GADGET_NAMES.get(g, "空"))
			var cd: float = float(local_m.get("shove_cd", 0.0))
			var kick_txt := "推人" if cd <= 0.0 else "推人 %.1fs" % cd
			_gadget_label.text = "[WASD] 移动  [SPACE] 跳  [CTRL] 蹲躲激光
[左键/E] %s  [F/右键] 道具：%s" % [kick_txt, g_txt]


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
# 机关系统：2 座高空巨型大摆锤 + 高位推进激光（需按 Ctrl 下蹲躲避；持物免疫）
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
	_obs_seq += 1
	_create_obstacle_visual(_obs_seq, base_speed)
	if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_spawn_obstacle.rpc(_obs_seq, base_speed)


func _create_obstacle_visual(obs_id: int, base_speed: float) -> void:
	if _fx_root == null:
		return
	var half_w: float = _layout["lane_half_width"]
	var root := Node3D.new()
	root.position = Vector3(0.0, 0.0, OBS_SPAWN_Z)
	_fx_root.add_child(root)

	# 高位激光束（y: 0.95 ~ 2.40m）：站立会命中，按 Ctrl 下蹲（身高 0.80m）可完美钻过
	if not _mat_cache.has("laser_core"):
		_mat_cache["laser_core"] = _pbr_mat(Color(1.0, 0.16, 0.10), 0.12, 0.0, 0, 0.1, 1.0, Color(1.0, 0.12, 0.06), 3.6)
	if not _mat_cache.has("laser_glow"):
		_mat_cache["laser_glow"] = _pbr_mat(Color(1.0, 0.36, 0.14), 0.20, 0.0, 0, 0.1, 1.0, Color(1.0, 0.24, 0.08), 2.2, 0.38)
	if not _mat_cache.has("laser_emitter"):
		_mat_cache["laser_emitter"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color(0.18, 0.17, 0.16), 0.45, 0.85, Vector3(0.4, 0.4, 0.4))

	var core_mat: Material = _mat_cache["laser_core"]
	var glow_mat: Material = _mat_cache["laser_glow"]
	var emit_mat: Material = _mat_cache["laser_emitter"]

	# 三道平行高位激光束 + 柔和光晕带，视觉高度清晰（底部距地约 1.0m）
	for ly in [1.08, 1.48, 1.88]:
		var beam := _cyl(root, 0.055, 0.055, half_w * 2.0, Vector3(0.0, ly, 0.0), core_mat, "", 10)
		beam.rotation_degrees.z = 90.0
	_box(root, Vector3(half_w * 2.0, 1.05, 0.20), Vector3(0.0, 1.48, 0.0), glow_mat)
	for sx in [-half_w + 0.14, half_w - 0.14]:
		_box(root, Vector3(0.28, 1.35, 0.34), Vector3(sx, 1.48, 0.0), emit_mat)

	_obstacles.append({
		"id": obs_id,
		"node": root,
		"type": "high_laser",
		"z": OBS_SPAWN_Z,
		"speed": base_speed,
		"min_y": 0.95,
		"max_y": 2.40,
		"half_z": 0.30,
	})


# ---------------------------------------------------------------------------
# 地面掉落物品系统（被大摆锤击中后掉落在身旁，其他玩家可直接捡起跑回起点胜利）
# ---------------------------------------------------------------------------
func _create_dropped_item_visual(drop_id: int, dx: float, dz: float, dropper_pid: int) -> void:
	if _fx_root == null:
		return
	var root := Node3D.new()
	root.name = "DroppedItem_%d" % drop_id
	root.position = Vector3(dx, 0.55, dz)
	_fx_root.add_child(root)

	var core_mat := _pbr_mat(Color(1.0, 0.84, 0.16), 0.18, 0.65, 0, 0.1, 1.0, Color(1.0, 0.76, 0.12), 3.0)
	var trim_mat := _pbr_mat(Color(0.20, 0.96, 0.85), 0.22, 0.70, 0, 0.1, 1.0, Color(0.16, 0.92, 0.80), 2.0)
	var ring_mat := _pbr_mat(Color(1.0, 0.82, 0.18), 0.25, 0.30, 0, 0.1, 1.0, Color(1.0, 0.74, 0.12), 1.8, 0.72)
	_box(root, Vector3(0.52, 0.52, 0.52), Vector3.ZERO, core_mat)
	_box(root, Vector3(0.72, 0.11, 0.72), Vector3.ZERO, trim_mat)
	_cyl(root, 1.15, 1.15, 0.03, Vector3(0.0, -0.52, 0.0), ring_mat, "", 24)

	var lbl := Label3D.new()
	lbl.text = "掉落物品 · 触碰拾取"
	lbl.font_size = 38
	lbl.pixel_size = 0.0085
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color("#ffe066")
	lbl.outline_modulate = Color.BLACK
	lbl.outline_size = 12
	var font = _mp_opt(MP_FONT)
	if font is Font:
		lbl.font = font as Font
	lbl.position = Vector3(0.0, 1.15, 0.0)
	root.add_child(lbl)

	_dropped_items.append({
		"id": drop_id,
		"node": root,
		"x": dx,
		"z": dz,
		"dropper_pid": dropper_pid,
		"lock_timer": 0.55,
	})


func _spawn_dropped_item_nearby(dropper_pid: int, px: float, pz: float) -> void:
	var half_w: float = _layout["lane_half_width"]
	var side_off: float = 1.35 if px <= 0.0 else -1.35
	var dx: float = clampf(px + side_off, -half_w + 1.0, half_w - 1.0)
	var dz: float = clampf(pz + randf_range(-0.6, 0.6), START_RETURN_Z + 1.2, ITEM_PEDESTAL_Z - 1.5)
	# 若在熔岩断桥段，吸附到最近主桥面上确保可拾取
	if dz >= ZONE_B_END and dz <= ZONE_C_END:
		dx = _nearest_bridge_x(dx)
	_drop_seq += 1
	_create_dropped_item_visual(_drop_seq, dx, dz, dropper_pid)
	if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_drop_item.rpc(_drop_seq, dx, dz)


func _remove_dropped_item_by_id(drop_id: int) -> void:
	for i in range(_dropped_items.size() - 1, -1, -1):
		if int(_dropped_items[i]["id"]) == drop_id:
			var n := _dropped_items[i]["node"] as Node3D
			if is_instance_valid(n):
				n.queue_free()
			_dropped_items.remove_at(i)
			break


func _step_dropped_items(delta: float) -> void:
	for item in _dropped_items:
		if float(item["lock_timer"]) > 0.0:
			item["lock_timer"] = maxf(0.0, float(item["lock_timer"]) - delta)


func _check_dropped_item_pickup(pid: int, m: Dictionary) -> void:
	if bool(m.get("has_item", false)) or bool(m.get("escaped", false)):
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	for i in range(_dropped_items.size() - 1, -1, -1):
		var item: Dictionary = _dropped_items[i]
		if int(item["dropper_pid"]) == pid and float(item["lock_timer"]) > 0.0:
			continue
		if Vector2(px - float(item["x"]), pz - float(item["z"])).length() <= DROPPED_PICKUP_RADIUS:
			var drop_id: int = int(item["id"])
			m["has_item"] = true
			m["shove_hits"] = 0
			m["laser_shield"] = 0
			m["laser_shield_obs_id"] = -1
			_remove_dropped_item_by_id(drop_id)
			if _is_server_sim and is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
				_rpc_remove_dropped_item.rpc(drop_id)
			_spawn_burst(Vector3(px, 1.2, pz), Color(1.0, 0.85, 0.2), 18)
			if bool(m["is_local"]):
				_show_banner("捡起掉落物品（免疫激光）！快跑回起点获胜！", Color("#ffe066"), 2.8)
			break


func _on_pendulum_hit(pid: int, m: Dictionary, p: Dictionary) -> void:
	m["pendulum_cd"] = PENDULUM_HIT_CD
	var pz: float = float(m["z"])
	var pend_z: float = float(p["z"])
	var had_item: bool = bool(m.get("has_item", false))

	# 向后倒退几步（若正在回程 -Z 则往 +Z 击退；若正在去程 +Z 则往 -Z 击退）
	var knock_z_dir: float = 1.0 if (had_item or pz >= pend_z) else -1.0
	var swing_dir: float = 1.0 if float(p.get("ang_vel", 0.0)) >= 0.0 else -1.0
	m["vz"] = knock_z_dir * 12.0
	m["vx"] = float(m["vx"]) + swing_dir * 4.5
	m["crouching"] = false

	# 触发首道激光免疫保护：被大摆锤打到后，紧接着的第一道激光可自动免疫，随后失效
	m["laser_shield"] = 1
	m["laser_shield_obs_id"] = -1

	if had_item:
		m["has_item"] = false
		m["shove_hits"] = 0
		_spawn_dropped_item_nearby(pid, float(m["x"]), pz)

	_spawn_burst(Vector3(float(m["x"]), float(m["y"]) + 1.1, pz), Color(1.0, 0.55, 0.16), 16)
	if bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.45)
		if had_item:
			_show_banner("被大摆锤击退！物品掉落身旁，且获得 1 次首道激光免疫保护！", Color("#ff8a47"), 2.8)
		else:
			_show_banner("被大摆锤击退！获得 1 次首道激光免疫保护！", Color("#5ef2ff"), 2.4)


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
		var p_h: float = PLAYER_CROUCH_HEIGHT if bool(m.get("crouching", false)) else PLAYER_STAND_HEIGHT
		var p_max_y: float = p_min_y + p_h

		# 1. 高空巨型大摆锤：击退几步 + 物品掉落身旁 + 赋予 1 次首道激光免疫
		if float(m.get("pendulum_cd", 0.0)) <= 0.0:
			for p in _pendulums:
				if absf(pz - float(p["z"])) <= float(p["half_z"]) + player_r:
					var hx: float = float(p["hx"])
					var hy: float = float(p["hy"])
					var h_min_y: float = hy - float(p["half_h"])
					var h_max_y: float = hy + float(p["half_h"])
					if absf(px - hx) <= float(p["half_w"]) + player_r * 0.75:
						if p_max_y > h_min_y and p_min_y < h_max_y:
							_on_pendulum_hit(pid, m, p)
							break

		# 2. 高位推进激光：持物者全程免疫！无物品者站立命中会退回起点（但首道激光保护可抵挡 1 次）
		if bool(m.get("has_item", false)):
			continue
		for obs in _obstacles:
			var oz: float = float(obs["z"])
			if absf(pz - oz) > float(obs["half_z"]) + player_r:
				continue
			if p_max_y <= float(obs["min_y"]) or p_min_y >= float(obs["max_y"]):
				continue
			if px + player_r > -half_w and px - player_r < half_w:
				var obs_id: int = int(obs["id"])
				if int(m.get("laser_shield_obs_id", -1)) == obs_id:
					continue
				if int(m.get("laser_shield", 0)) > 0:
					m["laser_shield"] = 0
					m["laser_shield_obs_id"] = obs_id
					_spawn_burst(Vector3(px, p_min_y + 1.1, pz), Color(0.25, 0.92, 1.0), 14)
					if bool(m["is_local"]):
						_show_banner("保护生效：已免疫第一道激光！后续激光请按 Ctrl 下蹲躲避！", Color("#5ef2ff"), 2.4)
					continue
				_respawn_at_start(pid, "被激光击中")
				break


# ---------------------------------------------------------------------------
# 玩家移动、跳跃、下蹲、夺宝拾取、返程胜利与推搡（无推人粒子）
# ---------------------------------------------------------------------------
func _step_players(delta: float) -> void:
	var half_w: float = _layout["lane_half_width"]

	for pid in _meta:
		var m: Dictionary = _meta[pid]
		if not bool(m["alive"]):
			continue

		m["shove_cd"] = maxf(0.0, float(m["shove_cd"]) - delta)
		m["invuln"] = maxf(0.0, float(m["invuln"]) - delta)
		m["pendulum_cd"] = maxf(0.0, float(m.get("pendulum_cd", 0.0)) - delta)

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

		# 已完成夺宝胜利后可在起点安全区自由观战
		if bool(m["escaped"]):
			m["crouching"] = false
			m["z"] = clampf(float(m["z"]) + move_world.y * 3.5 * delta, 0.6, START_RETURN_Z - 0.3)
			m["x"] = clampf(float(m["x"]) + move_world.x * 3.5 * delta, -half_w + 0.7, half_w - 0.7)
			m["dir"] = move_world
			_update_visual(pid, delta)
			continue

		if want_shove and float(m["shove_cd"]) <= 0.0:
			_do_shove(pid, m)
		if want_gadget and not str(m.get("gadget", "")).is_empty():
			_use_gadget(pid, m)

		# 空格跳跃 / Ctrl 按住下蹲
		if want_jump and bool(m["grounded"]):
			m["vy"] = JUMP_VELOCITY
			m["grounded"] = false
			m["crouching"] = false
		else:
			m["crouching"] = want_crouch and bool(m["grounded"])

		m["dir"] = move_world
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
		m["vx"] = lerpf(float(m["vx"]), 0.0, delta * 5.8)
		m["vz"] = lerpf(float(m["vz"]), 0.0, delta * 5.8)

		m["x"] = clampf(float(m["x"]) + dx, -half_w + 0.55, half_w - 0.55)
		m["z"] = clampf(float(m["z"]) + dz, 0.5, TRACK_DEPTH - 0.7)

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
				_respawn_at_start(pid, "掉落熔岩深渊")
				continue

		_check_airdrop_pickup(m)
		_check_dropped_item_pickup(pid, m)
		_check_item_pickup(pid, m)
		_check_start_delivery(pid, m)

		_update_visual(pid, delta)

	_update_tp_camera(delta)


func _check_item_pickup(_pid: int, m: Dictionary) -> void:
	if bool(m.get("has_item", false)) or bool(m.get("escaped", false)):
		return
	var dist := Vector2(float(m["x"]), float(m["z"]) - ITEM_PEDESTAL_Z).length()
	if dist <= ITEM_PICKUP_RADIUS:
		m["has_item"] = true
		m["shove_hits"] = 0
		m["laser_shield"] = 0
		m["laser_shield_obs_id"] = -1
		_spawn_burst(Vector3(0.0, 1.4, ITEM_PEDESTAL_Z), Color(1.0, 0.85, 0.18), 20)
		if bool(m["is_local"]):
			_show_banner("已拿到物品（回程免疫激光）！躲开大摆锤与推搡跑回起点！", Color("#ffe066"), 2.8)


func _check_start_delivery(pid: int, m: Dictionary) -> void:
	if not bool(m.get("has_item", false)) or bool(m.get("escaped", false)):
		return
	if float(m["z"]) <= START_RETURN_Z:
		_complete_delivery(pid)


func _bot_think(pid: int, m: Dictionary, delta: float) -> Dictionary:
	var x: float = float(m["x"])
	var z: float = float(m["z"])
	var has_item: bool = bool(m.get("has_item", false))
	var dir := Vector2(0.0, -1.0 if has_item else 1.0)
	var want_jump := false
	var want_crouch := false

	# 1. 无物品时优先检查附近是否有大摆锤打落的地面物品可直接捡起
	var chasing_drop := false
	if not has_item and not _dropped_items.is_empty():
		var best_d := 14.0
		var best_pos := Vector2.ZERO
		for item in _dropped_items:
			if int(item["dropper_pid"]) == pid and float(item["lock_timer"]) > 0.0:
				continue
			var d := Vector2(float(item["x"]) - x, float(item["z"]) - z).length()
			if d < best_d:
				best_d = d
				best_pos = Vector2(float(item["x"]), float(item["z"]))
				chasing_drop = true
		if chasing_drop and (z < ZONE_B_END - 1.0 or z > ZONE_C_END + 1.0):
			dir = (best_pos - Vector2(x, z)).normalized()

	# 2. 常规目标点对齐（去程对准对面物品祭坛，回程对准起点）
	if not chasing_drop:
		if not has_item:
			if z >= 22.0 and z <= ZONE_C_END + 1.0:
				var bx: float = float(m.get("bot_target_bx", 0.0))
				if absf(x - bx) > 0.35:
					dir.x = clampf((bx - x) * 1.9, -1.0, 1.0)
			elif z >= 39.5:
				if absf(x) > 0.6:
					dir.x = clampf(-x * 1.8, -1.0, 1.0)
		else:
			if z >= ZONE_B_END - 1.5 and z <= 41.5:
				var bx_ret: float = float(m.get("bot_target_bx", 0.0))
				if absf(x - bx_ret) > 0.35:
					dir.x = clampf((bx_ret - x) * 1.9, -1.0, 1.0)
			elif z < ZONE_B_END - 1.5:
				var sx: float = float(m.get("spawn_x", 0.0))
				if absf(x - sx) > 0.8:
					dir.x = clampf((sx - x) * 0.7, -0.6, 0.6)

	# 3. 无物品时下蹲躲避迎面高位激光（持物者免疫激光，直接全速回程）
	if not has_item:
		for obs in _obstacles:
			var dz: float = float(obs["z"]) - z
			if dz >= -0.45 and dz <= 3.6 and bool(m["grounded"]):
				want_crouch = true
				break

	# 4. 躲避 2 座巨型大摆锤（预测 0.25s 后锤头位置）
	var half_w: float = _layout["lane_half_width"]
	for p in _pendulums:
		var pdz: float = float(p["z"]) - z
		var approaching := (not has_item and pdz > -0.5 and pdz < 4.4) or (has_item and pdz < 0.5 and pdz > -4.4)
		if approaching:
			var pred_ang: float = sin((_elapsed + 0.25) * float(p["speed"]) + float(p["phase"])) * float(p["max_angle"])
			var pred_hx: float = sin(pred_ang) * float(p["arm_len"])
			var pred_hy: float = PENDULUM_PIVOT_Y - cos(pred_ang) * float(p["arm_len"])
			if pred_hy < 2.25 and absf(x - pred_hx) < float(p["half_w"]) + 1.05:
				var evade_side := 1.0 if (x >= pred_hx and pred_hx < half_w - 2.0) or (pred_hx <= -half_w + 2.0) else -1.0
				dir.x = clampf(evade_side * 1.0, -1.0, 1.0)
				break

	# 5. 道具使用
	m["bot_gadget_timer"] = float(m["bot_gadget_timer"]) - delta
	var want_gadget := false
	if float(m["bot_gadget_timer"]) <= 0.0 and z > 10.0 and not str(m.get("gadget", "")).is_empty():
		want_gadget = true

	# 6. 推搡策略：遇到持物对手积极追击推搡
	var want_shove := false
	if float(m["shove_cd"]) <= 0.0:
		for opid in _meta:
			if opid == pid:
				continue
			var om: Dictionary = _meta[opid]
			if not bool(om["alive"]) or bool(om["escaped"]) or float(om.get("invuln", 0.0)) > 0.0:
				continue
			var d_vec := Vector2(float(om["x"]) - x, float(om["z"]) - z)
			var dist := d_vec.length()
			var opp_carry := bool(om.get("has_item", false))
			if opp_carry and dist <= SHOVE_RANGE - 0.1:
				if randf() < 0.45:
					want_shove = true
					break
			elif not has_item and not chasing_drop and opp_carry and dist < 4.2 and (z < ZONE_B_END - 1.5 or z > ZONE_C_END + 1.5):
				dir = d_vec.normalized()
			elif dist <= 1.75 and randf() < 0.035:
				want_shove = true
				break

	return {"dir": dir.limit_length(1.0), "jump": want_jump, "crouch": want_crouch, "shove": want_shove, "gadget": want_gadget}


func _respawn_at_start(pid: int, reason_msg: String = "被激光击中") -> void:
	if not _meta.has(pid):
		return
	var m: Dictionary = _meta[pid]
	if not bool(m["alive"]) or bool(m["escaped"]):
		return

	var prev_pos := Vector3(float(m["x"]), maxf(0.4, float(m["y"]) + 0.8), float(m["z"]))
	var had_item: bool = bool(m.get("has_item", false))
	_spawn_burst(prev_pos, Color(1.0, 0.35, 0.12), 20)
	if had_item:
		m["has_item"] = false
		m["shove_hits"] = 0
		_spawn_item_return_orb(prev_pos + Vector3(0.0, 0.6, 0.0))

	m["x"] = float(m["spawn_x"])
	m["z"] = float(m["spawn_z"])
	m["y"] = 0.0
	m["vx"] = 0.0
	m["vz"] = 0.0
	m["vy"] = 0.0
	m["grounded"] = true
	m["crouching"] = false
	m["oil_slide"] = 0.0
	m["laser_shield"] = 0
	m["laser_shield_obs_id"] = -1
	m["pendulum_cd"] = 0.0
	m["invuln"] = INVULN_DURATION
	m["respawns"] = int(m["respawns"]) + 1
	_spawn_burst(Vector3(float(m["x"]), 0.9, float(m["z"])), Color(0.25, 0.85, 1.0), 12)

	_update_visual(pid, 0.016)
	if bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.48)
		_cam_yaw = 0.0
		var full_msg := "%s，退回起点且物品已飞回对面！" % reason_msg if had_item else "%s，已退回起点！" % reason_msg
		_show_banner(full_msg, Color("#ff6b5b"), 2.4)
		_update_tp_camera(0.016)


func _do_shove(pid: int, m: Dictionary) -> void:
	m["shove_cd"] = SHOVE_COOLDOWN
	var sx: float = float(m["x"])
	var sz: float = float(m["z"])
	var is_human: bool = bool(m["is_local"]) or not bool(m.get("is_bot", false))
	var yaw: float = _cam_yaw if bool(m["is_local"]) else float(m.get("yaw", 0.0))
	var aim_dir: Vector2 = Vector2(sin(yaw), cos(yaw)) if is_human else m.get("dir", Vector2(0.0, 1.0))
	if aim_dir.length_squared() < 0.05:
		aim_dir = Vector2(0.0, 1.0)
	aim_dir = aim_dir.normalized()

	var hit_any := false
	var attacker_feedback := ""
	var attacker_tint := Color("#ffe2b8")

	for opid in _meta:
		if opid == pid:
			continue
		var om: Dictionary = _meta[opid]
		if not bool(om["alive"]) or bool(om["escaped"]) or float(om.get("invuln", 0.0)) > 0.0:
			continue
		var delta_p := Vector2(float(om["x"]) - sx, float(om["z"]) - sz)
		var dist := delta_p.length()
		if dist <= SHOVE_RANGE:
			var push := delta_p.normalized() if dist > 0.1 else aim_dir
			if is_human and dist > 1.1 and push.dot(aim_dir) < -0.15:
				continue
			om["vx"] = float(om["vx"]) + push.x * SHOVE_FORCE
			om["vz"] = float(om["vz"]) + push.y * SHOVE_FORCE
			hit_any = true

			# 核心规则：持物者被推搡累计 5 次，物品掉落并飞回最初对面放置点（推人时不产生粒子特效）
			if bool(om.get("has_item", false)):
				var hits: int = int(om.get("shove_hits", 0)) + 1
				om["shove_hits"] = hits
				if hits >= ITEM_DROP_SHOVES:
					om["has_item"] = false
					om["shove_hits"] = 0
					_spawn_item_return_orb(Vector3(float(om["x"]), float(om["y"]) + 1.5, float(om["z"])))
					if bool(om["is_local"]):
						_shake_trauma = maxf(_shake_trauma, 0.55)
						_show_banner("已被推搡5次！物品掉落并飞回对面放置点！", Color("#ff5a4a"), 2.8)
					attacker_feedback = "成功打落对手物品！物品已飞回对面！"
					attacker_tint = Color("#6effa8")
				else:
					if bool(om["is_local"]):
						_shake_trauma = maxf(_shake_trauma, 0.32)
						_show_banner("被推搡！（%d/%d 次，满5次物品飞回对面）" % [hits, ITEM_DROP_SHOVES], Color("#ff9d47"), 1.8)
					if attacker_feedback.is_empty():
						attacker_feedback = "推中持物者！（%d/%d 次）" % [hits, ITEM_DROP_SHOVES]
						attacker_tint = Color("#ffe066")
			else:
				if bool(om["is_local"]):
					_shake_trauma = maxf(_shake_trauma, 0.20)

	if hit_any and bool(m["is_local"]):
		_shake_trauma = maxf(_shake_trauma, 0.22)
		if not attacker_feedback.is_empty():
			_show_banner(attacker_feedback, attacker_tint, 1.8)


func _use_gadget(pid: int, m: Dictionary) -> void:
	var gtype: String = str(m.get("gadget", ""))
	m["gadget"] = ""
	if _fx_root == null:
		return
	var px: float = float(m["x"])
	var pz: float = float(m["z"])
	var is_human: bool = bool(m["is_local"]) or not bool(m.get("is_bot", false))
	var yaw: float = _cam_yaw if bool(m["is_local"]) else float(m.get("yaw", 0.0))
	var aim_dir: Vector2 = Vector2(sin(yaw), cos(yaw)) if is_human else m.get("dir", Vector2(0.0, 1.0))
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
			if not bool(om["alive"]) or bool(om["escaped"]):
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
				if bool(m["alive"]) and not bool(m["escaped"]):
					if absf(float(m["x"]) - gx) < 0.85 and absf(float(m["z"]) - gz) < 0.85 and float(m["y"]) <= 0.6:
						m["crouching"] = false
						m["vy"] = 10.5
						m["grounded"] = false
						m["vz"] = -7.5 if bool(m.get("has_item", false)) else 7.5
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
# 第三人称跟随相机（以本地玩家自身为中心）& 全员第三人称姿态更新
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

	var half_w: float = _layout["lane_half_width"]
	var px := float(local_m["x"])
	var py := float(local_m.get("y", 0.0))
	var pz := float(local_m["z"])
	var is_crouching := bool(local_m.get("crouching", false))

	var look_y := py + (0.95 if is_crouching else 1.42)
	var focus := Vector3(px, look_y, pz)

	# 沿 _cam_yaw 反方向拉出第三人称相机，带轻微俯仰角与防穿墙夹紧
	var horiz_dist: float = TP_CAM_DIST * cos(_cam_pitch)
	var vert_off: float = TP_CAM_HEIGHT - sin(_cam_pitch) * TP_CAM_DIST * 0.72
	var fwd := Vector3(sin(_cam_yaw), 0.0, cos(_cam_yaw))
	var desired := Vector3(
		px - fwd.x * horiz_dist,
		py + vert_off,
		pz - fwd.z * horiz_dist
	)
	desired.x = clampf(desired.x, -half_w + 0.55, half_w - 0.55)
	desired.y = clampf(desired.y, 1.05, 6.25)
	desired.z = clampf(desired.z, 0.25, TRACK_DEPTH - 0.25)

	_shake_trauma = maxf(0.0, _shake_trauma - delta * 1.45)
	var shake := Vector3.ZERO
	if _shake_trauma > 0.0:
		var mag := _shake_trauma * _shake_trauma * 0.36
		shake = Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)

	_cam.position = _cam.position.lerp(desired, clampf(delta * 14.0, 0.0, 1.0)) + shake
	if _cam.position.distance_to(focus) > 0.15:
		_cam.look_at(focus, Vector3.UP)


func _update_visual(pid: int, delta: float) -> void:
	if not (_actors.get(pid) is Node3D):
		return
	var m: Dictionary = _meta[pid]
	var actor := _actors[pid] as Node3D
	actor.position = Vector3(float(m["x"]), float(m["y"]), float(m["z"]))

	var is_crouching := bool(m.get("crouching", false))
	var is_invuln := float(m["invuln"]) > 0.0
	var has_item := bool(m.get("has_item", false))
	var shove_hits := int(m.get("shove_hits", 0))
	var has_shield := int(m.get("laser_shield", 0)) > 0
	var visual := m["visual"] as Node3D
	if visual != null:
		visual.visible = (int(floor(_elapsed * 16.0)) % 2) == 0 if is_invuln else true

		var target_scale_y: float = 0.56 if is_crouching else 1.0
		var target_pitch: float = deg_to_rad(14.0) if is_crouching else 0.0
		visual.scale.y = lerpf(visual.scale.y, target_scale_y, clampf(delta * 16.0, 0.0, 1.0))
		visual.rotation.x = lerp_angle(visual.rotation.x, target_pitch, clampf(delta * 16.0, 0.0, 1.0))
		visual.position.y = 0.0
		visual.position.x = 0.0

		var dir: Vector2 = m.get("dir", Vector2.ZERO)
		if dir.length_squared() > 0.01:
			var yaw := atan2(dir.x, dir.y)
			visual.rotation.y = lerp_angle(visual.rotation.y, yaw, clampf(delta * 12.0, 0.0, 1.0))
		elif bool(m.get("is_local", false)):
			visual.rotation.y = lerp_angle(visual.rotation.y, _cam_yaw, clampf(delta * 8.0, 0.0, 1.0))

		var ap = m.get("anim", null)
		if ap is AnimationPlayer and is_instance_valid(ap):
			var player_ap := ap as AnimationPlayer
			var want_run := (dir.length_squared() > 0.02 and bool(m["grounded"]))
			var target_anim := &"mp_mod/run" if (want_run and player_ap.has_animation(&"mp_mod/run")) else &"mp_mod/idle"
			if player_ap.has_animation(target_anim) and player_ap.current_animation != target_anim:
				player_ap.play(target_anim)

	var carry_node := m.get("carry_node", null) as Node3D
	if carry_node != null:
		carry_node.visible = has_item and not bool(m["escaped"])
		if carry_node.visible:
			carry_node.position.y = (1.28 if is_crouching else 2.02) + sin(_elapsed * 5.0 + float(pid)) * 0.08
			carry_node.rotation.y += delta * (2.8 + float(shove_hits) * 1.2)

	var tag := m["tag"] as Label3D
	if tag != null:
		tag.position.y = 1.35 if is_crouching else 2.15

	var warn_lbl := m["warn_lbl"] as Label3D
	if warn_lbl != null:
		warn_lbl.position.y = 1.75 if is_crouching else 2.58
		if is_invuln:
			warn_lbl.visible = true
			warn_lbl.text = "无敌保护"
			warn_lbl.modulate = Color(0.35, 0.90, 1.0)
		elif has_item and not bool(m["escaped"]):
			warn_lbl.visible = true
			warn_lbl.text = "携物(免激光) 被推 %d/%d" % [shove_hits, ITEM_DROP_SHOVES]
			if shove_hits >= 4:
				warn_lbl.modulate = Color(1.0, 0.28, 0.20)
			elif shove_hits >= 2:
				warn_lbl.modulate = Color(1.0, 0.65, 0.18)
			else:
				warn_lbl.modulate = Color(1.0, 0.88, 0.25)
		elif has_shield and not bool(m["escaped"]):
			warn_lbl.visible = true
			warn_lbl.text = "免疫1道激光"
			warn_lbl.modulate = Color(0.36, 0.95, 1.0)
		elif bool(m["escaped"]):
			warn_lbl.visible = true
			warn_lbl.text = "已胜利"
			warn_lbl.modulate = Color(0.45, 1.0, 0.65)
		else:
			warn_lbl.visible = false


func _complete_delivery(pid: int) -> void:
	if not _meta.has(pid) or bool(_meta[pid]["escaped"]):
		return
	var m: Dictionary = _meta[pid]
	m["escaped"] = true
	m["has_item"] = false
	m["shove_hits"] = 0
	m["laser_shield"] = 0
	m["laser_shield_obs_id"] = -1
	m["crouching"] = false
	m["finish_time"] = _elapsed
	m["z"] = clampf(float(m["z"]), 1.2, START_RETURN_Z - 0.5)
	m["y"] = 0.0
	m["vy"] = 0.0
	m["grounded"] = true
	_spawn_burst(Vector3(float(m["x"]), 1.2, float(m["z"])), Color(0.25, 1.0, 0.55), 24)
	if bool(m["is_local"]):
		_show_banner("成功带回物品胜利（用时 %.1fs）！" % _elapsed, Color("#6effa8"), 3.5)


# ---------------------------------------------------------------------------
# 特效系统（含掉落物品悬浮旋转 & 物品飞回对面祭坛抛物线动画）
# ---------------------------------------------------------------------------
func _spawn_item_return_orb(from_pos: Vector3) -> void:
	if _fx_root == null:
		return
	var orb := Node3D.new()
	orb.position = from_pos
	var core_mat := _pbr_mat(Color(1.0, 0.84, 0.16), 0.18, 0.65, 0, 0.1, 1.0, Color(1.0, 0.72, 0.10), 3.0)
	_box(orb, Vector3(0.48, 0.48, 0.48), Vector3.ZERO, core_mat)
	_fx_root.add_child(orb)
	_return_orbs.append({
		"node": orb,
		"from": from_pos,
		"to": Vector3(0.0, 1.48, ITEM_PEDESTAL_Z),
		"t": 0.0,
		"dur": 0.95,
	})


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
	if is_instance_valid(_pedestal_core):
		_pedestal_core.rotation.y += delta * 2.2
		_pedestal_core.position.y = 1.48 + sin(_elapsed * 3.0) * 0.14

	for item in _dropped_items:
		var dn := item["node"] as Node3D
		if is_instance_valid(dn):
			dn.rotation.y += delta * 2.8
			dn.position.y = 0.58 + sin(_elapsed * 4.0 + float(item["id"])) * 0.10

	for i in range(_return_orbs.size() - 1, -1, -1):
		var item: Dictionary = _return_orbs[i]
		item["t"] = float(item["t"]) + delta
		var frac: float = clampf(float(item["t"]) / float(item["dur"]), 0.0, 1.0)
		var node := item["node"] as Node3D
		if is_instance_valid(node):
			var p_from: Vector3 = item["from"]
			var p_to: Vector3 = item["to"]
			var pos := p_from.lerp(p_to, frac)
			pos.y += sin(frac * PI) * 4.2
			node.position = pos
			node.rotation.y += delta * 11.0
			node.rotation.x += delta * 7.0
		if frac >= 1.0:
			_spawn_burst(Vector3(0.0, 1.48, ITEM_PEDESTAL_Z), Color(1.0, 0.82, 0.20), 14)
			if is_instance_valid(node):
				node.queue_free()
			_return_orbs.remove_at(i)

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
# 结算（按胜利时间 -> 携物回程进度 -> 去程距离排名）
# ---------------------------------------------------------------------------
func _progress_score(m: Dictionary) -> float:
	var z: float = clampf(float(m.get("z", 0.0)), 0.0, ITEM_PEDESTAL_Z)
	if bool(m.get("has_item", false)):
		return ITEM_PEDESTAL_Z + (ITEM_PEDESTAL_Z - z)
	return z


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
				bool(ma["escaped"]) == bool(mb["escaped"])
				and bool(ma["alive"]) == bool(mb["alive"])
				and (
					(bool(ma["escaped"]) and absf(float(ma["finish_time"]) - float(mb["finish_time"])) < 0.05)
					or (not bool(ma["escaped"]) and absf(_progress_score(ma) - _progress_score(mb)) < 0.05)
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