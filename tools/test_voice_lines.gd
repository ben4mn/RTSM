extends "res://tools/deck_fixture.gd"
## Who speaks, when, and when nobody does: the rules on a clock of their own,
## then a real match with fingers. Every file is used and every line exists.

const PALETTE := preload("res://scripts/audio/voice_palette.gd")
const T := UnitData.UnitType
const O := TapRules.Order
const MANIFEST := "res://assets/audio/voices/manifest.json"

var _now: float = 1000.0
var _voices: VoiceLines


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "voice_lines"
	_test_files()
	_voices = VoiceLines.current
	expect(_voices != null and _voices.main == main, "the match has no voices")
	await _test_loading()
	AudioManager.voices_enabled = true
	expect(not AudioManager.may_speak(), "somebody speaks where nobody listens")
	AudioManager.set_meta("headless_voices", true)
	_voices.set_process(false)
	_voices.clock = func() -> float: return _now
	_test_answers()
	_test_quick_thumbs()
	_test_narrator()
	_test_never_twice()
	_test_missing_file()
	_test_kinds()
	_test_news()
	_test_setting()
	await _test_fingers()
	_test_rival()
	_test_last_minute()
	_test_site_opens()
	await _test_match_news()
	await _test_ending()
	_voices.hush()
	AudioManager.remove_meta("headless_voices")
	AudioManager.voices_enabled = false


func _fresh() -> void:
	_now += 1000.0
	_voices.hush()
	_voices._answers.clear()
	_voices._rest_until = -INF


## The key of the last line said since `_fresh()`, or "".
func _said() -> String:
	if not _voices._player.playing:
		return ""
	return _voices._player.stream.resource_path.get_file().get_basename()


# --- Files ---

func _test_files() -> void:
	var files: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))["files"]
	var ids: Array = []
	for list: Array in PALETTE.LINES.values():
		ids.append_array(list)
	var on_disk: Array = []
	for file: String in DirAccess.get_files_at(PALETTE.FOLDER):
		if file.ends_with(".ogg"):
			on_disk.append(file.get_basename())
	var bytes: int = 0
	for path: String in files:
		var id: String = path.get_file().get_basename()
		expect(id in ids, "%s is in the manifest and nobody says it" % id)
		expect(id in on_disk, "%s has no file" % id)
		expect(FileAccess.get_sha256("res://" + path) == files[path]["sha256"], "%s is not the file that was measured" % id)
		expect(files[path]["read_back"] == true, "%s was not read back" % id)
		expect(files[path]["seconds"] <= (2.4 if id.begins_with("narrator") else 1.45), "%s is too long: %s" % [id, files[path]["seconds"]])
		expect(files[path]["peak_dbfs"] <= -3.0, "%s is too loud" % id)
		bytes += int(files[path]["bytes"])
	expect(on_disk.size() == files.size() and ids.size() == files.size(), "%d files, %d in the manifest, %d in the list" % [on_disk.size(), files.size(), ids.size()])
	expect(bytes < 1200000, "all files together: %d bytes" % bytes)
	var used: Dictionary[StringName, bool] = {}
	var site := BuildingBase.new()
	site.state = BuildingBase.State.CONSTRUCTING
	var whole := BuildingBase.new()
	whole.state = BuildingBase.State.ACTIVE
	var trees: Array[ResourceNode] = []
	for kind: String in ["food", "wood", "gold"]:
		trees.append(ResourceNode.new())
		trees.back().resource_type = kind
	for speaker: StringName in [&"warriors", &"archers", &"riders", &"siege", &"army", &"villagers", &"scout"]:
		used[StringName(speaker + "_pick")] = true
		for order: O in O.values():
			for target: Node2D in [null, site, whole] + trees:
				used[VoiceLines.order_key(speaker, order, target)] = true
	for node: Node in [site, whole] + trees:
		node.free()
	for key: StringName in _all_news() + [&"villagers_bell", &"narrator_town_attacked", &"narrator_villagers_attacked", &"narrator_victory", &"narrator_defeat"]:
		used[key] = true
	used.erase(&"")
	for key: StringName in used:
		expect(PALETTE.LINES.has(key), "the game wants %s and there is no such line" % key)
	for key: StringName in PALETTE.LINES:
		expect(used.has(key), "nobody ever says %s" % key)
	for key: StringName in VoiceLines.LEADS:
		expect(PALETTE.LINES.has(key), "a pause for %s, which is no line" % key)


func _calm() -> Dictionary:
	return {"time": 0.0, "age": 1, "rival_age": 1, "site": -1, "asleep": true, "minute": -1, "shrines": 0, "flag": false, "our_low": 0, "their_low": 0, "homes_full": false, "bell": false, "hit": &""}


func _all_news() -> Array:
	var found: Array = []
	for change: Dictionary in [{"age": 2}, {"age": 3}, {"rival_age": 2}, {"site": 0}, {"site": 1}, {"asleep": false}, {"minute": 0}, {"minute": 1}, {"shrines": 1}, {"flag": true}, {"our_low": 1}, {"their_low": 1}, {"homes_full": true}]:
		found.append_array(VoiceLines.news(_calm(), _calm().merged(change, true)))
	found.append_array(VoiceLines.news(_calm().merged({"site": 0}, true), _calm()))
	return found


func _test_loading() -> void:
	for frame: int in 600:
		if _voices._to_load.is_empty():
			break
		await get_tree().process_frame
	expect(_voices._to_load.is_empty() and VoiceLines._streams.size() == 91, "%d files are loaded" % VoiceLines._streams.size())
	expect(_voices.slowest_load_usec < 25000, "loading took %d us in one frame" % _voices.slowest_load_usec)
	print("[INFO] slowest frame of loading: %d us" % _voices.slowest_load_usec)
	expect(_voices._player.bus == &"UIAlerts" and _voices._player.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "another player or bus than the other sounds")


# --- Rules ---

func _test_answers() -> void:
	_fresh()
	expect(_voices.answer(&"warriors_pick"), "no answer to the first pick")
	_now += 0.7
	expect(not _voices.answer(&"warriors_attack"), "an attack order speaks too early")
	expect(not _voices.answer(&"warriors_march"), "a march right after a pick speaks")
	_now += 0.2
	expect(_voices.answer(&"warriors_attack") and _said().begins_with("warriors_attack"), "an attack order does not cut off the pick")
	_now += 0.9
	expect(not _voices.answer(&"warriors_attack"), "an attack order cuts off another order")
	_now += 1.4
	expect(not _voices.answer(&"archers_pick"), "an answer before 2.5 seconds")
	_now += 0.3
	expect(_voices.answer(&"archers_pick"), "no answer after 2.5 seconds")
	_now += 7.9
	expect(not _voices.answer(&"archers_attack"), "no rest after three answers")
	_now += 0.2
	expect(_voices.answer(&"archers_attack"), "the rest does not end")
	for turn: int in 6:
		_now += 6.0
		expect(_voices.answer(&"riders_attack"), "a slow player hears no answer %d" % turn)
	_fresh()
	expect(_voices.answer(&"riders_march"), "no answer to a march")
	_now += 12.0
	expect(not _voices.answer(&"riders_march"), "the same march is answered again after 12 seconds")
	expect(_voices.answer(&"archers_march"), "another group does not answer its march")
	_now += 8.1
	expect(_voices.answer(&"riders_march"), "a march is not answered after 20 seconds")
	_fresh()
	expect(not _voices.answer(&"traders_pick"), "somebody without lines speaks")
	GameManager.current_state = GameManager.GameState.PAUSED
	expect(not _voices.answer(&"warriors_pick"), "somebody speaks in the pause")
	GameManager.current_state = GameManager.GameState.PLAYING


## Taps for `seconds`, one every 0.4 to 2 seconds, half of them marches, and
## returns when somebody answered.
func _tap_fast(seconds: float, dice: RandomNumberGenerator) -> Array[float]:
	const OTHERS: Array[StringName] = [&"army_pick", &"warriors_pick", &"archers_attack", &"villagers_wood", &"villagers_food", &"scout_sent"]
	var heard: Array[float] = []
	var until: float = _now + seconds
	while _now < until:
		_now += dice.randf_range(0.4, 2.0)
		var march: StringName = &"army_march" if dice.randf() < 0.75 else &"warriors_march"
		if _voices.answer(march if dice.randf() < 0.5 else OTHERS[dice.randi() % OTHERS.size()]):
			heard.append(_now)
	return heard


func _longest_rest(heard: Array[float]) -> float:
	var longest: float = 0.0
	for index: int in range(1, heard.size()):
		longest = maxf(longest, heard[index] - heard[index - 1])
	return longest


func _test_quick_thumbs() -> void:
	var dice := RandomNumberGenerator.new()
	for number: int in 20:
		dice.seed = number
		_fresh()
		var heard: Array[float] = _tap_fast(300.0, dice)
		expect(heard.size() <= 25 and heard.size() >= 12, "quick thumbs %d hear %d answers in 300 s" % [number, heard.size()])
		expect(_longest_rest(heard) >= 30.0, "the rests do not grow: %.1f s" % _longest_rest(heard))
		_voices._bell_at = _now
		_now += VoiceLines.QUIET_SECONDS
		_voices.tick()
		expect(_said().begins_with("villagers_bell"), "the bell waits for the soldiers' rest: '%s'" % _said())
		_tap_fast(10.0, dice)
		_now += 8.0
		expect(_voices.answer(&"siege_march"), "no answer to the first order after a pause")
		_now += 30.0
		heard = _tap_fast(16.0, dice)
		expect(heard.size() >= 3, "after a calm half minute the rests are still long: %s" % [heard])


func _test_narrator() -> void:
	_fresh()
	_voices.answer(&"warriors_pick")
	_voices.narrate(&"narrator_homes_needed")
	expect(_said() == "narrator_homes_needed_1", "the narrator does not go first: '%s'" % _said())
	expect(not _voices.answer(&"warriors_attack"), "a soldier talks over the narrator")
	_voices.narrate(&"narrator_shrine_ours")
	_voices.narrate(&"narrator_site_open")
	_now += 2.0
	_voices.tick()
	expect(_said() == "narrator_shrine_ours_1", "a waiting line is not told: '%s'" % _said())
	_now += 1.2
	_voices.tick()
	_now += 5.0
	_voices.tick()
	expect(_said() == "narrator_shrine_ours_1" and _voices._waiting.is_empty(), "old news is told: '%s'" % _said())
	_fresh()
	_voices.narrate(&"narrator_town_attacked", VoiceLines.RAID)
	expect(_said() == "" and not _voices.answer(&"warriors_pick"), "the narrator does not wait for the horn")
	_now += 1.1
	_voices.tick()
	expect(_said().begins_with("narrator_town_attacked"), "no warning after the horn")
	for step: int in 10:
		_now += 10.0
		_voices._warn(&"narrator_villagers_attacked")
	expect(_voices._waiting.is_empty(), "a raid that goes on is told again")
	_now += 25.1
	_voices._warn(&"narrator_villagers_attacked")
	expect(_voices._waiting.size() == 1, "a new raid is not told")
	_voices.narrate(&"narrator_victory", &"", 0.0, true)
	_voices.narrate(&"narrator_homes_needed")
	_now += 60.0
	_voices.tick()
	expect(_said() == "narrator_victory_1" and _voices._waiting.is_empty(), "the ending is not told alone: '%s'" % _said())


func _test_never_twice() -> void:
	var slowest: int = 0
	for key: StringName in PALETTE.LINES:
		if PALETTE.LINES[key].size() < 2:
			expect(String(key).begins_with("narrator"), "%s has one line only" % key)
			continue
		var last: String = ""
		for turn: int in 12:
			_fresh()
			var start: int = Time.get_ticks_usec()
			_voices._say(key, 0.0)
			slowest = maxi(slowest, Time.get_ticks_usec() - start)
			expect(_said() != last, "%s twice in a row" % last)
			last = _said()
	expect(slowest < 25000, "a word took %d us to begin" % slowest)
	print("[INFO] slowest start of a line: %d us" % slowest)


func _test_missing_file() -> void:
	expect(VoiceLines._stream("nobody_1") == null, "a missing file is found")
	VoiceLines._streams.erase("nobody_1")
	var kept: AudioStream = VoiceLines._streams["narrator_homes_needed_1"]
	VoiceLines._streams["narrator_homes_needed_1"] = null
	_fresh()
	_voices.narrate(&"narrator_homes_needed")
	expect(_said() == "" and _voices.answer(&"warriors_pick"), "a missing file silences the others")
	VoiceLines._streams["narrator_homes_needed_1"] = kept


## A site taken back keeps its clock in the Control race.
func _test_last_minute() -> void:
	var site: Node2D = map.sacred_site
	var was: Array = [site.owning_player, site.victory_timer, site.clock_ticking]
	for case: Array in [[20.0, -1], [59.0, 0], [20.0, 0], [100.0, -1]]:
		site.owning_player = 0
		site.clock_ticking = true
		site.victory_timer = site.victory_hold_time - case[0]
		expect(_voices._read()["minute"] == case[1], "%d seconds left: %d" % [case[0], _voices._read()["minute"]])
	site.owning_player = was[0]
	site.victory_timer = was[1]
	site.clock_ticking = was[2]
	_voices._read()


## Before it opens nobody holds it, whoever stands there. Then: open, and whose.
func _test_site_opens() -> void:
	var site: Node2D = map.sacred_site
	var was: Array = [site.owning_player, site.victory_wake_time]
	for owner: int in [0, 1, -1]:
		_fresh()
		site.owning_player = -1
		site.victory_wake_time = GameManager.game_time + 26.0
		_voices._was = _voices._read()
		site.owning_player = owner
		_look_after(0.25)
		_look_after(1.5)
		expect(_said() == "" and _voices._waiting.is_empty(), "owner %d before it opens: '%s' %s" % [owner, _said(), _voices._waiting])
		site.victory_wake_time = GameManager.game_time
		_look_after(0.25)
		expect(_said() == "narrator_site_open_1", "owner %d, it opens: '%s'" % [owner, _said()])
		_look_after(2.6)
		var whose: String = {0: "narrator_site_ours_1", 1: "narrator_site_theirs_1", -1: "narrator_site_open_1"}[owner]
		expect(_said() == whose, "owner %d after it opened: '%s'" % [owner, _said()])
	site.owning_player = was[0]
	site.victory_wake_time = was[1]
	_voices._was = {}


func _test_kinds() -> void:
	var men: Array = []
	for type: int in [T.INFANTRY, T.INFANTRY, T.ARCHER, T.CAVALRY, T.SIEGE, T.SCOUT, T.VILLAGER, T.TRADER]:
		men.append(place(type, 0, tc.global_position + Vector2(300 + men.size() * 20, 300)))
	expect(VoiceLines.who(men.slice(0, 2)) == &"warriors", "two Warriors")
	expect(VoiceLines.who([men[2]]) == &"archers" and VoiceLines.who([men[3]]) == &"riders" and VoiceLines.who([men[4]]) == &"siege", "one kind")
	expect(VoiceLines.who(men) == &"army", "a mixed army")
	expect(VoiceLines.who([men[0], men[5]]) == &"warriors" and VoiceLines.who([men[5]]) == &"scout", "a Scout")
	expect(VoiceLines.who([men[6]]) == &"villagers" and VoiceLines.who([men[7]]) == &"" and VoiceLines.who([]) == &"", "Villager, Trader, nobody")
	var crowd: Array = []
	for index: int in 8:
		crowd.append(men[0])
	expect(VoiceLines.who(crowd.slice(1)) == &"warriors" and VoiceLines.who(crowd) == &"army", "eight men are a crowd")
	remove(men)


func _test_news() -> void:
	expect(VoiceLines.news(_calm(), _calm()).is_empty(), "news without a change")
	expect(VoiceLines.news(_calm().merged({"site": 1}, true), _calm()).is_empty(), "the rival's loss of the site is told as ours")
	expect(_all_news().size() == 14, "%d kinds of news" % _all_news().size())


func _test_setting() -> void:
	GameManager.voices_enabled = false
	GameManager.audio_enabled = true
	AudioManager.apply_preferences()
	_fresh()
	expect(not _voices.answer(&"warriors_pick"), "a voice with Voices off")
	_voices.narrate(&"narrator_victory", &"", 0.0, true)
	_now += 2.0
	_voices.tick()
	expect(_said() == "", "the narrator speaks with Voices off")
	expect(AudioManager.ui_enabled, "Voices off takes the other sounds along")
	GameManager.voices_enabled = true
	GameManager.audio_enabled = false
	AudioManager.apply_preferences()
	_fresh()
	expect(not _voices.answer(&"warriors_pick"), "a voice with Sound off")
	GameManager.audio_enabled = true
	AudioManager.apply_preferences()
	_fresh()
	expect(_voices.answer(&"warriors_pick"), "no voice with both on")
	AudioManager.stop_all()
	expect(_said() == "", "a voice outlives stop_all")
	GameManager.voices_enabled = false
	GameManager.save_preferences()
	GameManager.voices_enabled = true
	GameManager._load_preferences()
	expect(not GameManager.voices_enabled, "the setting is not kept")
	GameManager.reset_preferences()
	expect(GameManager.voices_enabled, "Voices are off at the start")
	GameManager.save_preferences()
	AudioManager.apply_preferences()


# --- A real match ---

func _test_fingers() -> void:
	var men: Array[Node2D] = []
	for index: int in 3:
		men.append(place(T.INFANTRY, 0, tc.global_position + Vector2(60 + index * 26, 110)))
		men[index].set_process(false)
	await look_at_place(tc.global_position)
	await wait(0.4)
	var spot: Vector2 = open_ground()
	_fresh()
	tap(&"army:infantry" if card(&"army:infantry").is_visible_in_tree() else &"army:all")
	await frames(2)
	expect(_said().begins_with("warriors_pick"), "a tap on Warriors: '%s'" % _said())
	_now += 3.0
	tap_at(spot)
	await frames(2)
	expect(_said().begins_with("warriors_march"), "a tap on the ground: '%s'" % _said())
	map.selection_mgr.deselect_all()
	await wait(0.3)
	_fresh()
	map.selection_mgr.select_many(men)
	map.selection_mgr.order_given.emit(O.ATTACK, null)
	await frames(2)
	expect(_said().begins_with("warriors_attack"), "a pick with an order in one move: '%s'" % _said())
	_fresh()
	map.selection_mgr.select_many(men)
	await frames(2)
	expect(_said() == "", "the same men again: '%s'" % _said())
	map.selection_mgr.deselect_all()
	remove(men)
	await wait(0.3)
	_fresh()
	main.deck_orders.handlers[&"town"]._send("wood")
	expect(_said().begins_with("villagers_wood"), "a Villager sent to wood: '%s', %s" % [_said(), line()])
	await _test_bare_taps()


## A tap with nobody picked sends people too: one answer, from those who go.
func _test_bare_taps() -> void:
	var jobs: MapJobs = main.deck_orders.handlers[&"jobs"]
	map.selection_mgr.deselect_all()
	_fresh()
	jobs._send_scout(jobs._nearest_scout(tc.global_position), map.world_to_tile(tc.global_position) + Vector2i(9, 0), "")
	await frames(2)
	expect(_said().begins_with("scout_sent"), "the Scout sent by a bare tap: '%s'" % _said())
	var tree: ResourceNode = map.get_nearest_resource_node("wood", tc.global_position, 0, null)
	var idle: Villager = place(T.VILLAGER, 0, tc.global_position + Vector2(-60, 200))
	idle.command_stop()
	await frames(2)
	_fresh()
	expect(jobs._work_at(tree) and _said().begins_with("villagers_wood"), "a bare tap on a tree: '%s', %s" % [_said(), line()])
	var men: Array[Node2D] = []
	for index: int in 3:
		men.append(place(T.ARCHER, 0, tc.global_position + Vector2(60 + index * 26, 110)))
	await frames(2)
	_fresh()
	jobs._take_shrine(map.shrines[0])
	expect(_said().begins_with("archers_march"), "a bare tap on a shrine: '%s', %s" % [_said(), line()])
	# The army that comes back in a fight, after a Scout was sent, has nothing to add.
	var foe: UnitBase = place(T.INFANTRY, 1, men[2].global_position + Vector2(90, 0))
	foe.set_process(false)
	map.fog_of_war.refresh_visibility_now()
	map.selection_mgr.select_many(men)
	await frames(2)
	_fresh()
	_now += 10.0
	map.selection_mgr.take_scout(jobs._nearest_scout(tc.global_position))
	await frames(2)
	_fresh()
	map.selection_mgr._give_back()
	await frames(2)
	expect(map.selection_mgr.selected.size() == 3 and _said() == "", "they answer though nobody picked them: '%s'" % _said())
	map.selection_mgr.deselect_all()
	men.append(idle)
	men.append(foe)
	remove(men)


## Orders and picks that are not from the person here.
func _test_rival() -> void:
	var foe: UnitBase = place(T.INFANTRY, 1, tc.global_position + Vector2(500, 300))
	_fresh()
	map.selection_mgr.select_many([foe] as Array[Node2D])
	_voices._answer_pick()
	expect(_said() == "", "an enemy answers a pick: '%s'" % _said())
	map.selection_mgr.deselect_all()
	main._dispatch_unit_movement([foe] as Array[Node2D], map.world_to_tile(tc.global_position), false, false, false)
	for worker: Variant in main._player_units[1]:
		if is_instance_valid(worker) and worker is Villager:
			worker.command_move(worker.global_position + Vector2(60, 0))
	expect(_said() == "", "the rival's order is answered: '%s'" % _said())
	remove([foe])


func _look_after(seconds: float) -> void:
	_now += seconds
	_voices._look()
	_voices.tick()


func _test_match_news() -> void:
	_fresh()
	_voices._look()
	_look_after(1.0)
	expect(_said() == "" and _voices._waiting.is_empty(), "a quiet match has news: '%s' %s" % [_said(), _voices._waiting])
	var start: int = Time.get_ticks_usec()
	_voices._look()
	var took: int = Time.get_ticks_usec() - start
	expect(took < 4000, "one look at the match took %d us" % took)
	print("[INFO] one look at the match: %d us" % took)
	tc.hp -= 5
	_look_after(0.25)
	_look_after(1.1)
	expect(_said().begins_with("narrator_town_attacked"), "the hall is hit: '%s'" % _said())
	_fresh()
	tc.hp = int(tc.max_hp * 0.25)
	_look_after(0.25)
	expect(_said() == "narrator_our_center_falling_1", "the hall falls: '%s'" % _said())
	_fresh()
	tc.hp = int(tc.max_hp * 0.4)
	_look_after(0.25)
	tc.hp = int(tc.max_hp * 0.28)
	_look_after(0.25)
	expect(_said() == "", "the same fall twice: '%s'" % _said())
	tc.hp = tc.max_hp
	_fresh()
	_look_after(0.25)
	GameManager.players[0]["age"] = 2
	_look_after(0.25)
	_look_after(2.7)
	expect(_said() == "narrator_age_2_1", "the second age: '%s'" % _said())
	_fresh()
	GameManager.game_time += 60.0
	GameManager.players[0]["age"] = 3
	_look_after(0.25)
	expect(_voices._waiting.is_empty(), "a loaded match has news")
	GameManager.players[0]["population_cap"] = GameManager.get_committed_population(0)
	_look_after(0.25)
	expect(_said() == "narrator_homes_needed_1", "no room: '%s'" % _said())
	_fresh()
	tc.bell_active = true
	_look_after(0.25)
	_look_after(1.3)
	expect(_said().begins_with("villagers_bell"), "the bell: '%s'" % _said())
	tc.bell_active = false
	var worker: Villager = main._player_units[0].filter(func(unit: UnitBase) -> bool: return unit is Villager)[0]
	_look_after(0.25)
	_fresh()
	worker.hp -= 1
	_look_after(0.25)
	_look_after(1.1)
	expect(_said().begins_with("narrator_villagers_attacked"), "a Villager is hit: '%s'" % _said())
	await frames(1)


func _test_ending() -> void:
	_fresh()
	_voices.answer(&"warriors_pick")
	GameManager.defeat_player(1)
	await frames(3)
	_now += 1.0
	_voices.tick()
	expect(_said() == "narrator_victory_1", "a victory: '%s'" % _said())
	_voices.narrate(&"narrator_defeat", &"", 0.0, true)
	_now += 1.0
	_voices.tick()
	_now += 3.0
	_voices.tick()
	expect(_said() == "narrator_defeat_1", "a defeat: '%s'" % _said())
	# The victory cue must not sound any more when the test leaves.
	for player: Node in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		(player as AudioStreamPlayer).stop()
	await wait(0.3)
