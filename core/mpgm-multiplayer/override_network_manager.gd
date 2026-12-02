extends "res://modules/multiplayer/network_manager.gd"

## MPGM Override for network_manager.gd
## Ensures `max_player_count` reflects the configured 2-16P limit and resolves
## overridden backend scripts (steam_backend.gd / enet_backend.gd) when creating backends.


func _mpgm_desired_capacity() -> int:
	var cap: int = 16
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary and meta.has("max_players"):
			cap = int(meta["max_players"])
	return clampi(cap, 4, 16)


func _mpgm_sync_capacity() -> int:
	var target: int = _mpgm_desired_capacity()
	if "_mp8_cap_locked" in self:
		set("_mp8_cap_locked", false)
	if "_mp8_cap_want" in self:
		set("_mp8_cap_want", target)
	max_player_count = target
	return target


func _ready() -> void:
	super()
	_mpgm_sync_capacity()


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
