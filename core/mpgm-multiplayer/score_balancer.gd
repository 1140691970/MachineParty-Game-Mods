extends RefCounted

## MPGM Fair N-Player Score Balancer (2-12P)
## Keeps 2-4P identical to official vanilla scoring (while clamping any negative
## values to >= 0), matches MachineParty-Overtime full-resolution 0..N-1 ranking
## for 5-8P, and applies a smooth 0..8 curve for 9-12P.


static func sanitize_scores_dict(raw_scores: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in raw_scores.keys():
		out[key] = maxi(0, int(raw_scores[key]))
	return out


static func max_base_for_count(player_count: int) -> int:
	if player_count <= 4:
		return maxi(1, player_count - 1)
	if player_count <= 8:
		return player_count - 1
	return 8


static func ranked_score_0based(rank_from_bottom: int, total_players: int) -> int:
	if total_players <= 1:
		return 0
	var idx: int = clampi(rank_from_bottom, 0, total_players - 1)
	if total_players <= 8:
		return idx
	var cap: int = max_base_for_count(total_players)
	if idx == total_players - 1:
		return cap
	return mini(cap - 1, roundi(float(idx) / float(total_players - 1) * float(cap)))


static func ranked_score_1based(rank_1_to_n: int, total_players: int) -> int:
	if total_players <= 1:
		return 1
	var r: int = clampi(rank_1_to_n, 1, total_players)
	if total_players <= 4:
		return maxi(1, total_players - r + 1)
	return 1 + ranked_score_0based(total_players - r, total_players)


static func team_score_0based(team_rank_from_bottom: int, total_teams: int, total_players: int = -1) -> int:
	if total_teams <= 1:
		return 0
	var idx: int = clampi(team_rank_from_bottom, 0, total_teams - 1)
	if total_players > 4:
		var target_cap: int = max_base_for_count(total_players)
		if idx == 0:
			return 0
		if idx == total_teams - 1:
			return target_cap
		return clampi(roundi(float(idx) / float(total_teams - 1) * float(target_cap)), 1, maxi(1, target_cap - 1))
	if total_teams <= 4:
		return idx
	return ranked_score_0based(idx, total_teams)


static func cap_with_bonus(base_score: int, bonus: int, total_players: int) -> int:
	var hard_cap: int = max_base_for_count(total_players) + 1
	return mini(hard_cap, maxi(0, base_score + bonus))


static func scale_scores_dict(raw_scores: Dictionary, factor: float, max_cap: int = -1) -> Dictionary:
	var out: Dictionary = {}
	for key in raw_scores.keys():
		var val: int = maxi(0, int(raw_scores[key]))
		if val <= 0 or factor <= 0.0:
			out[key] = 0
		else:
			var scaled: int = maxi(1, roundi(float(val) * factor))
			if max_cap > 0:
				scaled = mini(max_cap, scaled)
			out[key] = scaled
	return out


static func normalize_scores_dict(raw_scores: Dictionary, total_players: int = -1, allow_bonus: bool = true) -> Dictionary:
	var clean: Dictionary = sanitize_scores_dict(raw_scores)
	var n: int = total_players if total_players > 0 else clean.size()
	if n <= 4 or clean.is_empty():
		return clean

	var cap: int = max_base_for_count(n) + (1 if allow_bonus else 0)
	var max_raw: int = 0
	var unique_pos: Array[int] = []
	for key in clean.keys():
		var val: int = int(clean[key])
		if val > max_raw:
			max_raw = val
		if val > 0 and not unique_pos.has(val):
			unique_pos.append(val)

	if max_raw <= cap:
		return clean

	unique_pos.sort()
	var mapped_by_raw: Dictionary = {}
	if unique_pos.size() == 1:
		mapped_by_raw[unique_pos[0]] = mini(max_raw, cap)
	else:
		var last_idx: int = unique_pos.size() - 1
		for u_idx in range(unique_pos.size()):
			var raw_v: int = unique_pos[u_idx]
			if u_idx == last_idx:
				mapped_by_raw[raw_v] = cap
			else:
				mapped_by_raw[raw_v] = clampi(roundi(float(raw_v) / float(max_raw) * float(cap)), 1, cap - 1)

	var out: Dictionary = {}
	for key in clean.keys():
		var val: int = int(clean[key])
		if val <= 0:
			out[key] = 0
		else:
			out[key] = int(mapped_by_raw.get(val, 0))
	return out
