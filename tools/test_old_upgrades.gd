extends Node
## Loom and Hand Cart are no longer sold. The second age gives every Villager
## Loom's health for free, once, without a word. Saves from before keep what
## they had: bought, in work, or missing.
const STATE = preload("res://scripts/main/solo_match_state.gd")
const VILLAGER: int = UnitData.UnitType.VILLAGER

var failures: Array[String] = []
var main: Node
var _said: PackedStringArray = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _run() -> void:
	get_tree().current_scene = null
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	SoloSave.discard_save("old_upgrades")
	GameManager.selected_map_seed = 101
	GameManager.selected_map_archetype = 0
	GameManager.guided_opening_enabled = false
	get_tree().change_scene_to_file("res://scenes/main/main.tscn")
	await _wait_main()
	_test_not_for_sale()
	_test_free_health()
	await _test_bought_in_an_old_save()
	await _test_old_save_in_the_second_age()
	SoloSave.discard_save("old_upgrades")
	for failure: String in failures:
		push_error("[FAIL] old_upgrades: " + failure)
	if failures.is_empty():
		print("[PASS] old_upgrades: free health with the second age, old saves keep theirs")
	main.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if failures.is_empty() else 1)


func _test_not_for_sale() -> void:
	ResourceManager.initialize_player(0, {"food": 5000, "wood": 5000, "gold": 5000})
	GameManager.complete_research(0, "wheelbarrow")
	for age: int in [1, 3]:
		GameManager.players[0]["age"] = age
		for id: String in ["loom", "hand_cart"]:
			expect(not GameManager.try_start_research(0, main._player_town_center, id), "%s can be bought in age %d" % [id, age])
			expect(main._player_town_center.get_context_actions(0).all(func(action: Dictionary) -> bool: return action["id"] != "research:" + id), "the Town Center offers " + id)
	GameManager.players[0]["age"] = 1
	GameManager.researched_upgrades[0].clear()


func _test_free_health() -> void:
	var base: float = float(UnitData.UNITS[VILLAGER].hp)
	var hurt: UnitBase = _villagers(0)[0]
	hurt.hp = 7.0
	for player: int in 2:
		expect(_villagers(player).all(func(unit: UnitBase) -> bool: return unit.max_hp == base), "fixture: plain Villagers in the first age")
		GameManager.advance_age(player)
		expect(_villagers(player).all(func(unit: UnitBase) -> bool: return unit.max_hp == base + 10.0), "player %d has no tougher Villagers in the second age" % player)
		expect(int(Combat.get_effective_unit_type_stats(VILLAGER, player).hp) == int(base) + 10, "the numbers of a new Villager differ")
	expect(hurt.hp == 17.0, "a hurt Villager gains the ten as well: %.0f" % hurt.hp)
	var recruit: UnitBase = main._spawn_unit(VILLAGER, 0, hurt.global_position + Vector2(20, 0))
	expect(recruit.max_hp == base + 10.0 and recruit.hp == recruit.max_hp, "a new Villager has it from the start")
	GameManager.advance_age(0)
	expect(recruit.max_hp == base + 10.0, "the third age gives nothing more")
	expect(not " ".join(_said).contains("Loom") and not " ".join(_said).to_lower().contains("villager"), "it is told: %s" % _said)


## Bought in the first age, before the second one came.
func _test_bought_in_an_old_save() -> void:
	_back_to_first_age()
	GameManager.complete_research(0, "loom")
	GameManager.add_modifier(0, "villager_hp", 10.0)
	for unit: UnitBase in _villagers(0):
		unit.max_hp += 10.0
	# The rival is still weaving when its second Town Center brings the age.
	var gold: int = ResourceManager.get_resource(1, "gold")
	main._player_buildings[1][0].begin_research("loom", 15.0, {"gold": 50})
	await _reload(func(_data: Dictionary) -> void: pass)
	var health: float = _villagers(0)[0].max_hp
	GameManager.advance_age(0)
	expect(_villagers(0)[0].max_hp == health and GameManager.get_modifier(0, "villager_hp") == 10.0, "who bought it gets it twice")
	GameManager.advance_age(1)
	main._advance_production_queues(20.0)
	expect(GameManager.get_modifier(1, "villager_hp") == 10.0 and ResourceManager.get_resource(1, "gold") == gold + 50, "one in work is paid back and does not count twice")


func _test_old_save_in_the_second_age() -> void:
	GameManager.players[0]["age"] = 3
	main._player_town_center.begin_research("hand_cart", 45.0, {"food": 300, "wood": 200})
	main._player_town_center.research_progress = 40.0
	await _reload(func(data: Dictionary) -> void:
		data.manager.player_modifiers[0].erase("villager_hp")
		(data.manager.researched_upgrades[0] as Array).erase("loom")
		for record: Dictionary in data.actors:
			if record.kind == "unit" and int(record.fields.unit_type) == VILLAGER and int(record.fields.player_owner) == 0:
				record.fields.max_hp = 25.0
				record.fields.hp = 20.0)
	expect(_villagers(0).all(func(unit: UnitBase) -> bool: return unit.max_hp == 35.0 and unit.hp == 30.0), "an old save in a later age stays without it")
	main._advance_production_queues(6.0)
	expect(GameManager.has_research(0, "hand_cart") and is_equal_approx(ResearchEffects.gather_multiplier(0, "gold", null), 1.15), "a Hand Cart in work does not finish")


func _back_to_first_age() -> void:
	for player: int in 2:
		GameManager.players[player]["age"] = 1
		GameManager.player_modifiers[player].erase("villager_hp")
		for unit: UnitBase in _villagers(player):
			unit.max_hp -= 10.0
			unit.hp = unit.max_hp


## Saves, lets `age_it` turn the record into an older one, and resumes it.
func _reload(age_it: Callable) -> void:
	var data: Dictionary = STATE.new().capture(main)
	age_it.call(data)
	expect(STATE.validate(data).is_empty(), "the save is refused: " + STATE.validate(data))
	for slot: String in SoloSave.SLOTS:
		var file: FileAccess = FileAccess.open(slot, FileAccess.WRITE)
		file.store_string(SoloSave._envelope(data, 9))
	SoloSave.reload_save()
	expect(SoloSave.resume_match(), "the save does not resume")
	await _wait_main()
	GameManager.set_paused(false)


func _villagers(player: int) -> Array:
	return main._player_units[player].filter(func(unit: UnitBase) -> bool: return unit is Villager)


func _wait_main() -> void:
	main = null
	while main == null:
		await get_tree().process_frame
		var scene: Node = get_tree().current_scene
		if scene != null and scene.get("_building_placement") != null:
			main = scene
	main.process_mode = Node.PROCESS_MODE_DISABLED
	_said.clear()
	main.hud.notice_router = func(text: String, _action: Callable, _while_it_applies: bool) -> void: _said.append(text)


func expect(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
