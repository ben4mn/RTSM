extends "res://tools/deck_fixture.gd"
## What the line says by itself: what beats their army, once, and what brings a
## Town Center down.

const U := UnitData.UnitType


func run_cases() -> void:
	case_name = "deck_advice"
	map.fog_of_war.reveal_all()
	var advice := SoldierAdvice.new(main, deck)
	_counter_once(advice)
	await _siege(advice)
	await _in_vain(advice)


func _said(advice: SoldierAdvice, answer: Dictionary) -> String:
	deck.say("", 0.0)
	advice.tick(answer)
	return line()


func _counter_once(advice: SoldierAdvice) -> void:
	var warriors: Dictionary = {"type": U.ARCHER, "against": U.INFANTRY, "count": 8}
	var riders: Dictionary = {"type": U.INFANTRY, "against": U.CAVALRY, "count": 6}
	main.ai_controller.difficulty = AIController.Difficulty.HARD
	expect(not "beat them" in _said(advice, warriors), "it helps on Hard")
	main.ai_controller.difficulty = AIController.Difficulty.MEDIUM
	expect(_said(advice, warriors) == SoldierAdvice.counter_line(warriors), "a new main kind: %s" % line())
	warriors["count"] = 9
	expect(not "beat them" in _said(advice, warriors), "the same kind again: %s" % line())
	expect(not "beat them" in _said(advice, riders), "another kind too soon: %s" % line())
	GameManager.game_time += SoldierAdvice.AGAIN_SECONDS
	# A lit card asks where it should stand: nothing talks over that.
	deck.snapshot.get_or_add("build", {})["asks"] = true
	expect(not "beat them" in _said(advice, riders), "it talks over a question: %s" % line())
	deck.snapshot["build"]["asks"] = false
	expect(_said(advice, riders) == SoldierAdvice.counter_line(riders), "another kind later: %s" % line())


func _siege(advice: SoldierAdvice) -> void:
	var town: BuildingBase = main._player_buildings[1].filter(func(each: BuildingBase) -> bool: return each.building_type == BuildingData.BuildingType.TOWN_CENTER)[0]
	var men: Array = []
	for index: int in SoldierAdvice.BESIEGERS:
		var man: UnitBase = spawn_at(U.INFANTRY, 0, free_tile(map.world_to_tile(town.global_position) + Vector2i(-4, 3), index))
		man.command_attack_building(town)
		men.append(man)
	expect(await step_until(func() -> bool: return men.all(func(man: UnitBase) -> bool: return is_instance_valid(man) and man.current_state == UnitBase.State.ATTACKING), 12.0), "they do not attack")
	expect(_said(advice, {}) == SoldierAdvice.siege_line() and "Age III" in line(), "at their Town Center: %s" % line())
	expect(_said(advice, {}) != SoldierAdvice.siege_line(), "it says so twice")
	for man: UnitBase in men:
		man.free()


## Four strike the town in which villagers hide, and its bar hardly moves.
func _in_vain(advice: SoldierAdvice) -> void:
	var town: BuildingBase = main._player_buildings[1].filter(func(each: BuildingBase) -> bool: return each.building_type == BuildingData.BuildingType.TOWN_CENTER)[0]
	var men: Array = []
	for index: int in SoldierAdvice.STRIKERS:
		var man: UnitBase = spawn_at(U.INFANTRY, 0, free_tile(map.world_to_tile(town.global_position) + Vector2i(-4, 3), index))
		man.max_hp = 100000
		man.hp = 100000
		man.command_attack_building(town)
		men.append(man)
	expect(await step_until(func() -> bool: return men.all(func(man: UnitBase) -> bool: return man.current_state == UnitBase.State.ATTACKING), 12.0), "they do not attack")
	var hidden := spawn_at(U.VILLAGER, 1, free_tile(map.world_to_tile(town.global_position) + Vector2i(3, 4), 0))
	hidden.command_garrison(town)
	expect(await step_until(func() -> bool: return Garrison.count(town) > 0, 15.0), "fixture: nobody hides in it")
	advice._inside_told = 0
	town.hp = town.max_hp
	_said(advice, {})
	expect(not "inside shoot" in line(), "it speaks before it can know: %s" % line())
	GameManager.game_time += SoldierAdvice.WATCH_SECONDS
	town.hp = town.max_hp
	deck.say("Something else.")
	advice.tick({})
	expect(line() == "Something else.", "it talks over another line")
	_said(advice, {})
	GameManager.game_time += SoldierAdvice.WATCH_SECONDS
	town.hp = town.max_hp
	expect(_said(advice, {}) == "Villagers inside shoot. Siege comes with Age III.", "they strike in vain: '%s'" % line())
	# It falls: nothing to tell.
	GameManager.game_time += SoldierAdvice.INSIDE_AGAIN_SECONDS
	_said(advice, {})
	GameManager.game_time += SoldierAdvice.WATCH_SECONDS
	town.hp = int(town.max_hp * 0.8)
	expect(not "inside shoot" in _said(advice, {}), "it falls and is told not to: %s" % line())
	# With Siege there, neither.
	var siege: UnitBase = spawn_at(U.SIEGE, 0, free_tile(map.world_to_tile(town.global_position) + Vector2i(-5, 5), 0))
	_said(advice, {})
	GameManager.game_time += SoldierAdvice.WATCH_SECONDS
	expect(not "inside shoot" in _said(advice, {}), "Siege is there: %s" % line())
	siege.free()
	for time: int in 3:
		_said(advice, {})
		GameManager.game_time += SoldierAdvice.INSIDE_AGAIN_SECONDS
		town.hp = town.max_hp
		_said(advice, {})
	expect(advice._inside_told == SoldierAdvice.INSIDE_TIMES, "it is told %d times" % advice._inside_told)
