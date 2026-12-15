extends RefCounted

## Pre-allocated FX pool for Bonus Standoff (暗槍分紅) using mpm-core.create_fx_pool()
## when available, managing standoff aim lasers, muzzle flashes, live tracers,
## blank smoke puffs, blood bursts, gold-bar payout streams, and flash lights.
## Zero runtime allocations (new / instantiate / queue_free) after setup().

const AIM_LASER_POOL_SIZE := 12
const MUZZLE_FLASH_POOL_SIZE := 8
const SPARK_POOL_SIZE := 8
const TRACER_POOL_SIZE := 8
const SMOKE_PUFF_POOL_SIZE := 8
const BLOOD_BURST_POOL_SIZE := 6
const GOLD_SPARK_POOL_SIZE := 8
const FLASH_LIGHT_POOL_SIZE := 2
const SHELL_POOL_SIZE := 12

var _initialized: bool = false
var _core_pool = null
var _warmup_frames: int = 0
var _warmup_nodes: Array = []

var _aim_lasers: Array = []
var _danger_ring: MeshInstance3D = null
var _danger_ring_mat: StandardMaterial3D = null

var _muzzle_flashes: Array = []
var _impact_sparks: Array = []
var _tracers: Array = []
var _smoke_puffs: Array = []
var _blood_bursts: Array = []
var _gold_sparks: Array = []
var _flash_lights: Array = []
var _shell_casings: Array = []

var _muzzle_cursor: int = 0
var _spark_cursor: int = 0
var _tracer_cursor: int = 0
var _smoke_cursor: int = 0
var _blood_cursor: int = 0
var _gold_cursor: int = 0
var _flash_cursor: int = 0
var _shell_cursor: int = 0

var _elapsed: float = 0.0


func _create_mpm_fx_pool():
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary:
			var mod_node = (core as Dictionary).get("node", null)
			if mod_node != null and mod_node.has_method("create_fx_pool"):
				return mod_node.call("create_fx_pool")
	return null


func _make_unshaded_mat(col: Color, energy: float = 2.6) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = Color(col.r, col.g, col.b, 1.0)
	mat.emission_energy_multiplier = energy
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


func setup(parent: Node3D, max_players: int = AIM_LASER_POOL_SIZE) -> void:
	if parent == null:
		return
	if _initialized:
		if not _aim_lasers.is_empty() and is_instance_valid((_aim_lasers[0] as Dictionary).get("node", null)):
			return
		clear_all()

	_core_pool = _create_mpm_fx_pool()
	var laser_cap: int = maxi(AIM_LASER_POOL_SIZE, max_players)
	var combat_cap: int = maxi(MUZZLE_FLASH_POOL_SIZE, max_players)
	var spark_cap: int = maxi(SPARK_POOL_SIZE, max_players)
	var tracer_cap: int = maxi(TRACER_POOL_SIZE, max_players)
	var smoke_cap: int = maxi(SMOKE_PUFF_POOL_SIZE, max_players)
	var blood_cap: int = maxi(BLOOD_BURST_POOL_SIZE, max_players)
	var gold_cap: int = maxi(GOLD_SPARK_POOL_SIZE, max_players)
	var shell_cap: int = maxi(SHELL_POOL_SIZE, max_players)

	if _core_pool != null and _core_pool.has_method("register_pool"):
		_core_pool.call("register_pool", "bs_fx_markers", parent, func() -> Node3D:
			var marker := Node3D.new()
			marker.name = "BSPooledMarker"
			return marker
		, 2)

	var laser_mesh := BoxMesh.new()
	laser_mesh.size = Vector3(1.0, 1.0, 1.0)

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.028
	dot_mesh.height = 0.056
	dot_mesh.radial_segments = 8
	dot_mesh.rings = 5

	for li in range(laser_cap):
		var mat: StandardMaterial3D = _make_unshaded_mat(Color(1.0, 0.25, 0.20, 0.85), 2.4)
		var l_root := Node3D.new()
		l_root.name = "AimLaser_%d" % li
		l_root.visible = false
		parent.add_child(l_root)

		var beam := MeshInstance3D.new()
		beam.name = "Beam"
		beam.mesh = laser_mesh
		beam.material_override = mat
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l_root.add_child(beam)

		var dot := MeshInstance3D.new()
		dot.name = "Dot"
		dot.mesh = dot_mesh
		dot.material_override = mat
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l_root.add_child(dot)

		_aim_lasers.append({
			"node": l_root,
			"beam": beam,
			"dot": dot,
			"mat": mat,
		})

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.56
	ring_mesh.outer_radius = 0.70
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 6
	_danger_ring_mat = _make_unshaded_mat(Color(1.0, 0.16, 0.14, 0.92), 3.0)
	_danger_ring = MeshInstance3D.new()
	_danger_ring.name = "LocalDangerRing"
	_danger_ring.mesh = ring_mesh
	_danger_ring.scale = Vector3(1.0, 0.14, 1.0)
	_danger_ring.material_override = _danger_ring_mat
	_danger_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_danger_ring.visible = false
	parent.add_child(_danger_ring)

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.052
	flash_mesh.height = 0.095
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 5

	for mi in range(combat_cap):
		var mat: StandardMaterial3D = _make_unshaded_mat(Color(1.0, 0.88, 0.50, 0.90), 2.4)
		var node := MeshInstance3D.new()
		node.name = "MuzzleFlash_%d" % mi
		node.mesh = flash_mesh
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visible = false
		parent.add_child(node)
		_muzzle_flashes.append({"node": node, "mat": mat, "timer": 0.0, "duration": 0.11, "owner_nid": -1})

	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.042
	spark_mesh.height = 0.080
	spark_mesh.radial_segments = 8
	spark_mesh.rings = 5

	for si_sp in range(spark_cap):
		var sp_mat: StandardMaterial3D = _make_unshaded_mat(Color(1.0, 0.62, 0.20, 0.88), 1.8)
		var sp_node := MeshInstance3D.new()
		sp_node.name = "ImpactSpark_%d" % si_sp
		sp_node.mesh = spark_mesh
		sp_node.material_override = sp_mat
		sp_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp_node.visible = false
		parent.add_child(sp_node)
		_impact_sparks.append({"node": sp_node, "mat": sp_mat, "timer": 0.0, "duration": 0.16})

	var tracer_mesh := BoxMesh.new()
	tracer_mesh.size = Vector3(0.018, 0.018, 1.0)
	for ti in range(tracer_cap):
		var mat: StandardMaterial3D = _make_unshaded_mat(Color(1.0, 0.86, 0.42, 0.92), 2.8)
		var t_root := Node3D.new()
		t_root.name = "LiveTracer_%d" % ti
		t_root.visible = false
		parent.add_child(t_root)
		var seg := MeshInstance3D.new()
		seg.mesh = tracer_mesh
		seg.material_override = mat
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t_root.add_child(seg)
		_tracers.append({"node": t_root, "seg": seg, "mat": mat, "timer": 0.0, "duration": 0.16})

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.058
	puff_mesh.height = 0.105
	puff_mesh.radial_segments = 8
	puff_mesh.rings = 5
	for si in range(smoke_cap):
		var s_root := Node3D.new()
		s_root.name = "BlankSmoke_%d" % si
		s_root.visible = false
		parent.add_child(s_root)
		var s_mat: StandardMaterial3D = _make_unshaded_mat(Color(0.46, 0.48, 0.50, 0.52), 0.10)
		var puffs: Array = []
		var dirs: Array = []
		for pi in range(3):
			var p := MeshInstance3D.new()
			p.mesh = puff_mesh
			p.material_override = s_mat
			p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			s_root.add_child(p)
			puffs.append(p)
			dirs.append(Vector3((float(pi) - 1.0) * 0.45, 0.65 + float(pi) * 0.25, 0.35).normalized())
		_smoke_puffs.append({"node": s_root, "mat": s_mat, "parts": puffs, "dirs": dirs, "timer": 0.0, "duration": 0.42})

	var blood_mesh := BoxMesh.new()
	blood_mesh.size = Vector3(0.016, 0.016, 0.048)
	var blood_vecs: Array = [
		Vector3(0.85, 0.42, 0.32),
		Vector3(-0.72, 0.58, 0.44),
		Vector3(0.28, 0.88, -0.45),
		Vector3(-0.48, 0.35, -0.78),
		Vector3(0.64, -0.12, -0.58),
		Vector3(-0.88, 0.18, -0.16),
		Vector3(0.14, 0.92, 0.62),
	]
	for bi in range(blood_cap):
		var b_root := Node3D.new()
		b_root.name = "BloodBurst_%d" % bi
		b_root.visible = false
		parent.add_child(b_root)
		var b_mat := StandardMaterial3D.new()
		b_mat.albedo_color = Color(0.58, 0.08, 0.06, 0.90)
		b_mat.roughness = 0.38
		b_mat.emission_enabled = true
		b_mat.emission = Color(0.75, 0.18, 0.06)
		b_mat.emission_energy_multiplier = 0.45
		b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var drops: Array = []
		var bdirs: Array = []
		for di in range(blood_vecs.size()):
			var drop := MeshInstance3D.new()
			drop.mesh = blood_mesh
			drop.material_override = b_mat
			drop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var bv: Vector3 = (blood_vecs[di] as Vector3).normalized() * (0.65 + float(di % 3) * 0.28)
			b_root.add_child(drop)
			drop.look_at_from_position(Vector3.ZERO, bv, Vector3.UP)
			drops.append(drop)
			bdirs.append(bv)
		_blood_bursts.append({"node": b_root, "mat": b_mat, "parts": drops, "dirs": bdirs, "timer": 0.0, "duration": 0.52})

	var gold_mesh := BoxMesh.new()
	gold_mesh.size = Vector3(0.13, 0.048, 0.068)
	for gi in range(gold_cap):
		var g_mat := StandardMaterial3D.new()
		g_mat.albedo_color = Color(0.96, 0.78, 0.22)
		g_mat.metallic = 0.88
		g_mat.roughness = 0.24
		g_mat.emission_enabled = true
		g_mat.emission = Color(0.85, 0.62, 0.12)
		g_mat.emission_energy_multiplier = 0.35
		var g_node := MeshInstance3D.new()
		g_node.name = "GoldFly_%d" % gi
		g_node.mesh = gold_mesh
		g_node.material_override = g_mat
		g_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g_node.visible = false
		parent.add_child(g_node)
		_gold_sparks.append({
			"node": g_node,
			"mat": g_mat,
			"from": Vector3.ZERO,
			"to": Vector3.ZERO,
			"timer": 0.0,
			"duration": 0.65,
		})

	for fli in range(FLASH_LIGHT_POOL_SIZE):
		var lgt := OmniLight3D.new()
		lgt.name = "GunFlashLight_%d" % fli
		lgt.light_color = Color(1.0, 0.72, 0.30)
		lgt.light_energy = 0.0
		lgt.omni_range = 6.5
		lgt.shadow_enabled = false
		lgt.visible = false
		parent.add_child(lgt)
		_flash_lights.append({"node": lgt, "timer": 0.0, "duration": 0.20, "peak": 7.0})

	var shell_mesh := CylinderMesh.new()
	shell_mesh.top_radius = 0.011
	shell_mesh.bottom_radius = 0.011
	shell_mesh.height = 0.036
	shell_mesh.radial_segments = 8
	var shell_mat := StandardMaterial3D.new()
	shell_mat.albedo_color = Color(0.95, 0.78, 0.28)
	shell_mat.metallic = 0.85
	shell_mat.roughness = 0.26
	shell_mat.emission_enabled = true
	shell_mat.emission = Color(0.75, 0.52, 0.14)
	shell_mat.emission_energy_multiplier = 0.45
	for shi in range(shell_cap):
		var sh_node := MeshInstance3D.new()
		sh_node.name = "BrassShell_%d" % shi
		sh_node.mesh = shell_mesh
		sh_node.material_override = shell_mat
		sh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sh_node.visible = false
		parent.add_child(sh_node)
		_shell_casings.append({
			"node": sh_node,
			"vel": Vector3.ZERO,
			"timer": 0.0,
			"duration": 0.58,
		})

	_initialized = true


func warmup_in_frustum(focus_pos: Vector3) -> void:
	if not _initialized:
		return
	_warmup_nodes.clear()
	_warmup_frames = 2
	var wp: Vector3 = focus_pos + Vector3(0.0, 1.0, 0.0)
	for arr in [_aim_lasers, _muzzle_flashes, _impact_sparks, _tracers, _smoke_puffs, _blood_bursts, _gold_sparks]:
		if (arr as Array).is_empty():
			continue
		var item: Dictionary = (arr as Array)[0] as Dictionary
		var n := item.get("node", null) as Node3D
		if n != null and is_instance_valid(n):
			n.position = wp
			n.scale = Vector3(0.001, 0.001, 0.001)
			n.visible = true
			_warmup_nodes.append(n)


func update_aim_lasers(beams: Array, show_danger_ring: bool, danger_pos: Vector3, active_count: int = -1) -> void:
	if not _initialized:
		return
	var beam_count: int = beams.size() if active_count < 0 else mini(active_count, beams.size())
	for i in range(_aim_lasers.size()):
		var entry: Dictionary = _aim_lasers[i] as Dictionary
		var l_root := entry["node"] as Node3D
		if l_root == null or not is_instance_valid(l_root):
			continue
		if i >= beam_count:
			if not (_warmup_frames > 0 and i == 0):
				l_root.visible = false
			continue
		var spec: Dictionary = beams[i] as Dictionary
		var p_from: Vector3 = spec.get("from", Vector3.ZERO) as Vector3
		var p_to: Vector3 = spec.get("to", Vector3.FORWARD) as Vector3
		var col: Color = spec.get("color", Color(1.0, 0.25, 0.20, 0.85)) as Color
		var thick: float = float(spec.get("thickness", 0.022))
		var energy: float = float(spec.get("energy", 2.4))

		var diff: Vector3 = p_to - p_from
		var dist: float = diff.length()
		if dist < 0.05:
			l_root.visible = false
			continue

		l_root.position = Vector3.ZERO
		l_root.scale = Vector3.ONE
		l_root.visible = true
		var beam := entry["beam"] as MeshInstance3D
		var dot := entry["dot"] as MeshInstance3D
		var mat := entry["mat"] as StandardMaterial3D
		if mat != null:
			mat.albedo_color = col
			mat.emission = Color(col.r, col.g, col.b, 1.0)
			mat.emission_energy_multiplier = energy
		if beam != null:
			beam.position = (p_from + p_to) * 0.5
			beam.look_at(p_to, Vector3.UP if absf(diff.normalized().y) < 0.95 else Vector3.RIGHT)
			beam.scale = Vector3(thick, thick, dist)
		if dot != null:
			dot.position = p_to
			var d_scale: float = clampf(thick * 38.0, 0.65, 1.75)
			dot.scale = Vector3(d_scale, d_scale, d_scale)

	if _danger_ring != null and is_instance_valid(_danger_ring):
		if show_danger_ring:
			_danger_ring.visible = true
			_danger_ring.position = danger_pos + Vector3(0.0, 0.05, 0.0)
			var pulse: float = 1.0 + 0.07 * sin(_elapsed * 14.0)
			_danger_ring.scale = Vector3(pulse, 0.14, pulse)
		else:
			_danger_ring.visible = false


func _spawn_flash(pos: Vector3, col: Color, peak: float, dur: float) -> void:
	if _flash_lights.is_empty():
		return
	var entry: Dictionary = _flash_lights[_flash_cursor % _flash_lights.size()] as Dictionary
	_flash_cursor += 1
	var lgt := entry["node"] as OmniLight3D
	if lgt != null and is_instance_valid(lgt):
		lgt.position = pos
		lgt.light_color = col
		lgt.light_energy = peak
		lgt.visible = true
	entry["peak"] = peak
	entry["duration"] = dur
	entry["timer"] = dur


func cancel_muzzle_flash_for(owner_nid: int) -> void:
	for raw_mf in _muzzle_flashes:
		var mf: Dictionary = raw_mf as Dictionary
		if int(mf.get("owner_nid", -1)) == owner_nid:
			mf["timer"] = 0.0
			mf["owner_nid"] = -1
			var node := mf.get("node", null) as Node3D
			if node != null and is_instance_valid(node):
				node.visible = false


func trigger_live_shot(from_pos: Vector3, to_pos: Vector3, owner_nid: int = -1) -> void:
	if not _initialized:
		return
	if not _muzzle_flashes.is_empty():
		var mf: Dictionary = _muzzle_flashes[_muzzle_cursor % _muzzle_flashes.size()] as Dictionary
		_muzzle_cursor += 1
		var node := mf["node"] as Node3D
		if node != null and is_instance_valid(node):
			node.position = from_pos
			node.scale = Vector3.ONE
			node.visible = true
		mf["timer"] = float(mf["duration"])
		mf["owner_nid"] = owner_nid

	if not _tracers.is_empty():
		var tr: Dictionary = _tracers[_tracer_cursor % _tracers.size()] as Dictionary
		_tracer_cursor += 1
		var t_root := tr["node"] as Node3D
		var seg := tr["seg"] as MeshInstance3D
		var diff: Vector3 = to_pos - from_pos
		var dist: float = maxf(0.1, diff.length())
		if t_root != null and is_instance_valid(t_root):
			t_root.scale = Vector3.ONE
			t_root.position = (from_pos + to_pos) * 0.5
			t_root.look_at(to_pos, Vector3.UP if absf(diff.normalized().y) < 0.95 else Vector3.RIGHT)
			t_root.visible = true
		if seg != null and is_instance_valid(seg):
			seg.scale = Vector3(1.0, 1.0, dist)
		tr["timer"] = float(tr["duration"])

	_spawn_flash(from_pos, Color(1.0, 0.78, 0.30), 7.5, 0.18)


func trigger_blank_click(from_pos: Vector3) -> void:
	if not _initialized or _smoke_puffs.is_empty():
		return
	var sp: Dictionary = _smoke_puffs[_smoke_cursor % _smoke_puffs.size()] as Dictionary
	_smoke_cursor += 1
	var node := sp["node"] as Node3D
	if node != null and is_instance_valid(node):
		node.position = from_pos
		node.scale = Vector3.ONE
		node.visible = true
	sp["timer"] = float(sp["duration"])


func trigger_blood_hit(hit_pos: Vector3) -> void:
	if not _initialized or _blood_bursts.is_empty():
		return
	var bb: Dictionary = _blood_bursts[_blood_cursor % _blood_bursts.size()] as Dictionary
	_blood_cursor += 1
	var node := bb["node"] as Node3D
	if node != null and is_instance_valid(node):
		node.position = hit_pos
		node.scale = Vector3.ONE
		node.visible = true
	bb["timer"] = float(bb["duration"])


func trigger_gold_payout(from_pos: Vector3, to_pos: Vector3) -> void:
	if not _initialized or _gold_sparks.is_empty():
		return
	var gs: Dictionary = _gold_sparks[_gold_cursor % _gold_sparks.size()] as Dictionary
	_gold_cursor += 1
	var launch_from: Vector3 = from_pos.lerp(to_pos, 0.28)
	gs["from"] = launch_from
	gs["to"] = to_pos
	gs["timer"] = float(gs["duration"])
	var node := gs["node"] as Node3D
	if node != null and is_instance_valid(node):
		node.position = launch_from
		node.scale = Vector3.ONE
		node.visible = true


func trigger_clash_spark(hit_pos: Vector3) -> void:
	if not _initialized:
		return
	if not _impact_sparks.is_empty():
		var sp: Dictionary = _impact_sparks[_spark_cursor % _impact_sparks.size()] as Dictionary
		_spark_cursor += 1
		var sp_node := sp["node"] as Node3D
		if sp_node != null and is_instance_valid(sp_node):
			sp_node.position = hit_pos
			sp_node.scale = Vector3(0.75, 0.75, 0.75)
			sp_node.visible = true
		sp["timer"] = float(sp["duration"])
	_spawn_flash(hit_pos, Color(1.0, 0.62, 0.22), 5.0, 0.16)


func trigger_shell_eject(origin_pos: Vector3, right_dir: Vector3) -> void:
	if not _initialized or _shell_casings.is_empty():
		return
	var entry: Dictionary = _shell_casings[_shell_cursor % _shell_casings.size()] as Dictionary
	var idx: int = _shell_cursor
	_shell_cursor += 1
	var node := entry["node"] as Node3D
	if node != null and is_instance_valid(node):
		node.position = origin_pos
		node.rotation = Vector3(float(idx % 3) * 0.6, float(idx % 5) * 0.4, 0.3)
		node.scale = Vector3.ONE
		node.visible = true
	var r_norm: Vector3 = right_dir.normalized() if right_dir.length_squared() > 0.001 else Vector3.RIGHT
	var spread: float = (float(idx % 3) - 1.0) * 0.22
	entry["vel"] = r_norm * (1.35 + spread) + Vector3(0.0, 2.25 + absf(spread), 0.0)
	entry["timer"] = float(entry["duration"])


func _tick_burst_pool(arr: Array, dt: float, expand_dist: float) -> void:
	for raw in arr:
		var entry: Dictionary = raw as Dictionary
		var t: float = float(entry["timer"])
		var n := entry["node"] as Node3D
		if t <= 0.0:
			if n != null and is_instance_valid(n) and n.visible:
				n.visible = false
			continue
		t = maxf(0.0, t - dt)
		entry["timer"] = t
		var dur: float = maxf(0.01, float(entry["duration"]))
		var frac: float = 1.0 - (t / dur)
		var mat := entry["mat"] as StandardMaterial3D
		if mat != null:
			mat.albedo_color.a = clampf((t / dur) * 1.15, 0.0, 1.0)
		var parts: Array = entry["parts"] as Array
		var dirs: Array = entry["dirs"] as Array
		for i in range(parts.size()):
			var pn := parts[i] as Node3D
			var d: Vector3 = dirs[i] as Vector3
			if pn != null and is_instance_valid(pn):
				pn.position = d * (0.06 + frac * expand_dist)
				var sc: float = lerpf(0.95, 0.20, frac)
				pn.scale = Vector3(sc, sc, sc)
		if t <= 0.0 and n != null and is_instance_valid(n):
			n.visible = false


func tick(dt: float) -> void:
	if not _initialized:
		return
	_elapsed += dt
	if _warmup_frames > 0:
		_warmup_frames -= 1
		if _warmup_frames > 0:
			return
		for raw_wn in _warmup_nodes:
			var wn := raw_wn as Node3D
			if wn != null and is_instance_valid(wn):
				wn.position = Vector3.ZERO
				wn.scale = Vector3.ONE
				wn.visible = false
		_warmup_nodes.clear()

	for arr_flash in [_muzzle_flashes, _impact_sparks]:
		var base_sc: float = 0.65 if arr_flash == _muzzle_flashes else 0.75
		for raw in arr_flash:
			var mf: Dictionary = raw as Dictionary
			var t: float = float(mf["timer"])
			var n := mf["node"] as Node3D
			if t <= 0.0:
				if n != null and is_instance_valid(n) and n.visible:
					n.visible = false
				continue
			t = maxf(0.0, t - dt)
			mf["timer"] = t
			var alpha: float = t / maxf(0.01, float(mf["duration"]))
			var mat := mf["mat"] as StandardMaterial3D
			if mat != null:
				mat.albedo_color.a = alpha
			if n != null and is_instance_valid(n):
				var sc: float = base_sc + (1.0 - alpha) * 1.1
				n.scale = Vector3(sc, sc, sc)
				if t <= 0.0:
					n.visible = false

	for raw in _tracers:
		var tr: Dictionary = raw as Dictionary
		var t: float = float(tr["timer"])
		var n := tr["node"] as Node3D
		if t <= 0.0:
			if n != null and is_instance_valid(n) and n.visible:
				n.visible = false
			continue
		t = maxf(0.0, t - dt)
		tr["timer"] = t
		var alpha: float = t / maxf(0.01, float(tr["duration"]))
		var mat := tr["mat"] as StandardMaterial3D
		if mat != null:
			mat.albedo_color.a = alpha
		if t <= 0.0 and n != null and is_instance_valid(n):
			n.visible = false

	_tick_burst_pool(_smoke_puffs, dt, 0.65)
	_tick_burst_pool(_blood_bursts, dt, 0.85)

	for raw in _gold_sparks:
		var gs: Dictionary = raw as Dictionary
		var t: float = float(gs["timer"])
		var n := gs["node"] as Node3D
		if t <= 0.0:
			if n != null and is_instance_valid(n) and n.visible:
				n.visible = false
			continue
		t = maxf(0.0, t - dt)
		gs["timer"] = t
		var dur: float = maxf(0.01, float(gs["duration"]))
		var frac: float = 1.0 - (t / dur)
		if n != null and is_instance_valid(n):
			var arc_y: float = sin(frac * PI) * 0.65
			n.position = (gs["from"] as Vector3).lerp(gs["to"] as Vector3, frac) + Vector3(0.0, arc_y, 0.0)
			n.rotation.y += dt * 9.0
			if t <= 0.0:
				n.visible = false

	for raw in _flash_lights:
		var fl: Dictionary = raw as Dictionary
		var t: float = float(fl["timer"])
		var lgt := fl["node"] as OmniLight3D
		if t <= 0.0:
			if lgt != null and is_instance_valid(lgt) and lgt.visible:
				lgt.light_energy = 0.0
				lgt.visible = false
			continue
		t = maxf(0.0, t - dt)
		fl["timer"] = t
		if lgt != null and is_instance_valid(lgt):
			lgt.light_energy = float(fl["peak"]) * (t / maxf(0.01, float(fl["duration"])))
			if t <= 0.0:
				lgt.visible = false

	for raw_sh in _shell_casings:
		var sh: Dictionary = raw_sh as Dictionary
		var t_sh: float = float(sh["timer"])
		var sh_n := sh["node"] as Node3D
		if t_sh <= 0.0:
			if sh_n != null and is_instance_valid(sh_n) and sh_n.visible:
				sh_n.visible = false
			continue
		t_sh = maxf(0.0, t_sh - dt)
		sh["timer"] = t_sh
		var v: Vector3 = (sh["vel"] as Vector3) + Vector3(0.0, -9.2 * dt, 0.0)
		sh["vel"] = v
		if sh_n != null and is_instance_valid(sh_n):
			sh_n.position += v * dt
			sh_n.rotation.x += dt * 16.0
			sh_n.rotation.z += dt * 12.0
			var sh_sc: float = clampf(t_sh / maxf(0.01, float(sh["duration"])) * 1.4, 0.2, 1.0)
			sh_n.scale = Vector3(sh_sc, sh_sc, sh_sc)
			if t_sh <= 0.0 or sh_n.position.y < 0.08:
				sh_n.visible = false


func clear_all() -> void:
	for arr in [_aim_lasers, _muzzle_flashes, _impact_sparks, _tracers, _smoke_puffs, _blood_bursts, _gold_sparks, _flash_lights, _shell_casings]:
		for item in arr:
			var n := (item as Dictionary).get("node", null) as Node
			if n != null and is_instance_valid(n):
				n.queue_free()
		arr.clear()
	if _danger_ring != null and is_instance_valid(_danger_ring):
		_danger_ring.queue_free()
	_danger_ring = null
	_danger_ring_mat = null
	if _core_pool != null and _core_pool.has_method("clear"):
		_core_pool.call("clear")
	_core_pool = null
	_warmup_frames = 0
	_warmup_nodes.clear()
	_initialized = false
