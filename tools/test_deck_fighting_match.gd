extends "res://tools/deck_fixture.gd"
## Commanding soldiers with real touches in a real match: who a button picks,
## what the map tap then does, two thumbs at once, going home and coming back.

const MAIN := preload("res://scenes/main/main.tscn")
const T := UnitData.UnitType

var _sel: SelectionManager
## Open ground on the screen.
var _spot: Vector2


## Its own start: this one saves and loads through the slots of the game.
func _start() -> void:
	case_name = "deck_fighting_match"
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	get_window().size = Vector2i(844, 390)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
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
	finish()


func _wait_match() -> void:
	for frame: int in 1200:
		main = get_tree().current_scene
		if main != null and main.get("deck_orders") != null and main.get("_player_town_center") != null \
				and GameManager.current_state == GameManager.GameState.PLAYING and not SoloSave.is_restoring():
			break
		await get_tree().process_frame
	map = main.game_map
	_sel = map.selection_mgr
	deck = main.hud.deck
	tc = main.get("_player_town_center")
	main.ai_controller.process_mode = Node.PROCESS_MODE_DISABLED
	await frames(5)


func _test_picks() -> void:
	var here: Array[Node2D] = _squad({T.INFANTRY: 4, T.ARCHER: 2}, 0, Vector2(60, 110))
	var far: Array[Node2D] = _squad({T.INFANTRY: 3, T.CAVALRY: 2}, 0, Vector2(1500, 500))
	await _show(tc.global_position)
	var camera: Vector2 = map.camera.position
	tap(&"army:all")
	expect(_same(_sel.selected, here), "Army takes the men in view, took %d" % _sel.selected.size())
	expect(line() == "6 here. Hold Army for 11.", "says '%s'" % line())
	tap(&"army:all")
	expect(_same(_sel.selected, here), "a second tap picks others")
	await _show(tc.global_position)
	camera = map.camera.position
	# His feet are below the edge of the screen, his body is not.
	var stood: Vector2 = here[0].global_position
	here[0].global_position = world_of(Vector2(420, 400))
	_sel.deselect_all()
	tap(&"army:all")
	expect(_same(_sel.selected, here), "a man seen from the hips up is left out")
	here[0].global_position = stood
	camera = map.camera.position
	await hold(&"army:all", 0.45)
	expect(_same(_sel.selected, here + far) and map.camera.position == camera, "a held Army takes all 11 and leaves the camera: %d" % _sel.selected.size())
	await wait(0.15)
	# Types read the soldiers, not what is picked now.
	touch(0, center(&"army:archer"), true)
	expect(_sel.selected.size() == 2, "a type picks when the finger lands")
	touch(0, center(&"army:archer"), false)
	tap(&"army:infantry")
	expect(_sel.selected.size() == 4, "Warriors after Archers: the 4 in view, got %d" % _sel.selected.size())
	tap(&"army:cavalry")
	expect(_same(_sel.selected, far.filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.CAVALRY)), "no Horseman in view: those elsewhere")
	expect(_sel.is_picked_in_view(), "and the view does not go to them")
	await _show(tc.global_position)
	tap(&"army:all")
	expect(card(&"army:all").badge == "6" and card(&"army:all").look == DeckCard.Look.PICKED, "a tap picked 6 of 11 and Army says %s" % card(&"army:all").badge)
	await hold(&"army:all", 0.45)
	expect(card(&"army:all").look == DeckCard.Look.PICKED, "Army is not outlined with all 11 picked")
	tap(&"army:archer")
	expect(card(&"army:all").look == DeckCard.Look.NORMAL, "Army is outlined with only the Archers picked")
	# One of the picked leaves, as when he steps inside: the line keeps what it said.
	deck.say("kept")
	_sel.let_go_of(_sel.selected[0])
	_sel.selection_changed.emit(_sel.selected)
	expect(line() == "kept", "one of the picked left and the line says '%s'" % line())
	tap(&"pad:back")
	expect(_sel.selected.is_empty(), "X lets go")
	# Shortly before it opens three of the men in the Sacred Site stay there, also for a
	# hold. One more takes them along.
	var site: Node2D = map.sacred_site
	var began: float = GameManager.game_time
	GameManager.game_time = maxf(GameManager.game_time, map.sacred_site.victory_wake_time - ArmyPicker.SITE_LEAD_SECONDS + 5.0)
	for unit: UnitBase in far:
		unit.global_position = site.global_position + Vector2(far.find(unit) * 12, 0)
	await frames(20)
	expect(site.owning_player != 0 or site.state == site.SiteState.CAPTURING, "the site is not being taken")
	await hold(&"army:all", 0.45)
	expect(_sel.selected.size() == here.size() + 2 and here.all(func(unit: Node2D) -> bool: return unit in _sel.selected) and line().contains("3 stay at the Site"), "a held Army takes the men off the site: '%s'" % line())
	# Somebody trained in between changes nothing.
	here.append(place(T.INFANTRY, 0, here[0].global_position + Vector2(20, 20)))
	await wait(0.15)
	await hold(&"army:all", 0.45)
	expect(_same(_sel.selected, here + far), "held once more it leaves the men at the site: '%s'" % line())
	await wait(0.15)
	tap(&"pad:back")
	tap(&"army:all")
	expect(_same(_sel.selected, here) and line() == "7 here. Hold Army for 9.", "a tap takes the men off the site: '%s'" % line())
	_sel.deselect_all()
	GameManager.game_time = began
	await wait(0.2)
	remove(far)
	remove(here)


func _test_map_taps() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3}, 0, Vector2(60, 110))
	await _show(tc.global_position)
	tap(&"army:all")
	tap_at(_spot)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and unit.attack_move), "a ground tap is march and fight")
	expect(_sel.selected.is_empty(), "in peace who was sent stays in the hand")
	await wait(0.6)
	_sel.select_many(men)
	tap_at(_spot)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "a repeated tap repeats the order, it is no retreat")
	# An enemy 20 units from the finger wins.
	_stop(men)
	_sel.select_many(men)
	var enemy: UnitBase = place(T.INFANTRY, 1, world_of(_spot))
	await frames(3)
	tap_at(screen_of(enemy.get_visual_position()) + Vector2(20, 0))
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_target == enemy), "a tap 20 units beside an enemy attacks him")
	expect(line() == "Attacking the %s" % enemy.get_unit_type(), "the line says what they attack: '%s'" % line())
	# In a melee your own man stands in front, right under the finger.
	_stop(men)
	var other: UnitBase = place(T.ARCHER, 1, enemy.global_position + Vector2(70, 0))
	men[0].global_position = enemy.global_position + Vector2(16, 6)
	await frames(3)
	tap_at(screen_of(men[0].get_visual_position()))
	expect(_same(_sel.selected, men) and men[1].attack_target == enemy, "a tap in a melee takes the enemy nearest the finger, not %s" % men[1].attack_target)
	remove([other])
	_sel.select_many(men)
	expect(_marks().is_marking(enemy), "the target is marked in the same frame")
	# He walks away under a slow finger.
	_stop(men)
	touch(0, screen_of(enemy.get_visual_position()), true)
	enemy.global_position += Vector2(70, 0)
	await frames(2)
	touch(0, _spot, false)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_target == enemy), "the man under the finger stays the target when he walks on")
	remove([enemy])
	# With nobody picked those who are near him go, and nobody stays in the hand.
	enemy = place(T.ARCHER, 1, world_of(_spot))
	await frames(3)
	tap_at(screen_of(enemy.get_visual_position()))
	expect(_sel.selected.is_empty() and line() == "3 attack the Archer.", "an enemy tapped with nobody picked: '%s'" % line())
	remove([enemy])
	remove(men)


func _test_two_thumbs() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3, T.ARCHER: 2}, 0, Vector2(60, 110))
	await _show(tc.global_position)
	var archers: Array = men.filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.ARCHER)
	for overlap: float in [0.05, 0.1]:
		# Army goes down, the map finger lands before Army lifts.
		_sel.deselect_all()
		_stop(men)
		await wait(0.2)
		touch(0, center(&"army:all"), true)
		await wait(0.06)
		touch(1, _spot, true)
		await wait(overlap)
		touch(0, center(&"army:all"), false)
		await wait(0.03)
		touch(1, _spot, false)
		expect(_sel.selected.is_empty() and _all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "Army and map %d ms together: the army marches and fights" % int(overlap * 1000))
		# The map tap ends while Army is still down.
		_sel.deselect_all()
		_stop(men)
		await wait(0.2)
		touch(0, center(&"army:all"), true)
		touch(1, _spot, true)
		await wait(overlap)
		touch(1, _spot, false)
		expect(_sel.selected.is_empty() and _all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "a map tap inside a press of Army commands the army")
		touch(0, center(&"army:all"), false)
		# A type, then the map before the ring is full: a normal order.
		await wait(0.2)
		_stop(men)
		touch(0, center(&"army:archer"), true)
		await wait(0.05)
		touch(1, _spot, true)
		await wait(overlap)
		touch(1, _spot, false)
		touch(0, center(&"army:archer"), false)
		expect(_sel.selected.is_empty() and _only(archers, men), "a fast second thumb is a normal order")
	# A type that is held means nothing more than one that is touched.
	_stop(men)
	touch(0, center(&"army:archer"), true)
	await wait(0.6)
	tap_at(_spot, 1)
	expect(_sel.selected.is_empty() and _only(archers, men), "a held type changes what a tap on the map means")
	touch(0, center(&"army:archer"), false)
	# The last Archers fall while their button is held.
	touch(0, center(&"army:archer"), true)
	for unit: UnitBase in archers:
		unit.take_damage(9999.0)
		men.erase(unit)
	await wait(0.4)
	_stop(men)
	tap_at(_spot, 1)
	touch(0, center(&"army:archer"), false)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a button whose men are dead still gives orders")
	tap(&"army:all")
	expect(_same(_sel.selected, men), "Army after the Archers fell")
	remove(men)


func _test_box_and_slow_finger() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3}, 0, Vector2(60, 110))
	await _show(tc.global_position)
	tap(&"army:all")
	_stop(men)
	touch(0, _spot, true)
	await wait(0.7)
	touch(0, _spot + Vector2(8, 4), false)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "a slow finger lost its order")
	_sel.select_many(men)
	var camera: Vector2 = map.camera.position
	await _box(_spot, _spot + Vector2(20, 20))
	expect(_sel.selected.is_empty(), "a box round nobody lets go of them")
	expect(map.camera.position == camera, "a box must not pan the map")
	_sel.deselect_all()
	_stop(men)
	var center: Vector2 = screen_of(men[1].global_position)
	await _box(center - Vector2(110, 80), center + Vector2(110, 60))
	expect(not _sel.selected.is_empty() and _sel.selected.all(func(unit: Node2D) -> bool: return unit in men), "a box takes soldiers only, took %s" % [_sel.selected])
	remove(men)
	await frames(2)
	# A Scout alone: a pull up adds a stop to his route.
	var scout: UnitBase = place(T.SCOUT, 0, tc.global_position + Vector2(60, 110))
	_sel.select_single(scout)
	pull(_spot, Vector2(0, -48))
	touch(0, _spot + Vector2(30, 0), true)
	move(0, _spot + Vector2(30, 0), _spot + Vector2(32, -50))
	touch(0, _spot + Vector2(32, -50), false)
	expect(scout.queued_orders.size() == 1, "a Scout's pull up adds a stop, has %d" % scout.queued_orders.size())
	remove([scout])


func _test_drags() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3, T.ARCHER: 2}, 0, Vector2(60, 110))
	await _show(tc.global_position)
	tap(&"army:all")
	await wait(0.15)
	var archers: Array = men.filter(func(unit: UnitBase) -> bool: return unit.unit_type == T.ARCHER)
	touch(0, center(&"army:archer"), true)
	move(0, _spot, _spot)
	await frames(2)
	expect(_marks().is_aiming(), "no line to the finger")
	touch(0, _spot, false)
	expect(not _marks().is_aiming() and _sel.selected.is_empty() and _all(archers, func(unit: UnitBase) -> bool: return unit.attack_move), "a dragged type marches and leaves the hand")
	expect(_all(men, func(unit: UnitBase) -> bool: return unit in archers or unit.current_state == UnitBase.State.IDLE), "the others stay where they are")
	# Letting go inside the pad only picks.
	_stop(men)
	touch(0, center(&"army:infantry"), true)
	move(0, center(&"army:archer"), center(&"army:archer"))
	touch(0, center(&"army:archer"), false)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a slip inside the pad is no order")
	# Out on the map and back again is never mind, also between the buttons.
	var gap: Vector2 = (deck.geometry["squad_siege"] as Rect2).get_center()
	expect(not deck.owns_point(gap), "the place of Siege must be free here")
	touch(0, center(&"army:infantry"), true)
	move(0, _spot, _spot)
	move(0, gap, gap)
	touch(0, gap, false)
	expect(not _marks().is_aiming() and _all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a drag back into a gap of the pad is an order")
	# The thumb rolls off Army into the free place beside it.
	touch(0, center(&"army:all"), true)
	var free: Vector2 = (deck.geometry["pad"] as Rect2).position + DeckGeometry.PAD_CELL * 0.5
	move(0, free, free)
	touch(0, free, false)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "a slip off Army inside the pad marched everybody")
	await drag_card(&"army:infantry", (deck.geometry["minimap"] as Rect2).get_center())
	expect(_only(men.filter(func(unit: UnitBase) -> bool: return unit not in archers), men), "a type dropped on the minimap marches")
	var enemy: UnitBase = place(T.INFANTRY, 1, world_of(_spot))
	await frames(3)
	await drag_card(&"army:archer", screen_of(enemy.get_visual_position()))
	expect(_all(archers, func(unit: UnitBase) -> bool: return unit.attack_target == enemy), "a type dropped on an enemy attacks him")
	remove([enemy])
	_stop(men)
	var garrison: Array[Node2D] = []
	var listen: Callable = func(shelter: Node2D) -> void: garrison.append(shelter)
	_sel.garrison_command.connect(listen)
	await drag_card(&"army:all", screen_of(tc.global_position + Vector2(0, -20)))
	_sel.garrison_command.disconnect(listen)
	expect(garrison == [tc], "Army dropped on the town goes inside")
	var far: Array[Node2D] = _squad({T.INFANTRY: 2}, 0, Vector2(1500, 500))
	_stop(men)
	await frames(2)
	await hold(&"army:all", 0.45)
	await drag_card(&"army:all", _spot)
	expect(_all(men.filter(func(unit: UnitBase) -> bool: return unit.current_state != UnitBase.State.GARRISONED) + far, func(unit: UnitBase) -> bool: return unit.attack_move), "Army dragged after a hold sends everyone picked")
	remove(far)
	remove(men)


func _test_going_home() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 5}, 0, Vector2(500, 260))
	await _show(men[2].global_position)
	for index: int in 2:
		men[index].hp = men[index].max_hp * 0.35
	# Yellow is not red.
	men[2].hp = men[2].max_hp * 0.45
	main.deck_orders.refresh()
	tap(&"army:all")
	await wait(0.15)
	expect(card(&"army:hurt").visible and card(&"army:hurt").badge == "2", "Save hurt must say 2, says %s" % card(&"army:hurt").badge)
	tap(&"army:hurt")
	var resting: Resting = main.get_node("Resting")
	expect(resting.count() == 2 and _same(_sel.selected, men.slice(2)), "the hurt leave, the others stay picked")
	expect(_all(men.slice(0, 2), func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.MOVING and not unit.attack_move and unit.has_node(Resting.MARK_NAME)), "the hurt run home and wear the mark")
	tap(&"army:hurt") if card(&"army:hurt").visible else null
	expect(_same(_sel.selected, men.slice(2)), "a second tap does nothing")
	tap(&"army:all")
	expect(_sel.selected.size() == 3 and line().begins_with("3 ready, 2 healing."), "Army skips them: '%s'" % line())
	_stop(men.slice(2))
	# Rest ends by health, by an enemy at home and by hand; not by one on the way.
	var enemy: UnitBase = place(T.INFANTRY, 1, men[0].global_position + Vector2(20, 0))
	await frames(12)
	resting.step(0.25)
	expect(resting.is_resting(men[0]), "an enemy on the way must not wake him")
	men[0].command_stop()
	men[0].global_position = tc.global_position + Vector2(40, 90)
	enemy.global_position = men[0].global_position + Vector2(60, 0)
	await frames(12)
	resting.step(0.25)
	expect(resting.is_resting(men[0]), "an enemy at home wakes him although he is badly hurt")
	men[0].hp = men[0].max_hp * 0.6
	resting.step(0.25)
	expect(not resting.is_resting(men[0]), "an enemy at home does not wake him")
	remove([enemy])
	_sel.select_single(men[1])
	expect(not resting.is_resting(men[1]) and not men[1].has_node(Resting.MARK_NAME), "picked by hand, he is ready again")
	resting.rest([men[1]], tc)
	men[1].global_position = tc.global_position + Vector2(40, 90)
	resting.step(44.0)
	expect(resting.is_resting(men[1]), "44 s are not enough")
	resting.step(1.5)
	expect(not resting.is_resting(men[1]), "45 s at home are")
	resting.rest([men[1]], tc)
	men[1].hp = men[1].max_hp * 0.3
	men[1].command_stop()
	men[1].global_position = tc.global_position + Vector2(700, 300)
	for turn: int in Resting.NUDGES + 1:
		men[1].command_stop()
		resting.step(Resting.NUDGE_SECONDS)
	men[1].command_stop()
	resting.step(Resting.HOME_SECONDS + 1.0)
	expect(not resting.is_resting(men[1]), "one who finds no room near the town rests for ever")
	resting.rest([men[1]], tc)
	men[1].hp = men[1].max_hp * 0.92
	resting.step(0.25)
	expect(not resting.is_resting(men[1]), "healed, he is ready")
	remove(men)


## 40 taps on the left pad in 5 seconds while the other thumb orders.
func _test_hammer() -> void:
	var here: Array[Node2D] = _squad({T.INFANTRY: 4, T.ARCHER: 4}, 0, Vector2(60, 110))
	var far: Array[Node2D] = _squad({T.INFANTRY: 4}, 0, Vector2(1500, 500))
	await _show(tc.global_position)
	tap(&"army:all")
	await wait(0.15)
	var picked_far: int = 0
	var ran: Array[String] = []
	var cards: Array[StringName] = [&"army:all", &"army:archer", &"army:infantry"]
	for turn: int in 40:
		var id: StringName = cards[turn % 3]
		touch(0, center(id), true)
		await wait(0.03)
		touch(1, _spot + Vector2(turn % 5 * 6, 0), true)
		await wait(0.03)
		touch(0, center(id), false)
		await wait(0.03)
		touch(1, _spot + Vector2(turn % 5 * 6, 0), false)
		picked_far += _sel.selected.filter(func(unit: Variant) -> bool: return is_instance_valid(unit) and unit in far).size()
		for unit: Variant in _sel.selected:
			# A villager on his way to work may walk under the finger.
			if main._is_live_owned_fighter(unit) and unit.current_state == UnitBase.State.MOVING and not unit.attack_move:
				ran.append("%s in turn %d after %s" % [DeckWords.unit(unit.unit_type), turn, id])
		await wait(0.03)
	expect(picked_far == 0 and _all(far, func(unit: UnitBase) -> bool: return unit.current_state == UnitBase.State.IDLE), "men outside the view joined: picked %d, states %s" % [picked_far, far.map(func(unit: UnitBase) -> int: return unit.current_state)])
	expect(ran.is_empty(), "somebody ran instead of fighting: %s" % [ran])
	expect((main.get_node("Resting") as Resting).count() == 0 and _all(here, func(unit: UnitBase) -> bool: return unit.current_state != UnitBase.State.GARRISONED), "somebody went home")
	remove(here)
	remove(far)


## An attack by hand is the charge. At a Warrior nobody gallops and the line says
## why, once. At anybody else they do.
func _test_charge() -> void:
	var civ: int = GameManager.players[0]["civilization"]
	GameManager.players[0]["civilization"] = CivilizationData.Civilization.CROWNLANDS
	var riders: Array[Node2D] = _squad({T.CAVALRY: 1}, 0, Vector2(60, 110))
	var rider: UnitBase = riders[0]
	var warrior: UnitBase = place(T.INFANTRY, 1, rider.global_position + Vector2(130, 0))
	var target: UnitBase = place(T.ARCHER, 1, rider.global_position + Vector2(30, 100))
	await _show(rider.global_position)
	rider._ability_ready = true
	ArmyOrders._charges_told = 0
	tap(&"army:all")
	await frames(3)
	tap_at(screen_of(warrior.get_visual_position()))
	expect(rider.attack_target == warrior and line() == "Warriors stop a charge.", "sent at a Warrior the line says: " + line())
	UnitAbilities.tick(rider, 0.05)
	expect(UnitAbilities.can_charge(riders), "he spends the charge on a Warrior")
	tap_at(screen_of(target.get_visual_position()))
	expect(rider.attack_target == target and rider._forced_attack, "fixture: the tap finds the Archer")
	main.deck_orders.refresh()
	UnitAbilities.tick(rider, 0.05)
	expect(UnitAbilities.is_charging(rider), "a tap on an Archer is no charge")
	main.deck_orders.handlers.values().map(func(handler: DeckHandler) -> void: handler.tick())
	main.deck_orders.refresh()
	expect(line() == "Riders charge. Then they rest %d seconds." % UnitAbilities.CHARGE_RECHARGE_SECONDS, "the line does not say what a gallop is: " + line())
	remove(riders + ([warrior, target] as Array[Node2D]))
	GameManager.players[0]["civilization"] = civ
	main.deck_orders.refresh()


## The authority refuses an order for more units than a match can have.
func _test_large_army_online() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 70}, 0, Vector2(60, 110))
	for index: int in men.size():
		men[index].set_meta("network_id", index + 1)
	NetworkSession.set_process(false)
	NetworkSession.online = true
	NetworkSession.state = "playing"
	NetworkSession._socket = WebSocketPeer.new()
	var before: int = NetworkSession._sequence
	main.call("_dispatch_network_units", "move", {"position": [0.0, 0.0]}, men)
	expect(NetworkSession._sequence == before + 1, "70 men need one order online, sent %d" % (NetworkSession._sequence - before))
	main.call("_dispatch_network_units", "move", {"position": [0.0, 0.0]}, men + men)
	expect(NetworkSession._sequence == before + 3, "140 names need two orders, sent %d" % (NetworkSession._sequence - before - 1))
	NetworkSession._socket = null
	NetworkSession.online = false
	NetworkSession.state = "idle"
	NetworkSession.set_process(true)
	remove(men)


func _test_no_holds_and_pause() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 3}, 0, Vector2(60, 110))
	await _show(tc.global_position)
	tap(&"army:all")
	await wait(0.15)
	GameManager.hold_shortcuts_enabled = false
	_stop(men)
	touch(0, _spot, true)
	await wait(0.5)
	touch(0, _spot, false)
	expect(_all(men, func(unit: UnitBase) -> bool: return unit.attack_move), "holds off: a slow tap is still a tap")
	GameManager.hold_shortcuts_enabled = true
	_sel.select_many(men)
	var far: Array[Node2D] = _squad({T.INFANTRY: 2}, 0, Vector2(1500, 500))
	await frames(2)
	touch(0, center(&"army:all"), true)
	main.call("_on_pause_requested")
	await wait(0.6)
	touch(0, center(&"army:all"), false)
	main.call("_on_resume_requested")
	await frames(3)
	expect(_same(_sel.selected, men), "a hold must not fire under the pause menu")
	remove(far)
	remove(men)


func _test_reload() -> void:
	var men: Array[Node2D] = _squad({T.INFANTRY: 2}, 0, Vector2(400, 200))
	men[0].hp = men[0].max_hp * 0.3
	(main.get_node("Resting") as Resting).rest([men[0]], tc)
	expect(SoloSave.save_current("deck_fighting"), "the match does not save: %s" % [SoloSave.get_status()])
	expect(SoloSave.resume_match(), "the match does not load")
	await frames(2)
	await _wait_match()
	var resting: Resting = main.get_node("Resting")
	var hurt: Array = main.get("_player_units")[0].filter(func(unit: UnitBase) -> bool: return resting.is_resting(unit))
	expect(resting.count() == 1 and hurt.size() == 1 and hurt[0].hp < hurt[0].max_hp * 0.5 and hurt[0].has_node(Resting.MARK_NAME), "the resting soldier is lost in the save")
	await _show(hurt[0].global_position)
	tap(&"army:all")
	expect(_sel.selected.size() == 1 and _sel.selected[0] not in hurt, "Army takes him after a reload")
	SoloSave.discard_save("deck_fighting")


# --- Helpers ---

func _squad(kinds: Dictionary, owner: int, offset: Vector2) -> Array[Node2D]:
	var men: Array[Node2D] = []
	for type: int in kinds:
		for index: int in kinds[type]:
			men.append(place(type, owner, tc.global_position + offset + Vector2(men.size() % 4 * 26, floori(men.size() / 4.0) * 22)))
	return men


func _show(place: Vector2) -> void:
	map.camera.position = place
	map._clamp_camera()
	map.camera.reset_smoothing()
	map.camera.force_update_scroll()
	# The picture may still glide to its place.
	var until: int = Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until and world_of(get_viewport().get_visible_rect().get_center()).distance_to(map.camera.position) > 2.0:
		await get_tree().process_frame
	await frames(14)
	# After a jump of the view a finger means the picture before for a moment.
	await wait(ArmyOrders.JUMP_MSEC * 0.001)
	main.deck_orders.refresh()
	_find_ground()


func _find_ground() -> void:
	# Below the notices: a tap on one shows its place.
	for y: int in range(150, 320, 15):
		for x: int in range(260, 560, 15):
			var spot := Vector2(x, y)
			var clear: bool = map.pathfinding.is_walkable(map.world_to_tile(world_of(spot)))
			for offset: Vector2 in [Vector2.ZERO, Vector2(45, 0), Vector2(-45, 0), Vector2(0, 45), Vector2(0, -45), Vector2(30, 30)]:
				clear = clear and not deck.owns_point(spot + offset) and _sel._get_node_at(world_of(spot + offset), true) == null \
					and _sel._get_resource_at(world_of(spot + offset), true) == null
			if clear:
				_spot = spot
				return
	failures.append("no open ground on the screen")


func _marks() -> OrderMarks:
	return map.get_node("OrderMarks")


func _all(units: Array, test: Callable) -> bool:
	return not units.is_empty() and units.all(test)


## These march, and nobody else of `men`.
func _only(some: Array, men: Array) -> bool:
	return _all(men, func(unit: UnitBase) -> bool: return unit.attack_move == (unit in some))


func _same(some: Array, others: Array) -> bool:
	return some.size() == others.size() and some.all(func(unit: Variant) -> bool: return unit in others)


func _stop(men: Array) -> void:
	for unit: UnitBase in men:
		unit.command_stop()


func _box(from: Vector2, to: Vector2) -> void:
	touch(0, from, true)
	await wait(0.38)
	move(0, to, to)
	await frames(2)
	touch(0, to, false)
	await frames(1)
