extends Node
## Commanding soldiers with real touches in a real match: who a button picks,
## what the map tap then does, two thumbs at once, going home and coming back.

const MAIN := preload("res://scenes/main/main.tscn")
const T := UnitData.UnitType

var _failures: Array[String] = []
var _main: Node2D
var _deck: ControlDeck
var _map: Node2D
var _sel: SelectionManager
var _town: BuildingBase
## Open ground on the screen.
var _spot: Vector2


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	get_window().size = Vector2i(844, 390)
	GameManager.guided_opening_enabled = false
	# The test outlives the match it reloads.
	get_tree().current_scene = null
	get_tree().change_scene_to_packed(MAIN)
	await _wait_match()
	GameManager.players[0]["max_population"] = 300
	GameManager.players[0]["population_cap"] = 300
	await _test_picks()
	await _test_map_taps()
	await _test_two_thumbs()
	await _test_box_and_slow_finger()
	await _test_drags()
	await _test_going_home()
	await _test_hammer()
	await _test_charge()
	_test_large_army_online()
	await _test_no_holds_and_pause()
	await _test_reload()
	if _failures.is_empty():
		print("[PASS] deck_fighting_match")
	for failure: String in _failures:
		push_error("[FAIL] deck_fighting_match: " + failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _wait_match() -> void:
	for frame: int in 1200:
		_main = get_tree().current_scene
		if _main != null and _main.get("deck_orders") != null and _main.get("_player_town_center") != null \
				and GameManager.current_state == GameManager.GameState.PLAYING and not SoloSave.is_restoring():
			break
		await get_tree().process_frame
	_map = _main.game_map
	_sel = _map.selection_mgr
	_deck = _main.hud.deck
	_town = _main.get("_player_town_center")
	_main.ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(5)


func _test_picks() -> void:
	var here: Array[Node2D] = _squad({T.INFANTRY: 4, T.ARCHER: 2}, 0, Vector2(60, 110))
	var far: Array[Node2D] = _squad({T.INFANTRY: 3, T.CAVALRY: 2}, 0, Vector2(1500, 500))
	await _show(_town.global_position)
	var camera: Vector2 = _map.camera.position
	_tap(&"army:all")
	_expect(_same(_sel.selected, here), "Army takes the men in view, took %d" % _sel.selected.size())
	_expect(_line() == "6 here. Hold Army for 11.", "says '%s'" % _line())
	_tap(&"army:all")
	_expect(_same(_sel.selected, here), "a second tap changes nothing")
	# His feet are below the edge of the screen, his body is not.
	var stood: Vector2 = here[0].global_position
	here[0].global_position = _world(Vector2(420, 400))
	_tap(&"army:all")
	_expect(_same(_sel.selected, here), "a man seen from the hips up is left out")
	here[0].global_position = stood
	await _hold(&"army:all", 0.45)
	_expect(_same(_sel.selected, here + far) and _map.camera.position == camera, "a held Army takes all 11 and leaves the camera: %d" % _sel.selected.size())
	await _wait(0.15)
	# Types read the soldiers, not what is picked now.
	_touch(0, _center(&"army:archer"), true)
	_expect(_sel.selected.size() == 2, "a type picks when the finger lands")
	_touch(0, _center(&"army:archer"), false)
	_tap(&"army:infantry")
	_expect(_sel.selected.size() == 4, "Warriors after Archers: the 4 in view, got %d" % _sel.selected.size())
	_tap(&"army:cavalry")
	_expect(_same(_sel.selected, far.filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.CAVALRY)), "no Horseman in view: all free ones")
	_tap(&"army:all")
	_tap(&"army:half")
	var first: Array = _sel.selected.duplicate()
	_tap(&"army:half")
	var second: Array = _sel.selected.duplicate()
	_expect(first.size() == 3 and second.size() == 3 and _same(first + second, here), "two taps on Half give two halves: %d and %d" % [first.size(), second.size()])
	_tap(&"army:half")
	_expect(_same(_sel.selected, first), "and the third the first again")
	_tap(&"army:all")
	_expect(_card(&"army:all").look == DeckCard.Look.PICKED, "Army is outlined when all in view are picked")
	_tap(&"army:archer")
	_expect(_card(&"army:all").look == DeckCard.Look.NORMAL, "Army is outlined with only the Archers picked")
	# One of the picked leaves, as when he steps inside: the line keeps what it said.
	_deck.say("kept")
	_sel._remove_from_selection(_sel.selected[0])
	_sel.selection_changed.emit(_sel.selected)
	_expect(_line() == "kept", "one of the picked left and the line says '%s'" % _line())
	_tap(&"pad:back")
	_expect(_sel.selected.is_empty(), "X lets go")
	# Men who are still taking the Sacred Site stay there too.
	var site: Node2D = _map.sacred_site
	for unit: UnitBase in far:
		unit.global_position = site.global_position + Vector2(far.find(unit) * 12, 0)
	await _frames(20)
	_expect(site.owning_player != 0 or site.state == site.SiteState.CAPTURING, "the site is not being taken")
	await _hold(&"army:all", 0.45)
	_expect(_same(_sel.selected, here) and _line().contains("5 stay at the Site"), "a held Army takes the men off the site: '%s'" % _line())
	_sel.deselect_all()
	await _wait(0.2)
	_remove(far)
	_remove(here)


func _test_map_taps() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3}, 0, Vector2(60, 110))
	await _show(_town.global_position)
	_tap(&"army:all")
	_tap_map(_spot)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and unit.attack_move), "a ground tap is march and fight")
	_tap_map(_spot)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move) and _sel.selected.size() == 3, "a repeated tap repeats the order, it is no retreat")
	# Own people and own buildings are ground for soldiers.
	_stop(men)
	_tap_map(_screen(_town.global_position + Vector2(0, -20)))
	_expect(_same(_sel.selected, men) and _all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING), "a tap on the own town is a march, not a new pick")
	# An enemy 20 units from the finger wins.
	_stop(men)
	var enemy: UnitBase = _spawn(T.INFANTRY, 1, _world(_spot))
	await _frames(3)
	_tap_map(_screen(enemy.get_visual_position()) + Vector2(20, 0))
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_target == enemy), "a tap 20 units beside an enemy attacks him")
	_expect(_marks().is_marking(enemy), "the target is marked in the same frame")
	# He walks away under a slow finger.
	_stop(men)
	_touch(0, _screen(enemy.get_visual_position()), true)
	enemy.global_position += Vector2(70, 0)
	await _frames(2)
	_touch(0, _spot, false)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_target == enemy), "the man under the finger stays the target when he walks on")
	_remove([enemy])
	# With nothing picked an enemy is only told about.
	enemy = _spawn(T.ARCHER, 1, _world(_spot))
	await _frames(3)
	_tap_map(_screen(enemy.get_visual_position()))
	_expect(_sel.selected.is_empty() and _line().begins_with("Enemy Archer."), "an enemy tapped with nobody picked: '%s'" % _line())
	_remove([enemy])
	_remove(men)


func _test_two_thumbs() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3, T.ARCHER: 2}, 0, Vector2(60, 110))
	await _show(_town.global_position)
	for overlap: float in [0.05, 0.1]:
		# Army goes down, the map finger lands before Army lifts.
		_sel.deselect_all()
		_stop(men)
		await _wait(0.2)
		_touch(0, _center(&"army:all"), true)
		await _wait(0.06)
		_touch(1, _spot, true)
		await _wait(overlap)
		_touch(0, _center(&"army:all"), false)
		await _wait(0.03)
		_touch(1, _spot, false)
		_expect(_sel.selected.size() == 5 and _all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "Army and map %d ms together: the army marches and fights" % int(overlap * 1000))
		# The map tap ends while Army is still down.
		_sel.deselect_all()
		_stop(men)
		await _wait(0.2)
		_touch(0, _center(&"army:all"), true)
		_touch(1, _spot, true)
		await _wait(overlap)
		_touch(1, _spot, false)
		_expect(_sel.selected.size() == 5 and _all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "a map tap inside a press of Army commands the army")
		_touch(0, _center(&"army:all"), false)
		# A type, then the map before the ring is full: a normal order.
		await _wait(0.2)
		_stop(men)
		_touch(0, _center(&"army:archer"), true)
		await _wait(0.05)
		_touch(1, _spot, true)
		await _wait(overlap)
		_touch(1, _spot, false)
		_touch(0, _center(&"army:archer"), false)
		_expect(_sel.selected.size() == 2 and _all(_sel.selected, func(unit: UnitBase) -> bool: return unit.attack_move), "a fast second thumb is a normal order")
	# Ring full: they run, tap after tap, and stay picked.
	_touch(0, _center(&"army:archer"), true)
	await _wait(0.4)
	_expect(_deck.armed_ids().has(&"army:archer"), "0.4 s fills the ring")
	for turn: int in 2:
		_tap_map(_spot + Vector2(turn * 20, 0), 1)
		_expect(_sel.selected.size() == 2 and _all(_sel.selected, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and not unit.attack_move), "a held type runs without fighting, tap %d" % turn)
	_touch(0, _center(&"army:archer"), false)
	_tap_map(_spot)
	_expect(_all(_sel.selected, func(unit: UnitBase) -> bool: return unit.attack_move), "and marches again once it is let go")
	# The last Archers fall while their button is held.
	var archers: Array = men.filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.ARCHER)
	_touch(0, _center(&"army:archer"), true)
	await _wait(0.4)
	for unit: UnitBase in archers:
		unit.take_damage(9999.0)
		men.erase(unit)
	await _wait(0.4)
	_stop(men)
	_tap_map(_spot, 1)
	_touch(0, _center(&"army:archer"), false)
	_expect(_deck.armed_ids().is_empty() and _all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a button whose men are dead still gives orders")
	_tap(&"army:all")
	_expect(_same(_sel.selected, men), "Army after the Archers fell")
	_remove(men)


func _test_box_and_slow_finger() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3}, 0, Vector2(60, 110))
	await _show(_town.global_position)
	_tap(&"army:all")
	_stop(men)
	_touch(0, _spot, true)
	await _wait(0.7)
	_touch(0, _spot + Vector2(8, 4), false)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "a slow finger lost its order")
	var camera: Vector2 = _map.camera.position
	await _box(_spot, _spot + Vector2(20, 20))
	_expect(_same(_sel.selected, men), "an empty box changes nothing")
	_expect(_map.camera.position == camera, "a box must not pan the map")
	_sel.deselect_all()
	_stop(men)
	var center: Vector2 = _screen(men[1].global_position)
	await _box(center - Vector2(110, 80), center + Vector2(110, 60))
	_expect(not _sel.selected.is_empty() and _sel.selected.all(func(unit: Node2D) -> bool: return unit in men), "a box takes soldiers only, took %s" % [_sel.selected])
	_remove(men)
	await _frames(2)
	# A Scout alone: holding adds a stop to his route.
	var scout: UnitBase = _spawn(T.SCOUT, 0, _town.global_position + Vector2(60, 110))
	_sel.select_single(scout)
	_tap_map(_spot)
	_touch(0, _spot + Vector2(30, 0), true)
	await _wait(0.4)
	_touch(0, _spot + Vector2(30, 0), false)
	_expect(scout.queued_orders.size() == 1, "a Scout's held tap adds a stop, has %d" % scout.queued_orders.size())
	_remove([scout])


func _test_drags() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3, T.ARCHER: 2}, 0, Vector2(60, 110))
	await _show(_town.global_position)
	_tap(&"army:all")
	await _wait(0.15)
	var archers: Array = men.filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.ARCHER)
	_touch(0, _center(&"army:archer"), true)
	_drag(0, _spot)
	await _frames(2)
	_expect(_marks().is_aiming(), "no line to the finger")
	_touch(0, _spot, false)
	_expect(not _marks().is_aiming() and _same(_sel.selected, archers) and _all(archers, func(unit: UnitBase) -> bool: return unit.attack_move), "a dragged type marches and is what is picked")
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit in archers or unit.current_state == UnitBase.State.IDLE), "the others stay where they are")
	# Letting go inside the pad only picks.
	_stop(men)
	_touch(0, _center(&"army:infantry"), true)
	_drag(0, _center(&"army:half"))
	_touch(0, _center(&"army:half"), false)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a slip inside the pad is no order")
	# Out on the map and back again is never mind, also between the buttons.
	var gap: Vector2 = (_deck.geometry["squad_siege"] as Rect2).get_center()
	_expect(not _deck.owns_point(gap), "the place of Siege must be free here")
	_touch(0, _center(&"army:infantry"), true)
	_drag(0, _spot)
	_drag(0, gap)
	_touch(0, gap, false)
	_expect(not _marks().is_aiming() and _all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a drag back into a gap of the pad is an order")
	# The thumb rolls off Army into the free place beside it.
	_touch(0, _center(&"army:all"), true)
	_drag(0, (_deck.geometry["pad_idle"] as Rect2).get_center())
	_touch(0, (_deck.geometry["pad_idle"] as Rect2).get_center(), false)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a slip off Army inside the pad marched everybody")
	_drag_to(&"army:infantry", (_deck.geometry["minimap"] as Rect2).get_center())
	_expect(_sel.selected.size() == 3 and _all(_sel.selected, func(unit: UnitBase) -> bool: return unit.attack_move), "a type dropped on the minimap marches")
	var enemy: UnitBase = _spawn(T.INFANTRY, 1, _world(_spot))
	await _frames(3)
	_drag_to(&"army:archer", _screen(enemy.get_visual_position()))
	_expect(_all(archers, func(unit: UnitBase) -> bool: return unit.attack_target == enemy), "a type dropped on an enemy attacks him")
	_remove([enemy])
	_stop(men)
	var garrison: Array[Node2D] = []
	var listen: Callable = func(shelter: Node2D) -> void: garrison.append(shelter)
	_sel.garrison_command.connect(listen)
	_drag_to(&"army:all", _screen(_town.global_position + Vector2(0, -20)))
	_sel.garrison_command.disconnect(listen)
	_expect(garrison == [_town], "Army dropped on the town goes inside")
	var far: Array[Node2D] = _squad({T.INFANTRY: 2}, 0, Vector2(1500, 500))
	_stop(men)
	await _frames(2)
	await _hold(&"army:all", 0.45)
	_drag_to(&"army:all", _spot)
	_expect(_sel.selected.size() > 2 and _all(far, func(unit: UnitBase) -> bool: return unit.attack_move), "Army dragged after a hold sends everyone picked")
	_remove(far)
	_remove(men)


func _test_going_home() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 5}, 0, Vector2(500, 260))
	await _show(men[2].global_position)
	for index: int in 2:
		men[index].hp = men[index].max_hp * 0.35
	# Yellow is not red.
	men[2].hp = men[2].max_hp * 0.45
	_main.deck_orders.refresh()
	_tap(&"army:all")
	await _wait(0.15)
	_expect(_card(&"army:hurt").visible and _card(&"army:hurt").badge == "2", "Save hurt must say 2, says %s" % _card(&"army:hurt").badge)
	_tap(&"army:hurt")
	var resting: Resting = _main.get_node("Resting")
	_expect(resting.count() == 2 and _same(_sel.selected, men.slice(2)), "the hurt leave, the others stay picked")
	_expect(_all(men.slice(0, 2), func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and not unit.attack_move and unit.has_node(Resting.MARK_NAME)), "the hurt run home and wear the mark")
	_tap(&"army:hurt") if _card(&"army:hurt").visible else null
	_expect(_same(_sel.selected, men.slice(2)), "a second tap does nothing")
	_tap(&"army:all")
	_expect(_sel.selected.size() == 3 and _line().begins_with("3 ready, 2 healing."), "Army skips them: '%s'" % _line())
	# Run home wants a hold.
	_stop(men.slice(2))
	_tap(&"army:home")
	_expect(_line() == "Hold to run home" and _all(men.slice(2), func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a short tap only says so: '%s'" % _line())
	await _hold(&"army:home", 0.35)
	_expect(_sel.selected.size() == 3 and _all(men.slice(2), func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and not unit.attack_move), "all picked run home and stay picked")
	# Rest ends by health, by an enemy at home and by hand; not by one on the way.
	var enemy: UnitBase = _spawn(T.INFANTRY, 1, men[0].global_position + Vector2(20, 0))
	await _frames(12)
	resting.step(0.25)
	_expect(resting.is_resting(men[0]), "an enemy on the way must not wake him")
	men[0].command_stop()
	men[0].global_position = _town.global_position + Vector2(40, 90)
	enemy.global_position = men[0].global_position + Vector2(60, 0)
	await _frames(12)
	resting.step(0.25)
	_expect(not resting.is_resting(men[0]), "an enemy at home wakes him")
	_remove([enemy])
	_sel.select_single(men[1])
	_expect(not resting.is_resting(men[1]) and not men[1].has_node(Resting.MARK_NAME), "picked by hand, he is ready again")
	resting.rest([men[1]], _town)
	men[1].global_position = _town.global_position + Vector2(40, 90)
	resting.step(44.0)
	_expect(resting.is_resting(men[1]), "44 s are not enough")
	resting.step(1.5)
	_expect(not resting.is_resting(men[1]), "45 s at home are")
	resting.rest([men[1]], _town)
	men[1].hp = men[1].max_hp * 0.3
	men[1].command_stop()
	men[1].global_position = _town.global_position + Vector2(700, 300)
	for turn: int in Resting.NUDGES + 1:
		men[1].command_stop()
		resting.step(Resting.NUDGE_SECONDS)
	men[1].command_stop()
	resting.step(Resting.HOME_SECONDS + 1.0)
	_expect(not resting.is_resting(men[1]), "one who finds no room near the town rests for ever")
	resting.rest([men[1]], _town)
	men[1].hp = men[1].max_hp * 0.92
	resting.step(0.25)
	_expect(not resting.is_resting(men[1]), "healed, he is ready")
	_remove(men)


## 40 taps on the left pad in 5 seconds while the other thumb orders.
func _test_hammer() -> void:
	var here: Array[Node2D] = _squad({T.INFANTRY: 4, T.ARCHER: 4}, 0, Vector2(60, 110))
	var far: Array[Node2D] = _squad({T.INFANTRY: 4}, 0, Vector2(1500, 500))
	await _show(_town.global_position)
	_tap(&"army:all")
	await _wait(0.15)
	var picked_far: int = 0
	var ran: int = 0
	var cards: Array[StringName] = [&"army:all", &"army:archer", &"army:half"]
	for turn: int in 40:
		var id: StringName = cards[turn % 3]
		_touch(0, _center(id), true)
		await _wait(0.03)
		_touch(1, _spot + Vector2(turn % 5 * 6, 0), true)
		await _wait(0.03)
		_touch(0, _center(id), false)
		await _wait(0.03)
		_touch(1, _spot + Vector2(turn % 5 * 6, 0), false)
		picked_far += _sel.selected.filter(func(unit: Node2D) -> bool: return unit in far).size()
		ran += _sel.selected.filter(func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and not unit.attack_move).size()
		await _wait(0.03)
	_expect(picked_far == 0 and _all(far, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "men outside the view joined: picked %d, states %s" % [picked_far, far.map(func(unit: UnitBase) -> int: return unit.current_state)])
	_expect(ran == 0, "%d men ran instead of fighting" % ran)
	_expect((_main.get_node("Resting") as Resting).count() == 0 and _all(here, func(unit: UnitBase) -> bool: return unit.current_state != UnitBase.State.GARRISONED), "somebody went home")
	_remove(here)
	_remove(far)


## The authority refuses an order for more than 64 units.
## Picked Chevaliers show Charge; a tap sends them, and the ring fills again.
func _test_charge() -> void:
	var civ: int = GameManager.players[0]["civilization"]
	GameManager.players[0]["civilization"] = CivilizationData.Civilization.CROWNLANDS
	var riders: Array[Node2D] = _squad({T.CAVALRY: 1}, 0, Vector2(60, 110))
	var target: UnitBase = _spawn(T.INFANTRY, 1, riders[0].global_position + Vector2(130, 0))
	await _show(riders[0].global_position)
	riders[0]._ability_ready = true
	_tap(&"army:all")
	_main.deck_orders.refresh()
	var charge: DeckCard = _card(&"army:charge")
	_expect(charge.is_visible_in_tree() and charge.ring < 0.0 and charge.look == DeckCard.Look.NORMAL, "a rested Chevalier has no Charge")
	await _wait(0.15)
	_tap(&"army:charge")
	_main.deck_orders.refresh()
	_expect(not UnitAbilities.can_charge(riders) and charge.ring >= 0.0 and charge.look == DeckCard.Look.GREY, "he does not charge, or the ring does not show his rest")
	_remove(riders + ([target] as Array[Node2D]))
	GameManager.players[0]["civilization"] = civ
	_main.deck_orders.refresh()


func _test_large_army_online() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 70}, 0, Vector2(60, 110))
	for index: int in men.size():
		men[index].set_meta("network_id", index + 1)
	NetworkSession.set_process(false)
	NetworkSession.online = true
	NetworkSession.state = "playing"
	NetworkSession._socket = WebSocketPeer.new()
	var before: int = NetworkSession._sequence
	_main.call("_dispatch_network_units", "move", {"position": [0.0, 0.0]}, men)
	_expect(NetworkSession._sequence == before + 2, "70 men need two orders online, sent %d" % (NetworkSession._sequence - before))
	NetworkSession._socket = null
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	_remove(men)


func _test_no_holds_and_pause() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3}, 0, Vector2(60, 110))
	await _show(_town.global_position)
	_tap(&"army:all")
	await _wait(0.15)
	GameManager.hold_shortcuts_enabled = false
	_stop(men)
	_touch(0, _spot, true)
	await _wait(0.5)
	_touch(0, _spot, false)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "holds off: a slow tap is still a tap")
	_tap(&"army:home")
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "holds off: one tap must not send them home")
	_tap(&"army:home")
	_expect(_all(men, func(unit: UnitBase) -> bool: return not unit.attack_move and unit.current_state == UnitBase.State.MOVING), "holds off: the second tap does")
	GameManager.hold_shortcuts_enabled = true
	_stop(men)
	_touch(0, _center(&"army:home"), true)
	_main.call("_on_pause_requested")
	await _wait(0.4)
	_touch(0, _center(&"army:home"), false)
	_main.call("_on_resume_requested")
	await _frames(3)
	_expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a hold must not fire under the pause menu")
	_remove(men)


func _test_reload() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 2}, 0, Vector2(400, 200))
	men[0].hp = men[0].max_hp * 0.3
	(_main.get_node("Resting") as Resting).rest([men[0]], _town)
	_expect(SoloSave.save_current("deck_fighting"), "the match does not save: %s" % [SoloSave.get_status()])
	_expect(SoloSave.resume_match(), "the match does not load")
	await _frames(2)
	await _wait_match()
	var resting: Resting = _main.get_node("Resting")
	var hurt: Array = _main.get("_player_units")[0].filter(func(unit: UnitBase) -> bool: return resting.is_resting(unit))
	_expect(resting.count() == 1 and hurt.size() == 1 and hurt[0].hp < hurt[0].max_hp * 0.5 and hurt[0].has_node(Resting.MARK_NAME), "the resting soldier is lost in the save")
	await _show(hurt[0].global_position)
	_tap(&"army:all")
	_expect(_sel.selected.size() == 1 and _sel.selected[0] not in hurt, "Army takes him after a reload")
	SoloSave.discard_save("deck_fighting")


# --- Helpers ---

func _squad(kinds: Dictionary, owner: int, offset: Vector2) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for type: int in kinds:
		for index: int in kinds[type]:
			men.append(_spawn(type, owner, _town.global_position + offset + Vector2(men.size() % 4 * 26, floori(men.size() / 4.0) * 22)))
	return men


func _spawn(type: int, owner: int, at: Vector2) -> UnitBase:
	var unit: UnitBase = _main.call("_spawn_unit", type, owner, at)
	_expect(unit != null, "a unit was not spawned")
	return unit


func _remove(units: Array) -> void:
	_sel.deselect_all()
	for unit: Node2D in units:
		_main.get("_player_units")[unit.player_owner].erase(unit)
		GameManager.remove_population(unit.player_owner, int(UnitData.UNITS[unit.unit_type].get("pop_cost", 1)))
		unit.free()


func _show(place: Vector2) -> void:
	_map.camera.position = place
	_map._clamp_camera()
	_map.camera.reset_smoothing()
	_map.camera.force_update_scroll()
	# The picture may still glide to its place.
	var until: int = Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until and _world(get_viewport().get_visible_rect().get_center()).distance_to(_map.camera.position) > 2.0:
		await get_tree().process_frame
	await _frames(14)
	_main.deck_orders.refresh()
	_find_ground()


func _find_ground() -> void:
	# Below the notices: a tap on one shows its place.
	for y: int in range(150, 320, 15):
		for x: int in range(260, 560, 15):
			var spot := Vector2(x, y)
			var clear: bool = _map.pathfinding.is_walkable(_map.world_to_tile(_world(spot)))
			for offset: Vector2 in [Vector2.ZERO, Vector2(45, 0), Vector2(-45, 0), Vector2(0, 45), Vector2(0, -45), Vector2(30, 30)]:
				clear = clear and not _deck.owns_point(spot + offset) and _sel._get_node_at(_world(spot + offset), true) == null \
					and _sel._get_resource_at(_world(spot + offset), true) == null
			if clear:
				_spot = spot
				return
	_failures.append("no open ground on the screen")


func _marks() -> OrderMarks:
	return _map.get_node("OrderMarks")


func _line() -> String:
	return _deck._said


func _all(units: Array, test: Callable) -> bool:
	return not units.is_empty() and units.all(test)


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)


func _stop(men: Array) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


func _screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func _world(spot: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * spot


func _card(id: StringName) -> DeckCard:
	return _deck.card(id)


func _center(id: StringName) -> Vector2:
	return _card(id).get_global_rect().get_center()


func _tap(id: StringName, index: int = 0) -> void:
	_expect(_card(id).is_visible_in_tree(), "%s is not there to tap" % id)
	_touch(index, _center(id), true)
	_touch(index, _center(id), false)


func _hold(id: StringName, seconds: float) -> void:
	_touch(0, _center(id), true)
	await _wait(seconds)
	_touch(0, _center(id), false)


func _tap_map(at: Vector2, index: int = 0) -> void:
	_touch(index, at, true)
	_touch(index, at, false)


func _drag_to(id: StringName, at: Vector2) -> void:
	_touch(0, _center(id), true)
	_drag(0, at)
	_touch(0, at, false)


func _box(from: Vector2, to: Vector2) -> void:
	_touch(0, from, true)
	await _wait(0.38)
	_drag(0, to)
	await _frames(2)
	_touch(0, to, false)
	await _frames(1)


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _drag(index: int, at: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at
	get_viewport().push_input(event, true)


func _wait(seconds: float) -> void:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _frames(count: int) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
