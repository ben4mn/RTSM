extends "res://tools/deck_fixture.gd"
## A held Train, Build or Age button: its bar is there while it is held.

const U := UnitData.UnitType
const B := BuildingData.BuildingType
const TRAIN := &"pad:train"
const WARRIOR := &"train:infantry"

var _barracks: BuildingBase


func _init() -> void:
	rich = true


func run_cases() -> void:
	case_name = "deck_hold_bar"
	map.fog_of_war.reveal_all()
	_barracks = _building(B.BARRACKS)
	await step(0.5)
	await _tap_opens_and_closes()
	await _two_thumbs()
	await _fast_thumbs()
	await _held_and_nothing_bought()
	await _slide_and_lift()
	await _slide_and_rest()
	await _other_hand_goes_on()
	await _lit_tower()
	await _opened_by_something_else()
	await _holds_off()
	await _the_hint()
	await _age_button()
	await _stays_until_he_closes_it()


func _building(kind: int) -> BuildingBase:
	for y: int in 8:
		for x: int in 8:
			var building: BuildingBase = main._spawn_building(kind, 0, tc_tile() + Vector2i(x - 9, y + 6))
			if building != null:
				building.complete_instantly()
				return building
	return null


func _queued() -> int:
	return _barracks.get_production_queue().get_queue_size()


func _reset() -> void:
	deck.close_bar()
	while _queued() > 0:
		main._on_cancel_queue_requested(_barracks, 0)
	deck.undo.clear()
	main.deck_orders.refresh()
	await wait(0.45)


func _tap_opens_and_closes() -> void:
	touch(0, center(TRAIN), true)
	expect(deck.bar_name == &"train", "the bar waits for the finger to lift")
	touch(0, center(TRAIN), false)
	await wait(0.1)
	expect(deck.bar_name == &"train", "a quick tap does not keep the bar")
	tap(TRAIN)
	expect(deck.bar_name == &"", "a second tap does not close the bar")


func _two_thumbs() -> void:
	await _reset()
	touch(0, center(TRAIN), true)
	await wait(0.12)
	tap(WARRIOR, 1)
	expect(_queued() == 1, "a card tapped 0.12 s after its button went down is deaf")
	await wait(0.1)
	tap(WARRIOR, 1)
	await wait(0.1)
	expect(_queued() == 2 and deck.bar_name == &"train", "two taps beside the thumb: %d" % _queued())
	touch(0, center(TRAIN), false)
	expect(deck.bar_name == &"", "the bar stays when the thumb lifts")


## The whole thing in less than the time of a tap.
func _fast_thumbs() -> void:
	await _reset()
	touch(0, center(TRAIN), true)
	await wait(0.05)
	touch(1, center(WARRIOR), true)
	await wait(0.05)
	touch(1, center(WARRIOR), false)
	touch(0, center(TRAIN), false)
	expect(_queued() == 1 and deck.bar_name == &"", "bought %d, the bar is %s" % [_queued(), deck.bar_name])
	# The button lifts before the card does: that was a tap on the button.
	await _reset()
	touch(0, center(TRAIN), true)
	await wait(0.05)
	touch(1, center(WARRIOR), true)
	touch(0, center(TRAIN), false)
	await wait(0.05)
	touch(1, center(WARRIOR), false)
	await frames(3)
	expect(_queued() == 1 and deck.bar_name == &"train", "after a quick tap on Train the bar is %s, bought %d" % [deck.bar_name, _queued()])


func _held_and_nothing_bought() -> void:
	await _reset()
	await hold(TRAIN, 0.4)
	expect(deck.bar_name == &"" and _queued() == 0, "a held button leaves its bar open")
	deck.open_by_button(&"train", false)
	await hold(TRAIN, 0.4)
	expect(deck.bar_name == &"", "a bar that was open stays after a hold")


func _slide_to(id: StringName) -> void:
	var from: Vector2 = center(TRAIN)
	touch(0, from, true)
	for part: int in 6:
		move(0, from.lerp(center(id), part / 6.0), from.lerp(center(id), (part + 1) / 6.0))
		await get_tree().process_frame


func _slide_and_lift() -> void:
	await _reset()
	await _slide_to(WARRIOR)
	expect(card(WARRIOR).is_lent() and _queued() == 0, "the card under the sliding finger is not lit")
	touch(0, center(WARRIOR), false)
	expect(_queued() == 1 and deck.bar_name == &"", "lifting on a card: bought %d, bar %s" % [_queued(), deck.bar_name])
	await _reset()
	await _slide_to(WARRIOR)
	var ground: Vector2 = open_ground()
	move(0, center(WARRIOR), ground)
	expect(not card(WARRIOR).is_held(), "the light stays behind")
	await wait(0.3)
	touch(0, ground, false)
	expect(_queued() == 0 and deck.bar_name == &"", "lifting on the map: bought %d, bar %s" % [_queued(), deck.bar_name])


func _slide_and_rest() -> void:
	await _reset()
	await _slide_to(WARRIOR)
	await wait(0.4 + 0.28 + 0.15)
	expect(_queued() == 2, "resting on a card bought %d, not 2" % _queued())
	touch(0, center(WARRIOR), false)
	expect(_queued() == 2 and deck.bar_name == &"", "lifting after that bought one more")


## The button lifts while the other thumb still holds Warrior.
func _other_hand_goes_on() -> void:
	await _reset()
	touch(0, center(TRAIN), true)
	await wait(0.05)
	touch(1, center(WARRIOR), true)
	await wait(0.5)
	touch(0, center(TRAIN), false)
	await wait(0.4)
	expect(deck.bar_name == &"train" and _queued() >= 2, "a held card is cut off with %d" % _queued())
	touch(1, center(WARRIOR), false)
	await frames(3)
	expect(deck.bar_name == &"", "the bar stays when the last finger lifts")


## A Tower waits for its place on the map, whatever the first thumb does.
func _lit_tower() -> void:
	await _reset()
	GameManager.players[0]["age"] = 2
	main.deck_orders.refresh()
	touch(0, center(&"pad:build"), true)
	await wait(0.1)
	tap(&"build:watch_tower", 1)
	await wait(0.3)
	touch(0, center(&"pad:build"), false)
	await wait(0.7)
	expect((deck.panel(&"build") as DeckBar).alone == &"build:watch_tower", "the lifting thumb puts the Tower away")
	tap_at(open_ground())
	await frames(3)
	expect(deck.bar_name == &"", "the row of a button that has lifted stays after the Tower has its place")


func _opened_by_something_else() -> void:
	await _reset()
	deck.open_bar(&"build")
	await wait(0.2)
	tap(&"pad:build")
	expect(deck.bar_name == &"build", "a tap on Build closes the bar that has just opened by itself")
	tap(&"pad:build")
	expect(deck.bar_name == &"", "the next tap does not close it")


func _holds_off() -> void:
	await _reset()
	GameManager.hold_shortcuts_enabled = false
	touch(0, center(TRAIN), true)
	expect(deck.bar_name == &"", "without holds the bar opens on the way down")
	await wait(0.4)
	touch(0, center(TRAIN), false)
	expect(deck.bar_name == &"train", "without holds a slow tap does not open the bar")
	GameManager.hold_shortcuts_enabled = true


func _the_hint() -> void:
	# A match in which nobody has held the button yet.
	(deck.get("_hold") as BarHold).set("_closed", 0)
	GameManager.hold_hints_left = 2
	for turn: int in 3:
		await _reset()
		expect(not line().begins_with("Hold Train"), "the hint comes after %d" % turn)
		tap(TRAIN)
		await wait(0.25)
		tap(WARRIOR)
		await wait(0.1)
		tap(TRAIN)
	expect(line().begins_with("Hold Train"), "no hint after the third time: %s" % line())
	expect(GameManager.hold_hints_left == 1, "the hint is not counted")


func _age_button() -> void:
	await _reset()
	await hold(&"town:age", 0.4)
	expect(deck.bar_name == &"", "the age button keeps its bar after a hold")
	touch(0, center(&"town:age"), true)
	expect(deck.bar_name == &"upgrades", "the age button waits for the lift")
	touch(0, center(&"town:age"), false)
	expect(deck.bar_name == &"upgrades", "a quick tap on the age button")


## No row goes by itself: not with time, a look around, a pick or an order. Its
## own button closes it and says so.
func _stays_until_he_closes_it() -> void:
	var man: UnitBase = spawn(U.INFANTRY, 0, Vector2i(5, 3))
	for bar: StringName in [&"build", &"upgrades", &"train"]:
		await _reset()
		map.selection_mgr.deselect_all()
		give(5000)
		var opener: DeckCard = card(deck.opener_of(bar))
		var word: String = opener.shown_caption()
		deck.open_by_button(bar, false)
		await wait(0.3)
		expect(opener.shown_caption() == "Close", "the button of %s says %s" % [bar, opener.shown_caption()])
		if bar == &"build":
			tap(&"build:farm")
		await wait(9.0 if bar == &"build" else 1.0)
		var ground: Vector2 = open_ground()
		await drag(ground, ground + Vector2(60, 0))
		touch(0, ground + Vector2(60, 0), false)
		tap(&"pad:look")
		tap(&"army:all")
		await wait(0.5)
		expect(deck.bar_name == bar and man.is_selected, "%s goes when he looks around or picks" % bar)
		for turn: int in 2:
			var order: int = man.get_command_generation()
			tap_at(open_ground() + Vector2(turn * 45, 0))
			await frames(2)
			expect(man.get_command_generation() > order and deck.bar_name == bar, "after order %d %s is '%s'" % [turn, bar, deck.bar_name])
			await wait(0.8)
			tap(&"army:all")
			await wait(0.4)
		tap(&"pad:back")
		expect(not man.is_selected and deck.bar_name == bar, "X closes %s" % bar)
		tap(deck.opener_of(bar))
		expect(deck.bar_name == &"" and opener.shown_caption() == word, "its button leaves %s open and says %s" % [bar, opener.shown_caption()])
	remove([man])
	await _reset()
