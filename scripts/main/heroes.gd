extends Node
## Soldiers who earn a name. A few kills, and he heals, wears a star and is
## called something, until he falls. At most three live on each side. Only the
## authority decides; a client gets the names and the news with its snapshots.

## Archers strike first and from safety, so they need more.
const KILLS_NEAR := 3
const KILLS_FAR := 5
const LIVING := 3
const SECTION := "heroes"
## Between two lines about names.
const GAP_SECONDS := 10.0
## A line that could not be told for so long is dropped. Your own fall is not.
const STALE_SECONDS := 30.0
## Online a snapshot can be skipped, so the last few events ride along.
const KEPT_EVENTS := 4
const RISE_SECONDS := 0.7
const NEVER: Array[int] = [UnitData.UnitType.VILLAGER, UnitData.UnitType.SCOUT, UnitData.UnitType.SIEGE, UnitData.UnitType.TRADER]
## Later ones are more important.
enum News { THEIR_NAME, MY_NAME, THEIR_FALL, MY_FALL }

const NAMES: Dictionary[int, Array] = {
	CivilizationData.Civilization.VERDANT_LEAGUE: ["Will", "Hal", "Tom", "Ned", "Wat", "Rob", "Jack", "Sam", "Ralph", "Giles", "Hugh", "Walt",
		"Colin", "Alan", "Piers", "Dob", "Jem", "Kit", "Nick", "Miles", "Roger", "Osbert", "Wilkin", "Jenkin"],
	CivilizationData.Civilization.CROWNLANDS: ["Hugo", "Remy", "Luc", "Jean", "Guy", "Yvon", "Alain", "Gaston", "Thierry", "Arnaud", "Bastien", "Colas",
		"Didier", "Etienne", "Fabrice", "Gilles", "Henri", "Jules", "Marcel", "Noel", "Raoul", "Robin", "Olivier", "Perrin"],
	CivilizationData.Civilization.SUNSTRIDE_CLANS: ["Batu", "Temur", "Bora", "Orda", "Altan", "Baatar", "Bold", "Chuluun", "Dorji", "Erden", "Ganbold", "Munkh",
		"Naran", "Nergui", "Ochir", "Sukh", "Togan", "Tulga", "Bayar", "Boke", "Delger", "Enkh", "Jargal", "Zorig"],
}

var main: Node
## How many names each side has used up.
var _given: Array[int] = [0, 0]
## The one line that waits to be told: {news, name, kills, place}, or {}.
var _waiting: Dictionary = {}
var _waited: float = 0.0
var _quiet_left: float = 0.0
var _told: String = ""
var _told_my_fall: bool = false
## On a match server, for each seat: [number, news, name, kills, x, y, match time].
var _events: Array[Array] = [[], []]
var _event_count: Array[int] = [0, 0]
var _heard: int = 0


static func install(target_main: Node) -> Node:
	var heroes: Node = load("res://scripts/main/heroes.gd").new()
	heroes.name = "Heroes"
	heroes.main = target_main
	target_main.add_child(heroes)
	target_main.ext.register_save(SECTION, heroes._capture, heroes._restore)
	target_main.ext.register_snapshot(SECTION, heroes._events_for, heroes._hear_snapshot)
	return heroes


func _process(delta: float) -> void:
	# The lane counts real time at any game speed.
	advance(delta / maxf(0.01, Engine.time_scale))


## Main calls this once the kill is counted.
func note_kill(soldier: UnitBase) -> void:
	if _has_earned(soldier) and _count_living(soldier.player_owner) < LIVING:
		_give_name(soldier)


## Main calls this after the unit has left its owner's list.
func note_fall(unit: UnitBase) -> void:
	if unit.hero_name.is_empty():
		return
	_announce(unit, true)
	var next: UnitBase = null
	for other: Variant in main._player_units[unit.player_owner]:
		if is_instance_valid(other) and _has_earned(other) and (next == null or other.kills > next.kills):
			next = other
	if next != null and _count_living(unit.player_owner) < LIVING:
		_give_name(next)


## The names of one side in the order of this match. Two sides of one kingdom
## read the same list from both ends.
func names_for(owner_id: int) -> Array:
	var names: Array = NAMES[CivilizationData.for_player(owner_id)].duplicate()
	var dice := RandomNumberGenerator.new()
	dice.seed = hash(main.game_map.map_seed)
	for index: int in range(names.size() - 1, 0, -1):
		var other: int = dice.randi_range(0, index)
		var kept: String = names[index]
		names[index] = names[other]
		names[other] = kept
	if owner_id == 1:
		names.reverse()
	return names


## Tells what waits, once the fight you watch is over and the last line is old.
## Your own fall is told at once, and only another one makes it wait.
func advance(seconds: float) -> void:
	_quiet_left = maxf(0.0, _quiet_left - seconds)
	if _waiting.is_empty() or GameManager.current_state != GameManager.GameState.PLAYING:
		return
	var event: Dictionary = _waiting
	var my_fall: bool = event.news == News.MY_FALL
	if (_quiet_left > 0.0 and (_told_my_fall or not my_fall)) or (main._fight_report.watching and not my_fall):
		_waited += seconds
		if _waited > STALE_SECONDS and not my_fall:
			_waiting = {}
		return
	_waiting = {}
	var man: UnitBase = _find(event)
	if man == null and event.news == News.THEIR_NAME:
		return
	_quiet_left = GAP_SECONDS
	_told_my_fall = my_fall
	if man != null:
		event.kills = man.kills
	if not _told.is_empty():
		main.hud.dismiss_notification(_told)
	_told = line(event)
	main.hud.show_notification(_told, KingdomTheme.RUST if event.news == News.MY_FALL else KingdomTheme.TEAL, 0.0, _look_at.bind(event))


static func line(event: Dictionary) -> String:
	match event.news:
		News.MY_FALL:
			return "%s fell. %d kills." % [event.name, event.kills]
		News.THEIR_FALL:
			return "You beat %s. He had %d kills." % [event.name, event.kills]
		News.MY_NAME:
			return "%s has %d kills" % [event.name, event.kills]
	return "%s, one of theirs, has %d kills" % [event.name, event.kills]


func _has_earned(unit: UnitBase) -> bool:
	return unit.kills >= (KILLS_FAR if unit.unit_type == UnitData.UnitType.ARCHER else KILLS_NEAR) and unit.hero_name.is_empty() and unit.current_state != UnitBase.State.DEAD and unit.unit_type not in NEVER


func _count_living(owner_id: int) -> int:
	var count: int = 0
	for unit: Variant in main._player_units[owner_id]:
		if is_instance_valid(unit) and not unit.hero_name.is_empty() and unit.current_state != UnitBase.State.DEAD:
			count += 1
	return count


func _give_name(soldier: UnitBase) -> void:
	var side: int = soldier.player_owner
	var names: Array = names_for(side)
	if _given[side] >= names.size():
		return
	soldier.hero_name = names[_given[side]]
	_given[side] += 1
	soldier.heal(soldier.max_hp)
	_announce(soldier, false)


## His own side knows him, and the other while it sees him.
func _is_known_to(unit: UnitBase, seat: int) -> bool:
	return unit.player_owner == seat or (main.game_map.is_entity_visible_to_player(unit, seat) and not Garrison.hidden_from_enemy(unit))


func _announce(unit: UnitBase, fell: bool) -> void:
	for seat: int in ([0, 1] if NetworkSession.server_mode else [0]):
		if not _is_known_to(unit, seat):
			continue
		var mine: bool = unit.player_owner == seat
		var news: News = (News.MY_FALL if mine else News.THEIR_FALL) if fell else (News.MY_NAME if mine else News.THEIR_NAME)
		if not NetworkSession.server_mode:
			_hear({"news": news, "name": unit.hero_name, "kills": unit.kills, "place": unit.global_position})
			continue
		_event_count[seat] += 1
		_events[seat].append([_event_count[seat], news, unit.hero_name, unit.kills, roundf(unit.global_position.x), roundf(unit.global_position.y), snappedf(GameManager.game_time, 0.1)])
		if _events[seat].size() > KEPT_EVENTS:
			_events[seat].pop_front()


## The more important line wins, and of two alike the newer.
func _hear(event: Dictionary) -> void:
	if event.news in [News.MY_NAME, News.THEIR_NAME]:
		_celebrate(_find(event))
	if _waiting.is_empty() or event.news >= _waiting.news:
		_waiting = event
		_waited = 0.0


func _celebrate(man: UnitBase) -> void:
	if man == null or not man.is_visible_in_tree():
		return
	if not GameManager.reduced_motion:
		man.star_rise = 0.0
		# On this node: the units of an online match do not run by themselves.
		create_tween().tween_property(man, "star_rise", 1.0, RISE_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	VFX.building_complete(get_tree(), man.global_position + Vector2(0.0, man.get_health_bar_y() * 0.5))
	if man.player_owner == 0 and AudioManager.is_source_visible(man):
		AudioManager.play_ui("research_complete")


## The living man an event is about, if you may know where he is.
func _find(event: Dictionary) -> UnitBase:
	var side: int = 0 if event.news in [News.MY_NAME, News.MY_FALL] else 1
	for unit: Variant in main._player_units[side]:
		if is_instance_valid(unit) and unit.hero_name == event.name and _is_known_to(unit, 0):
			return unit
	return null


func _look_at(event: Dictionary) -> void:
	var man: UnitBase = _find(event)
	main._on_minimap_clicked(man.global_position if man != null else event.place)


# --- Online ---

func _events_for(seat: int) -> Variant:
	return null if _events[seat].is_empty() else _events[seat]


func _hear_snapshot(data: Variant) -> void:
	if not data is Array:
		return
	for entry: Variant in data:
		if not entry is Array or entry.size() != 7 or int(entry[0]) <= _heard:
			continue
		_heard = int(entry[0])
		# Whoever comes back to a match does not hear old news.
		if GameManager.game_time - float(entry[6]) <= GAP_SECONDS:
			_hear({"news": int(entry[1]), "name": str(entry[2]), "kills": int(entry[3]), "place": Vector2(float(entry[4]), float(entry[5]))})


# --- Saves ---

func _capture(codec: RefCounted) -> Dictionary:
	var named: Array = []
	for units: Array in main._player_units:
		for unit: Variant in units:
			if is_instance_valid(unit) and not unit.hero_name.is_empty() and unit.current_state != UnitBase.State.DEAD:
				named.append([codec.track(unit), unit.hero_name])
	return {"given": _given.duplicate(), "named": named}


func _restore(saved: Dictionary, codec: RefCounted) -> void:
	var given: Variant = saved.get("given")
	if given is Array and given.size() == 2:
		for side: int in 2:
			_given[side] = maxi(0, int(given[side]))
	var named: Variant = saved.get("named")
	if not named is Array:
		return
	for entry: Variant in named:
		if entry is Array and entry.size() == 2:
			var unit: UnitBase = codec.decode({"$ref": entry[0]}) as UnitBase
			if unit != null and entry[1] in NAMES[CivilizationData.for_player(unit.player_owner)]:
				unit.hero_name = entry[1]
