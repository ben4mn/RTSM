extends "res://tools/deck_fixture.gd"
## A late match with everything on the screen, on every phone and beside every
## notch: cards stay inside the safe area, wide enough for a thumb and apart,
## and none moves when stores, queues, news or the age change.

const U := UnitData.UnitType
const B := BuildingData.BuildingType
## Layout units, and what notches and the home bar take: left, top, right, bottom.
const SCREENS: Array[Array] = [
	[Vector2(648, 508), [0, 0, 0, 34]],
	[Vector2(660, 409), [0, 0, 0, 21]],
	[Vector2(844, 651), [0, 0, 0, 34]],
	[Vector2(728, 409), [0, 0, 0, 0]],
	[Vector2(844, 390), [47, 0, 47, 21]],
	[Vector2(844, 390), [0, 0, 47, 21]],
	[Vector2(932, 430), [59, 0, 59, 21]],
]
const BARS: Array[StringName] = [&"train", &"build", &"upgrades", &"building", &""]

var _buildings: Dictionary[int, BuildingBase] = {}
var _army: Array[Node2D] = []


func run_cases() -> void:
	case_name = "deck_layout"
	GameManager.players[0]["max_population"] = 300
	GameManager.players[0]["population_cap"] = 300
	var offset := Vector2i(-14, -10)
	for kind: int in [B.BARRACKS, B.ARCHERY_RANGE, B.STABLE, B.BLACKSMITH]:
		_buildings[kind] = _building(kind, offset)
		offset.x += 8
	for kind: int in [U.INFANTRY, U.ARCHER, U.CAVALRY]:
		for index: int in 4:
			_army.append(place(kind, 0, tc.global_position + Vector2(200 + index * 20, 200 + kind * 20)))
	(_army[0] as UnitBase).take_damage((_army[0] as UnitBase).max_hp * 0.8)
	await _test_nothing_moves()
	await _test_every_screen()
	await _test_smithy_to_the_end()


## What changes in a match changes words and colours, never a place.
func _test_nothing_moves() -> void:
	for bar: StringName in [&"train", &"build"]:
		deck.open_bar(bar)
		main.deck_orders.refresh()
		var before: Dictionary = _places(bar)
		ResourceManager._player_resources[0] = {"food": 99999, "wood": 0, "gold": 7}
		main.deck_orders.refresh()
		expect(_places(bar) == before, "%s moved with the stores" % bar)
		give(5000)
		var queue := _buildings[B.BARRACKS].get_production_queue() as ProductionQueue
		for index: int in 12:
			queue.enqueue_unit(U.INFANTRY)
		main.deck_orders.refresh()
		expect(_places(bar) == before, "%s moved with a long queue" % bar)
		queue.cancel_all()
	var train: Dictionary = _places(&"train")
	GameManager.advance_age(0)
	main.deck_orders.refresh()
	expect(_places(&"train") == train, "Train moved with the age")


func _test_every_screen() -> void:
	(_buildings[B.BARRACKS].get_production_queue() as ProductionQueue).enqueue_unit(U.INFANTRY)
	for entry: Array in SCREENS:
		var size: Vector2 = entry[0]
		var inset: Array = entry[1]
		var safe := Rect2(inset[0], inset[1], size.x - inset[0] - inset[2], size.y - inset[1] - inset[3])
		for bar: StringName in BARS:
			if bar == &"building":
				map.selection_mgr.select_single(_buildings[B.BARRACKS])
			else:
				map.selection_mgr.select_many(_army)
				deck.close_bar()
				if bar != &"":
					deck.open_bar(bar)
			expect(deck.bar_name == bar, "%s is open, not %s" % [deck.bar_name, bar])
			# The size changes under an open bar, as when a phone is unfolded.
			deck.apply_layout(safe)
			main.deck_orders.refresh()
			_check("%s %s %s" % [size, inset, bar], safe)
	deck.apply_layout(Rect2(Vector2.ZERO, Vector2(screen)))
	map.selection_mgr.deselect_all()


func _check(what: String, safe: Rect2) -> void:
	var seen: Dictionary[StringName, Rect2] = {}
	for panel: DeckPanel in deck._all():
		for id: StringName in panel.cards:
			var each: DeckCard = panel.cards[id]
			if not each.is_visible_in_tree():
				continue
			var place: Rect2 = each.get_global_rect()
			var window: Control = each.get_parent().get_parent() if String(id).begins_with("upgrades:") and id != &"upgrades:age" else null
			if window != null:
				# The last upgrade is cut on purpose: it tells that there is more.
				var part: Rect2 = place.intersection(window.get_global_rect())
				if part.size.x < place.size.x - 0.1:
					continue
			expect(place.size.x >= 47.99 and place.size.y >= 47.99, "%s: %s is too small %s" % [what, id, place.size])
			expect(safe.grow(0.1).encloses(place), "%s: %s leaves the safe area %s" % [what, id, place])
			for other: StringName in seen:
				expect(not seen[other].grow(-0.1).intersects(place.grow(-0.1)), "%s: %s lies on %s" % [what, id, other])
			seen[id] = place
	for id: StringName in [&"town:food", &"town:homes", &"town:age", &"field:pause", &"pad:train", &"pad:build", &"army:all"]:
		expect(seen.has(id), "%s: %s is not on the screen" % [what, id])


## Four places are enough for all of the Smithy: what follows takes the place
## of what is done.
func _test_smithy_to_the_end() -> void:
	GameManager.advance_age(0)
	var smithy: BuildingBase = _buildings[B.BLACKSMITH]
	var wanted: Array = TechData.RESEARCH_DEFS.filter(func(definition: Dictionary) -> bool:
		return definition["building_type"] == B.BLACKSMITH and definition["age_required"] <= GameManager.get_player_age(0) and TechData.is_available_to(definition, GameManager.get_player_civilization(0)))
	map.selection_mgr.select_single(smithy)
	await wait(0.3)
	var done: int = 0
	while done < 20 and card(&"building:up_0").is_visible_in_tree():
		give(2000)
		main.deck_orders.refresh()
		tap(&"building:up_0")
		var research: String = smithy.research_id
		expect(not research.is_empty(), "upgrade %d was not started: %s" % [done, line()])
		if research.is_empty():
			break
		smithy.research_progress = smithy.research_duration - 0.01
		await step_until(func() -> bool: return smithy.research_id.is_empty(), 5.0)
		expect(GameManager.has_research(0, research), "%s is not done" % research)
		done += 1
		main.deck_orders.refresh()
		await wait(0.25)
	expect(done == wanted.size(), "the Smithy gave %d of %d upgrades" % [done, wanted.size()])


# --- Help ---

func _places(bar: StringName) -> Dictionary:
	var places: Dictionary = {}
	for id: StringName in deck.panel(bar).cards:
		places[id] = card(id).get_global_rect()
	for id: StringName in [&"town:food", &"town:homes", &"pad:train", &"army:all", &"field:pause"]:
		places[id] = card(id).get_global_rect()
	return places


func _building(kind: int, offset: Vector2i) -> BuildingBase:
	var home: Vector2i = map.world_to_tile(tc.global_position)
	for y: int in 12:
		for x: int in 10:
			var building: BuildingBase = main._spawn_building(kind, 0, home + offset + Vector2i(x, y))
			if building != null:
				building.complete_instantly()
				return building
	failures.append("no room for a building")
	return null
