extends RefCounted

## Gritty Machine-Party Industrial Underground Chamber & Centripetal Round-Table Stage,
## Overhead Industrial Hood Spot Lamp with Real-Time Shadows, Bolted Gold Lockbox Tray,
## Inward-Facing Seated Character Rigs, Hinged Rusty Steel Blast Flaps,
## Baked Desert Eagle Gun Rigs, and 128x128 CRT Icon for Bonus Standoff v2 (暗槍分紅).

const TEX_FLOOR_CONCRETE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_dvd roomba floor5.png"
const TEX_FLOOR_TILES := "res://minigames/burn_recycle/models/burn recycle visuals6/burn recycle visuals6_bnr floor tiles.png"
const TEX_BRICK_WALL := "res://minigames/burn_recycle/models/burn recycle visuals6/burn recycle visuals6_burn and recycle brick wall bake.png"
const TEX_PLASTER_NORMAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_plaster damaged normal.png"
const TEX_WALL_PANEL_A := "res://minigames/green_pea/models/pea dinner scene4/pea dinner scene4_metal wall panel3.png"
const TEX_WALL_PANEL_B := "res://minigames/green_pea/models/pea dinner scene4/pea dinner scene4_metal wall panel4.png"
const TEX_TABLE_METAL := "res://minigames/green_pea/models/pea dinner scene4/pea dinner scene4_metal sheet2 table.png"
const TEX_CHAIR_METAL := "res://minigames/green_pea/models/pea dinner scene4/pea dinner scene4_metal sheet2 chair.png"
const TEX_CARDBOARD := "res://minigames/green_pea/models/pea dinner scene4/pea dinner scene4_cardboard box2.png"
const TEX_OFFICE_CHAIR := "res://minigames/knife_at_the_office/models/kato office art1/kato office art1_office chair.png"
const TEX_WOOD_TABLE := "res://minigames/knife_at_the_office/models/kato office art1/kato office art1_office wood table2.png"
const TEX_THREADPLATE := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_threadplate albedo.png"
const TEX_DARK_METAL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_shotgun device metal darkened3.png"
const TEX_CONTROL_PANEL := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2_chisel gauntlet control panel1.png"
const TEX_HEAVY_RUST := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust2.png"
const TEX_RUST_PAINTED := "res://minigames/junk_platform/models/junk platform visuals2/junk platform visuals2_heavy rust painted2.png"
const TEX_METAL_PLATE := "res://minigames/dvd_roomba/models/dvd roomba visuals1_metal plate1.png"
const TEX_PIPES := "res://minigames/forklift_certified/models/forklift certified visuals1/forklift certified visuals1_fc pipes2.png"
const TEX_DEAGLE_BAKE := "res://minigames/green_pea/models/pea game coach with deagle1/pea game coach with deagle1_desert eagle bake1.png"
const TEX_FIREARM_STEEL := "res://minigames/manufacture_gun/models/manufacture gun firearm final1/manufacture gun firearm final1_stainless steel firearm.png"
const TEX_DECAL_STAIN := "res://textures/decal stain masked1.png"
const TEX_DECAL_SCORCH := "res://textures/decals/explosion_mark.png"
const GLB_WALL_LAMP := "res://models/elevator light2/elevator light2.glb"
const GLB_FAN := "res://minigames/smoke_break/models/smoke break fan1/smoke break fan1.glb"
const GLB_SERVER_RACK := "res://minigames/intermission_new/models/intermission server rack temp1/intermission server rack temp1.glb"

const ANIM_CHAR_SIT := "res://minigames/green_pea/animations/sitting_on_dinner_chair_idle.res"
const ANIM_CHAR_SIT_ALT := "res://minigames/green_pea/animations/sitting_on_dinner_chair_idle2.res"
const ANIM_CHAR_DEATH := "res://minigames/green_pea/animations/death_1.res"
const GLB_PLAYER := "res://minigames/exploding_collar_race/models/main character2/main character2.glb"
const GLB_FIREARM := "res://minigames/manufacture_gun/models/manufacture gun firearm final1/manufacture gun firearm final1.glb"
const GLB_WORKLAMP := "res://minigames/manufacture_gun/models/manufacture gun workstation lamp1/manufacture gun workstation lamp1.glb"
const GLB_DINNER_SCENE := "res://minigames/green_pea/models/pea dinner scene4/pea dinner scene4.glb"
const GLB_MG_PROPS := "res://minigames/manufacture_gun/models/manufacture gun artwork pass2/manufacture gun artwork pass2.glb"
const GLB_CHISEL_ART := "res://minigames/chisel_gauntlet_multiplayer/models/chisel gauntlet art2/chisel gauntlet art2.glb"
const TEX_EYE_OPEN := "res://minigames/exploding_collar_race/models/main character2/main character2_main character eye open.png"
const TEX_EYE_CLOSED := "res://minigames/exploding_collar_race/models/main character2/main character2_eye closed.png"

const POSE_IDLE := 0
const POSE_GRAB := 1
const POSE_SHOOT := 2
const POSE_DUCK := 3
const POSE_DEAD := 4


class SeatedPoseModifier extends SkeletonModifier3D:
	const ST_IDLE := 0
	const ST_GRAB := 1
	const ST_SHOOT := 2
	const ST_DUCK := 3
	const ST_DEAD := 4

	var pose_state: int = ST_IDLE
	var target_pose_state: int = ST_IDLE
	var pose_blend: float = 0.0
	var target_dir_sk: Vector3 = Vector3(1.0, 0.0, 0.0)
	var aim_world_pos: Vector3 = Vector3.ZERO
	var _smooth_aim_world: Vector3 = Vector3.ZERO
	var gun_pivot_ref: Node3D = null
	var gun_posed: bool = false
	var recoil: float = 0.0
	var grab_phase: float = 0.0
	var grab_scoop: float = 0.0
	var duck_flinch: float = 0.0

	var _bones_cached: bool = false
	var _hips_idx: int = -1
	var _spine_idx: int = -1
	var _chest_idx: int = -1
	var _head_idx: int = -1
	var _upper_arm_r_idx: int = -1
	var _forearm_r_idx: int = -1
	var _hand_r_idx: int = -1
	var _fingers1_r_idx: int = -1
	var _fingers2_r_idx: int = -1
	var _fingers3_r_idx: int = -1
	var _thumb1_r_idx: int = -1
	var _upper_arm_l_idx: int = -1
	var _forearm_l_idx: int = -1
	var _hand_l_idx: int = -1

	func set_pose_state(next_state: int, dir_sk: Vector3, cur_recoil: float, cur_grab_phase: float, dt: float, cur_grab_scoop: float = 0.0, cur_flinch: float = 0.0, max_blend: float = 1.0) -> void:
		var was_shooting: bool = (pose_state == ST_SHOOT)
		target_pose_state = next_state
		if next_state != ST_SHOOT:
			gun_posed = false
		var goal_blend: float = clampf(max_blend, 0.0, 1.0)
		if next_state == ST_DEAD or next_state == ST_IDLE:
			if next_state == ST_DEAD:
				pose_state = ST_DEAD
				pose_blend = 0.0
			else:
				pose_blend = move_toward(pose_blend, 0.0, maxf(dt, 0.0) * 10.0) if dt > 0.0 else 0.0
				if pose_blend <= 0.001:
					pose_state = ST_IDLE
		else:
			if pose_state != next_state:
				pose_state = next_state
			if dt <= 0.0:
				pose_blend = goal_blend
			else:
				pose_blend = move_toward(pose_blend, goal_blend, dt * 14.0)
		if next_state == ST_SHOOT:
			if dir_sk.length_squared() > 0.0001:
				var norm_dir: Vector3 = dir_sk.normalized()
				if was_shooting and dt > 0.0:
					var aim_t: float = clampf(dt * 16.0, 0.0, 1.0)
					target_dir_sk = target_dir_sk.lerp(norm_dir, aim_t).normalized()
				else:
					target_dir_sk = norm_dir
			if was_shooting and dt > 0.0 and _smooth_aim_world.length_squared() > 0.001:
				_smooth_aim_world = _smooth_aim_world.lerp(aim_world_pos, clampf(dt * 16.0, 0.0, 1.0))
			else:
				_smooth_aim_world = aim_world_pos
		elif pose_state != ST_SHOOT:
			_smooth_aim_world = Vector3.ZERO
		recoil = clampf(cur_recoil, 0.0, 1.0)
		grab_phase = cur_grab_phase
		grab_scoop = clampf(cur_grab_scoop, 0.0, 1.0)
		duck_flinch = clampf(cur_flinch, 0.0, 1.0)

	func _cache_bones(sk: Skeleton3D) -> void:
		if _bones_cached or sk == null:
			return
		_bones_cached = true
		_hips_idx = sk.find_bone("hips")
		_spine_idx = sk.find_bone("spine")
		_chest_idx = sk.find_bone("chest")
		_head_idx = sk.find_bone("head")
		_upper_arm_r_idx = sk.find_bone("upper_arm.R")
		_forearm_r_idx = sk.find_bone("forearm.R")
		_hand_r_idx = sk.find_bone("hand.R")
		_fingers1_r_idx = sk.find_bone("fingers1.R")
		_fingers2_r_idx = sk.find_bone("fingers2.R")
		_fingers3_r_idx = sk.find_bone("fingers3.R")
		_thumb1_r_idx = sk.find_bone("thumb1.R")
		_upper_arm_l_idx = sk.find_bone("upper_arm.L")
		_forearm_l_idx = sk.find_bone("forearm.L")
		_hand_l_idx = sk.find_bone("hand.L")

	func _rotate_bone_global(sk: Skeleton3D, idx: int, axis_sk: Vector3, angle_rad: float) -> void:
		if idx < 0 or absf(angle_rad) < 0.0005:
			return
		var gpose: Transform3D = sk.get_bone_global_pose(idx)
		var q_rot := Quaternion(axis_sk.normalized(), angle_rad)
		gpose.basis = Basis(q_rot) * gpose.basis
		sk.set_bone_global_pose(idx, gpose)

	func _curl_bone_local_z(sk: Skeleton3D, idx: int, angle_rad: float) -> void:
		if idx < 0 or absf(angle_rad) < 0.0005:
			return
		var cur_q: Quaternion = sk.get_bone_pose_rotation(idx)
		sk.set_bone_pose_rotation(idx, cur_q * Quaternion(Vector3.BACK, angle_rad))

	func _aim_limb_segment(sk: Skeleton3D, idx: int, child_idx: int, desired_dir_sk: Vector3, blend: float) -> void:
		if idx < 0 or child_idx < 0 or blend <= 0.001:
			return
		var target_n: Vector3 = desired_dir_sk.normalized()
		if target_n.length_squared() < 0.0001:
			return
		var p_pose: Transform3D = sk.get_bone_global_pose(idx)
		var c_pose: Transform3D = sk.get_bone_global_pose(child_idx)
		var cur_dir: Vector3 = (c_pose.origin - p_pose.origin).normalized()
		if cur_dir.length_squared() < 0.0001:
			return
		var dot_val: float = clampf(cur_dir.dot(target_n), -1.0, 1.0)
		var full_q: Quaternion = Quaternion.IDENTITY
		if dot_val < -0.998:
			var ortho: Vector3 = Vector3.UP.cross(cur_dir)
			if ortho.length_squared() < 0.001:
				ortho = Vector3.RIGHT.cross(cur_dir)
			full_q = Quaternion(ortho.normalized(), PI)
		elif dot_val < 0.9999:
			full_q = Quaternion(cur_dir, target_n)
		var q_blend: Quaternion = Quaternion.IDENTITY.slerp(full_q, clampf(blend, 0.0, 1.0))
		p_pose.basis = Basis(q_blend) * p_pose.basis
		sk.set_bone_global_pose(idx, p_pose)

	func _process_modification() -> void:
		var sk: Skeleton3D = get_skeleton()
		if sk == null:
			return
		_cache_bones(sk)
		if pose_state == ST_DEAD or pose_state == ST_IDLE or pose_blend <= 0.005:
			return
		var w: float = clampf(pose_blend, 0.0, 1.0)
		if pose_state == ST_SHOOT:
			var aim_yaw: float = clampf(atan2(-target_dir_sk.z, maxf(0.22, target_dir_sk.x)), -0.95, 0.95)
			var kick_pitch: float = 0.16 * recoil
			_rotate_bone_global(sk, _spine_idx, Vector3.UP, aim_yaw * 0.28 * w)
			_rotate_bone_global(sk, _spine_idx, Vector3.BACK, kick_pitch * 0.45 * w)
			_rotate_bone_global(sk, _chest_idx, Vector3.UP, aim_yaw * 0.42 * w)
			_rotate_bone_global(sk, _chest_idx, Vector3.BACK, kick_pitch * 0.65 * w)
			_rotate_bone_global(sk, _head_idx, Vector3.UP, aim_yaw * 0.26 * w)
			var up_dir: Vector3 = (target_dir_sk + Vector3(0.0, 0.06 + 0.22 * recoil, 0.02)).normalized()
			var fore_dir: Vector3 = (target_dir_sk + Vector3(0.0, 0.02 + 0.34 * recoil, 0.0)).normalized()
			_aim_limb_segment(sk, _upper_arm_r_idx, _forearm_r_idx, up_dir, 0.96 * w)
			_aim_limb_segment(sk, _forearm_r_idx, _hand_r_idx, fore_dir, 0.98 * w)
			_aim_limb_segment(sk, _hand_r_idx, _fingers1_r_idx, fore_dir, 0.92 * w)
			_curl_bone_local_z(sk, _fingers1_r_idx, -1.10 * w)
			_curl_bone_local_z(sk, _fingers2_r_idx, -1.25 * w)
			_curl_bone_local_z(sk, _fingers3_r_idx, -1.10 * w)
			_curl_bone_local_z(sk, _thumb1_r_idx, 0.55 * w)
			if gun_pivot_ref != null and is_instance_valid(gun_pivot_ref) and gun_pivot_ref.visible and gun_pivot_ref.is_inside_tree() and _hand_r_idx >= 0:
				var h_ori: Vector3 = sk.get_bone_global_pose(_hand_r_idx).origin
				var palm_sk: Vector3 = h_ori
				if _fingers1_r_idx >= 0:
					palm_sk = h_ori.lerp(sk.get_bone_global_pose(_fingers1_r_idx).origin, 0.58)
				gun_pivot_ref.global_position = sk.to_global(palm_sk)
				var look_target: Vector3 = _smooth_aim_world if _smooth_aim_world.length_squared() > 0.001 else aim_world_pos
				if look_target.distance_squared_to(gun_pivot_ref.global_position) > 0.04:
					gun_pivot_ref.look_at(look_target + Vector3(0.0, 0.24 * recoil, 0.0), Vector3.UP)
				gun_posed = true
		elif pose_state == ST_GRAB:
			var reach_osc: float = 0.10 * sin(grab_phase) * (1.0 - grab_scoop)
			var spine_lean: float = lerpf(-0.38, -0.22, grab_scoop)
			var chest_lean: float = lerpf(-0.32, -0.18, grab_scoop)
			var arm_fwd: float = lerpf(0.94, 0.62, grab_scoop)
			var fore_fwd: float = lerpf(0.96, 0.52, grab_scoop)
			var fore_y: float = lerpf(-0.22, -0.14, grab_scoop)
			var fore_in: float = lerpf(0.18, 0.38, grab_scoop)
			_rotate_bone_global(sk, _spine_idx, Vector3.BACK, spine_lean * w)
			_rotate_bone_global(sk, _chest_idx, Vector3.BACK, chest_lean * w)
			_rotate_bone_global(sk, _head_idx, Vector3.BACK, (0.28 - 0.18 * grab_scoop) * w)
			_aim_limb_segment(sk, _upper_arm_r_idx, _forearm_r_idx, Vector3(arm_fwd, -0.10 + reach_osc, -0.16), 0.92 * w)
			_aim_limb_segment(sk, _forearm_r_idx, _hand_r_idx, Vector3(fore_fwd, fore_y + reach_osc, -fore_in), 0.94 * w)
			_aim_limb_segment(sk, _upper_arm_l_idx, _forearm_l_idx, Vector3(arm_fwd, -0.10 - reach_osc, 0.16), 0.92 * w)
			_aim_limb_segment(sk, _forearm_l_idx, _hand_l_idx, Vector3(fore_fwd, fore_y - reach_osc, fore_in), 0.94 * w)
		elif pose_state == ST_DUCK:
			if _hips_idx >= 0:
				var hpose: Transform3D = sk.get_bone_global_pose(_hips_idx)
				hpose.origin.y -= (0.16 + 0.05 * duck_flinch) * w
				sk.set_bone_global_pose(_hips_idx, hpose)
			_rotate_bone_global(sk, _spine_idx, Vector3.BACK, (-0.62 - 0.16 * duck_flinch) * w)
			_rotate_bone_global(sk, _chest_idx, Vector3.BACK, (-0.58 - 0.12 * duck_flinch) * w)
			_rotate_bone_global(sk, _head_idx, Vector3.BACK, (-0.45 - 0.22 * duck_flinch) * w)
			_aim_limb_segment(sk, _upper_arm_r_idx, _forearm_r_idx, Vector3(0.84, 0.20, 0.26), 0.95 * w)
			_aim_limb_segment(sk, _forearm_r_idx, _hand_r_idx, Vector3(0.22, 0.24, -0.84), 0.95 * w)
			_aim_limb_segment(sk, _upper_arm_l_idx, _forearm_l_idx, Vector3(0.84, 0.20, -0.26), 0.95 * w)
			_aim_limb_segment(sk, _forearm_l_idx, _hand_l_idx, Vector3(0.22, 0.24, 0.84), 0.95 * w)


const SUIT_TEXTURES := [
	"res://modules/character_customization/character_customization_textures/main character painted red.png",
	"res://modules/character_customization/character_customization_textures/main character painted blue.png",
	"res://modules/character_customization/character_customization_textures/main character painted green.png",
	"res://modules/character_customization/character_customization_textures/main character painted yellow.png",
]

const HAT_COSMETICS := [
	{"path": "res://models/character cosmetics/cosmetic_tophat/cosmetic_tophat.glb", "tf": Transform3D(Basis(Vector3(8.158974e-05, -0.037862033, 0.99928296), Vector3(0.019726971, 0.999088, 0.037853032), Vector3(-0.999805, 0.019709742, 0.00082841865)), Vector3(-0.037711527, -0.012129298, 0.0011413771))},
	{"path": "res://models/character cosmetics/cosmetic_traffic cone/cosmetic_traffic cone.glb", "tf": Transform3D(Basis(Vector3(8.235251e-05, 0.01972697, -0.999805), Vector3(-0.037861828, 0.999088, 0.019709704), Vector3(0.99928296, 0.03785286, 0.0008291773)), Vector3(0.003989991, 0.022721278, 0.00048916205))},
	{"path": "res://models/character cosmetics/cosmetic_hard hat/cosmetic_hard hat.glb", "tf": Transform3D(Basis(Vector3(-4.4703484e-08, -1.8626451e-09, 1.0), Vector3(0.1583304, 0.9873862, 9.313226e-09), Vector3(-0.9873862, 0.15833038, -3.7252903e-08)), Vector3(0.073, -0.045, 0.0))},
	{"path": "res://models/character cosmetics/cosmetic_maska helmet/cosmetic_maska helmet.glb", "tf": Transform3D(Basis(Vector3(7.8010664e-05, -0.035887193, 0.94715995), Vector3(0.018698016, 0.94697505, 0.035878647), Vector3(-0.94765496, 0.018681668, 0.00078588596)), Vector3(0.14080398, -0.25333482, -0.0127572995))},
	{"path": "res://models/character cosmetics/cosmetic_beer hat/cosmetic_beer hat.glb", "tf": Transform3D(Basis(Vector3(1.0025692e-06, -1.7719703e-12, 0.974151), Vector3(-1.4175761e-11, 0.974151, 1.7719849e-12), Vector3(-0.974152, -1.4175778e-11, 1.0025702e-06)), Vector3(-0.0142675, -0.0986309, -0.022806684))},
	{"path": "res://models/character cosmetics/cosmetic_cap blade/cosmetic_cap blade.glb", "tf": Transform3D(Basis(Vector3(0.003480548, 0.004266754, 0.956244), Vector3(0.113083966, 0.94953805, -0.0046484363), Vector3(-0.949544, 0.11309913, 0.0029515137)), Vector3(0.084976204, -0.106761985, -0.0011991335))},
	{"path": "res://models/character cosmetics/cosmetic_drill sgt hat/cosmetic_drill sgt hat.glb", "tf": Transform3D(Basis(Vector3(-4.4703484e-08, 1.8626451e-09, 1.0), Vector3(0.10154249, 0.9948314, 3.7252903e-09), Vector3(-0.9948314, 0.10154248, -3.7252903e-08)), Vector3(0.026, -0.018, 0.0))},
	{"path": "res://models/character cosmetics/cosmetic_rubiks cube/cosmetic_rubiks cube.glb", "tf": Transform3D(Basis(Vector3(-0.0005221995, -0.03484504, 0.9993929), Vector3(0.0957382, 0.9947999, 0.034734927), Vector3(-0.995406, 0.095698185, 0.0028165167)), Vector3(-0.042844664, -0.28462917, -0.0064088996))},
]

const HAT_COSMETIC_BY_NAME := {
	"tophat": 0, "traffic_cone": 1, "hard_hat": 2, "maska_helmet": 3,
	"beer_hat": 4, "cap_blade": 5, "drill_sgt_hat": 6, "rubiks_cube": 7,
}

const GLASSES_COSMETICS := {
	0: {"path": "res://models/character cosmetics/cosmetic_glasses sunglasses/cosmetic_glasses sunglasses.glb", "tf": Transform3D(Basis(Vector3(-0.000494335, -0.00512526, 0.999987), Vector3(-0.0133705, 0.999898, 0.00511819), Vector3(-0.99991, -0.0133678, -0.000562828)), Vector3(0.249448, 0.222335, 6.0644e-05))},
	5: {"path": "res://models/character cosmetics/cosmetic_reading glasses/cosmetic_reading glasses.glb", "tf": Transform3D(Basis(Vector3(0.00952975, -0.0227329, 0.999696), Vector3(-0.141247, 0.989687, 0.0238517), Vector3(-0.989929, -0.141432, 0.00622053)), Vector3(0.253487, 0.231504, -0.0139316))},
}

const GLASSES_COSMETIC_BY_NAME := {
	"sunglasses": 0, "reading_glasses": 5,
}

static var _pck_checked: bool = false
static var _pck_available: bool = false
static var _cjk_font_cache: Font = null
static var _glb_subnode_cache: Dictionary = {}


static func _patch_vanilla_missing_uids() -> void:
	var uid_id: int = ResourceUID.text_to_id("uid://bbt22o4ie3o55")
	var tex_path: String = "res://minigames/manufacture_gun/models/manufacture gun artwork pass2/manufacture gun artwork pass2_factory floor4.png"
	if uid_id != ResourceUID.INVALID_ID and not ResourceUID.has_id(uid_id) and ResourceLoader.exists(tex_path):
		ResourceUID.add_id(uid_id, tex_path)


static func ensure_game_pck_mounted() -> bool:
	if _pck_checked:
		return _pck_available
	_pck_checked = true
	if ResourceLoader.exists("res://fonts/Terminal F4.ttf"):
		_pck_available = true
		_patch_vanilla_missing_uids()
		return true
	var pck_path: String = OS.get_environment("MP_PCK_PATH")
	if not pck_path.is_empty() and FileAccess.file_exists(pck_path):
		if ProjectSettings.load_resource_pack(pck_path, false):
			_pck_available = ResourceLoader.exists("res://fonts/Terminal F4.ttf")
			if _pck_available:
				_patch_vanilla_missing_uids()
			return _pck_available
	_pck_available = false
	return false


static func load_optional(path: String):
	if ResourceLoader.exists(path):
		return load(path)
	return null


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	for ch in node.get_children():
		ch.owner = owner_root
		_set_owner_recursive(ch, owner_root)


static func _preload_glb_subnodes(glb_path: String, node_names: Array) -> void:
	var missing: Array = []
	for raw_n in node_names:
		var nm: String = str(raw_n)
		if not _glb_subnode_cache.has(glb_path + "::" + nm):
			missing.append(nm)
	if missing.is_empty():
		return
	var packed = load_optional(glb_path)
	if not (packed is PackedScene):
		for raw_m in missing:
			_glb_subnode_cache[glb_path + "::" + str(raw_m)] = null
		return
	var scene_inst: Node = (packed as PackedScene).instantiate()
	for raw_m in missing:
		var m_name: String = str(raw_m)
		var out_pack: PackedScene = null
		var found := scene_inst.find_child(m_name, true, false)
		if found is Node3D:
			var clone := (found as Node3D).duplicate() as Node3D
			if clone != null:
				_strip_prop_collisions(clone)
				clone.position = Vector3.ZERO
				clone.rotation = Vector3.ZERO
				clone.scale = Vector3.ONE
				_set_owner_recursive(clone, clone)
				var ps := PackedScene.new()
				if ps.pack(clone) == OK:
					out_pack = ps
				clone.free()
		_glb_subnode_cache[glb_path + "::" + m_name] = out_pack
	scene_inst.free()


static func _instantiate_glb_prop(glb_path: String, node_name: String) -> Node3D:
	var key: String = glb_path + "::" + node_name
	if not _glb_subnode_cache.has(key):
		_preload_glb_subnodes(glb_path, [node_name])
	var cached = _glb_subnode_cache.get(key, null)
	if cached is PackedScene:
		var inst := (cached as PackedScene).instantiate() as Node3D
		if inst != null:
			_strip_prop_collisions(inst)
			return inst
	return null


static func _weather_node_materials(node: Node, tint: Color, metallic_val: float, roughness_val: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var surf_cnt: int = mi.mesh.get_surface_count() if mi.mesh != null else 0
		for si in range(surf_cnt):
			var base_mat: Material = mi.get_active_material(si)
			if base_mat is StandardMaterial3D:
				var m := (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				m.albedo_color = m.albedo_color * tint
				m.metallic = metallic_val
				m.roughness = roughness_val
				mi.set_surface_override_material(si, m)
	for ch in node.get_children():
		_weather_node_materials(ch, tint, metallic_val, roughness_val)


static func load_terminal_font() -> Font:
	return load_optional("res://fonts/Terminal F4.ttf") as Font


static func load_cjk_terminal_font() -> Font:
	if _cjk_font_cache != null:
		return _cjk_font_cache
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray([
		"PingFang TC", "PingFang SC", "Microsoft JhengHei", "Microsoft YaHei",
		"Noto Sans CJK TC", "Noto Sans CJK SC", "Heiti TC", "Helvetica Neue", "Arial",
	])
	var raw: Font = load_terminal_font()
	if raw != null:
		var fv := FontVariation.new()
		fv.base_font = raw
		fv.fallbacks = [sys]
		_cjk_font_cache = fv
		return _cjk_font_cache
	_cjk_font_cache = sys
	return _cjk_font_cache


static func _make_mat(
	albedo: Color,
	metallic: float = 0.22,
	roughness: float = 0.86,
	emission: Color = Color.BLACK,
	emission_energy: float = 0.0,
	alpha: bool = false,
	unshaded: bool = false,
	tex_path: String = "",
	uv_scale: Vector3 = Vector3.ONE,
	normal_path: String = "",
	triplanar: bool = false,
	normal_scale: float = 0.72,
	nearest_mip: bool = true
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.metallic = metallic
	mat.roughness = roughness
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emission_energy
	if alpha:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if not tex_path.is_empty():
		var tex = load_optional(tex_path)
		if tex is Texture2D:
			mat.albedo_texture = tex as Texture2D
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if nearest_mip else BaseMaterial3D.TEXTURE_FILTER_NEAREST
			mat.uv1_scale = uv_scale
	if not normal_path.is_empty():
		var ntex = load_optional(normal_path)
		if ntex is Texture2D:
			mat.normal_enabled = true
			mat.normal_texture = ntex as Texture2D
			mat.normal_scale = normal_scale
	if triplanar:
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
	return mat


static func _strip_prop_collisions(node: Node) -> void:
	var children: Array = node.get_children()
	for raw_c in children:
		var c: Node = raw_c as Node
		if c is CollisionObject3D or c is CollisionShape3D:
			node.remove_child(c)
			c.free()
		else:
			_strip_prop_collisions(c)


static func _add_decal(
	parent: Node3D,
	tex: Texture2D,
	pos: Vector3,
	size: Vector3,
	modulate: Color,
	rot_y: float = 0.0
) -> void:
	if tex == null or parent == null:
		return
	var decal := Decal.new()
	decal.texture_albedo = tex
	decal.size = size
	decal.modulate = modulate
	decal.upper_fade = 0.25
	decal.lower_fade = 0.25
	decal.position = pos
	decal.rotation.y = rot_y
	parent.add_child(decal)


static func _box_mesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func _cyl_mesh(top_r: float, bot_r: float, h: float, segs: int = 24) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bot_r
	m.height = h
	m.radial_segments = segs
	return m


static func _sphere_mesh(radius: float, height: float, segs: int = 14) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = segs
	m.rings = 8
	return m


static func _torus_mesh(inner_r: float, outer_r: float, segs: int = 28) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner_r
	m.outer_radius = outer_r
	m.rings = segs
	m.ring_segments = 8
	return m


static func build_bonus_standoff_icon() -> Texture2D:
	## 256x256 monochrome (#000 / #e5e5e5) CRT silhouette: crosshair reticle, pistol & stacked gold bars.
	var image := Image.new()
	image.load_svg_from_string("""
	<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
	  <rect width="256" height="256" fill="#000"/>
	  <g fill="#e5e5e5">
	    <!-- Crosshair reticle behind pistol (clean top/bottom ticks, no side stubs) -->
	    <circle cx="128" cy="84" r="56" fill="none" stroke="#e5e5e5" stroke-width="11"/>
	    <rect x="122" y="12" width="12" height="28" rx="2"/>
	    <rect x="122" y="124" width="12" height="24" rx="2"/>
	    <!-- Heavy pistol silhouette with integrated front sight & bold black halo -->
	    <polygon points="54,54 176,54 178,46 190,46 192,54 202,62 202,84 104,84 84,136 48,136 66,84 50,76" stroke="#000" stroke-width="12" stroke-linejoin="round"/>
	    <polygon points="104,84 132,84 128,108 100,108" fill="none" stroke="#e5e5e5" stroke-width="7"/>
	    <!-- Three stacked vault gold bars -->
	    <polygon points="94,158 162,158 170,188 86,188" stroke="#000" stroke-width="8" stroke-linejoin="round"/>
	    <polygon points="48,194 118,194 126,226 40,226" stroke="#000" stroke-width="8" stroke-linejoin="round"/>
	    <polygon points="138,194 208,194 216,226 130,226" stroke="#000" stroke-width="8" stroke-linejoin="round"/>
	  </g>
	</svg>""")
	return ImageTexture.create_from_image(image)


static func preload_stage_assets() -> void:
	ensure_game_pck_mounted()
	_patch_vanilla_missing_uids()
	_preload_glb_subnodes(GLB_DINNER_SCENE, ["chair player0", "shelf", "cardboard box", "cardboard box_010"])
	_preload_glb_subnodes(GLB_MG_PROPS, ["desk center door", "door rusted1", "desk trolley"])
	_preload_glb_subnodes(GLB_CHISEL_ART, ["barrel", "wall light fixture_001"])


static func build_stage(parent: Node3D, cfg_script, player_count: int = 4) -> Dictionary:
	preload_stage_assets()
	var table_r: float = float(cfg_script.table_radius_for_count(player_count)) if cfg_script != null else 2.05
	var seat_r: float = float(cfg_script.seat_radius_for_count(player_count)) if cfg_script != null else 2.90

	var root := Node3D.new()
	root.name = "BonusStandoffVaultStage"
	if parent != null:
		parent.add_child(root)

	# Gritty Machine-Party industrial materials with vanilla textures, damaged normal maps & world triplanar
	var floor_tex_path: String = TEX_FLOOR_CONCRETE if ResourceLoader.exists(TEX_FLOOR_CONCRETE) else TEX_FLOOR_TILES
	var floor_mat := _make_mat(Color(0.68, 0.68, 0.66), 0.12, 0.90, Color.BLACK, 0.0, false, false, floor_tex_path, Vector3(0.32, 0.32, 0.32), TEX_PLASTER_NORMAL, true, 0.72)
	var treadplate_mat := _make_mat(Color(0.56, 0.58, 0.60), 0.36, 0.74, Color.BLACK, 0.0, false, false, TEX_THREADPLATE, Vector3(0.55, 0.55, 0.55), TEX_PLASTER_NORMAL, true, 0.55)
	var brick_wall_mat := _make_mat(Color(0.74, 0.72, 0.70), 0.04, 0.92, Color.BLACK, 0.0, false, false, TEX_BRICK_WALL, Vector3(0.28, 0.28, 0.28), TEX_PLASTER_NORMAL, true, 0.85)
	var metal_panel_a_mat := _make_mat(Color(0.70, 0.72, 0.70), 0.24, 0.84, Color.BLACK, 0.0, false, false, TEX_WALL_PANEL_A, Vector3(2.0, 2.0, 1.0), TEX_PLASTER_NORMAL, false, 0.55)
	var metal_panel_b_mat := _make_mat(Color(0.66, 0.68, 0.66), 0.26, 0.84, Color.BLACK, 0.0, false, false, TEX_WALL_PANEL_B, Vector3(1.0, 1.0, 1.0), TEX_PLASTER_NORMAL, false, 0.55)
	var rust_col_mat := _make_mat(Color(0.62, 0.56, 0.52), 0.32, 0.86, Color.BLACK, 0.0, false, false, TEX_HEAVY_RUST, Vector3(0.45, 0.45, 0.45), TEX_PLASTER_NORMAL, true, 0.78)
	var dark_metal_mat := _make_mat(Color(0.46, 0.48, 0.50), 0.42, 0.78, Color.BLACK, 0.0, false, false, TEX_DARK_METAL, Vector3(0.5, 0.5, 0.5), "", true)
	var pipes_mat := _make_mat(Color(0.60, 0.58, 0.54), 0.38, 0.74, Color.BLACK, 0.0, false, false, TEX_PIPES, Vector3(1.0, 2.0, 1.0))
	var table_top_mat := _make_mat(Color(0.58, 0.60, 0.55), 0.24, 0.84, Color.BLACK, 0.0, false, false, TEX_TABLE_METAL, Vector3(0.55, 0.55, 0.55), TEX_PLASTER_NORMAL, true, 0.62)
	var table_rim_mat := _make_mat(Color(0.52, 0.46, 0.42), 0.32, 0.86, Color.BLACK, 0.0, false, false, TEX_HEAVY_RUST, Vector3(0.45, 0.45, 0.45), TEX_PLASTER_NORMAL, true, 0.75)
	var cardboard_mat := _make_mat(Color(0.84, 0.80, 0.74), 0.04, 0.90, Color.BLACK, 0.0, false, false, TEX_CARDBOARD, Vector3(1.0, 1.0, 1.0))
	var console_mat := _make_mat(Color(0.76, 0.78, 0.76), 0.22, 0.82, Color.BLACK, 0.0, false, false, TEX_CONTROL_PANEL, Vector3(1.0, 1.0, 1.0))
	var bullion_body_mat := _make_mat(Color(0.98, 0.78, 0.20), 0.54, 0.26, Color(0.55, 0.38, 0.06), 0.24, false, false, TEX_METAL_PLATE, Vector3(1.0, 1.0, 1.0))
	var bullion_cap_mat := _make_mat(Color(1.0, 0.88, 0.34), 0.60, 0.18, Color(0.65, 0.46, 0.08), 0.28, false, false, TEX_METAL_PLATE, Vector3(1.0, 1.0, 1.0))

	var stain_tex := load_optional(TEX_DECAL_STAIN) as Texture2D
	var scorch_tex := load_optional(TEX_DECAL_SCORCH) as Texture2D

	var wall_dist: float = 9.2 if player_count <= 4 else 11.4
	var floor_span: float = wall_dist * 2.4
	var bay_w: float = wall_dist * 0.88

	# 1. Grimy Concrete Floor + Center Treadplate Apron + Floor Stains & Scorch Decals
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "VaultFloor"
	floor_mi.mesh = _box_mesh(Vector3(floor_span, 0.3, floor_span))
	floor_mi.position = Vector3(0.0, -0.15, 0.0)
	floor_mi.material_override = floor_mat
	root.add_child(floor_mi)

	var apron := MeshInstance3D.new()
	apron.name = "CenterTreadplateApron"
	apron.mesh = _cyl_mesh(seat_r + 1.05, seat_r + 1.08, 0.022, 36)
	apron.position = Vector3(0.0, 0.011, 0.0)
	apron.material_override = treadplate_mat
	root.add_child(apron)

	var rim_band := MeshInstance3D.new()
	rim_band.name = "ApronRustRim"
	rim_band.mesh = _torus_mesh(seat_r + 0.98, seat_r + 1.08, 40)
	rim_band.scale = Vector3(1.0, 0.16, 1.0)
	rim_band.position = Vector3(0.0, 0.018, 0.0)
	rim_band.material_override = dark_metal_mat
	root.add_child(rim_band)

	if stain_tex != null:
		_add_decal(root, stain_tex, Vector3(-2.6, 0.02, 2.2), Vector3(3.4, 0.6, 3.2), Color(0.24, 0.21, 0.18, 0.68), 0.4)
		_add_decal(root, stain_tex, Vector3(2.8, 0.02, -2.1), Vector3(3.0, 0.6, 2.8), Color(0.20, 0.20, 0.18, 0.62), 1.9)
	if scorch_tex != null:
		_add_decal(root, scorch_tex, Vector3(-1.4, 0.025, -2.5), Vector3(2.1, 0.6, 2.1), Color(0.22, 0.20, 0.18, 0.58), 0.7)
		_add_decal(root, scorch_tex, Vector3(1.8, 0.025, 2.4), Vector3(1.9, 0.6, 1.9), Color(0.22, 0.20, 0.18, 0.52), 2.3)

	# 2. Octagonal Industrial Backroom Walls, Conduit Pipes, Official Baked GLB Lamps/Fans/Doors/Racks/Barrels/Crates
	var fan_packed = load_optional(GLB_FAN)
	var lamp_packed = load_optional(GLB_WALL_LAMP)
	var wall_lamp_mat := _make_mat(Color(1.0, 0.84, 0.54), 0.1, 0.25, Color(1.0, 0.74, 0.34), 1.15)
	for side_i in range(8):
		var a: float = float(side_i) * (TAU / 8.0)
		var wall_node := Node3D.new()
		wall_node.position = Vector3(sin(a) * wall_dist, 0.0, cos(a) * wall_dist)
		wall_node.rotation.y = atan2(-sin(a), -cos(a))
		root.add_child(wall_node)

		var is_brick_bay: bool = (side_i % 2 == 1)
		var panel := MeshInstance3D.new()
		panel.mesh = _box_mesh(Vector3(bay_w, 7.6, 0.45))
		panel.position = Vector3(0.0, 3.8, 0.0)
		if is_brick_bay:
			panel.material_override = brick_wall_mat
		else:
			panel.material_override = metal_panel_b_mat if (side_i % 4 == 2 or side_i == 4) else metal_panel_a_mat
		wall_node.add_child(panel)

		var col_trim := MeshInstance3D.new()
		col_trim.mesh = _box_mesh(Vector3(0.72, 7.6, 0.72))
		col_trim.position = Vector3(bay_w * 0.47, 3.8, 0.12)
		col_trim.material_override = rust_col_mat
		wall_node.add_child(col_trim)

		var upper_pipe := MeshInstance3D.new()
		upper_pipe.mesh = _cyl_mesh(0.14, 0.14, bay_w - 0.2, 10)
		upper_pipe.rotation.z = PI * 0.5
		upper_pipe.position = Vector3(0.0, 4.75, 0.30)
		upper_pipe.material_override = pipes_mat
		wall_node.add_child(upper_pipe)

		var lower_pipe := MeshInstance3D.new()
		lower_pipe.mesh = _cyl_mesh(0.11, 0.11, bay_w - 0.2, 10)
		lower_pipe.rotation.z = PI * 0.5
		lower_pipe.position = Vector3(0.0, 1.05, 0.28)
		lower_pipe.material_override = pipes_mat
		wall_node.add_child(lower_pipe)

		# Symmetrical wall-mounted industrial cage lamps tucked below HUD banner
		for lx in [-bay_w * 0.24, bay_w * 0.24]:
			var wall_fix: Node3D = _instantiate_glb_prop(GLB_CHISEL_ART, "wall light fixture_001")
			if wall_fix != null:
				wall_fix.position = Vector3(float(lx), 3.35, 0.26)
				wall_fix.rotation_degrees = Vector3(0.0, 90.0, 0.0)
				wall_fix.scale = Vector3(0.85, 0.85, 0.85)
				wall_node.add_child(wall_fix)
				var glow_tube := MeshInstance3D.new()
				glow_tube.mesh = _box_mesh(Vector3(0.56, 0.07, 0.06))
				glow_tube.position = Vector3(float(lx), 3.16, 0.38)
				glow_tube.material_override = wall_lamp_mat
				wall_node.add_child(glow_tube)
			elif lamp_packed is PackedScene:
				var linst: Node3D = (lamp_packed as PackedScene).instantiate() as Node3D
				_strip_prop_collisions(linst)
				linst.position = Vector3(float(lx), 3.18, 0.28)
				linst.rotation_degrees = Vector3(0.0, 90.0, 0.0)
				linst.scale = Vector3(0.48, 0.48, 0.48)
				wall_node.add_child(linst)
				for lc in linst.get_children():
					if lc is MeshInstance3D:
						(lc as MeshInstance3D).set_surface_override_material(0, wall_lamp_mat)
			else:
				var lh := MeshInstance3D.new()
				lh.mesh = _box_mesh(Vector3(0.65, 0.20, 0.18))
				lh.position = Vector3(float(lx), 3.18, 0.26)
				lh.material_override = wall_lamp_mat
				wall_node.add_child(lh)

		if is_brick_bay:
			# Hollow duct shroud + re-centered vanilla fan blades & official cardboard crates / barrels
			if fan_packed is PackedScene:
				var vent_back := MeshInstance3D.new()
				vent_back.mesh = _cyl_mesh(0.84, 0.84, 0.04, 18)
				vent_back.rotation.x = PI * 0.5
				vent_back.position = Vector3(0.0, 3.05, 0.24)
				vent_back.material_override = _make_mat(Color(0.14, 0.15, 0.16), 0.24, 0.90)
				wall_node.add_child(vent_back)

				var shroud_ring := MeshInstance3D.new()
				shroud_ring.mesh = _torus_mesh(0.76, 0.94, 24)
				shroud_ring.rotation.x = PI * 0.5
				shroud_ring.scale = Vector3(1.0, 0.30, 1.0)
				shroud_ring.position = Vector3(0.0, 3.05, 0.30)
				shroud_ring.material_override = dark_metal_mat
				wall_node.add_child(shroud_ring)

				var fmount := Node3D.new()
				fmount.position = Vector3(0.0, 3.05, 0.28)
				fmount.rotation_degrees.y = 180.0
				fmount.scale = Vector3(0.62, 0.62, 0.62)
				wall_node.add_child(fmount)
				var fan_inst: Node3D = (fan_packed as PackedScene).instantiate() as Node3D
				_strip_prop_collisions(fan_inst)
				var fan_mesh := fan_inst.get_node_or_null("fan_002") as MeshInstance3D
				if fan_mesh != null:
					fan_mesh.position = Vector3(-0.034, 0.021, 0.0)
					if fan_mesh.mesh != null:
						var mc: Vector3 = fan_mesh.mesh.get_aabb().get_center()
						if Vector2(mc.x, mc.y).length() > 0.01:
							fan_mesh.position = Vector3(-mc.x, -mc.y, 0.0)
				var blade_mat := _make_mat(Color(0.62, 0.64, 0.68), 0.45, 0.54, Color.BLACK, 0.0, false, false, TEX_METAL_PLATE)
				for fc in fan_inst.get_children():
					if fc is MeshInstance3D:
						(fc as MeshInstance3D).material_override = blade_mat
				fmount.add_child(fan_inst)

			var box_bot: Node3D = _instantiate_glb_prop(GLB_DINNER_SCENE, "cardboard box")
			if box_bot != null:
				box_bot.position = Vector3(1.80, 0.0, 0.78)
				box_bot.rotation.y = 0.24
				box_bot.scale = Vector3(0.64, 0.64, 0.64)
				wall_node.add_child(box_bot)
				var box_top: Node3D = _instantiate_glb_prop(GLB_DINNER_SCENE, "cardboard box_010")
				if box_top != null:
					box_top.position = Vector3(1.76, 0.73, 0.76)
					box_top.rotation.y = -0.32
					box_top.scale = Vector3(0.58, 0.58, 0.58)
					wall_node.add_child(box_top)
			else:
				var crate := MeshInstance3D.new()
				crate.mesh = _box_mesh(Vector3(0.95, 0.72, 0.76))
				crate.position = Vector3(1.85, 0.36, 0.72)
				crate.rotation.y = 0.22
				crate.material_override = cardboard_mat
				wall_node.add_child(crate)

			var bay_barrel: Node3D = _instantiate_glb_prop(GLB_CHISEL_ART, "barrel")
			if bay_barrel != null:
				bay_barrel.position = Vector3(-1.72, 0.0, 0.88)
				bay_barrel.rotation.y = float(side_i) * 0.9
				bay_barrel.scale = Vector3(0.41, 0.50, 0.41)
				wall_node.add_child(bay_barrel)
		else:
			# Metal bulkhead bays: alternate heavy rusted blast doors & industrial shelves + desk trolleys
			if side_i % 4 == 0:
				var door_inst: Node3D = _instantiate_glb_prop(GLB_MG_PROPS, "door rusted1")
				if door_inst != null:
					door_inst.position = Vector3(-0.94, 0.0, 0.30)
					door_inst.rotation_degrees = Vector3(90.0, 0.0, 0.0)
					door_inst.scale = Vector3(0.75, 0.75, 0.75)
					wall_node.add_child(door_inst)
				var corner_barrel: Node3D = _instantiate_glb_prop(GLB_CHISEL_ART, "barrel")
				if corner_barrel != null:
					corner_barrel.position = Vector3(bay_w * 0.26, 0.0, 0.86)
					corner_barrel.rotation.y = 1.1
					corner_barrel.scale = Vector3(0.42, 0.52, 0.42)
					wall_node.add_child(corner_barrel)
			else:
				var shelf_inst: Node3D = _instantiate_glb_prop(GLB_DINNER_SCENE, "shelf")
				if shelf_inst != null:
					shelf_inst.position = Vector3(-bay_w * 0.18, 0.0, 0.68)
					shelf_inst.rotation_degrees = Vector3(0.0, 90.0, 0.0)
					shelf_inst.scale = Vector3(0.68, 0.68, 0.68)
					wall_node.add_child(shelf_inst)
				var trolley_inst: Node3D = _instantiate_glb_prop(GLB_MG_PROPS, "desk trolley")
				if trolley_inst != null:
					trolley_inst.position = Vector3(bay_w * 0.22, -0.097, 0.96)
					trolley_inst.rotation.y = -0.35
					trolley_inst.scale = Vector3(0.55, 0.55, 0.55)
					wall_node.add_child(trolley_inst)
				else:
					var console_body := MeshInstance3D.new()
					console_body.mesh = _box_mesh(Vector3(1.24, 1.38, 0.48))
					console_body.position = Vector3(bay_w * 0.24, 1.72, 0.42)
					console_body.material_override = dark_metal_mat
					wall_node.add_child(console_body)

	# 3. Central Bolted Industrial Steel Round Standoff Table (ergonomic y=0.798 top matched to chair player0)
	var table_root := Node3D.new()
	table_root.name = "CentralVaultTable"
	root.add_child(table_root)

	var ped := MeshInstance3D.new()
	ped.mesh = _cyl_mesh(table_r * 0.38, table_r * 0.56, 0.70, 20)
	ped.position = Vector3(0.0, 0.35, 0.0)
	ped.material_override = dark_metal_mat
	table_root.add_child(ped)

	var ped_collar := MeshInstance3D.new()
	ped_collar.mesh = _cyl_mesh(table_r * 0.46, table_r * 0.46, 0.12, 20)
	ped_collar.position = Vector3(0.0, 0.14, 0.0)
	ped_collar.material_override = rust_col_mat
	table_root.add_child(ped_collar)

	var rim := MeshInstance3D.new()
	rim.mesh = _cyl_mesh(table_r, table_r * 0.96, 0.13, 32)
	rim.position = Vector3(0.0, 0.71, 0.0)
	rim.material_override = dark_metal_mat
	table_root.add_child(rim)

	var rust_bumper := MeshInstance3D.new()
	rust_bumper.mesh = _torus_mesh(table_r - 0.05, table_r + 0.04, 36)
	rust_bumper.scale = Vector3(1.0, 0.42, 1.0)
	rust_bumper.position = Vector3(0.0, 0.76, 0.0)
	rust_bumper.material_override = table_rim_mat
	table_root.add_child(rust_bumper)

	var steel_top := MeshInstance3D.new()
	steel_top.mesh = _cyl_mesh(table_r - 0.14, table_r - 0.14, 0.03, 32)
	steel_top.position = Vector3(0.0, 0.783, 0.0)
	steel_top.material_override = table_top_mat
	table_root.add_child(steel_top)

	if stain_tex != null:
		_add_decal(table_root, stain_tex, Vector3(0.55, 0.802, 0.45), Vector3(1.4, 0.25, 1.3), Color(0.20, 0.18, 0.16, 0.48), 0.6)
	if scorch_tex != null:
		_add_decal(table_root, scorch_tex, Vector3(-0.62, 0.802, -0.38), Vector3(1.1, 0.25, 1.1), Color(0.18, 0.16, 0.16, 0.44), 1.4)

	# Central Treadplate Gold Lockbox Tray
	var tray := MeshInstance3D.new()
	tray.mesh = _cyl_mesh(0.78, 0.82, 0.042, 24)
	tray.position = Vector3(0.0, 0.815, 0.0)
	tray.material_override = table_rim_mat
	table_root.add_child(tray)

	var tray_well := MeshInstance3D.new()
	tray_well.mesh = _cyl_mesh(0.68, 0.68, 0.045, 24)
	tray_well.position = Vector3(0.0, 0.818, 0.0)
	tray_well.material_override = treadplate_mat
	table_root.add_child(tray_well)

	# 8 Pre-allocated Stamped-Metal Gold Bars stacked cleanly in center tray
	var gold_bars: Array = []
	var bar_offsets: Array = [
		Vector3(-0.32, 0.865, 0.16),
		Vector3(0.00, 0.865, 0.18),
		Vector3(0.32, 0.865, 0.15),
		Vector3(-0.24, 0.865, -0.14),
		Vector3(0.18, 0.865, -0.15),
		Vector3(-0.14, 0.955, 0.03),
		Vector3(0.16, 0.955, -0.02),
		Vector3(0.00, 1.045, 0.01),
	]
	for bi in range(bar_offsets.size()):
		var ingot := Node3D.new()
		ingot.name = "GoldBar_%d" % bi
		ingot.position = bar_offsets[bi] as Vector3
		ingot.rotation.y = (float(bi % 4) - 1.5) * 0.14
		var bar_base := MeshInstance3D.new()
		bar_base.mesh = _box_mesh(Vector3(0.26, 0.044, 0.14))
		bar_base.position = Vector3(0.0, -0.012, 0.0)
		bar_base.material_override = bullion_body_mat
		ingot.add_child(bar_base)
		var bar_mid := MeshInstance3D.new()
		bar_mid.mesh = _box_mesh(Vector3(0.22, 0.032, 0.114))
		bar_mid.position = Vector3(0.0, 0.022, 0.0)
		bar_mid.material_override = bullion_body_mat
		ingot.add_child(bar_mid)
		var bar_top := MeshInstance3D.new()
		bar_top.mesh = _box_mesh(Vector3(0.17, 0.022, 0.082))
		bar_top.position = Vector3(0.0, 0.046, 0.0)
		bar_top.material_override = bullion_cap_mat
		ingot.add_child(bar_top)
		table_root.add_child(ingot)
		gold_bars.append(ingot)

	# Keep center clean of floating labels; pot + round read from HUD header
	var pot_label := Label3D.new()
	pot_label.name = "TablePotLabel"
	pot_label.visible = false
	table_root.add_child(pot_label)

	# 4. Suspended Official Workstation Worklamp & Balanced Real-Time Shadows
	var lamp_y: float = 4.18 if player_count <= 4 else 4.78
	var lamp_root := Node3D.new()
	lamp_root.name = "OverheadIndustrialLamp"
	lamp_root.position = Vector3(0.0, lamp_y, 0.0)
	root.add_child(lamp_root)

	var lamp_sway := Node3D.new()
	lamp_sway.name = "LampSway"
	lamp_root.add_child(lamp_sway)

	var cord := MeshInstance3D.new()
	cord.mesh = _cyl_mesh(0.045, 0.045, 3.2, 10)
	cord.position = Vector3(0.0, 1.6, 0.0)
	cord.material_override = pipes_mat
	cord.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp_sway.add_child(cord)

	var worklamp_packed = load_optional(GLB_WORKLAMP)
	if worklamp_packed is PackedScene:
		var lamp_inst := (worklamp_packed as PackedScene).instantiate() as Node3D
		if lamp_inst != null:
			lamp_inst.name = "OfficialWorklamp"
			lamp_inst.scale = Vector3(0.85, 0.85, 0.85)
			lamp_inst.position = Vector3(0.055, 0.04, 0.0)
			_disable_shadows_recursive(lamp_inst)
			lamp_sway.add_child(lamp_inst)
	else:
		var dome := MeshInstance3D.new()
		dome.mesh = _cyl_mesh(0.18, 0.58, 0.28, 18)
		dome.material_override = _make_mat(Color(0.68, 0.70, 0.70), 0.34, 0.58, Color(0.10, 0.11, 0.12), 0.15, false, false, TEX_METAL_PLATE)
		dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp_sway.add_child(dome)

		var rim_iron := MeshInstance3D.new()
		rim_iron.mesh = _torus_mesh(0.54, 0.60, 22)
		rim_iron.scale = Vector3(1.0, 0.28, 1.0)
		rim_iron.position = Vector3(0.0, -0.13, 0.0)
		rim_iron.material_override = pipes_mat
		rim_iron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp_sway.add_child(rim_iron)

	var bulb := MeshInstance3D.new()
	bulb.mesh = _sphere_mesh(0.12, 0.18, 12)
	bulb.position = Vector3(0.0, -0.14, 0.0)
	bulb.material_override = _make_mat(Color(1.0, 0.90, 0.68), 0.0, 0.2, Color(1.0, 0.84, 0.52), 2.2, false, true)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp_sway.add_child(bulb)

	var lamp_spot := SpotLight3D.new()
	lamp_spot.name = "BankerLampSpot"
	lamp_spot.position = Vector3(0.0, -0.16, 0.0)
	lamp_spot.light_color = Color(1.0, 0.89, 0.70)
	lamp_spot.light_energy = 17.5
	lamp_spot.spot_range = 24.0
	lamp_spot.spot_angle = 72.0
	lamp_spot.spot_angle_attenuation = 0.68
	lamp_spot.spot_attenuation = 0.95
	lamp_spot.rotation.x = -PI * 0.5
	lamp_spot.shadow_enabled = true
	lamp_spot.shadow_bias = 0.04
	lamp_spot.shadow_blur = 1.3
	lamp_sway.add_child(lamp_spot)

	var vault_dir := DirectionalLight3D.new()
	vault_dir.name = "VaultCoolKey"
	vault_dir.light_color = Color(0.76, 0.84, 0.95)
	vault_dir.light_energy = 0.64 if player_count <= 4 else 0.84
	vault_dir.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	vault_dir.shadow_enabled = true
	vault_dir.shadow_bias = 0.04
	vault_dir.shadow_blur = 1.4
	root.add_child(vault_dir)

	var gold_accent := OmniLight3D.new()
	gold_accent.name = "GoldTrayAccent"
	gold_accent.light_color = Color(1.0, 0.88, 0.56)
	gold_accent.light_energy = 1.45
	gold_accent.omni_range = 2.0
	gold_accent.position = Vector3(0.0, 1.38, 0.0)
	gold_accent.shadow_enabled = false
	root.add_child(gold_accent)

	# Four quadrant perimeter fill omnis (keep 8P outer walls, racks, fans, and dark-suited rivals readable)
	var fill_r: float = wall_dist * 0.66
	var fill_energy: float = 1.35 if player_count <= 4 else 2.25
	var fill_range: float = 15.0 if player_count <= 4 else 19.0
	for q_idx in range(4):
		var qa: float = (float(q_idx) + 0.5) * (TAU / 4.0)
		var wall_fill := OmniLight3D.new()
		wall_fill.name = "ChamberFill_%d" % q_idx
		wall_fill.light_color = Color(0.74, 0.80, 0.90) if (q_idx % 2 == 0) else Color(0.86, 0.78, 0.68)
		wall_fill.light_energy = fill_energy
		wall_fill.omni_range = fill_range
		wall_fill.position = Vector3(sin(qa) * fill_r, 3.85, cos(qa) * fill_r)
		wall_fill.shadow_enabled = false
		root.add_child(wall_fill)

	# 5. Local-Only Hover & Aim Indicators (visible ONLY during CHOOSE for local player)
	var aim_mat := _make_mat(Color(1.0, 0.26, 0.20, 0.92), 0.1, 0.3, Color(1.0, 0.24, 0.16), 2.2, true, true)
	var aim_ring := MeshInstance3D.new()
	aim_ring.name = "LocalAimRing"
	aim_ring.mesh = _torus_mesh(0.56, 0.68, 28)
	aim_ring.scale = Vector3(1.0, 0.16, 1.0)
	aim_ring.material_override = aim_mat
	aim_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aim_ring.visible = false
	root.add_child(aim_ring)

	var aim_line := MeshInstance3D.new()
	aim_line.name = "LocalAimLine"
	aim_line.mesh = _box_mesh(Vector3(0.045, 0.018, 1.0))
	aim_line.material_override = aim_mat
	aim_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aim_line.visible = false
	root.add_child(aim_line)

	var self_duck_mat := _make_mat(Color(0.28, 0.94, 0.54, 0.88), 0.1, 0.3, Color(0.28, 0.94, 0.54), 2.1, true, true)
	var self_duck_ring := MeshInstance3D.new()
	self_duck_ring.name = "LocalSelfDuckRing"
	self_duck_ring.mesh = _torus_mesh(0.56, 0.68, 28)
	self_duck_ring.scale = Vector3(1.0, 0.16, 1.0)
	self_duck_ring.material_override = self_duck_mat
	self_duck_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	self_duck_ring.visible = false
	root.add_child(self_duck_ring)

	return {
		"root": root,
		"gold_bars": gold_bars,
		"gold_mats": [bullion_body_mat, bullion_cap_mat],
		"pot_label": pot_label,
		"lamp_light": lamp_spot,
		"lamp_sway": lamp_sway,
		"aim_ring": aim_ring,
		"aim_line": aim_line,
		"aim_mat": aim_mat,
		"self_duck_ring": self_duck_ring,
		"self_duck_mat": self_duck_mat,
		"gold_origin": Vector3(0.0, 0.99, 0.0),
		"table_radius": table_r,
	}


static func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_disable_shadows_recursive(ch)


static func _customize_official_seated_rig(
	rig: Node3D,
	seat_index: int,
	accent_color: Color,
	customization: Array
) -> Dictionary:
	var overlay_mats: Array = []
	var eye_mat: StandardMaterial3D = null
	var eye_open_tex: Texture2D = null
	var eye_closed_tex: Texture2D = null
	var sk := rig.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if sk != null:
		var char_mesh := sk.get_node_or_null("character mesh") as MeshInstance3D
		if char_mesh != null:
			var suit_mat := StandardMaterial3D.new()
			suit_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			var suit_tex = load_optional(SUIT_TEXTURES[absi(seat_index) % SUIT_TEXTURES.size()])
			if suit_tex is Texture2D:
				suit_mat.albedo_texture = suit_tex as Texture2D
				suit_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			suit_mat.albedo_color = accent_color.lightened(0.25)
			suit_mat.metallic = 0.04
			suit_mat.roughness = 0.82
			char_mesh.set_surface_override_material(0, suit_mat)
			overlay_mats.append(suit_mat)

			var hands_tex = load_optional("res://minigames/exploding_collar_race/models/main character2/main character2_main character hands boots.png")
			if hands_tex is Texture2D:
				var hands_mat := StandardMaterial3D.new()
				hands_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				hands_mat.albedo_texture = hands_tex as Texture2D
				hands_mat.roughness = 0.80
				hands_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				char_mesh.set_surface_override_material(1, hands_mat)
				overlay_mats.append(hands_mat)

			var raw_eye_open = load_optional(TEX_EYE_OPEN)
			var raw_eye_closed = load_optional(TEX_EYE_CLOSED)
			if raw_eye_open is Texture2D:
				eye_open_tex = raw_eye_open as Texture2D
			if raw_eye_closed is Texture2D:
				eye_closed_tex = raw_eye_closed as Texture2D
			if eye_open_tex != null:
				eye_mat = StandardMaterial3D.new()
				eye_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				eye_mat.albedo_texture = eye_open_tex
				eye_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				char_mesh.set_surface_override_material(2, eye_mat)

		var has_custom: bool = not customization.is_empty()
		var hat_cfg = null
		if has_custom:
			var hat_name: String = str(customization[0]).strip_edges().to_lower()
			if HAT_COSMETIC_BY_NAME.has(hat_name):
				hat_cfg = HAT_COSMETICS[int(HAT_COSMETIC_BY_NAME[hat_name])]
		else:
			hat_cfg = HAT_COSMETICS[absi(seat_index) % HAT_COSMETICS.size()]
		if hat_cfg is Dictionary:
			var hat_packed = load_optional(str((hat_cfg as Dictionary)["path"]))
			if hat_packed is PackedScene:
				var hat_attach := BoneAttachment3D.new()
				hat_attach.name = "ModHatAttachment"
				hat_attach.bone_name = "hat"
				hat_attach.bone_idx = sk.find_bone("hat")
				sk.add_child(hat_attach)
				var hat_inst: Node3D = (hat_packed as PackedScene).instantiate() as Node3D
				hat_inst.transform = (hat_cfg as Dictionary)["tf"] as Transform3D
				hat_attach.add_child(hat_inst)

		var gl_cfg = null
		if has_custom and customization.size() >= 2:
			var gl_name: String = str(customization[1]).strip_edges().to_lower()
			if GLASSES_COSMETIC_BY_NAME.has(gl_name):
				gl_cfg = GLASSES_COSMETICS[int(GLASSES_COSMETIC_BY_NAME[gl_name])]
		elif GLASSES_COSMETICS.has(absi(seat_index) % 8):
			gl_cfg = GLASSES_COSMETICS[absi(seat_index) % 8]
		if gl_cfg is Dictionary:
			var gl_packed = load_optional(str((gl_cfg as Dictionary)["path"]))
			if gl_packed is PackedScene:
				var gl_attach := BoneAttachment3D.new()
				gl_attach.name = "ModGlassesAttachment"
				gl_attach.bone_name = "head"
				gl_attach.bone_idx = sk.find_bone("head")
				sk.add_child(gl_attach)
				var gl_inst: Node3D = (gl_packed as PackedScene).instantiate() as Node3D
				gl_inst.transform = (gl_cfg as Dictionary)["tf"] as Transform3D
				gl_attach.add_child(gl_inst)

	var pose_modifier: SeatedPoseModifier = null
	var hand_r_idx: int = -1
	if sk != null:
		hand_r_idx = sk.find_bone("hand.R")
		pose_modifier = SeatedPoseModifier.new()
		pose_modifier.name = "SeatedPoseModifier"
		sk.add_child(pose_modifier)

	var idle_anim: String = "sit"
	var ap := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if ap != null:
		var lib := AnimationLibrary.new()
		var sit_anim = load_optional(ANIM_CHAR_SIT)
		if sit_anim is Animation:
			var dup_sit: Animation = (sit_anim as Animation).duplicate()
			dup_sit.loop_mode = Animation.LOOP_LINEAR
			lib.add_animation(&"sit", dup_sit)
		var sit_anim_alt = load_optional(ANIM_CHAR_SIT_ALT)
		if sit_anim_alt is Animation:
			var dup_sit2: Animation = (sit_anim_alt as Animation).duplicate()
			dup_sit2.loop_mode = Animation.LOOP_LINEAR
			lib.add_animation(&"sit2", dup_sit2)
		var death_anim = load_optional(ANIM_CHAR_DEATH)
		if death_anim is Animation:
			var dup_death: Animation = (death_anim as Animation).duplicate()
			dup_death.loop_mode = Animation.LOOP_NONE
			lib.add_animation(&"death", dup_death)
		ap.add_animation_library(&"bs_sit", lib)
		if seat_index % 2 == 1 and lib.has_animation(&"sit2"):
			idle_anim = "sit2"
		if lib.has_animation(StringName(idle_anim)):
			ap.play(StringName("bs_sit/" + idle_anim))
			ap.advance(fmod(float(absi(seat_index)) * 0.73 + 0.25, 2.1))

	return {
		"mats": overlay_mats,
		"skeleton": sk,
		"anim_player": ap,
		"pose_modifier": pose_modifier,
		"hand_r_idx": hand_r_idx,
		"eye_mat": eye_mat,
		"eye_open_tex": eye_open_tex,
		"eye_closed_tex": eye_closed_tex,
		"idle_anim": idle_anim,
	}


static func _build_procedural_seated_char(seat_index: int, accent_color: Color) -> Dictionary:
	var body_root := Node3D.new()
	body_root.name = "ProceduralSeatedChar"
	var suit_mat := _make_mat(accent_color.lightened(0.20), 0.08, 0.80)
	var head_mat := _make_mat(Color(0.92, 0.78, 0.64), 0.05, 0.75)

	var torso := MeshInstance3D.new()
	torso.mesh = _box_mesh(Vector3(0.42, 0.48, 0.28))
	torso.position = Vector3(0.0, 0.86, 0.0)
	torso.material_override = suit_mat
	body_root.add_child(torso)

	var head := MeshInstance3D.new()
	head.mesh = _sphere_mesh(0.18, 0.36, 12)
	head.position = Vector3(0.0, 1.32, 0.0)
	head.material_override = head_mat
	body_root.add_child(head)

	var hat_mat := _make_mat(Color(0.14, 0.14, 0.16) if seat_index % 2 == 0 else Color(0.86, 0.48, 0.14), 0.2, 0.65)
	var hat := MeshInstance3D.new()
	hat.mesh = _cyl_mesh(0.15, 0.22, 0.22, 12)
	hat.position = Vector3(0.0, 1.54, 0.0)
	hat.material_override = hat_mat
	body_root.add_child(hat)

	return {"node": body_root, "mats": [suit_mat]}


static func _build_desert_eagle_rig(
	chrome_mat: StandardMaterial3D,
	dark_mat: StandardMaterial3D,
	grip_mat: StandardMaterial3D,
	laser_mat: StandardMaterial3D,
	glove_mat: StandardMaterial3D,
	show_fake_hand: bool = true
) -> Node3D:
	var gun := Node3D.new()
	gun.name = "DesertEagle"

	var official_gun = load_optional(GLB_FIREARM)
	if official_gun is PackedScene:
		var inst := (official_gun as PackedScene).instantiate() as Node3D
		if inst != null:
			inst.name = "OfficialHandgun"
			inst.scale = Vector3(0.15, 0.15, 0.15)
			inst.position = Vector3(0.013, 0.045, -0.060)
			var ind := inst.find_child("gun light indicator", true, false)
			if ind is CanvasItem or ind is Node3D:
				ind.set("visible", false)
			gun.add_child(inst)
			var muzzle_glb := Node3D.new()
			muzzle_glb.name = "MuzzlePoint"
			muzzle_glb.position = Vector3(0.0, 0.075, -0.20)
			gun.add_child(muzzle_glb)
			var eject_glb := Node3D.new()
			eject_glb.name = "EjectionPort"
			eject_glb.position = Vector3(0.022, 0.082, -0.05)
			gun.add_child(eject_glb)
			return gun

	var slide := MeshInstance3D.new()
	slide.mesh = _box_mesh(Vector3(0.072, 0.090, 0.38))
	slide.position = Vector3(0.0, 0.054, -0.15)
	slide.material_override = chrome_mat
	gun.add_child(slide)

	var top_rib := MeshInstance3D.new()
	top_rib.mesh = _box_mesh(Vector3(0.046, 0.024, 0.35))
	top_rib.position = Vector3(0.0, 0.106, -0.15)
	top_rib.material_override = dark_mat
	gun.add_child(top_rib)

	var barrel_tip := MeshInstance3D.new()
	barrel_tip.mesh = _box_mesh(Vector3(0.062, 0.076, 0.10))
	barrel_tip.position = Vector3(0.0, 0.050, -0.37)
	barrel_tip.material_override = dark_mat
	gun.add_child(barrel_tip)

	var frame := MeshInstance3D.new()
	frame.mesh = _box_mesh(Vector3(0.062, 0.050, 0.29))
	frame.position = Vector3(0.0, -0.008, -0.12)
	frame.material_override = dark_mat
	gun.add_child(frame)

	var grip := MeshInstance3D.new()
	grip.mesh = _box_mesh(Vector3(0.050, 0.115, 0.078))
	grip.position = Vector3(0.0, -0.062, 0.015)
	grip.rotation.x = 0.22
	grip.material_override = grip_mat
	gun.add_child(grip)

	if show_fake_hand:
		var hand := MeshInstance3D.new()
		hand.mesh = _box_mesh(Vector3(0.066, 0.062, 0.084))
		hand.position = Vector3(0.0, -0.045, 0.022)
		hand.material_override = glove_mat
		gun.add_child(hand)

	var laser_box := MeshInstance3D.new()
	laser_box.mesh = _box_mesh(Vector3(0.032, 0.026, 0.085))
	laser_box.position = Vector3(0.0, -0.024, -0.26)
	laser_box.material_override = laser_mat
	gun.add_child(laser_box)

	var muzzle := Node3D.new()
	muzzle.name = "MuzzlePoint"
	muzzle.position = Vector3(0.0, 0.048, -0.43)
	gun.add_child(muzzle)

	var eject_pt := Node3D.new()
	eject_pt.name = "EjectionPort"
	eject_pt.position = Vector3(0.035, 0.07, -0.10)
	gun.add_child(eject_pt)

	return gun


static func build_seat_rig(
	parent: Node3D,
	seat_index: int,
	seat_pos: Vector3,
	seat_yaw: float,
	accent_color: Color,
	nickname: String,
	customization: Array,
	team_tag: String,
	player_count: int = 4,
	local_angle: float = 0.0
) -> Dictionary:
	ensure_game_pck_mounted()
	var cjk_font: Font = load_cjk_terminal_font()

	var root := Node3D.new()
	root.name = "VaultSeat_%d" % seat_index
	root.position = seat_pos
	root.rotation.y = seat_yaw
	if parent != null:
		parent.add_child(root)

	var leather_mat := _make_mat(accent_color.lerp(Color(0.18, 0.18, 0.20), 0.62), 0.06, 0.88, Color.BLACK, 0.0, false, false, TEX_OFFICE_CHAIR, Vector3(1.0, 1.0, 1.0))
	var frame_mat := _make_mat(Color(0.32, 0.34, 0.38), 0.42, 0.66, Color.BLACK, 0.0, false, false, TEX_CHAIR_METAL)
	var base_plate_mat := _make_mat(Color(0.16, 0.17, 0.19), 0.48, 0.72, Color.BLACK, 0.0, false, false, TEX_DARK_METAL)
	var trim_collar_mat := _make_mat(accent_color.lerp(Color(0.24, 0.25, 0.27), 0.52), 0.24, 0.78, Color.BLACK, 0.0, false, false, TEX_METAL_PLATE)
	var shield_rust_mat := _make_mat(Color(0.50, 0.46, 0.44), 0.48, 0.68, Color.BLACK, 0.0, false, false, TEX_HEAVY_RUST, Vector3(0.8, 0.8, 1.0), TEX_PLASTER_NORMAL, true, 0.74)
	var shield_bracket_mat := _make_mat(Color(0.36, 0.38, 0.42), 0.68, 0.38, Color.BLACK, 0.0, false, false, TEX_METAL_PLATE)

	# 1. Official Baked Chair (pea dinner scene4/chair player0) + Apron-Grounded Matte Floor Plate
	const APRON_TOP_Y := 0.022
	var floor_plate := MeshInstance3D.new()
	floor_plate.mesh = _cyl_mesh(0.42, 0.44, 0.014, 16)
	floor_plate.position = Vector3(0.0, APRON_TOP_Y + 0.007, -0.02)
	floor_plate.material_override = base_plate_mat
	root.add_child(floor_plate)

	var team_trim := MeshInstance3D.new()
	team_trim.mesh = _cyl_mesh(0.455, 0.465, 0.008, 16)
	team_trim.position = Vector3(0.0, APRON_TOP_Y + 0.004, -0.02)
	team_trim.material_override = trim_collar_mat
	root.add_child(team_trim)

	var scorch_tex := load_optional(TEX_DECAL_SCORCH) as Texture2D
	if scorch_tex != null:
		_add_decal(root, scorch_tex, Vector3(0.0, APRON_TOP_Y + 0.004, -0.02), Vector3(1.10, 0.35, 1.10), Color(0.08, 0.08, 0.09, 0.52), 0.0)

	var official_chair: Node3D = _instantiate_glb_prop(GLB_DINNER_SCENE, "chair player0")
	if official_chair != null:
		official_chair.name = "OfficialDinnerChair"
		official_chair.position = Vector3(0.0, APRON_TOP_Y + 0.511, -0.02)
		official_chair.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		official_chair.scale = Vector3(0.40, 0.40, 0.40)
		root.add_child(official_chair)
	else:
		for leg_ang in [0.0, PI * 0.5]:
			var foot_bar := MeshInstance3D.new()
			foot_bar.mesh = _box_mesh(Vector3(0.70, 0.05, 0.08))
			foot_bar.position = Vector3(0.0, APRON_TOP_Y + 0.035, -0.02)
			foot_bar.rotation.y = float(leg_ang) + 0.785
			foot_bar.material_override = frame_mat
			root.add_child(foot_bar)
		var chair_col := MeshInstance3D.new()
		chair_col.mesh = _cyl_mesh(0.08, 0.13, 0.44, 10)
		chair_col.position = Vector3(0.0, APRON_TOP_Y + 0.22, -0.02)
		chair_col.material_override = frame_mat
		root.add_child(chair_col)
		var seat_pan := MeshInstance3D.new()
		seat_pan.mesh = _cyl_mesh(0.36, 0.34, 0.08, 16)
		seat_pan.position = Vector3(0.0, APRON_TOP_Y + 0.47, -0.02)
		seat_pan.material_override = leather_mat
		root.add_child(seat_pan)
		var backrest := MeshInstance3D.new()
		backrest.mesh = _box_mesh(Vector3(0.54, 0.42, 0.07))
		backrest.position = Vector3(0.0, APRON_TOP_Y + 0.74, -0.32)
		backrest.material_override = leather_mat
		root.add_child(backrest)

	# 2. Permanent Table-Rim Bolted Steel Armored Blast Hatch (lies flat inward on tabletop until ACT_DUCK)
	var hinge_bar := MeshInstance3D.new()
	hinge_bar.name = "HatchHingeBar"
	hinge_bar.mesh = _cyl_mesh(0.030, 0.030, 0.88, 12)
	hinge_bar.rotation.z = PI * 0.5
	hinge_bar.position = Vector3(0.0, 0.816, 0.90)
	hinge_bar.material_override = shield_bracket_mat
	root.add_child(hinge_bar)

	for hx in [-0.34, 0.0, 0.34]:
		var knuckle := MeshInstance3D.new()
		knuckle.mesh = _box_mesh(Vector3(0.11, 0.065, 0.13))
		knuckle.position = Vector3(float(hx), 0.812, 0.90)
		knuckle.material_override = shield_bracket_mat
		root.add_child(knuckle)

	var shield_pivot := Node3D.new()
	shield_pivot.name = "VaultShieldPivot"
	shield_pivot.position = Vector3(0.0, 0.825, 0.90)
	shield_pivot.rotation.x = 1.54
	shield_pivot.visible = true
	root.add_child(shield_pivot)

	var official_hatch: Node3D = _instantiate_glb_prop(GLB_MG_PROPS, "desk center door")
	if official_hatch != null:
		official_hatch.name = "OfficialArmoredHatch"
		_weather_node_materials(official_hatch, Color(0.44, 0.43, 0.42), 0.46, 0.64)
		official_hatch.scale = Vector3(0.20, 0.40, 0.44)
		official_hatch.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		official_hatch.position = Vector3(0.431, 0.212, -0.012)
		shield_pivot.add_child(official_hatch)
	else:
		var shield_plate := MeshInstance3D.new()
		shield_plate.mesh = _box_mesh(Vector3(0.86, 0.45, 0.06))
		shield_plate.position = Vector3(0.0, 0.225, 0.0)
		shield_plate.material_override = shield_rust_mat
		shield_pivot.add_child(shield_plate)
		for sx_b in [-0.38, 0.0, 0.38]:
			var rib := MeshInstance3D.new()
			rib.mesh = _box_mesh(Vector3(0.055, 0.45, 0.075))
			rib.position = Vector3(float(sx_b), 0.225, 0.0)
			rib.material_override = shield_bracket_mat
			shield_pivot.add_child(rib)

	# 3. Seated Character Rig (hips 0.596m seated flush on 0.511m official chair, boots grounded on concrete)
	var body_root := Node3D.new()
	body_root.name = "CharacterBodyRoot"
	root.add_child(body_root)

	var char_overlay_mats: Array = []
	var rig_sk: Skeleton3D = null
	var rig_ap: AnimationPlayer = null
	var rig_mod: SeatedPoseModifier = null
	var rig_hand_r_idx: int = -1
	var rig_eye_mat: StandardMaterial3D = null
	var rig_eye_open: Texture2D = null
	var rig_eye_closed: Texture2D = null
	var rig_idle_anim: String = "sit"
	var official_packed = load_optional(GLB_PLAYER)
	if official_packed is PackedScene:
		var inst: Node3D = (official_packed as PackedScene).instantiate() as Node3D
		inst.name = "OfficialSeatedRig"
		inst.position = Vector3(0.0, APRON_TOP_Y - 0.351, -0.02)
		inst.rotation_degrees.y = 180.0
		inst.scale = Vector3(0.40, 0.40, 0.40)
		body_root.add_child(inst)
		var cust_res: Dictionary = _customize_official_seated_rig(inst, seat_index, accent_color, customization)
		char_overlay_mats = cust_res["mats"] as Array
		rig_sk = cust_res.get("skeleton", null) as Skeleton3D
		rig_ap = cust_res.get("anim_player", null) as AnimationPlayer
		rig_mod = cust_res.get("pose_modifier", null) as SeatedPoseModifier
		rig_hand_r_idx = int(cust_res.get("hand_r_idx", -1))
		rig_eye_mat = cust_res.get("eye_mat", null) as StandardMaterial3D
		rig_eye_open = cust_res.get("eye_open_tex", null) as Texture2D
		rig_eye_closed = cust_res.get("eye_closed_tex", null) as Texture2D
		rig_idle_anim = str(cust_res.get("idle_anim", "sit"))
	else:
		var proc_res: Dictionary = _build_procedural_seated_char(seat_index, accent_color)
		body_root.add_child(proc_res["node"] as Node3D)
		char_overlay_mats = proc_res["mats"] as Array

	# 4. Official 3D Firearm / Fallback Desert Eagle Gun Pivot (snaps to real hand.R palm)
	var gun_tex_path: String = TEX_DEAGLE_BAKE if ResourceLoader.exists(TEX_DEAGLE_BAKE) else TEX_FIREARM_STEEL
	var gun_chrome := _make_mat(Color(0.86, 0.88, 0.90), 0.38, 0.46, Color.BLACK, 0.0, false, false, gun_tex_path)
	var gun_dark := _make_mat(Color(0.38, 0.40, 0.44), 0.42, 0.62, Color.BLACK, 0.0, false, false, TEX_DARK_METAL)
	var gun_grip := _make_mat(Color(0.46, 0.34, 0.24), 0.08, 0.84, Color.BLACK, 0.0, false, false, TEX_WOOD_TABLE)
	var gun_laser := _make_mat(Color(0.85, 0.18, 0.14), 0.15, 0.45, Color(0.95, 0.16, 0.12), 0.8)
	var glove_mat := _make_mat(Color(0.24, 0.24, 0.26), 0.08, 0.86, Color.BLACK, 0.0, false, false, TEX_DARK_METAL)

	var gun_pivot := Node3D.new()
	gun_pivot.name = "GunPivot"
	gun_pivot.position = Vector3(-0.24, 1.15, 0.46)
	gun_pivot.visible = false
	root.add_child(gun_pivot)

	var gun_model: Node3D = _build_desert_eagle_rig(gun_chrome, gun_dark, gun_grip, gun_laser, glove_mat, rig_sk == null)
	if rig_sk != null and gun_model.get_node_or_null("OfficialHandgun") == null:
		gun_model.position = Vector3(0.0, 0.055, -0.015)
	gun_pivot.add_child(gun_model)
	if rig_mod != null:
		rig_mod.gun_pivot_ref = gun_pivot
	var muzzle_node := gun_model.get_node_or_null("MuzzlePoint") as Node3D
	var eject_node := gun_model.get_node_or_null("EjectionPort") as Node3D

	# 5. Screen-Consistent Fixed-Size Overhead Name & Badge Labels (8P staggered cleanly around vault)
	var is_dense: bool = player_count >= 5
	var px_name: float = 0.00108 if is_dense else 0.00135
	var px_badge: float = 0.00116 if is_dense else 0.00145
	var name_world_off := Vector3(0.0, 1.82, 0.0)
	var badge_world_off := Vector3(0.0, 2.14, 0.0)
	if is_dense:
		var rel_pos: Vector3 = seat_pos.rotated(Vector3.UP, -local_angle)
		var sx: float = 1.0 if rel_pos.x >= 0.0 else -1.0
		if rel_pos.z > 0.4:
			# Front diagonals (4:30, 7:30): anchor outward & low clear of bullet lanes
			name_world_off = Vector3(sx * 0.92, 0.64, 0.28)
			badge_world_off = Vector3(sx * 0.92, 0.94, 0.28)
		elif rel_pos.z < -0.4 and absf(rel_pos.x) >= 0.5:
			# Back diagonals (10:30, 1:30): raised & wider clear of head and 3/9 o'clock banners
			name_world_off = Vector3(sx * 0.98, 1.82, -0.10)
			badge_world_off = Vector3(sx * 0.98, 2.10, -0.10)
		elif rel_pos.z < -0.4:
			# 12:00 anchor: crisp top crown below overhead lamp
			name_world_off = Vector3(0.0, 2.06, -0.14)
			badge_world_off = Vector3(0.0, 2.36, -0.14)
		else:
			# 3:00 & 9:00 sides: offset outward & high so labels never cover hat/head
			name_world_off = Vector3(sx * 0.86, 1.78, 0.0)
			badge_world_off = Vector3(sx * 0.86, 2.08, 0.0)

	var name_local_pos: Vector3 = name_world_off.rotated(Vector3.UP, local_angle - seat_yaw)
	var badge_local_pos: Vector3 = badge_world_off.rotated(Vector3.UP, local_angle - seat_yaw)

	var name_label := Label3D.new()
	name_label.name = "SeatNameLabel"
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.no_depth_test = true
	name_label.fixed_size = true
	name_label.font_size = 18
	name_label.pixel_size = px_name
	name_label.modulate = accent_color.lightened(0.45)
	name_label.outline_modulate = Color(0.02, 0.02, 0.02)
	name_label.outline_size = 7
	if cjk_font != null:
		name_label.font = cjk_font
	var prefix: String = "" if team_tag.is_empty() else ("%s " % team_tag)
	name_label.text = "%s%s · $0" % [prefix, nickname]
	name_label.position = name_local_pos
	root.add_child(name_label)

	var badge_label := Label3D.new()
	badge_label.name = "SeatBadgeLabel"
	badge_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	badge_label.no_depth_test = true
	badge_label.fixed_size = true
	badge_label.font_size = 21
	badge_label.pixel_size = px_badge
	badge_label.modulate = Color(1.0, 0.88, 0.30)
	badge_label.outline_modulate = Color(0.02, 0.02, 0.02)
	badge_label.outline_size = 8
	if cjk_font != null:
		badge_label.font = cjk_font
	badge_label.text = ""
	badge_label.position = badge_local_pos
	root.add_child(badge_label)

	return {
		"root": root,
		"body_root": body_root,
		"gun_pivot": gun_pivot,
		"muzzle_node": muzzle_node,
		"eject_node": eject_node,
		"shield_pivot": shield_pivot,
		"name_label": name_label,
		"badge_label": badge_label,
		"char_overlay_mats": char_overlay_mats,
		"accent_ring_mat": trim_collar_mat,
		"eye_mat": rig_eye_mat,
		"eye_open_tex": rig_eye_open,
		"eye_closed_tex": rig_eye_closed,
		"idle_anim": rig_idle_anim,
		"skeleton": rig_sk,
		"anim_player": rig_ap,
		"pose_modifier": rig_mod,
		"hand_r_idx": rig_hand_r_idx,
		"cur_anim": rig_idle_anim,
		"blink_timer": 0.9 + fmod(float(absi(seat_index)) * 0.87, 2.4),
		"shield_hit_timer": 0.0,
	}
