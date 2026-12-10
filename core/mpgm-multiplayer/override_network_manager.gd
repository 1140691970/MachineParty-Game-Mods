extends "res://modules/multiplayer/network_manager.gd"

## MPGM Override for network_manager.gd
## Ensures `max_player_count` reflects the configured 2-12P limit before host creation
## and resolves overridden backend scripts (steam_backend.gd / enet_backend.gd).


func _mpgm_desired_capacity() -> int:
	var cap: int = 12
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary and meta.has("max_players"):
			cap = int(meta["max_players"])
	return clampi(cap, 4, 12)


func _mpgm_sync_capacity() -> int:
	var target: int = _mpgm_desired_capacity()
	if "_mp8_cap_locked" in self:
		set("_mp8_cap_locked", false)
	if "_mp8_cap_want" in self:
		set("_mp8_cap_want", target)
	max_player_count = target
	if "active_backend" in self and active_backend != null and "max_players" in active_backend:
		active_backend.max_players = target
	return target


func _mpgm_strip_overtime_version_tag() -> void:
	if Globals == null or not ("game_version" in Globals):
		return
	var gv: String = str(Globals.game_version)
	var idx: int = gv.find("+overtime-")
	if idx >= 0:
		Globals.game_version = gv.substr(0, idx)


func _mpgm_apply_version_tag() -> void:
	if Globals == null or not ("game_version" in Globals):
		return
	var ver: String = "0.0.4"
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary and meta.has("version"):
			var raw_ver: String = str(meta["version"]).strip_edges()
			if not raw_ver.is_empty():
				ver = raw_ver
	var tag: String = "+mpgm-" + ver
	var gv: String = str(Globals.game_version)
	var existing_idx: int = gv.find("+mpgm-")
	if existing_idx >= 0:
		gv = gv.substr(0, existing_idx)
	Globals.game_version = gv + tag


func _mpgm_neutralize_overtime_hooks() -> void:
	if "_mp8_no_topup" in self:
		set("_mp8_no_topup", true)
	var tree := get_tree()
	if tree != null and has_method("_mp8_on_node_added"):
		var cb := Callable(self, "_mp8_on_node_added")
		if tree.node_added.is_connected(cb):
			tree.node_added.disconnect(cb)
	if multiplayer != null:
		if has_method("_mp8_on_raw_peer_connected"):
			var c_cb := Callable(self, "_mp8_on_raw_peer_connected")
			if multiplayer.peer_connected.is_connected(c_cb):
				multiplayer.peer_connected.disconnect(c_cb)
		if has_method("_mp8_on_raw_peer_disconnected"):
			var d_cb := Callable(self, "_mp8_on_raw_peer_disconnected")
			if multiplayer.peer_disconnected.is_connected(d_cb):
				multiplayer.peer_disconnected.disconnect(d_cb)
	var guard := get_node_or_null("MP8LobbySizeGuard")
	if guard != null:
		if guard is Timer:
			(guard as Timer).stop()
		guard.queue_free()


func _ready() -> void:
	super()
	_mpgm_strip_overtime_version_tag()
	_mpgm_apply_version_tag()
	_mpgm_neutralize_overtime_hooks()
	_mpgm_sync_capacity()


func _mp8_on_node_added(_node: Node) -> void:
	pass


func _mp8_extend_lobby(_h) -> void:
	pass


func _mp8_topup(_container: Node) -> void:
	pass


func _mp8_topup_spawn_arrays(_mg: Node) -> void:
	pass


func _mp8_enforce_lobby_size() -> void:
	pass


func _mp8_on_raw_peer_connected(_network_id: int) -> void:
	pass


func _mp8_on_raw_peer_disconnected(_network_id: int) -> void:
	pass


func start_host(player_name: String) -> void:
	_mpgm_sync_capacity()
	super(player_name)


func set_active_backend(backend_script):
	var target_script = backend_script
	if target_script is Script:
		var rpath: String = str((target_script as Script).resource_path)
		if not rpath.is_empty():
			var cached = ResourceLoader.get_cached_ref(rpath)
			if cached is Script:
				target_script = cached
	_mpgm_sync_capacity()
	return await super(target_script)
