extends "res://minigames/knife_at_the_office/components/countdown_handler/countdown_handler.gd"

## Dynamic 4-12P alive indicator extension for KnifeAtTheOffice CountdownHandler.

func _target_count() -> int:
	var pres: int = PlayerManager.player_presences.size() if PlayerManager != null and PlayerManager.player_presences != null else 0
	if pres > 0:
		return clampi(pres, 4, 12)
	var cfg: int = 16
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary:
			cfg = int(meta.get("max_players", 12))
	return clampi(cfg, 4, 12)


func _ready() -> void:
	_extend_alive_indicators()
	super._ready()


func _extend_alive_indicators() -> void:
	var want: int = maxi(_target_count(), 16)
	var have: int = alive_indicator_icons.size()
	if have == 0 or have >= want:
		return
	var src: TextureRect = alive_indicator_icons[0] as TextureRect
	if src == null or src.get_parent() == null:
		return
	var parent: Node = src.get_parent()
	for i in range(have, want):
		var dup: TextureRect = src.duplicate() as TextureRect
		dup.name = "MPGMAliveIndicator%d" % i
		parent.add_child(dup)
		dup.visible = false
		alive_indicator_icons.append(dup)


func setup_alive_indicator(num_of_alive_players: int):
	for i in alive_indicator_icons:
		i.visible = false
	for i in mini(num_of_alive_players, alive_indicator_icons.size()):
		alive_indicator_icons[i].visible = true


@rpc("authority", "call_local", "reliable")
func update_alive_indicator_rpc(num_of_alive_players: int):
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(0.16, false).timeout
	if not is_inside_tree():
		return
	for i in alive_indicator_icons:
		if is_instance_valid(i):
			i.visible = false
	for i in mini(num_of_alive_players, alive_indicator_icons.size()):
		if is_instance_valid(alive_indicator_icons[i]):
			alive_indicator_icons[i].visible = true
	if is_instance_valid(anim_alive_indicator_fader):
		anim_alive_indicator_fader.play("show")
