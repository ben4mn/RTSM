extends Node
## The clip between the last battle and the results card, with a stand-in for
## the page that plays it. Run via tools/run_focused_tests.py --only test_match_cinema.

const MAIN := "res://scenes/main/main.tscn"
const MATCH_CINEMA := preload("res://scripts/main/match_cinema.gd")
var _failures: Array[String] = []
var _case: String = ""
var _page: Page


## Stands in for the page's PocketCinema.
class Page extends RefCounted:
	var has: bool = true
	var accepts: bool = true
	var prepared: Array = []
	var played: Array[String] = []
	var ends: int = 0
	var tell: Callable

	func prepareMatch(first: String, second: String) -> void:
		prepared = [first, second]

	func matchReady(clip: String) -> bool:
		return has and clip in prepared

	func playMatch(clip: String, callback: Callable) -> bool:
		if accepts:
			played.append(clip)
			tell = callback
		return accepts

	func endMatch() -> void:
		ends += 1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _run() -> void:
	AudioManager.set_all_enabled(false)
	GameManager.guided_opening_enabled = false
	GameManager.selected_map_seed = 101
	GameManager.selected_opponent_civilization = 2
	await _plays_to_its_end()
	await _tap_ends_the_clip()
	await _tap_before_the_clip()
	await _silent_page()
	await _broken_clip()
	await _left_in_the_clip()
	await _no_clip()
	await _reduced_motion()
	MATCH_CINEMA.stage = null
	for failure: String in _failures:
		push_error("[FAIL] match_cinema: " + failure)
	if _failures.is_empty():
		print("[PASS] match_cinema: order, music, picture, kingdoms, skips, patience, trouble, no clip and reduced motion")
	get_tree().paused = false
	get_tree().quit(0 if _failures.is_empty() else 1)


func _plays_to_its_end() -> void:
	_case = "victory clip"
	var main: Node = await _start(CivilizationData.Civilization.SUNSTRIDE_CLANS)
	_expect(_page.prepared == ["cinema_victory_green.mp4", "cinema_defeat.mp4"], "wrong clips: %s" % [_page.prepared])
	var ending: Node = _conclude(main, 0)
	_expect(_music() == "silent", "the result music plays under the clip: " + _music())
	await _until(func() -> bool: return not _page.played.is_empty(), 4000)
	_expect(_page.played == ["cinema_victory_green.mp4"], "played %s" % [_page.played])
	_expect(VoiceLines.current._last_of.has(&"narrator_victory") and not VoiceLines.current._player.playing, "the narrator is not over when the clip begins")
	_expect(ending._elapsed >= ending.VICTORY_BEFORE_CLIP_SECONDS and ending._elapsed < ending.VICTORY_SECONDS, "the field had %.1f s" % ending._elapsed)
	_expect(ending._sound == null, "sound before the first picture")
	_page.tell.call("playing")
	_expect(ending._sound != null and ending._sound.stream != null and ending._sound.bus == "Music", "the clip has no sound")
	await _pause(900)
	_expect(not ending.done and _card(main) == null, "the card came during the clip")
	_page.tell.call("ended")
	_check_card(main, ending, "Victory", "victory_green")
	_expect(_page.ends == 1 and _music() == "victory", "the video stays or the result music is missing: " + _music())
	_page.tell.call("failed")
	_expect(_page.ends == 1 and main.get_children().filter(func(child: Node) -> bool: return child.scene_file_path.ends_with("game_over_screen.tscn")).size() == 1, "a late word from the page did something")
	await _close(main)


func _tap_ends_the_clip() -> void:
	_case = "tap in the clip"
	var main: Node = await _start(CivilizationData.Civilization.VERDANT_LEAGUE)
	var ending: Node = _conclude(main, 1)
	_expect(not VoiceLines.current._last_of.has(&"narrator_defeat") and VoiceLines.current._waiting.is_empty(), "the narrator would talk into the clip of a defeat")
	await _until(func() -> bool: return not _page.played.is_empty(), 4000)
	_expect(_page.played == ["cinema_defeat.mp4"], "played %s" % [_page.played])
	_expect(ending._elapsed < ending.DEFEAT_SECONDS, "the field had %.1f s" % ending._elapsed)
	_page.tell.call("playing")
	await _pause(300)
	await _tap()
	_check_card(main, ending, "Defeat", "defeat")
	_expect(ending.skipped and _page.ends == 1 and _music() == "defeat", "one tap did not end the clip")
	await _close(main)


func _tap_before_the_clip() -> void:
	_case = "tap before the clip"
	var main: Node = await _start(CivilizationData.Civilization.CROWNLANDS)
	var ending: Node = _conclude(main, 0)
	await _pause(150)
	await _tap()
	_expect(not ending.done, "a finger that still fights skipped")
	await _pause(700)
	await _tap()
	_check_card(main, ending, "Victory", "victory_blue")
	_expect(_page.played.is_empty() and _music() == "victory", "the clip came all the same")
	await _close(main)


func _silent_page() -> void:
	_case = "silent page"
	var main: Node = await _start(CivilizationData.Civilization.CROWNLANDS)
	var ending: Node = _conclude(main, 1)
	await _until(func() -> bool: return not _page.played.is_empty(), 4000)
	var asked: int = Time.get_ticks_msec()
	await _until(func() -> bool: return ending.done, 4000)
	var waited: int = Time.get_ticks_msec() - asked
	_expect(waited < 1100, "waited %d ms for a clip that never came" % waited)
	_check_card(main, ending, "Defeat", "defeat")
	_expect(_page.ends == 1 and _music() == "defeat", "the page was not told to stop")
	await _close(main)


func _broken_clip() -> void:
	_case = "broken clip"
	var main: Node = await _start(CivilizationData.Civilization.VERDANT_LEAGUE)
	var ending: Node = _conclude(main, 0)
	await _until(func() -> bool: return not _page.played.is_empty(), 4000)
	_page.tell.call("playing")
	await _pause(500)
	_page.tell.call("failed")
	_check_card(main, ending, "Victory", "victory_red")
	await _close(main)


func _left_in_the_clip() -> void:
	_case = "left in the clip"
	var main: Node = await _start(CivilizationData.Civilization.CROWNLANDS)
	_conclude(main, 1)
	await _until(func() -> bool: return not _page.played.is_empty(), 4000)
	_page.tell.call("playing")
	await _close(main)
	_expect(_page.ends == 1, "the video stays over the next screen")


func _no_clip() -> void:
	_case = "no clip"
	var main: Node = await _start(CivilizationData.Civilization.CROWNLANDS, false)
	var ending: Node = _conclude(main, 1)
	_expect(_music() == "defeat", "the result music waits for nothing")
	await _until(func() -> bool: return ending.done, 5000)
	_expect(ending._elapsed >= ending.DEFEAT_SECONDS and _page.played.is_empty(), "the ending changed without a clip")
	_check_card(main, ending, "Defeat", "defeat")
	await _close(main)


func _reduced_motion() -> void:
	_case = "reduced motion"
	GameManager.reduced_motion = true
	var main: Node = await _start(CivilizationData.Civilization.CROWNLANDS)
	var ending: Node = _conclude(main, 0)
	_expect(_page.prepared.is_empty() and ending._clip == "", "a clip with reduced motion")
	await _until(func() -> bool: return ending.done, 5000)
	_check_card(main, ending, "Victory", "victory_blue")
	GameManager.reduced_motion = false
	await _close(main)


func _check_card(main: Node, ending: Node, word: String, clip: String) -> void:
	var card: Node = _card(main)
	_expect(ending.done and card != null and card.visible, "no card")
	if card == null:
		return
	_expect(card.result_label.text == word and card.result_label.is_visible_in_tree(), "wrong word")
	var picture: TextureRect = card.get_node_or_null("Picture")
	_expect(picture != null and picture.texture.resource_path.get_file() == clip + ".webp", "wrong picture behind the card")
	card._show_details(true)
	_expect(card.result_label.get_parent() != card and card.stats_container.visible, "the statistics lost their title")
	card._show_details(false)
	_expect(card.result_label.get_parent() == card, "the word did not go back to the sky")


func _start(civilization: int, has: bool = true) -> Node:
	AudioManager.set_meta("headless_voices", true)
	AudioManager.voices_enabled = true
	_page = Page.new()
	_page.has = has
	MATCH_CINEMA.stage = _page
	GameManager.selected_civilization = civilization
	var main: Node = load(MAIN).instantiate()
	add_child(main)
	for frame: int in 900:
		await get_tree().process_frame
		if main.get("_building_placement") != null and GameManager.current_state == GameManager.GameState.PLAYING:
			break
	for frame: int in 10:
		await get_tree().process_frame
	return main


func _conclude(main: Node, winner: int) -> Node:
	main._conclude_match(winner, "Surrender")
	return main.get_node("MatchEnding")


func _card(main: Node) -> Node:
	return main.get_node_or_null("GameOverScreen")


func _music() -> String:
	return str(AudioManager.get_audio_diagnostics().music.mode)


func _until(ready: Callable, msec: int) -> void:
	var limit: int = Time.get_ticks_msec() + msec
	while not ready.call() and Time.get_ticks_msec() < limit:
		await get_tree().process_frame


func _pause(msec: int) -> void:
	await _until(func() -> bool: return false, msec)


func _close(main: Node) -> void:
	main.free()
	get_tree().paused = false
	await get_tree().process_frame


func _tap() -> void:
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 77
		event.position = get_viewport().get_final_transform() * Vector2(300, 200)
		event.pressed = down
		Input.parse_input_event(event)
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(_case + ": " + message)
