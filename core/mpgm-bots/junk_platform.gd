extends "res://minigames/junk_platform/scripts/junk_platform.gd"

## Safe spawn adapter for Junk Platform with built-in bots and 8/10/12+ player capacity.
## Derived from `mods/lobby-bots/junk_platform.gd` in `JamesGZM/machine-party-mod-manager` (GPL-3.0-only).
## Modified on 2026-12-02 for MachineParty Game Mods (`mpgm-bots`, 2-12P capacity), licensed under GPL-3.0-only.

func spawn_players():
	var bot_mod = get_node_or_null("/root/ModLoader/mpgm-bots")
	if bot_mod == null or bot_mod.bots.is_empty() or get_node("/root/GameManager").local_game or not multiplayer.is_server():
		super.spawn_players()
		return

	var presences = get_node("/root/PlayerManager").player_presences
	var roster = bot_mod.seats_for_round(presences)
	var raw_spawn_count: int = player_spawn_position_node.get_child_count() if player_spawn_position_node != null else 0
	if raw_spawn_count <= 0:
		super.spawn_players()
		return
	var spawn_count: int = raw_spawn_count
	player_count = presences.size()
	var occ_idx: int = 0
	for seat in roster.size():
		var id: int = roster[seat]
		if id < 0:
			continue
		var spawn_idx: int = occ_idx % spawn_count
		var spawn: Vector3 = player_spawn_position_node.get_child(spawn_idx).global_position
		if occ_idx >= spawn_count:
			spawn += Vector3(0.45 * float(occ_idx - spawn_count + 1), 0.0, 0.0)
		occ_idx += 1
		var rotation := 180.0 if spawn.z < 0.0 else 0.0
		var actor = player_scene.instantiate()
		players_node.add_child(actor, true)
		actor.network_id = id
		junk_handler.add_spawn_point(id, spawn + Vector3.UP * 20.0)
		actor.set_player_presence.rpc(id)
		actor.setup_rpc.rpc(spawn, rotation)
		_orient_camera(id, rotation, bot_mod.bots.has(id))
		actor.emit_died.connect(_on_player_died)
		actor.event_fallen.connect(_on_player_fallen)
		players[id] = actor
		active_players[id] = actor
		player_scores[id] = 0


func _orient_camera(id: int, rotation: float, is_bot: bool) -> void:
	if rotation == 0.0 or is_bot:
		return
	if id == multiplayer.get_unique_id():
		rotate_camera_rpc(rotation)
	elif multiplayer.has_multiplayer_peer() and multiplayer.get_peers().has(id):
		rotate_camera_rpc.rpc_id(id, rotation)
