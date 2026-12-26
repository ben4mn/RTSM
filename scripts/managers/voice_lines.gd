class_name VoiceLines
extends Node
## Soldiers and villagers answer the person at this screen, and a narrator tells
## what happened. One voice at a time, and rather silence than chatter.
##
## Picks, orders and news are found here from signals and by looking at the
## match four times a second, so it works the same online, where no damage or
## age signal arrives. What others call is `sent(work)` and `went(units, order)`.
## What can be said is in `voice_palette.gd`, made by tools/audio/build_voices.py.

const PALETTE := preload("res://scripts/audio/voice_palette.gd")
const MATCH_CINEMA := preload("res://scripts/main/match_cinema.gd")
const T := UnitData.UnitType
const KIND_OF: Dictionary[int, StringName] = {T.INFANTRY: &"warriors", T.ARCHER: &"archers", T.CAVALRY: &"riders", T.SIEGE: &"siege"}
## This many soldiers answer together.
const CROWD := 8

const QUIET_SECONDS := 2.5
## An attack order may cut off a "picked" line after this time.
const ATTACK_SECONDS := 0.8
## So many answers in so many seconds, then a rest. [answers, rest]: each step
## is for a player who goes on tapping fast after the one before.
const BURSTS: Array[Array] = [[3, 8.0], [3, 16.0], [2, 30.0]]
const BURST_SECONDS := 10.0
## Picks and orders closer together than this are fast tapping.
const FAST_SECONDS := 5.0
## So long without fast tapping, and the rests are short again.
const CALM_SECONDS := 30.0
## The first order after a pause like this is answered, rest or not.
const PAUSE_SECONDS := 8.0
## A march order given again to the same kind of soldiers.
const MARCH_SECONDS := 20.0
const BELL := &"villagers_bell"
## A narrator line that could not be said by now is old news.
const WAIT_SECONDS := 3.0
const WARN_SECONDS := 25.0
const HOMES_SECONDS := 90.0
const RAID := &"raid"
## The game's own horn, bell or fanfare comes first. Seconds until it fades.
const LEADS: Dictionary[StringName, float] = {
	&"villagers_bell": 1.2, &"narrator_town_attacked": 1.0, &"narrator_villagers_attacked": 1.0,
	&"narrator_age_2": 2.6, &"narrator_age_3": 2.6, &"narrator_site_ours": 1.4, &"narrator_site_theirs": 1.4,
	&"narrator_site_lost": 1.4, &"narrator_white_flag": 1.4, &"narrator_victory": 0.7, &"narrator_defeat": 0.7,
}
const PEOPLE_DB := -3.0
const NARRATOR_DB := 0.0
## Over the music that ends a match.
const ENDING_DB := 3.0

const LOOK_SECONDS := 0.25
## A longer step than this between two looks is a loaded match: no news.
const JUMP_SECONDS := 3.0
const LOW_HEALTH := 0.3
const SAFE_HEALTH := 0.5
const TOWN_TILES := 18.0
const LAST_MINUTE := 60.0
## Whoever takes the site back with less on his clock is not told "one minute".
const MINUTE_TOLD := 50.0
const MINUTE_AGAIN := 90.0
const LOAD_USEC := 2000

static var current: VoiceLines
## Kept from match to match.
static var _streams: Dictionary[String, AudioStream] = {}

## Tests set their own clock and ear.
var clock: Callable = func() -> float: return Time.get_ticks_msec() / 1000.0
var allowed: Callable = AudioManager.may_speak
var main: Node
var slowest_load_usec: int = 0

var _player: AudioStreamPlayer
var _to_load: Array[String] = []
var _last_of: Dictionary[StringName, String] = {}
var _ends_at: float = -INF
var _narrating: bool = false
var _answered_at: float = -INF
var _answered_pick: bool = false
var _answers: Array[float] = []
var _rest_until: float = -INF
var _step: int = 0
var _asked_at: float = -INF
var _fast_at: float = -INF
var _marched_at: Dictionary[StringName, float] = {}
## Narrator lines that wait: {key, at, until, always}.
var _waiting: Array[Dictionary] = []
var _told_at: Dictionary[StringName, float] = {}
var _bell_at: float = INF

var _known: Array[Node2D] = []
var _pick: StringName = &""
var _look_in: float = 0.0
var _was: Dictionary = {}
var _health: Dictionary[int, float] = {}
var _low: Dictionary[int, bool] = {}
var _minute: int = -1


static func install(match_main: Node) -> void:
	var voices := VoiceLines.new()
	voices.name = "VoiceLines"
	voices.main = match_main
	match_main.add_child(voices)


## Villagers were sent by a button: "food", "wood", "gold", "build" or "repair".
static func sent(work: String) -> void:
	if is_instance_valid(current):
		current.answer(StringName("villagers_" + work))


## These people were sent by a tap that picked nobody (MapJobs).
static func went(units: Array, order: TapRules.Order) -> void:
	if is_instance_valid(current):
		current.answer(order_key(who(units), order, null))


func _ready() -> void:
	current = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = &"UIAlerts"
	_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM  # As in AudioManager._create_players.
	add_child(_player)
	for ids: Array in PALETTE.LINES.values():
		for id: String in ids:
			if not _streams.has(id):
				_to_load.append(id)
	AudioManager.silenced.connect(hush)
	GameManager.game_over.connect(_on_game_over)
	if main != null:
		var selection: SelectionManager = main.game_map.selection_mgr
		selection.selection_changed.connect(_on_selection_changed)
		selection.order_given.connect(_on_order_given)


func _exit_tree() -> void:
	if current == self:
		current = null


func _process(delta: float) -> void:
	_load_some()
	if not allowed.call():
		hush()
	tick()
	_look_in -= delta
	if main != null and _look_in <= 0.0:
		_look_in = LOOK_SECONDS
		_look()


# --- Who may speak now ---

## A soldier or villager answers a pick or an order, or keeps quiet.
func answer(key: StringName) -> bool:
	var now: float = clock.call()
	if not PALETTE.LINES.has(key) or not allowed.call() or GameManager.current_state != GameManager.GameState.PLAYING:
		return false
	if key != BELL:
		_note_tap(now)
	if not _waiting.is_empty() or (_narrating and now < _ends_at) or (now < _rest_until and key != BELL):
		return false
	var march: bool = String(key).ends_with("_march")
	if march and now - _marched_at.get(key, -INF) < MARCH_SECONDS:
		return false
	var since: float = now - _answered_at
	var cuts: bool = _answered_pick and String(key).ends_with("_attack") and since >= ATTACK_SECONDS
	if since < QUIET_SECONDS and not cuts:
		return false
	_answered_at = now
	_answered_pick = String(key).ends_with("_pick")
	if march:
		_marched_at[key] = now
	if key != BELL:
		_answers = _answers.filter(func(at: float) -> bool: return now - at < BURST_SECONDS)
		_answers.append(now)
		if _answers.size() >= BURSTS[_step][0]:
			_answers.clear()
			_rest_until = now + BURSTS[_step][1]
			_step = mini(_step + 1, BURSTS.size() - 1)
	_narrating = false
	_say(key, PEOPLE_DB)
	return true


## Answered or not, every pick and order tells how fast the player taps.
func _note_tap(now: float) -> void:
	var pause: float = now - _asked_at
	_asked_at = now
	if pause >= PAUSE_SECONDS:
		_rest_until = -INF
	if now - _fast_at >= CALM_SECONDS:
		_step = 0
	if pause < FAST_SECONDS:
		_fast_at = now


## `topic`: lines that share one pause. An ending is always told, and nothing after it.
func narrate(key: StringName, topic: StringName = &"", pause: float = WARN_SECONDS, always: bool = false) -> void:
	if not PALETTE.LINES.has(key):
		return
	var now: float = clock.call()
	topic = key if topic == &"" else topic
	if always:
		_waiting.clear()
	elif now - _told_at.get(topic, -INF) < pause or _waiting.any(func(line: Dictionary) -> bool: return line["always"] or line["topic"] == topic):
		return
	var at: float = now + LEADS.get(key, 0.0)
	_waiting.append({"key": key, "topic": topic, "at": at, "until": INF if always else at + WAIT_SECONDS, "always": always})
	tick()


## Says the narrator line whose time has come.
func tick() -> void:
	var now: float = clock.call()
	if now >= _bell_at:
		_bell_at = INF
		answer(BELL)
	_waiting = _waiting.filter(func(line: Dictionary) -> bool: return now <= line["until"])
	if (_narrating and now < _ends_at) or not allowed.call():
		return
	for line: Dictionary in _waiting:
		if now >= line["at"]:
			_waiting.erase(line)
			_told_at[line["topic"]] = now
			_narrating = true
			_say(line["key"], ENDING_DB if line["always"] else NARRATOR_DB)
			return


## Everything stops and nothing waits.
func hush() -> void:
	if _player.playing:
		_player.stop()
	_ends_at = -INF
	_narrating = false
	_bell_at = INF
	_pick = &""
	_waiting.clear()


func _say(key: StringName, gain: float) -> void:
	var ids: Array = PALETTE.LINES[key]
	if ids.size() > 1:
		ids = ids.filter(func(id: String) -> bool: return id != _last_of.get(key, ""))
	var id: String = ids.pick_random()
	_last_of[key] = id
	var stream: AudioStream = _stream(id)
	if stream == null:
		return
	_ends_at = clock.call() + stream.get_length()
	_player.stream = stream
	_player.volume_db = gain
	_player.play()


# --- Files ---

## Null when the file is missing: that line stays silent.
static func _stream(id: String) -> AudioStream:
	if not _streams.has(id):
		var path: String = PALETTE.FOLDER + id + ".ogg"
		_streams[id] = load(path) if ResourceLoader.exists(path) else null
	return _streams[id]


## A few in every frame from the start of the match, so no first word stutters.
func _load_some() -> void:
	var start: int = Time.get_ticks_usec()
	while not _to_load.is_empty() and Time.get_ticks_usec() - start < LOAD_USEC:
		_stream(_to_load.pop_back())
		slowest_load_usec = maxi(slowest_load_usec, Time.get_ticks_usec() - start)


# --- Picks and orders ---

## "warriors", "army", "villagers", "scout" ... or "" for those who say nothing.
## Only your own: a picked enemy does not answer.
static func who(units: Array) -> StringName:
	var soldiers: int = 0
	var kind: StringName = &""
	var others: StringName = &""
	for unit: Variant in units:
		if not is_instance_valid(unit) or not unit is UnitBase or unit.player_owner != 0:
			continue
		if KIND_OF.has(unit.unit_type):
			soldiers += 1
			kind = KIND_OF[unit.unit_type] if kind in [&"", KIND_OF[unit.unit_type]] else &"army"
		elif unit.unit_type == T.VILLAGER:
			others = &"villagers"
		elif unit.unit_type == T.SCOUT and others == &"":
			others = &"scout"
	if soldiers > 0:
		return &"army" if soldiers >= CROWD else kind
	return others


## Somebody new among the picked answers, unless an order follows at once: an
## army button that is dragged onto the map picks and sends in one move.
func _on_selection_changed(selected: Array[Node2D]) -> void:
	var nobody_new: bool = selected.all(func(unit: Node2D) -> bool: return unit in _known)
	_known = selected.duplicate()
	# Those who come back to the hand after a Scout was sent say nothing new.
	if nobody_new or main.game_map.selection_mgr.is_selection_cleanup() or main.game_map.selection_mgr.gives_back:
		return
	_pick = who(selected)
	_answer_pick.call_deferred()


func _answer_pick() -> void:
	if _pick != &"":
		answer(StringName(_pick + "_pick"))
	_pick = &""


func _on_order_given(order: TapRules.Order, target: Node2D) -> void:
	_pick = &""
	var key: StringName = order_key(who(main.game_map.selection_mgr.selected), order, target)
	if key != &"" and not (order == TapRules.Order.GATHER and main.game_map.selection_mgr._was_refused(target)):
		answer(key)


static func order_key(speaker: StringName, order: TapRules.Order, target: Node2D) -> StringName:
	const O := TapRules.Order
	match speaker:
		&"":
			return &""
		&"scout":
			return &"scout_sent" if order in [O.WALK, O.MARCH, O.NEXT] else &""
		&"villagers":
			match order:
				O.GATHER:
					var kind: Variant = target.get("resource_type") if is_instance_valid(target) else null
					return StringName("villagers_" + (kind if kind in ["wood", "gold"] else "food"))
				O.WORK:
					var site: bool = target is BuildingBase and target.state == BuildingBase.State.CONSTRUCTING
					return &"villagers_build" if site else &"villagers_repair"
				O.WALK, O.SHELTER:
					return &"villagers_go"
			return &""
	match order:
		O.MARCH, O.NEXT, O.SHELTER:
			return StringName(speaker + "_march")
		O.ATTACK, O.STORM:
			return StringName(speaker + "_attack")
		O.RUN, O.BACK:
			return StringName(speaker + "_run")
	return &""


# --- News ---

## The words of a defeat are longer than the moment before its clip.
func _on_game_over(winner: int) -> void:
	hush()
	if winner == 0 or not MATCH_CINEMA.is_ready(MATCH_CINEMA.name_for(false)):
		narrate(&"narrator_victory" if winner == 0 else &"narrator_defeat", &"", 0.0, true)


func _look() -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	var seen: Dictionary = _read()
	var step: float = seen["time"] - _was.get("time", -INF)
	if step >= 0.0 and step <= JUMP_SECONDS:
		if seen["bell"] and not _was["bell"]:
			_bell_at = clock.call() + LEADS[BELL]
		for key: StringName in news(_was, seen):
			narrate(key, &"", HOMES_SECONDS if key == &"narrator_homes_needed" else WARN_SECONDS)
		_warn(seen["hit"])
	_was = seen


## A raid that goes on is told once: every hit makes its pause start again.
func _warn(hit: StringName) -> void:
	if hit == &"":
		return
	var now: float = clock.call()
	if now - _told_at.get(RAID, -INF) < WARN_SECONDS:
		_told_at[RAID] = now
	else:
		narrate(hit, RAID)


## What changed between two looks, the most pressing first.
static func news(was: Dictionary, now: Dictionary) -> Array[StringName]:
	var found: Array[StringName] = []
	if now["our_low"] > was["our_low"]:
		found.append(&"narrator_our_center_falling")
	if now["minute"] != was["minute"] and now["minute"] >= 0:
		found.append(&"narrator_minute_ours" if now["minute"] == 0 else &"narrator_minute_theirs")
	if was["asleep"] and not now["asleep"]:
		found.append(&"narrator_site_open")
	if now["site"] != was["site"]:
		if now["site"] == 0:
			found.append(&"narrator_site_ours")
		elif now["site"] == 1:
			found.append(&"narrator_site_theirs")
		elif was["site"] == 0:
			found.append(&"narrator_site_lost")
	if now["flag"] and not was["flag"]:
		found.append(&"narrator_white_flag")
	if now["their_low"] > was["their_low"]:
		found.append(&"narrator_their_center_falling")
	if now["age"] > was["age"]:
		found.append(StringName("narrator_age_%d" % now["age"]))
	if now["rival_age"] > was["rival_age"]:
		found.append(&"narrator_enemy_age")
	if now["shrines"] > was["shrines"]:
		found.append(&"narrator_shrine_ours")
	if now["homes_full"] and not was["homes_full"]:
		found.append(&"narrator_homes_needed")
	return found


func _read() -> Dictionary:
	var site: Variant = main.game_map.sacred_site
	var status: Dictionary = site.get_status() if is_instance_valid(site) else {}
	var owner: int = status.get("owner", -1)
	var asleep: bool = status.get("wake_remaining", 0.0) > 0.0
	if owner != _minute or status.get("remaining", INF) > MINUTE_AGAIN:
		_minute = -1
	if owner >= 0 and status["clock_ticking"] and status["remaining"] <= LAST_MINUTE and status["remaining"] >= MINUTE_TOLD:
		_minute = owner
	var flag: Node = main.get_node_or_null("WhiteFlag")
	return {
		"time": GameManager.game_time,
		"age": GameManager.get_player_age(0),
		"rival_age": GameManager.get_player_age(1),
		# Before it opens it only pays: nobody holds it yet.
		"site": -1 if asleep else owner,
		"asleep": asleep,
		"minute": _minute,
		"shrines": main.game_map.shrines.filter(func(shrine: Variant) -> bool: return is_instance_valid(shrine) and shrine.owning_player == 0).size(),
		"flag": flag != null and flag.offered,
		"our_low": _count_low(0),
		"their_low": _count_low(1),
		"homes_full": _are_homes_full(),
		"bell": _towns(0).any(func(town: BuildingBase) -> bool: return town.bell_active),
		"hit": _find_hit(),
	}


func _towns(owner: int) -> Array:
	return main._player_buildings[owner].filter(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and entry.building_type == BuildingData.BuildingType.TOWN_CENTER and entry.state == BuildingBase.State.ACTIVE)


## Town Centers about to fall. The rival's only while you see it.
func _count_low(owner: int) -> int:
	var count: int = 0
	for town: BuildingBase in _towns(owner):
		var id: int = town.get_instance_id()
		var part: float = float(town.hp) / maxf(1.0, town.max_hp)
		if part > SAFE_HEALTH:
			_low.erase(id)
		elif part < LOW_HEALTH and (owner == 0 or main.game_map.is_entity_visible_to_player(town, 0)):
			_low[id] = true
		count += int(_low.has(id))
	return count


## Nobody new fits in, more would be allowed, and no House is on its way.
func _are_homes_full() -> bool:
	var places: int = int(GameManager.players[0]["population_cap"])
	if GameManager.get_committed_population(0) < places or places >= GameManager.get_player_population_limit(0):
		return false
	return not main._player_buildings[0].any(func(entry: Variant) -> bool:
		return is_instance_valid(entry) and entry.state == BuildingBase.State.CONSTRUCTING and int(BuildingData.get_building_stats(entry.building_type).get("pop_provided", 0)) > 0)


## A villager, or a building near a Town Center, that lost health since the last
## look. Soldiers are meant to fight, and a boar is no enemy.
func _find_hit() -> StringName:
	var health: Dictionary[int, float] = {}
	var hit: StringName = &""
	var towns: Array = _towns(0)
	for entry: Variant in main._player_buildings[0] + main._player_units[0]:
		if not is_instance_valid(entry) or not (entry is BuildingBase or entry is Villager):
			continue
		var id: int = entry.get_instance_id()
		health[id] = entry.hp
		if entry.hp >= _health.get(id, 0.0):
			continue
		if entry is Villager:
			if entry.get("wildlife_hit") != true:
				hit = &"narrator_villagers_attacked"
		elif hit == &"" and towns.any(func(town: BuildingBase) -> bool:
				return Vector2(main.game_map.world_to_tile(town.global_position)).distance_to(main.game_map.world_to_tile(entry.global_position)) <= TOWN_TILES):
			hit = &"narrator_town_attacked"
	_health = health
	return hit
