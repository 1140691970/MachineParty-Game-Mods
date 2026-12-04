extends SceneTree

const MOD_ID := "cut-off-chaos"

var _failed: bool = false


func _expect(cond: bool, label: String) -> void:
	if not cond:
		push_error("FAIL: " + label)
		_failed = true


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var mod_dir: String = (get_script() as Script).resource_path
	if mod_dir.begins_with("res://"):
		mod_dir = ProjectSettings.globalize_path(mod_dir)
	mod_dir = mod_dir.get_base_dir()
	var repo_root: String = mod_dir.get_base_dir().get_base_dir()
	var core_src: String = repo_root.path_join("core/mpm-core")
	var harness_dir: String = repo_root.path_join("sdk/mpm-core/harness")

	var MockLoader := ResourceLoader.load(harness_dir.path_join("mock_loader.gd")) as Script
	var MockGameEnv := ResourceLoader.load(harness_dir.path_join("mock_game_env.gd")) as Script
	_expect(MockLoader != null and MockGameEnv != null, "mpm-core harness scripts loaded")
	if MockLoader == null or MockGameEnv == null:
		quit(1)
		return

	MockGameEnv.setup_viewport(self, Vector2i(1280, 720))
	var loader = MockLoader.new(core_src)
	loader.set_mod_dir("mpm-core", core_src, "0.2.0")
	loader.set_mod_dir(MOD_ID, mod_dir, "0.0.2")

	var core_script: GDScript = loader.compile(core_src.path_join("main.gd"))
	var core: Node = core_script.new() as Node
	root.add_child(core)
	core.call("_mod_init", loader)
	core.call("_mod_ready", loader)

	var mod_script: GDScript = loader.compile(mod_dir.path_join("main.gd"))
	var mod_node: Node = mod_script.new() as Node
	root.add_child(mod_node)
	mod_node.call("_mod_init", loader)
	mod_node.call("_mod_ready", loader)

	var slot_id: int = int(mod_node.call("get_slot_id"))
	_expect(slot_id >= 1000, "registered slot_id >= 1000")
	mod_node.free()
	core.free()
	loader.clear()
	MockGameEnv.cleanup_uids([
		harness_dir.path_join("mock_loader.gd"),
		harness_dir.path_join("mock_game_env.gd"),
		(get_script() as Script).resource_path,
	])
	quit(1 if _failed else 0)
