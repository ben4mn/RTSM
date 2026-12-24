extends "res://tools/deck_fixture.gd"
## A finger that lands and never lifts: a call, the app switcher and folding
## the phone all swallow the lift. The next finger must still move the view,
## and who was picked stays picked.

var _men: Array[Node2D] = []


func run_cases() -> void:
	case_name = "deck_lost_finger"
	for index: int in 3:
		_men.append(place(UnitData.UnitType.INFANTRY, 0, tc.global_position + Vector2(150 + index * 25, 260)))
	map.selection_mgr.select_many(_men)
	await look_at_place(tc.global_position + Vector2(0, 200))
	await _lose("folded", func() -> void: await resize(Vector2i(740, 508)))
	await _lose("unfolded", func() -> void: await resize(screen))
	await _lose("paused", func() -> void:
		main._on_pause_requested()
		await frames(2)
		main._on_resume_requested())
	# Online nothing pauses: the match runs on behind the call.
	NetworkSession.online = true
	await _lose("focus out", func() -> void:
		get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
		get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN))
	await _lose("suspended", func() -> void:
		get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
		get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_RESUMED))
	await _lose("in the background", func() -> void:
		main._on_match_background_changed(true)
		main._on_match_background_changed(false), true)
	NetworkSession.online = false


func _lose(how: String, interrupt: Callable, with_card: bool = false) -> void:
	var ground: Vector2 = open_ground()
	touch(0, ground, true)
	if with_card:
		touch(4, center(&"pad:train"), true)
		expect(card(&"pad:train").is_held(), "Train is not held")
	await frames(2)
	await interrupt.call()
	await frames(3)
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "%s: the match does not run" % how)
	expect(map._touch_points.is_empty() and map.selection_mgr._active_touch_indices.is_empty(), "%s: the map still holds the finger" % how)
	expect(deck.held_ids().is_empty(), "%s: a card still holds its finger" % how)
	expect(map.selection_mgr.selected.size() == _men.size(), "%s: the picked people were let go" % how)
	var zoom: float = map.camera.zoom.x
	var before: Vector2 = map.camera.position
	var from: Vector2 = open_ground()
	await drag(from, from + Vector2(-90, 0), 1)
	touch(1, from + Vector2(-90, 0), false)
	await frames(2)
	expect(is_equal_approx(map.camera.zoom.x, zoom) and map.camera.position.x > before.x + 20.0, "%s: the next finger does not move the view (%s to %s, zoom %.2f to %.2f)" % [how, before, map.camera.position, zoom, map.camera.zoom.x])
	await look_at_place(before)
