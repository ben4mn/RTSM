extends "res://tools/garrison_fixture.gd"
## The match server draws nothing and nobody touches it: it must not build the
## numbers of the buttons five times a second. The match itself runs on.


func boot() -> bool:
	NetworkSession.server_mode = true
	return await super()


func run_cases() -> void:
	case_name = "server_without_deck"
	expect(main.deck_orders == null and main.get_node_or_null("DeckOrders") == null, "the server runs the touch controls")
	var men: int = main._player_units[0].size()
	var barracks: BuildingBase = main._spawn_building(BuildingData.BuildingType.BARRACKS, 0, free_tile(tc_tile() + Vector2i(9, 6)))
	barracks.complete_instantly()
	expect(barracks.get_production_queue().enqueue_unit(UnitData.UnitType.INFANTRY), "a Warrior is not trained")
	await step_until(func() -> bool: return main._player_units[0].size() > men, 60.0)
	expect(main._player_units[0].size() == men + 1, "no Warrior is born on a server without buttons")
	main._handle_escape()
	NetworkSession.server_mode = false
