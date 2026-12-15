extends RefCounted

## MPGM Remote Synchronizer Smoother (零额外带宽远程插值平滑器)
## Smooths remote MultiplayerSynchronizer-driven position/rotation updates on every
## render frame (_process) while keeping low-bandwidth network intervals intact.
## - Never touches local-authority nodes or offline GameManager.local_game actors.
## - Skips bots independently interpolated by mpgm-bots (_mpgm_bot_rpc_managed).
## - Automatically snaps on teleports (>4.5m), stale packets (>0.35s), or external writes.

const TELEPORT_DIST_SQ := 20.25
const STALE_RESET_SEC := 0.35
const MAX_VEL_EST := 16.0
const LOOKAHEAD_FRAC := 0.35
const MAX_LOOKAHEAD_SEC := 0.030
const POS_EPSILON_SQ := 0.000004
const ROT_EPSILON := 0.001

var _entries: Dictionary = {}
var _pending: Dictionary = {}


func register_synchronizer(sync: MultiplayerSynchronizer) -> void:
	if sync == null or not is_instance_valid(sync):
		return
	var iid: int = sync.get_instance_id()
	if _entries.has(iid) or _pending.has(iid):
		return
	_pending[iid] = true
	_finish_register.call_deferred(sync, iid)


func _finish_register(sync: MultiplayerSynchronizer, iid: int) -> void:
	_pending.erase(iid)
	if sync == null or not is_instance_valid(sync) or not sync.is_inside_tree() or _entries.has(iid):
		return
	var cfg: SceneReplicationConfig = sync.replication_config
	if cfg == null:
		return
	var root_node: Node = sync.get_node_or_null(sync.root_path)
	if root_node == null or not is_instance_valid(root_node):
		return

	var tracks: Array[Dictionary] = []
	for prop_path in cfg.get_properties():
		if cfg.property_get_replication_mode(prop_path) != SceneReplicationConfig.REPLICATION_MODE_ALWAYS:
			continue
		var sub_cnt: int = prop_path.get_subname_count()
		if sub_cnt <= 0:
			continue
		var prop0: String = String(prop_path.get_subname(0))
		var prop1: String = String(prop_path.get_subname(1)) if sub_cnt >= 2 else ""

		var node_rel: String = String(prop_path.get_concatenated_names())
		var target_node: Node = root_node if (node_rel.is_empty() or node_rel == ".") else root_node.get_node_or_null(NodePath(node_rel))
		if not (target_node is Node3D) or not is_instance_valid(target_node):
			continue
		if target_node is RigidBody3D and not (target_node as RigidBody3D).freeze:
			continue
		var target_n3: Node3D = target_node as Node3D

		if prop0 == "position" and prop1 == "":
			tracks.append({
				"kind": "pos",
				"node": target_n3,
				"initialized": false,
				"target": target_n3.position,
				"display": target_n3.position,
				"vel": Vector3.ZERO,
			})
		elif prop0 == "rotation" and prop1 == "":
			tracks.append({
				"kind": "rot",
				"node": target_n3,
				"initialized": false,
				"target": target_n3.rotation,
				"display": target_n3.rotation,
			})
		elif prop0 == "rotation" and prop1 == "y":
			tracks.append({
				"kind": "rot_y",
				"node": target_n3,
				"initialized": false,
				"target": target_n3.rotation.y,
				"display": target_n3.rotation.y,
			})
		elif prop0 == "rotation" and prop1 == "x":
			tracks.append({
				"kind": "rot_x",
				"node": target_n3,
				"initialized": false,
				"target": target_n3.rotation.x,
				"display": target_n3.rotation.x,
			})

	if tracks.is_empty():
		return

	_entries[iid] = {
		"sync": sync,
		"auth_node": root_node,
		"tracks": tracks,
		"was_remote": false,
		"last_net_msec": 0,
		"avg_interval": 0.033,
	}

	var cb := Callable(self, "_on_synchronized").bind(iid)
	if not sync.synchronized.is_connected(cb):
		sync.synchronized.connect(cb)


static func _is_remote_smoothing_active(auth_node: Node, sync: MultiplayerSynchronizer) -> bool:
	if GameManager != null and bool(GameManager.local_game):
		return false
	if auth_node == null or not is_instance_valid(auth_node) or not auth_node.is_inside_tree():
		return false
	if sync == null or not is_instance_valid(sync) or not sync.is_inside_tree():
		return false
	var mp: MultiplayerAPI = auth_node.multiplayer
	if mp == null or not mp.has_multiplayer_peer():
		return false
	if sync.is_multiplayer_authority() or auth_node.is_multiplayer_authority():
		return false
	if auth_node.has_meta(&"_mpgm_bot_rpc_managed"):
		return false
	return true


func _on_synchronized(iid: int) -> void:
	if not _entries.has(iid):
		return
	var entry: Dictionary = _entries[iid] as Dictionary
	var sync_raw = entry["sync"]
	var auth_raw = entry["auth_node"]
	if sync_raw == null or not is_instance_valid(sync_raw) or auth_raw == null or not is_instance_valid(auth_raw):
		_entries.erase(iid)
		return
	var sync: MultiplayerSynchronizer = sync_raw as MultiplayerSynchronizer
	var auth_node: Node = auth_raw as Node
	if not _is_remote_smoothing_active(auth_node, sync):
		entry["was_remote"] = false
		return

	var now_msec: int = Time.get_ticks_msec()
	var was_remote: bool = bool(entry["was_remote"])
	var prev_msec: int = int(entry["last_net_msec"])
	var dt_net: float = float(now_msec - prev_msec) / 1000.0 if (was_remote and prev_msec > 0) else 0.0
	var snap_all: bool = (not was_remote) or prev_msec <= 0 or dt_net > STALE_RESET_SEC
	if not snap_all and dt_net >= 0.005:
		entry["avg_interval"] = clampf(lerpf(float(entry["avg_interval"]), dt_net, 0.22), 0.014, 0.090)
	entry["was_remote"] = true
	entry["last_net_msec"] = now_msec

	var tracks: Array = entry["tracks"] as Array
	for tr_raw in tracks:
		var tr: Dictionary = tr_raw as Dictionary
		var n3 = tr["node"]
		if n3 == null or not is_instance_valid(n3):
			continue
		var node3d: Node3D = n3 as Node3D
		var kind: String = str(tr["kind"])
		var init: bool = bool(tr["initialized"])

		if kind == "pos":
			var net_pos: Vector3 = node3d.position
			var prev_target: Vector3 = tr["target"] as Vector3
			var disp_pos: Vector3 = tr["display"] as Vector3
			if snap_all or not init or net_pos.distance_squared_to(prev_target) > TELEPORT_DIST_SQ:
				tr["target"] = net_pos
				tr["display"] = net_pos
				tr["vel"] = Vector3.ZERO
				tr["initialized"] = true
			else:
				if dt_net >= 0.008:
					var raw_vel: Vector3 = (net_pos - prev_target) / dt_net
					if raw_vel.length_squared() > MAX_VEL_EST * MAX_VEL_EST:
						raw_vel = raw_vel.normalized() * MAX_VEL_EST
					tr["vel"] = (tr["vel"] as Vector3).lerp(raw_vel, 0.55)
				tr["target"] = net_pos
				# Restore smoothed display position immediately so the render frame does not flash the jump.
				node3d.position = disp_pos
		elif kind == "rot":
			var net_rot: Vector3 = node3d.rotation
			if snap_all or not init:
				tr["target"] = net_rot
				tr["display"] = net_rot
				tr["initialized"] = true
			else:
				tr["target"] = net_rot
				node3d.rotation = tr["display"] as Vector3
		elif kind == "rot_y":
			var net_y: float = node3d.rotation.y
			if snap_all or not init:
				tr["target"] = net_y
				tr["display"] = net_y
				tr["initialized"] = true
			else:
				tr["target"] = net_y
				node3d.rotation.y = float(tr["display"])
		elif kind == "rot_x":
			var net_x: float = node3d.rotation.x
			if snap_all or not init:
				tr["target"] = net_x
				tr["display"] = net_x
				tr["initialized"] = true
			else:
				tr["target"] = net_x
				node3d.rotation.x = float(tr["display"])


func step(delta: float) -> void:
	if _entries.is_empty() or delta <= 0.0:
		return
	if GameManager != null and bool(GameManager.local_game):
		return

	var dt: float = minf(delta, 0.1)
	var now_msec: int = Time.get_ticks_msec()
	var stale_ids: Array[int] = []

	for iid in _entries.keys():
		var entry: Dictionary = _entries[iid] as Dictionary
		var sync_raw = entry["sync"]
		var auth_raw = entry["auth_node"]
		if sync_raw == null or not is_instance_valid(sync_raw) or auth_raw == null or not is_instance_valid(auth_raw):
			stale_ids.append(int(iid))
			continue
		var sync: MultiplayerSynchronizer = sync_raw as MultiplayerSynchronizer
		var auth_node: Node = auth_raw as Node
		if not _is_remote_smoothing_active(auth_node, sync):
			entry["was_remote"] = false
			continue
		if not bool(entry["was_remote"]):
			continue

		var avg_iv: float = float(entry["avg_interval"])
		var rate: float = clampf(0.85 / maxf(avg_iv, 0.016), 16.0, 26.0)
		var alpha_pos: float = 1.0 - exp(-rate * dt)
		var alpha_rot: float = 1.0 - exp(-(rate * 1.15) * dt)
		var since_net: float = maxf(0.0, float(now_msec - int(entry["last_net_msec"])) / 1000.0)
		var lookahead_t: float = minf(since_net, minf(avg_iv * LOOKAHEAD_FRAC, MAX_LOOKAHEAD_SEC))

		var tracks: Array = entry["tracks"] as Array
		for tr_raw in tracks:
			var tr: Dictionary = tr_raw as Dictionary
			if not bool(tr["initialized"]):
				continue
			var n3 = tr["node"]
			if n3 == null or not is_instance_valid(n3):
				continue
			var node3d: Node3D = n3 as Node3D
			var kind: String = str(tr["kind"])

			if kind == "pos":
				var disp_pos: Vector3 = tr["display"] as Vector3
				var cur_pos: Vector3 = node3d.position
				if cur_pos.distance_squared_to(disp_pos) > 0.0004:
					if cur_pos.distance_squared_to(disp_pos) > 6.25:
						tr["target"] = cur_pos
						tr["display"] = cur_pos
						tr["vel"] = Vector3.ZERO
						continue
					tr["target"] = cur_pos

				var target_pos: Vector3 = tr["target"] as Vector3
				var vel: Vector3 = tr["vel"] as Vector3
				if since_net > avg_iv * 1.2:
					vel = vel.lerp(Vector3.ZERO, clampf(dt * 12.0, 0.0, 1.0))
					tr["vel"] = vel
				var aim_pos: Vector3 = target_pos + vel * lookahead_t
				var next_disp: Vector3 = target_pos if disp_pos.distance_squared_to(aim_pos) <= POS_EPSILON_SQ else disp_pos.lerp(aim_pos, alpha_pos)
				if next_disp.distance_squared_to(disp_pos) > POS_EPSILON_SQ or cur_pos.distance_squared_to(next_disp) > POS_EPSILON_SQ:
					tr["display"] = next_disp
					node3d.position = next_disp
			elif kind == "rot":
				var disp_r: Vector3 = tr["display"] as Vector3
				var targ_r: Vector3 = tr["target"] as Vector3
				if absf(angle_difference(disp_r.x, targ_r.x)) > ROT_EPSILON or absf(angle_difference(disp_r.y, targ_r.y)) > ROT_EPSILON or absf(angle_difference(disp_r.z, targ_r.z)) > ROT_EPSILON:
					disp_r.x = lerp_angle(disp_r.x, targ_r.x, alpha_rot)
					disp_r.y = lerp_angle(disp_r.y, targ_r.y, alpha_rot)
					disp_r.z = lerp_angle(disp_r.z, targ_r.z, alpha_rot)
					tr["display"] = disp_r
					node3d.rotation = disp_r
			elif kind == "rot_y":
				var disp_y: float = float(tr["display"])
				var targ_y: float = float(tr["target"])
				if absf(angle_difference(disp_y, targ_y)) > ROT_EPSILON:
					disp_y = lerp_angle(disp_y, targ_y, alpha_rot)
					tr["display"] = disp_y
					node3d.rotation.y = disp_y
				elif absf(angle_difference(node3d.rotation.y, targ_y)) > ROT_EPSILON:
					tr["display"] = targ_y
					node3d.rotation.y = targ_y
			elif kind == "rot_x":
				var disp_x: float = float(tr["display"])
				var targ_x: float = float(tr["target"])
				if absf(angle_difference(disp_x, targ_x)) > ROT_EPSILON:
					disp_x = lerp_angle(disp_x, targ_x, alpha_rot)
					tr["display"] = disp_x
					node3d.rotation.x = disp_x
				elif absf(angle_difference(node3d.rotation.x, targ_x)) > ROT_EPSILON:
					tr["display"] = targ_x
					node3d.rotation.x = targ_x

	for sid in stale_ids:
		_entries.erase(sid)


func prune_invalid() -> void:
	if _entries.is_empty():
		return
	var stale_ids: Array[int] = []
	for iid in _entries.keys():
		var entry: Dictionary = _entries[iid] as Dictionary
		var sync_raw = entry["sync"]
		var auth_raw = entry["auth_node"]
		if sync_raw == null or not is_instance_valid(sync_raw) or auth_raw == null or not is_instance_valid(auth_raw):
			stale_ids.append(int(iid))
	for sid in stale_ids:
		_entries.erase(sid)


func clear() -> void:
	_entries.clear()
	_pending.clear()
