extends Node
## A real fight in a real match: hints wait for its end, urgent offers do not,
## one line tells the result. Then Surrender from the pause menu.
## Run via tools/run_focused_tests.py --only test_watching_fight.

var _failures: Array[String] = []
var _main: Node
var _deck: ControlDeck


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	_main = load("res://scenes/main/main.tscn").instantiate()
	add_child(_main)
	for frame: int in 900:
		await get_tree().process_frame
		if _main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
	_main.get_node("AIController").process_mode = Node.PROCESS_MODE_DISABLED
	_deck = _main.hud.deck
	await _fight()
	await _advice()
	await _surrender()
	for failure: String in _failures:
		push_error("[FAIL] watching_fight: " + failure)
	if _failures.is_empty():
		print("[PASS] watching_fight: hints wait, answers do not, one result, surrender in two steps")
	get_tree().paused = false
	get_tree().quit(0 if _failures.is_empty() else 1)


func _fight() -> void:
	var place: Vector2 = _main._player_town_center.global_position + Vector2(180, 90)
	_main.game_map.camera.position = place
	_main.game_map.camera.reset_smoothing()
	var mine: Array[UnitBase] = []
	for index: int in 3:
		mine.append(_main._spawn_unit(UnitData.UnitType.INFANTRY, 0, place + Vector2(index * 20, 0)))
	await _frames(10)
	_main.hud.show_hint("A tip")
	_expect(_deck.line_shown() == "A tip", "the tip does not show in peace: " + _deck.line_shown())
	_deck.say("", 0.0)
	var foes: Array[UnitBase] = []
	for index: int in 3:
		foes.append(_main._spawn_unit(UnitData.UnitType.INFANTRY, 1, place + Vector2(index * 20, 30)))
	await _frames(3)
	Combat.resolve_unit_hit(mine[0], foes[0], 5.0, 1.0)
	Combat.resolve_unit_hit(foes[0], mine[0], 5.0, 1.0)
	await _until(func() -> bool: return _deck.snapshot.get("fighting", false))
	_main.hud.show_hint("Another tip")
	_expect(_deck.line_shown() != "Another tip", "a tip shows over the fight")
	_main.hud.show_notification("Need 30 more wood")
	_expect(_deck.line_shown() == "Need 30 more wood", "an answer waits for the end of the fight")
	_deck.say("", 0.0)
	_main._battlefield_feedback._refresh()
	_expect(not _main._battlefield_feedback.fronts.is_empty(), "the hit on your soldier is not noted")
	_expect(_main._battlefield_feedback.fronts.all(func(front: Dictionary) -> bool: return not _main._battlefield_feedback._needs_card(front)), "a card reports the fight you are watching")
	for foe: UnitBase in foes:
		Combat.resolve_unit_hit(mine[0], foe, 500.0, 1.0)
	_main.deck_orders.refresh()
	_expect(not _news().contains("Fight"), "the result comes before the end")
	GameManager.game_time += 7.0
	await _until(func() -> bool: return _news().contains("Fight"))
	_expect(_news() == "Fight won: 3 down, 0 lost/Best: Warrior, 3", "the result: " + _news())
	_expect(_main._battlefield_feedback.fronts.is_empty(), "the battle card outlives the result")
	_expect(_deck.line_shown() == "Another tip", "the tip is lost after the fight: " + _deck.line_shown())
	# A fallen soldier is part of the result, not a card of its own.
	_main._battlefield_feedback.report_loss("Warrior", place + Vector2(5000, 0))
	_expect(not _main._battlefield_feedback.fronts.any(func(front: Dictionary) -> bool: return front.has("losses")), "a card counts fallen soldiers")


## Counter advice earned in a fight comes after it.
func _advice() -> void:
	_main._fight_report.set_process(false)
	_deck.say("", 0.0)
	_main._fight_report.watching = true
	_main.hud.set_watching_fight(true)
	for index: int in 3:
		_main._battle_receipts.record_loss(0, UnitData.UnitType.CAVALRY, UnitData.UnitType.INFANTRY, true)
	await _until(func() -> bool: return not _main.hud._counter_offer.is_empty())
	_expect(not _main.hud._counter_offer.is_empty(), "three losses earn no advice")
	_expect(not "beat" in _deck.line_shown(), "advice covers the fight")
	_main._fight_report.watching = false
	_main.hud.set_watching_fight(false)
	await _until(func() -> bool: return "beat 3 Chevaliers" in _deck.line_shown())
	_expect("beat 3 Chevaliers" in _deck.line_shown(), "advice from the fight is lost: " + _deck.line_shown())


func _news() -> String:
	var card: DeckCard = _deck.card(&"news:first")
	return "%s/%s" % [card.caption, card.note] if card.is_visible_in_tree() else ""


func _surrender() -> void:
	_main._on_pause_requested()
	await _frames(3)
	var button: Button = _main.hud._surrender_button
	_expect(button.is_visible_in_tree() and button.size.y >= 48.0, "no Surrender in the pause menu")
	button.pressed.emit()
	_expect(button.text == "Sure? Surrender" and not _main._game_over_shown, "one tap gives up")
	await get_tree().create_timer(3.2, true, false, true).timeout
	_expect(button.text == "Surrender", "the question stays")
	button.pressed.emit()
	_main._on_resume_requested()
	_main._on_pause_requested()
	button.pressed.emit()
	_expect(not _main._game_over_shown, "a question from before is still open")
	button.pressed.emit()
	_expect(not _main._game_over_shown and button.text == "Sure? Surrender", "a double tap gives up")
	await get_tree().create_timer(0.6, true, false, true).timeout
	button.pressed.emit()
	await _frames(2)
	_expect(_main._game_over_shown and _main._victory_reason == "Surrender" and GameManager.players[0].is_defeated, "Surrender does not end the match")
	_expect(not _main.hud._pause_overlay.visible and _main.has_node("MatchEnding"), "the ending is not shown")
	_expect(not SoloSave.has_save(), "a match you gave up can be resumed")


func _until(done: Callable) -> void:
	for frame: int in 600:
		if done.call():
			return
		await get_tree().process_frame


func _frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)
