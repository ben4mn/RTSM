extends "res://tools/test_field_advice.gd"
## Reproduce two army switches with actual witnessed hits in a controlled match.
## The field chooses a recent counter. The result still sees the whole battle.

const RECEIPTS := preload("res://scripts/main/battle_receipts.gd")
const DEBRIEF := preload("res://scripts/main/match_debrief.gd")
const SAVE_STATE := preload("res://scripts/main/solo_match_state.gd")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	Input.emulate_mouse_from_touch = true
	for phone: Vector2i in [Vector2i(667, 375), Vector2i(844, 390)]:
		await _prepare(phone)
		await _check_switch(phone.x == 667)
		await _tear_down_match()
	_check_private_history()
	_finish("current_counter")


func _check_switch(first: bool) -> void:
	GameManager.players[0].civilization = CivilizationData.Civilization.SUNSTRIDE_CLANS
	GameManager.players[1].civilization = CivilizationData.Civilization.VERDANT_LEAGUE
	var home: Vector2 = _main.get("_player_town_center").global_position
	var fighter := _troop(WARRIOR, 0, home)
	_selection.select_single(fighter)
	_controller.call("_refresh", true)
	await _button(_hud.get("_unit_recruit_button"))
	_lane.clear()
	var targets := _targets()
	var bank := ResourceManager.get_all_resources(0).duplicate()
	var old_role := WARRIOR if first else CAVALRY
	var new_role := CAVALRY if first else ARCHER
	var answer := ARCHER if first else WARRIOR
	var old_count := 8 if first else 11
	var new_count := 7 if first else 9
	GameManager.game_time = 515.0 if first else 355.0
	var foe := _troop(ARCHER if first else WARRIOR, 1, home)
	_defeat(foe, old_role, old_count)
	_controller.call("_refresh", true)
	await _frames(3)
	var before := "Longbows beat 8 Warriors · Try Outriders" if first else "Warriors beat 11 Outriders · Try Archers"
	_check_advice(before, new_role)
	var old_summary: Dictionary = _history.get_summary(0)
	var match_end := {"battle": old_summary, "player_civilization": 2, "opponent_civilization": 1}
	var original: Dictionary = DEBRIEF.explain(match_end)
	_expect(not original.is_empty(), "the opening fight earns a debrief")
	GameManager.game_time = 595.0
	if first:
		# Nine of the sixteen Outriders stay alive through the seven losses.
		for index: int in 9:
			_troop(CAVALRY, 0, home)
	else:
		GameManager.set_modifier(0, UnitData.tier_modifier_key(ARCHER), 2.0)
		_expect(UnitData.get_unit_name(ARCHER, 0) == "Crossbowman", "upgraded archer line in the second fight")
	foe = _troop(WARRIOR if first else CAVALRY, 1, home)
	_defeat(foe, new_role, 2)
	_controller.call("_refresh", true)
	if first:
		_expect(_overview._field_advice.text == before, "two losses cannot overturn a witnessed majority")
	else:
		_expect(not _overview._field_advice.visible, "a four-minute-old fight cannot recommend more Archers")
	_defeat(foe, new_role, new_count - 2)
	_controller.call("_refresh", true)
	await _frames(3)
	var after := "Warriors beat 7 Outriders · Try Archers" if first else "Horsemen beat 9 Archers · Try Warriors"
	_check_advice(after, answer)
	_expect(not _lane.is_showing(before) and not _lane.is_hint_waiting(before), "the old toast retires when advice switches")
	_expect(targets == _targets() and ResourceManager.get_all_resources(0) == bank, "no button movement or payment")
	match_end.battle = _history.get_summary(0)
	_expect(match_end.battle.losses_by_matchup.size() == 2 and DEBRIEF.explain(match_end) == original, "debrief keeps both fights and the lifetime leader")
	print("CURRENT_COUNTER ", _profile, " before=", before, " after=", _overview._field_advice.text, " totals=", match_end.battle)
	GameManager.set_state(GameManager.GameState.PAUSED)
	var paused_at := GameManager.game_time
	GameManager._process(180.0)
	_expect(GameManager.game_time == paused_at and not _history.get_field_summary(0).losses_by_matchup.is_empty(), "pause does not age advice")
	GameManager.set_state(GameManager.GameState.PLAYING)
	await _frames(3)
	if not _overview._field_recruit.is_visible_in_tree():
		await _button(_hud.get("_unit_recruit_button"))
	_expect(_overview._field_advice.is_visible_in_tree(), "current advice survives reopening after pause")
	GameManager.game_time += 90.0
	_controller.call("_refresh", true)
	_expect(not _overview._field_advice.visible and not _overview._field_tiles[answer].get_node("CounterOutline").visible, "quiet time retires both advice and outline")
	_defeat(foe, new_role, 2)
	_controller.call("_refresh", true)
	_expect(not _overview._field_advice.visible, "two fresh losses do not revive expired evidence")
	_defeat(foe, new_role, 1)
	_controller.call("_refresh", true)
	_expect(_overview._field_advice.visible and _overview._field_advice.text == after.replace(str(new_count), str(new_count + 3)), "new evidence requalifies the role with its exact total")


func _defeat(foe: UnitBase, role: int, count: int) -> void:
	for index: int in count:
		Combat.resolve_unit_hit(foe, _troop(role, 0, foe.global_position), 1000, 1.5)


func _check_private_history() -> void:
	GameManager.game_time = 400.0
	var history := RECEIPTS.new()
	for index: int in 8:
		history.record_loss(0, WARRIOR, ARCHER, true)
		history.record_loss(1, CAVALRY, WARRIOR, true)
		history.record_loss(0, CAVALRY, WARRIOR, false)
		history.record_loss(1, ARCHER, CAVALRY, false)
		history.record_loss(0, ARCHER, WARRIOR, true)
	_expect(history.get_field_summary(0).losses_by_matchup == [[WARRIOR, ARCHER, 8]], "hidden, neutral and opposing hits do not displace local evidence")
	var private_packet := history.get_summary(1)
	_expect(private_packet == {"losses_by_matchup": [[CAVALRY, WARRIOR, 8]]} and history.get_field_summary(1) == private_packet, "other side has independent counters and unchanged wire shape")
	var codec := SAVE_STATE.new()
	var saved := codec._read(history, codec._script_fields(history))
	var resumed := RECEIPTS.new()
	codec._write(resumed, codec._script_fields(resumed), saved)
	_expect(saved.keys() == ["_losses"] and resumed.get_summary(0) == history.get_summary(0) and resumed.get_field_summary(0).losses_by_matchup.is_empty(), "save roundtrip preserves totals without replaying old losses")
	var guest := RECEIPTS.new()
	guest.apply_local_summary(private_packet)
	_expect(guest.get_summary(0) == private_packet and guest.get_summary(1).losses_by_matchup.is_empty() and guest.get_field_summary(0).losses_by_matchup.is_empty(), "late guest sees only their own baseline")
	private_packet.losses_by_matchup.append([ARCHER, CAVALRY, 2])
	guest.apply_local_summary(private_packet)
	for index: int in 10:
		guest.apply_local_summary(private_packet)
	_expect(guest.get_field_summary(0).losses_by_matchup.is_empty(), "repeated snapshots do not invent a third loss")
	private_packet.losses_by_matchup[1][2] = 3
	guest.apply_local_summary(private_packet)
	_expect(guest.get_field_summary(0).losses_by_matchup == [[ARCHER, CAVALRY, 3]], "only the recipient's new counter qualifies")
	for index: int in 3:
		GameManager.game_time += 30.0
		guest.apply_local_summary(private_packet)
	_expect(guest.get_field_summary(0).losses_by_matchup.is_empty(), "unchanged server receipts do not keep old advice alive")
