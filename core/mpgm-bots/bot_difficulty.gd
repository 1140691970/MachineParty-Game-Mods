extends RefCounted

## Bot difficulty presets and continuous skill curve (0.0 .. 1.0).
## Configured in the lobby when adding/managing bots; no in-game hotkeys.

const PRESETS: Array[String] = ["easy", "normal", "hard", "nightmare"]

const PRESET_SKILLS: Dictionary = {
	"easy": 0.20,
	"normal": 0.50,
	"hard": 0.80,
	"nightmare": 0.96,
}

const PRESET_LABELS: Dictionary = {
	"easy": {"en": "Easy", "cn": "简单", "tw": "簡單"},
	"normal": {"en": "Normal", "cn": "普通", "tw": "普通"},
	"hard": {"en": "Hard", "cn": "困难", "tw": "困難"},
	"nightmare": {"en": "Nightmare", "cn": "噩梦", "tw": "惡夢"},
}


static func normalize_preset(preset: String) -> String:
	var key := preset.strip_edges().to_lower()
	return key if PRESET_SKILLS.has(key) else "normal"


static func next_preset(current: String) -> String:
	var norm := normalize_preset(current)
	var idx := PRESETS.find(norm)
	if idx < 0:
		return "normal"
	return PRESETS[(idx + 1) % PRESETS.size()]


static func label_for(preset: String, lang: String = "cn") -> String:
	var norm := normalize_preset(preset)
	var entry: Dictionary = PRESET_LABELS.get(norm, PRESET_LABELS["normal"])
	if entry.has(lang):
		return str(entry[lang])
	return str(entry.get("en", "Normal"))


static func skill_for(preset_or_val: Variant, bot_number: int = 0, variance: float = 0.12) -> float:
	var base: float = 0.50
	if preset_or_val is float or preset_or_val is int:
		base = clampf(float(preset_or_val), 0.0, 1.0)
	elif preset_or_val is String:
		var s := str(preset_or_val).strip_edges().to_lower()
		if PRESET_SKILLS.has(s):
			base = float(PRESET_SKILLS[s])
		elif s.is_valid_float():
			base = clampf(s.to_float(), 0.0, 1.0)
	var v: float = clampf(variance, 0.0, 0.35)
	if bot_number > 0 and v > 0.0:
		# Deterministic per-bot offset in [-v, +v] so a lobby of bots has natural variety.
		var h: float = fposmod(sin(float(bot_number) * 12.9898) * 43758.5453, 1.0)
		base += (h * 2.0 - 1.0) * v
	return clampf(base, 0.05, 1.0)


static func build_profile(skill: float) -> Dictionary:
	var s := clampf(skill, 0.0, 1.0)
	return {
		"skill": s,
		"reaction_delay": lerpf(0.55, 0.05, s),
		"accuracy": lerpf(0.65, 0.99, s),
		"mistake_rate": lerpf(0.28, 0.01, s),
		"action_interval": lerpf(0.55, 0.10, s),
		"rhythm_jitter": lerpf(0.35, 0.03, s),
		"awareness_radius": lerpf(5.5, 20.0, s),
		"lookahead_sec": lerpf(0.25, 1.25, s),
		"aggression": lerpf(0.12, 0.92, s),
		"shove_prob": lerpf(0.10, 0.90, s),
		"steal_prob": lerpf(0.05, 0.80, s),
		"aim_jitter_rad": lerpf(0.22, 0.015, s),
	}
