extends "res://minigames/escalator_pit/scripts/escalator_pit.gd"

## 4-12P compatibility override for EscalatorPit.
## - Expands lanes symmetrically in _enter_tree() before StairHandler._ready().
## - Keeps vanilla close-up camera height, pitch, and FOV across all player counts.
## - For >8P, pans smoothly left-to-right across all lanes during intro, then locks onto
##   the local player's lane with safe X clamping so outer edges never show black void.
## - Switches smoothly to surviving players' lanes when eliminated into spectate mode.

var mpgm_owns_spawns: bool = true

const _PAIR_STEP: float = 12.8
const _LANE_ART: Array[String] = [
	"Plane_003",
	"BézierCurve",
	"BézierCurve_001",
	"Cylinder",
	"Cylinder2",
	"Cylinder3",
]
const _GANTRY := "Cube_009"
const _PLAT_NODE := "base platform"

const _CAM_VANILLA: int = 0
const _CAM_INTRO_PAN: int = 1
const _CAM_FOCUS_LOCAL: int = 2
const _CAM_SPECTATE: int = 3
const _INTRO_PAN_DURATION: float = 2.6

var _mpgm_rings: int = 0
var _mpgm_wide: float = 1.0
var _mpgm_center_x: float = 0.0
var _mpgm_belt_elapsed: float = 0.0
var _mpgm_belt_running: bool = false
var _mpgm_belt_sync_accum: float = 0.0
var _mpgm_last_sent_belt: float = -1.0
var _mpgm_dead_order: Array[int] = []

var _mpgm_orig_cam_pos: Vector3 = Vector3.ZERO
var _mpgm_orig_cam_fov: float = 68.5
var _mpgm_orig_cam_saved: bool = false
var _mpgm_cam_base_pos: Vector3 = Vector3.ZERO
var _mpgm_cam_base_saved: bool = false

var _mpgm_vanilla_half_span: float = 9.58
var _mpgm_min_lane_x: float = -9.591
var _mpgm_max_lane_x: float = 9.567
var _mpgm_cam_min_x: float = 0.0
var _mpgm_cam_max_x: float = 0.0

var _cam_mode: int = _CAM_VANILLA
var _cam_offset_x: float = 0.0
var _cam_intro_elapsed: float = 0.0
var _mpgm_lane_x_by_id: Dictionary = {}
var _mpgm_dead_ids: Array[int] = []
var _mpgm_spectate_id: int = -1


func _actual_player_count() -> int:
	var pres: int = 0
	if PlayerManager != null and PlayerManager.player_presences != null:
		pres = PlayerManager.player_presences.size()
	if pres <= 0:
		pres = mini(maxi(player_spawn_positions.size(), 4), 4)
	return clampi(pres, 1, 12)


static func _unlock_spawners(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MultiplayerSpawner:
		var sp: MultiplayerSpawner = node as MultiplayerSpawner
		if sp.spawn_limit > 0:
			sp.spawn_limit = 0
	for ch in node.get_children():
		_unlock_spawners(ch)


func _enter_tree() -> void:
	_unlock_spawners(self)
	_setup_field()


func _ready() -> void:
	super._ready()
	_setup_camera()


func _setup_field() -> void:
	var want: int = _actual_player_count()
	if want <= 4:
		_mpgm_rings = 0
		_mpgm_wide = 1.0
		_mpgm_center_x = 0.0
		return

	_mpgm_rings = ceili(float(want - 4) / 4.0)
	_clone_and_prune_lanes(want)
	_place_spawns(want)

	var active_span: float = maxf(_mpgm_max_lane_x - _mpgm_min_lane_x, 19.16)
	_mpgm_center_x = (_mpgm_min_lane_x + _mpgm_max_lane_x) * 0.5
	_mpgm_wide = (active_span + 6.7) / 25.56

	_widen_backdrop()
	_clone_lane_art()
	_clone_lights()


func _widen_backdrop() -> void:
	var art: Node3D = get_node_or_null("escalator pit art11") as Node3D
	if art != null:
		for ch in art.get_children():
			if not (ch is Node3D):
				continue
			var nm: String = String(ch.name)
			if _LANE_ART.has(nm) or nm == _PLAT_NODE:
				continue
			if nm == _GANTRY and ch is MeshInstance3D:
				_widen_gantry(ch as MeshInstance3D)
			else:
				_widen_node(ch as Node3D)
	var fence: Node3D = get_node_or_null("escalator pit fence1") as Node3D
	if fence != null:
		_widen_node(fence)
	var inter: Node3D = get_node_or_null("Interactive") as Node3D
	if inter != null:
		_widen_node(inter)


func _widen_node(n: Node3D) -> void:
	n.position.x = _mpgm_center_x + n.position.x * _mpgm_wide
	n.scale.x *= _mpgm_wide


func _widen_gantry(bar: MeshInstance3D) -> void:
	if bar == null or bar.mesh == null:
		return
	var wide := MeshInstance3D.new()
	wide.name = String(bar.name) + "_MPGM_WIDE"
	wide.mesh = bar.mesh
	wide.transform = bar.transform
	wide.position.x = _mpgm_center_x + wide.position.x * _mpgm_wide
	wide.scale.x *= _mpgm_wide
	wide.material_override = bar.material_override
	wide.layers = bar.layers
	wide.cast_shadow = bar.cast_shadow
	for i in bar.get_surface_override_material_count():
		wide.set_surface_override_material(i, bar.get_surface_override_material(i))
	bar.get_parent().add_child(wide)
	bar.mesh = null
	for ch in bar.get_children():
		if ch is Node3D and not String(ch.name).begins_with("escalator pit crt1"):
			_widen_node(ch as Node3D)


func _in_active_lane_band(wx: float, pad: float) -> bool:
	return wx >= (_mpgm_min_lane_x - pad) and wx <= (_mpgm_max_lane_x + pad)


func _clone_lane_art() -> void:
	var art: Node3D = get_node_or_null("escalator pit art11") as Node3D
	if art == null:
		return
	var structural: Array[MeshInstance3D] = []
	var dividers: Array[MeshInstance3D] = []
	for nm in _LANE_ART:
		var n: Node = art.get_node_or_null(NodePath(nm))
		if n is MeshInstance3D:
			if nm.begins_with("Cylinder"):
				dividers.append(n as MeshInstance3D)
			else:
				structural.append(n as MeshInstance3D)

	var crts: Array[MeshInstance3D] = []
	var gantry: Node3D = art.get_node_or_null(NodePath(_GANTRY)) as Node3D
	if gantry != null:
		for c in gantry.get_children():
			if not String(c.name).begins_with("escalator pit crt1"):
				continue
			if c is MeshInstance3D:
				crts.append(c as MeshInstance3D)
			for cc in c.get_children():
				if cc is MeshInstance3D:
					crts.append(cc as MeshInstance3D)

	var plat: MeshInstance3D = art.get_node_or_null(NodePath(_PLAT_NODE)) as MeshInstance3D
	for r in range(1, _mpgm_rings + 1):
		var step: float = _PAIR_STEP * float(r)
		for t in structural:
			var bx: float = _world_x(t)
			for sgn in _signs_for(bx):
				var dx: float = float(sgn) * step
				if _in_active_lane_band(bx + dx, 3.6):
					_clone_mesh(t, Vector3(dx, 0.0, 0.0), "_MPGM%d" % r)
		for d in dividers:
			var bx_d: float = _world_x(d)
			for sgn in _signs_for(bx_d):
				var dx_d: float = float(sgn) * step
				if _in_active_lane_band(bx_d + dx_d, 0.8):
					_clone_mesh(d, Vector3(dx_d, 0.0, 0.0), "_MPGM%d" % r)
		for c in crts:
			var bx_c: float = _world_x(c)
			for sgn in _signs_for(bx_c):
				var dx_c: float = float(sgn) * step
				if _in_active_lane_band(bx_c + dx_c, 3.0):
					_clone_mesh(c, Vector3(dx_c, 0.0, 0.0), "_MPGM%d" % r)
		if plat != null:
			var bx_p: float = _world_x(plat)
			for sgn in [-1.0, 1.0]:
				var dx_p: float = float(sgn) * step
				if _in_active_lane_band(bx_p + dx_p, 3.6):
					_clone_mesh(plat, Vector3(dx_p, 0.0, 0.0), "_MPGM%d" % r)


func _signs_for(wx: float) -> Array:
	if wx < -0.05:
		return [-1.0]
	if wx > 0.05:
		return [1.0]
	return [-1.0, 1.0]


func _clone_mesh(src: MeshInstance3D, world_delta: Vector3, suffix: String) -> void:
	var m := MeshInstance3D.new()
	m.name = String(src.name) + suffix + ("L" if world_delta.x < 0.0 else "R")
	m.mesh = src.mesh
	m.transform = src.transform
	m.position += _local_delta(src.get_parent(), world_delta)
	m.material_override = src.material_override
	m.layers = src.layers
	m.cast_shadow = src.cast_shadow
	m.visible = src.visible
	for i in src.get_surface_override_material_count():
		m.set_surface_override_material(i, src.get_surface_override_material(i))
	src.get_parent().add_child(m)


func _clone_and_prune_lanes(want: int) -> void:
	var paths_parent: Node3D = get_node_or_null("StairPaths") as Node3D
	if paths_parent == null:
		return
	var orig: Array[Node3D] = []
	for ch in paths_parent.get_children():
		if ch is Node3D:
			orig.append(ch as Node3D)

	var candidates: Array[Node3D] = orig.duplicate()
	for r in range(1, _mpgm_rings + 1):
		var step: float = _PAIR_STEP * float(r)
		for l in orig:
			var sgn: float = -1.0 if _world_x(l) < 0.0 else 1.0
			var d: Node3D = l.duplicate() as Node3D
			d.name = "%s_MPGM%d%s" % [String(l.name), r, "L" if sgn < 0.0 else "R"]
			paths_parent.add_child(d)
			d.position = l.position + _local_delta(paths_parent, Vector3(sgn * step, 0.0, 0.0))
			candidates.append(d)

	# Keep inside-out nearest lanes to center so 4/6/8/10/12/14/16 stay balanced around X = 0.
	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		var ax: float = _world_x(a)
		var bx: float = _world_x(b)
		var aa: float = absf(ax)
		var ab: float = absf(bx)
		if absf(aa - ab) > 0.25:
			return aa < ab
		return ax < bx
	)

	var kept_xs: Array[float] = []
	for i in candidates.size():
		var lane: Node3D = candidates[i]
		if i < want:
			kept_xs.append(_world_x(lane))
		else:
			paths_parent.remove_child(lane)
			lane.queue_free()

	kept_xs.sort()
	if not kept_xs.is_empty():
		_mpgm_min_lane_x = kept_xs[0]
		_mpgm_max_lane_x = kept_xs[kept_xs.size() - 1]


func _place_spawns(want: int) -> void:
	if player_spawn_positions.is_empty():
		return
	var parent: Node3D = player_spawn_positions[0].get_parent() as Node3D
	var proto: Node3D = player_spawn_positions[0]
	if parent == null:
		return
	var xs: Array[float] = []
	for n in player_spawn_positions:
		xs.append(n.position.x)
	var orig_xs: Array[float] = xs.duplicate()
	orig_xs.sort()
	if orig_xs.size() >= 2:
		_mpgm_vanilla_half_span = maxf((orig_xs[orig_xs.size() - 1] - orig_xs[0]) * 0.5, 8.0)

	for r in range(1, _mpgm_rings + 1):
		var step: float = _PAIR_STEP * float(r)
		for x in orig_xs:
			xs.append(x + (-step if x < 0.0 else step))

	xs.sort_custom(func(a: float, b: float) -> bool:
		var aa: float = absf(a)
		var ab: float = absf(b)
		if absf(aa - ab) > 0.25:
			return aa < ab
		return a < b
	)

	var kept_xs: Array[float] = []
	for i in mini(want, xs.size()):
		kept_xs.append(xs[i])
	kept_xs.sort()

	if not kept_xs.is_empty():
		_mpgm_min_lane_x = kept_xs[0]
		_mpgm_max_lane_x = kept_xs[kept_xs.size() - 1]
		var cx: float = (_mpgm_min_lane_x + _mpgm_max_lane_x) * 0.5
		_mpgm_cam_min_x = minf(_mpgm_min_lane_x + _mpgm_vanilla_half_span, cx)
		_mpgm_cam_max_x = maxf(_mpgm_max_lane_x - _mpgm_vanilla_half_span, cx)

	while player_spawn_positions.size() < kept_xs.size():
		var m := Marker3D.new()
		m.name = "MPGMSpawn%d" % player_spawn_positions.size()
		parent.add_child(m)
		m.transform = proto.transform
		player_spawn_positions.append(m)

	for i in mini(player_spawn_positions.size(), kept_xs.size()):
		player_spawn_positions[i].position = Vector3(kept_xs[i], proto.position.y, proto.position.z)


func _clone_lights() -> void:
	var lights: Node3D = get_node_or_null("light parent") as Node3D
	if lights == null:
		return
	var omnis: Array[Node3D] = []
	for ch in lights.get_children():
		if ch is OmniLight3D:
			omnis.append(ch as Node3D)
	for r in range(1, _mpgm_rings + 1):
		var step: float = _PAIR_STEP * float(r)
		for o in omnis:
			var bx: float = _world_x(o)
			for sgn in [-1.0, 1.0]:
				var dx: float = float(sgn) * step
				if not _in_active_lane_band(bx + dx, 4.0):
					continue
				var od: Node3D = o.duplicate() as Node3D
				od.name = "%s_MPGM%d%s" % [String(o.name), r, "L" if sgn < 0.0 else "R"]
				lights.add_child(od)
				od.position = o.position + _local_delta(lights, Vector3(dx, 0.0, 0.0))


func _setup_camera() -> void:
	if camera_3d != null:
		if not _mpgm_orig_cam_saved:
			_mpgm_orig_cam_pos = camera_3d.position
			_mpgm_orig_cam_fov = camera_3d.fov
			_mpgm_orig_cam_saved = true
		# Always keep vanilla close-up framing and FOV across all player counts.
		camera_3d.position = _mpgm_orig_cam_pos
		camera_3d.fov = _mpgm_orig_cam_fov

	var ct: Node3D = get_node_or_null("CameraTarget") as Node3D
	if ct != null:
		var ap: AnimationPlayer = ct.get_node_or_null("anim_camera movement") as AnimationPlayer
		if not _mpgm_cam_base_saved:
			_mpgm_cam_base_pos = _anim_base_position(ap, ct.position)
			_mpgm_cam_base_saved = true
		_apply_camera_offset_x(_mpgm_center_x)


func _anim_base_position(ap: AnimationPlayer, fallback: Vector3) -> Vector3:
	if ap == null:
		return fallback
	var reset: Animation = ap.get_animation(&"RESET")
	if reset == null:
		return fallback
	for t in reset.get_track_count():
		if String(reset.track_get_path(t)) == ".:position" and reset.track_get_key_count(t) > 0:
			var v = reset.track_get_key_value(t, 0)
			if v is Vector3:
				return v as Vector3
	return fallback


func _apply_camera_offset_x(offset_x: float) -> void:
	_cam_offset_x = clampf(offset_x, _mpgm_cam_min_x, _mpgm_cam_max_x) if _mpgm_rings > 0 else 0.0
	var ct: Node3D = get_node_or_null("CameraTarget") as Node3D
	if ct == null:
		return
	var target_pos := Vector3(_mpgm_cam_base_pos.x + _cam_offset_x, _mpgm_cam_base_pos.y, _mpgm_cam_base_pos.z)
	ct.position = target_pos
	var ap: AnimationPlayer = ct.get_node_or_null("anim_camera movement") as AnimationPlayer
	if ap != null:
		var mv: Animation = ap.get_animation(&"move")
		if mv != null:
			for t in mv.get_track_count():
				if String(mv.track_get_path(t)) != ".:position":
					continue
				for k in mv.track_get_key_count(t):
					mv.track_set_key_value(t, k, target_pos)


func _clamp_cam_x(x: float) -> float:
	if _mpgm_rings <= 0:
		return 0.0
	if _mpgm_cam_min_x >= _mpgm_cam_max_x:
		return _mpgm_center_x
	return clampf(x, _mpgm_cam_min_x, _mpgm_cam_max_x)


func _local_peer_id() -> int:
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		return multiplayer.get_unique_id()
	return 1


func _update_local_camera(delta: float) -> void:
	if _mpgm_rings <= 0 or GameManager.local_game:
		return
	if _cam_mode == _CAM_VANILLA:
		return

	if _cam_mode == _CAM_INTRO_PAN:
		_cam_intro_elapsed += delta
		var t: float = clampf(_cam_intro_elapsed / _INTRO_PAN_DURATION, 0.0, 1.0)
		var eased: float = smoothstep(0.0, 1.0, t)
		var pan_x: float = lerpf(_mpgm_cam_min_x, _mpgm_cam_max_x, eased)
		_apply_camera_offset_x(pan_x)
		if t >= 1.0:
			_cam_mode = _CAM_FOCUS_LOCAL
		return

	var target_id: int = _local_peer_id()
	if _cam_mode == _CAM_SPECTATE:
		if _mpgm_spectate_id < 0 or _mpgm_dead_ids.has(_mpgm_spectate_id) or not _mpgm_lane_x_by_id.has(_mpgm_spectate_id):
			_pick_next_spectate_id(1)
		if _mpgm_spectate_id >= 0:
			target_id = _mpgm_spectate_id

	if not _mpgm_lane_x_by_id.has(target_id):
		return

	var desired_x: float = _clamp_cam_x(float(_mpgm_lane_x_by_id[target_id]))
	var weight: float = 1.0 - exp(-6.5 * delta)
	_apply_camera_offset_x(lerpf(_cam_offset_x, desired_x, weight))


func _alive_spectate_candidates() -> Array[int]:
	var ids: Array[int] = []
	for key in _mpgm_lane_x_by_id.keys():
		var nid: int = int(key)
		if not _mpgm_dead_ids.has(nid):
			ids.append(nid)
	ids.sort_custom(func(a: int, b: int) -> bool:
		return float(_mpgm_lane_x_by_id[a]) < float(_mpgm_lane_x_by_id[b])
	)
	return ids


func _pick_next_spectate_id(dir: int) -> void:
	var candidates: Array[int] = _alive_spectate_candidates()
	if candidates.is_empty():
		_mpgm_spectate_id = -1
		return
	var cur_idx: int = candidates.find(_mpgm_spectate_id)
	if cur_idx < 0:
		_mpgm_spectate_id = candidates[0]
	else:
		var next_idx: int = (cur_idx + dir + candidates.size()) % candidates.size()
		_mpgm_spectate_id = candidates[next_idx]


func _unhandled_input(event: InputEvent) -> void:
	if _cam_mode != _CAM_SPECTATE or _mpgm_rings <= 0 or GameManager.local_game:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var code: int = (event as InputEventKey).keycode
		if code == KEY_LEFT or code == KEY_A:
			_pick_next_spectate_id(-1)
		elif code == KEY_RIGHT or code == KEY_D:
			_pick_next_spectate_id(1)
	elif event.is_action_pressed(&"ui_left"):
		_pick_next_spectate_id(-1)
	elif event.is_action_pressed(&"ui_right"):
		_pick_next_spectate_id(1)


func _local_delta(node: Node, world_delta: Vector3) -> Vector3:
	if node == null or node == self:
		return world_delta
	var b := Basis.IDENTITY
	var cur := node
	while cur != null and cur != self:
		if cur is Node3D:
			b = (cur as Node3D).transform.basis * b
		cur = cur.get_parent()
	return b.inverse() * world_delta


func _world_x(node: Node) -> float:
	var chain: Array[Node3D] = []
	var cur := node
	while cur != null and cur != self:
		if cur is Node3D:
			chain.push_front(cur as Node3D)
		cur = cur.get_parent()
	var t := Transform3D.IDENTITY
	for n in chain:
		t = t * n.transform
	return t.origin.x


func initialize(_round_number: int, _total_rounds: int, _scores: Dictionary = {}):
	_mpgm_dead_order.clear()
	_mpgm_dead_ids.clear()
	_mpgm_spectate_id = -1
	_mpgm_belt_elapsed = 0.0
	_mpgm_belt_running = false
	_mpgm_belt_sync_accum = 0.0
	_mpgm_last_sent_belt = -1.0
	_mpgm_finished_emitted = false
	super(_round_number, _total_rounds, _scores)


func spawn_players():
	super()
	if not multiplayer.is_server():
		return
	var lane_map: Dictionary = {}
	for nid_key in player_characters.keys():
		var nid: int = int(nid_key)
		var ch = player_characters[nid_key]
		if is_instance_valid(ch) and ch is Node3D:
			lane_map[nid] = (ch as Node3D).global_position.x
	var total: int = int(PlayerManager.player_presences.size())
	zz_mpgm_sync_camera_start_rpc.rpc(lane_map, total)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_sync_camera_start_rpc(lane_map: Dictionary, total_players: int) -> void:
	_mpgm_lane_x_by_id = lane_map
	_mpgm_dead_ids.clear()
	_mpgm_spectate_id = -1
	if _mpgm_rings <= 0 or total_players <= 4 or GameManager.local_game:
		_cam_mode = _CAM_VANILLA
		_apply_camera_offset_x(0.0)
		return
	if total_players > 8 and _mpgm_cam_min_x < _mpgm_cam_max_x:
		_cam_mode = _CAM_INTRO_PAN
		_cam_intro_elapsed = 0.0
		_apply_camera_offset_x(_mpgm_cam_min_x)
	else:
		_cam_mode = _CAM_FOCUS_LOCAL
		var my_id: int = _local_peer_id()
		if _mpgm_lane_x_by_id.has(my_id):
			_apply_camera_offset_x(_clamp_cam_x(float(_mpgm_lane_x_by_id[my_id])))


func _on_countdown_expired():
	_mpgm_belt_running = true
	if multiplayer.is_server():
		zz_mpgm_gameplay_started_rpc.rpc()
	super()


@rpc("authority", "call_local", "reliable")
func zz_mpgm_gameplay_started_rpc() -> void:
	if _mpgm_rings > 0 and not GameManager.local_game:
		if _mpgm_dead_ids.has(_local_peer_id()):
			_cam_mode = _CAM_SPECTATE
		else:
			_cam_mode = _CAM_FOCUS_LOCAL


func _process(delta: float) -> void:
	_update_local_camera(delta)
	if _mpgm_rings > 0 and multiplayer.is_server():
		var belt: float = _survival_belt_speed(delta)
		stair_handler.speed = move_toward(stair_handler.speed, belt * 0.1, 8.0 * delta)
		_mpgm_belt_sync_accum += delta
		var speed_changed: bool = _mpgm_last_sent_belt < 0.0 or absf(belt - _mpgm_last_sent_belt) >= 0.015
		if _mpgm_belt_sync_accum >= 0.15 and speed_changed:
			_mpgm_belt_sync_accum = 0.0
			_mpgm_last_sent_belt = belt
			for p in player_characters.values():
				if is_instance_valid(p):
					p.set_escalator_speed_rpc.rpc(belt)
		return
	super(delta)


func _survival_belt_speed(delta: float) -> float:
	if _mpgm_belt_running:
		_mpgm_belt_elapsed += delta
	return clampf(0.35 + 0.03 * _mpgm_belt_elapsed, 0.35, 2.0)


func _on_kill_area_entered(body):
	var p = null
	if body != null:
		if body.get("player_presence") != null:
			p = body
		elif body.owner != null and body.owner.get("player_presence") != null:
			p = body.owner
		elif body.get_parent() != null and body.get_parent().get("player_presence") != null:
			p = body.get_parent()
	if p != null and p.get("player_presence") != null:
		var nid: int = int(p.player_presence.network_id)
		if not _mpgm_dead_order.has(nid):
			_mpgm_dead_order.append(nid)
		if multiplayer.is_server():
			zz_mpgm_player_eliminated_rpc.rpc(nid)
	super(body)


func _on_finish_area_entered(body):
	if _mpgm_rings <= 0:
		super(body)
		return
	var p = null
	if body != null:
		if body.owner is EscalatorPitPlayer:
			p = body.owner
		elif body is EscalatorPitPlayer:
			p = body
	if p != null:
		active_players.erase(p)
		if not finished_players.has(p):
			finished_players.append(p)
		p.finish_rpc.rpc()
		check_game_end()


func player_disconnected(_network_id: int):
	if multiplayer.is_server() and _mpgm_rings > 0:
		zz_mpgm_player_eliminated_rpc.rpc(_network_id)
	super(_network_id)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_player_eliminated_rpc(nid: int) -> void:
	if not _mpgm_dead_ids.has(nid):
		_mpgm_dead_ids.append(nid)
	if _mpgm_rings <= 0 or GameManager.local_game:
		return
	if nid == _local_peer_id():
		_cam_mode = _CAM_SPECTATE
		_pick_next_spectate_id(1)
	elif _cam_mode == _CAM_SPECTATE and nid == _mpgm_spectate_id:
		_pick_next_spectate_id(1)


var _mpgm_finished_emitted: bool = false


func check_game_end():
	if _mpgm_rings > 0:
		if not is_all_player_loaded:
			return
		if active_players.size() > 1 or _mpgm_finished_emitted:
			return
		_mpgm_finished_emitted = true
	super()


func mpgm_override_final_scores(_raw_scores: Dictionary) -> Dictionary:
	if _mpgm_rings <= 0:
		return player_scores

	for key in player_scores.keys():
		player_scores[key] = 0

	var order: Array[int] = []
	for nid in _mpgm_dead_order:
		order.append(nid)
	for ap in active_players:
		if is_instance_valid(ap) and ap.player_presence != null:
			var a_id: int = ap.player_presence.network_id
			if not order.has(a_id):
				order.append(a_id)
	for i in range(finished_players.size() - 1, -1, -1):
		var fp = finished_players[i]
		if is_instance_valid(fp) and fp.player_presence != null:
			var f_id: int = fp.player_presence.network_id
			if not order.has(f_id):
				order.append(f_id)

	var total_n: int = order.size()
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	for i in range(total_n):
		var base_sc: int = int(sb.call("ranked_score_0based", i, total_n)) if sb != null else i
		var scaled: int = (base_sc * 2) if total_n <= 8 else mini(14, roundi(float(base_sc) * 1.75))
		player_scores[order[i]] = maxi(0, scaled)

	set_meta(&"mpgm_scores_balanced", true)
	return player_scores
