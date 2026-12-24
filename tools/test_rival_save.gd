extends "res://tools/rival_fixture.gd"
## A solo checkpoint taken while the rival's army gathers and a raid is being
## answered comes back with both; an older save without them still loads.

const CODEC: GDScript = preload("res://scripts/main/solo_match_state.gd")


func run_cases() -> void:
	case_name = "rival_save"
	take_over(AIController.Difficulty.MEDIUM, 400.0)
	var army: Array[UnitBase] = rival_units([UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY, UnitData.UnitType.CAVALRY])
	ai._muster.begin(army, map.tile_to_world(tc_tile()), null)
	ai._raid_answer.raid_started = 390.0
	ai._raid_answer.answered = false
	ai._shrine.units = rival_units([UnitData.UnitType.INFANTRY, UnitData.UnitType.INFANTRY])
	await step(1.0)
	var stage: Vector2 = ai._muster.stage
	var data: Dictionary = bytes_to_var(var_to_bytes(CODEC.new().capture(main)))
	expect(CODEC.validate(data) == "", "checkpoint validates (%s)" % CODEC.validate(data))
	main.free()
	await get_tree().process_frame
	SoloSave._pending_restore = data.duplicate(true)
	expect(await boot(), "the checkpoint loads")
	take_over(main.ai_controller.difficulty, main.ai_controller._game_time)
	expect(ai._muster.is_gathering() and ai._muster.stage.is_equal_approx(stage) and ai._get_attack_wave_survivors().size() == 4, "the army is still gathering at the same place")
	expect(is_equal_approx(ai._raid_answer.raid_started, 390.0) and not ai._raid_answer.answered, "the raid is still waiting for its answer")
	expect(ai._shrine.units.size() == 2 and ai._shrine.units.all(func(unit: Variant) -> bool: return unit in main._player_units[1]), "the shrine squad is the restored soldiers")
	await drive(ai._check_attack_or_defend, func() -> bool: return not horns.is_empty(), 120.0)
	expect(horns.size() == 1, "and it sets off with its horn")
	var workers: Array = ai._get_villagers()
	expect(not workers.is_empty() and await raid_is_noticed(workers[0]), "a hit on a villager from the save is still a raid")
	main.free()
	await get_tree().process_frame
	data.ext.erase("rival")
	SoloSave._pending_restore = data
	expect(CODEC.validate(data) == "" and await boot(), "a save from before this exists still loads")
	take_over(main.ai_controller.difficulty, main.ai_controller._game_time)
	expect(not ai._muster.is_gathering() and ai._shrine.units.is_empty(), "with fresh helpers")
	await drive(ai._check_attack_or_defend, func() -> bool: return ai._muster.is_gathering() or not ai._attack_in_progress, 120.0)
	expect(ai._muster.is_gathering() or not ai._attack_in_progress, "and its half-gathered army is not stuck")
