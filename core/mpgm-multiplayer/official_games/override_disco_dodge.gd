extends "res://minigames/disco_dodge/scrips/disco_dodge.gd"

## Full 4-12P compatibility override for DiscoDodge (立足之本).
## Fixes:
## 1. Clears MultiplayerSpawner.spawn_limit (vanilla disco_dodge.scn hardcodes
##    PlayerSpawner.spawn_limit = 5, which blocked players 6-16 from spawning until 5 died).
## 2. Expands PlayerSpawnPositions across distinct tile centers of the 8x6 (4m) grid for 5-12P
##    so all 16 players spawn simultaneously without overlapping.
## 3. Ensures server ends the round immediately if all players are eliminated (0 active left)
##    or once <= 1 survivor remains.
## 4. Repairs the broken 3rd (rightmost) display window by cloning window outer frame1
##    into the 3rd window slot, hiding the broken display/sparks props, adding a
##    matching dark backing, and syncing its symbol visibility with window 1 on all peers.

var mpgm_owns_spawns: bool = true

var _mpgm_spawns_done: bool = false
var _mpgm_end_triggered: bool = false
var _mpgm_scores_emitted: bool = false
var _mpgm_single_wait: float = 0.0
var _mpgm_zero_wait: float = 0.0
var _mpgm_display3_ready: bool = false
var _mpgm_display3_pairs: Array = []


class _MpgmDiscoEndWatcher extends Node:
	var arena: Node = null

	func _physics_process(delta: float) -> void:
		if arena == null or not is_instance_valid(arena):
			return
		arena._mpgm_sync_third_display()
		arena._mpgm_poll_round_end(delta)


func _enter_tree() -> void:
	_unlock_spawners(self)


func _ready() -> void:
	_unlock_spawners(self)
	_setup_spawns()
	super._ready()
	_mpgm_end_triggered = false
	_mpgm_scores_emitted = false
	_mpgm_single_wait = 0.0
	_mpgm_zero_wait = 0.0
	if has_signal(&"player_scores_finalized") and not player_scores_finalized.is_connected(_on_mpgm_scores_finalized):
		player_scores_finalized.connect(_on_mpgm_scores_finalized)
	_setup_third_display()
	_attach_end_watcher()


func _on_mpgm_scores_finalized(_scores: Dictionary) -> void:
	_mpgm_scores_emitted = true


func _unlock_spawners(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MultiplayerSpawner:
		var sp: MultiplayerSpawner = node as MultiplayerSpawner
		if sp.spawn_limit > 0:
			sp.spawn_limit = 0
	for ch in node.get_children():
		_unlock_spawners(ch)


func _attach_end_watcher() -> void:
	if get_node_or_null("MpgmDiscoEndWatcher") != null:
		return
	var watcher := _MpgmDiscoEndWatcher.new()
	watcher.name = "MpgmDiscoEndWatcher"
	watcher.arena = self
	add_child(watcher)


func _configured_max_players() -> int:
	var cfg: int = 8
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary:
			cfg = int(meta.get("max_players", 8))
	return cfg


func _actual_participant_count() -> int:
	var pres: int = 0
	if PlayerManager != null and PlayerManager.player_presences != null:
		pres = PlayerManager.player_presences.size()
	if pres <= 0:
		pres = _configured_max_players()
	return clampi(pres, 1, 12)


func _setup_spawns() -> void:
	if _mpgm_spawns_done:
		return
	if player_spawn_positions_node == null:
		return
	var actual: int = _actual_participant_count()
	if actual <= 4:
		_mpgm_spawns_done = true
		return

	var have: int = player_spawn_positions_node.get_child_count()
	var want: int = clampi(actual, 5, 12)
	if have >= want:
		_mpgm_spawns_done = true
		return

	var taken: Array[Vector2] = []
	for ch in player_spawn_positions_node.get_children():
		if ch is Node3D:
			var n3: Node3D = ch as Node3D
			taken.append(Vector2(n3.position.x, n3.position.z))

	var t_size: float = maxf(float(tile_size), 2.0)
	for center in _tile_centers():
		if player_spawn_positions_node.get_child_count() >= want:
			break
		var occupied: bool = false
		for t in taken:
			if t.distance_to(center) < t_size * 0.5:
				occupied = true
				break
		if occupied:
			continue
		var m := Marker3D.new()
		m.name = "MpgmDiscoSpawn%d" % player_spawn_positions_node.get_child_count()
		player_spawn_positions_node.add_child(m)
		m.position = Vector3(center.x, 0.0, center.y)
		taken.append(center)

	_mpgm_spawns_done = true
	print("[MPGM] DiscoDodge spawns ready: %d -> %d (players=%d)" % [have, player_spawn_positions_node.get_child_count(), actual])


func _tile_centers() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var rows: int = maxi(int(tile_rows), 4)
	var cols: int = maxi(int(tile_columns), 4)
	var t_size: float = maxf(float(tile_size), 2.0)
	var start_x: float = -(float(rows) * 0.5) * t_size + t_size * 0.5
	var start_z: float = -(float(cols) * 0.5) * t_size + t_size * 0.5

	for ix in range(rows):
		for iz in range(cols):
			out.append(Vector2(start_x + float(ix) * t_size, start_z + float(iz) * t_size))

	out.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		var az: float = absf(a.y)
		var bz: float = absf(b.y)
		if not is_equal_approx(az, bz):
			return az < bz
		var ax: float = absf(a.x)
		var bx: float = absf(b.x)
		if not is_equal_approx(ax, bx):
			return ax < bx
		if not is_equal_approx(a.y, b.y):
			return a.y < b.y
		return a.x < b.x
	)
	return out


func spawn_players():
	_unlock_spawners(self)
	_setup_spawns()
	_mpgm_end_triggered = false
	_mpgm_scores_emitted = false
	_mpgm_single_wait = 0.0
	_mpgm_zero_wait = 0.0
	super()


func _mpgm_poll_round_end(delta: float) -> void:
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	if game_end or _mpgm_end_triggered:
		return
	if players.size() < 2:
		return

	var alive_count: int = active_players.size()
	if alive_count == 0:
		_mpgm_zero_wait += delta
		# Wait briefly (2 frames) so vanilla death cleanup finishes before forcing end.
		if _mpgm_zero_wait >= 0.05:
			_mpgm_force_round_end()
	elif alive_count == 1:
		_mpgm_zero_wait = 0.0
		_mpgm_single_wait += delta
		if _mpgm_single_wait >= 0.40:
			_mpgm_force_round_end()
	else:
		_mpgm_zero_wait = 0.0
		_mpgm_single_wait = 0.0


func _mpgm_force_round_end() -> void:
	if _mpgm_end_triggered or game_end:
		return
	_mpgm_end_triggered = true
	if active_players.size() <= 1 and not active_players.is_empty():
		player_count = dead_players.size() + 1
	if has_method(&"check_game_end"):
		call(&"check_game_end")
	if not game_end:
		game_end = true
		if not _mpgm_scores_emitted and has_method(&"calculate_score"):
			call(&"calculate_score")
		if has_method(&"finish_game"):
			call(&"finish_game")


func mpgm_override_final_scores(raw_scores: Dictionary) -> Dictionary:
	var out: Dictionary = raw_scores.duplicate()
	if active_players.size() <= 1 and not active_players.is_empty():
		var win_score: int = dead_players.size() + 1
		for nid in active_players.keys():
			if out.has(nid):
				out[nid] = win_score
	return out


func _setup_third_display() -> void:
	if _mpgm_display3_ready:
		return
	var env := get_node_or_null("disco dodge environment1") as Node3D
	if env == null:
		return
	var frame1 := env.get_node_or_null("window outer frame1") as Node3D
	if frame1 == null:
		return

	var sparks_anim := env.get_node_or_null("anim_display sparks") as AnimationPlayer
	if sparks_anim != null:
		sparks_anim.stop()

	for broken_name in ["display broken", "broken display electronics", "broken display pipes"]:
		var broken_node := env.get_node_or_null(broken_name) as Node3D
		if broken_node != null:
			broken_node.visible = false

	var broken_elec := env.get_node_or_null("broken display electronics")
	if broken_elec != null:
		var sparks := broken_elec.get_node_or_null("particle_broken display sparks")
		if sparks is GPUParticles3D:
			(sparks as GPUParticles3D).emitting = false
		var light := broken_elec.get_node_or_null("light_broken display electronics")
		if light is Light3D:
			(light as Light3D).visible = false
			(light as Light3D).light_energy = 0.0

	var target_x: float = 11.87049
	var inner1 := env.get_node_or_null("window innder frame1") as Node3D
	var inner3 := env.get_node_or_null("window innder frame3") as Node3D
	if inner1 != null and inner3 != null:
		target_x = frame1.position.x + (inner3.position.x - inner1.position.x)

	var frame3 := env.get_node_or_null("MpgmWindowOuterFrame3") as Node3D
	if frame3 == null:
		frame3 = frame1.duplicate() as Node3D
		if frame3 == null:
			return
		frame3.name = "MpgmWindowOuterFrame3"
		frame3.position = Vector3(target_x, frame1.position.y, frame1.position.z)
		env.add_child(frame3)

	var void_node := env.get_node_or_null("void") as Node3D
	if void_node != null and env.get_node_or_null("MpgmWindow3Void") == null:
		var void3 := void_node.duplicate() as Node3D
		if void3 != null:
			void3.name = "MpgmWindow3Void"
			void3.position = Vector3(target_x, void_node.position.y, void_node.position.z)
			void3.scale = Vector3(0.35, void_node.scale.y, void_node.scale.z)
			env.add_child(void3)

	_mpgm_display3_pairs.clear()
	var win1 := frame1.get_node_or_null("window")
	var win3 := frame3.get_node_or_null("window")
	if win1 != null and win3 != null:
		for sym_name in ["symbol cross", "symbol square", "symbol circle"]:
			var src := win1.get_node_or_null(sym_name) as Node3D
			var dst := win3.get_node_or_null(sym_name) as Node3D
			if src != null and dst != null:
				_mpgm_display3_pairs.append([src, dst])

	_mpgm_sync_third_display()
	_mpgm_display3_ready = true


func _mpgm_sync_third_display() -> void:
	for pair in _mpgm_display3_pairs:
		if not (pair is Array) or pair.size() < 2:
			continue
		var src := pair[0] as Node3D
		var dst := pair[1] as Node3D
		if src == null or dst == null or not is_instance_valid(src) or not is_instance_valid(dst):
			continue
		if dst.visible != src.visible:
			dst.visible = src.visible
