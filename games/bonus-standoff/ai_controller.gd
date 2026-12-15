extends RefCounted

## Personality-driven 1-phase RPS AI controller for Bonus Standoff v2 (暗槍分紅).
## Balances ACT_GRAB (greedy cash split), ACT_SHOOT (target gold leaders / enemies),
## and ACT_DUCK (bait rival shots for +30G & +1 ammo), with team crossfire support.

const ACT_GRAB := 0
const ACT_SHOOT := 1
const ACT_DUCK := 2

const ARCH_GREEDY := 0
const ARCH_SHOOTER := 1
const ARCH_BAITER := 2

var _brains: Dictionary = {}
var _rng := RandomNumberGenerator.new()


static func _bot_skill(nid: int) -> float:
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var fn = (meta as Dictionary).get("get_skill", null)
			if fn is Callable and (fn as Callable).is_valid():
				return clampf(float((fn as Callable).call(nid)), 0.05, 1.0)
	return 0.55


func reset_match(players: Dictionary, seed_val: int) -> void:
	_brains.clear()
	_rng.seed = int(seed_val) ^ 0xB04A52
	var nids: Array = players.keys()
	nids.sort()
	for raw_nid in nids:
		var nid: int = int(raw_nid)
		_brains[nid] = {
			"archetype": _rng.randi_range(0, 2),
			"commit_at": 1.1,
			"done": false,
		}


func reset_round(round_idx: int, players: Dictionary, seed_val: int) -> void:
	_rng.seed = int(seed_val) + round_idx * 9157 + 211
	var nids: Array = players.keys()
	nids.sort()
	for raw_nid in nids:
		var nid: int = int(raw_nid)
		if not _brains.has(nid):
			_brains[nid] = {"archetype": _rng.randi_range(0, 2)}
		var b: Dictionary = _brains[nid] as Dictionary
		var skill: float = _bot_skill(nid)
		b["commit_at"] = _rng.randf_range(lerpf(1.20, 0.45, skill), lerpf(2.85, 1.45, skill))
		b["done"] = false


func get_archetype(nid: int) -> int:
	if not _brains.has(nid):
		return ARCH_GREEDY
	return int((_brains[nid] as Dictionary).get("archetype", ARCH_GREEDY))


func reset_bot_pick(nid: int, current_elapsed: float = 0.0) -> void:
	if not _brains.has(nid):
		return
	var b: Dictionary = _brains[nid] as Dictionary
	b["done"] = false
	b["commit_at"] = current_elapsed + _rng.randf_range(0.15, 0.45)


func _eligible_targets(nid: int, players: Dictionary, team_active: bool) -> Array:
	var me: Dictionary = players[nid] as Dictionary
	var my_team: int = int(me.get("team_id", 0))
	var out: Array = []
	var keys: Array = players.keys()
	keys.sort()
	for raw_oid in keys:
		var oid: int = int(raw_oid)
		if oid == nid:
			continue
		var op: Dictionary = players[raw_oid] as Dictionary
		if not bool(op.get("alive", true)):
			continue
		if team_active and my_team > 0 and int(op.get("team_id", 0)) == my_team:
			continue
		out.append(oid)
	return out


func compute_choose_decision(
	nid: int,
	round_idx: int,
	phase_elapsed: float,
	players: Dictionary,
	team_active: bool,
	total_rounds: int
) -> Dictionary:
	if not players.has(nid):
		return {}
	var me: Dictionary = players[nid] as Dictionary
	if not bool(me.get("alive", true)) or bool(me.get("locked_in", false)):
		return {}
	if not _brains.has(nid):
		_brains[nid] = {
			"archetype": ARCH_GREEDY,
			"commit_at": 1.0,
			"done": false,
		}
	var b: Dictionary = _brains[nid] as Dictionary
	if bool(b.get("done", false)) or phase_elapsed < float(b.get("commit_at", 1.0)):
		return {}

	var targets: Array = _eligible_targets(nid, players, team_active)
	if targets.is_empty():
		b["done"] = true
		return {"action": ACT_GRAB, "target_nid": 0, "locked_in": true}

	var arch: int = int(b.get("archetype", ARCH_GREEDY))
	var my_gold: int = int(me.get("total_gold", 0))
	var my_ammo: int = int(me.get("ammo", 0))
	var my_team: int = int(me.get("team_id", 0))

	# Score eligible targets (prioritize gold leaders & uncontested team targets)
	var rival_max_ammo: int = 0
	var rival_max_gold: int = 0
	var targeted_by_mate: Dictionary = {}
	if team_active and my_team > 0:
		for raw_oid in players.keys():
			var oid: int = int(raw_oid)
			if oid == nid:
				continue
			var op: Dictionary = players[raw_oid] as Dictionary
			if bool(op.get("alive", true)) and int(op.get("team_id", 0)) == my_team and bool(op.get("locked_in", false)) and int(op.get("action", ACT_GRAB)) == ACT_SHOOT:
				var t: int = int(op.get("aim_target_nid", 0))
				targeted_by_mate[t] = int(targeted_by_mate.get(t, 0)) + 1

	var scored: Array = []
	for raw_tid in targets:
		var tid_nid: int = int(raw_tid)
		var tp: Dictionary = players[tid_nid] as Dictionary
		var t_gold: int = int(tp.get("total_gold", 0))
		var t_ammo: int = int(tp.get("ammo", 0))
		rival_max_ammo = maxi(rival_max_ammo, t_ammo)
		rival_max_gold = maxi(rival_max_gold, t_gold)
		var w: float = float(t_gold) * 0.8 + float(t_ammo) * 18.0
		if team_active and int(targeted_by_mate.get(tid_nid, 0)) == 0:
			w += 34.0
		w += _rng.randf_range(0.0, 32.0)
		scored.append({"nid": tid_nid, "weight": w})

	scored.sort_custom(func(a: Dictionary, b_item: Dictionary) -> bool:
		return float(a["weight"]) > float(b_item["weight"])
	)
	var best_target: int = int((scored[0] as Dictionary)["nid"])

	var w_grab: float = 1.0
	var w_shoot: float = 0.8 if my_ammo > 0 else 0.0
	var w_duck: float = 0.55 if rival_max_ammo > 0 else 0.12

	if arch == ARCH_GREEDY:
		w_grab = 1.65
		w_shoot = 0.55 if my_ammo > 0 else 0.0
		w_duck = 0.30
	elif arch == ARCH_SHOOTER:
		w_grab = 0.75
		w_shoot = 1.55 if my_ammo > 0 else 0.0
		w_duck = 0.45
	else:
		w_grab = 0.85
		w_shoot = 0.75 if my_ammo > 0 else 0.0
		w_duck = 1.25 if rival_max_ammo > 0 else 0.15

	# Baiting makes extra sense when leading gold and rivals hold ammo
	if my_gold >= rival_max_gold + 30 and rival_max_ammo > 0:
		w_duck += 0.65
	# Final rounds: bias slightly toward grabbing or spending last bullets
	if round_idx >= total_rounds - 1:
		w_grab += 0.40
		if my_ammo > 0:
			w_shoot += 0.45
		w_duck *= 0.65

	var total_w: float = w_grab + w_shoot + w_duck
	var roll: float = _rng.randf() * total_w
	var chosen_action: int = ACT_GRAB
	if roll < w_grab:
		chosen_action = ACT_GRAB
	elif roll < w_grab + w_shoot:
		chosen_action = ACT_SHOOT
	else:
		chosen_action = ACT_DUCK

	b["done"] = true
	return {
		"action": chosen_action,
		"target_nid": best_target,
		"locked_in": true,
	}
