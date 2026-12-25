extends "res://tools/deck_fixture.gd"
## What the player is told and when: a source that runs out, what Siege is for,
## how long an upgrade takes, loot, a row that stays open. And whose building
## it is: the flag, the cloth and the bar.

const B := BuildingData.BuildingType
const T := UnitData.UnitType
const C := CivilizationData.Civilization


func _init() -> void:
	case_name = "words_and_flags"


func run_cases() -> void:
	_flags()
	_dye_and_bars()
	_memory()
	_dry_only_when_it_counts()
	await _siege()
	await _times()
	await _loot()
	await _stays_open()
	_same_stocks()
	await _lines_fit()


func _kingdoms(mine: int, his: int) -> void:
	GameManager.players[0]["civilization"] = mine
	GameManager.players[1]["civilization"] = his


## Each side wears one colour, never the other's, and with different kingdoms
## it is what its men wear.
func _flags() -> void:
	const WORN: Dictionary[int, String] = {C.CROWNLANDS: "blue", C.VERDANT_LEAGUE: "red", C.SUNSTRIDE_CLANS: "green"}
	for mine: int in WORN:
		for his: int in WORN:
			_kingdoms(mine, his)
			var cloths: Array = [OwnerPennant.cloth_of(0), OwnerPennant.cloth_of(1)]
			expect(cloths[0] != cloths[1], "kingdoms %d and %d both fly %s" % [mine, his, cloths[0]])
			if mine != his:
				expect(cloths == [WORN[mine], WORN[his]], "kingdoms %d and %d fly %s" % [mine, his, cloths])
				expect(OwnerPennant.dye_of(0) == 0 and OwnerPennant.dye_of(1) == 0, "paint is dyed although the kingdoms differ")
			for owner: int in 2:
				for age: int in [2, 3]:
					var host := Node2D.new()
					add_child(host)
					var dressing: AgeDressing = AgeDressing.dress(host, B.TOWN_CENTER, owner, Vector2i(4, 4), Vector2.ZERO, age)
					var ground: AgeDressing.Ground = dressing.get_node("Ground")
					expect(AgeDressing.PIECES.has(ground.rim_piece) and AgeDressing.PIECES.has(ground.corner_piece), "no picture for %s" % ground.rim_piece)
					expect(age < 3 or String(ground.rim_piece).ends_with(cloths[owner]), "side %d of %d and %d has the border %s" % [owner, mine, his, ground.rim_piece])
					host.free()


func _dye_and_bars() -> void:
	_kingdoms(C.CROWNLANDS, C.CROWNLANDS)
	expect(OwnerPennant.material_of(0) == null and OwnerPennant.material_of(1) != null, "two French towns have the same roofs")
	var camp: BuildingBase = main._spawn_building(B.RESOURCE_CAMP, 1, Vector2i(40, 40))
	camp.complete_instantly()
	camp._update_sprite_appearance()
	expect((camp.get_node("BuildingSprite") as Sprite2D).material == OwnerPennant.material_of(1), "his roof is not dyed")
	_kingdoms(C.VERDANT_LEAGUE, C.CROWNLANDS)
	camp._update_sprite_appearance()
	expect((camp.get_node("BuildingSprite") as Sprite2D).material == null, "his roof stays dyed")
	expect(camp._ownership_marker.visible and camp._ownership_marker._cloth == "blue", "his Camp flies %s" % camp._ownership_marker._cloth)
	expect(BuildingBase.progress_color(1) == UnitBase.health_color(1, 1.0) and BuildingBase.progress_color(0) != BuildingBase.progress_color(1), "the bar of his building site is as green as yours")


func _memory() -> void:
	var tile := Vector2i(44, 44)
	var at: Vector2 = map.tile_to_world(tile)
	map.fog_memory.remember_building({"id": 987654, "owner": 1, "type": B.HOUSE, "state": BuildingBase.State.ACTIVE, "progress": 1.0, "hp": 10, "x": at.x, "y": at.y, "source_id": 0})
	var record: Dictionary = map.fog_memory.buildings[987654]
	map.fog_memory._draw_building(record)
	map.fog_memory._draw_building(record)
	var flags: Array = record.visual.get_children().filter(func(child: Node) -> bool: return child is OwnerPennant)
	expect(flags.size() == 1 and flags[0]._cloth == OwnerPennant.cloth_of(1), "a building seen before has %d flags" % flags.size())
	record.visual.free()
	map.fog_memory.buildings.erase(987654)


## Wood runs out at the trees: news only with little in store, and not while
## something is decided.
func _dry_only_when_it_counts() -> void:
	main.deck_orders.set_process(false)
	var town: TownOrders = main.deck_orders.handlers[&"town"]
	var hints: EconomyHints = EconomyHints.of(main)
	hints.set_process(false)
	hints.lines = {"food": "", "wood": "Wood is nearly gone. Tap Build, then Camp.", "gold": ""}
	var site: Node2D = map.sacred_site
	for case: Array in [["plenty", 1858, false, false, false], ["a fight", 50, true, false, false], ["the last minute", 50, false, true, false], ["little", 50, false, false, true]]:
		town._dry = {}
		town._warned_at.clear()
		deck.say("", 0.0)
		ResourceManager.add_resource(0, "wood", case[1] - ResourceManager.get_resource(0, "wood"))
		snap()
		deck.snapshot["fighting"] = case[2]
		site.clock_ticking = case[3]
		site.victory_timer = site.victory_hold_time - 30.0 if case[3] else 0.0
		site.owning_player = 0 if case[3] else -1
		town._find_dry()
		expect(line().begins_with("Wood is nearly gone") == case[4], "%s: the line says '%s'" % [case[0], line()])
		expect(town._scarcest() != "wood", "%s: idle people are to go where wood runs out" % case[0])
		# Who taps the stock is answered in any case.
		deck.say("", 0.0)
		town._handle_stock("wood", {"kind": &"tap"})
		expect(line().begins_with("Wood is nearly gone"), "%s: a tap on Wood says '%s'" % [case[0], line()])
	site.clock_ticking = false
	hints.lines["wood"] = ""
	hints.set_process(true)
	main.deck_orders.set_process(true)
	deck.say("", 0.0)


func _siege() -> void:
	var siege: UnitBase = spawn(T.SIEGE, 0, Vector2i(6, 6))
	var foe: UnitBase = spawn(T.INFANTRY, 1, Vector2i(14, 6))
	var house: float = Combat.calculate_building_damage(siege)
	expect(Combat.calculate_unit_damage(siege, foe) * 3.0 < house, "it is said to be weak against men and does %s, to buildings %s" % [Combat.calculate_unit_damage(siege, foe), house])
	remove([foe])
	map.selection_mgr.select_many([siege] as Array[Node2D])
	await frames(2)
	expect("building" in line() and "Weak against men" in line(), "Siege in hand: '%s'" % line())
	map.selection_mgr.deselect_all()
	remove([siege])
	deck.say("", 0.0)


## On the card where there is room, else in the line; the next age in the line.
func _times() -> void:
	give(5000)
	for age: int in [1, 2]:
		GameManager.players[0]["age"] = age
		if age == 2:
			main._spawn_building(B.BLACKSMITH, 0, Vector2i(24, 62)).complete_instantly()
		deck.close_bar()
		deck.open_by_button(&"upgrades", true)
		deck.say("", 0.0)
		main.deck_orders.refresh()
		await frames(2)
		expect("%d s" % TechData.AGE_UP_TIMES[age + 1] in line(), "Age %d: the time of the next age is not said: '%s'" % [age, line()])
	var attack: DeckCard = card(&"upgrades:attack")
	expect(attack.seconds == int(TechData.get_research_time("forging")), "Attack takes %d s" % attack.seconds)
	expect(attack.shows_seconds() or "Each takes" in line(), "nobody says how long Attack takes: '%s'" % line())
	attack.size = Vector2(62, 58)
	expect(attack.shows_seconds(), "a high card hides the time")
	# One card shows its time, another cannot: what is said of each holds for both.
	var bar: UpgradesBar = deck.panel(&"upgrades")
	attack.seconds = 35
	var warriors: DeckCard = card(&"upgrades:armor")
	warriors.seconds = 20
	warriors.size = Vector2(40, 58)
	expect(not warriors.shows_seconds() and "35" in bar.line_text(), "'%s' is not true of Attack" % bar.line_text())
	deck.close_bar()


## Kills within a second are one number, and a new one never lies on the old.
func _loot() -> void:
	var loot: RaidLoot = main.raid_loot
	loot._numbers.clear()
	loot._show({"gold": 60, "food": 81, "wood": 9}, tc.global_position)
	var first: Label = loot._number["label"]
	expect(first.text == "+150 loot", "the number reads %s" % first.text)
	expect(first.global_position.y + first.size.y < tc.global_position.y - UnitData.WORLD_VISUAL_SCALE * 31.0, "it lies on the man below it")
	loot._number["at"] = GameManager.game_time - RaidLoot.ONE_NUMBER_SECONDS - 0.1
	loot._show({"gold": 60}, tc.global_position + Vector2(20, 0))
	expect(not first.visible and loot._number["label"].text == "+60 gold", "two numbers lie on each other")
	# Two places at a time: each keeps its own sum.
	loot._numbers.clear()
	var beside: Vector2 = tc.global_position + Vector2(RaidLoot.ONE_NUMBER_NEAR + 50.0, 0)
	for turn: int in 5:
		loot._show({"gold": 20}, tc.global_position)
		loot._show({"gold": 20}, beside)
	var sums: Array = loot._numbers.map(func(each: Dictionary) -> String: return each["label"].text)
	expect(sums == ["+100 gold", "+100 gold"], "ten kills at two places read %s" % [sums])
	await frames(1)


## Once ever, after a purchase in the open row; not to whoever holds the button.
func _stays_open() -> void:
	give(5000)
	var before: int = GameManager.open_hints_left
	GameManager.open_hints_left = 1
	GameManager.pull_hints_left = 0
	tap(&"pad:train")
	await wait(0.4)
	deck.say("", 0.0)
	tap(&"train:villager")
	expect(line() == "Stays open: tap again for more." and GameManager.open_hints_left == 0, "after the first purchase: '%s'" % line())
	deck.say("", 0.0)
	tap(&"train:villager")
	expect(not line().begins_with("Stays open"), "it is said again")
	deck.close_bar()
	GameManager.open_hints_left = before


## The stocks that turn red are those the line names, also when an order that
## waits already holds what is there.
func _same_stocks() -> void:
	var orders: DeckOrders = main.deck_orders
	var town: TownOrders = orders.handlers[&"town"]
	orders.set_process(false)
	for kind: String in ["food", "wood"]:
		ResourceManager.add_resource(0, kind, (90 if kind == "food" else 0) - ResourceManager.get_resource(0, kind))
	orders.keep_tap(&"train:infantry", "Warrior", {"food": 100})
	town._short_until.clear()
	orders.keep_tap(&"train:archer", "Archer", {"food": 50, "wood": 50})
	expect("after Warrior" in line() and "food" in line() and "wood" in line(), "the second one: '%s'" % line())
	expect(town._short_until.has("food") and town._short_until.has("wood"), "red are %s, the line says '%s'" % [town._short_until.keys(), line()])
	orders._forget(&"train:infantry")
	orders._forget(&"train:archer")
	orders.set_process(true)
	deck.say("", 0.0)


func _lines_fit() -> void:
	for phone: Array in [["Duo", Vector2i(844, 651), Vector4(0, 0, 0, 33)], ["iPhone 17", Vector2i(848, 390), Vector4(60, 0, 60, 20)], ["iPhone 15", Vector2i(846, 390), Vector4(59, 0, 59, 21)]]:
		get_window().size = phone[1]
		await frames(4)
		var view: Vector2 = get_viewport().get_visible_rect().size
		var inset: Vector4 = phone[2]
		main.hud.apply_mobile_layout(view, Rect2(inset.x, inset.y, view.x - inset.x - inset.z, view.y - inset.y - inset.w))
		for bar: StringName in [&"", &"train", &"upgrades"]:
			deck.close_bar()
			if bar != &"":
				deck.open_by_button(bar, true)
			await frames(2)
			var room: float = (deck.geometry["line"] if bar == &"" else deck._bars[bar].line_rect).size.x - ControlDeck.LINE_PADDING * 2.0
			var texts: Array[String] = ["Without Train: a quick pull up on Warriors.", "Stays open: tap again for more.", "Siege breaks buildings. Weak against men.",
				"Siege picked. Tap a building. Weak against men.", "Villager after 2 others: 160 more food"]
			if bar == &"":
				texts.append("18 march there." + ArmyPicker.HELP_PULL)
			elif bar == &"upgrades":
				texts = ["Each takes 20 to 40 s, Age III 25 s"]
			for text: String in texts:
				expect(ControlDeck._width_of(text, ControlDeck.LINE_TEXT_MIN) <= room, "%s, %s: '%s' is cut" % [phone[0], bar, text])
