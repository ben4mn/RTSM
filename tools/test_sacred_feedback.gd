extends Node
## Move fighters across a real Main site's boundary. Advance just the ring
## census so several reversals fit inside one ordinary notification lifetime.
var _site: Node2D
var _ours: UnitBase
var _rival: UnitBase
var _lane: ToastLane
var _label: Label
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	AudioManager.set_all_enabled(false)
	SoloSave.set_process(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 1610
	GameManager.selected_match_mode = SkirmishData.MatchMode.STANDARD
	var main: Node = load("res://scenes/main/main.tscn").instantiate()
	add_child(main)
	for frame: int in 900:
		if main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
		await get_tree().process_frame
	if main.get("_building_placement") == null or GameManager.current_state != GameManager.GameState.PLAYING:
		push_error("[FAIL] Sacred feedback match did not start")
		get_tree().quit(1)
		return
	main.process_mode = Node.PROCESS_MODE_DISABLED
	_site = main.game_map.sacred_site
	_lane = main.hud.get("_notification_container")
	_lane.clear()
	_label = main.hud.get("_sacred_site_label")
	_ours = main._spawn_unit(UnitData.UnitType.INFANTRY, 0, _site.global_position)
	_rival = main._spawn_unit(UnitData.UnitType.INFANTRY, 1, _site.global_position + Vector2(500, 0))
	_check_swing()
	_check_queued_and_expired()
	_check_takeover()
	_check_replica(main)
	_check_control()
	main.free()
	await get_tree().process_frame
	for failure: String in _failures:
		push_error("[FAIL] sacred_feedback: " + failure)
	if _failures.is_empty():
		print("[PASS] sacred_feedback: live claims, countdown, warning, contest, expiry, pending, takeover, replica and Control")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_swing() -> void:
	GameManager.game_time = SkirmishData.SACRED_VICTORY_WAKE_SECONDS - 10.0
	_step()
	_step(_site.capture_time)
	_expect("gold" in _lane.current_text() and "0:10" in _label.text and ":" not in _lane.current_text(), "early gold claim leaves opening countdown on the chip")
	GameManager.game_time = 1387.0
	_step()
	_expect(_lane.current_text().is_empty(), "opening removes the old gold notice")
	_step(240.0)
	_expect("victory" in _lane.current_text() and "1:00" in _label.text, "final-minute warning")
	_step(37.0)
	_rival.global_position = _site.global_position
	_step()
	_expect(_lane.current_text().is_empty(), "contest retires the warning immediately")
	_step()
	_recover()
	_expect("0:23" in _lane.current_text() and "0:23" in _label.text, "recovering garrison and chip agree")
	if _lane.visible_count() != 1:
		_expect(false, "exactly one claim to inspect")
		return
	var pill: PanelContainer = _lane._live_pills().front()
	var lifetime: Tween = pill.get_meta("toast_tween")
	_step(3.0)
	_expect("0:20" in _lane.current_text() and "0:20" in (pill.get_child(0) as Label).text and pill.get_meta("toast_tween") == lifetime, "clock updates the same visible claim without extending its life")
	_rival.global_position = _site.global_position
	_step()
	_expect(_lane.current_text().is_empty() and "You need 0:20" in _label.text and "drain" in _label.text, "23:07 contest shows twenty seconds needed, never 4:40 held or a stale 0:23 claim")
	_step()
	_expect("0:21" in _label.text, "fractional drain rounds up the increasing time needed")


func _check_queued_and_expired() -> void:
	_lane.push("Priority alert", Color.WHITE, 8.0, _step)
	_recover()
	_step(1.0)
	_expect(_lane.current_text() == "Priority alert", "queued claim leaves higher priority action intact")
	_lane.dismiss("Priority alert")
	_expect("0:20" in _lane.current_text(), "pending claim is current on promotion")
	_rival.global_position = _site.global_position
	_step()
	_lane.push("Priority alert", Color.WHITE, 8.0, _step)
	_recover()
	_rival.global_position = _site.global_position
	_step()
	_lane.dismiss("Priority alert")
	_expect(_lane.current_text().is_empty(), "a queued claim cannot surface after another contest")
	_recover()
	if _lane.visible_count() != 1:
		_expect(false, "exactly one claim to inspect")
		return
	var pill: PanelContainer = _lane._live_pills().front()
	(pill.get_meta("toast_tween") as Tween).custom_step(5.0)
	_step(1.0)
	(pill.get_meta("toast_tween") as Tween).custom_step(1.0)
	_step(1.0)
	_expect(_lane.current_text().is_empty(), "updates during and after fade cannot revive an expired claim")


func _check_takeover() -> void:
	_ours.global_position += Vector2(500, 0)
	_step()
	_expect("No guard" in _label.text and "drain" in _label.text, "empty ring drains")
	_rival.global_position = _site.global_position
	_step()
	_expect("Losing site" in _label.text and "drain" in _label.text, "hostile neutralization drains")
	_step(_site.capture_time)
	_expect("neutralized" in _lane.current_text(), "neutralization replaces claim")
	_step()
	_expect(_lane.current_text().is_empty(), "neutral notice clears when the next capture starts")
	_step(_site.capture_time)
	_expect("Enemy" in _lane.current_text() and bool(_lane._live_pills().front().get_meta("toast_tappable")), "enemy claim remains a locator")
	_step(240.0)
	_expect("Enemy" in _lane.current_text() and "victory" in _lane.current_text(), "enemy has its own warning")
	_ours.global_position = _site.global_position
	_step()
	_expect("Rival needs 1:00" in _label.text and _lane.current_text().is_empty(), "entering the ring removes enemy warning")
	_ours.global_position += Vector2(500, 0)
	_step()
	_step()
	_expect("Enemy" in _lane.current_text(), "enemy recapture")
	_ours.global_position = _site.global_position
	_step()
	_expect(_lane.current_text().is_empty(), "repeat contest removes the tappable enemy claim")


func _check_replica(main: Node) -> void:
	# Guest slot 1 sees the same public contested ring as its own. Apply
	# that packet over a newer claim, with no local capture signal or actors.
	var replica: Node = preload("res://scripts/network/network_match.gd").new()
	main.add_child(replica)
	replica.main = main
	replica.game_map = main.game_map
	var packet: Dictionary = replica._snapshot_for(1)
	packet.actors = []
	_ours.global_position += Vector2(500, 0)
	_step()
	_step()
	_expect("Enemy" in _lane.current_text(), "claim present before snapshot")
	NetworkSession.player_slot = 1
	replica.apply_snapshot(packet)
	_expect("You need 1:00" in _label.text and "drain" in _label.text and _lane.current_text().is_empty(), "guest snapshot replaces the local claim without hidden units")
	NetworkSession.player_slot = 0
	replica.free()


func _check_control() -> void:
	GameManager.set("_match_mode", SkirmishData.MatchMode.QUICK_CONTROL)
	_site.configure_match_mode(GameManager.get_match_mode())
	_ours.global_position = _site.global_position
	_recover()
	_ours.global_position += Vector2(500, 0)
	_step(11.75)
	_expect("2:49" in _lane.current_text() and "0:11 banked" in _label.text, "unoccupied Control ownership still scores")
	_ours.global_position = _site.global_position
	_rival.global_position = _site.global_position
	_step()
	_step(3.0)
	_expect("0:11 banked" in _label.text and "drain" not in _label.text and _lane.current_text().is_empty(), "Control contest removes the claim and preserves the bank")


func _recover() -> void:
	_rival.global_position = _site.global_position + Vector2(500, 0)
	_step()
	_step()
	_expect(_site.get_status().phase == "holding", "actual same-side recapture")


func _step(seconds: float = 0.25) -> void:
	_site._process(seconds)


func _expect(ok: bool, context: String) -> void:
	if not ok:
		_failures.append("%s. Chip %s, notice %s" % [context, _label.text, _lane.current_text()])
