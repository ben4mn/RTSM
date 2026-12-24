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
