extends "res://tools/deck_fixture.gd"
## The Sacred Site from first look to victory: the clock counts for whoever
## stands in the ring, the chip always says whose it is and what the clock
## does, and a tap on the chip looks there and nothing else.

const T := UnitData.UnitType

var _site: Node2D
var _ours: UnitBase
var _theirs: UnitBase


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_sacred"
	_site = map.sacred_site
	_site.process_mode = Node.PROCESS_MODE_DISABLED
	main.set_process(false)
	await _test_look()
	await _test_send()
	_test_ring()
	_test_clock()
	await _test_news()
	await _test_empty_ring()
	_test_wake()
	await _test_early_news()
	_test_control()
	_test_chip_size()


## One tap, one look: no order, no new pick, and the fog stays.
func _test_look() -> void:
	_site.owning_player = 1
	main.deck_orders.refresh()
	expect(not card(&"field:sacred").is_visible_in_tree(), "the chip is there before the site matters")
	_site.victory_wake_time = GameManager.game_time + 40.0
	_site.owning_player = 1
	_site.state = _site.SiteState.CAPTURED
	main.deck_orders.refresh()
	var men: Array[Node2D] = [place(T.INFANTRY, 0, tc.global_position + Vector2(60, 110))]
	map.selection_mgr.select_many(men)
	await wait(0.3)
	var orders: Array[int] = [0]
	map.selection_mgr.order_given.connect(func(_order: TapRules.Order, _target: Node2D) -> void: orders[0] += 1)
	var fog: Array = map.fog_of_war.fog_grid.duplicate(true)
	expect(not map.fog_of_war.is_explored(_site.tile_position), "the site must start behind the fog here")
	for turn: int in 2:
		tap(&"field:sacred")
		expect((main.deck_orders.handlers[&"pad"] as PadOrders).look.focus().distance_to(_site.global_position) < 0.1, "the chip does not look at the site")
	expect(map.selection_mgr.selected == men and orders[0] == 0 and men[0].current_state == UnitBase.State.IDLE, "the chip gave an order or changed the pick")
	expect(map.fog_of_war.fog_grid == fog, "the chip lifted the fog")
	expect(line() == "Tap the site to send them", "with soldiers picked it says '%s'" % line())
	remove(men)


## Look, tap the site, and the army stands in the ring. The minimap does it too.
func _test_send() -> void:
	map.fog_of_war.reveal_all()
	var men: Array[Node2D] = []
	for index: int in 5:
		men.append(place(T.INFANTRY if index < 3 else T.ARCHER, 0, tc.global_position + Vector2(60 + index * 26, 110)))
	for on_minimap: bool in [false, true]:
		await look_at_place(tc.global_position)
		for unit: UnitBase in men:
			unit.command_stop()
		tap(&"army:all")
		await wait(0.2)
		if on_minimap:
			var map_panel := deck.panel(&"minimap") as FieldMinimap
			await drag_card(&"army:all", (deck.geometry["minimap"] as Rect2).position + map_panel.spot_of(_site.global_position))
		else:
			tap(&"field:sacred")
			await frames(2)
			tap_at(screen_of(_site.global_position))
		for unit: UnitBase in men:
			expect(unit.attack_move and unit.move_target.distance_to(_site.global_position) <= _site.get_capture_radius_world(), "minimap %s: a soldier is sent outside the ring" % on_minimap)
	remove(men)


func _test_ring() -> void:
	_site.owning_player = -1
	_site.state = _site.SiteState.NEUTRAL
	_ours = place(T.INFANTRY, 0, _site.global_position)
	_theirs = place(T.INFANTRY, 1, _site.global_position + Vector2(500, 0))
	for unit: UnitBase in get_tree().get_nodes_in_group("units"):
		unit.set_process(false)
	var radius: float = _site.get_capture_radius_world()
	_ours.position = _site.global_position + Vector2(radius, 0)
	expect(_site._count_nearby_players()[0] == 1, "a soldier on the edge of the ring does not count")
	_ours.position.x += 0.01
	expect(_site._count_nearby_players()[0] == 0, "a soldier outside the ring counts")


## The victory clock, from both sides, and what the chip says to it.
func _test_clock() -> void:
	_site.victory_wake_time = 0.0
	_stand(true, false)
	_pass(0.2)
	_says("Taking", _left(0.0))
	_pass(30.0)
	_says("Yours", _left(0.0))
	_pass(12.0)
	_says("Yours", _left(12.0), 12.0)
	var gold: int = ResourceManager.get_resource(0, "gold")
	_stand(false, false)
	_pass(5.0)
	_says("Empty", _left(7.0), 7.0)
	expect(SacredChip.sentence(_site.get_status(), 0).begins_with("Nobody guards it"), "a tap does not say that nobody guards it")
	expect(ResourceManager.get_resource(0, "gold") == gold + 10, "an owned site without a guard must go on paying")
	_stand(true, false)
	_pass(0.2)
	_says("Yours", _left(7.2), 7.2)
	_stand(true, true)
	_pass(0.5)
	_pass(1.0)
	_says("Fight", _left(7.2), 7.2)
	_stand(true, false)
	_pass(0.2)
	_pass(0.2)
	_pass(5.0)
	_says("Yours", _left(12.2), 12.2)
	# They take it over and start with a clock of their own.
	_stand(true, true)
	_pass(0.2)
	_stand(false, true)
	_pass(0.2)
	_pass(30.0)
	_pass(30.0)
	_says("Theirs", _left(0.0), 0.0)
	_pass(2.0)
	_says("Theirs", _left(2.0), 2.0)
	_stand(true, false)
	_pass(0.5)
	_says("Taking", _left(1.5), 1.5)
	_stand(false, false)
	_pass(1.0)
	_says("Theirs", _left(0.5), 0.5)
	_stand(true, false)
	_pass(30.0)
	_says("Free", _left(0.0), 0.0)
	# The last minute is loud, and it never says 0:00 too early.
	for owner: int in [0, 1]:
		_site.owning_player = owner
		_site.state = _site.SiteState.CAPTURED
		_site.capture_progress = 1.0
		_site.victory_timer = _site.victory_hold_time - 59.75
		_stand(owner == 0, owner == 1)
		_pass(0.01)
		_says("Yours" if owner == 0 else "Theirs", "1:00")
		expect(card(&"field:sacred").look == (DeckCard.Look.GOLD if owner == 0 else DeckCard.Look.ALARM), "the last minute of %d looks like any other" % owner)
		_pass(59.5)
		_says("Yours" if owner == 0 else "Theirs", "0:01")


## News about the site is gone the moment it is no longer true.
func _test_news() -> void:
	_site.victory_wake_time = 0.0
	_site.victory_timer = 0.0
	_site.owning_player = -1
	_site.state = _site.SiteState.NEUTRAL
	_site.capture_progress = 0.0
	main.deck_orders.handlers[&"field"].tick()  # It has heard that the site is awake.
	(main.deck_orders.handlers[&"field"] as FieldOrders).notices = NoticeRules.new()
	_stand(true, false)
	_pass(0.2)
	_pass(30.0)
	expect(await _told("You hold the Sacred Site"), "nobody says that you took it: %s" % [notices()])
	_pass(3.0)  # The clock moves on under the news.
	_stand(true, true)
	_pass(0.5)
	expect(await _told("", "hold"), "you hold it, says the row, while they fight for it: %s" % [notices()])
	_stand(false, true)
	_pass(0.5)
	_pass(30.0)
	_pass(30.0)
	expect(await _told("They hold the Sacred Site", "You"), "nobody says that they took it: %s" % [notices()])
	_pass(_site.victory_hold_time - 59.5)
	_pass(1.0)
	expect(await _told("They win in a minute", "They hold"), "nobody warns of the last minute: %s" % [notices()])
	_stand(true, true)
	_pass(0.5)
	expect(await _told("", "win"), "the warning outlives the clock: %s" % [notices()])


## Waits a moment until the row shows `text` and nothing with `gone` in it.
func _told(text: String, gone: String = "-") -> bool:
	for turn: int in 20:
		main.deck_orders.handlers[&"field"].tick()
		main.deck_orders.refresh()
		await wait(0.1)
		var row: Array[String] = notices()
		if (text.is_empty() or row.any(func(one: String) -> bool: return one.get_slice(" / ", 0) == text)) and not row.any(func(one: String) -> bool: return gone in one):
			return true
	return false


## It is yours, and the army walks one step out of the ring: the clock runs back, and the
## row says so (veteran 5:01).
func _test_empty_ring() -> void:
	_site.owning_player = 0
	_site.state = _site.SiteState.CAPTURED
	_site.capture_progress = 1.0
	_site.victory_timer = 30.0
	_stand(true, false)
	_pass(1.0)
	expect(await _told("", "Nobody"), "with a man in the ring it says that nobody is there: %s" % [notices()])
	_stand(false, false)
	_pass(0.2)
	expect(_site.get_status()["phase"] == "unguarded", "fixture: the ring is %s" % _site.get_status()["phase"])
	main.deck_orders.handlers[&"field"].tick()
	expect(not notices().any(func(one: String) -> bool: return "Nobody" in one), "it cries at the first step out of the ring")
	_pass(1.5)
	expect(await _told("Nobody is in the ring. Its clock runs back"), "nobody says that the clock runs back: %s" % [notices()])
	# Back at the start nothing runs back.
	_site.victory_timer = 0.0
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	field.notices = NoticeRules.new()
	var told: float = field._empty_told
	for turn: int in 3:
		_pass(21.0)
		expect(await _told("", "Nobody") and field._empty_told == told, "with an empty clock it says that it runs back: %s" % [notices()])


## Before it wakes nobody wins by it, whoever stands there.
func _test_wake() -> void:
	_site.victory_wake_time = GameManager.game_time + 482.6
	_site.victory_timer = 0.0
	for owner: int in [0, 1]:
		_site.owning_player = owner
		for state: int in [_site.SiteState.CAPTURED, _site.SiteState.CONTESTED, _site.SiteState.CAPTURING]:
			_site.state = state
			expect(SacredChip.describe(_site.get_status()).is_empty(), "a chip for a sleeping site")
	_site.victory_wake_time = GameManager.game_time + 42.6
	for owner: int in [0, 1]:
		_site.owning_player = owner
		_says("Opens", "0:43")
	expect(SacredChip.sentence(_site.get_status(), 0).contains("0:43"), "a tap does not say when it opens")


## Taken shortly before it opens: the news says so, and claims no clock.
func _test_early_news() -> void:
	var field: FieldOrders = main.deck_orders.handlers[&"field"]
	for owner: int in [0, 1]:
		_site.victory_wake_time = GameManager.game_time + 26.0
		_site.owning_player = owner
		_site.state = _site.SiteState.CAPTURED
		_site.capture_progress = 1.0
		field.notices = NoticeRules.new()
		main._on_sacred_site_captured(owner)
		expect(await _told("You took the Sacred Site" if owner == 0 else "They took the Sacred Site"), "nobody says who took it: %s" % [notices()])
		expect(notices().any(func(one: String) -> bool: return one.ends_with(" / It is not open yet")), "it does not say that it is closed: %s" % [notices()])
		expect(not notices().any(func(one: String) -> bool: return "win" in one or "hold" in one), "a clock runs before it opens: %s" % [notices()])
		_site.victory_wake_time = GameManager.game_time
		main._refresh_sacred_site_status()
		expect(await _told("", "not open"), "it is open, and the news says no: %s" % [notices()])


## In a Control match the site scores without a guard.
func _test_control() -> void:
	_site.configure_match_mode(SkirmishData.MatchMode.QUICK_CONTROL)
	_site.victory_wake_time = 0.0
	_site.owning_player = 0
	_site.state = _site.SiteState.CAPTURED
	_site.capture_progress = 1.0
	_stand(false, false)
	var before: float = _site.get_status()["remaining"]
	_pass(10.0)
	expect(is_equal_approx(_site.get_status()["remaining"], before - 10.0), "Control does not score without a guard")
	_says("Yours", SacredChip.clock(before - 10.0))
	_site.configure_match_mode(SkirmishData.MatchMode.STANDARD)


func _test_chip_size() -> void:
	for size: Vector2 in [Vector2(667, 375), Vector2(844, 390), Vector2(648, 508), Vector2(594, 368)]:
		deck.apply_layout(Rect2(Vector2.ZERO, size))
		var chip: DeckCard = card(&"field:sacred")
		var rect: Rect2 = chip.get_global_rect()
		expect(rect.size.x >= 47.9 and rect.size.y >= 47.9 and Rect2(Vector2.ZERO, size).encloses(rect), "%s: the chip is %s" % [size, rect])
		for other: Dictionary in deck.describe():
			expect(other["id"] == "field:sacred" or not card(other["id"]).get_global_rect().grow(-0.6).intersects(rect), "%s: %s lies on the chip" % [size, other["id"]])
		for note: String in ["Empty", "Enemy", "Losing", "Wakes"]:
			expect(DeckCard.FACE.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, DeckCard.TEXT_MIN).x * 0.8 <= rect.size.x - 37.0, "%s: '%s' is cut: %s in %s" % [size, note, DeckCard.FACE.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, DeckCard.TEXT_MIN).x, rect.size.x - 37.0])


# --- Helpers ---

func _stand(ours: bool, theirs: bool) -> void:
	_ours.position = _site.global_position + Vector2(0 if ours else 500, 0)
	_theirs.position = _site.global_position + Vector2(10 if theirs else 500, 0)
	_site.set("_census_cooldown", 0.0)


func _pass(seconds: float) -> void:
	_site._process(seconds)


## The clock after the site was held for `held` seconds.
func _left(held: float) -> String:
	return SacredChip.clock(_site.victory_hold_time - held)


func _says(note: String, time: String, held: float = -1.0) -> void:
	var facts: Dictionary = SacredChip.describe(_site.get_status())
	expect(facts["note"] == note and facts["caption"] == time, "%s: the chip should say %s %s, not %s %s" % [_site.get_status()["phase"], note, time, facts["note"], facts["caption"]])
	expect(held < 0.0 or is_equal_approx(_site.victory_timer, held), "%s: held for %s, not %s" % [note, _site.victory_timer, held])
	deck.panel(&"sacred").refresh({"field": {"sacred": _site.get_status()}})
