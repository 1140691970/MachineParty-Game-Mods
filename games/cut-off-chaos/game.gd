extends Node3D

## 《别车大乱斗 / Cut-Off Chaos》（暴力摩托主题 · 暗黑写实工业风多人小游戏）
## 支持最多 12 人联机 + 拟人化 AI Bot 补位，严格基于 Godot 4.5 强类型 GDScript。
## 核心玩法：
##   - 1200m 长 × 20m 宽三段式工业高架直道（沿 -Z 方向）：起步抢道段 / 危险施工段（动态叉车+跳台）/ 终局冲刺段
##   - 强制加载《机械狂欢》官方角色模型（main character2.glb + 官方服装/帽子/眼镜）骑乘废土重机车
##   - CharacterBody3D 街机底盘 + 水平 CapsuleShape3D + 独立 VisualPivot 压弯与飞跃表现（无 VehicleBody3D）
##   - 以战养速：尾流吸气 + 主动侧撞别车（可把对手别进路障触发地形杀）+ 挥拳命中返加速 + 拼拳弹开
##   - 工业补给箱（按排名动态权重）：香蕉皮 / 重型扳手 / 过载氮气 / 电磁脉冲 + 地面加速带 + Bot 性格分化

signal round_finished(scores: Dictionary)

# ===========================================================================
# 核心可调手感与关卡参数（便于后续快速微调）
# ===========================================================================
# --- 赛道尺寸 ---
const TRACK_LENGTH := 1200.0
const TRACK_WIDTH := 20.0
const TRACK_HALF_W := 10.0
const FINISH_Z := -1200.0
const LANE_CENTERS: Array[float] = [-7.6, -3.8, 0.0, 3.8, 7.6]

# --- 比赛计时 ---
const COUNTDOWN_TIME := 3.0
const ROUND_TIME := 90.0
const POST_FIRST_FINISH_GRACE := 15.0

# --- 摩托操控参数（CharacterBody3D 街机手感） ---
const MAX_FORWARD_SPEED := 30.0
const ACCEL_RATE := 16.5
const BRAKE_DECEL := 28.0
const COAST_DECEL := 6.5
const LATERAL_SPEED_FAST := 9.5
const LATERAL_SPEED_SLOW := 4.0
const SPEED_FOR_FULL_LAT := 12.0
const BIKE_MAX_LEAN_RAD := 0.34

# --- 障碍物随机生成参数 ---
const OBSTACLE_SAFE_START := 35.0
const OBSTACLE_SAFE_END := 1175.0
const OBSTACLE_ROW_MIN_GAP := 18.0
const OBSTACLE_ROW_MAX_GAP := 28.0
const OBSTACLE_MIN_PER_ROW := 1
const OBSTACLE_MAX_PER_ROW := 3

# --- 积水打滑参数（10% 赛程后至终点随机生成） ---
const WATER_START_RATIO := 0.10
const WATER_ROW_MIN_GAP := 135.0
const WATER_ROW_MAX_GAP := 215.0
const WATER_SLIP_DURATION := 0.55
const WATER_SPEED_DRAG := 0.45
const WATER_SPEED_CAP_RATIO := 0.80
const WATER_DRIFT_SPEED := 3.2

# --- 三段式赛段阈值 ---
const STAGE_2_DIST := 400.0
const STAGE_3_DIST := 850.0

# --- 尾流吸气（Drafting）参数 ---
const DRAFT_DIST_MIN := 3.2
const DRAFT_DIST_MAX := 13.5
const DRAFT_MAX_X := 1.65
const DRAFT_CHARGE_TIME := 0.90
const DRAFT_SPEED_BONUS := 0.16
const DRAFT_FINAL_BONUS := 0.22

# --- 工业补给箱与 4 种道具参数 ---
const ITEM_NONE := 0
const ITEM_BANANA := 1
const ITEM_WRENCH := 2
const ITEM_NITRO := 3
const ITEM_EMP := 4

const BANANA_START_DIST := 70.0
const BANANA_ROW_MIN_GAP := 82.0
const BANANA_ROW_MAX_GAP := 128.0
const BANANA_PICKUP_RADIUS := 1.75
const BANANA_PEEL_RADIUS := 1.45
const BANANA_SLIP_DURATION := 1.05
const BANANA_SPEED_MULT := 0.30
const BANANA_SPEED_CAP_RATIO := 0.28

const WRENCH_SPEED := 58.0
const WRENCH_MAX_LIFE := 1.80
const WRENCH_HIT_RADIUS := 1.55
const WRENCH_HIT_STUN := 0.85
const WRENCH_SPEED_MULT := 0.32

const NITRO_DURATION := 2.20
const NITRO_SPEED_MULT := 1.38

const EMP_RADIUS := 4.40
const EMP_PUSH_DIST := 2.20
const EMP_STUN_TIME := 0.55

# --- 加速带（Boost Pad）与飞跃跳台（Jump Ramp）参数 ---
const BOOST_PAD_DURATION := 1.35
const BOOST_PAD_MULT := 1.28
const RAMP_LAUNCH_VY := 9.2
const RAMP_GRAVITY := 21.0
const RAMP_BOOST_DURATION := 1.00
const RAMP_BOOST_MULT := 1.18

# --- 贴身挥拳互殴 & 主动侧撞别车（Side-Slam）参数 ---
const PUNCH_COOLDOWN := 0.45
const PUNCH_ANIM_TIME := 0.30
const PUNCH_MAX_X := 1.65
const PUNCH_MAX_Z := 1.45
const PUNCH_SPEED_MULT := 0.35
const PUNCH_SPEED_CAP_RATIO := 0.30
const PUNCH_HIT_STUN := 0.65
const PUNCH_PUSH_DIST := 1.15
const PUNCH_BOOST_DURATION := 1.25
const PUNCH_BOOST_MULT := 1.24

const SLAM_REL_LAT_THRESH := 4.2
const SLAM_COOLDOWN := 0.70
const SLAM_PUSH_DIST := 1.35
const SLAM_STUN_TIME := 0.35
const SLAM_BOOST_DURATION := 0.90
const SLAM_BOOST_MULT := 1.18

# --- Bot 性格类型 ---
const BOT_AGGRESSIVE := 0
const BOT_TRICKSTER := 1
const BOT_RACER := 2

# --- 联机状态同步频率 ---
const NET_SYNC_INTERVAL := 0.05

# ===========================================================================
# 《机械狂欢》官方资产路径（已验证真实存在于 Machine Party.pck）
# ===========================================================================
const MP_TEX_FLOOR := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba floor5.png"
const MP_TEX_WALL := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba walls1.png"
const MP_TEX_BRICK := "res://minigames/burn_recycle/models/burn recycle visuals6/burn recycle visuals6_burn and recycle brick wall bake.png"
const MP_TEX_HEAVY_RUST := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust2.png"
const MP_TEX_DARK_METAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_shotgun device metal darkened3.png"
const MP_TEX_METAL_PLATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_metal plate1.png"
const MP_TEX_PIPES := "res://minigames/forklift_certified/models/forklift certified visuals1/forklift certified visuals1_fc pipes2.png"
const MP_FONT := "res://fonts/Terminal F4.ttf"
const MP_SFX_SHOVE := "res://audio/unique/disco dodge/dd shove.ogg"
const MP_IDLE := "res://animations/standing_idle_dynamic.res"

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

const RIDER_TINTS: Array[Color] = [
	Color("#c93b2b"), Color("#2c6cb0"), Color("#3e8e41"), Color("#d49a24"),
	Color("#8846a8"), Color("#d96b27"), Color("#c44d80"), Color("#2c9aa8"),
	Color("#7d8c3a"), Color("#a65336"), Color("#4b6c94"), Color("#b58940"),
]

# ===========================================================================
# 运行时状态
# ===========================================================================
var _arena_root: Node3D = null
var _obstacles_root: Node3D = null
var _riders_root: Node3D = null
var _fx_root: Node3D = null
var _cam: Camera3D = null

var _mat_cache: Dictionary = {}
var _res_cache: Dictionary = {}
var _noise_cache: Dictionary = {}
var _mesh_cache: Dictionary = {}
var _mp_pck_ready: int = -1
var _mp_char_scene_cache: PackedScene = null
var _sfx_punch: AudioStreamPlayer = null

var _active: bool = false
var _ended: bool = false
var _is_server_sim: bool = true
var _local_pid: int = 1
var _round_seed: int = 0
var _obstacles_built_seed: int = -1

var _countdown_left: float = COUNTDOWN_TIME
var _race_elapsed: float = 0.0
var _first_finish_time: float = -1.0
var _finish_counter: int = 0
var _net_sync_acc: float = 0.0
var _input_send_accum: float = 0.0
const MAX_SPARKS := 360
const MAX_SLAG := 96
const MAX_IMPACT_LIGHTS := 3
const MAX_CONFETTI_3D := 84
const CONFETTI_PALETTE: Array[Color] = [
	Color("#ffd23f"), Color("#ff3b5c"), Color("#38d9ff"),
	Color("#3be87a"), Color("#ff6be0"), Color("#ff8c2e"), Color("#ffffff"),
]


class _FinishConfetti2D extends Control:
	var pieces: Array = []
	var active: bool = false
	var emit_time: float = 0.0
	var emit_acc: float = 0.0
	var redraw_acc: float = 0.0
	var _quad_pts: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	const MAX_PIECES_2D := 68
	const PALETTE: Array[Color] = [
		Color("#ffd23f"), Color("#ff3b5c"), Color("#38d9ff"),
		Color("#3be87a"), Color("#ff6be0"), Color("#ff8c2e"), Color("#ffffff"),
	]

	func trigger_celebration(duration: float = 2.5) -> void:
		active = true
		emit_time = maxf(emit_time, duration)
		visible = true
		var vw: float = maxf(size.x, 1280.0)
		# 初始双侧礼炮爆发 + 顶部彩带雨（控制总数避免掉帧）
		for _i in range(32):
			_spawn_piece(randf_range(0.0, vw), randf_range(-110.0, -10.0), randf_range(-90.0, 90.0), randf_range(140.0, 310.0))
		for side in [0.0, 1.0]:
			var sx: float = vw * (0.04 if side < 0.5 else 0.96)
			var dir_x: float = 1.0 if side < 0.5 else -1.0
			for _j in range(12):
				_spawn_piece(sx, randf_range(40.0, 260.0), dir_x * randf_range(160.0, 440.0), randf_range(-230.0, 60.0))
		redraw_acc = 0.0
		queue_redraw()

	func reset_confetti() -> void:
		pieces.clear()
		active = false
		emit_time = 0.0
		emit_acc = 0.0
		redraw_acc = 0.0
		visible = false
		queue_redraw()

	func _spawn_piece(px: float, py: float, vx: float, vy: float) -> void:
		if pieces.size() >= MAX_PIECES_2D:
			return
		var col: Color = PALETTE[randi() % PALETTE.size()]
		var is_ribbon: bool = randf() < 0.65
		pieces.append({
			"x": px,
			"y": py,
			"vx": vx,
			"vy": vy,
			"w": randf_range(7.0, 12.0) if is_ribbon else randf_range(9.0, 14.0),
			"h": randf_range(20.0, 32.0) if is_ribbon else randf_range(9.0, 14.0),
			"rot": randf_range(0.0, TAU),
			"rot_v": randf_range(-6.0, 6.0),
			"flip": randf_range(0.0, TAU),
			"flip_v": randf_range(5.0, 10.0),
			"sway_p": randf_range(0.0, TAU),
			"sway_f": randf_range(2.2, 4.2),
			"col": col,
			"life": randf_range(1.6, 2.5),
			"max_life": 2.5,
		})

	func step(delta: float) -> void:
		if not active and pieces.is_empty():
			return
		var vw: float = maxf(size.x, 1280.0)
		var vh: float = maxf(size.y, 720.0)
		if emit_time > 0.0:
			emit_time = maxf(0.0, emit_time - delta)
			emit_acc += delta * 14.0
			while emit_acc >= 1.0:
				emit_acc -= 1.0
				_spawn_piece(randf_range(0.0, vw), randf_range(-36.0, -8.0), randf_range(-55.0, 55.0), randf_range(115.0, 225.0))
		var drag: float = exp(-delta * 1.45)
		for i in range(pieces.size() - 1, -1, -1):
			var p: Dictionary = pieces[i]
			var rem: float = float(p["life"]) - delta
			if rem <= 0.0 or float(p["y"]) > vh + 48.0:
				var last_i: int = pieces.size() - 1
				if i != last_i:
					pieces[i] = pieces[last_i]
				pieces.pop_back()
				continue
			p["life"] = rem
			var vx: float = float(p["vx"]) * drag
			var vy: float = minf(float(p["vy"]) + 340.0 * delta, 240.0)
			var sway_p: float = float(p["sway_p"]) + float(p["sway_f"]) * delta
			p["sway_p"] = sway_p
			p["vx"] = vx
			p["vy"] = vy
			p["x"] = float(p["x"]) + (vx + sin(sway_p) * 64.0) * delta
			p["y"] = float(p["y"]) + vy * delta
			p["rot"] = float(p["rot"]) + float(p["rot_v"]) * delta
			p["flip"] = float(p["flip"]) + float(p["flip_v"]) * delta
		if emit_time <= 0.0 and pieces.is_empty():
			active = false
			visible = false
			queue_redraw()
			return
		# 限制 2D 彩带重绘频率到 ~30Hz，大幅降低 UI 重绘开销
		redraw_acc += delta
		if redraw_acc >= 0.032:
			redraw_acc = 0.0
			queue_redraw()

	func _draw() -> void:
		# 不再频繁调用 draw_set_transform（会打断合批产生上百个 draw call），直接用预分配 4 顶点合批绘制
		for p_raw in pieces:
			var p: Dictionary = p_raw
			var a: float = clampf(float(p["life"]) / 0.75, 0.0, 1.0)
			var col: Color = p["col"] as Color
			col.a = a * 0.94
			var cx: float = float(p["x"])
			var cy: float = float(p["y"])
			var hw: float = float(p["w"]) * 0.5
			var hh: float = float(p["h"]) * 0.5 * maxf(0.18, absf(cos(float(p["flip"]))))
			var rot: float = float(p["rot"])
			var cs: float = cos(rot)
			var sn: float = sin(rot)
			var rx_x: float = cs * hw
			var rx_y: float = sn * hw
			var ry_x: float = -sn * hh
			var ry_y: float = cs * hh
			_quad_pts[0] = Vector2(cx - rx_x - ry_x, cy - rx_y - ry_y)
			_quad_pts[1] = Vector2(cx + rx_x - ry_x, cy + rx_y - ry_y)
			_quad_pts[2] = Vector2(cx + rx_x + ry_x, cy + rx_y + ry_y)
			_quad_pts[3] = Vector2(cx - rx_x + ry_x, cy - rx_y + ry_y)
			draw_colored_polygon(_quad_pts, col)

var _mesh_exhaust_smoke: SphereMesh = null
var _mesh_water_spray: SphereMesh = null
var _spark_mmi: MultiMeshInstance3D = null
var _spark_mm: MultiMesh = null
var _sparks: Array = []
var _slag_mmi: MultiMeshInstance3D = null
var _slag_mm: MultiMesh = null
var _slags: Array = []
var _impact_lights: Array = []
var _scrape_fx_cd: Dictionary = {}
var _shake_trauma: float = 0.0

var _riders: Dictionary = {}
var _scores: Dictionary = {}
var _remote_inputs: Dictionary = {}

var _obstacle_rows: Array = []
var _water_puddles: Array = []
var _banana_pickups: Array = []
var _banana_peels: Array = []
var _banana_peel_seq: int = 0
var _boost_pads: Array = []
var _jump_ramps: Array = []
var _moving_hazards: Array = []
var _wrench_projectiles: Array = []
var _wrench_seq: int = 0
var _emp_waves: Array = []
var _smoke_puffs: Array = []
var _water_puffs: Array = []
var _water_droplets: Array = []
var _water_time: float = 0.0
var _confetti_mmi: MultiMeshInstance3D = null
var _confetti_mm: MultiMesh = null
var _confetti_3d: Array = []
var _finish_celebration_timer: float = 0.0
var _finish_celebration_acc: float = 0.0
var _confetti_burst_cd: float = 0.0
var _confetti_3d_tick: int = 0
var _spark_rpc_cd: float = 0.0
var _skel_lod_tick: int = 0
var _confetti_2d: _FinishConfetti2D = null
var _local_punch_queued: int = 0
var _local_banana_queued: bool = false
const SPECTATE_SWITCH_COOLDOWN_MS := 450
var _spectate_pid: int = -1
var _spectate_snap: bool = false
var _spectate_switch_queued: bool = false
var _last_spectate_switch_ms: int = 0
var _fx_suppress_timer: float = 0.0

var _hud_layer: CanvasLayer = null
var _center_label: Label = null
var _speed_label: Label = null
var _spectate_label: Label = null
var _item_label: Label = null
var _item_panel: PanelContainer = null
var _item_panel_style: StyleBoxFlat = null
var _item_badge_panel: PanelContainer = null
var _item_badge_style: StyleBoxFlat = null
var _item_icon_lbl: Label = null
var _item_name_lbl: Label = null
var _item_hint_lbl: Label = null
var _item_roulette_timer: float = 0.0
var _item_roulette_step_acc: float = 0.0
var _item_roulette_display: int = ITEM_NONE
var _item_roulette_target: int = ITEM_NONE
var _item_roulette_lock_flash: float = 0.0
var _status_label: Label = null
var _timer_label: Label = null
var _rank_label: Label = null
var _dist_label: Label = null
var _melee_left_lbl: Label = null
var _melee_right_lbl: Label = null
var _feed_entries: Array = []
var _feed_labels: Array = []
var _vignette: ColorRect = null


func _ready() -> void:
	_setup_environment()
	_build_static_highway()
	_build_hud()
	_setup_audio()
	_prewarm_shaders()


func _prewarm_shaders() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var holder := Node3D.new()
	holder.name = "ShaderPrewarm"
	holder.position = Vector3(0.0, -90.0, 0.0)
	add_child(holder)
	var qm := QuadMesh.new()
	qm.size = Vector2(0.05, 0.05)
	var mats: Array = [
		_get_hazard_stripe_mat(),
		_get_concrete_barrier_mat(),
		_create_realistic_water_shader_mat(1.0),
		_get_boost_pad_shader_mat(),
		_get_water_mist_shader(),
	]
	for i in range(mats.size()):
		var raw_m = mats[i]
		var mat_use: Material = null
		if raw_m is Material:
			mat_use = raw_m as Material
		elif raw_m is Shader:
			var sm := ShaderMaterial.new()
			sm.shader = raw_m as Shader
			mat_use = sm
		if mat_use != null:
			var mi := MeshInstance3D.new()
			mi.mesh = qm
			mi.material_override = mat_use
			mi.position = Vector3(float(i) * 0.1, 0.0, 0.0)
			holder.add_child(mi)
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.create_timer(0.3, false).timeout.connect(func():
			if is_instance_valid(holder):
				holder.queue_free()
		, CONNECT_ONE_SHOT)


func _exit_tree() -> void:
	_clear_dynamic_nodes()


# ===========================================================================
# 1. 环境光照、细腻工业材质与 400m 周边工业区高架直道
# ===========================================================================
func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	# 纪实阴晴自然天光（低饱和冷灰蓝天顶 -> 灰暖地平线薄雾，彻底摒弃过饱和 CGI 晚霞）
	sky_mat.sky_top_color = Color("#6f7b87")
	sky_mat.sky_horizon_color = Color("#b5b2aa")
	sky_mat.sky_curve = 0.22
	sky_mat.ground_bottom_color = Color("#3e3c38")
	sky_mat.ground_horizon_color = Color("#8f8b83")
	sky_mat.sun_angle_max = 14.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.72
	env.ambient_light_color = Color("#9c9a94")
	env.ambient_light_energy = 0.78
	# 自然大气薄雾（轻度衰减远景，避免死黑）
	env.fog_enabled = true
	env.fog_light_color = Color("#a8a59e")
	env.fog_light_energy = 0.85
	env.fog_density = 0.0022
	env.fog_aerial_perspective = 0.65
	# 关闭虚假辉光、全屏 SSAO 深度计算与 SSR 光线步进，防止切镜头/多人高负载时 GPU 管线阻塞卡死
	env.glow_enabled = false
	env.ssao_enabled = false
	env.ssr_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.96
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.76
	env.adjustment_contrast = 1.07
	env.adjustment_brightness = 0.98
	we.environment = env
	add_child(we)

	# 单一主自然太阳光：保证全场阴影方向严格一致，收紧阴影距离防止多人高负载 GPU 过载
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36.0, 38.0, 0.0)
	sun.light_color = Color("#ebe3d5")
	sun.light_energy = 1.55
	sun.shadow_enabled = true
	sun.shadow_blur = 1.15
	sun.directional_shadow_max_distance = 92.0
	add_child(sun)

	# 35mm 纪实摄影镜头（f/8 深景深：关闭虚假虚化，真实焦段透视）
	_cam = Camera3D.new()
	_cam.fov = 56.0
	_cam.far = 165.0
	_cam.position = Vector3(0.0, 4.4, 9.8)
	_cam.current = true
	var cam_attr := CameraAttributesPractical.new()
	cam_attr.dof_blur_far_enabled = false
	cam_attr.dof_blur_near_enabled = false
	_cam.attributes = cam_attr
	add_child(_cam)


func _setup_audio() -> void:
	var stream = _mp_opt(MP_SFX_SHOVE)
	if stream is AudioStream:
		_sfx_punch = AudioStreamPlayer.new()
		_sfx_punch.stream = stream as AudioStream
		_sfx_punch.volume_db = -3.0
		add_child(_sfx_punch)


func _mp_opt(path: String):
	if _res_cache.has(path):
		return _res_cache[path]
	var res = null
	if ResourceLoader.exists(path):
		res = load(path)
	_res_cache[path] = res
	return res


func _make_noise_tex(seed_val: int, freq: float, as_normal: bool = false, bump: float = 4.0) -> NoiseTexture2D:
	var key: String = "n_%d_%.3f_%d_%.2f" % [seed_val, freq, 1 if as_normal else 0, bump]
	if _noise_cache.has(key):
		return _noise_cache[key] as NoiseTexture2D
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = freq
	fn.fractal_octaves = 2
	var nt := NoiseTexture2D.new()
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	nt.as_normal_map = as_normal
	nt.bump_strength = bump
	nt.noise = fn
	_noise_cache[key] = nt
	return nt


func _make_rough_tex(seed_val: int, freq: float) -> NoiseTexture2D:
	var key: String = "r_%d_%.3f" % [seed_val, freq]
	if _noise_cache.has(key):
		return _noise_cache[key] as NoiseTexture2D
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = freq
	fn.fractal_octaves = 2
	var nt := NoiseTexture2D.new()
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	nt.noise = fn
	_noise_cache[key] = nt
	return nt


func _create_weathered_asphalt_mat() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p *= 2.07;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	// 多尺度沥青碎石颗粒 + 大块风化灰尘斑驳 + 油污痕迹
	float grain = vnoise(wp * 9.5) * 0.55 + vnoise(wp * 26.0) * 0.45;
	float blotch = fbm(wp * 0.14);
	float oil_patch = smoothstep(0.66, 0.84, fbm(wp * 0.28 + vec2(11.3, 4.7)));
	float crack_n = abs(fbm(wp * 0.62 + vec2(2.1, 8.4)) - 0.5);
	float crack = 1.0 - smoothstep(0.008, 0.026, crack_n);

	// 车轮长期碾压形成的暗色车辙印（与 5 条车道对齐）
	float lane_x = mod(wp.x + 1.9, 3.8) - 1.9;
	float rut = exp(-pow((abs(lane_x) - 0.58) * 3.4, 2.0)) * (0.45 + 0.55 * vnoise(wp * 0.08));

	// 路肩两侧积灰
	float edge_dust = smoothstep(7.4, 10.0, abs(wp.x)) * (0.55 + 0.45 * blotch);

	vec3 base_col = vec3(0.20, 0.195, 0.19);
	vec3 dust_col = vec3(0.31, 0.295, 0.27);
	vec3 oil_col = vec3(0.10, 0.10, 0.105);

	vec3 col = mix(base_col, dust_col, blotch * 0.42 + edge_dust * 0.55);
	col *= (0.86 + grain * 0.24);
	col = mix(col, oil_col, oil_patch * 0.48 + rut * 0.24);
	col = mix(col, vec3(0.08, 0.078, 0.075), crack * 0.55);

	ALBEDO = col;
	// 不均匀粗糙度：油渍略反光，灰尘与粗沥青完全哑光，杜绝塑料感
	ROUGHNESS = clamp(0.88 + grain * 0.10 + edge_dust * 0.08 - oil_patch * 0.26 - rut * 0.08, 0.58, 0.98);
	METALLIC = 0.02;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	return sm


func _mp_tex_mat(tex_path: String, tint: Color, rough: float = 0.84, metal: float = 0.22, uv_scale: Vector3 = Vector3(0.25, 0.25, 0.25), noise_seed: int = 0, bump: float = 0.30) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.roughness = clampf(rough, 0.45, 0.98)
	m.metallic = metal
	var tex = _mp_opt(tex_path)
	if tex is Texture2D:
		m.albedo_texture = tex as Texture2D
		m.uv1_triplanar = true
		m.uv1_scale = uv_scale
	if noise_seed != 0:
		m.normal_enabled = true
		m.normal_texture = _make_noise_tex(noise_seed, 0.08, true, bump * 7.5)
		# 使用不均匀粗糙度贴图模拟表面划痕、灰尘与氧化层
		m.roughness_texture = _make_rough_tex(noise_seed + 77, 0.09)
	return m


func _pbr_mat(col: Color, rough: float = 0.84, metal: float = 0.12, noise_seed: int = 0, bump: float = 0.25, freq: float = 0.06, em_col: Color = Color.BLACK, em_energy: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.roughness = rough
	m.metallic = metal
	if alpha < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if noise_seed != 0:
		m.normal_enabled = true
		m.normal_texture = _make_noise_tex(noise_seed, freq, true, bump * 7.5)
		m.roughness_texture = _make_rough_tex(noise_seed + 53, freq * 1.2)
	if em_energy > 0.0:
		m.emission_enabled = true
		m.emission = em_col
		m.emission_energy_multiplier = em_energy
	return m


func _get_cached_box_mesh(sz: Vector3) -> BoxMesh:
	var key: String = "b_%.3f_%.3f_%.3f" % [sz.x, sz.y, sz.z]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as BoxMesh
	var bm := BoxMesh.new()
	bm.size = sz
	_mesh_cache[key] = bm
	return bm


func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if not node_name.is_empty():
		mi.name = node_name
	mi.mesh = _get_cached_box_mesh(sz)
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, top_r: float, bot_r: float, h: float, pos: Vector3, mat: Material, segs: int = 14) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var key: String = "c_%.3f_%.3f_%.3f_%d" % [top_r, bot_r, h, segs]
	var cm: CylinderMesh
	if _mesh_cache.has(key):
		cm = _mesh_cache[key] as CylinderMesh
	else:
		cm = CylinderMesh.new()
		cm.top_radius = top_r
		cm.bottom_radius = bot_r
		cm.height = h
		cm.radial_segments = segs
		_mesh_cache[key] = cm
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_multimesh_boxes(parent: Node3D, sz: Vector3, mat: Material, positions: Array[Vector3], node_name: String) -> void:
	if positions.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _get_cached_box_mesh(sz)
	mm.instance_count = positions.size()
	for i in range(positions.size()):
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, positions[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	parent.add_child(mmi)


func _build_static_highway() -> void:
	_arena_root = Node3D.new()
	_arena_root.name = "HighwayArena"
	add_child(_arena_root)

	_obstacles_root = Node3D.new()
	_obstacles_root.name = "ObstaclesRoot"
	add_child(_obstacles_root)

	_riders_root = Node3D.new()
	_riders_root.name = "RidersRoot"
	add_child(_riders_root)

	_fx_root = Node3D.new()
	_fx_root.name = "FxRoot"
	add_child(_fx_root)

	# 纪实低饱和风化工业材质：沥青污渍车辙着色器 + 氧化金属/风化红砖/剥落哑光漆（彻底消除塑料感与过饱和霓虹）
	var road_mat := _create_weathered_asphalt_mat()
	var shoulder_mat := _mp_tex_mat(MP_TEX_METAL_PLATE, Color("#635d56"), 0.88, 0.25, Vector3(0.30, 0.30, 0.30), 102, 0.38)
	var rust_steel_mat := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color("#755c4d"), 0.82, 0.42, Vector3(0.35, 0.35, 0.35), 202, 0.48)
	var dark_girder_mat := _mp_tex_mat(MP_TEX_DARK_METAL, Color("#525457"), 0.76, 0.55, Vector3(0.28, 0.28, 0.28), 203, 0.40)
	var brick_mat := _mp_tex_mat(MP_TEX_BRICK, Color("#786258"), 0.94, 0.02, Vector3(0.16, 0.16, 0.16), 204, 0.46)
	var wall_mat := _mp_tex_mat(MP_TEX_WALL, Color("#6c6964"), 0.90, 0.14, Vector3(0.18, 0.18, 0.18), 205, 0.40)
	var pipe_mat := _mp_tex_mat(MP_TEX_PIPES, Color("#6d645b"), 0.78, 0.48, Vector3(0.40, 0.40, 0.40), 206, 0.42)
	var concrete_mat := _pbr_mat(Color("#696660"), 0.94, 0.02, 207, 0.48, 0.06)
	var valley_floor_mat := _pbr_mat(Color("#47443f"), 0.97, 0.02, 208, 0.40, 0.03)
	var hazard_mat := _pbr_mat(Color("#b08d46"), 0.86, 0.06, 209, 0.28, 0.12)
	var lane_paint_mat := _pbr_mat(Color("#aba189"), 0.92, 0.02, 210, 0.25, 0.15)
	var edge_line_mat := _pbr_mat(Color("#9e998e"), 0.93, 0.02, 211, 0.22, 0.14)
	var lamp_glow_mat := _pbr_mat(Color("#c9c2b2"), 0.55, 0.10, 0, 0.0, 0.0, Color("#cfc6b2"), 0.45)
	var window_glow_mat := _pbr_mat(Color("#545b61"), 0.35, 0.35, 212, 0.15, 0.1) # 真实暗反光工业玻璃窗，非假发光黄块
	var beacon_red_mat := _pbr_mat(Color("#8c3932"), 0.45, 0.10, 0, 0.0, 0.0, Color("#9e352b"), 0.65)
	var container_mats: Array[Material] = [
		_mp_tex_mat(MP_TEX_METAL_PLATE, Color("#785046"), 0.84, 0.32, Vector3(0.3, 0.3, 0.3), 301, 0.38),
		_mp_tex_mat(MP_TEX_METAL_PLATE, Color("#4c6163"), 0.84, 0.32, Vector3(0.3, 0.3, 0.3), 302, 0.38),
		_mp_tex_mat(MP_TEX_METAL_PLATE, Color("#786d52"), 0.84, 0.32, Vector3(0.3, 0.3, 0.3), 303, 0.38),
	]

	var total_len: float = TRACK_LENGTH + 56.0
	var mid_z: float = -TRACK_LENGTH * 0.5 + 4.0

	# 底层广阔工业厂区地面（高架桥下方 -10m，营造立体高架工业区层次）
	_add_box(_arena_root, Vector3(130.0, 1.0, total_len + 40.0), Vector3(0.0, -10.5, mid_z), valley_floor_mat, "IndustrialGround")

	# 主路面 + 碰撞体 + 厚重高架混凝土箱梁
	var road_body := StaticBody3D.new()
	road_body.name = "RoadSurface"
	var road_col := CollisionShape3D.new()
	var road_shape := BoxShape3D.new()
	road_shape.size = Vector3(TRACK_WIDTH + 2.0, 1.0, total_len)
	road_col.shape = road_shape
	road_col.position = Vector3(0.0, -0.5, mid_z)
	road_body.add_child(road_col)
	_arena_root.add_child(road_body)

	_add_box(_arena_root, Vector3(TRACK_WIDTH, 0.72, total_len), Vector3(0.0, -0.36, mid_z), road_mat, "RoadMesh")
	_add_box(_arena_root, Vector3(TRACK_WIDTH - 2.4, 1.4, total_len), Vector3(0.0, -1.42, mid_z), concrete_mat, "ViaductDeck")

	# 两侧检修钢栈道、边线、电缆管槽与双层工业波形钢护栏
	for side_i in range(2):
		var s: float = -1.0 if side_i == 0 else 1.0
		_add_box(_arena_root, Vector3(2.2, 0.65, total_len), Vector3(s * (TRACK_HALF_W + 1.1), -0.26, mid_z), shoulder_mat)
		_add_box(_arena_root, Vector3(0.22, 0.02, total_len), Vector3(s * (TRACK_HALF_W - 0.35), 0.014, mid_z), edge_line_mat)
		# 外侧检修栏杆与粗工业电缆管
		_add_cyl(_arena_root, 0.16, 0.16, total_len, Vector3(s * (TRACK_HALF_W + 1.85), 0.36, mid_z), pipe_mat, 10).rotation_degrees.x = 90.0
		_add_box(_arena_root, Vector3(0.14, 0.14, total_len), Vector3(s * (TRACK_HALF_W + 2.12), 1.15, mid_z), dark_girder_mat)

		# 两侧物理防撞护栏
		var wall_body := StaticBody3D.new()
		wall_body.name = "Guardrail_%d" % side_i
		var w_col := CollisionShape3D.new()
		var w_shape := BoxShape3D.new()
		w_shape.size = Vector3(0.8, 3.4, total_len)
		w_col.shape = w_shape
		w_col.position = Vector3(s * (TRACK_HALF_W + 0.42), 1.5, mid_z)
		wall_body.add_child(w_col)
		_arena_root.add_child(wall_body)

		# 双层生锈波形钢护栏 + 底座水泥防撞墩
		_add_box(_arena_root, Vector3(0.36, 0.36, total_len), Vector3(s * (TRACK_HALF_W + 0.18), 0.18, mid_z), concrete_mat)
		_add_box(_arena_root, Vector3(0.24, 0.34, total_len), Vector3(s * (TRACK_HALF_W + 0.14), 0.56, mid_z), rust_steel_mat)
		_add_box(_arena_root, Vector3(0.22, 0.24, total_len), Vector3(s * (TRACK_HALF_W + 0.14), 1.04, mid_z), dark_girder_mat)

	# 沿线高架桥墩、护栏立柱、工业钠灯、高空桁架与跨路工业管廊（高频重复件使用 MultiMeshInstance3D 合批）
	var post_positions: Array[Vector3] = []
	var refl_positions: Array[Vector3] = []
	var pier_positions: Array[Vector3] = []
	var lamp_pole_positions: Array[Vector3] = []
	var lamp_arm_positions: Array[Vector3] = []
	var lamp_glow_positions: Array[Vector3] = []
	var z_post: float = 12.0
	var post_idx: int = 0
	while z_post >= FINISH_Z - 24.0:
		for side_i in range(2):
			var s: float = -1.0 if side_i == 0 else 1.0
			post_positions.append(Vector3(s * (TRACK_HALF_W + 0.26), 0.68, z_post))
			if post_idx % 2 == 0:
				refl_positions.append(Vector3(s * (TRACK_HALF_W + 0.02), 0.62, z_post))

		if post_idx % 4 == 0:
			for side_i in range(2):
				var s: float = -1.0 if side_i == 0 else 1.0
				pier_positions.append(Vector3(s * 6.8, -6.2, z_post))
				lamp_pole_positions.append(Vector3(s * (TRACK_HALF_W + 0.92), 3.9, z_post))
				lamp_arm_positions.append(Vector3(s * (TRACK_HALF_W - 0.45), 7.65, z_post))
				lamp_glow_positions.append(Vector3(s * (TRACK_HALF_W - 1.55), 7.48, z_post))

		# 跨路钢结构桁架龙门 + 高空生锈工业管道
		if post_idx % 6 == 0:
			for side_i in range(2):
				var s: float = -1.0 if side_i == 0 else 1.0
				_add_box(_arena_root, Vector3(0.75, 9.6, 0.75), Vector3(s * (TRACK_HALF_W + 1.75), 4.6, z_post), dark_girder_mat)
			_add_box(_arena_root, Vector3(TRACK_WIDTH + 4.2, 0.56, 0.68), Vector3(0.0, 8.9, z_post), dark_girder_mat)
			_add_box(_arena_root, Vector3(TRACK_WIDTH + 3.6, 0.18, 0.74), Vector3(0.0, 8.52, z_post), hazard_mat)
			_add_cyl(_arena_root, 0.34, 0.34, TRACK_WIDTH + 10.0, Vector3(0.0, 9.55, z_post - 0.25), pipe_mat, 12).rotation_degrees.z = 90.0
			_add_cyl(_arena_root, 0.24, 0.24, TRACK_WIDTH + 10.0, Vector3(0.0, 9.48, z_post + 0.35), rust_steel_mat, 12).rotation_degrees.z = 90.0

		z_post -= 10.0
		post_idx += 1

	_add_multimesh_boxes(_arena_root, Vector3(0.26, 1.38, 0.26), dark_girder_mat, post_positions, "GuardrailPostsMM")
	_add_multimesh_boxes(_arena_root, Vector3(0.08, 0.20, 0.14), hazard_mat, refl_positions, "GuardrailReflectorsMM")
	_add_multimesh_boxes(_arena_root, Vector3(1.6, 9.5, 2.2), concrete_mat, pier_positions, "BridgePiersMM")
	_add_multimesh_boxes(_arena_root, Vector3(0.32, 7.8, 0.32), dark_girder_mat, lamp_pole_positions, "LampPolesMM")
	_add_multimesh_boxes(_arena_root, Vector3(3.1, 0.22, 0.22), rust_steel_mat, lamp_arm_positions, "LampArmsMM")
	_add_multimesh_boxes(_arena_root, Vector3(1.15, 0.16, 0.38), lamp_glow_mat, lamp_glow_positions, "LampGlowsMM")

	# 周边细腻重工业群落（砖墙厂房、巨型锈蚀油罐、烟囱、集装箱堆场）
	_build_industrial_surroundings(brick_mat, wall_mat, rust_steel_mat, dark_girder_mat, pipe_mat, window_glow_mat, beacon_red_mat, container_mats)

	# 车道虚线（600 段合并为 1 个 MultiMeshInstance3D）+ 距离标记
	var lane_dividers: Array[float] = [-5.7, -1.9, 1.9, 5.7]
	var dash_positions: Array[Vector3] = []
	var z_dash: float = 6.0
	while z_dash >= FINISH_Z + 4.0:
		for d_idx in range(lane_dividers.size()):
			dash_positions.append(Vector3(lane_dividers[d_idx], 0.015, z_dash))
		z_dash -= 8.0
	_add_multimesh_boxes(_arena_root, Vector3(0.16, 0.02, 3.6), lane_paint_mat, dash_positions, "LaneDashesMM")

	var font_res = _mp_opt(MP_FONT)
	for dist_m in [200, 400, 600, 800, 1000]:
		var mz: float = -float(dist_m)
		var rem_m: int = int(TRACK_LENGTH) - dist_m
		var sign_l := Label3D.new()
		sign_l.text = "%dM TO FINISH" % rem_m
		sign_l.font_size = 54
		sign_l.pixel_size = 0.014
		sign_l.modulate = Color("#ffcf66")
		sign_l.outline_modulate = Color.BLACK
		sign_l.outline_size = 12
		if font_res is Font:
			sign_l.font = font_res as Font
		sign_l.position = Vector3(0.0, 7.65, mz + 0.45)
		_arena_root.add_child(sign_l)

	# 起点线
	_add_box(_arena_root, Vector3(TRACK_WIDTH, 0.03, 0.78), Vector3(0.0, 0.02, -4.5), hazard_mat, "StartLine")

	# 终点重型工业龙门架与黑白格子冲线标识（Z = -400m）
	var checker_w := _pbr_mat(Color("#ece6dc"), 0.42, 0.1, 0, 0.0, 0.0, Color("#fff5e6"), 0.65)
	var checker_b := _pbr_mat(Color("#151414"), 0.75, 0.15)
	var beacon_mat := _pbr_mat(Color("#38ff7a"), 0.2, 0.0, 0, 0.0, 0.0, Color("#2cff6e"), 4.6)

	for ci in range(20):
		var cx: float = -TRACK_HALF_W + 0.5 + float(ci)
		for row_j in range(2):
			var cmat: Material = checker_w if ((ci + row_j) % 2 == 0) else checker_b
			_add_box(_arena_root, Vector3(1.0, 0.035, 1.0), Vector3(cx, 0.02, FINISH_Z + 0.5 - float(row_j)), cmat)

	for side_i in range(2):
		var s: float = -1.0 if side_i == 0 else 1.0
		_add_box(_arena_root, Vector3(1.35, 10.2, 1.35), Vector3(s * (TRACK_HALF_W + 1.0), 5.1, FINISH_Z), dark_girder_mat)
		_add_box(_arena_root, Vector3(1.48, 0.62, 1.48), Vector3(s * (TRACK_HALF_W + 1.0), 2.2, FINISH_Z), hazard_mat)
		_add_box(_arena_root, Vector3(1.48, 0.62, 1.48), Vector3(s * (TRACK_HALF_W + 1.0), 6.4, FINISH_Z), hazard_mat)

	_add_box(_arena_root, Vector3(TRACK_WIDTH + 3.8, 1.85, 1.25), Vector3(0.0, 9.0, FINISH_Z), dark_girder_mat)
	for bi in range(10):
		var bx: float = -9.0 + float(bi) * 2.0
		var bmat: Material = checker_w if (bi % 2 == 0) else hazard_mat
		_add_box(_arena_root, Vector3(1.88, 0.92, 1.32), Vector3(bx, 9.0, FINISH_Z), bmat)
	for side_i in range(2):
		var s: float = -1.0 if side_i == 0 else 1.0
		_add_cyl(_arena_root, 0.38, 0.38, 0.72, Vector3(s * 6.8, 10.2, FINISH_Z), beacon_mat, 14)

	var finish_light := OmniLight3D.new()
	finish_light.position = Vector3(0.0, 6.6, FINISH_Z + 2.5)
	finish_light.light_color = Color("#5aff92")
	finish_light.light_energy = 5.5
	finish_light.omni_range = 28.0
	_arena_root.add_child(finish_light)


func _build_industrial_surroundings(
	brick_mat: Material,
	wall_mat: Material,
	rust_mat: Material,
	dark_mat: Material,
	pipe_mat: Material,
	win_mat: Material,
	beacon_red: Material,
	container_mats: Array[Material]
) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260808
	var patch_mat := _pbr_mat(Color("#1d1c1b"), 0.92, 0.02, 612, 0.35, 0.14)

	# 路面不规则沥青修补块与风化补丁（打破过度完美重复感）
	var pz: float = -18.0
	while pz >= FINISH_Z + 20.0:
		var px: float = rng.randf_range(-8.4, 8.4)
		var pw: float = rng.randf_range(1.6, 4.2)
		var pd: float = rng.randf_range(2.2, 6.5)
		var pm := _add_box(_arena_root, Vector3(pw, 0.012, pd), Vector3(px, 0.008, pz), patch_mat)
		pm.rotation_degrees.y = rng.randf_range(-6.0, 6.0)
		pz -= rng.randf_range(16.0, 34.0)

	# 两侧完全非对称独立步进生成工业区建筑、油罐、烟囱、倾斜集装箱与废墟土坡
	for side_i in range(2):
		var s: float = -1.0 if side_i == 0 else 1.0
		var z_b: float = rng.randf_range(-6.0, 12.0)
		var idx: int = 0
		while z_b >= FINISH_Z - 35.0:
			var kind: int = rng.randi_range(0, 3)
			var bx: float = s * rng.randf_range(17.5, 31.0)
			var yaw_jitter: float = rng.randf_range(-5.5, 5.5)
			if kind == 0:
				var w: float = rng.randf_range(9.5, 16.0)
				var h: float = rng.randf_range(12.0, 23.0)
				var d: float = rng.randf_range(12.0, 22.0)
				var bmat: Material = brick_mat if (rng.randf() < 0.55) else wall_mat
				var bldg := Node3D.new()
				bldg.position = Vector3(bx, -10.0, z_b)
				bldg.rotation_degrees.y = yaw_jitter
				_arena_root.add_child(bldg)
				_add_box(bldg, Vector3(w, h, d), Vector3(0.0, h * 0.5, 0.0), bmat)
				_add_box(bldg, Vector3(w + 0.5, 0.75, d + 0.5), Vector3(0.0, h + 0.35, 0.0), dark_mat)
				var face_x: float = -s * (w * 0.5 + 0.06)
				_add_box(bldg, Vector3(0.14, 1.45, d * 0.68), Vector3(face_x, h * 0.62, rng.randf_range(-1.2, 1.2)), win_mat)
				_add_box(bldg, Vector3(2.2, 1.9, 2.2), Vector3(rng.randf_range(-2.0, 2.0), h + 1.5, rng.randf_range(-3.0, 3.0)), rust_mat)
			elif kind == 1:
				var r: float = rng.randf_range(3.2, 5.4)
				var h: float = rng.randf_range(14.0, 24.0)
				_add_cyl(_arena_root, r, r, h, Vector3(bx, -10.0 + h * 0.5, z_b), rust_mat, 18)
				_add_cyl(_arena_root, r + 0.28, r + 0.28, 0.45, Vector3(bx, -10.0 + h * 0.38, z_b), dark_mat, 18)
				_add_cyl(_arena_root, r + 0.28, r + 0.28, 0.45, Vector3(bx, -10.0 + h * 0.74, z_b), dark_mat, 18)
				_add_cyl(_arena_root, r * 0.88, r + 0.08, 1.4, Vector3(bx, -10.0 + h + 0.7, z_b), dark_mat, 18)
				_add_cyl(_arena_root, 0.38, 0.38, 8.5, Vector3(bx - s * 4.2, 2.2, z_b + rng.randf_range(-1.5, 1.5)), pipe_mat, 10).rotation_degrees.z = 90.0
			elif kind == 2:
				var ch_h: float = rng.randf_range(26.0, 38.0)
				_add_box(_arena_root, Vector3(8.0, 10.5, 10.0), Vector3(bx, -4.75, z_b), brick_mat)
				_add_cyl(_arena_root, 1.20, 2.10, ch_h, Vector3(bx, -10.0 + ch_h * 0.5, z_b), rust_mat, 14)
				_add_cyl(_arena_root, 1.48, 1.48, 0.85, Vector3(bx, -10.0 + ch_h - 1.4, z_b), dark_mat, 14)
				_add_cyl(_arena_root, 0.32, 0.32, 0.45, Vector3(bx, -10.0 + ch_h + 0.25, z_b), beacon_red, 10)
			else:
				var base_x: float = s * rng.randf_range(15.5, 22.5)
				for st_i in range(3):
					var cmat: Material = container_mats[(idx + st_i) % container_mats.size()]
					var cb := _add_box(_arena_root, Vector3(3.2, 3.0, 8.6), Vector3(base_x + s * float(st_i % 2) * 3.6, -8.5 + float(st_i) * 3.05, z_b + rng.randf_range(-1.0, 1.0)), cmat)
					cb.rotation_degrees.y = rng.randf_range(-4.5, 4.5)
				_add_box(_arena_root, Vector3(0.50, 14.5, 0.50), Vector3(base_x - s * 2.0, -2.75, z_b - 4.2), dark_mat)
				_add_box(_arena_root, Vector3(0.50, 14.5, 0.50), Vector3(base_x + s * 5.0, -2.75, z_b - 4.2), dark_mat)
				_add_box(_arena_root, Vector3(8.0, 0.65, 0.65), Vector3(base_x + s * 1.5, 4.4, z_b - 4.2), rust_mat)

			z_b -= rng.randf_range(34.0, 56.0)
			idx += 1


# ===========================================================================
# 2. HUD（简洁工业仪表 + 开局倒计时 + 近战可击中左右侧指示）
# ===========================================================================
func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	add_child(_hud_layer)

	var root_ctrl := Control.new()
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var term_font = _mp_opt(MP_FONT)
	if term_font is Font:
		var hud_theme := Theme.new()
		hud_theme.default_font = term_font as Font
		root_ctrl.theme = hud_theme
	_hud_layer.add_child(root_ctrl)

	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.color = Color(1.0, 0.14, 0.05, 0.0)
	root_ctrl.add_child(_vignette)

	_confetti_2d = _FinishConfetti2D.new()
	_confetti_2d.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confetti_2d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confetti_2d.visible = false
	root_ctrl.add_child(_confetti_2d)

	_center_label = Label.new()
	_center_label.set_anchors_preset(Control.PRESET_CENTER)
	_center_label.offset_left = -220
	_center_label.offset_right = 220
	_center_label.offset_top = -90
	_center_label.offset_bottom = 10
	_center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_center_label.add_theme_font_size_override("font_size", 58)
	_center_label.add_theme_color_override("font_color", Color("#ffbe4f"))
	_center_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_center_label.add_theme_constant_override("outline_size", 10)
	_center_label.text = ""
	root_ctrl.add_child(_center_label)

	var top_bar := HBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_bar.offset_left = -340
	top_bar.offset_right = 340
	top_bar.offset_top = 14
	top_bar.offset_bottom = 54
	top_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	top_bar.add_theme_constant_override("separation", 36)
	root_ctrl.add_child(top_bar)

	_timer_label = Label.new()
	_timer_label.add_theme_font_size_override("font_size", 30)
	_timer_label.add_theme_color_override("font_color", Color.WHITE)
	_timer_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_timer_label.add_theme_constant_override("outline_size", 7)
	_timer_label.text = "01:30"
	top_bar.add_child(_timer_label)

	_rank_label = Label.new()
	_rank_label.add_theme_font_size_override("font_size", 26)
	_rank_label.add_theme_color_override("font_color", Color("#ffcf66"))
	_rank_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_rank_label.add_theme_constant_override("outline_size", 6)
	_rank_label.text = "#1 / 1"
	top_bar.add_child(_rank_label)

	_dist_label = Label.new()
	_dist_label.add_theme_font_size_override("font_size", 24)
	_dist_label.add_theme_color_override("font_color", Color.WHITE)
	_dist_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_dist_label.add_theme_constant_override("outline_size", 6)
	_dist_label.text = "0m / 1200m"
	top_bar.add_child(_dist_label)

	_speed_label = Label.new()
	_speed_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speed_label.offset_left = -210
	_speed_label.offset_right = -24
	_speed_label.offset_top = -66
	_speed_label.offset_bottom = -18
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed_label.add_theme_font_size_override("font_size", 32)
	_speed_label.add_theme_color_override("font_color", Color("#f0dec8"))
	_speed_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_speed_label.add_theme_constant_override("outline_size", 6)
	_speed_label.text = "0 km/h"
	root_ctrl.add_child(_speed_label)

	_spectate_label = Label.new()
	_spectate_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_spectate_label.offset_left = -280
	_spectate_label.offset_right = 280
	_spectate_label.offset_top = -62
	_spectate_label.offset_bottom = -20
	_spectate_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spectate_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_spectate_label.add_theme_font_size_override("font_size", 22)
	_spectate_label.add_theme_color_override("font_color", Color("#ffe082"))
	_spectate_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_spectate_label.add_theme_constant_override("outline_size", 6)
	_spectate_label.text = ""
	_spectate_label.visible = false
	root_ctrl.add_child(_spectate_label)

	# 道具轮盘抽奖与定格展示卡片（顶部居中下方，捡到道具时滚动抽取并弹跳定格）
	_item_panel = PanelContainer.new()
	_item_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_item_panel.offset_left = -132
	_item_panel.offset_right = 132
	_item_panel.offset_top = 66
	_item_panel.offset_bottom = 154
	_item_panel.pivot_offset = Vector2(132.0, 44.0)
	_item_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_item_panel_style = StyleBoxFlat.new()
	_item_panel_style.bg_color = Color(0.09, 0.10, 0.12, 0.86)
	_item_panel_style.border_color = Color("#e6c347")
	_item_panel_style.set_border_width_all(3)
	_item_panel_style.set_corner_radius_all(12)
	_item_panel_style.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	_item_panel_style.shadow_size = 8
	_item_panel_style.content_margin_left = 14
	_item_panel_style.content_margin_right = 14
	_item_panel_style.content_margin_top = 8
	_item_panel_style.content_margin_bottom = 8
	_item_panel.add_theme_stylebox_override("panel", _item_panel_style)
	_item_panel.visible = false
	root_ctrl.add_child(_item_panel)

	var item_vbox := VBoxContainer.new()
	item_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	item_vbox.add_theme_constant_override("separation", 4)
	_item_panel.add_child(item_vbox)

	var item_row := HBoxContainer.new()
	item_row.alignment = BoxContainer.ALIGNMENT_CENTER
	item_row.add_theme_constant_override("separation", 10)
	item_vbox.add_child(item_row)

	_item_badge_panel = PanelContainer.new()
	_item_badge_style = StyleBoxFlat.new()
	_item_badge_style.bg_color = Color("#e6c347")
	_item_badge_style.set_corner_radius_all(6)
	_item_badge_style.content_margin_left = 8
	_item_badge_style.content_margin_right = 8
	_item_badge_style.content_margin_top = 2
	_item_badge_style.content_margin_bottom = 2
	_item_badge_panel.add_theme_stylebox_override("panel", _item_badge_style)
	item_row.add_child(_item_badge_panel)

	_item_icon_lbl = Label.new()
	_item_icon_lbl.add_theme_font_size_override("font_size", 22)
	_item_icon_lbl.add_theme_color_override("font_color", Color("#111317"))
	_item_icon_lbl.text = "蕉"
	_item_badge_panel.add_child(_item_icon_lbl)

	_item_name_lbl = Label.new()
	_item_name_lbl.add_theme_font_size_override("font_size", 26)
	_item_name_lbl.add_theme_color_override("font_color", Color("#ffe066"))
	_item_name_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	_item_name_lbl.add_theme_constant_override("outline_size", 6)
	_item_name_lbl.text = "香蕉皮"
	item_row.add_child(_item_name_lbl)

	_item_hint_lbl = Label.new()
	_item_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_item_hint_lbl.add_theme_font_size_override("font_size", 16)
	_item_hint_lbl.add_theme_color_override("font_color", Color("#cfd6de"))
	_item_hint_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	_item_hint_lbl.add_theme_constant_override("outline_size", 4)
	_item_hint_lbl.text = "[空格 使用]"
	item_vbox.add_child(_item_hint_lbl)

	_item_label = null
	_melee_left_lbl = null
	_melee_right_lbl = null
	_status_label = null
	_feed_labels.clear()


# ===========================================================================
# 3. 每局随机工业障碍物生成（round_seed 同步，恒保 >= 2 条空道）
# ===========================================================================
func _clear_obstacles() -> void:
	if _obstacles_root != null:
		for ch in _obstacles_root.get_children():
			ch.queue_free()
	_obstacle_rows.clear()
	_water_puddles.clear()
	_banana_pickups.clear()
	_banana_peels.clear()
	_banana_peel_seq = 0
	_boost_pads.clear()
	_jump_ramps.clear()
	_moving_hazards.clear()


func _build_obstacles_from_seed(seed_val: int) -> void:
	if _obstacles_built_seed == seed_val and not _obstacle_rows.is_empty():
		return
	_clear_obstacles()
	_obstacles_built_seed = seed_val

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val

	# 真实风化工业障碍材质：哑光氧化漆面、细微划痕与自然反光安全条（靠真实日光阴影清晰辨认，绝无塑料霓虹感）
	var mat_rust := _mp_tex_mat(MP_TEX_HEAVY_RUST, Color("#8a6854"), 0.84, 0.36, Vector3(0.5, 0.5, 0.5), 401, 0.46)
	var mat_dark := _mp_tex_mat(MP_TEX_DARK_METAL, Color("#56585c"), 0.78, 0.48, Vector3(0.45, 0.45, 0.45), 402, 0.38)
	var mat_hazard := _pbr_mat(Color("#c9a34b"), 0.82, 0.06, 406, 0.30, 0.14)
	var mat_drum_r := _mp_tex_mat(MP_TEX_METAL_PLATE, Color("#994b42"), 0.80, 0.28, Vector3(0.6, 0.6, 0.6), 403, 0.40)
	var mat_drum_g := _mp_tex_mat(MP_TEX_METAL_PLATE, Color("#5a6e57"), 0.82, 0.26, Vector3(0.6, 0.6, 0.6), 404, 0.40)
	var mat_fork_y := _mp_tex_mat(MP_TEX_METAL_PLATE, Color("#b89549"), 0.80, 0.24, Vector3(0.4, 0.4, 0.4), 405, 0.42)
	var mat_beacon := _pbr_mat(Color("#c46939"), 0.42, 0.05, 0, 0.0, 0.0, Color("#c76732"), 0.85)

	var z_cur: float = -OBSTACLE_SAFE_START
	while z_cur >= -OBSTACLE_SAFE_END:
		var lane_pool: Array[int] = [0, 1, 2, 3, 4]
		for k in range(lane_pool.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, k)
			var tmp: int = lane_pool[k]
			lane_pool[k] = lane_pool[j]
			lane_pool[j] = tmp

		var count_in_row: int = rng.randi_range(OBSTACLE_MIN_PER_ROW, OBSTACLE_MAX_PER_ROW)
		count_in_row = mini(count_in_row, LANE_CENTERS.size() - 2)

		var blocked_lanes: Array[int] = []
		var row_boxes: Array = []
		for idx in range(count_in_row):
			var lane_i: int = lane_pool[idx]
			blocked_lanes.append(lane_i)
			# 同排所有障碍物严格居中车道并齐平前缘（+Z 面齐平于 z_cur），彻底杜绝 U 型凹槽卡死！
			var ox: float = LANE_CENTERS[lane_i]
			var kind: int = rng.randi_range(0, 2)
			var half_w: float = 1.15
			var half_d: float = 0.55
			var oz: float = z_cur
			if kind == 0:
				half_w = 1.20
				half_d = 0.48
				oz = z_cur - half_d
				_spawn_obstacle_barricade(Vector3(ox, 0.0, oz), mat_rust, mat_dark, mat_hazard, mat_beacon)
			elif kind == 1:
				half_w = 1.08
				half_d = 0.85
				oz = z_cur - half_d
				_spawn_obstacle_barrels(Vector3(ox, 0.0, oz), mat_drum_r, mat_drum_g, mat_dark)
			else:
				half_w = 1.08
				half_d = 1.45
				oz = z_cur - half_d
				_spawn_obstacle_forklift(Vector3(ox, 0.0, oz), mat_fork_y, mat_dark, mat_rust)
			row_boxes.append({"x": ox, "z": oz, "half_w": half_w, "half_d": half_d, "lane": lane_i})

		_obstacle_rows.append({"z": z_cur, "lanes": blocked_lanes, "boxes": row_boxes})
		z_cur -= rng.randf_range(OBSTACLE_ROW_MIN_GAP, OBSTACLE_ROW_MAX_GAP)

	# 在赛道 10%（120m）之后至终点之间随机生成物理光学积水滩（有机边缘 + 湿润渗透带 + 菲涅耳天光反射 + 动态车轮涟漪）
	var wz_cur: float = -(TRACK_LENGTH * WATER_START_RATIO) - rng.randf_range(8.0, 22.0)
	while wz_cur >= -(TRACK_LENGTH - 32.0):
		var wx: float = LANE_CENTERS[rng.randi_range(0, LANE_CENTERS.size() - 1)] + rng.randf_range(-0.6, 0.6)
		var rx: float = rng.randf_range(2.2, 3.1)
		var rz: float = rng.randf_range(3.6, 5.2)
		var puddle_seed: float = rng.randf_range(0.0, 100.0)
		var water_smat: ShaderMaterial = _spawn_water_puddle(Vector3(wx, 0.014, wz_cur), rx, rz, puddle_seed)
		_water_puddles.append({
			"x": wx,
			"z": wz_cur,
			"rx": rx,
			"rz": rz,
			"mat": water_smat,
			"rip_idx": 0,
			"rip_cd": 0.0,
		})
		wz_cur -= rng.randf_range(WATER_ROW_MIN_GAP, WATER_ROW_MAX_GAP)

	# 在赛道三段按整排（5 条车道每一列各 1 个）生成工业补给箱，自动避让路障排，确保多人都能捡到道具（同 seed 严格同步）
	var bz_cur: float = -BANANA_START_DIST - rng.randf_range(8.0, 22.0)
	var b_id: int = 0
	while bz_cur >= -(TRACK_LENGTH - 55.0):
		var row_z: float = bz_cur
		for z_off in [0.0, -5.5, 5.5, -10.0, 10.0]:
			var cand_z: float = bz_cur + float(z_off)
			if cand_z > -45.0 or cand_z < -(TRACK_LENGTH - 45.0):
				continue
			var hits_obs: bool = false
			for orow_raw in _obstacle_rows:
				var oz_row: float = float((orow_raw as Dictionary)["z"])
				if absf(cand_z - oz_row) < 4.8:
					hits_obs = true
					break
			if not hits_obs:
				row_z = cand_z
				break
		for lane_x in LANE_CENTERS:
			var bnode: Node3D = _spawn_supply_crate_visual(Vector3(lane_x, 0.0, row_z))
			_banana_pickups.append({
				"id": b_id,
				"x": lane_x,
				"z": row_z,
				"node": bnode,
				"spin_node": bnode.get_node_or_null("SpinNode"),
				"taken": false,
			})
			b_id += 1
		var dist_now: float = -bz_cur
		var gap_scale: float = 0.76 if dist_now >= STAGE_3_DIST else 1.0
		bz_cur -= rng.randf_range(BANANA_ROW_MIN_GAP * gap_scale, BANANA_ROW_MAX_GAP * gap_scale)

	# 生成地面工业格栅流光加速带（优先放在风险更高的中间车道，鼓励抢道别车）
	var mat_pad_base := _mp_tex_mat(MP_TEX_DARK_METAL, Color("#3a3c40"), 0.56, 0.74, Vector3(0.45, 0.45, 0.45), 409, 0.34)
	var mat_pad_glow := _get_boost_pad_shader_mat()
	var pz_cur: float = -95.0 - rng.randf_range(5.0, 25.0)
	while pz_cur >= -(TRACK_LENGTH - 75.0):
		var pad_lane: int = rng.randi_range(1, 3) if rng.randf() < 0.75 else (0 if rng.randf() < 0.5 else 4)
		var px: float = LANE_CENTERS[pad_lane]
		_spawn_boost_pad_visual(Vector3(px, 0.012, pz_cur), mat_pad_base, mat_pad_glow)
		_boost_pads.append({"x": px, "z": pz_cur, "half_w": 1.65, "half_d": 3.4})
		var pad_gap_min: float = 72.0 if (-pz_cur) >= STAGE_3_DIST else 98.0
		var pad_gap_max: float = 105.0 if (-pz_cur) >= STAGE_3_DIST else 142.0
		pz_cur -= rng.randf_range(pad_gap_min, pad_gap_max)

	# 中段施工区（400m~970m）生成实体楔形飞跃跳台：严格避让同车道前后障碍物，确保助跑与起飞区畅通无遮挡
	var mat_ramp := _mp_tex_mat(MP_TEX_METAL_PLATE, Color("#857b6c"), 0.76, 0.34, Vector3(0.5, 0.5, 0.5), 411, 0.38)
	var rz_cur: float = -(STAGE_2_DIST + 42.0)
	while rz_cur >= -(STAGE_3_DIST + 120.0):
		var chosen_lane: int = -1
		var chosen_z: float = rz_cur
		for shift_i in range(4):
			var test_z: float = rz_cur - float(shift_i) * 5.0
			var cand_lanes: Array[int] = [1, 2, 3, 0, 4]
			for k in range(2, 0, -1):
				var j: int = rng.randi_range(0, k)
				var t_l: int = cand_lanes[k]
				cand_lanes[k] = cand_lanes[j]
				cand_lanes[j] = t_l
			for cl in cand_lanes:
				var cx_lane: float = LANE_CENTERS[cl]
				var blocked_ramp: bool = false
				for row_raw in _obstacle_rows:
					var row_d: Dictionary = row_raw
					var row_z: float = float(row_d["z"])
					if row_z < test_z - 12.0 or row_z > test_z + 18.0:
						continue
					for bx_raw in (row_d["boxes"] as Array):
						var bxd: Dictionary = bx_raw
						var b_z: float = float(bxd["z"])
						var b_hd: float = float(bxd["half_d"])
						if absf(float(bxd["x"]) - cx_lane) < 2.2 and (b_z + b_hd) >= (test_z - 9.5) and (b_z - b_hd) <= (test_z + 16.0):
							blocked_ramp = true
							break
					if blocked_ramp:
						break
				if not blocked_ramp:
					chosen_lane = cl
					chosen_z = test_z
					break
			if chosen_lane != -1:
				break
		if chosen_lane != -1:
			var rx_lane: float = LANE_CENTERS[chosen_lane]
			_spawn_jump_ramp_visual(Vector3(rx_lane, 0.0, chosen_z), mat_ramp, mat_hazard)
			_jump_ramps.append({"x": rx_lane, "z": chosen_z, "half_w": 1.78, "half_d": 2.95})
		rz_cur -= rng.randf_range(108.0, 148.0)

	# 中段施工区（400m~850m）生成动态横穿叉车（自动避开跳台前后 20m，绝不堵在跳台入口/落点）
	var mz_cur: float = -(STAGE_2_DIST + 75.0)
	var m_idx: int = 0
	while mz_cur >= -(STAGE_3_DIST - 35.0):
		var near_ramp: bool = false
		for rmp_raw in _jump_ramps:
			if absf(mz_cur - float((rmp_raw as Dictionary)["z"])) < 20.0:
				near_ramp = true
				break
		if not near_ramp:
			var phase: float = rng.randf_range(0.0, TAU)
			var speed_hz: float = rng.randf_range(0.42, 0.62)
			var amp_x: float = rng.randf_range(5.6, 7.2)
			var mnode: Node3D = _spawn_moving_forklift_visual(Vector3(0.0, 0.0, mz_cur), mat_fork_y, mat_dark, mat_rust, mat_beacon)
			_moving_hazards.append({
				"id": m_idx,
				"z": mz_cur,
				"x": 0.0,
				"amp": amp_x,
				"speed": speed_hz,
				"phase": phase,
				"half_w": 1.45,
				"half_d": 1.15,
				"node": mnode,
			})
			m_idx += 1
		mz_cur -= rng.randf_range(95.0, 125.0)

	# 对 1200m 赛道上所有静态路障/道具子节点启用视距剔除并关闭微小装饰件阴影，大幅降低多人渲染压力
	_optimize_prop_subtree(_obstacles_root, 142.0)


func _optimize_prop_subtree(root: Node, _max_dist: float) -> void:
	# 远距裁切由 _cam.far=165m 原生视锥剔除完成；此处仅关闭微小装饰件投影，避免数千节点 visibility_range 在切镜头瞬移时触发 BVH 抖动卡死
	if root == null:
		return
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and mi.mesh != null:
				var aabb: AABB = mi.mesh.get_aabb()
				var max_dim: float = maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
				if max_dim < 0.52:
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for ch in cur.get_children():
			stack.append(ch)


func _make_obstacle_body(pos: Vector3, col_size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.add_to_group("obstacle")
	body.position = pos
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = col_size
	cs.shape = bs
	cs.position = Vector3(0.0, col_size.y * 0.5, 0.0)
	body.add_child(cs)
	_obstacles_root.add_child(body)
	return body


# ---------------------------------------------------------------------------
# 精细程序化工业 Shader、贴地接触阴影与高精度路障/道具/逼真积水构建器
# ---------------------------------------------------------------------------
func _add_contact_shadow(parent: Node3D, sx: float, sz: float, alpha: float = 0.52, y_off: float = 0.015) -> void:
	if not _mat_cache.has("contact_shadow_shader"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform float u_alpha = 0.52;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r2 = dot(p, p);
	float a = exp(-r2 * 2.65) * (1.0 - smoothstep(0.68, 1.0, sqrt(r2)));
	ALBEDO = vec3(0.025, 0.025, 0.03);
	ALPHA = clamp(a * u_alpha, 0.0, 0.82);
}
"""
		_mat_cache["contact_shadow_shader"] = sh
	var key: String = "cshad_%.2f" % alpha
	if not _mat_cache.has(key):
		var sm := ShaderMaterial.new()
		sm.shader = _mat_cache["contact_shadow_shader"] as Shader
		sm.set_shader_parameter("u_alpha", alpha)
		_mat_cache[key] = sm
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(sx, sz)
	mi.mesh = pm
	mi.material_override = _mat_cache[key] as Material
	mi.position = Vector3(0.0, y_off, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _get_hazard_stripe_mat() -> ShaderMaterial:
	if _mat_cache.has("hazard_stripe_shader_mat"):
		return _mat_cache["hazard_stripe_shader_mat"] as ShaderMaterial
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

varying vec3 v_world_pos;
varying vec3 v_local_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 45.32);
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
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float coord = (v_local_pos.x + v_local_pos.z) * 3.8 + v_local_pos.y * 3.2;
	float stripe = smoothstep(0.47, 0.53, fract(coord));
	vec3 yellow_p = vec3(0.84, 0.61, 0.12);
	vec3 black_p = vec3(0.11, 0.115, 0.12);
	vec3 col = mix(black_p, yellow_p, stripe);

	// 工业漆面磕碰掉漆与底部泥尘风化
	float wear = vnoise(v_world_pos.xz * 7.5 + vec2(v_world_pos.y * 9.0, 2.3));
	float chip = smoothstep(0.68, 0.86, wear);
	col = mix(col, vec3(0.28, 0.26, 0.24), chip * 0.62);
	float dirt = smoothstep(0.38, 0.0, v_world_pos.y) * (0.45 + 0.55 * vnoise(v_world_pos.xz * 4.2));
	col = mix(col, vec3(0.19, 0.18, 0.165), dirt * 0.55);

	ALBEDO = col;
	ROUGHNESS = clamp(0.66 + chip * 0.24 + dirt * 0.22, 0.45, 0.96);
	METALLIC = mix(0.06, 0.42, chip);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	_mat_cache["hazard_stripe_shader_mat"] = sm
	return sm


func _get_concrete_barrier_mat() -> ShaderMaterial:
	if _mat_cache.has("concrete_barrier_mat"):
		return _mat_cache["concrete_barrier_mat"] as ShaderMaterial
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world_pos.xz + vec2(v_world_pos.y * 1.4, -v_world_pos.y * 0.9);
	float grain = vnoise(p * 14.0) * 0.55 + vnoise(p * 34.0) * 0.45;
	float stain = vnoise(v_world_pos.xz * 1.8 + vec2(0.0, v_world_pos.y * 2.5));
	float grime = smoothstep(0.45, 0.0, v_world_pos.y) * (0.55 + 0.45 * stain);
	float tire_scuff = smoothstep(0.32, 0.14, abs(v_world_pos.y - 0.28)) * smoothstep(0.58, 0.85, vnoise(p * 5.2));
	vec3 col = mix(vec3(0.50, 0.49, 0.47), vec3(0.36, 0.35, 0.33), stain * 0.55);
	col *= (0.88 + grain * 0.22);
	col = mix(col, vec3(0.20, 0.19, 0.175), grime * 0.58);
	col = mix(col, vec3(0.12, 0.12, 0.125), tire_scuff * 0.48);
	ALBEDO = col;
	ROUGHNESS = clamp(0.86 + grain * 0.10 - tire_scuff * 0.18, 0.65, 0.98);
	METALLIC = 0.02;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	_mat_cache["concrete_barrier_mat"] = sm
	return sm


func _get_boost_pad_shader_mat() -> ShaderMaterial:
	if _mat_cache.has("boost_pad_shader_mat"):
		return _mat_cache["boost_pad_shader_mat"] as ShaderMaterial
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

void fragment() {
	vec2 uv = UV;
	// 工业暗钢防滑格栅
	float slat = smoothstep(0.16, 0.28, abs(fract(uv.y * 26.0) - 0.5));
	float side_rail = smoothstep(0.06, 0.10, uv.x) * smoothstep(0.94, 0.90, uv.x);
	vec3 metal_base = mix(vec3(0.08, 0.085, 0.092), vec3(0.16, 0.17, 0.185), slat);

	// 沿赛道前进方向（-Z，UV.y 从 1 指向 0）流动的高能炽橙双箭头
	float cx = abs(uv.x - 0.5) * 2.0;
	float flow = fract(uv.y * 3.6 + TIME * 1.85 - cx * 0.46);
	float chev = smoothstep(0.08, 0.18, flow) * (1.0 - smoothstep(0.32, 0.44, flow));
	chev *= smoothstep(0.92, 0.72, cx) * side_rail;

	// 两侧微弱导轨灯线
	float rail_line = exp(-pow((cx - 0.86) * 24.0, 2.0));
	float grate_mask = mix(0.32, 1.0, slat);
	float pulse = 0.82 + 0.18 * sin(TIME * 6.0);
	vec3 fire_col = mix(vec3(1.0, 0.34, 0.06), vec3(1.0, 0.72, 0.22), chev * 0.65);

	ALBEDO = mix(metal_base, fire_col * 0.6, chev * 0.55);
	METALLIC = mix(0.78, 0.22, chev);
	ROUGHNESS = mix(0.44, 0.20, chev);
	EMISSION = fire_col * (chev * grate_mask * 1.85 + rail_line * 0.65) * pulse;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	_mat_cache["boost_pad_shader_mat"] = sm
	return sm


func _get_pickup_ring_mat() -> ShaderMaterial:
	if _mat_cache.has("pickup_ring_shader_mat"):
		return _mat_cache["pickup_ring_shader_mat"] as ShaderMaterial
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float ring = exp(-pow((r - 0.80) * 20.0, 2.0));
	float dash = 0.35 + 0.65 * smoothstep(-0.15, 0.25, sin(ang * 8.0 + TIME * 2.8));
	float halo = exp(-pow((r - 0.80) * 5.5, 2.0)) * 0.28;
	ALBEDO = vec3(1.0, 0.68, 0.18) * 1.45;
	ALPHA = clamp((ring * dash + halo) * (0.78 + 0.22 * sin(TIME * 4.2)), 0.0, 0.85);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	_mat_cache["pickup_ring_shader_mat"] = sm
	return sm


func _st_add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_uv(uc)
	st.add_vertex(c)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_uv(uc)
	st.add_vertex(c)
	st.set_uv(ud)
	st.add_vertex(d)


func _get_extruded_profile_mesh(cache_key: String, profile_yz: Array, half_w: float) -> ArrayMesh:
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = profile_yz.size()
	# 侧面带状拉伸（沿 X 从 -half_w 到 +half_w）
	for i in range(n):
		var p0: Vector2 = profile_yz[i] as Vector2
		var p1: Vector2 = profile_yz[(i + 1) % n] as Vector2
		var v00 := Vector3(-half_w, p0.x, p0.y)
		var v01 := Vector3(half_w, p0.x, p0.y)
		var v11 := Vector3(half_w, p1.x, p1.y)
		var v10 := Vector3(-half_w, p1.x, p1.y)
		var u0: float = float(i) / float(n)
		var u1: float = float(i + 1) / float(n)
		_st_add_quad(st, v00, v10, v11, v01, Vector2(0.0, u0), Vector2(0.0, u1), Vector2(1.0, u1), Vector2(1.0, u0))
	# 左右端面封口（三角扇）
	var cy: float = 0.0
	var cz: float = 0.0
	for p_raw in profile_yz:
		var pv: Vector2 = p_raw as Vector2
		cy += pv.x
		cz += pv.y
	cy /= float(n)
	cz /= float(n)
	var c_l := Vector3(-half_w, cy, cz)
	var c_r := Vector3(half_w, cy, cz)
	for i in range(n):
		var p0: Vector2 = profile_yz[i] as Vector2
		var p1: Vector2 = profile_yz[(i + 1) % n] as Vector2
		# 左端面 (-X，Godot 顺时针正面绕序)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(c_l)
		st.set_uv(Vector2(p1.y, p1.x))
		st.add_vertex(Vector3(-half_w, p1.x, p1.y))
		st.set_uv(Vector2(p0.y, p0.x))
		st.add_vertex(Vector3(-half_w, p0.x, p0.y))
		# 右端面 (+X，Godot 顺时针正面绕序)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(c_r)
		st.set_uv(Vector2(p0.y, p0.x))
		st.add_vertex(Vector3(half_w, p0.x, p0.y))
		st.set_uv(Vector2(p1.y, p1.x))
		st.add_vertex(Vector3(half_w, p1.x, p1.y))
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[cache_key] = mesh
	return mesh


func _get_jersey_barrier_mesh() -> ArrayMesh:
	# 真实公路混凝土泽西防撞墩断面（Vector2(y, z) 按外法线顺序排列）
	var prof: Array = [
		Vector2(0.00, 0.42),
		Vector2(0.14, 0.42),
		Vector2(0.36, 0.25),
		Vector2(0.86, 0.14),
		Vector2(0.92, 0.09),
		Vector2(0.92, -0.09),
		Vector2(0.86, -0.14),
		Vector2(0.36, -0.25),
		Vector2(0.14, -0.42),
		Vector2(0.00, -0.42),
	]
	return _get_extruded_profile_mesh("jersey_barrier_v2", prof, 1.18)


func _get_jump_ramp_wedge_mesh() -> ArrayMesh:
	# 实体契形钢斜坡断面（+Z 低入口 0.02m -> -Z 高起跳唇 1.18m）
	var prof: Array = [
		Vector2(0.00, 2.85),
		Vector2(0.05, 2.85),
		Vector2(1.18, -2.75),
		Vector2(1.18, -2.90),
		Vector2(0.00, -2.90),
	]
	return _get_extruded_profile_mesh("jump_ramp_wedge_v2", prof, 1.62)


func _get_curved_banana_mesh() -> ArrayMesh:
	if _mesh_cache.has("curved_banana_v2"):
		return _mesh_cache["curved_banana_v2"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: int = 10
	var segs: int = 10
	var ring_pts: Array = []
	for r_i in range(rings + 1):
		var t: float = float(r_i) / float(rings)
		var ang: float = lerpf(-0.92, 0.92, t)
		var center := Vector3(0.0, sin(ang) * 0.54, (1.0 - cos(ang)) * 0.42 - 0.14)
		var tangent := Vector3(0.0, cos(ang) * 0.54, sin(ang) * 0.42).normalized()
		var side := Vector3.RIGHT
		var normal := side.cross(tangent).normalized()
		var rad: float = 0.032 + sin(t * PI) * 0.105
		var pts: Array[Vector3] = []
		for s_i in range(segs):
			var a: float = float(s_i) * TAU / float(segs)
			# 微微带五棱香蕉截面感
			var ridge: float = 1.0 + 0.06 * cos(a * 5.0)
			pts.append(center + (side * cos(a) + normal * sin(a)) * (rad * ridge))
		ring_pts.append(pts)
	for r_i in range(rings):
		var row0: Array = ring_pts[r_i]
		var row1: Array = ring_pts[r_i + 1]
		var v0: float = float(r_i) / float(rings)
		var v1: float = float(r_i + 1) / float(rings)
		for s_i in range(segs):
			var sn: int = (s_i + 1) % segs
			var u0: float = float(s_i) / float(segs)
			var u1: float = float(s_i + 1) / float(segs)
			_st_add_quad(st, row0[s_i], row0[sn], row1[sn], row1[s_i], Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache["curved_banana_v2"] = mesh
	return mesh


func _get_banana_petal_mesh() -> ArrayMesh:
	if _mesh_cache.has("banana_petal_v2"):
		return _mesh_cache["banana_petal_v2"] as ArrayMesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps: int = 7
	for i in range(steps):
		var t0: float = float(i) / float(steps)
		var t1: float = float(i + 1) / float(steps)
		var z0: float = 0.05 + t0 * 0.62
		var z1: float = 0.05 + t1 * 0.62
		var y0: float = 0.16 * pow(1.0 - t0, 1.5) + 0.03 * sin(t0 * PI) + 0.015
		var y1: float = 0.16 * pow(1.0 - t1, 1.5) + 0.03 * sin(t1 * PI) + 0.015
		var w0: float = 0.065 + sin(t0 * PI) * 0.075
		var w1: float = 0.065 + sin(t1 * PI) * 0.075
		var th: float = 0.022
		# 上表面
		_st_add_quad(st,
			Vector3(-w0, y0 + th, z0), Vector3(w0, y0 + th, z0),
			Vector3(w1, y1 + th, z1), Vector3(-w1, y1 + th, z1),
			Vector2(0.0, t0), Vector2(1.0, t0), Vector2(1.0, t1), Vector2(0.0, t1))
		# 下表面
		_st_add_quad(st,
			Vector3(w0, y0, z0), Vector3(-w0, y0, z0),
			Vector3(-w1, y1, z1), Vector3(w1, y1, z1),
			Vector2(1.0, t0), Vector2(0.0, t0), Vector2(0.0, t1), Vector2(1.0, t1))
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache["banana_petal_v2"] = mesh
	return mesh


func _collect_subtree_meshes(node: Node, acc_xf: Transform3D, groups: Dictionary) -> void:
	for ch in node.get_children():
		if ch is Node3D:
			var ch3 := ch as Node3D
			var ch_xf: Transform3D = acc_xf * ch3.transform
			if ch3 is MeshInstance3D:
				var mi := ch3 as MeshInstance3D
				if mi.mesh != null:
					var surf_cnt: int = mi.mesh.get_surface_count()
					for s_i in range(surf_cnt):
						var mat: Material = mi.get_active_material(s_i)
						if mat == null and mi.mesh != null:
							mat = mi.mesh.surface_get_material(s_i)
						var mk: int = mat.get_instance_id() if mat != null else 0
						if not groups.has(mk):
							groups[mk] = {"mat": mat, "items": []}
						(groups[mk]["items"] as Array).append([mi.mesh, s_i, ch_xf])
			_collect_subtree_meshes(ch3, ch_xf, groups)


func _bake_subtree_to_array_mesh(temp_root: Node3D) -> ArrayMesh:
	var groups: Dictionary = {}
	_collect_subtree_meshes(temp_root, Transform3D.IDENTITY, groups)
	var baked := ArrayMesh.new()
	for mk in groups.keys():
		var g: Dictionary = groups[mk]
		var mat: Material = g.get("mat", null) as Material
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if mat != null:
			st.set_material(mat)
		for item in (g["items"] as Array):
			var m: Mesh = item[0] as Mesh
			var s_i: int = int(item[1])
			var xf: Transform3D = item[2] as Transform3D
			var arrs: Array = (m as ArrayMesh).surface_get_arrays(s_i) if (m is ArrayMesh) else m.get_mesh_arrays()
			if arrs.size() <= Mesh.ARRAY_VERTEX:
				continue
			var verts = arrs[Mesh.ARRAY_VERTEX]
			if not (verts is PackedVector3Array) or (verts as PackedVector3Array).is_empty():
				continue
			var norms = arrs[Mesh.ARRAY_NORMAL] if arrs.size() > Mesh.ARRAY_NORMAL else null
			var uvs = arrs[Mesh.ARRAY_TEX_UV] if arrs.size() > Mesh.ARRAY_TEX_UV else null
			var idxs = arrs[Mesh.ARRAY_INDEX] if arrs.size() > Mesh.ARRAY_INDEX else null
			var has_n: bool = norms is PackedVector3Array and (norms as PackedVector3Array).size() == (verts as PackedVector3Array).size()
			var has_uv: bool = uvs is PackedVector2Array and (uvs as PackedVector2Array).size() == (verts as PackedVector3Array).size()
			var nrm_basis: Basis = xf.basis.inverse().transposed()
			var emit_v := func(vi: int) -> void:
				if has_n:
					st.set_normal((nrm_basis * (norms as PackedVector3Array)[vi]).normalized())
				if has_uv:
					st.set_uv((uvs as PackedVector2Array)[vi])
				st.add_vertex(xf * (verts as PackedVector3Array)[vi])
			if idxs is PackedInt32Array and not (idxs as PackedInt32Array).is_empty():
				var ia := idxs as PackedInt32Array
				for k in range(ia.size()):
					emit_v.call(ia[k])
			else:
				for k in range((verts as PackedVector3Array).size()):
					emit_v.call(k)
		st.commit(baked)
		if mat != null and baked.get_surface_count() > 0:
			baked.surface_set_material(baked.get_surface_count() - 1, mat)
	return baked


func _attach_baked_mesh(parent: Node3D, cache_key: String, builder: Callable, node_name: String = "BakedMesh") -> MeshInstance3D:
	if not _mesh_cache.has(cache_key):
		var tmp := Node3D.new()
		builder.call(tmp)
		var baked: ArrayMesh = _bake_subtree_to_array_mesh(tmp)
		tmp.free()
		_mesh_cache[cache_key] = baked
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = _mesh_cache[cache_key] as ArrayMesh
	mi.visibility_range_end = 155.0
	parent.add_child(mi)
	return mi


func _spawn_obstacle_barricade(pos: Vector3, mat_rust: Material, mat_dark: Material, _mat_hazard: Material, mat_beacon: Material) -> void:
	var body := _make_obstacle_body(pos, Vector3(2.40, 1.35, 0.96))
	_add_contact_shadow(body, 3.05, 1.48, 0.56)
	_attach_baked_mesh(body, "baked_barricade_v1", func(tmp: Node3D) -> void:
		var jersey_mi := MeshInstance3D.new()
		jersey_mi.mesh = _get_jersey_barrier_mesh()
		jersey_mi.material_override = _get_concrete_barrier_mat()
		tmp.add_child(jersey_mi)
		var hazard_smat: Material = _get_hazard_stripe_mat()
		_add_box(tmp, Vector3(2.38, 0.28, 0.08), Vector3(0.0, 1.08, 0.08), hazard_smat)
		_add_box(tmp, Vector3(2.38, 0.28, 0.08), Vector3(0.0, 1.08, -0.08), hazard_smat)
		_add_box(tmp, Vector3(2.42, 0.06, 0.24), Vector3(0.0, 0.93, 0.0), mat_dark)
		_add_box(tmp, Vector3(2.42, 0.05, 0.24), Vector3(0.0, 1.23, 0.0), mat_dark)
		for sx in [-1.06, 1.06]:
			var fsx: float = float(sx)
			_add_box(tmp, Vector3(0.18, 0.08, 0.96), Vector3(fsx, 0.04, 0.0), mat_dark)
			_add_box(tmp, Vector3(0.14, 1.24, 0.16), Vector3(fsx, 0.64, 0.0), mat_rust)
			_add_box(tmp, Vector3(0.18, 0.20, 0.22), Vector3(fsx, 1.24, 0.0), mat_dark)
			_add_cyl(tmp, 0.09, 0.10, 0.18, Vector3(fsx, 1.40, 0.0), mat_beacon, 12)
			_add_cyl(tmp, 0.11, 0.11, 0.04, Vector3(fsx, 1.50, 0.0), mat_dark, 12)
			for cg in [-0.10, 0.10]:
				_add_box(tmp, Vector3(0.025, 0.18, 0.025), Vector3(fsx + float(cg), 1.40, 0.0), mat_dark)
				_add_box(tmp, Vector3(0.025, 0.18, 0.025), Vector3(fsx, 1.40, float(cg)), mat_dark)
	, "BarricadeMesh")


func _spawn_obstacle_barrels(pos: Vector3, mat_r: Material, mat_g: Material, mat_dark: Material) -> void:
	var body := _make_obstacle_body(pos, Vector3(2.16, 1.65, 1.70))
	_add_contact_shadow(body, 2.65, 2.15, 0.56)

	if not _mat_cache.has("wood_pallet"):
		_mat_cache["wood_pallet"] = _pbr_mat(Color("#7a5c3c"), 0.88, 0.04, 512, 0.35, 0.16)
	if not _mat_cache.has("drum_chrome"):
		_mat_cache["drum_chrome"] = _pbr_mat(Color("#b0b5bc"), 0.28, 0.88)
	var mat_wood: Material = _mat_cache["wood_pallet"] as Material
	var mat_cap: Material = _mat_cache["drum_chrome"] as Material
	var mat_warn: Material = _get_hazard_stripe_mat()
	_attach_baked_mesh(body, "baked_barrels_v1", func(tmp: Node3D) -> void:
		for sx in [-0.88, 0.0, 0.88]:
			_add_box(tmp, Vector3(0.14, 0.10, 1.64), Vector3(float(sx), 0.05, 0.0), mat_wood)
		for sz in [-0.68, -0.34, 0.0, 0.34, 0.68]:
			_add_box(tmp, Vector3(2.04, 0.04, 0.22), Vector3(0.0, 0.12, float(sz)), mat_wood)
		var offsets: Array[Vector3] = [
			Vector3(-0.56, 0.68, 0.26),
			Vector3(0.54, 0.68, 0.30),
			Vector3(-0.04, 0.68, -0.40),
			Vector3(-0.06, 1.58, 0.04),
		]
		for i in range(offsets.size()):
			var bmat: Material = mat_r if (i % 2 == 0) else mat_g
			var bp: Vector3 = offsets[i]
			var h_drum: float = 1.06 if i < 3 else 0.78
			var half_h: float = h_drum * 0.5
			_add_cyl(tmp, 0.39, 0.39, h_drum, bp, bmat, 18)
			_add_cyl(tmp, 0.415, 0.415, 0.055, bp + Vector3(0.0, half_h - 0.025, 0.0), mat_dark, 18)
			_add_cyl(tmp, 0.415, 0.415, 0.055, bp + Vector3(0.0, -half_h + 0.025, 0.0), mat_dark, 18)
			_add_cyl(tmp, 0.418, 0.418, 0.05, bp + Vector3(0.0, half_h * 0.34, 0.0), mat_dark, 18)
			_add_cyl(tmp, 0.418, 0.418, 0.05, bp + Vector3(0.0, -half_h * 0.34, 0.0), mat_dark, 18)
			_add_cyl(tmp, 0.36, 0.36, 0.02, bp + Vector3(0.0, half_h + 0.005, 0.0), mat_dark, 18)
			_add_cyl(tmp, 0.055, 0.055, 0.04, bp + Vector3(0.16, half_h + 0.025, 0.08), mat_cap, 10)
			_add_cyl(tmp, 0.032, 0.032, 0.035, bp + Vector3(-0.15, half_h + 0.022, -0.10), mat_cap, 8)
			if i == 3:
				_add_cyl(tmp, 0.405, 0.405, 0.16, bp + Vector3(0.0, 0.06, 0.0), mat_warn, 18)
	, "BarrelsMesh")


func _create_realistic_water_shader_mat(seed_val: float) -> ShaderMaterial:
	if not _mat_cache.has("realistic_water_shader"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float u_time = 0.0;
uniform float u_seed = 0.0;
uniform vec4 u_ripple_0 = vec4(0.0, 0.0, -99.0, 0.0);
uniform vec4 u_ripple_1 = vec4(0.0, 0.0, -99.0, 0.0);
uniform vec4 u_ripple_2 = vec4(0.0, 0.0, -99.0, 0.0);
uniform vec4 u_ripple_3 = vec4(0.0, 0.0, -99.0, 0.0);

varying vec3 v_world_pos;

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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.58;
	for (int i = 0; i < 2; i++) {
		v += a * vnoise(p);
		p = p * 2.05 + vec2(13.7, 7.3);
		a *= 0.42;
	}
	return v;
}

float eval_ripple_h(vec2 wp, vec4 rip, float t_now) {
	float age = t_now - rip.z;
	if (age <= 0.0 || age > 1.85 || rip.w <= 0.001) {
		return 0.0;
	}
	vec2 d = wp - rip.xy;
	float dist = length(d);
	float wave_r = age * 2.9;
	float env = exp(-abs(dist - wave_r) * 3.8) * exp(-age * 1.95) * rip.w;
	return sin((dist - wave_r) * 16.0) * env * 0.055;
}

float water_height(vec2 wp, float t_now) {
	// 双层微风毛细波纹（不同方向与频率，模拟真实公路积水微颤）
	vec2 p1 = wp * 2.6 + vec2(t_now * 0.42, t_now * 0.26);
	vec2 p2 = wp * 5.4 + vec2(-t_now * 0.34, t_now * 0.48);
	float h = (vnoise(p1) - 0.5) * 0.020 + (vnoise(p2) - 0.5) * 0.011;
	h += sin(wp.x * 6.5 + wp.y * 4.2 + t_now * 2.6) * 0.0035;
	h += eval_ripple_h(wp, u_ripple_0, t_now);
	h += eval_ripple_h(wp, u_ripple_1, t_now);
	h += eval_ripple_h(wp, u_ripple_2, t_now);
	h += eval_ripple_h(wp, u_ripple_3, t_now);
	return h;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	vec2 uv_c = (UV - 0.5) * 2.0;

	// 自然不规则液洼轮廓（多层 FBM 扭曲，彻底告别椭圆/圆柱硬边）
	float shape_n = fbm(uv_c * 1.95 + vec2(u_seed, u_seed * 0.63));
	float detail_n = vnoise(wp * 2.4 + vec2(u_seed * 1.7, 3.1));
	float r = length(uv_c) + (shape_n - 0.5) * 0.52 + (detail_n - 0.5) * 0.14;

	// 外圈湿润沥青渗透区（仅压暗并降低粗糙度）+ 内圈真实积水体
	float wet_ring = 1.0 - smoothstep(0.68, 0.96, r);
	if (wet_ring < 0.008) {
		discard;
	}
	float water_mask = 1.0 - smoothstep(0.56, 0.72, r);
	float depth_t = clamp((0.68 - r) * 2.2, 0.0, 1.0);

	// 有限差分计算真实动态水面法线（微风波纹 + 车轮同心涟漪）
	float eps = 0.045;
	float hc = water_height(wp, u_time);
	float hx = water_height(wp + vec2(eps, 0.0), u_time);
	float hz = water_height(wp + vec2(0.0, eps), u_time);
	float slope_k = water_mask * 1.35;
	vec3 n_world = normalize(vec3((hc - hx) / eps * slope_k, 1.0, (hc - hz) / eps * slope_k));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	// 物理菲涅耳反射（非金属水 F0 = 0.02）：掠射角镜面映出天光与日光高光，俯视透出湿润深沥青底
	vec3 v_world = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float ndotv = clamp(dot(n_world, v_world), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);

	vec3 refl_dir = reflect(-v_world, n_world);
	float sky_t = clamp(refl_dir.y, 0.0, 1.0);
	vec3 sky_horizon = vec3(0.71, 0.698, 0.667);
	vec3 sky_top = vec3(0.435, 0.482, 0.529);
	vec3 sky_refl = mix(sky_horizon, sky_top, pow(sky_t, 0.55));
	// 叠加微弱云影与高架桥周边工业剪影层次
	float cloud_band = fbm(refl_dir.xz / max(refl_dir.y + 0.32, 0.15) * 0.9 + vec2(u_time * 0.015, 0.0));
	sky_refl = mix(sky_refl * 0.86, sky_refl * 1.12, smoothstep(0.35, 0.75, cloud_band));

	// 与场景主太阳光（-36°, 38°）严格对齐的水面日光闪烁高光
	vec3 sun_dir = normalize(vec3(0.498, 0.588, 0.638));
	float sun_spec = pow(max(dot(refl_dir, sun_dir), 0.0), 140.0);
	float sun_broad = pow(max(dot(refl_dir, sun_dir), 0.0), 22.0) * 0.14;
	vec3 sun_col = vec3(1.18, 1.10, 0.98) * (sun_spec * 1.45 + sun_broad);

	// 水底湿沥青微浑浊折射色 + 浅边极淡机油虹彩
	vec3 wet_asphalt = vec3(0.055, 0.058, 0.062);
	vec3 deep_water = vec3(0.068, 0.088, 0.098);
	vec3 under_col = mix(wet_asphalt, deep_water, depth_t * 0.72);

	float oil_n = fbm(wp * 1.7 + vec2(u_seed, 4.2));
	vec3 oil_irid = 0.5 + 0.5 * cos(6.2831 * (oil_n * 1.4 + ndotv * 0.9 + vec3(0.0, 0.33, 0.67)));
	float oil_mask = water_mask * (1.0 - depth_t * 0.7) * smoothstep(0.56, 0.78, oil_n) * 0.14;

	vec3 water_col = mix(under_col, sky_refl, clamp(fresnel * 0.92 + 0.08, 0.0, 0.96));
	water_col += oil_irid * oil_mask + sun_col * water_mask;
	// 水面与干沥青交界处的微弱张力亮边（meniscus）
	float meniscus = smoothstep(0.58, 0.64, r) * (1.0 - smoothstep(0.64, 0.71, r)) * 0.10;
	water_col += sky_horizon * meniscus;

	vec3 final_col = mix(wet_asphalt, water_col, water_mask);
	float alpha_wet = wet_ring * 0.54;
	float alpha_water = mix(0.64, 0.92, clamp(fresnel * 0.75 + depth_t * 0.38, 0.0, 1.0));

	ALBEDO = final_col;
	METALLIC = 0.0;
	SPECULAR = mix(0.45, 0.92, water_mask);
	ROUGHNESS = mix(0.26, 0.028, water_mask);
	ALPHA = clamp(mix(alpha_wet, alpha_water, water_mask), 0.0, 0.95);
}
"""
		_mat_cache["realistic_water_shader"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["realistic_water_shader"] as Shader
	sm.set_shader_parameter("u_seed", seed_val)
	sm.set_shader_parameter("u_time", _water_time)
	return sm


func _spawn_water_puddle(pos: Vector3, rx: float, rz: float, seed_val: float = 0.0) -> ShaderMaterial:
	var water_smat: ShaderMaterial = _create_realistic_water_shader_mat(seed_val)
	var mi := MeshInstance3D.new()
	mi.name = "WaterPuddle"
	var pm := PlaneMesh.new()
	pm.size = Vector2(rx * 2.55, rz * 2.55)
	mi.mesh = pm
	mi.material_override = water_smat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_obstacles_root.add_child(mi)
	return water_smat


func _push_water_ripple(wp: Dictionary, wx: float, wz: float, strength: float) -> void:
	if float(wp.get("rip_cd", 0.0)) > 0.0:
		return
	var sm := wp.get("mat", null) as ShaderMaterial
	if sm == null:
		return
	var slot: int = int(wp.get("rip_idx", 0)) % 4
	wp["rip_idx"] = (slot + 1) % 4
	wp["rip_cd"] = 0.11
	sm.set_shader_parameter("u_ripple_%d" % slot, Vector4(wx, wz, _water_time, clampf(strength, 0.35, 1.0)))


func _get_banana_mats() -> Dictionary:
	if not _mat_cache.has("banana_yellow"):
		_mat_cache["banana_yellow"] = _pbr_mat(Color("#d8b434"), 0.52, 0.04, 621, 0.18, 0.14)
		_mat_cache["banana_inner"] = _pbr_mat(Color("#ebe0b5"), 0.78, 0.02, 0, 0.0, 0.0)
		_mat_cache["banana_stem"] = _pbr_mat(Color("#362617"), 0.88, 0.02, 0, 0.0, 0.0)
		_mat_cache["banana_ring"] = _get_pickup_ring_mat()
	return {
		"yellow": _mat_cache["banana_yellow"],
		"inner": _mat_cache["banana_inner"],
		"stem": _mat_cache["banana_stem"],
		"ring": _mat_cache["banana_ring"],
	}


func _spawn_banana_pickup_visual(pos: Vector3) -> Node3D:
	var mats: Dictionary = _get_banana_mats()
	var root := Node3D.new()
	root.name = "BananaPickup"
	root.position = pos
	_obstacles_root.add_child(root)

	var ring_mi := MeshInstance3D.new()
	var rpm := PlaneMesh.new()
	rpm.size = Vector2(1.5, 1.5)
	ring_mi.mesh = rpm
	ring_mi.material_override = mats["ring"]
	ring_mi.position = Vector3(0.0, 0.018, 0.0)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring_mi)

	var spin := Node3D.new()
	spin.name = "SpinNode"
	spin.position = Vector3(0.0, 0.96, 0.0)
	root.add_child(spin)

	var b_mi := MeshInstance3D.new()
	b_mi.mesh = _get_curved_banana_mesh()
	b_mi.material_override = mats["yellow"]
	spin.add_child(b_mi)
	_add_cyl(spin, 0.032, 0.048, 0.12, Vector3(0.0, 0.45, 0.07), mats["stem"], 8).rotation_degrees = Vector3(-42.0, 0.0, 0.0)
	_add_cyl(spin, 0.030, 0.022, 0.06, Vector3(0.0, -0.45, 0.07), mats["stem"], 8).rotation_degrees = Vector3(45.0, 0.0, 0.0)
	return root


func _spawn_banana_peel_visual(pos: Vector3) -> Node3D:
	var mats: Dictionary = _get_banana_mats()
	var root := Node3D.new()
	root.name = "BananaPeel"
	root.position = pos
	_fx_root.add_child(root)
	_add_contact_shadow(root, 1.35, 1.35, 0.36, 0.012)

	# 顶部果蒂 + 4 片自然弧形张开的弯曲香蕉皮瓣
	_add_cyl(root, 0.042, 0.068, 0.17, Vector3(0.0, 0.16, 0.0), mats["stem"], 10)
	var petal_mesh: ArrayMesh = _get_banana_petal_mesh()
	for pi in range(4):
		var ang: float = float(pi) * TAU / 4.0 + 0.35
		var petal_pivot := Node3D.new()
		petal_pivot.rotation.y = ang
		root.add_child(petal_pivot)
		var p_mi := MeshInstance3D.new()
		p_mi.mesh = petal_mesh
		p_mi.material_override = mats["yellow"]
		petal_pivot.add_child(p_mi)
		var inner_mi := MeshInstance3D.new()
		inner_mi.mesh = petal_mesh
		inner_mi.material_override = mats["inner"]
		inner_mi.scale = Vector3(0.74, 0.72, 0.90)
		inner_mi.position = Vector3(0.0, 0.012, 0.02)
		petal_pivot.add_child(inner_mi)
	return root


func _spawn_supply_crate_visual(pos: Vector3) -> Node3D:
	var mats: Dictionary = _get_banana_mats()
	if not _mat_cache.has("crate_frame"):
		_mat_cache["crate_frame"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color("#33363b"), 0.52, 0.76, Vector3(0.5, 0.5, 0.5), 623, 0.32)
		_mat_cache["crate_armor"] = _mp_tex_mat(MP_TEX_METAL_PLATE, Color("#c77d24"), 0.58, 0.42, Vector3(0.6, 0.6, 0.6), 622, 0.28)
		_mat_cache["crate_glow"] = _pbr_mat(Color("#ffd659"), 0.20, 0.08, 0, 0.0, 0.0, Color("#ffae24"), 2.1)
	var root := Node3D.new()
	root.name = "SupplyCrate"
	root.position = pos
	_obstacles_root.add_child(root)
	_add_contact_shadow(root, 1.35, 1.35, 0.38, 0.014)

	# 地面旋转虚线工业拾取环
	var ring_mi := MeshInstance3D.new()
	var rpm := PlaneMesh.new()
	rpm.size = Vector2(1.75, 1.75)
	ring_mi.mesh = rpm
	ring_mi.material_override = mats["ring"]
	ring_mi.position = Vector3(0.0, 0.020, 0.0)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring_mi)

	var spin := Node3D.new()
	spin.name = "SpinNode"
	spin.position = Vector3(0.0, 0.98, 0.0)
	spin.rotation_degrees = Vector3(14.0, 0.0, 14.0)
	root.add_child(spin)

	var mat_fr: Material = _mat_cache["crate_frame"] as Material
	var mat_ar: Material = _mat_cache["crate_armor"] as Material
	var mat_gl: Material = _mat_cache["crate_glow"] as Material

	_attach_baked_mesh(spin, "baked_supply_crate_v1", func(tmp: Node3D) -> void:
		_add_box(tmp, Vector3(0.56, 0.56, 0.56), Vector3.ZERO, mat_gl)
		_add_box(tmp, Vector3(0.72, 0.72, 0.72), Vector3.ZERO, mat_ar)
		for s1 in [-0.36, 0.36]:
			for s2 in [-0.36, 0.36]:
				_add_box(tmp, Vector3(0.80, 0.10, 0.10), Vector3(0.0, float(s1), float(s2)), mat_fr)
				_add_box(tmp, Vector3(0.10, 0.80, 0.10), Vector3(float(s1), 0.0, float(s2)), mat_fr)
				_add_box(tmp, Vector3(0.10, 0.10, 0.80), Vector3(float(s1), float(s2), 0.0), mat_fr)
		_add_box(tmp, Vector3(0.28, 0.28, 0.76), Vector3.ZERO, mat_gl)
		_add_box(tmp, Vector3(0.76, 0.28, 0.28), Vector3.ZERO, mat_gl)
		_add_box(tmp, Vector3(0.28, 0.76, 0.28), Vector3.ZERO, mat_gl)
	, "CrateMesh")
	return root


func _spawn_boost_pad_visual(pos: Vector3, mat_base: Material, mat_glow: Material) -> void:
	var holder := Node3D.new()
	holder.name = "BoostPad"
	holder.position = pos
	_obstacles_root.add_child(holder)

	if not _mat_cache.has("pad_bolt"):
		_mat_cache["pad_bolt"] = _pbr_mat(Color("#7d838a"), 0.34, 0.88)
	var mat_bolt: Material = _mat_cache["pad_bolt"] as Material

	# 铆接重钢外框 + 前后防绊倒斜坡唇边 + 四角锚固螺栓
	_add_box(holder, Vector3(3.26, 0.045, 6.56), Vector3(0.0, 0.015, 0.0), mat_base)
	for sz in [-3.34, 3.34]:
		var lip := _add_box(holder, Vector3(3.22, 0.025, 0.18), Vector3(0.0, 0.010, float(sz)), mat_base)
		lip.rotation_degrees.x = 14.0 if float(sz) > 0.0 else -14.0
	for bx in [-1.52, 1.52]:
		for bz in [-3.16, 0.0, 3.16]:
			_add_cyl(holder, 0.06, 0.06, 0.06, Vector3(float(bx), 0.032, float(bz)), mat_bolt, 8)

	# 嵌入式工业格栅流光板（GPU 自动沿 -Z 流动）
	var deck_mi := MeshInstance3D.new()
	var deck_pm := PlaneMesh.new()
	deck_pm.size = Vector2(2.96, 6.22)
	deck_mi.mesh = deck_pm
	deck_mi.material_override = mat_glow
	deck_mi.position = Vector3(0.0, 0.042, 0.0)
	deck_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(deck_mi)


func _spawn_jump_ramp_visual(pos: Vector3, mat_ramp: Material, _mat_hazard: Material) -> void:
	var holder := Node3D.new()
	holder.name = "JumpRamp"
	holder.position = pos
	_obstacles_root.add_child(holder)
	_add_contact_shadow(holder, 3.85, 6.35, 0.52)

	var mat_hazard: Material = _get_hazard_stripe_mat()
	if not _mat_cache.has("ramp_dark"):
		_mat_cache["ramp_dark"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color("#404347"), 0.58, 0.72, Vector3(0.5, 0.5, 0.5), 412, 0.35)
	var mat_dark: Material = _mat_cache["ramp_dark"] as Material

	# 1. 实体楔形钢跳台主体（彻底替代悬空斜板）
	var wedge_mi := MeshInstance3D.new()
	wedge_mi.mesh = _get_jump_ramp_wedge_mesh()
	wedge_mi.material_override = mat_ramp
	holder.add_child(wedge_mi)

	# 2. 坡面横向防滑钢肋 + 顶部警示起跳唇
	for ti in range(7):
		var frac: float = (float(ti) + 0.5) / 7.0
		var tz: float = lerpf(2.55, -2.45, frac)
		var ty: float = lerpf(0.11, 1.13, frac)
		var rib := _add_box(holder, Vector3(3.06, 0.035, 0.09), Vector3(0.0, ty, tz), mat_dark)
		rib.rotation_degrees.x = 11.4
	_add_box(holder, Vector3(3.32, 0.16, 0.26), Vector3(0.0, 1.14, -2.76), mat_hazard)

	# 3. 两侧防冲出安全侧护栏与加固支撑腿
	for sx in [-1.64, 1.64]:
		var fsx: float = float(sx)
		var rail := _add_box(holder, Vector3(0.10, 0.18, 5.75), Vector3(fsx, 0.68, 0.0), mat_dark)
		rail.rotation_degrees.x = 11.4
		_add_box(holder, Vector3(0.14, 1.24, 0.22), Vector3(fsx, 0.62, -2.74), mat_dark)
		_add_box(holder, Vector3(0.14, 0.72, 0.18), Vector3(fsx, 0.36, -0.55), mat_dark)


func _build_detailed_forklift_mesh(parent: Node3D, mat_y: Material, mat_dark: Material, mat_rust: Material, mat_beacon: Material) -> void:
	if not _mat_cache.has("fork_tire"):
		_mat_cache["fork_tire"] = _pbr_mat(Color("#1d1e20"), 0.88, 0.04, 415, 0.35, 0.25)
	if not _mat_cache.has("fork_rim"):
		_mat_cache["fork_rim"] = _pbr_mat(Color("#8c9198"), 0.36, 0.82)
	if not _mat_cache.has("fork_chrome"):
		_mat_cache["fork_chrome"] = _pbr_mat(Color("#cfd4dc"), 0.18, 0.94)
	if not _mat_cache.has("fork_headlight"):
		_mat_cache["fork_headlight"] = _pbr_mat(Color("#fff1cc"), 0.15, 0.05, 0, 0.0, 0.0, Color("#ffe3a3"), 1.8)
	if not _mat_cache.has("fork_taillight"):
		_mat_cache["fork_taillight"] = _pbr_mat(Color("#c92a1e"), 0.22, 0.05, 0, 0.0, 0.0, Color("#e02b1c"), 1.4)
	var mat_tire: Material = _mat_cache["fork_tire"] as Material
	var mat_rim: Material = _mat_cache["fork_rim"] as Material
	var mat_chrome: Material = _mat_cache["fork_chrome"] as Material
	var mat_hl: Material = _mat_cache["fork_headlight"] as Material
	var mat_tl: Material = _mat_cache["fork_taillight"] as Material
	var mat_hazard: Material = _get_hazard_stripe_mat()

	# 1. 多层次底盘与阶梯式圆润感重型配重尾部 + 散热格栅
	_add_box(parent, Vector3(1.76, 0.32, 2.02), Vector3(0.0, 0.44, 0.16), mat_dark)
	_add_box(parent, Vector3(1.86, 0.56, 1.72), Vector3(0.0, 0.82, 0.08), mat_y)
	# 尾部阶梯配重块 + 警示防撞条 + 散热百叶
	_add_box(parent, Vector3(1.80, 0.62, 0.54), Vector3(0.0, 0.80, 1.06), mat_y)
	_add_box(parent, Vector3(1.66, 0.24, 0.38), Vector3(0.0, 1.16, 1.12), mat_rust)
	_add_box(parent, Vector3(1.84, 0.20, 0.10), Vector3(0.0, 0.64, 1.36), mat_hazard)
	for li in range(4):
		_add_box(parent, Vector3(1.18, 0.05, 0.06), Vector3(0.0, 0.82 + float(li) * 0.09, 1.34), mat_dark)
	for tx in [-0.68, 0.68]:
		_add_box(parent, Vector3(0.20, 0.12, 0.06), Vector3(float(tx), 1.06, 1.34), mat_tl)

	# 2. 驾驶舱座椅、靠背、仪表台与倾斜方向盘
	_add_box(parent, Vector3(0.66, 0.12, 0.58), Vector3(0.0, 1.18, 0.34), mat_tire)
	_add_box(parent, Vector3(0.64, 0.54, 0.12), Vector3(0.0, 1.48, 0.62), mat_tire)
	_add_box(parent, Vector3(0.56, 0.36, 0.28), Vector3(0.0, 1.24, -0.44), mat_dark)
	var steer_col := _add_cyl(parent, 0.04, 0.045, 0.56, Vector3(0.0, 1.46, -0.32), mat_dark, 8)
	steer_col.rotation_degrees.x = -26.0
	var steer_wh := _add_cyl(parent, 0.20, 0.20, 0.04, Vector3(0.0, 1.66, -0.22), mat_tire, 14)
	steer_wh.rotation_degrees.x = -26.0

	# 3. 四柱防滚架（ROPS）+ 顶部格栅护顶 + 笼式琥珀旋转警示灯 + 前照灯
	for sx in [-0.76, 0.76]:
		var fsx: float = float(sx)
		var pf := _add_box(parent, Vector3(0.085, 1.26, 0.085), Vector3(fsx, 1.64, -0.44), mat_dark)
		pf.rotation_degrees.x = -8.0
		_add_box(parent, Vector3(0.085, 1.22, 0.085), Vector3(fsx, 1.62, 0.84), mat_dark)
		_add_box(parent, Vector3(0.08, 0.08, 1.34), Vector3(fsx, 2.22, 0.20), mat_dark)
		# 前照工作灯
		_add_box(parent, Vector3(0.18, 0.14, 0.12), Vector3(fsx, 1.56, -0.58), mat_dark)
		_add_box(parent, Vector3(0.14, 0.10, 0.04), Vector3(fsx, 1.56, -0.64), mat_hl)
	for rz in [-0.42, -0.10, 0.22, 0.54, 0.84]:
		_add_box(parent, Vector3(1.56, 0.06, 0.08), Vector3(0.0, 2.22, float(rz)), mat_dark)
	_add_cyl(parent, 0.12, 0.14, 0.08, Vector3(0.0, 2.28, 0.22), mat_dark, 12)
	_add_cyl(parent, 0.11, 0.12, 0.20, Vector3(0.0, 2.40, 0.22), mat_beacon, 12)
	_add_cyl(parent, 0.12, 0.12, 0.035, Vector3(0.0, 2.51, 0.22), mat_dark, 12)

	# 4. 前置双槽液压门架 + 镀铬顶升油缸 + 货叉架与尖头钢货叉
	for sx in [-0.52, 0.52]:
		var fsx: float = float(sx)
		_add_box(parent, Vector3(0.14, 2.16, 0.18), Vector3(fsx, 1.18, -0.90), mat_dark)
		_add_box(parent, Vector3(0.18, 0.42, 0.10), Vector3(fsx, 0.38, -1.02), mat_rust)
		# 渐薄货叉
		_add_box(parent, Vector3(0.16, 0.075, 0.88), Vector3(fsx, 0.15, -1.38), mat_rust)
		_add_box(parent, Vector3(0.14, 0.04, 0.26), Vector3(fsx, 0.135, -1.88), mat_rust)
	_add_box(parent, Vector3(1.24, 0.12, 0.12), Vector3(0.0, 2.16, -0.90), mat_dark)
	_add_box(parent, Vector3(1.28, 0.14, 0.10), Vector3(0.0, 0.56, -1.00), mat_dark)
	_add_cyl(parent, 0.075, 0.08, 1.56, Vector3(0.0, 1.12, -0.88), mat_dark, 12)
	_add_cyl(parent, 0.048, 0.048, 1.92, Vector3(0.0, 1.24, -0.88), mat_chrome, 12)

	# 5. 四轮橡胶实心胎 + 金属轮毂与轴帽
	for wx in [-0.94, 0.94]:
		for wz in [-0.52, 0.82]:
			var rad: float = 0.42 if float(wz) < 0.0 else 0.35
			var wh := _add_cyl(parent, rad, rad, 0.30, Vector3(float(wx), rad, float(wz)), mat_tire, 16)
			wh.rotation_degrees.z = 90.0
			var rim := _add_cyl(parent, rad * 0.56, rad * 0.56, 0.32, Vector3(float(wx), rad, float(wz)), mat_rim, 14)
			rim.rotation_degrees.z = 90.0
			var hub := _add_cyl(parent, rad * 0.22, rad * 0.22, 0.35, Vector3(float(wx), rad, float(wz)), mat_dark, 10)
			hub.rotation_degrees.z = 90.0


func _spawn_moving_forklift_visual(pos: Vector3, mat_y: Material, mat_dark: Material, mat_rust: Material, mat_beacon: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "MovingForklift"
	root.position = pos
	_obstacles_root.add_child(root)
	_add_contact_shadow(root, 3.35, 2.45, 0.56)

	var inner := Node3D.new()
	inner.name = "Model"
	inner.rotation_degrees.y = 90.0
	root.add_child(inner)
	_attach_baked_mesh(inner, "baked_forklift_v1", func(tmp: Node3D) -> void:
		_build_detailed_forklift_mesh(tmp, mat_y, mat_dark, mat_rust, mat_beacon)
	, "ForkliftMesh")
	return root


func _spawn_wrench_visual(pos: Vector3) -> Node3D:
	if not _mat_cache.has("wrench_steel"):
		_mat_cache["wrench_steel"] = _pbr_mat(Color("#dce2e8"), 0.26, 0.88, 0, 0.0, 0.0, Color("#ff8c38"), 0.55)
	if not _mat_cache.has("wrench_grip"):
		_mat_cache["wrench_grip"] = _pbr_mat(Color("#2a2d32"), 0.62, 0.55)
	var mat_st: Material = _mat_cache["wrench_steel"] as Material
	var mat_gr: Material = _mat_cache["wrench_grip"] as Material
	var root := Node3D.new()
	root.name = "WrenchProj"
	root.position = pos
	_fx_root.add_child(root)

	# 锻钢工字型手柄 + 内凹握槽
	_add_box(root, Vector3(0.16, 0.08, 0.96), Vector3.ZERO, mat_st)
	_add_box(root, Vector3(0.08, 0.095, 0.64), Vector3.ZERO, mat_gr)
	# 前端 U 型开口扳手钳口（左右颚片斜切）
	_add_cyl(root, 0.24, 0.24, 0.11, Vector3(0.0, 0.0, -0.44), mat_st, 14)
	var jaw_l := _add_box(root, Vector3(0.13, 0.11, 0.34), Vector3(-0.18, 0.0, -0.60), mat_st)
	jaw_l.rotation_degrees.y = 14.0
	var jaw_r := _add_box(root, Vector3(0.13, 0.11, 0.34), Vector3(0.18, 0.0, -0.60), mat_st)
	jaw_r.rotation_degrees.y = -14.0
	# 后端梅花环口
	_add_cyl(root, 0.20, 0.20, 0.11, Vector3(0.0, 0.0, 0.48), mat_st, 12)
	_add_cyl(root, 0.10, 0.10, 0.125, Vector3(0.0, 0.0, 0.48), mat_gr, 6)
	return root


func _spawn_emp_wave_visual(pos: Vector3) -> void:
	if _fx_root == null:
		return
	if not _mat_cache.has("emp_wave_shader"):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform float u_alpha = 1.0;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float wave_r = 0.84 + 0.03 * sin(ang * 14.0 + TIME * 18.0);
	float ring = exp(-pow((r - wave_r) * 14.0, 2.0));
	float inner = exp(-pow((r - 0.64) * 10.0, 2.0)) * 0.45;
	float arc = 0.65 + 0.35 * sin(ang * 20.0 - TIME * 24.0);
	vec3 col = mix(vec3(0.12, 0.68, 1.0), vec3(0.76, 0.96, 1.0), ring);
	ALBEDO = col * 2.4;
	ALPHA = clamp((ring * arc + inner) * u_alpha, 0.0, 0.92);
}
"""
		_mat_cache["emp_wave_shader"] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _mat_cache["emp_wave_shader"] as Shader
	sm.set_shader_parameter("u_alpha", 1.0)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.0, 2.0)
	mi.mesh = pm
	mi.material_override = sm
	mi.position = pos + Vector3(0.0, 0.28, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(mi)
	_emp_waves.append({"node": mi, "mat": sm, "life": 0.36, "max_life": 0.36})


func _spawn_obstacle_forklift(pos: Vector3, mat_y: Material, mat_dark: Material, mat_rust: Material) -> void:
	var body := _make_obstacle_body(pos, Vector3(2.16, 2.25, 2.90))
	_add_contact_shadow(body, 2.55, 3.45, 0.58)
	if not _mat_cache.has("forklift_beacon"):
		_mat_cache["forklift_beacon"] = _pbr_mat(Color("#c46939"), 0.36, 0.05, 0, 0.0, 0.0, Color("#d46d2c"), 1.05)
	var mat_beacon: Material = _mat_cache["forklift_beacon"] as Material
	_attach_baked_mesh(body, "baked_forklift_v1", func(tmp: Node3D) -> void:
		_build_detailed_forklift_mesh(tmp, mat_y, mat_dark, mat_rust, mat_beacon)
	, "ForkliftMesh")


# ===========================================================================
# 4. 载具构建：CharacterBody3D + 水平 CapsuleShape3D + 独立 VisualPivot + 官方人物 GLB
# ===========================================================================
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
		push_error("[MPGM][cut-off-chaos] Official character GLB missing (%s); MP_PCK_PATH='%s'." % [MP_CHAR_GLB, OS.get_environment("MP_PCK_PATH")])
		return null
	var res = ResourceLoader.load(MP_CHAR_GLB)
	if not (res is PackedScene):
		push_error("[MPGM][cut-off-chaos] Failed to load official character GLB as PackedScene: %s" % MP_CHAR_GLB)
		return null
	_mp_char_scene_cache = res as PackedScene
	return _mp_char_scene_cache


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
		push_error("[MPGM][cut-off-chaos] Official character rig missing Armature/Skeleton3D")
		return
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


func _mp_setup_anim(rig: Node3D) -> AnimationPlayer:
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


func _build_rider_actor(slot_idx: int, pid: int, nick: String, cust: Array, spawn_pos: Vector3) -> Dictionary:
	var body := CharacterBody3D.new()
	body.name = "Rider_%d" % pid
	body.position = spawn_pos
	body.floor_max_angle = deg_to_rad(45.0)
	body.collision_layer = 2
	body.collision_mask = 1

	var col_shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.62
	cap.height = 2.30
	col_shape.shape = cap
	col_shape.rotation_degrees.x = 90.0
	col_shape.position = Vector3(0.0, 0.64, 0.0)
	body.add_child(col_shape)

	var visual_pivot := Node3D.new()
	visual_pivot.name = "VisualPivot"
	body.add_child(visual_pivot)

	var tint_idx: int = slot_idx % RIDER_TINTS.size()
	var tint: Color = RIDER_TINTS[tint_idx]
	if not _mat_cache.has("bike_frame"):
		_mat_cache["bike_frame"] = _mp_tex_mat(MP_TEX_HEAVY_RUST, Color("#5e4334"), 0.58, 0.78, Vector3(0.8, 0.8, 0.8), 501, 0.36)
		_mat_cache["bike_engine"] = _mp_tex_mat(MP_TEX_DARK_METAL, Color("#3a3a3d"), 0.42, 0.88, Vector3(0.9, 0.9, 0.9), 502, 0.28)
		_mat_cache["bike_tire"] = _pbr_mat(Color("#151517"), 0.90, 0.05)
		_mat_cache["bike_chrome"] = _pbr_mat(Color("#8c8882"), 0.26, 0.92)
		_mat_cache["bike_head_glow"] = _pbr_mat(Color("#ffe5ad"), 0.12, 0.0, 0, 0.0, 0.0, Color("#ffd17a"), 4.2)
		_mat_cache["bike_tail_glow"] = _pbr_mat(Color("#ff2211"), 0.18, 0.0, 0, 0.0, 0.0, Color("#ff1808"), 3.2)
	var tank_key: String = "bike_tank_%d" % tint_idx
	if not _mat_cache.has(tank_key):
		_mat_cache[tank_key] = _mp_tex_mat(MP_TEX_METAL_PLATE, tint.darkened(0.15), 0.42, 0.62, Vector3(0.8, 0.8, 0.8), 503, 0.22)
	var frame_mat := _mat_cache["bike_frame"] as Material
	var engine_mat := _mat_cache["bike_engine"] as Material
	var tank_mat := _mat_cache[tank_key] as Material
	var tire_mat := _mat_cache["bike_tire"] as Material
	var chrome_mat := _mat_cache["bike_chrome"] as Material
	var head_glow := _mat_cache["bike_head_glow"] as Material
	var tail_glow := _mat_cache["bike_tail_glow"] as Material

	# 精细废土重机车：主车架、V 型双缸发动机块、油箱、挡泥板、皮革坐垫、双镀铬排气管
	_add_box(visual_pivot, Vector3(0.46, 0.38, 1.42), Vector3(0.0, 0.54, 0.04), frame_mat)
	_add_box(visual_pivot, Vector3(0.56, 0.32, 0.52), Vector3(0.0, 0.46, -0.05), engine_mat)
	_add_cyl(visual_pivot, 0.13, 0.13, 0.34, Vector3(-0.18, 0.56, -0.14), chrome_mat, 10).rotation_degrees.z = 22.0
	_add_cyl(visual_pivot, 0.13, 0.13, 0.34, Vector3(0.18, 0.56, -0.14), chrome_mat, 10).rotation_degrees.z = -22.0
	_add_box(visual_pivot, Vector3(0.52, 0.30, 0.74), Vector3(0.0, 0.86, -0.28), tank_mat)
	_add_box(visual_pivot, Vector3(0.44, 0.15, 0.74), Vector3(0.0, 0.78, 0.36), tire_mat)
	_add_box(visual_pivot, Vector3(0.36, 0.10, 0.55), Vector3(0.0, 0.76, 0.84), frame_mat) # 后挡泥板

	# 前叉、车把、大灯与尾灯
	var fork_l := _add_cyl(visual_pivot, 0.045, 0.045, 0.96, Vector3(-0.16, 0.72, -0.78), chrome_mat, 10)
	fork_l.rotation_degrees.x = 22.0
	var fork_r := _add_cyl(visual_pivot, 0.045, 0.045, 0.96, Vector3(0.16, 0.72, -0.78), chrome_mat, 10)
	fork_r.rotation_degrees.x = 22.0
	_add_box(visual_pivot, Vector3(1.08, 0.075, 0.075), Vector3(0.0, 1.15, -0.60), chrome_mat)
	_add_cyl(visual_pivot, 0.15, 0.17, 0.20, Vector3(0.0, 0.96, -0.96), head_glow, 14).rotation_degrees.x = 90.0
	_add_box(visual_pivot, Vector3(0.32, 0.12, 0.08), Vector3(0.0, 0.82, 0.92), tail_glow)

	# 双排气管
	var exhaust_l := _add_cyl(visual_pivot, 0.062, 0.078, 1.08, Vector3(-0.34, 0.42, 0.46), chrome_mat, 12)
	exhaust_l.rotation_degrees.x = 82.0
	var exhaust_r := _add_cyl(visual_pivot, 0.062, 0.078, 1.08, Vector3(0.34, 0.42, 0.46), chrome_mat, 12)
	exhaust_r.rotation_degrees.x = 82.0

	# 前后厚重机车轮
	var wheel_f := Node3D.new()
	wheel_f.position = Vector3(0.0, 0.38, -0.96)
	visual_pivot.add_child(wheel_f)
	_add_cyl(wheel_f, 0.38, 0.38, 0.25, Vector3.ZERO, tire_mat, 18).rotation_degrees.z = 90.0
	_add_cyl(wheel_f, 0.20, 0.20, 0.27, Vector3.ZERO, chrome_mat, 12).rotation_degrees.z = 90.0

	var wheel_r := Node3D.new()
	wheel_r.position = Vector3(0.0, 0.40, 0.86)
	visual_pivot.add_child(wheel_r)
	_add_cyl(wheel_r, 0.40, 0.40, 0.32, Vector3.ZERO, tire_mat, 18).rotation_degrees.z = 90.0
	_add_cyl(wheel_r, 0.21, 0.21, 0.34, Vector3.ZERO, chrome_mat, 12).rotation_degrees.z = 90.0

	# 两侧机车脚踏杆（承托官方人物双脚）
	_add_cyl(visual_pivot, 0.032, 0.032, 0.92, Vector3(0.0, 0.34, 0.08), chrome_mat, 10).rotation_degrees.z = 90.0

	# 强制加载《机械狂欢》官方人物 GLB 骑手模型（骑坐于摩托车坐垫上，使用官方骨骼手臂挥拳）
	var anim: AnimationPlayer = null
	var skel: Skeleton3D = null
	var bone_map: Dictionary = {}
	var packed := _mp_load_char_scene()
	if packed != null:
		var inst = packed.instantiate()
		if inst is Node3D:
			var rig := inst as Node3D
			rig.name = "OfficialCharacterRig"
			rig.scale = Vector3(0.36, 0.36, 0.36)
			rig.rotation_degrees = Vector3(0.0, 0.0, 0.0) # 官方模型默认朝向 -Z（正前方赛道）
			rig.position = Vector3(0.0, 0.30, 0.28) # 骨盆准确落坐在摩托车坐垫上
			visual_pivot.add_child(rig)
			_mp_customize(rig, slot_idx, cust)
			anim = rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
			if anim != null:
				anim.stop() # 直接停止自带动画，跳过无用的动画资源加载与复制
			skel = rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
			if skel != null:
				bone_map = _cache_rider_bones(skel)
		else:
			if inst != null:
				inst.free()

	# 头顶昵称
	var lbl := Label3D.new()
	lbl.text = nick if not nick.is_empty() else ("P%d" % (slot_idx + 1))
	lbl.font_size = 34
	lbl.pixel_size = 0.0082
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color.WHITE
	lbl.outline_modulate = Color.BLACK
	lbl.outline_size = 11
	var font = _mp_opt(MP_FONT)
	if font is Font:
		lbl.font = font as Font
	lbl.position = Vector3(0.0, 2.25, 0.18)
	visual_pivot.add_child(lbl)

	_riders_root.add_child(body)
	if skel != null:
		_apply_rider_skeleton_pose(skel, visual_pivot, bone_map, 0.0, 0.0, 0, 0.0)
	return {
		"body": body,
		"pivot": visual_pivot,
		"wheel_f": wheel_f,
		"wheel_r": wheel_r,
		"skel": skel,
		"bones": bone_map,
		"anim": anim,
		"label": lbl,
	}


func _find_bone_any(sk: Skeleton3D, candidates: Array[String], contains_keys: Array[String]) -> int:
	for cand in candidates:
		var idx: int = sk.find_bone(cand)
		if idx >= 0:
			return idx
	var cnt: int = sk.get_bone_count()
	for bi in range(cnt):
		var low: String = sk.get_bone_name(bi).to_lower()
		var all_ok: bool = true
		for k in contains_keys:
			if not low.contains(k):
				all_ok = false
				break
		if all_ok:
			return bi
	return -1


func _cache_rider_bones(sk: Skeleton3D) -> Dictionary:
	var keys: Dictionary = {
		"hips": _find_bone_any(sk, ["hips", "Hips", "pelvis"], ["hip"]),
		"spine": _find_bone_any(sk, ["spine", "Spine"], ["spine"]),
		"chest": _find_bone_any(sk, ["chest", "Chest", "spine.002", "spine.001"], ["chest"]),
		"thigh_l": _find_bone_any(sk, ["thigh.L", "Thigh.L", "upper_leg.L", "LeftUpLeg"], ["thigh", ".l"]),
		"thigh_r": _find_bone_any(sk, ["thigh.R", "Thigh.R", "upper_leg.R", "RightUpLeg"], ["thigh", ".r"]),
		"shin_l": _find_bone_any(sk, ["shin.L", "Shin.L", "calf.L", "lower_leg.L", "LeftLeg"], ["shin", ".l"]),
		"shin_r": _find_bone_any(sk, ["shin.R", "Shin.R", "calf.R", "lower_leg.R", "RightLeg"], ["shin", ".r"]),
		"foot_l": _find_bone_any(sk, ["foot.L", "Foot.L", "LeftFoot"], ["foot", ".l"]),
		"foot_r": _find_bone_any(sk, ["foot.R", "Foot.R", "RightFoot"], ["foot", ".r"]),
		"uarm_l": _find_bone_any(sk, ["upper_arm.L", "UpperArm.L", "LeftArm"], ["upper_arm", ".l"]),
		"uarm_r": _find_bone_any(sk, ["upper_arm.R", "UpperArm.R", "RightArm"], ["upper_arm", ".r"]),
		"farm_l": _find_bone_any(sk, ["forearm.L", "Forearm.L", "lower_arm.L", "LeftForeArm"], ["forearm", ".l"]),
		"farm_r": _find_bone_any(sk, ["forearm.R", "Forearm.R", "lower_arm.R", "RightForeArm"], ["forearm", ".r"]),
		"hand_l": _find_bone_any(sk, ["hand.L", "Hand.L", "LeftHand"], ["hand", ".l"]),
		"hand_r": _find_bone_any(sk, ["hand.R", "Hand.R", "RightHand"], ["hand", ".r"]),
	}
	return keys


func _aim_bone_in_rider_space(sk: Skeleton3D, pivot: Node3D, idx: int, child_idx: int, desired_dir_rider: Vector3, blend: float) -> void:
	if idx < 0 or child_idx < 0 or blend <= 0.001:
		return
	var dir_sk: Vector3 = (sk.global_transform.basis.inverse() * pivot.global_transform.basis * desired_dir_rider).normalized()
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


func _rotate_bone_rider_axis(sk: Skeleton3D, pivot: Node3D, idx: int, axis_rider: Vector3, angle_rad: float) -> void:
	if idx < 0 or absf(angle_rad) < 0.0005:
		return
	var axis_sk: Vector3 = (sk.global_transform.basis.inverse() * pivot.global_transform.basis * axis_rider).normalized()
	if axis_sk.length_squared() < 0.0001:
		return
	var gpose: Transform3D = sk.get_bone_global_pose(idx)
	gpose.basis = Basis(Quaternion(axis_sk, angle_rad)) * gpose.basis
	sk.set_bone_global_pose(idx, gpose)


func _apply_rider_skeleton_pose(sk: Skeleton3D, pivot: Node3D, bone_map: Dictionary, spd_ratio: float, lat_ratio: float, punch_side: int, punch_t: float) -> void:
	if not is_instance_valid(sk) or not is_instance_valid(pivot) or not sk.is_inside_tree() or not pivot.is_inside_tree():
		return
	# 每帧从标准静息姿态起步，避免骨骼旋转累积漂移
	sk.reset_bone_poses()

	var spine_i: int = int(bone_map.get("spine", -1))
	var chest_i: int = int(bone_map.get("chest", -1))
	var thigh_l: int = int(bone_map.get("thigh_l", -1))
	var thigh_r: int = int(bone_map.get("thigh_r", -1))
	var shin_l: int = int(bone_map.get("shin_l", -1))
	var shin_r: int = int(bone_map.get("shin_r", -1))
	var foot_l: int = int(bone_map.get("foot_l", -1))
	var foot_r: int = int(bone_map.get("foot_r", -1))
	var uarm_l: int = int(bone_map.get("uarm_l", -1))
	var uarm_r: int = int(bone_map.get("uarm_r", -1))
	var farm_l: int = int(bone_map.get("farm_l", -1))
	var farm_r: int = int(bone_map.get("farm_r", -1))
	var hand_l: int = int(bone_map.get("hand_l", -1))
	var hand_r: int = int(bone_map.get("hand_r", -1))

	# 1. 上半身骑行前倾（绕骑手局部 +X 轴负向转动即向 -Z 前倾）+ 挥拳时联动扭腰
	var fwd_lean_rad: float = -deg_to_rad(14.0 + spd_ratio * 10.0)
	var twist_rad: float = -float(punch_side) * punch_t * deg_to_rad(32.0)
	_rotate_bone_rider_axis(sk, pivot, spine_i, Vector3.RIGHT, fwd_lean_rad * 0.55)
	_rotate_bone_rider_axis(sk, pivot, spine_i, Vector3.UP, twist_rad * 0.45)
	_rotate_bone_rider_axis(sk, pivot, chest_i, Vector3.RIGHT, fwd_lean_rad * 0.45)
	_rotate_bone_rider_axis(sk, pivot, chest_i, Vector3.UP, twist_rad * 0.55)

	# 2. 双腿跨坐摩托车：大腿朝前下方微张跨过油箱，小腿朝下方微向后踩住脚踏杆
	_aim_bone_in_rider_space(sk, pivot, thigh_l, shin_l, Vector3(-0.34, -0.30, -0.89), 0.96)
	_aim_bone_in_rider_space(sk, pivot, thigh_r, shin_r, Vector3(0.34, -0.30, -0.89), 0.96)
	_aim_bone_in_rider_space(sk, pivot, shin_l, foot_l, Vector3(-0.08, -0.94, 0.32), 0.96)
	_aim_bone_in_rider_space(sk, pivot, shin_r, foot_r, Vector3(0.08, -0.94, 0.32), 0.96)

	# 3. 双手默认前伸握住摩托车车把（-Z 方向）；挥拳时直接控制官方建模的左/右手臂向侧方伸直出拳！
	var l_upper_dir := Vector3(-0.22, -0.30, -0.93).normalized()
	var l_fore_dir := Vector3(0.06, -0.10, -0.99).normalized()
	var r_upper_dir := Vector3(0.22, -0.30, -0.93).normalized()
	var r_fore_dir := Vector3(-0.06, -0.10, -0.99).normalized()

	if punch_t > 0.001 and punch_side < 0:
		# 左键：官方人物左臂向左侧（-X）伸直猛击
		var punch_l_dir := Vector3(-1.0, 0.08, -0.10).normalized()
		l_upper_dir = l_upper_dir.lerp(punch_l_dir, punch_t).normalized()
		l_fore_dir = l_fore_dir.lerp(punch_l_dir, punch_t).normalized()
	elif punch_t > 0.001 and punch_side > 0:
		# 右键：官方人物右臂向右侧（+X）伸直猛击
		var punch_r_dir := Vector3(1.0, 0.08, -0.10).normalized()
		r_upper_dir = r_upper_dir.lerp(punch_r_dir, punch_t).normalized()
		r_fore_dir = r_fore_dir.lerp(punch_r_dir, punch_t).normalized()

	_aim_bone_in_rider_space(sk, pivot, uarm_l, farm_l, l_upper_dir, 0.96)
	_aim_bone_in_rider_space(sk, pivot, farm_l, hand_l, l_fore_dir, 0.98)
	_aim_bone_in_rider_space(sk, pivot, uarm_r, farm_r, r_upper_dir, 0.96)
	_aim_bone_in_rider_space(sk, pivot, farm_r, hand_r, r_fore_dir, 0.98)


# ===========================================================================
# 5. 比赛生命周期：start_round / 种子同步 / 断线处理 / 排名结算
# ===========================================================================
func _clear_dynamic_nodes() -> void:
	if _riders_root != null:
		for ch in _riders_root.get_children():
			ch.queue_free()
	if _fx_root != null:
		for ch in _fx_root.get_children():
			ch.queue_free()
	_riders.clear()
	_scores.clear()
	_remote_inputs.clear()
	_smoke_puffs.clear()
	_water_puffs.clear()
	_water_droplets.clear()
	_confetti_3d.clear()
	_confetti_mmi = null
	_confetti_mm = null
	_finish_celebration_timer = 0.0
	_finish_celebration_acc = 0.0
	_confetti_burst_cd = 0.0
	_confetti_3d_tick = 0
	_spark_rpc_cd = 0.0
	_skel_lod_tick = 0
	_spectate_pid = -1
	_spectate_snap = false
	_spectate_switch_queued = false
	_last_spectate_switch_ms = 0
	_fx_suppress_timer = 0.0
	if _spectate_label != null:
		_spectate_label.visible = false
		_spectate_label.text = ""
	if _confetti_2d != null:
		_confetti_2d.reset_confetti()
	_sparks.clear()
	_slags.clear()
	_impact_lights.clear()
	_scrape_fx_cd.clear()
	_spark_mmi = null
	_spark_mm = null
	_slag_mmi = null
	_slag_mm = null
	_wrench_projectiles.clear()
	_wrench_seq = 0
	_emp_waves.clear()
	_feed_entries.clear()
	_item_roulette_timer = 0.0
	_item_roulette_step_acc = 0.0
	_item_roulette_display = ITEM_NONE
	_item_roulette_target = ITEM_NONE
	_item_roulette_lock_flash = 0.0
	if _item_panel != null:
		_item_panel.visible = false


func _mpgm_bot_ids() -> Dictionary:
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var bots = (meta as Dictionary).get("bots", {})
			if bots is Dictionary:
				return bots as Dictionary
	return {}


@rpc("authority", "call_local", "reliable")
func _rpc_sync_seed(seed_val: int) -> void:
	_round_seed = seed_val
	_build_obstacles_from_seed(seed_val)


@rpc("authority", "call_local", "reliable")
func start_round(roster: Array) -> void:
	_clear_dynamic_nodes()
	_ensure_confetti_system()
	_obstacles_built_seed = -1
	_ended = false
	_active = true
	_countdown_left = COUNTDOWN_TIME
	_race_elapsed = 0.0
	_first_finish_time = -1.0
	_finish_counter = 0
	_net_sync_acc = 0.0
	_shake_trauma = 0.0
	_local_punch_queued = 0
	_local_banana_queued = false

	var has_peer: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
	_is_server_sim = (not has_peer) or multiplayer.is_server()
	_local_pid = multiplayer.get_unique_id() if has_peer else 1

	if _is_server_sim:
		var seed_val: int = int(Time.get_ticks_usec() % 2147483647)
		if seed_val <= 0:
			seed_val = 424242
		if has_peer:
			_rpc_sync_seed.rpc(seed_val)
		else:
			_rpc_sync_seed(seed_val)

	var bot_ids: Dictionary = _mpgm_bot_ids()
	if roster.is_empty():
		return
	var is_offline_peer: bool = has_peer and (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	var active_peers := {1: true}
	if has_peer and not is_offline_peer and multiplayer.is_server():
		for ap in multiplayer.get_peers():
			active_peers[int(ap)] = true
	var count: int = mini(12, maxi(1, roster.size()))
	var per_row: int = mini(6, count)

	for i in range(count):
		var entry: Dictionary = roster[i] as Dictionary
		var pid: int = int(entry.get("network_id", i + 1))
		var nick: String = str(entry.get("nickname", "Rider %d" % (i + 1)))
		var cust_raw = entry.get("customization", [])
		var cust: Array = cust_raw if cust_raw is Array else []

		var row_i: int = i / per_row
		var col_i: int = i % per_row
		var row_cnt: int = mini(per_row, count - row_i * per_row)
		var sx: float = 0.0 if row_cnt <= 1 else lerpf(-7.5, 7.5, float(col_i) / float(row_cnt - 1))
		var sz: float = -1.5 + float(row_i) * 4.2

		var is_local: bool = (pid == _local_pid)
		var is_bot: bool = pid >= 2147480000 or pid < 0 or bot_ids.has(pid) or ((not has_peer or is_offline_peer) and (not is_local)) or (has_peer and not is_offline_peer and multiplayer.is_server() and not is_local and not active_peers.has(pid))
		var built: Dictionary = _build_rider_actor(i, pid, nick, cust, Vector3(sx, 0.05, sz))
		var body := built["body"] as CharacterBody3D
		if is_local:
			body.add_to_group("mpm_local_player")
			body.set_meta("mpm_local_player", true)

		_scores[pid] = 0
		_riders[pid] = {
			"pid": pid,
			"slot": i,
			"nick": nick,
			"is_local": is_local,
			"is_bot": is_bot,
			"disconnected": false,
			"body": body,
			"pivot": built["pivot"],
			"wheel_f": built["wheel_f"],
			"wheel_r": built["wheel_r"],
			"skel": built["skel"],
			"bones": built["bones"],
			"anim": built["anim"],
			"forward_speed": 0.0,
			"lateral_vel": 0.0,
			"lean": 0.0,
			"punch_cd": 0.0,
			"punch_anim": 0.0,
			"punch_side": 0,
			"hit_stun_timer": 0.0,
			"crash_cd": 0.0,
			"slip_timer": 0.0,
			"slip_dir": 1.0,
			"has_banana": false,
			"item_type": ITEM_NONE,
			"banana_slip_timer": 0.0,
			"boost_timer": 0.0,
			"boost_mult": 1.0,
			"nitro_timer": 0.0,
			"draft_charge": 0.0,
			"draft_active": false,
			"slam_cd": 0.0,
			"vel_y": 0.0,
			"airborne": false,
			"ramp_cd": 0.0,
			"on_ramp": false,
			"pad_cd": 0.0,
			"last_attacker_pid": -1,
			"last_attacked_timer": 0.0,
			"smoke_acc": 0.0,
			"finished": false,
			"finish_order": 0,
			"finish_time": 0.0,
			"net_pos": Vector3(sx, 0.05, sz),
			"bot_target_x": sx,
			"bot_think_timer": randf_range(0.10, 0.28),
			"bot_skill": randf_range(0.85, 0.98),
			"bot_persona": i % 3,
		}


func player_disconnected(network_id: int) -> void:
	if _riders.has(network_id):
		var r: Dictionary = _riders[network_id]
		r["disconnected"] = true
		r["is_bot"] = true
		var body := r["body"] as Node3D
		if is_instance_valid(body):
			body.visible = false


# ===========================================================================
# 6. 输入处理（左键向左挥拳，右键向右挥拳）
# ===========================================================================
func _input(event: InputEvent) -> void:
	if not _active or _ended or _countdown_left > 0.0:
		return
	if is_inside_tree() and get_tree().paused:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_local_punch_queued = -1
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_local_punch_queued = 1
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_SPACE:
			if _is_local_finished():
				if is_inside_tree():
					get_viewport().set_input_as_handled()
				var now_ms: int = Time.get_ticks_msec()
				if now_ms - _last_spectate_switch_ms >= SPECTATE_SWITCH_COOLDOWN_MS:
					_last_spectate_switch_ms = now_ms
					_spectate_switch_queued = true
			else:
				_local_banana_queued = true


func _process(_delta: float) -> void:
	if not _active or _ended:
		return
	if _spectate_switch_queued:
		_spectate_switch_queued = false
		if _is_local_finished():
			_cycle_spectate_target()


func _is_local_finished() -> bool:
	if not _riders.has(_local_pid):
		return false
	return bool(_riders[_local_pid].get("finished", false))


func _has_other_spectate_target() -> bool:
	for pid_raw in _riders.keys():
		var pid: int = int(pid_raw)
		if pid == _local_pid:
			continue
		var r: Dictionary = _riders[pid]
		if bool(r.get("disconnected", false)):
			continue
		var b := r.get("body", null) as CharacterBody3D
		if is_instance_valid(b):
			return true
	return false


func _get_spectate_candidates() -> Array[int]:
	# 使用零闭包、零临时 Dictionary 的插入排序（最多 12 人），彻底避免高频连按时的 Callable/GC 分配卡顿
	var racing_pids: Array[int] = []
	var racing_zs: Array[float] = []
	var other_pids: Array[int] = []
	var other_zs: Array[float] = []
	for pid_raw in _riders.keys():
		var pid: int = int(pid_raw)
		if pid == _local_pid:
			continue
		var r: Dictionary = _riders[pid]
		if bool(r.get("disconnected", false)):
			continue
		var b := r.get("body", null) as CharacterBody3D
		if not is_instance_valid(b):
			continue
		var bz: float = b.position.z
		if not bool(r.get("finished", false)):
			var ins: int = racing_zs.size()
			while ins > 0 and bz < racing_zs[ins - 1]:
				ins -= 1
			racing_pids.insert(ins, pid)
			racing_zs.insert(ins, bz)
		else:
			var ins2: int = other_zs.size()
			while ins2 > 0 and bz < other_zs[ins2 - 1]:
				ins2 -= 1
			other_pids.insert(ins2, pid)
			other_zs.insert(ins2, bz)
	return racing_pids if not racing_pids.is_empty() else other_pids


func _cycle_spectate_target() -> void:
	var cands: Array[int] = _get_spectate_candidates()
	if cands.is_empty():
		_spectate_pid = -1
		return
	var cur_idx: int = cands.find(_spectate_pid)
	var next_pid: int = cands[0] if cur_idx < 0 else cands[(cur_idx + 1) % cands.size()]
	if next_pid == _spectate_pid:
		return
	_spectate_pid = next_pid
	_spectate_snap = true
	_fx_suppress_timer = 0.35
	_finish_celebration_timer = 0.0
	if _confetti_2d != null and _confetti_2d.visible:
		_confetti_2d.reset_confetti()


func _resolve_camera_pid() -> int:
	if _is_local_finished() and _spectate_pid != -1 and _riders.has(_spectate_pid):
		var sr: Dictionary = _riders[_spectate_pid]
		var sb := sr.get("body", null) as CharacterBody3D
		if not bool(sr.get("disconnected", false)) and is_instance_valid(sb):
			return _spectate_pid
		# 如果当前观战对象掉线或失效，自动切到下一位仍在比赛的玩家
		var cands: Array[int] = _get_spectate_candidates()
		if not cands.is_empty():
			_spectate_pid = cands[0]
			_spectate_snap = true
			_fx_suppress_timer = 0.25
			return _spectate_pid
		_spectate_pid = -1
	return _local_pid


# ===========================================================================
# 7. 主物理帧循环 + 联机 RPC 同步
# ===========================================================================
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_client_input(throttle: bool, brake: bool, steer: float, punch_side: int, drop_banana: bool) -> void:
	if not _is_server_sim:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _riders.has(sender):
		return
	var prev: Dictionary = _remote_inputs.get(sender, {})
	var queued_punch: int = punch_side if punch_side != 0 else int(prev.get("punch", 0))
	var queued_ban: bool = drop_banana or bool(prev.get("drop_banana", false))
	_remote_inputs[sender] = {
		"throttle": throttle,
		"brake": brake,
		"steer": clampf(steer, -1.0, 1.0),
		"punch": queued_punch,
		"drop_banana": queued_ban,
	}


func _push_event_feed(_msg: String) -> void:
	pass


@rpc("authority", "call_local", "reliable")
func _rpc_event_feed(_msg: String) -> void:
	pass


func _item_display_text(item_t: int) -> String:
	match item_t:
		ITEM_BANANA:
			return "道具：香蕉皮  [空格 后抛阴人]"
		ITEM_WRENCH:
			return "道具：重型扳手  [空格 前抛砸人]"
		ITEM_NITRO:
			return "道具：过载氮气  [空格 霸体冲刺]"
		ITEM_EMP:
			return "道具：电磁脉冲  [空格 震开近身]"
		_:
			return ""


func _get_rider_rank_ratio(pid: int) -> float:
	if not _riders.has(pid) or _riders.size() <= 1:
		return 0.5
	var me: Dictionary = _riders[pid]
	var mb := me["body"] as CharacterBody3D
	if not is_instance_valid(mb):
		return 0.5
	var ahead_cnt: int = 0
	for opid in _riders.keys():
		if opid == pid:
			continue
		var orider: Dictionary = _riders[opid]
		var ob := orider["body"] as CharacterBody3D
		if is_instance_valid(ob) and ob.position.z < mb.position.z:
			ahead_cnt += 1
	return float(ahead_cnt) / float(maxi(1, _riders.size() - 1))


func _roll_item_for_rider(pid: int) -> int:
	# 按排名动态加权：前排偏陷阱/反制，后排偏氮气/前抛扳手
	var rank_ratio: float = _get_rider_rank_ratio(pid)
	var roll: float = randf()
	if rank_ratio <= 0.25:
		if roll < 0.46:
			return ITEM_BANANA
		elif roll < 0.78:
			return ITEM_EMP
		elif roll < 0.92:
			return ITEM_WRENCH
		return ITEM_NITRO
	elif rank_ratio >= 0.60:
		if roll < 0.44:
			return ITEM_NITRO
		elif roll < 0.80:
			return ITEM_WRENCH
		elif roll < 0.92:
			return ITEM_EMP
		return ITEM_BANANA
	else:
		if roll < 0.26:
			return ITEM_BANANA
		elif roll < 0.54:
			return ITEM_WRENCH
		elif roll < 0.78:
			return ITEM_NITRO
		return ITEM_EMP


@rpc("authority", "call_local", "reliable")
func _rpc_pickup_banana(pickup_id: int, picker_pid: int, rolled_item: int = ITEM_BANANA) -> void:
	for i in range(_banana_pickups.size()):
		var bp: Dictionary = _banana_pickups[i]
		if int(bp["id"]) == pickup_id:
			bp["taken"] = true
			var n := bp.get("node", null) as Node3D
			if is_instance_valid(n):
				n.visible = false
			break
	if _riders.has(picker_pid):
		_riders[picker_pid]["item_type"] = rolled_item
		_riders[picker_pid]["has_banana"] = (rolled_item != ITEM_NONE)
		if picker_pid == _local_pid and rolled_item != ITEM_NONE:
			_item_roulette_timer = 0.55
			_item_roulette_step_acc = 0.0
			_item_roulette_target = rolled_item
			_item_roulette_display = ((rolled_item % 4) + 1)
			_item_roulette_lock_flash = 0.0


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_wrench(wrench_id: int, pos: Vector3, owner_pid: int) -> void:
	if _riders.has(owner_pid):
		_riders[owner_pid]["item_type"] = ITEM_NONE
		_riders[owner_pid]["has_banana"] = false
	var wnode: Node3D = _spawn_wrench_visual(pos)
	_wrench_projectiles.append({
		"id": wrench_id,
		"x": pos.x,
		"z": pos.z,
		"owner": owner_pid,
		"life": WRENCH_MAX_LIFE,
		"node": wnode,
	})


@rpc("authority", "call_local", "reliable")
func _rpc_consume_wrench(wrench_id: int, victim_pid: int) -> void:
	for i in range(_wrench_projectiles.size() - 1, -1, -1):
		var wp: Dictionary = _wrench_projectiles[i]
		if int(wp["id"]) == wrench_id:
			var n := wp.get("node", null) as Node3D
			if is_instance_valid(n):
				var v_base := Vector3.ZERO
				if _riders.has(victim_pid):
					v_base = Vector3(0.0, 0.0, -float(_riders[victim_pid]["forward_speed"]) * 0.45)
				_spawn_impact_sparks(n.global_position + Vector3(0.0, 0.15, 0.0), Vector3(0.0, 0.55, 0.85), v_base, 1.25, 32, true, true)
				n.queue_free()
			_wrench_projectiles.remove_at(i)
			break
	if victim_pid == _local_pid:
		_shake_trauma = maxf(_shake_trauma, 0.45)
		if _sfx_punch != null:
			_sfx_punch.play()


@rpc("authority", "call_local", "reliable")
func _rpc_trigger_emp(caster_pid: int, pos: Vector3) -> void:
	if _riders.has(caster_pid):
		_riders[caster_pid]["item_type"] = ITEM_NONE
		_riders[caster_pid]["has_banana"] = false
	_spawn_emp_wave_visual(pos)
	if caster_pid == _local_pid:
		_shake_trauma = maxf(_shake_trauma, 0.25)
		if _sfx_punch != null:
			_sfx_punch.play()


@rpc("authority", "call_local", "reliable")
func _rpc_trigger_nitro(caster_pid: int) -> void:
	if _riders.has(caster_pid):
		_riders[caster_pid]["item_type"] = ITEM_NONE
		_riders[caster_pid]["has_banana"] = false
		_riders[caster_pid]["nitro_timer"] = NITRO_DURATION
		_riders[caster_pid]["boost_timer"] = maxf(float(_riders[caster_pid]["boost_timer"]), NITRO_DURATION)
		_riders[caster_pid]["boost_mult"] = maxf(float(_riders[caster_pid]["boost_mult"]), NITRO_SPEED_MULT)
	if caster_pid == _local_pid:
		_shake_trauma = maxf(_shake_trauma, 0.22)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_banana_peel(peel_id: int, pos: Vector3, owner_pid: int) -> void:
	if _riders.has(owner_pid):
		_riders[owner_pid]["has_banana"] = false
		_riders[owner_pid]["item_type"] = ITEM_NONE
	var pnode: Node3D = _spawn_banana_peel_visual(pos)
	_banana_peels.append({
		"id": peel_id,
		"x": pos.x,
		"z": pos.z,
		"owner": owner_pid,
		"grace": 0.90,
		"node": pnode,
	})


@rpc("authority", "call_local", "reliable")
func _rpc_consume_banana_peel(peel_id: int, victim_pid: int) -> void:
	for i in range(_banana_peels.size() - 1, -1, -1):
		var pl: Dictionary = _banana_peels[i]
		if int(pl["id"]) == peel_id:
			var n := pl.get("node", null) as Node3D
			if is_instance_valid(n):
				n.queue_free()
			_banana_peels.remove_at(i)
			break
	if victim_pid == _local_pid:
		_shake_trauma = maxf(_shake_trauma, 0.38)
		if _sfx_punch != null:
			_sfx_punch.play()


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_state(race_t: float, cd_left: float, states: Dictionary) -> void:
	if _is_server_sim:
		return
	_race_elapsed = race_t
	_countdown_left = cd_left
	for pid_key in states.keys():
		var pid: int = int(pid_key)
		if not _riders.has(pid):
			continue
		var st: Array = states[pid_key]
		var r: Dictionary = _riders[pid]
		r["net_pos"] = Vector3(float(st[0]), float(st[1]), float(st[2]))
		r["forward_speed"] = float(st[3])
		r["lateral_vel"] = float(st[4])
		r["hit_stun_timer"] = float(st[5])
		r["punch_anim"] = float(st[6])
		r["punch_side"] = int(st[7])
		var was_fin_c: bool = bool(r.get("finished", false))
		var now_fin_c: bool = bool(st[8])
		r["finished"] = now_fin_c
		r["finish_order"] = int(st[9])
		if not was_fin_c and now_fin_c:
			_trigger_finish_confetti(Vector3(float(st[0]), float(st[1]), float(st[2])), pid == _local_pid)
		if st.size() >= 12:
			r["has_banana"] = bool(st[10])
			r["banana_slip_timer"] = float(st[11])
		if st.size() >= 16:
			r["item_type"] = int(st[12])
			r["boost_timer"] = float(st[13])
			r["nitro_timer"] = float(st[14])
			r["draft_active"] = bool(st[15])


@rpc("authority", "call_local", "unreliable")
func _rpc_spawn_spark_burst(pos: Vector3, dir: Vector3, base_vel: Vector3, intensity: float, count: int, with_smoke: bool) -> void:
	_spawn_impact_sparks(pos, dir, base_vel, intensity, count, intensity >= 0.85, with_smoke)


@rpc("authority", "call_local", "reliable")
func _rpc_on_punch_hit(attacker_pid: int, victim_pid: int, side: int) -> void:
	if not _riders.has(victim_pid):
		return
	var vr: Dictionary = _riders[victim_pid]
	var vbody := vr["body"] as Node3D
	if is_instance_valid(vbody):
		var hit_pos: Vector3 = vbody.global_position + Vector3(0.0, 0.88, 0.0)
		var spray_dir: Vector3 = Vector3(float(side) if side != 0 else 0.7, 0.35, 0.45)
		if _riders.has(attacker_pid):
			var abody := _riders[attacker_pid]["body"] as Node3D
			if is_instance_valid(abody):
				hit_pos = (abody.global_position + vbody.global_position) * 0.5 + Vector3(0.0, 0.78, 0.0)
				var diff_x: float = vbody.global_position.x - abody.global_position.x
				if absf(diff_x) > 0.05:
					spray_dir.x = signf(diff_x) * 0.85
		var base_vel := Vector3(0.0, 0.0, -float(vr["forward_speed"]) * 0.42)
		var cnt: int = 28 if side == 0 else 22
		var inten: float = 1.15 if side == 0 else 1.0
		_spawn_impact_sparks(hit_pos, spray_dir, base_vel, inten, cnt, true, side == 0)
	if victim_pid == _local_pid or attacker_pid == _local_pid:
		_shake_trauma = maxf(_shake_trauma, 0.42 if victim_pid == _local_pid else 0.22)
		if _sfx_punch != null:
			_sfx_punch.play()
	if side != 0 and _riders.has(attacker_pid):
		var ar: Dictionary = _riders[attacker_pid]
		ar["punch_side"] = side
		ar["punch_anim"] = PUNCH_ANIM_TIME


func _physics_process(delta: float) -> void:
	if not _active or _ended:
		return

	_shake_trauma = maxf(0.0, _shake_trauma - delta * 1.8)
	if _fx_suppress_timer > 0.0:
		_fx_suppress_timer = maxf(0.0, _fx_suppress_timer - delta)
	_step_fx(delta)

	if _countdown_left > 0.0:
		_countdown_left = maxf(0.0, _countdown_left - delta)
		_update_camera(delta)
		_update_hud(delta)
		return

	var loc_throttle: bool = Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var loc_brake: bool = Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	var loc_steer: float = 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		loc_steer -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		loc_steer += 1.0
	var loc_punch: int = _local_punch_queued
	var loc_banana: bool = _local_banana_queued

	var has_peer: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
	if not _is_server_sim:
		if has_peer:
			_input_send_accum += delta
			var base_inp: float = 0.033 if _riders.size() <= 8 else 0.045
			var inp_iv: float = _get_mpgm_interval("get_input_interval", base_inp)
			var has_action: bool = loc_punch != 0 or loc_banana
			if has_action or _input_send_accum >= inp_iv:
				_input_send_accum = 0.0
				_rpc_client_input.rpc_id(1, loc_throttle, loc_brake, loc_steer, loc_punch, loc_banana)
				_local_punch_queued = 0
				_local_banana_queued = false
		else:
			_local_punch_queued = 0
			_local_banana_queued = false
		_race_elapsed += delta
		_step_moving_hazards()
		_step_wrench_projectiles(delta, false)
		for pid in _riders.keys():
			var r: Dictionary = _riders[pid]
			var body := r["body"] as CharacterBody3D
			if is_instance_valid(body):
				body.position = body.position.lerp(r["net_pos"] as Vector3, clampf(delta * 16.0, 0.0, 1.0))
			_update_rider_visuals(r, delta)
		_update_camera(delta)
		_update_hud(delta)
		return

	_local_punch_queued = 0
	_local_banana_queued = false
	_race_elapsed += delta
	_step_moving_hazards()
	_step_wrench_projectiles(delta, true)
	var all_finished: bool = true

	for pid in _riders.keys():
		var r: Dictionary = _riders[pid]
		if bool(r["disconnected"]):
			continue

		var throttle: bool = false
		var brake: bool = false
		var steer: float = 0.0
		var punch_side: int = 0
		var drop_banana: bool = false

		if bool(r["finished"]):
			throttle = false
			brake = true
			steer = 0.0
		elif bool(r["is_local"]):
			throttle = loc_throttle
			brake = loc_brake
			steer = loc_steer
			punch_side = loc_punch
			drop_banana = loc_banana
		elif bool(r["is_bot"]):
			var bot_cmd: Dictionary = _compute_bot_input(r, delta)
			throttle = bool(bot_cmd["throttle"])
			brake = bool(bot_cmd["brake"])
			steer = float(bot_cmd["steer"])
			punch_side = int(bot_cmd["punch"])
			drop_banana = bool(bot_cmd.get("drop_banana", false))
		else:
			var inp: Dictionary = _remote_inputs.get(pid, {})
			throttle = bool(inp.get("throttle", false))
			brake = bool(inp.get("brake", false))
			steer = float(inp.get("steer", 0.0))
			punch_side = int(inp.get("punch", 0))
			drop_banana = bool(inp.get("drop_banana", false))
			if _remote_inputs.has(pid):
				_remote_inputs[pid]["punch"] = 0
				_remote_inputs[pid]["drop_banana"] = false

		_step_rider_physics(r, throttle, brake, steer, punch_side, drop_banana, delta)
		if not bool(r["finished"]):
			all_finished = false

	_apply_rider_separation(delta)

	for pid in _riders.keys():
		_update_rider_visuals(_riders[pid], delta)

	if has_peer:
		_net_sync_acc += delta
		var base_snap: float = NET_SYNC_INTERVAL if _riders.size() <= 8 else 0.066
		var snap_iv: float = _get_mpgm_interval("get_snapshot_interval", base_snap)
		if _net_sync_acc >= snap_iv:
			_net_sync_acc = 0.0
			var pack: Dictionary = {}
			for pid in _riders.keys():
				var r: Dictionary = _riders[pid]
				var b := r["body"] as CharacterBody3D
				var p: Vector3 = b.position if is_instance_valid(b) else Vector3.ZERO
				pack[pid] = [
					p.x, p.y, p.z,
					float(r["forward_speed"]),
					float(r["lateral_vel"]),
					float(r["hit_stun_timer"]),
					float(r["punch_anim"]),
					int(r["punch_side"]),
					bool(r["finished"]),
					int(r["finish_order"]),
					bool(r["has_banana"]),
					float(r["banana_slip_timer"]),
					int(r["item_type"]),
					float(r["boost_timer"]),
					float(r["nitro_timer"]),
					bool(r["draft_active"]),
				]
			_rpc_sync_state.rpc(_race_elapsed, _countdown_left, pack)

	_update_camera(delta)
	_update_hud(delta)

	var grace_expired: bool = (_first_finish_time >= 0.0) and ((_race_elapsed - _first_finish_time) >= POST_FIRST_FINISH_GRACE)
	if all_finished or grace_expired or _race_elapsed >= ROUND_TIME:
		_finalize_round()


# ===========================================================================
# 8. 单辆摩托街机物理、撞停惩罚与严格局部坐标贴身挥拳
# ===========================================================================
func _step_moving_hazards() -> void:
	for hi in range(_moving_hazards.size()):
		var hz: Dictionary = _moving_hazards[hi]
		var nx: float = sin(_race_elapsed * float(hz["speed"]) + float(hz["phase"])) * float(hz["amp"])
		var prev_x: float = float(hz["x"])
		hz["x"] = nx
		var hnode := hz.get("node", null) as Node3D
		if is_instance_valid(hnode):
			hnode.position.x = nx
			var model := hnode.get_node_or_null("Model") as Node3D
			if model != null and absf(nx - prev_x) > 0.0005:
				model.rotation_degrees.y = -90.0 if nx > prev_x else 90.0


func _step_wrench_projectiles(delta: float, check_hits: bool = true) -> void:
	var has_peer: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
	for wi in range(_wrench_projectiles.size() - 1, -1, -1):
		var wp: Dictionary = _wrench_projectiles[wi]
		wp["life"] = float(wp["life"]) - delta
		wp["z"] = float(wp["z"]) - WRENCH_SPEED * delta
		var wnode := wp.get("node", null) as Node3D
		if is_instance_valid(wnode):
			wnode.position = Vector3(float(wp["x"]), 0.95, float(wp["z"]))
			wnode.rotate_y(delta * 16.0)
		var hit_pid: int = -1
		var owner_pid: int = int(wp["owner"])
		if check_hits:
			for pid in _riders.keys():
				if pid == owner_pid:
					continue
				var vr: Dictionary = _riders[pid]
				if bool(vr["disconnected"]) or bool(vr["finished"]):
					continue
				var vb := vr["body"] as CharacterBody3D
				if not is_instance_valid(vb) or vb.position.y > 1.35:
					continue
				var dx: float = vb.position.x - float(wp["x"])
				var dz: float = vb.position.z - float(wp["z"])
				if (dx * dx + dz * dz) <= (WRENCH_HIT_RADIUS * WRENCH_HIT_RADIUS):
					hit_pid = pid
					break
		if hit_pid != -1:
			var victim: Dictionary = _riders[hit_pid]
			if float(victim["nitro_timer"]) <= 0.0:
				victim["forward_speed"] = minf(float(victim["forward_speed"]) * WRENCH_SPEED_MULT, MAX_FORWARD_SPEED * 0.30)
				victim["hit_stun_timer"] = maxf(float(victim["hit_stun_timer"]), WRENCH_HIT_STUN)
				victim["last_attacker_pid"] = owner_pid
				victim["last_attacked_timer"] = 1.6
			var wid: int = int(wp["id"])
			var anick: String = str(_riders[owner_pid]["nick"]) if _riders.has(owner_pid) else "车手"
			var vnick: String = str(victim["nick"])
			_push_event_feed("%s 甩出扳手砸翻了 %s！" % [anick, vnick])
			if has_peer:
				_rpc_consume_wrench.rpc(wid, hit_pid)
			else:
				_rpc_consume_wrench(wid, hit_pid)
		elif float(wp["life"]) <= 0.0 or float(wp["z"]) < FINISH_Z - 10.0:
			if is_instance_valid(wnode):
				wnode.queue_free()
			_wrench_projectiles.remove_at(wi)


func _step_rider_physics(r: Dictionary, throttle: bool, brake: bool, steer: float, punch_side: int, drop_banana: bool, delta: float) -> void:
	var body := r["body"] as CharacterBody3D
	if not is_instance_valid(body):
		return

	r["punch_cd"] = maxf(0.0, float(r["punch_cd"]) - delta)
	r["punch_anim"] = maxf(0.0, float(r["punch_anim"]) - delta)
	r["hit_stun_timer"] = maxf(0.0, float(r["hit_stun_timer"]) - delta)
	r["crash_cd"] = maxf(0.0, float(r["crash_cd"]) - delta)
	r["slip_timer"] = maxf(0.0, float(r["slip_timer"]) - delta)
	r["banana_slip_timer"] = maxf(0.0, float(r["banana_slip_timer"]) - delta)
	r["boost_timer"] = maxf(0.0, float(r["boost_timer"]) - delta)
	r["nitro_timer"] = maxf(0.0, float(r["nitro_timer"]) - delta)
	r["slam_cd"] = maxf(0.0, float(r["slam_cd"]) - delta)
	r["ramp_cd"] = maxf(0.0, float(r["ramp_cd"]) - delta)
	r["pad_cd"] = maxf(0.0, float(r["pad_cd"]) - delta)
	r["last_attacked_timer"] = maxf(0.0, float(r["last_attacked_timer"]) - delta)
	if float(r["boost_timer"]) <= 0.0:
		r["boost_mult"] = 1.0

	# 检测是否驶过积水滩 -> 触发轻微打滑、小幅降速与实时水面涟漪
	var in_water: bool = false
	var hit_puddle_idx: int = -1
	for wp_idx in range(_water_puddles.size()):
		var wp: Dictionary = _water_puddles[wp_idx]
		var dx_w: float = (body.position.x - float(wp["x"])) / maxf(0.5, float(wp["rx"]))
		var dz_w: float = (body.position.z - float(wp["z"])) / maxf(0.5, float(wp["rz"]))
		if (dx_w * dx_w + dz_w * dz_w) <= 1.05:
			in_water = true
			hit_puddle_idx = wp_idx
			break
	if hit_puddle_idx >= 0 and not (bool(r["airborne"]) or body.position.y > 0.25) and float(r["forward_speed"]) > 2.5:
		_push_water_ripple(_water_puddles[hit_puddle_idx], body.position.x, body.position.z, float(r["forward_speed"]) / MAX_FORWARD_SPEED)
	var is_airborne: bool = bool(r["airborne"]) or body.position.y > 0.25
	var nitro_on: bool = float(r["nitro_timer"]) > 0.0
	if in_water and not is_airborne and not nitro_on and float(r["forward_speed"]) > 4.0:
		if float(r["slip_timer"]) <= 0.05:
			r["slip_dir"] = -1.0 if (randf() < 0.5) else 1.0
		r["slip_timer"] = WATER_SLIP_DURATION

	# 尾流吸气（Drafting）检测：紧跟前车正后方自动蓄能提速，把车群吸回贴身肉搏
	var drafting_now: bool = false
	var my_pid_d: int = int(r["pid"])
	if float(r["forward_speed"]) > 13.0 and not bool(r["finished"]):
		for opid in _riders.keys():
			if opid == my_pid_d:
				continue
			var orider: Dictionary = _riders[opid]
			if bool(orider["disconnected"]) or bool(orider["finished"]):
				continue
			var ob := orider["body"] as CharacterBody3D
			if not is_instance_valid(ob):
				continue
			var dz_ahead: float = body.position.z - ob.position.z
			if dz_ahead >= DRAFT_DIST_MIN and dz_ahead <= DRAFT_DIST_MAX and absf(body.position.x - ob.position.x) <= DRAFT_MAX_X:
				drafting_now = true
				break
	if drafting_now:
		r["draft_charge"] = minf(DRAFT_CHARGE_TIME, float(r["draft_charge"]) + delta)
	else:
		r["draft_charge"] = maxf(0.0, float(r["draft_charge"]) - delta * 1.4)
	var draft_active: bool = float(r["draft_charge"]) >= (DRAFT_CHARGE_TIME * 0.65)
	r["draft_active"] = draft_active

	# 加速带检测
	if not is_airborne and float(r["pad_cd"]) <= 0.0 and not bool(r["finished"]):
		for pi in range(_boost_pads.size()):
			var pad: Dictionary = _boost_pads[pi]
			if absf(body.position.x - float(pad["x"])) <= float(pad["half_w"]) and absf(body.position.z - float(pad["z"])) <= float(pad["half_d"]):
				r["pad_cd"] = 0.65
				r["boost_timer"] = maxf(float(r["boost_timer"]), BOOST_PAD_DURATION)
				r["boost_mult"] = maxf(float(r["boost_mult"]), BOOST_PAD_MULT)
				if bool(r["is_local"]):
					_shake_trauma = maxf(_shake_trauma, 0.16)
				break

	# 实体斜坡跳台爬坡与顶端起飞检测：顺着跳台坡面真实抬升车身（0.05m -> 1.18m），冲到顶端唇边高高飞跃！
	var on_ramp_now: bool = false
	var ramp_deck_y: float = 0.0
	if not bool(r["finished"]):
		for ri in range(_jump_ramps.size()):
			var rmp: Dictionary = _jump_ramps[ri]
			var rx_d: float = absf(body.position.x - float(rmp["x"]))
			var rz_rel: float = body.position.z - float(rmp["z"])
			if rx_d <= float(rmp["half_w"]) and rz_rel <= 2.95 and rz_rel >= -2.95:
				var ramp_t: float = clampf((2.85 - rz_rel) / 5.60, 0.0, 1.0)
				var target_deck_y: float = lerpf(0.05, 1.18, ramp_t)
				if not bool(r["airborne"]) or body.position.y <= target_deck_y + 0.35:
					on_ramp_now = true
					ramp_deck_y = target_deck_y
					r["airborne"] = false
					r["vel_y"] = 0.0
					if ramp_t >= 0.86 and float(r["ramp_cd"]) <= 0.0 and float(r["forward_speed"]) > 4.5:
						on_ramp_now = false
						r["ramp_cd"] = 1.15
						var spd_k_r: float = clampf(float(r["forward_speed"]) / MAX_FORWARD_SPEED, 0.25, 1.15)
						r["vel_y"] = lerpf(6.8, RAMP_LAUNCH_VY + 1.8, spd_k_r)
						r["airborne"] = true
						body.position.y = maxf(body.position.y, 1.22)
						r["boost_timer"] = maxf(float(r["boost_timer"]), RAMP_BOOST_DURATION)
						r["boost_mult"] = maxf(float(r["boost_mult"]), RAMP_BOOST_MULT)
						if bool(r["is_local"]):
							_shake_trauma = maxf(_shake_trauma, 0.22)
				break
	r["on_ramp"] = on_ramp_now

	var fwd: float = float(r["forward_speed"])
	var banana_slipping: bool = float(r["banana_slip_timer"]) > 0.0 and not nitro_on
	var stunned: bool = (float(r["hit_stun_timer"]) > 0.0 or banana_slipping) and not nitro_on
	var max_spd: float = MAX_FORWARD_SPEED * (float(r["bot_skill"]) if bool(r["is_bot"]) else 1.0)
	if float(r["boost_timer"]) > 0.0:
		max_spd *= maxf(1.0, float(r["boost_mult"]))
	if draft_active:
		var d_bonus: float = DRAFT_FINAL_BONUS if (-body.position.z) >= STAGE_3_DIST else DRAFT_SPEED_BONUS
		max_spd *= (1.0 + d_bonus)

	var eff_accel: float = ACCEL_RATE * (1.45 if (float(r["boost_timer"]) > 0.0 or draft_active) else 1.0)
	if brake:
		fwd = maxf(0.0, fwd - BRAKE_DECEL * delta)
	elif throttle and not stunned:
		fwd = minf(max_spd, fwd + eff_accel * delta)
	else:
		fwd = maxf(0.0, fwd - COAST_DECEL * delta)
	if fwd > max_spd:
		fwd = lerpf(fwd, max_spd, clampf(delta * 3.2, 0.0, 1.0))

	var is_slipping: bool = (float(r["slip_timer"]) > 0.0 or banana_slipping) and not nitro_on and not is_airborne
	if is_slipping and fwd > 5.0:
		# 驶过积水滩：速度略微下降一点点（不会骤停），并施加横向水滑漂移感
		var water_cap: float = max_spd * WATER_SPEED_CAP_RATIO
		fwd = maxf(fwd - (fwd * WATER_SPEED_DRAG) * delta, minf(fwd, water_cap))
		if fwd > water_cap:
			fwd = lerpf(fwd, water_cap, clampf(delta * 3.5, 0.0, 1.0))

	var speed_t: float = clampf(fwd / SPEED_FOR_FULL_LAT, 0.0, 1.0)
	var lat_cap: float = lerpf(LATERAL_SPEED_SLOW, LATERAL_SPEED_FAST, speed_t)
	var target_lat: float = clampf(steer, -1.0, 1.0) * lat_cap
	if is_slipping and fwd > 4.0:
		var slip_wave: float = sin(float(r["slip_timer"]) * 14.0) * 0.45 + 0.55
		target_lat = target_lat * 0.72 + float(r["slip_dir"]) * WATER_DRIFT_SPEED * slip_wave
	var lat_resp: float = 5.0 if is_slipping else 12.0
	var lat_vel: float = lerpf(float(r["lateral_vel"]), target_lat, clampf(delta * lat_resp, 0.0, 1.0))

	var vy: float = float(r["vel_y"])
	if on_ramp_now:
		body.position.y = maxf(ramp_deck_y, lerpf(body.position.y, ramp_deck_y, clampf(delta * 26.0, 0.0, 1.0)))
		vy = 0.0
	elif bool(r["airborne"]) or body.position.y > 0.05:
		vy -= RAMP_GRAVITY * delta
		body.position.y += vy * delta
		if body.position.y <= 0.0:
			body.position.y = 0.0
			vy = 0.0
			r["airborne"] = false
			if bool(r["is_local"]):
				_shake_trauma = maxf(_shake_trauma, 0.14)
	r["vel_y"] = vy

	# 爬坡或空中飞跃时平滑沿坡/空中前进（不被地面 -9.8 重力拉回 y=0）
	if on_ramp_now:
		body.position.x += lat_vel * delta
		body.position.z -= fwd * delta
	elif bool(r["airborne"]) and body.position.y > 0.45:
		body.position.x += lat_vel * delta
		body.position.z -= fwd * delta
	else:
		body.velocity = Vector3(lat_vel, -9.8 if not body.is_on_floor() else 0.0, -fwd)
		body.move_and_slide()

	var clamped_x: float = clampf(body.position.x, -TRACK_HALF_W + 0.85, TRACK_HALF_W - 0.85)
	if absf(body.position.x - clamped_x) > 0.001:
		body.position.x = clamped_x
		lat_vel = 0.0
	body.position.y = maxf(0.0, body.position.y)

	var hit_obs_front: bool = false
	var hit_obs_side: bool = false
	if not (bool(r["airborne"]) and body.position.y > 0.45):
		for ci in range(body.get_slide_collision_count()):
			var col: KinematicCollision3D = body.get_slide_collision(ci)
			var collider := col.get_collider()
			if collider is Node and (collider as Node).is_in_group("obstacle"):
				var nrm: Vector3 = col.get_normal()
				if nrm.z > 0.45:
					hit_obs_front = true
					if fwd > 4.0 and float(r["crash_cd"]) <= 0.0:
						r["crash_cd"] = 0.35
						var crash_inten: float = clampf(fwd / 26.0, 0.65, 1.55)
						var crash_pos: Vector3 = body.global_position + Vector3(0.0, 0.58, -0.95)
						_emit_spark_burst_synced(crash_pos, Vector3(0.0, 0.48, 0.92), Vector3(lat_vel * 0.3, 0.0, -fwd * 0.18), crash_inten, int(22 + crash_inten * 14.0), true)
						if bool(r["is_local"]):
							_shake_trauma = maxf(_shake_trauma, 0.42)
							if _sfx_punch != null:
								_sfx_punch.play()
						# 地形杀判定：刚被对手别车/挥拳命中 1.6s 内撞上路障
						var killer_pid: int = int(r["last_attacker_pid"])
						if float(r["last_attacked_timer"]) > 0.0 and killer_pid != -1 and _riders.has(killer_pid):
							r["last_attacked_timer"] = 0.0
							var kr: Dictionary = _riders[killer_pid]
							kr["boost_timer"] = maxf(float(kr["boost_timer"]), 1.15)
							kr["boost_mult"] = maxf(float(kr["boost_mult"]), PUNCH_BOOST_MULT)
							_push_event_feed("%s 把 %s 硬生生别进了路障！" % [str(kr["nick"]), str(r["nick"])])
					fwd = 0.0
					body.position.z += 0.32
					break
				elif absf(nrm.x) > 0.5:
					hit_obs_side = true
					if fwd > 5.5:
						var skey: String = "obs_%d" % int(r["pid"])
						if float(_scrape_fx_cd.get(skey, 0.0)) <= 0.0:
							_scrape_fx_cd[skey] = 0.045
							var side_x: float = -signf(nrm.x) * 0.58
							_spawn_scrape_sparks(body.global_position + Vector3(side_x, 0.42, 0.15), Vector3(signf(nrm.x) * 0.55, 0.32, 0.95), Vector3(0.0, 0.0, -fwd * 0.35), clampf(fwd / 30.0, 0.45, 1.0))

		# 动态横穿叉车碰撞判定
		if not hit_obs_front and float(r["crash_cd"]) <= 0.0 and not bool(r["finished"]):
			for hi in range(_moving_hazards.size()):
				var hz: Dictionary = _moving_hazards[hi]
				if absf(body.position.z - float(hz["z"])) <= (float(hz["half_d"]) + 0.85) and absf(body.position.x - float(hz["x"])) <= (float(hz["half_w"]) + 0.65):
					hit_obs_front = true
					r["crash_cd"] = 0.55
					fwd = 0.0
					body.position.z = float(hz["z"]) + float(hz["half_d"]) + 1.15
					r["hit_stun_timer"] = maxf(float(r["hit_stun_timer"]), 0.45)
					_emit_spark_burst_synced(body.global_position + Vector3(0.0, 0.62, -0.95), Vector3(0.0, 0.52, 0.88), Vector3(0.0, 0.0, -fwd * 0.15), 1.45, 36, true)
					if bool(r["is_local"]):
						_shake_trauma = maxf(_shake_trauma, 0.48)
						if _sfx_punch != null:
							_sfx_punch.play()
					_push_event_feed("%s 迎头撞上了施工横穿叉车！" % str(r["nick"]))
					break

	# 极端贴边兜底：若低速时侧面擦挂障碍且玩家正在按 A/D 试图脱困，自动轻推退离障碍边缘
	if not hit_obs_front and hit_obs_side and fwd < 2.5 and absf(steer) > 0.05:
		body.position.z += 2.2 * delta

	r["forward_speed"] = fwd
	r["lateral_vel"] = lat_vel

	if not bool(r["finished"]) and body.position.z <= FINISH_Z:
		_finish_counter += 1
		r["finished"] = true
		r["finish_order"] = _finish_counter
		r["finish_time"] = _race_elapsed
		if _first_finish_time < 0.0:
			_first_finish_time = _race_elapsed
		_trigger_finish_confetti(body.global_position, bool(r["is_local"]))

	if punch_side != 0 and float(r["punch_cd"]) <= 0.0 and not bool(r["finished"]):
		_execute_punch(r, punch_side)

	# 拾取赛道上的工业补给箱（按当前排名动态抽取 4 种道具之一）
	var my_pid: int = int(r["pid"])
	var has_peer: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
	if int(r["item_type"]) == ITEM_NONE and not bool(r["finished"]):
		for bp_idx in range(_banana_pickups.size()):
			var bp: Dictionary = _banana_pickups[bp_idx]
			if bool(bp["taken"]):
				continue
			var dx_b: float = body.position.x - float(bp["x"])
			var dz_b: float = body.position.z - float(bp["z"])
			if (dx_b * dx_b + dz_b * dz_b) <= (BANANA_PICKUP_RADIUS * BANANA_PICKUP_RADIUS):
				var rolled: int = _roll_item_for_rider(my_pid)
				if has_peer:
					_rpc_pickup_banana.rpc(int(bp["id"]), my_pid, rolled)
				else:
					_rpc_pickup_banana(int(bp["id"]), my_pid, rolled)
				break

	# 按空格施放当前道具（香蕉皮 / 重型扳手 / 过载氮气 / 电磁脉冲）
	var cur_item: int = int(r["item_type"])
	if drop_banana and cur_item != ITEM_NONE and not bool(r["finished"]):
		if cur_item == ITEM_BANANA:
			_banana_peel_seq += 1
			var drop_pos := Vector3(body.position.x, 0.02, body.position.z + 1.85)
			if has_peer:
				_rpc_spawn_banana_peel.rpc(_banana_peel_seq, drop_pos, my_pid)
			else:
				_rpc_spawn_banana_peel(_banana_peel_seq, drop_pos, my_pid)
		elif cur_item == ITEM_WRENCH:
			_wrench_seq += 1
			var launch_pos := Vector3(body.position.x, 0.95, body.position.z - 2.2)
			if has_peer:
				_rpc_spawn_wrench.rpc(_wrench_seq, launch_pos, my_pid)
			else:
				_rpc_spawn_wrench(_wrench_seq, launch_pos, my_pid)
		elif cur_item == ITEM_NITRO:
			if has_peer:
				_rpc_trigger_nitro.rpc(my_pid)
			else:
				_rpc_trigger_nitro(my_pid)
			_push_event_feed("%s 开启过载氮气狂飙！" % str(r["nick"]))
		elif cur_item == ITEM_EMP:
			if has_peer:
				_rpc_trigger_emp.rpc(my_pid, body.global_position)
			else:
				_rpc_trigger_emp(my_pid, body.global_position)
			var emp_hits: int = 0
			for opid in _riders.keys():
				if opid == my_pid:
					continue
				var vr: Dictionary = _riders[opid]
				if bool(vr["disconnected"]) or bool(vr["finished"]):
					continue
				var vb := vr["body"] as CharacterBody3D
				if not is_instance_valid(vb):
					continue
				var dist_e: float = Vector2(vb.position.x - body.position.x, vb.position.z - body.position.z).length()
				if dist_e <= EMP_RADIUS:
					emp_hits += 1
					var pdir: float = 1.0 if vb.position.x >= body.position.x else -1.0
					vb.position.x = clampf(vb.position.x + pdir * EMP_PUSH_DIST, -TRACK_HALF_W + 0.9, TRACK_HALF_W - 0.9)
					if float(vr["nitro_timer"]) <= 0.0:
						vr["forward_speed"] = float(vr["forward_speed"]) * 0.55
						vr["hit_stun_timer"] = maxf(float(vr["hit_stun_timer"]), EMP_STUN_TIME)
						vr["last_attacker_pid"] = my_pid
						vr["last_attacked_timer"] = 1.6
			if emp_hits > 0:
				_push_event_feed("%s 释放电磁脉冲震飞了 %d 名对手！" % [str(r["nick"]), emp_hits])

	# 检测是否碾压到香蕉皮（空中飞跃或氮气霸体免疫）
	if not bool(r["finished"]) and not bool(r["airborne"]) and float(r["nitro_timer"]) <= 0.0:
		for pi in range(_banana_peels.size() - 1, -1, -1):
			var pl: Dictionary = _banana_peels[pi]
			if int(pl["owner"]) == my_pid and float(pl["grace"]) > 0.0:
				continue
			var dx_p: float = body.position.x - float(pl["x"])
			var dz_p: float = body.position.z - float(pl["z"])
			if (dx_p * dx_p + dz_p * dz_p) <= (BANANA_PEEL_RADIUS * BANANA_PEEL_RADIUS):
				var cur_s: float = float(r["forward_speed"])
				r["forward_speed"] = minf(cur_s * BANANA_SPEED_MULT, MAX_FORWARD_SPEED * BANANA_SPEED_CAP_RATIO)
				r["banana_slip_timer"] = BANANA_SLIP_DURATION
				r["slip_dir"] = -1.0 if (randf() < 0.5) else 1.0
				var owner_id: int = int(pl["owner"])
				var onick: String = str(_riders[owner_id]["nick"]) if _riders.has(owner_id) else "神秘车手"
				_push_event_feed("%s 踩中了 %s 的香蕉皮原地打转！" % [str(r["nick"]), onick])
				var pid_hit: int = int(pl["id"])
				if has_peer:
					_rpc_consume_banana_peel.rpc(pid_hit, my_pid)
				else:
					_rpc_consume_banana_peel(pid_hit, my_pid)
				break


func _safe_push_rider_x(body: CharacterBody3D, push_x: float, margin: float = 0.85) -> void:
	if not is_instance_valid(body):
		return
	var target_x: float = clampf(body.position.x + push_x, -TRACK_HALF_W + margin, TRACK_HALF_W - margin)
	var actual_dx: float = target_x - body.position.x
	if absf(actual_dx) > 0.0001:
		body.move_and_collide(Vector3(actual_dx, 0.0, 0.0))
		body.position.x = clampf(body.position.x, -TRACK_HALF_W + margin, TRACK_HALF_W - margin)


func _execute_punch(attacker: Dictionary, side: int) -> void:
	attacker["punch_cd"] = PUNCH_COOLDOWN
	attacker["punch_anim"] = PUNCH_ANIM_TIME
	attacker["punch_side"] = side

	var abody := attacker["body"] as CharacterBody3D
	if not is_instance_valid(abody):
		return
	var apid: int = int(attacker["pid"])
	var best_vpid: int = -1
	var best_dist: float = 999.0

	for vpid in _riders.keys():
		if vpid == apid:
			continue
		var vr: Dictionary = _riders[vpid]
		if bool(vr["disconnected"]) or bool(vr["finished"]):
			continue
		var vbody := vr["body"] as CharacterBody3D
		if not is_instance_valid(vbody):
			continue
		var local_pos: Vector3 = abody.to_local(vbody.global_position)
		var on_correct_side: bool = (local_pos.x < 0.0) if (side < 0) else (local_pos.x > 0.0)
		if on_correct_side and absf(local_pos.x) <= PUNCH_MAX_X and absf(local_pos.z) <= PUNCH_MAX_Z:
			var d: float = Vector2(local_pos.x, local_pos.z).length()
			if d < best_dist:
				best_dist = d
				best_vpid = vpid

	if best_vpid != -1:
		var victim: Dictionary = _riders[best_vpid]
		var vbody := victim["body"] as CharacterBody3D
		var has_peer: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
		# 对拼判定：双方几乎同时出拳 -> 拼拳弹开
		if float(victim["punch_anim"]) > 0.12 and float(victim["nitro_timer"]) <= 0.0:
			if is_instance_valid(vbody):
				_safe_push_rider_x(vbody, float(side) * 0.85, 0.9)
				_safe_push_rider_x(abody, -float(side) * 0.85, 0.9)
			_push_event_feed("%s 与 %s 硬碰硬拼拳弹开！" % [str(attacker["nick"]), str(victim["nick"])])
			if has_peer:
				_rpc_on_punch_hit.rpc(apid, best_vpid, side)
			else:
				_rpc_on_punch_hit(apid, best_vpid, side)
			return

		# 正常挥拳命中：攻击者立刻获得“以战养速”爆发加速！
		attacker["boost_timer"] = maxf(float(attacker["boost_timer"]), PUNCH_BOOST_DURATION)
		attacker["boost_mult"] = maxf(float(attacker["boost_mult"]), PUNCH_BOOST_MULT)

		if float(victim["nitro_timer"]) <= 0.0:
			var cur_v: float = float(victim["forward_speed"])
			victim["forward_speed"] = minf(cur_v * PUNCH_SPEED_MULT, MAX_FORWARD_SPEED * PUNCH_SPEED_CAP_RATIO)
			victim["hit_stun_timer"] = PUNCH_HIT_STUN
			victim["last_attacker_pid"] = apid
			victim["last_attacked_timer"] = 1.6
			if is_instance_valid(vbody):
				_safe_push_rider_x(vbody, float(side) * PUNCH_PUSH_DIST, 0.9)
		if has_peer:
			_rpc_on_punch_hit.rpc(apid, best_vpid, side)
		else:
			_rpc_on_punch_hit(apid, best_vpid, side)


func _apply_rider_separation(delta: float) -> void:
	var pids: Array = _riders.keys()
	var n: int = pids.size()
	var has_peer: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
	for i in range(n):
		var ri: Dictionary = _riders[pids[i]]
		if bool(ri["disconnected"]):
			continue
		var bi := ri["body"] as CharacterBody3D
		if not is_instance_valid(bi):
			continue
		for j in range(i + 1, n):
			var rj: Dictionary = _riders[pids[j]]
			if bool(rj["disconnected"]):
				continue
			var bj := rj["body"] as CharacterBody3D
			if not is_instance_valid(bj):
				continue
			if absf(bi.position.y - bj.position.y) > 0.9:
				continue
			var dz: float = absf(bi.position.z - bj.position.z)
			var dx: float = bi.position.x - bj.position.x
			if dz < 2.05 and absf(dx) < 1.48:
				var push_dir: float = 1.0 if dx >= 0.0 else -1.0
				if absf(dx) < 0.05:
					push_dir = 1.0 if ((i + j) % 2 == 0) else -1.0

				# 主动侧撞别车（Side-Slam）判定：高速横向切入或氮气霸体撞击
				var lat_i: float = float(ri["lateral_vel"])
				var lat_j: float = float(rj["lateral_vel"])
				var i_into_j: bool = (dx < 0.0 and lat_i > 2.5) or (dx > 0.0 and lat_i < -2.5)
				var j_into_i: bool = (dx > 0.0 and lat_j > 2.5) or (dx < 0.0 and lat_j < -2.5)
				var i_nitro: bool = float(ri["nitro_timer"]) > 0.0
				var j_nitro: bool = float(rj["nitro_timer"]) > 0.0
				var slammer_idx: int = -1
				if (i_nitro and not j_nitro) or (i_into_j and absf(lat_i - lat_j) >= SLAM_REL_LAT_THRESH and float(ri["slam_cd"]) <= 0.0 and not j_nitro):
					slammer_idx = 0
				elif (j_nitro and not i_nitro) or (j_into_i and absf(lat_j - lat_i) >= SLAM_REL_LAT_THRESH and float(rj["slam_cd"]) <= 0.0 and not i_nitro):
					slammer_idx = 1

				if slammer_idx != -1 and not bool(ri["finished"]) and not bool(rj["finished"]):
					var slammer: Dictionary = ri if slammer_idx == 0 else rj
					var victim: Dictionary = rj if slammer_idx == 0 else ri
					var vbody: CharacterBody3D = bj if slammer_idx == 0 else bi
					var slam_dir: float = -push_dir if slammer_idx == 0 else push_dir
					slammer["slam_cd"] = SLAM_COOLDOWN
					slammer["boost_timer"] = maxf(float(slammer["boost_timer"]), SLAM_BOOST_DURATION)
					slammer["boost_mult"] = maxf(float(slammer["boost_mult"]), SLAM_BOOST_MULT)
					victim["hit_stun_timer"] = maxf(float(victim["hit_stun_timer"]), SLAM_STUN_TIME)
					victim["forward_speed"] = float(victim["forward_speed"]) * 0.72
					victim["last_attacker_pid"] = int(slammer["pid"])
					victim["last_attacked_timer"] = 1.6
					_safe_push_rider_x(vbody, slam_dir * SLAM_PUSH_DIST, 0.85)
					_push_event_feed("%s 狠狠别了 %s 一下！" % [str(slammer["nick"]), str(victim["nick"])])
					if has_peer:
						_rpc_on_punch_hit.rpc(int(slammer["pid"]), int(victim["pid"]), 0)
					else:
						_rpc_on_punch_hit(int(slammer["pid"]), int(victim["pid"]), 0)
					continue

				var overlap: float = (1.48 - absf(dx)) * 0.5
				var step: float = minf(overlap, 5.8 * delta)
				_safe_push_rider_x(bi, push_dir * step, 0.85)
				_safe_push_rider_x(bj, -push_dir * step, 0.85)
				var max_spd_pair: float = maxf(float(ri["forward_speed"]), float(rj["forward_speed"]))
				if absf(dx) < 1.42 and max_spd_pair > 8.0:
					var pkey: String = "pair_%d_%d" % [mini(int(ri["pid"]), int(rj["pid"])), maxi(int(ri["pid"]), int(rj["pid"]))]
					if float(_scrape_fx_cd.get(pkey, 0.0)) <= 0.0:
						_scrape_fx_cd[pkey] = 0.055
						var mid_p: Vector3 = (bi.global_position + bj.global_position) * 0.5 + Vector3(0.0, 0.52, 0.15)
						_spawn_scrape_sparks(mid_p, Vector3(randf_range(-0.45, 0.45), 0.38, 1.0), Vector3(0.0, 0.0, -max_spd_pair * 0.4), clampf(max_spd_pair / 34.0, 0.45, 0.95))


# ===========================================================================
# 9. 拟人化 AI Bot 驾驶与贴身挥拳逻辑
# ===========================================================================
func _compute_bot_input(r: Dictionary, delta: float) -> Dictionary:
	var body := r["body"] as CharacterBody3D
	if not is_instance_valid(body):
		return {"throttle": false, "brake": false, "steer": 0.0, "punch": 0}

	var bx: float = body.position.x
	var bz: float = body.position.z
	var fwd: float = float(r["forward_speed"])
	var my_pid: int = int(r["pid"])

	r["bot_think_timer"] = float(r["bot_think_timer"]) - delta
	var punch_cmd: int = 0

	if float(r["bot_think_timer"]) <= 0.0:
		r["bot_think_timer"] = randf_range(0.14, 0.30)

		var target_x: float = float(r["bot_target_x"])
		var found_ahead: bool = false
		for row_idx in range(_obstacle_rows.size()):
			var row: Dictionary = _obstacle_rows[row_idx]
			var rz: float = float(row["z"])
			var dist_ahead: float = bz - rz
			if dist_ahead > -1.2 and dist_ahead < 32.0:
				var boxes: Array = row["boxes"]
				var blocked_now: bool = false
				var blocker_x: float = bx
				for b_idx in range(boxes.size()):
					var box_d: Dictionary = boxes[b_idx]
					if absf(bx - float(box_d["x"])) < (float(box_d["half_w"]) + 0.95):
						blocked_now = true
						blocker_x = float(box_d["x"])
						break

				if blocked_now or fwd < 2.0:
					var blocked_lanes: Array = row["lanes"]
					var best_lane_x: float = bx
					var best_d: float = 999.0
					for li in range(LANE_CENTERS.size()):
						if blocked_lanes.has(li):
							continue
						var lx: float = LANE_CENTERS[li]
						var d_l: float = absf(lx - bx)
						if d_l < best_d:
							best_d = d_l
							best_lane_x = lx
					if best_d < 900.0:
						target_x = best_lane_x + randf_range(-0.45, 0.45)
					else:
						var space_l: float = bx - (-TRACK_HALF_W + 1.2)
						var space_r: float = (TRACK_HALF_W - 1.2) - bx
						target_x = blocker_x - 2.6 if space_l > space_r else blocker_x + 2.6
					found_ahead = true
				break

		# 躲避动态横穿叉车
		if not found_ahead:
			for hi in range(_moving_hazards.size()):
				var hz: Dictionary = _moving_hazards[hi]
				var dist_h: float = bz - float(hz["z"])
				if dist_h > 0.0 and dist_h < 28.0 and absf(bx - float(hz["x"])) < 2.8:
					target_x = float(hz["x"]) + (4.2 if float(hz["x"]) < 0.0 else -4.2)
					found_ahead = true
					break

		# 按 Bot 性格选择路线：激进别车 / 老六抢箱 / 稳健抢加速带与跳台
		var persona: int = int(r.get("bot_persona", BOT_RACER))
		if not found_ahead:
			if persona == BOT_TRICKSTER and int(r["item_type"]) == ITEM_NONE:
				for bp_idx in range(_banana_pickups.size()):
					var bp: Dictionary = _banana_pickups[bp_idx]
					if bool(bp["taken"]):
						continue
					var db: float = bz - float(bp["z"])
					if db > 4.0 and db < 38.0:
						target_x = float(bp["x"])
						found_ahead = true
						break
			elif persona == BOT_RACER:
				for pi in range(_boost_pads.size()):
					var pad: Dictionary = _boost_pads[pi]
					var dp: float = bz - float(pad["z"])
					if dp > 3.0 and dp < 36.0:
						target_x = float(pad["x"])
						found_ahead = true
						break
			elif persona == BOT_AGGRESSIVE:
				for opid in _riders.keys():
					if opid == my_pid:
						continue
					var orider: Dictionary = _riders[opid]
					if bool(orider["disconnected"]) or bool(orider["finished"]):
						continue
					var ob := orider["body"] as CharacterBody3D
					if is_instance_valid(ob) and absf(ob.position.z - bz) < 4.5 and absf(ob.position.x - bx) < 4.8:
						target_x = ob.position.x + (-1.0 if bx < ob.position.x else 1.0)
						found_ahead = true
						break

		if not found_ahead:
			target_x = clampf(target_x + randf_range(-0.3, 0.3), -TRACK_HALF_W + 1.6, TRACK_HALF_W - 1.6)
		r["bot_target_x"] = clampf(target_x, -TRACK_HALF_W + 1.3, TRACK_HALF_W - 1.3)

		if float(r["punch_cd"]) <= 0.0:
			var punch_prob: float = 0.68 if persona == BOT_AGGRESSIVE else (0.45 if persona == BOT_TRICKSTER else 0.32)
			for opid in _riders.keys():
				if opid == my_pid:
					continue
				var orider: Dictionary = _riders[opid]
				if bool(orider["disconnected"]) or bool(orider["finished"]):
					continue
				var obody := orider["body"] as CharacterBody3D
				if not is_instance_valid(obody):
					continue
				var lp: Vector3 = body.to_local(obody.global_position)
				if absf(lp.x) <= PUNCH_MAX_X and absf(lp.z) <= PUNCH_MAX_Z:
					if randf() < punch_prob:
						punch_cmd = -1 if lp.x < 0.0 else 1
						break

	var dx_goal: float = float(r["bot_target_x"]) - bx
	var steer_cmd: float = 0.0
	if absf(dx_goal) > 0.28:
		steer_cmd = clampf(dx_goal * 0.75, -1.0, 1.0)

	var bot_drop: bool = false
	var cur_item: int = int(r.get("item_type", ITEM_NONE))
	if cur_item == ITEM_NITRO and fwd > 14.0 and randf() < 0.08:
		bot_drop = true
	elif cur_item == ITEM_WRENCH and randf() < 0.08:
		for opid in _riders.keys():
			if opid == my_pid:
				continue
			var ob := (_riders[opid]["body"]) as CharacterBody3D
			if is_instance_valid(ob):
				var dz_front: float = bz - ob.position.z
				if dz_front > 3.0 and dz_front < 34.0 and absf(ob.position.x - bx) < 2.2:
					bot_drop = true
					break
	elif cur_item == ITEM_EMP and randf() < 0.14:
		for opid in _riders.keys():
			if opid == my_pid:
				continue
			var ob := (_riders[opid]["body"]) as CharacterBody3D
			if is_instance_valid(ob) and Vector2(ob.position.x - bx, ob.position.z - bz).length() <= EMP_RADIUS:
				bot_drop = true
				break
	elif cur_item == ITEM_BANANA and randf() < 0.05:
		for opid in _riders.keys():
			if opid == my_pid:
				continue
			var ob := (_riders[opid]["body"]) as CharacterBody3D
			if is_instance_valid(ob):
				var dz_behind: float = ob.position.z - bz
				if dz_behind > 2.5 and dz_behind < 14.0 and absf(ob.position.x - bx) < 3.0:
					bot_drop = true
					break

	return {
		"throttle": true,
		"brake": false,
		"steer": steer_cmd,
		"punch": punch_cmd,
		"drop_banana": bot_drop,
	}


# ===========================================================================
# 10. 视觉压弯、排气管黑烟、相机追踪与 HUD 刷新
# ===========================================================================
func _update_rider_visuals(r: Dictionary, delta: float) -> void:
	var pivot := r["pivot"] as Node3D
	if not is_instance_valid(pivot):
		return
	var fwd: float = float(r["forward_speed"])
	var lat: float = float(r["lateral_vel"])
	var spd_ratio: float = clampf(fwd / MAX_FORWARD_SPEED, 0.0, 1.0)
	var lat_ratio: float = clampf(lat / LATERAL_SPEED_FAST, -1.0, 1.0)

	var target_lean: float = -lat_ratio * lerpf(0.08, BIKE_MAX_LEAN_RAD, spd_ratio)
	if float(r["hit_stun_timer"]) > 0.0:
		target_lean += sin(float(r["hit_stun_timer"]) * 34.0) * 0.16
	var ban_t: float = float(r["banana_slip_timer"])
	var slip_t: float = maxf(float(r["slip_timer"]), ban_t)
	if slip_t > 0.0 and fwd > 4.0:
		target_lean += sin(slip_t * 22.0) * 0.14
		var yaw_amp: float = 0.62 if ban_t > 0.0 else 0.18
		pivot.rotation.y = lerpf(pivot.rotation.y, float(r["slip_dir"]) * sin(slip_t * 18.0) * yaw_amp, clampf(delta * 11.0, 0.0, 1.0))
	else:
		pivot.rotation.y = lerpf(pivot.rotation.y, 0.0, clampf(delta * 10.0, 0.0, 1.0))
	r["lean"] = lerpf(float(r["lean"]), target_lean, clampf(delta * 11.0, 0.0, 1.0))
	pivot.rotation.z = float(r["lean"])
	var target_pitch: float = 0.0
	if bool(r.get("on_ramp", false)):
		target_pitch = 0.22
	elif bool(r.get("airborne", false)):
		target_pitch = clampf(float(r.get("vel_y", 0.0)) * 0.038, -0.18, 0.32)
	pivot.rotation.x = lerpf(pivot.rotation.x, target_pitch, clampf(delta * 10.0, 0.0, 1.0))

	var wf := r["wheel_f"] as Node3D
	var wr := r["wheel_r"] as Node3D
	var spin: float = fwd * delta * 2.6
	if is_instance_valid(wf):
		wf.rotate_x(-spin)
	if is_instance_valid(wr):
		wr.rotate_x(-spin)

	# 实时驱动官方角色 Skeleton3D：保持跨坐骑行姿势 + 伸出官方角色自己的左/右手臂挥拳
	var panim: float = float(r["punch_anim"])
	var pside: int = int(r["punch_side"])
	var punch_t: float = sin((panim / PUNCH_ANIM_TIME) * PI) if (panim > 0.0 and pside != 0) else 0.0
	var skel := r.get("skel", null) as Skeleton3D
	if is_instance_valid(skel):
		var do_skel: bool = bool(r["is_local"]) or int(r["pid"]) == _spectate_pid or punch_t > 0.01
		if not do_skel:
			var r_body := r["body"] as Node3D
			if _cam != null and is_instance_valid(r_body):
				var d2: float = r_body.global_position.distance_squared_to(_cam.global_position)
				if d2 <= 1225.0:
					do_skel = true
				elif d2 <= 4900.0:
					do_skel = (((_skel_lod_tick + int(r["slot"])) & 1) == 0)
			else:
				do_skel = true
		if do_skel:
			var bmap: Dictionary = r.get("bones", {})
			_apply_rider_skeleton_pose(skel, pivot, bmap, spd_ratio, lat_ratio, pside, punch_t)

	if fwd > 5.0 and not bool(r["disconnected"]):
		r["smoke_acc"] = float(r["smoke_acc"]) + delta * (3.0 + spd_ratio * 7.0)
		if float(r["smoke_acc"]) >= 1.0:
			r["smoke_acc"] = 0.0
			var body := r["body"] as Node3D
			if is_instance_valid(body):
				var v_fwd := Vector3(0.0, 0.0, -fwd * 0.35)
				if float(r["nitro_timer"]) > 0.0 or float(r["boost_timer"]) > 0.0:
					_spawn_nitro_exhaust_fx(body.global_position + Vector3(randf_range(-0.26, 0.26), 0.42, 1.16), v_fwd, float(r["nitro_timer"]) > 0.0)
				elif float(r["slip_timer"]) > 0.0:
					_spawn_water_spray(body.global_position + Vector3(randf_range(-0.28, 0.28), 0.18, 0.96), fwd)
				else:
					_spawn_exhaust_smoke(body.global_position + Vector3(randf_range(-0.34, 0.34), 0.42, 1.05))
	if fwd > 8.0 and not bool(r["disconnected"]):
		var rbody := r["body"] as Node3D
		if is_instance_valid(rbody) and absf(rbody.position.x) >= TRACK_HALF_W - 0.90:
			var wkey: String = "wall_%d" % int(r["pid"])
			if float(_scrape_fx_cd.get(wkey, 0.0)) <= 0.0:
				_scrape_fx_cd[wkey] = 0.042
				var wall_side: float = signf(rbody.position.x)
				_spawn_scrape_sparks(rbody.global_position + Vector3(wall_side * 0.56, 0.42, 0.22), Vector3(-wall_side * 0.58, 0.35, 0.96), Vector3(0.0, 0.0, -fwd * 0.38), clampf(fwd / 32.0, 0.5, 1.05))


static func _get_mpgm_interval(method_name: String, fallback: float) -> float:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary:
			var fn = (mp as Dictionary).get(method_name, null)
			if fn is Callable and (fn as Callable).is_valid():
				return float((fn as Callable).call(fallback))
	return fallback


func _spawn_exhaust_smoke(pos: Vector3) -> void:
	if _fx_root == null or _fx_suppress_timer > 0.0 or _smoke_puffs.size() >= 24:
		return
	if _cam != null and pos.distance_squared_to(_cam.global_position) > 3025.0:
		return
	if not _mat_cache.has("exhaust_smoke"):
		_mat_cache["exhaust_smoke"] = _pbr_mat(Color(0.10, 0.09, 0.09), 0.95, 0.0, 0, 0.0, 0.0, Color.BLACK, 0.0, 0.48)
	if _mesh_exhaust_smoke == null:
		_mesh_exhaust_smoke = SphereMesh.new()
		_mesh_exhaust_smoke.radius = 0.14
		_mesh_exhaust_smoke.height = 0.28
		_mesh_exhaust_smoke.radial_segments = 8
		_mesh_exhaust_smoke.rings = 5
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh_exhaust_smoke
	mi.material_override = _mat_cache["exhaust_smoke"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	_fx_root.add_child(mi)
	_smoke_puffs.append({"node": mi, "life": 0.45, "max_life": 0.45})


func _get_water_mist_shader() -> Shader:
	if _mat_cache.has("water_mist_shader"):
		return _mat_cache["water_mist_shader"] as Shader
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform float u_alpha = 0.55;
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
	float wob = 0.14 * sin(ang * 3.0 + u_seed) + 0.09 * cos(ang * 5.0 - u_seed * 1.6);
	float soft = 1.0 - smoothstep(0.14, 0.90 + wob, r);
	float mist = soft * soft;
	ALBEDO = mix(vec3(0.76, 0.81, 0.85), vec3(0.92, 0.95, 0.98), soft);
	ALPHA = clamp(mist * u_alpha, 0.0, 0.72);
}
"""
	_mat_cache["water_mist_shader"] = sh
	return sh


func _spawn_water_spray(pos: Vector3, fwd_speed: float = 18.0) -> void:
	if _fx_root == null or _fx_suppress_timer > 0.0:
		return
	if _cam != null and pos.distance_squared_to(_cam.global_position) > 3025.0:
		return
	var spd_k: float = clampf(fwd_speed / MAX_FORWARD_SPEED, 0.35, 1.25)

	# 1. 后轮卷起的半透明雾化水帘（全场景共享单个 ShaderMaterial + QuadMesh，零动态材质编译开销）
	if _water_puffs.size() < 20:
		if not _mat_cache.has("water_mist_shared_mat"):
			var sm := ShaderMaterial.new()
			sm.shader = _get_water_mist_shader()
			sm.set_shader_parameter("u_alpha", 0.46)
			sm.set_shader_parameter("u_seed", 7.3)
			_mat_cache["water_mist_shared_mat"] = sm
		if not _mesh_cache.has("water_mist_quad"):
			var qm := QuadMesh.new()
			qm.size = Vector2(0.42, 0.42)
			_mesh_cache["water_mist_quad"] = qm
		var mist_mat: Material = _mat_cache["water_mist_shared_mat"] as Material
		var mist_quad: Mesh = _mesh_cache["water_mist_quad"] as Mesh
		for side in [-1.0, 1.0]:
			if _water_puffs.size() >= 20:
				break
			var mi := MeshInstance3D.new()
			mi.mesh = mist_quad
			mi.material_override = mist_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = pos + Vector3(float(side) * 0.22, randf_range(-0.04, 0.08), randf_range(-0.08, 0.12))
			_fx_root.add_child(mi)
			var vel := Vector3(float(side) * randf_range(1.4, 2.8) * spd_k, randf_range(1.6, 3.0) * spd_k, randf_range(2.2, 4.6) * spd_k)
			_water_puffs.append({
				"node": mi,
				"vel": vel,
				"life": 0.38,
				"max_life": 0.38,
				"start_s": randf_range(0.75, 1.05),
				"end_s": randf_range(2.2, 3.0),
			})

	# 2. 沿速度拉伸的细密飞溅水珠（带重力抛物线）
	if not _mat_cache.has("water_droplet_mat"):
		_mat_cache["water_droplet_mat"] = _pbr_mat(Color("#e8f1f6"), 0.06, 0.0, 0, 0.0, 0.0, Color("#b8cddb"), 0.35, 0.72)
	if not _mesh_cache.has("water_droplet_mesh"):
		var cm := CylinderMesh.new()
		cm.top_radius = 0.014
		cm.bottom_radius = 0.026
		cm.height = 0.24
		cm.radial_segments = 6
		_mesh_cache["water_droplet_mesh"] = cm
	var drop_mesh: Mesh = _mesh_cache["water_droplet_mesh"] as Mesh
	var drop_mat: Material = _mat_cache["water_droplet_mat"] as Material
	var count: int = mini(3, 24 - _water_droplets.size())
	for _di in range(count):
		var dmi := MeshInstance3D.new()
		dmi.mesh = drop_mesh
		dmi.material_override = drop_mat
		dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dmi.position = pos + Vector3(randf_range(-0.34, 0.34), randf_range(0.0, 0.14), randf_range(-0.10, 0.14))
		_fx_root.add_child(dmi)
		var side_s: float = -1.0 if randf() < 0.5 else 1.0
		var dvel := Vector3(side_s * randf_range(1.6, 4.2) * spd_k, randf_range(2.6, 5.2) * spd_k, randf_range(1.8, 5.2) * spd_k)
		_water_droplets.append({
			"node": dmi,
			"vel": dvel,
			"life": randf_range(0.28, 0.44),
			"max_life": 0.44,
		})


func _emit_spark_burst_synced(pos: Vector3, dir: Vector3, base_vel: Vector3, intensity: float, count: int, with_smoke: bool) -> void:
	var capped: int = mini(count, 24)
	var has_peer: bool = is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer()
	if has_peer and _is_server_sim:
		if _spark_rpc_cd > 0.0:
			return
		_spark_rpc_cd = 0.08
		_rpc_spawn_spark_burst.rpc(pos, dir, base_vel, intensity, capped, with_smoke)
	else:
		_spawn_impact_sparks(pos, dir, base_vel, intensity, capped, intensity >= 0.85, with_smoke)


func _build_spark_streak_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = 0.5
	# Crossed-quad along Y axis (y=+0.5 is leading head UV.y=0, y=-0.5 is trailing tail UV.y=1)
	# Quad 1 (XY plane)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, 0.5, 0.0))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(hw, 0.5, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(hw, -0.5, 0.0))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, 0.5, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(hw, -0.5, 0.0))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(-hw, -0.5, 0.0))
	# Quad 2 (ZY plane)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, 0.5, -hw))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(0.0, 0.5, hw))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0, -0.5, hw))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, 0.5, -hw))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0, -0.5, hw))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(0.0, -0.5, -hw))
	return st.commit()


func _create_spark_shader_mat() -> ShaderMaterial:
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
	// Sharp incandescent filament core + soft optical scatter halo (works without post-process glow)
	float core = exp(-rx * rx * 18.0);
	float halo = exp(-rx * rx * 2.6) * 0.42;
	float radial = core + halo;

	// UV.y = 0.0 at leading head, 1.0 at trailing tail
	float head = smoothstep(0.0, 0.11, UV.y);
	float tail = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.7);
	float shape = radial * head * tail;

	float age = clamp(v_custom.r, 0.0, 1.0);
	float mode = v_custom.g;
	float seed = v_custom.b;
	float boost = v_custom.a;

	// Blackbody cooling curve for steel/titanium friction sparks:
	// incandescent white-blue -> molten amber-orange -> cherry-red ember -> dark fadeout
	vec3 c_white = vec3(1.0, 0.97, 0.93);
	vec3 c_amber = vec3(1.0, 0.46, 0.10);
	vec3 c_red   = vec3(0.84, 0.14, 0.02);

	vec3 col = mix(c_white, c_amber, smoothstep(0.04, 0.34, age));
	col = mix(col, c_red, smoothstep(0.38, 0.84, age));

	// Nitro afterburner mode (mode > 0.5)
	vec3 n_core = vec3(0.76, 0.94, 1.0);
	vec3 n_tail = vec3(0.22, 0.54, 1.0);
	vec3 n_col = mix(n_core, n_tail, smoothstep(0.06, 0.72, age));
	col = mix(col, n_col, step(0.5, mode));

	// Leading tip stays hotter than cooling tail
	float tip_heat = (1.0 - UV.y) * (1.0 - age);
	col = mix(col, vec3(1.0, 0.99, 0.97), tip_heat * 0.55 * (1.0 - step(0.5, mode)));

	// High-frequency thermal scintillation as sparks oxidize
	float flicker = 0.76 + 0.24 * sin(TIME * 54.0 + seed * 47.0 + age * 14.0);
	float life_alpha = 1.0 - smoothstep(0.58, 1.0, age);
	float energy = mix(4.6, 1.2, age) * boost * flicker;

	ALBEDO = col * energy;
	ALPHA = clamp(shape * life_alpha * 1.12, 0.0, 1.0);
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = sh
	return sm


func _ensure_spark_system() -> bool:
	if _fx_root == null:
		return false
	if not is_instance_valid(_spark_mmi):
		if not _mesh_cache.has("spark_streak"):
			_mesh_cache["spark_streak"] = _build_spark_streak_mesh()
		if not _mat_cache.has("spark_shader"):
			_mat_cache["spark_shader"] = _create_spark_shader_mat()
		_spark_mm = MultiMesh.new()
		_spark_mm.transform_format = MultiMesh.TRANSFORM_3D
		_spark_mm.use_custom_data = true
		_spark_mm.mesh = _mesh_cache["spark_streak"] as ArrayMesh
		_spark_mm.instance_count = MAX_SPARKS
		_spark_mm.visible_instance_count = 0
		_spark_mmi = MultiMeshInstance3D.new()
		_spark_mmi.name = "SparkMultiMesh"
		_spark_mmi.multimesh = _spark_mm
		_spark_mmi.material_override = _mat_cache["spark_shader"] as Material
		_spark_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_spark_mmi.custom_aabb = AABB(Vector3(-80.0, -20.0, -3600.0), Vector3(160.0, 100.0, 3800.0))
		_fx_root.add_child(_spark_mmi)

	if not is_instance_valid(_slag_mmi):
		if not _mesh_cache.has("slag_chip"):
			var bm := BoxMesh.new()
			bm.size = Vector3(0.06, 0.025, 0.09)
			_mesh_cache["slag_chip"] = bm
		if not _mat_cache.has("slag_mat"):
			_mat_cache["slag_mat"] = _pbr_mat(Color("#2a2623"), 0.55, 0.78, 0, 0.0, 0.0, Color("#d94b16"), 0.75, 1.0)
		_slag_mm = MultiMesh.new()
		_slag_mm.transform_format = MultiMesh.TRANSFORM_3D
		_slag_mm.mesh = _mesh_cache["slag_chip"] as BoxMesh
		_slag_mm.instance_count = MAX_SLAG
		_slag_mm.visible_instance_count = 0
		_slag_mmi = MultiMeshInstance3D.new()
		_slag_mmi.name = "SlagMultiMesh"
		_slag_mmi.multimesh = _slag_mm
		_slag_mmi.material_override = _mat_cache["slag_mat"] as Material
		_slag_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_slag_mmi.custom_aabb = AABB(Vector3(-80.0, -20.0, -3600.0), Vector3(160.0, 100.0, 3800.0))
		_fx_root.add_child(_slag_mmi)

	if _impact_lights.is_empty():
		for _li in range(MAX_IMPACT_LIGHTS):
			var ol := OmniLight3D.new()
			ol.light_color = Color(1.0, 0.68, 0.34)
			ol.light_energy = 0.0
			ol.omni_range = 5.2
			ol.omni_attenuation = 1.85
			ol.shadow_enabled = false
			ol.visible = false
			_fx_root.add_child(ol)
			_impact_lights.append({"light": ol, "life": 0.0, "max_life": 0.09})
	return true


func _trigger_impact_light(pos: Vector3, intensity: float) -> void:
	if _impact_lights.is_empty():
		return
	var best_idx: int = 0
	var min_life: float = 999.0
	for i in range(_impact_lights.size()):
		var il: Dictionary = _impact_lights[i]
		if float(il["life"]) < min_life:
			min_life = float(il["life"])
			best_idx = i
	var slot: Dictionary = _impact_lights[best_idx]
	var ol := slot["light"] as OmniLight3D
	if is_instance_valid(ol):
		ol.position = pos + Vector3(0.0, 0.25, 0.0)
		ol.light_energy = clampf(3.6 * intensity, 1.8, 6.2)
		ol.visible = true
		slot["life"] = 0.085
		slot["max_life"] = 0.085


func _push_spark(pos: Vector3, vel: Vector3, max_life: float, width: float, len_mult: float, mode: float = 0.0, boost: float = 1.0, bounces: int = 0) -> void:
	if _sparks.size() >= MAX_SPARKS:
		return
	_sparks.append({
		"pos": pos,
		"vel": vel,
		"life": 0.0,
		"max_life": max_life,
		"width": width,
		"len_mult": len_mult,
		"mode": mode,
		"seed": randf(),
		"boost": boost,
		"bounces": bounces,
	})


func _spawn_impact_sparks(pos: Vector3, dir: Vector3, base_vel: Vector3, intensity: float = 1.0, count: int = 24, with_light: bool = true, with_smoke: bool = false) -> void:
	if not _ensure_spark_system():
		return
	var n_dir: Vector3 = dir.normalized() if dir.length_squared() > 0.001 else Vector3(0.0, 0.5, 0.85).normalized()
	var ref_up: Vector3 = Vector3.UP if absf(n_dir.y) < 0.9 else Vector3.RIGHT
	var tan_u: Vector3 = n_dir.cross(ref_up).normalized()
	var tan_v: Vector3 = tan_u.cross(n_dir).normalized()

	for i in range(count):
		if _sparks.size() >= MAX_SPARKS:
			break
		var spread: float = randf_range(0.12, 1.05)
		var phi: float = randf() * TAU
		var cone_dir: Vector3 = (n_dir + (tan_u * cos(phi) + tan_v * sin(phi)) * spread).normalized()
		var spd: float = randf_range(9.5, 25.5) * clampf(0.75 + intensity * 0.35, 0.7, 1.45)
		var vel: Vector3 = base_vel + cone_dir * spd + Vector3(0.0, randf_range(1.2, 4.5), 0.0)
		var ml: float = randf_range(0.18, 0.44) * clampf(0.85 + intensity * 0.2, 0.8, 1.35)
		var w: float = randf_range(0.055, 0.095)
		_push_spark(pos + Vector3(randf_range(-0.14, 0.14), randf_range(-0.08, 0.14), randf_range(-0.14, 0.14)), vel, ml, w, randf_range(0.85, 1.35), 0.0, randf_range(0.9, 1.35) * clampf(intensity, 0.75, 1.35), 0)

	if with_light:
		_trigger_impact_light(pos, intensity)

	if with_smoke:
		var slag_cnt: int = mini(int(4 + intensity * 4.0), MAX_SLAG - _slags.size())
		for _si in range(slag_cnt):
			var sv: Vector3 = base_vel + n_dir * randf_range(4.5, 11.5) + Vector3(randf_range(-4.0, 4.0), randf_range(2.5, 6.8), randf_range(-3.0, 3.0))
			_slags.append({
				"pos": pos,
				"vel": sv,
				"rot": Vector3(randf() * TAU, randf() * TAU, randf() * TAU),
				"rot_vel": Vector3(randf_range(-16.0, 16.0), randf_range(-16.0, 16.0), randf_range(-16.0, 16.0)),
				"life": 0.0,
				"max_life": randf_range(0.32, 0.58),
				"scale": randf_range(0.7, 1.35),
			})
		for _fi in range(2):
			_spawn_exhaust_smoke(pos + Vector3(randf_range(-0.28, 0.28), randf_range(0.0, 0.25), randf_range(-0.25, 0.25)))


func _spawn_scrape_sparks(pos: Vector3, tangent_dir: Vector3, base_vel: Vector3, intensity: float = 0.7) -> void:
	if not _ensure_spark_system():
		return
	var n_dir: Vector3 = tangent_dir.normalized() if tangent_dir.length_squared() > 0.001 else Vector3(0.0, 0.35, 1.0).normalized()
	var cnt: int = int(clampf(4.0 + intensity * 5.0, 4.0, 10.0))
	for _i in range(cnt):
		if _sparks.size() >= MAX_SPARKS:
			break
		var jitter := Vector3(randf_range(-0.42, 0.42), randf_range(-0.12, 0.45), randf_range(-0.25, 0.25))
		var spd: float = randf_range(7.0, 17.5) * clampf(0.75 + intensity * 0.3, 0.7, 1.25)
		var vel: Vector3 = base_vel + (n_dir + jitter).normalized() * spd
		_push_spark(pos + Vector3(randf_range(-0.08, 0.08), randf_range(-0.05, 0.1), randf_range(-0.12, 0.12)), vel, randf_range(0.14, 0.32), randf_range(0.048, 0.078), randf_range(0.8, 1.2), 0.0, randf_range(0.85, 1.25), 0)


func _spawn_nitro_exhaust_fx(pos: Vector3, base_vel: Vector3, is_nitro: bool) -> void:
	if not _ensure_spark_system():
		return
	var cnt: int = 4 if is_nitro else 2
	for _i in range(cnt):
		if _sparks.size() >= MAX_SPARKS:
			break
		var vel: Vector3 = base_vel + Vector3(randf_range(-1.4, 1.4), randf_range(-0.3, 1.1), randf_range(9.0, 16.0))
		var mode_val: float = 1.0 if is_nitro else 0.0
		_push_spark(pos, vel, randf_range(0.09, 0.17), randf_range(0.06, 0.10), 1.1, mode_val, 1.15 if is_nitro else 0.9, 1)


func _ensure_confetti_system() -> bool:
	if is_instance_valid(_confetti_mmi) and is_instance_valid(_confetti_mm):
		return true
	if _fx_root == null:
		return false
	var qm := QuadMesh.new()
	qm.size = Vector2(0.18, 0.44)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.28
	mat.metallic = 0.42
	mat.emission_enabled = true
	mat.emission = Color(0.22, 0.22, 0.22)
	mat.emission_energy_multiplier = 0.45

	_confetti_mm = MultiMesh.new()
	_confetti_mm.transform_format = MultiMesh.TRANSFORM_3D
	_confetti_mm.use_colors = true
	_confetti_mm.instance_count = MAX_CONFETTI_3D
	_confetti_mm.visible_instance_count = 0
	_confetti_mm.mesh = qm

	_confetti_mmi = MultiMeshInstance3D.new()
	_confetti_mmi.name = "FinishConfetti3D"
	_confetti_mmi.multimesh = _confetti_mm
	_confetti_mmi.material_override = mat
	_confetti_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(_confetti_mmi)
	return true


func _push_confetti_3d(pos: Vector3, vel: Vector3, max_life: float) -> void:
	if _confetti_3d.size() >= MAX_CONFETTI_3D:
		return
	_confetti_3d.append({
		"pos": pos,
		"vel": vel,
		"rot": Vector3(randf_range(0.0, TAU), randf_range(0.0, TAU), randf_range(0.0, TAU)),
		"rot_vel": Vector3(randf_range(-7.5, 7.5), randf_range(-7.5, 7.5), randf_range(-7.5, 7.5)),
		"sway_p": randf_range(0.0, TAU),
		"sway_f": randf_range(2.4, 4.6),
		"scale": Vector3(randf_range(0.85, 1.45), randf_range(0.95, 1.75), 1.0),
		"col": CONFETTI_PALETTE[randi() % CONFETTI_PALETTE.size()],
		"life": 0.0,
		"max_life": max_life,
	})


func _trigger_finish_confetti(rider_pos: Vector3, is_local_rider: bool) -> void:
	# 多人同时冲线防洪峰节流：非本地车手受冷却限制，避免 8~12 人同帧冲线卡顿
	var allow_3d: bool = is_local_rider or _confetti_burst_cd <= 0.0
	if allow_3d and _ensure_confetti_system():
		if not is_local_rider:
			_confetti_burst_cd = 0.45
		# 终点龙门两侧礼炮齐射彩带
		var side_cnt: int = 20 if is_local_rider else 8
		for side in [-1.0, 1.0]:
			var origin := Vector3(float(side) * (TRACK_HALF_W - 0.6), 4.8, FINISH_Z - 0.8)
			for _i in range(side_cnt):
				var vel := Vector3(
					-float(side) * randf_range(3.5, 11.2),
					randf_range(3.2, 8.6),
					randf_range(-10.0, 2.5)
				)
				_push_confetti_3d(origin + Vector3(0.0, randf_range(-1.2, 3.2), randf_range(-1.0, 1.0)), vel, randf_range(1.8, 2.7))
		# 冲线车辆上方与龙门横梁正下方飘落彩带雨
		var top_cnt: int = 24 if is_local_rider else 8
		for _j in range(top_cnt):
			var sp := Vector3(
				clampf(rider_pos.x + randf_range(-8.5, 8.5), -TRACK_HALF_W + 0.5, TRACK_HALF_W - 0.5),
				randf_range(6.8, 10.0),
				FINISH_Z + randf_range(-15.0, 2.5)
			)
			_push_confetti_3d(sp, Vector3(randf_range(-2.2, 2.2), randf_range(-1.2, 2.0), randf_range(-5.0, 1.0)), randf_range(2.0, 2.9))
	if is_local_rider:
		_finish_celebration_timer = maxf(_finish_celebration_timer, 2.5)
		if _confetti_2d != null:
			_confetti_2d.trigger_celebration(2.5)


func _step_fx(delta: float) -> void:
	_water_time += delta
	_skel_lod_tick += 1
	if _confetti_burst_cd > 0.0:
		_confetti_burst_cd = maxf(0.0, _confetti_burst_cd - delta)
	if _spark_rpc_cd > 0.0:
		_spark_rpc_cd = maxf(0.0, _spark_rpc_cd - delta)
	var has_cam_z: bool = _cam != null
	var cam_z: float = _cam.global_position.z if has_cam_z else 0.0
	for wp_raw in _water_puddles:
		var wp: Dictionary = wp_raw
		var w_cd: float = float(wp.get("rip_cd", 0.0))
		if w_cd > 0.0:
			wp["rip_cd"] = maxf(0.0, w_cd - delta)
		if has_cam_z and absf(float(wp["z"]) - cam_z) > 105.0:
			continue
		var wmat := wp.get("mat", null) as ShaderMaterial
		if wmat != null:
			wmat.set_shader_parameter("u_time", _water_time)

	for bp_idx in range(_banana_pickups.size()):
		var bp: Dictionary = _banana_pickups[bp_idx]
		if bool(bp["taken"]):
			continue
		if has_cam_z and absf(float(bp["z"]) - cam_z) > 135.0:
			continue
		var sp := bp.get("spin_node", null) as Node3D
		if is_instance_valid(sp):
			sp.rotate_y(delta * 2.2)
			sp.position.y = 0.98 + sin(_water_time * 3.0 + float(bp_idx) * 1.1) * 0.11
	for pl_idx in range(_banana_peels.size()):
		var pl: Dictionary = _banana_peels[pl_idx]
		if float(pl["grace"]) > 0.0:
			pl["grace"] = maxf(0.0, float(pl["grace"]) - delta)
	for i in range(_smoke_puffs.size() - 1, -1, -1):
		var sp: Dictionary = _smoke_puffs[i]
		sp["life"] = float(sp["life"]) - delta
		var n := sp["node"] as Node3D
		if float(sp["life"]) <= 0.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			_smoke_puffs.remove_at(i)
		else:
			n.position += Vector3(0.0, delta * 1.1, delta * 2.2)
			var s: float = 1.0 + (1.0 - float(sp["life"]) / float(sp["max_life"])) * 1.6
			n.scale = Vector3(s, s, s)

	for sk_k in _scrape_fx_cd.keys():
		var nxt_cd: float = float(_scrape_fx_cd[sk_k]) - delta
		if nxt_cd <= 0.0:
			_scrape_fx_cd.erase(sk_k)
		else:
			_scrape_fx_cd[sk_k] = nxt_cd

	for il_raw in _impact_lights:
		var il: Dictionary = il_raw
		var l_rem: float = float(il["life"]) - delta
		var ol := il["light"] as OmniLight3D
		if l_rem <= 0.0:
			il["life"] = 0.0
			if is_instance_valid(ol):
				ol.visible = false
		else:
			il["life"] = l_rem
			if is_instance_valid(ol):
				var frac: float = l_rem / maxf(float(il["max_life"]), 0.001)
				ol.light_energy = ol.light_energy * clampf(frac * 0.35 + 0.65, 0.0, 1.0)

	var drag_k: float = exp(-delta * 2.35)
	for i in range(_sparks.size() - 1, -1, -1):
		var spk: Dictionary = _sparks[i]
		var life_new: float = float(spk["life"]) + delta
		var max_l: float = float(spk["max_life"])
		if life_new >= max_l:
			var last_idx: int = _sparks.size() - 1
			if i != last_idx:
				_sparks[i] = _sparks[last_idx]
			_sparks.pop_back()
			continue
		spk["life"] = life_new
		var vel: Vector3 = spk["vel"] as Vector3
		vel.y -= 16.5 * delta
		vel *= drag_k
		var pos: Vector3 = (spk["pos"] as Vector3) + vel * delta
		if pos.y <= 0.025 and vel.y < 0.0:
			pos.y = 0.025
			vel.y = -vel.y * randf_range(0.28, 0.50)
			vel.x = vel.x * 0.80 + randf_range(-1.3, 1.3)
			vel.z = vel.z * 0.80 + randf_range(-1.3, 1.3)
			var b_cnt: int = int(spk["bounces"])
			if b_cnt == 0 and float(spk["mode"]) < 0.5 and randf() < 0.22 and _sparks.size() < MAX_SPARKS - 2:
				_push_spark(pos, Vector3(vel.x + randf_range(-3.2, 3.2), randf_range(1.5, 4.2), vel.z + randf_range(-3.2, 3.2)), randf_range(0.08, 0.16), 0.042, 0.75, 0.0, 0.9, 1)
			spk["bounces"] = b_cnt + 1
		spk["pos"] = pos
		spk["vel"] = vel

	if is_instance_valid(_spark_mm):
		var active_cnt: int = mini(_sparks.size(), MAX_SPARKS)
		_spark_mm.visible_instance_count = active_cnt
		for idx in range(active_cnt):
			var spk: Dictionary = _sparks[idx]
			var vel: Vector3 = spk["vel"] as Vector3
			var spd: float = vel.length()
			var dir: Vector3 = (vel / spd) if spd > 0.001 else Vector3.UP
			var ref_v: Vector3 = Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
			var right_v: Vector3 = dir.cross(ref_v).normalized()
			var fwd_v: Vector3 = right_v.cross(dir).normalized()
			var len_s: float = clampf(spd * 0.032 * float(spk["len_mult"]), 0.065, 0.95)
			var wid_s: float = float(spk["width"])
			var b := Basis(right_v * wid_s, dir * len_s, fwd_v * wid_s)
			var center_p: Vector3 = (spk["pos"] as Vector3) - dir * (len_s * 0.35)
			_spark_mm.set_instance_transform(idx, Transform3D(b, center_p))
			var age_n: float = clampf(float(spk["life"]) / maxf(float(spk["max_life"]), 0.001), 0.0, 1.0)
			_spark_mm.set_instance_custom_data(idx, Color(age_n, float(spk["mode"]), float(spk["seed"]), float(spk["boost"])))

	for i in range(_slags.size() - 1, -1, -1):
		var sl: Dictionary = _slags[i]
		var l_new: float = float(sl["life"]) + delta
		if l_new >= float(sl["max_life"]):
			var last_s: int = _slags.size() - 1
			if i != last_s:
				_slags[i] = _slags[last_s]
			_slags.pop_back()
			continue
		sl["life"] = l_new
		var svel: Vector3 = sl["vel"] as Vector3
		svel.y -= 18.0 * delta
		var spos: Vector3 = (sl["pos"] as Vector3) + svel * delta
		if spos.y <= 0.02 and svel.y < 0.0:
			spos.y = 0.02
			svel.y = -svel.y * 0.35
			svel.x *= 0.72
			svel.z *= 0.72
		sl["pos"] = spos
		sl["vel"] = svel
		sl["rot"] = (sl["rot"] as Vector3) + (sl["rot_vel"] as Vector3) * delta

	if is_instance_valid(_slag_mm):
		var slag_cnt: int = mini(_slags.size(), MAX_SLAG)
		_slag_mm.visible_instance_count = slag_cnt
		for idx in range(slag_cnt):
			var sl: Dictionary = _slags[idx]
			var fade_sc: float = float(sl["scale"]) * (1.0 - clampf(float(sl["life"]) / float(sl["max_life"]), 0.0, 1.0) * 0.65)
			var b := Basis.from_euler(sl["rot"] as Vector3).scaled(Vector3(fade_sc, fade_sc, fade_sc))
			_slag_mm.set_instance_transform(idx, Transform3D(b, sl["pos"] as Vector3))

	for i in range(_water_puffs.size() - 1, -1, -1):
		var wf: Dictionary = _water_puffs[i]
		wf["life"] = float(wf["life"]) - delta
		var wn := wf["node"] as Node3D
		if float(wf["life"]) <= 0.0 or not is_instance_valid(wn):
			if is_instance_valid(wn):
				wn.queue_free()
			_water_puffs.remove_at(i)
		else:
			var wvel: Vector3 = wf["vel"] as Vector3
			wvel.y -= 5.4 * delta
			wvel *= exp(-delta * 2.8)
			wf["vel"] = wvel
			wn.position += wvel * delta
			var prog_w: float = 1.0 - clampf(float(wf["life"]) / maxf(float(wf["max_life"]), 0.001), 0.0, 1.0)
			var env_w: float = sin(prog_w * PI)
			var sc_w: float = lerpf(float(wf["start_s"]), float(wf["end_s"]), prog_w) * maxf(0.08, env_w)
			wn.scale = Vector3(sc_w, sc_w, sc_w)

	for i in range(_water_droplets.size() - 1, -1, -1):
		var wd: Dictionary = _water_droplets[i]
		wd["life"] = float(wd["life"]) - delta
		var dn := wd["node"] as Node3D
		if float(wd["life"]) <= 0.0 or not is_instance_valid(dn):
			if is_instance_valid(dn):
				dn.queue_free()
			_water_droplets.remove_at(i)
		else:
			var dvel: Vector3 = wd["vel"] as Vector3
			dvel.y -= 17.5 * delta
			wd["vel"] = dvel
			dn.position += dvel * delta
			if dn.position.y < 0.02:
				dn.queue_free()
				_water_droplets.remove_at(i)
				continue
			var spd_d: float = dvel.length()
			if spd_d > 0.2:
				var dir_d: Vector3 = dvel / spd_d
				var ref_d: Vector3 = Vector3.RIGHT if absf(dir_d.y) > 0.9 else Vector3.UP
				var right_d: Vector3 = dir_d.cross(ref_d).normalized()
				var fwd_d: Vector3 = right_d.cross(dir_d).normalized()
				var stretch: float = clampf(spd_d * 0.14, 0.5, 1.8)
				dn.basis = Basis(right_d, dir_d * stretch, fwd_d)

	for i in range(_emp_waves.size() - 1, -1, -1):
		var ew: Dictionary = _emp_waves[i]
		ew["life"] = float(ew["life"]) - delta
		var n := ew["node"] as Node3D
		if float(ew["life"]) <= 0.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			_emp_waves.remove_at(i)
		else:
			var prog_e: float = 1.0 - float(ew["life"]) / float(ew["max_life"])
			var sc_e: float = 0.6 + prog_e * EMP_RADIUS
			n.scale = Vector3(sc_e, 1.0, sc_e)
			var esm := ew.get("mat", null) as ShaderMaterial
			if esm != null:
				esm.set_shader_parameter("u_alpha", (1.0 - prog_e) * (1.0 - prog_e))

	if _finish_celebration_timer > 0.0:
		_finish_celebration_timer = maxf(0.0, _finish_celebration_timer - delta)
		if _ensure_confetti_system():
			_finish_celebration_acc += delta * 12.0
			var ref_z: float = FINISH_Z - 12.0
			if _riders.has(_local_pid):
				var lb := _riders[_local_pid]["body"] as CharacterBody3D
				if is_instance_valid(lb):
					ref_z = lb.position.z - 6.0
			while _finish_celebration_acc >= 1.0:
				_finish_celebration_acc -= 1.0
				var sp3 := Vector3(randf_range(-TRACK_HALF_W + 0.6, TRACK_HALF_W - 0.6), randf_range(7.2, 10.2), ref_z + randf_range(-14.0, 8.0))
				_push_confetti_3d(sp3, Vector3(randf_range(-1.6, 1.6), randf_range(-1.5, 0.5), randf_range(-2.5, 1.5)), randf_range(1.7, 2.5))

	if not _confetti_3d.is_empty():
		var c_drag: float = exp(-delta * 1.95)
		for i in range(_confetti_3d.size() - 1, -1, -1):
			var cf: Dictionary = _confetti_3d[i]
			var l_new: float = float(cf["life"]) + delta
			if l_new >= float(cf["max_life"]):
				var last_c: int = _confetti_3d.size() - 1
				if i != last_c:
					_confetti_3d[i] = _confetti_3d[last_c]
				_confetti_3d.pop_back()
				continue
			cf["life"] = l_new
			var cpos: Vector3 = cf["pos"] as Vector3
			var cvel: Vector3 = cf["vel"] as Vector3
			if cpos.y > 0.04:
				cvel.x *= c_drag
				cvel.z *= c_drag
				cvel.y = maxf(cvel.y - 4.8 * delta, -2.55)
				var sw_p: float = float(cf["sway_p"]) + float(cf["sway_f"]) * delta
				cf["sway_p"] = sw_p
				cpos += (cvel + Vector3(sin(sw_p) * 1.65, 0.0, cos(sw_p * 0.8) * 0.85)) * delta
				cf["rot"] = (cf["rot"] as Vector3) + (cf["rot_vel"] as Vector3) * delta
				if cpos.y <= 0.04:
					cpos.y = 0.04
					cvel = Vector3.ZERO
					var cur_r: Vector3 = cf["rot"] as Vector3
					cf["rot"] = Vector3(PI * 0.5, cur_r.y, 0.0)
			cf["pos"] = cpos
			cf["vel"] = cvel

	if is_instance_valid(_confetti_mm):
		var c_cnt: int = mini(_confetti_3d.size(), MAX_CONFETTI_3D)
		if c_cnt == 0:
			if _confetti_mm.visible_instance_count != 0:
				_confetti_mm.visible_instance_count = 0
		else:
			_confetti_3d_tick += 1
			if (_confetti_3d_tick & 1) == 0 or _confetti_mm.visible_instance_count != c_cnt:
				_confetti_mm.visible_instance_count = c_cnt
				for idx in range(c_cnt):
					var cf: Dictionary = _confetti_3d[idx]
					var fade_t: float = clampf((float(cf["max_life"]) - float(cf["life"])) / 0.7, 0.0, 1.0)
					var sc_v: Vector3 = (cf["scale"] as Vector3) * fade_t
					var cb := Basis.from_euler(cf["rot"] as Vector3).scaled(sc_v)
					_confetti_mm.set_instance_transform(idx, Transform3D(cb, cf["pos"] as Vector3))
					_confetti_mm.set_instance_color(idx, cf["col"] as Color)

	if _confetti_2d != null:
		_confetti_2d.step(delta)


func _update_camera(delta: float) -> void:
	if _cam == null:
		return
	var cam_pid: int = _resolve_camera_pid()
	if not _riders.has(cam_pid):
		return
	var lr: Dictionary = _riders[cam_pid]
	var body := lr["body"] as CharacterBody3D
	if not is_instance_valid(body):
		return

	var spd_ratio: float = clampf(float(lr["forward_speed"]) / MAX_FORWARD_SPEED, 0.0, 1.0)
	var shake := Vector3.ZERO
	if cam_pid == _local_pid and _shake_trauma > 0.001:
		var mag: float = _shake_trauma * _shake_trauma * 0.35
		shake = Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)

	# 轻微纪实跟拍手持感（低频自然呼吸微晃 + 路面微震动，不晕眩）
	var t_now: float = _race_elapsed + (COUNTDOWN_TIME - _countdown_left)
	var hand_x: float = sin(t_now * 2.1) * 0.055 + sin(t_now * 5.7) * 0.022 * spd_ratio
	var hand_y: float = cos(t_now * 2.7) * 0.042 + sin(t_now * 8.3) * 0.028 * spd_ratio

	var boost_extra: float = 0.0
	if float(lr.get("nitro_timer", 0.0)) > 0.0:
		boost_extra = 9.0
	elif float(lr.get("boost_timer", 0.0)) > 0.0:
		boost_extra = 6.0
	elif bool(lr.get("draft_active", false)):
		boost_extra = 3.5

	var desired := Vector3(
		clampf(body.position.x * 0.85, -TRACK_HALF_W + 2.2, TRACK_HALF_W - 2.2) + hand_x,
		3.95 + body.position.y * 0.65 + spd_ratio * 0.35 + hand_y,
		body.position.z + 8.4 + spd_ratio * 0.85 + boost_extra * 0.08
	)
	var target_fov: float = 56.0 + spd_ratio * 6.0 + boost_extra
	if _spectate_snap:
		_cam.position = desired
		_cam.fov = target_fov
		_spectate_snap = false
	else:
		_cam.position = _cam.position.lerp(desired, clampf(delta * 10.0, 0.0, 1.0)) + shake
		_cam.fov = lerpf(_cam.fov, target_fov, clampf(delta * 6.5, 0.0, 1.0))
	var look_target := Vector3(body.position.x * 0.90 + hand_x * 0.3, 1.32 + body.position.y * 0.5 + hand_y * 0.25, body.position.z - 14.0)
	if not _cam.position.is_equal_approx(look_target):
		_cam.look_at(look_target, Vector3.UP)


func _update_hud(delta: float) -> void:
	if _timer_label != null:
		var rem_s: float = maxf(0.0, ROUND_TIME - _race_elapsed)
		var rem_i: int = maxi(0, int(ceil(rem_s)))
		var mins: int = rem_i / 60
		var secs: int = rem_i % 60
		_timer_label.text = "%02d:%02d" % [mins, secs]
		_timer_label.add_theme_color_override("font_color", Color("#e85346") if rem_s <= 15.0 else Color.WHITE)

	if _center_label != null:
		if _countdown_left > 0.0:
			var cd_num: int = int(ceil(_countdown_left))
			_center_label.text = str(cd_num)
			_center_label.visible = true
		elif _race_elapsed < 0.85:
			_center_label.text = "GO!"
			_center_label.visible = true
		else:
			_center_label.visible = false

	if not _riders.has(_local_pid):
		return
	var lr: Dictionary = _riders[_local_pid]
	var lbody := lr["body"] as CharacterBody3D
	if not is_instance_valid(lbody):
		return

	var view_pid: int = _resolve_camera_pid()
	var vr: Dictionary = _riders.get(view_pid, lr) as Dictionary
	if _speed_label != null:
		var kmh: int = int(round(float(vr["forward_speed"]) * 3.6))
		_speed_label.text = "%d km/h" % kmh
		var slowed: bool = float(vr["hit_stun_timer"]) > 0.0 or float(vr["banana_slip_timer"]) > 0.0
		_speed_label.add_theme_color_override("font_color", Color("#e85346") if slowed else Color("#f0dec8"))
	if _spectate_label != null:
		if bool(lr["finished"]) and not _ended:
			if view_pid != _local_pid:
				var spec_txt: String = "观战视角: %s   [空格 切换]" % str(vr.get("nick", "车手"))
				if _spectate_label.text != spec_txt:
					_spectate_label.text = spec_txt
				if not _spectate_label.visible:
					_spectate_label.visible = true
			elif _has_other_spectate_target():
				var hint_txt: String = "[空格] 切换观战其他玩家"
				if _spectate_label.text != hint_txt:
					_spectate_label.text = hint_txt
				if not _spectate_label.visible:
					_spectate_label.visible = true
			elif _spectate_label.visible:
				_spectate_label.visible = false
		elif _spectate_label.visible:
			_spectate_label.visible = false
	if _item_panel != null:
		var it: int = int(lr.get("item_type", ITEM_NONE))
		var show_item: bool = (it != ITEM_NONE) and not bool(lr["finished"])
		if not show_item:
			_item_panel.visible = false
			_item_roulette_timer = 0.0
			_item_roulette_lock_flash = 0.0
		else:
			_item_panel.visible = true
			var shown_it: int = it
			var is_spinning: bool = false
			if _item_roulette_timer > 0.0:
				_item_roulette_timer = maxf(0.0, _item_roulette_timer - delta)
				if _item_roulette_timer > 0.10:
					is_spinning = true
					var spin_prog: float = 1.0 - clampf((_item_roulette_timer - 0.10) / 0.45, 0.0, 1.0)
					var step_iv: float = lerpf(0.042, 0.12, spin_prog * spin_prog)
					_item_roulette_step_acc += delta
					if _item_roulette_step_acc >= step_iv:
						_item_roulette_step_acc = 0.0
						_item_roulette_display = (_item_roulette_display % 4) + 1
					shown_it = _item_roulette_display
					var bob: float = 1.0 + sin(spin_prog * PI * 8.0) * 0.05
					_item_panel.scale = Vector2(bob, bob)
				else:
					if _item_roulette_lock_flash <= 0.0:
						_item_roulette_lock_flash = 0.28
					shown_it = it
			else:
				shown_it = it

			if _item_roulette_lock_flash > 0.0:
				_item_roulette_lock_flash = maxf(0.0, _item_roulette_lock_flash - delta)
				var f_t: float = _item_roulette_lock_flash / 0.28
				var pop_sc: float = 1.0 + sin(f_t * PI) * 0.22
				_item_panel.scale = Vector2(pop_sc, pop_sc)
			elif not is_spinning:
				_item_panel.scale = _item_panel.scale.lerp(Vector2.ONE, clampf(delta * 14.0, 0.0, 1.0))

			var badge_s: String = "蕉"
			var name_s: String = "香蕉皮"
			var hint_s: String = "[空格 向后丢出]"
			var icol: Color = Color("#f0cb46")
			match shown_it:
				ITEM_BANANA:
					badge_s = "蕉"
					name_s = "香蕉皮"
					hint_s = "[空格 向后丢出]"
					icol = Color("#f0cb46")
				ITEM_WRENCH:
					badge_s = "扳"
					name_s = "飞旋扳手"
					hint_s = "[空格 向前掷出]"
					icol = Color("#dfe6ed")
				ITEM_NITRO:
					badge_s = "氮"
					name_s = "过载氮气"
					hint_s = "[空格 霸体冲刺]"
					icol = Color("#ff7433")
				ITEM_EMP:
					badge_s = "电"
					name_s = "电磁脉冲"
					hint_s = "[空格 震飞周围]"
					icol = Color("#4ad8ff")
			if _item_icon_lbl != null:
				_item_icon_lbl.text = badge_s
			if _item_badge_style != null:
				_item_badge_style.bg_color = icol
			if _item_name_lbl != null:
				_item_name_lbl.text = name_s
				_item_name_lbl.add_theme_color_override("font_color", Color.WHITE if _item_roulette_lock_flash > 0.15 else icol)
			if _item_hint_lbl != null:
				_item_hint_lbl.text = "抽取道具中..." if is_spinning else hint_s
			if _item_panel_style != null:
				var b_col: Color = Color.WHITE.lerp(icol, 1.0 - clampf(_item_roulette_lock_flash * 3.5, 0.0, 1.0))
				_item_panel_style.border_color = b_col
				_item_panel_style.bg_color = Color(0.22, 0.20, 0.16, 0.92) if _item_roulette_lock_flash > 0.14 else Color(0.09, 0.10, 0.12, 0.86)

	if _dist_label != null:
		var prog: int = clampi(int(round(-lbody.position.z)), 0, int(TRACK_LENGTH))
		_dist_label.text = "%dm / %dm" % [prog, int(TRACK_LENGTH)]

	if _rank_label != null:
		var rank_val: int = 1
		var total_cnt: int = _riders.size()
		var my_fin: int = int(lr["finish_order"])
		for pid in _riders.keys():
			if pid == _local_pid:
				continue
			var orider: Dictionary = _riders[pid]
			var ofin: int = int(orider["finish_order"])
			if my_fin > 0:
				if ofin > 0 and ofin < my_fin:
					rank_val += 1
			else:
				if ofin > 0:
					rank_val += 1
				else:
					var ob := orider["body"] as CharacterBody3D
					if is_instance_valid(ob) and ob.position.z < lbody.position.z:
						rank_val += 1
		_rank_label.text = "#%d / %d" % [rank_val, total_cnt]

	var can_hit_l: bool = false
	var can_hit_r: bool = false
	var warn_rear_l: bool = false
	var warn_rear_r: bool = false
	if _countdown_left <= 0.0 and not bool(lr["finished"]):
		for opid in _riders.keys():
			if opid == _local_pid:
				continue
			var orider: Dictionary = _riders[opid]
			if bool(orider["disconnected"]) or bool(orider["finished"]):
				continue
			var obody := orider["body"] as CharacterBody3D
			if not is_instance_valid(obody):
				continue
			var lp: Vector3 = lbody.to_local(obody.global_position)
			if absf(lp.x) <= PUNCH_MAX_X and absf(lp.z) <= PUNCH_MAX_Z:
				if lp.x < 0.0:
					can_hit_l = true
				else:
					can_hit_r = true
			elif lp.z > 1.4 and lp.z < 9.5 and absf(lp.x) <= 3.6:
				if lp.x < 0.0:
					warn_rear_l = true
				else:
					warn_rear_r = true
	if _melee_left_lbl != null:
		if can_hit_l:
			_melee_left_lbl.text = "◄ 左键挥拳"
			_melee_left_lbl.add_theme_color_override("font_color", Color("#ff5a36"))
			_melee_left_lbl.visible = true
		elif warn_rear_l:
			_melee_left_lbl.text = "◄ 后方逼近"
			_melee_left_lbl.add_theme_color_override("font_color", Color("#ffbe4f"))
			_melee_left_lbl.visible = true
		else:
			_melee_left_lbl.visible = false
	if _melee_right_lbl != null:
		if can_hit_r:
			_melee_right_lbl.text = "右键挥拳 ►"
			_melee_right_lbl.add_theme_color_override("font_color", Color("#ff5a36"))
			_melee_right_lbl.visible = true
		elif warn_rear_r:
			_melee_right_lbl.text = "后方逼近 ►"
			_melee_right_lbl.add_theme_color_override("font_color", Color("#ffbe4f"))
			_melee_right_lbl.visible = true
		else:
			_melee_right_lbl.visible = false

	if _vignette != null:
		var target_a: float = 0.28 if float(lr["hit_stun_timer"]) > 0.0 else minf(0.24, _shake_trauma * 0.45)
		_vignette.color = _vignette.color.lerp(Color(1.0, 0.14, 0.05, target_a), clampf(delta * 10.0, 0.0, 1.0))


@rpc("authority", "call_remote", "reliable")
func _rpc_round_end(final_ranks: Dictionary = {}) -> void:
	if _is_server_sim or _ended:
		return
	_ended = true
	_active = false
	for wp in _wrench_projectiles:
		var wn = wp.get("node", null)
		if wn is Node and is_instance_valid(wn):
			(wn as Node).queue_free()
	_wrench_projectiles.clear()
	if _spectate_label != null:
		_spectate_label.visible = false
	if _confetti_2d != null:
		_confetti_2d.reset_confetti()
	if _center_label != null and final_ranks.has(_local_pid):
		_center_label.text = "比赛结束  第 %d 名" % int(final_ranks[_local_pid])
		_center_label.visible = true


func _finalize_round() -> void:
	if _ended:
		return
	_ended = true
	_active = false

	var ranked: Array = []
	for pid in _riders.keys():
		var r: Dictionary = _riders[pid]
		if bool(r.get("disconnected", false)):
			_scores[pid] = 0
			continue
		var body := r["body"] as CharacterBody3D
		var progress_z: float = -body.position.z if is_instance_valid(body) else 0.0
		ranked.append({
			"pid": pid,
			"finish_order": int(r["finish_order"]),
			"progress": progress_z,
		})

	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var fa: int = int(a["finish_order"])
		var fb: int = int(b["finish_order"])
		if fa > 0 and fb > 0:
			return fa < fb
		if fa > 0:
			return true
		if fb > 0:
			return false
		return float(a["progress"]) > float(b["progress"])
	)

	var n: int = ranked.size()
	var local_rank: int = 1
	var rank_map: Dictionary = {}
	var sb = Engine.get_meta(&"mpgm_score_balancer") if Engine.has_meta(&"mpgm_score_balancer") else null
	for idx in range(n):
		var pid: int = int(ranked[idx]["pid"])
		rank_map[pid] = idx + 1
		if pid == _local_pid:
			local_rank = idx + 1
		if sb != null:
			_scores[pid] = int(sb.call("ranked_score_1based", idx + 1, n))
		elif n <= 4:
			_scores[pid] = maxi(1, 5 - (idx + 1))
		else:
			_scores[pid] = maxi(1, n - idx)

	if _spectate_label != null:
		_spectate_label.visible = false
	if _confetti_2d != null:
		_confetti_2d.reset_confetti()
	if _center_label != null:
		_center_label.text = "比赛结束  第 %d 名" % local_rank
		_center_label.visible = true

	if is_inside_tree() and multiplayer != null and multiplayer.has_multiplayer_peer():
		_rpc_round_end.rpc(rank_map)

	round_finished.emit(_scores)
