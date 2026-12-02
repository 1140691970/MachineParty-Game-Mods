extends Node

## 《装死躲加特林》MPM Core v0.2.0 入口。

const MOD_ID := "play-dead-gatling"
const REG_RES_DIR := "res://mods_play_dead_gatling/"
const DEFAULT_ROUNDS := 1

var _loader = null
var _mod_dir: String = ""
var _slot_id: int = -1
var _packed_scene: PackedScene = null
var _icon_texture: Texture2D = null


static func _pick_loc(cn: String, tw: String, en: String) -> String:
	var low: String = TranslationServer.get_locale().to_lower()
	if low == "zht" or low.contains("tw") or low.contains("hk") or low.contains("hant") or low.contains("mo"):
		return tw
	if low.begins_with("zh") or low == "zhs":
		return cn
	return en


static func _display_name() -> String:
	return _pick_loc("装死躲加特林", "裝死躲加特林", "PLAY DEAD GATLING")


static func _brief_content() -> String:
	return _pick_loc(
		"80m 废墟逃生：[W/S/A/D] 冲刺，红光扫来按住 [Shift/Ctrl/C] 扑倒装死（趴太久会打喷嚏暴露！），[Space/E] 近身飞踹坑队友，[F/右键] 释放尖叫鸡、废机油、搋子钩等恶搞道具，在防爆门闭合前滑铲逃入安全屋！",
		"80m 廢墟逃生：[W/S/A/D] 衝刺，紅光掃來按住 [Shift/Ctrl/C] 撲倒裝死（趴太久會打噴嚏暴露！），[Space/E] 近身飛踹坑隊友，[F/右鍵] 釋放尖叫雞、廢機油、搋子鉤等惡搞道具，在防爆門閉合前滑鏟逃入安全屋！",
		"80m wreckage escape: sprint with [WASD], hold [Shift/Ctrl/C] to play dead under red spotlights (don't hold too long or you'll sneeze!), [Space/E] kick rivals, [F/Right-Click] use chaos gadgets, and slide under the closing blast door!"
	)


static func _controls_data() -> Array:
	return [
		{
			"control_text": _pick_loc("冲刺 [W前 S后 A左 D右]", "衝刺 [W前 S後 A左 D右]", "SPRINT [WASD]"),
			"controller_text": "MOVE",
			"keyboard_icons": ["KeyboardWASD"],
			"controller_icons": ["ControllerAnalog"],
		},
		{
			"control_text": _pick_loc("扑倒装死 / 滑铲 [Shift / C]", "撲倒裝死 / 滑鏟 [Shift / C]", "PLAY DEAD / SLIDE [SHIFT / C]"),
			"controller_text": "CROUCH",
			"keyboard_icons": [],
			"controller_icons": ["ControllerFaceEast"],
		},
		{
			"control_text": _pick_loc("飞踹互坑 [Space / E]", "飛踹互坑 [Space / E]", "SHOVE / KICK [SPACE / E]"),
			"controller_text": "SHOVE",
			"keyboard_icons": [],
			"controller_icons": ["ControllerFaceSouth"],
		},
		{
			"control_text": _pick_loc("恶搞道具 [F / 右键]", "惡搞道具 [F / 右鍵]", "CHAOS GADGET [F / RMB]"),
			"controller_text": "ITEM",
			"keyboard_icons": ["MouseRightButton"],
			"controller_icons": ["ControllerFaceWest"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color("#161922"))
	for y in range(64):
		for x in range(64):
			if x < 3 or x > 60 or y < 3 or y > 60:
				img.set_pixel(x, y, Color("#FF4B33"))
			elif y >= 22 and y <= 34 and abs(x - 32) <= 20:
				img.set_pixel(x, y, Color("#9AA2AE"))
			elif y >= 36 and y <= 56 and abs(x - 32) <= (y - 36) + 3:
				img.set_pixel(x, y, Color("#FF2A1C"))
	_icon_texture = ImageTexture.create_from_image(img)
	return _icon_texture


func _build_packed_scene() -> PackedScene:
	if _packed_scene != null:
		return _packed_scene
	if _loader == null or _mod_dir.is_empty():
		return null
	var official_script: GDScript = _loader.compile(_mod_dir.path_join("official_minigame.gd"))
	var game_script: GDScript = _loader.compile(_mod_dir.path_join("game.gd"))
	if official_script == null or game_script == null:
		return null
	game_script.take_over_path(REG_RES_DIR + "game.gd")

	var root: Node = official_script.new()
	root.name = "PlayDeadGatling"
	var stage: Node3D = game_script.new()
	stage.name = "Stage"
	root.add_child(stage)
	stage.owner = root

	var packed := PackedScene.new()
	var err: int = packed.pack(root)
	root.free()
	if err != OK:
		return null
	_packed_scene = packed
	return _packed_scene


func _mod_init(loader) -> void:
	_loader = loader
	_mod_dir = str(loader.dir_of(MOD_ID)) if loader.has_method("dir_of") else ""
	_register_into_hub(loader)


func _mod_ready(loader) -> void:
	_loader = loader
	if _slot_id <= 0:
		_register_into_hub(loader)


func _register_into_hub(loader) -> void:
	if not Engine.has_meta(&"mpm_core"):
		if loader != null and loader.has_method("note"):
			loader.note("%s: mpm-core unavailable, skip registration" % MOD_ID)
		return
	var core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
	var spec := {
		"mod_id": MOD_ID,
		"category": "race",
		"tags": ["race", "survival", "8p", "12p", "16p"],
		"min_players": 1,
		"max_players": 16,
		"default_rounds": DEFAULT_ROUNDS,
		"display_name": Callable(self, "_display_name"),
		"brief_content": Callable(self, "_brief_content"),
		"controls_data": Callable(self, "_controls_data"),
		"icon_texture": _build_icon(),
		"packed_scene": _build_packed_scene(),
		"admission": {
			"mode_support": "both",
			"min_total_players": 1,
			"allow_local_couch": true,
		},
	}
	var reg_fn = core.get("register_minigame", Callable())
	var res = null
	if reg_fn is Callable and (reg_fn as Callable).is_valid():
		res = (reg_fn as Callable).call(spec, loader)
	else:
		var sdk = core.get("minigame_sdk", null)
		if sdk != null and sdk.has_method("register_minigame"):
			res = sdk.register_minigame(spec, loader)
	if res is Dictionary and bool((res as Dictionary).get("ok", false)):
		_slot_id = int((res as Dictionary).get("slot_id", -1))
		if loader != null and loader.has_method("note"):
			loader.note("%s: registered on slot %d" % [MOD_ID, _slot_id])
		return
	if loader != null and loader.has_method("note"):
		loader.note("%s: mpm-core register_minigame unavailable, skip registration" % MOD_ID)


func _exit_tree() -> void:
	if Engine.has_meta(&"mpm_core"):
		var core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
		var unreg_fn = core.get("unregister_minigame", Callable())
		if unreg_fn is Callable and (unreg_fn as Callable).is_valid():
			(unreg_fn as Callable).call(MOD_ID, _loader)
	_packed_scene = null
	_icon_texture = null
	_loader = null
	_slot_id = -1