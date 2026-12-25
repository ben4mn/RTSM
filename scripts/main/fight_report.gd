extends Node
## What each fight on the field came to, told once when it is over. It also
## knows whether you are watching a fight, so that hints can wait.
## The fallen of the rival count only when you saw them fall.

const FIGHT_RADIUS := 480.0
## No blow near there for this long: the fight is over.
const QUIET_SECONDS := 6.0
const MIN_FALLEN := 3
const CHECK_SECONDS := 0.25
const LINE_SECONDS := 6.0
const SECTION := "fights"
## How fast the middle of a fight follows the blows.
const DRIFT := 0.1
const STORY := preload("res://scripts/main/match_story.gd")

var main: Node
## True while a fight of yours goes on in view, pauses between blows included.
## Everything that waits for the end of a fight asks this.
var watching: bool = false
## Each: at, place, last, down, lost, workers, raided (villagers of the rival) and
## the gold they and his buildings paid, down_value, lost_value,
## best {soldier id: {name, kills}} and, in solo, lead_before.
var _fights: Array[Dictionary] = []
var _next_check: float = 0.0
## Results still to be told, each {line, place}, and how long the one on the
## screen still has. The lane shows one message, so a second result waits.
var _results: Array[Dictionary] = []
var _line_left: float = 0.0
## Loot from before the first blow at men there: {at, place, gold}.
var _loot: Array[Dictionary] = []
## Online: rivals that left the last snapshot. Its kill count says how many died.
var _vanished: Array[Dictionary] = []


static func install(target_main: Node) -> Node:
	var report: Node = load("res://scripts/main/fight_report.gd").new()
	report.name = "FightReport"
	report.main = target_main
	target_main.add_child(report)
	target_main.ext.register_save(SECTION, report._capture, report._restore)
	return report


func _process(delta: float) -> void:
	if GameManager.current_state != GameManager.GameState.PLAYING:
		return
	# The lane counts real time at any game speed.
	tell(delta / maxf(0.01, Engine.time_scale))
	if absf(GameManager.game_time - _next_check) < CHECK_SECONDS:
		return
	_next_check = GameManager.game_time
	var view: Transform2D = get_viewport().get_canvas_transform()
	check(view.affine_inverse() * get_viewport().get_visible_rect())


## `view` is the part of the world on the screen.
func check(view: Rect2) -> void:
	for index: int in range(_fights.size() - 1, -1, -1):
		var fight: Dictionary = _fights[index]
		if GameManager.game_time - float(fight.last) >= QUIET_SECONDS:
			_fights.remove_at(index)
			var line: String = describe(fight)
			if not line.is_empty() and fight.get("told") != _count_of(fight):
				_results.append({"line": line, "place": fight.place})
				main._battlefield_feedback.settle_battle(fight.place)
			main._match_story.consider_fight(fight)
	tell(0.0)
	watching = _is_watching(view)


## Shows the next result once the one before has had its time.
func tell(seconds: float) -> void:
	_line_left = maxf(0.0, _line_left - seconds)
	if _line_left > 0.0 or _results.is_empty():
		return
	var result: Dictionary = _results.pop_front()
	_line_left = LINE_SECONDS
	main.hud.show_notification(result.line, KingdomTheme.TEAL if "Fight won" in result.line else KingdomTheme.PARCHMENT, LINE_SECONDS, _look_at.bind(result.place))


func _look_at(place: Vector2) -> void:
	_line_left = minf(_line_left, 0.5)  # A tapped line leaves the lane.
	main._on_minimap_clicked(place)


## Fights without a result yet, for the story of a match that ends in one.
func get_open_fights() -> Array[Dictionary]:
	return _fights


func _is_watching(view: Rect2) -> bool:
	for fight: Dictionary in _fights:
		if view.has_point(fight.place) and _has_fighter_near(0, fight.place):
			return true
	return false


## A unit lost health. Blows you cannot see stay unknown.
func note_hit(unit: UnitBase) -> void:
	if unit.get("wildlife_hit") != true and _is_seen(unit):
		_fight_at(unit.global_position)


## Main calls this after the unit has left its owner's list.
func note_death(unit: UnitBase) -> void:
	if unit.player_owner == 0 and unit.unit_type == UnitData.UnitType.SCOUT:
		main.hud.show_notification("Your Scout fell. Tap for a new one", KingdomTheme.RUST, 0.0, _train_scout)
	if unit.get("wildlife_hit") == true or not _is_seen(unit):
		return
	_add_fallen(unit.player_owner, unit.unit_type, STORY.is_fighter(unit), unit.global_position)


func _train_scout() -> void:
	main.deck_orders.carry_out(TrainOrders.SCOUT, {"kind": &"tap", "position": Vector2.ZERO, "count": 1}, main.deck_orders.handlers[&"train"])


## One of your soldiers struck the last blow.
func note_kill(attacker: UnitBase, defender: UnitBase) -> void:
	if attacker.player_owner != 0 or not STORY.is_fighter(defender) or not _is_seen(defender):
		return
	var best: Dictionary = _fight_at(defender.global_position).best
	var entry: Dictionary = best.get_or_add(attacker.get_instance_id(), {"kills": 0})
	entry.name = attacker.hero_name if not attacker.hero_name.is_empty() else UnitData.get_unit_name(attacker.unit_type, 0)
	entry.kills += 1


## Online: a replica left the snapshot. Your own units only leave by dying. A
## rival's may have walked out of sight, so wait for the kill count.
func note_vanished(unit: UnitBase) -> void:
	if unit.player_owner == 0:
		note_death(unit)
	elif _is_seen(unit):
		_vanished.append({"type": unit.unit_type, "fighter": STORY.is_fighter(unit), "place": unit.global_position, "health": unit.hp / maxf(1.0, unit.max_hp)})


func settle_vanished(kills: int) -> void:
	_vanished.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.health < b.health)
	for rival: Dictionary in _vanished.slice(0, maxi(0, kills)):
		_add_fallen(1, rival.type, rival.fighter, rival.place)
	_vanished.clear()


## "they lost 3, you none": what the fight at this place came to so far, or "" when
## there was none or nobody fell. It is not told again at its end.
func tell_fallen(place: Vector2) -> String:
	for fight: Dictionary in _fights:
		if place.distance_to(fight.place) <= FIGHT_RADIUS and int(fight.down) + int(fight.lost) + int(fight.workers) > 0:
			fight.told = _count_of(fight)
			var yours := PackedStringArray()
			if int(fight.lost) > 0:
				yours.append(str(fight.lost))
			if int(fight.workers) > 0:
				yours.append("%d Villager%s" % [fight.workers, "" if int(fight.workers) == 1 else "s"])
			return "they lost %s, you %s" % [str(fight.down) if int(fight.down) > 0 else "none", "none" if yours.is_empty() else " and ".join(yours)]
	return ""


static func _count_of(fight: Dictionary) -> Array:
	return [fight.down, fight.lost, fight.workers, fight.raided]


## A raid paid at this place.
func note_loot(pay: Dictionary, place: Vector2) -> void:
	var gold: int = int(pay.get("gold", 0))
	var fight: Dictionary = _open_fight(place)
	if not fight.is_empty():
		fight.gold += gold
	else:
		_loot = _loot.filter(_is_fresh)
		_loot.append({"last": GameManager.game_time, "place": place, "gold": gold})


## The line for a fight that is over, or "" when it was too small to tell. So many
## villagers of theirs, more than soldiers, make it a raid.
func describe(fight: Dictionary) -> String:
	var is_raid: bool = int(fight.raided) >= MIN_FALLEN and int(fight.raided) > int(fight.down)
	if int(fight.down) + int(fight.lost) < MIN_FALLEN and not is_raid:
		return ""
	var lost := PackedStringArray()
	if int(fight.lost) > 0 or int(fight.workers) == 0:
		lost.append("%d" % fight.lost)
	if int(fight.workers) > 0:
		lost.append("%d Villager%s" % [fight.workers, "" if int(fight.workers) == 1 else "s"])
	var losses: String = "You lost %s" % " and ".join(lost)
	if is_raid:
		# What it brought stands large, the rest small below it: all of it has to fit.
		var parts := PackedStringArray(["Raid: +%d gold" % fight.gold, "%d villagers" % fight.raided] if int(fight.gold) > 0 else ["Raid: %d villagers" % fight.raided])
		var own: int = int(fight.lost) + int(fight.workers)
		if int(fight.down) > 0:
			parts.append("You lost %d, they lost %d" % [own, fight.down])
		elif own > 0:
			parts.append("You lost %d" % own)
		return ". ".join(parts)
	var tally: String = "%s, they lost %d" % [losses, fight.down]
	if int(fight.down) == 0 or fight.down_value < fight.lost_value or not _is_ground_seen(fight.place) or _has_fighter_near(1, fight.place):
		return tally
	var best: Dictionary = {}
	if fight.has("resumed"):
		return "%s. Fight won." % tally
	for entry: Dictionary in fight.best.values():
		if int(entry.kills) > int(best.get("kills", 1)):
			best = entry
	return "%s. Fight won.%s" % [tally, " Best: %s, %d kills." % [best.name, best.kills] if not best.is_empty() else ""]


func _add_fallen(owner_id: int, unit_type: int, fighter: bool, place: Vector2) -> void:
	var fight: Dictionary = _fight_at(place)
	var value: int = 0
	for amount: int in UnitData.get_unit_cost(unit_type, owner_id).values():
		value += amount
	if owner_id == 0:
		fight.lost_value += value
		if fighter:
			fight.lost += 1
		elif unit_type == UnitData.UnitType.VILLAGER:
			fight.workers += 1
	elif fighter:
		fight.down += 1
		fight.down_value += value
	elif unit_type == UnitData.UnitType.VILLAGER:
		fight.raided += 1


## The fight going on around this place, or a new one.
func _fight_at(place: Vector2) -> Dictionary:
	var nearest: Dictionary = _open_fight(place)
	if nearest.is_empty():
		nearest = {"at": GameManager.game_time, "place": place, "down": 0, "lost": 0, "workers": 0, "raided": 0, "gold": 0, "down_value": 0, "lost_value": 0, "best": {}}
		for loot: Dictionary in _loot:
			if _is_fresh(loot) and place.distance_to(loot.place) <= FIGHT_RADIUS:
				nearest.gold += loot.gold
		_loot = _loot.filter(func(loot: Dictionary) -> bool: return place.distance_to(loot.place) > FIGHT_RADIUS)
		if not NetworkSession.is_client():
			nearest.lead_before = main._match_story.army_lead()
		_fights.append(nearest)
	nearest.place = (nearest.place as Vector2).lerp(place, DRIFT)
	nearest.last = GameManager.game_time
	return nearest


## {} when none goes on there.
func _open_fight(place: Vector2) -> Dictionary:
	var nearest: Dictionary = {}
	for fight: Dictionary in _fights:
		if _is_fresh(fight) and place.distance_to(fight.place) <= FIGHT_RADIUS and (nearest.is_empty() or place.distance_to(fight.place) < place.distance_to(nearest.place)):
			nearest = fight
	return nearest


func _is_fresh(entry: Dictionary) -> bool:
	return GameManager.game_time - float(entry.last) < QUIET_SECONDS


func _has_fighter_near(owner_id: int, place: Vector2) -> bool:
	for unit: Variant in main._player_units[owner_id]:
		if is_instance_valid(unit) and unit.current_state not in [UnitBase.State.DEAD, UnitBase.State.GARRISONED] and unit.global_position.distance_to(place) <= FIGHT_RADIUS and STORY.is_fighter(unit) and _is_seen(unit):
			return true
	return false


func _is_seen(unit: UnitBase) -> bool:
	return main.game_map.is_entity_visible_to_player(unit, 0)


func _is_ground_seen(place: Vector2) -> bool:
	return main.game_map.is_tile_visible_to_player(main.game_map.world_to_tile(place), 0)


func _capture(_codec: RefCounted) -> Dictionary:
	var open: Array[Dictionary] = []
	for fight: Dictionary in _fights:
		var saved: Dictionary = fight.duplicate()
		saved.place = [fight.place.x, fight.place.y]
		# Soldiers get new ids. Half a count would name the wrong one.
		saved.erase("best")
		open.append(saved)
	return {"open": open}


func _restore(saved: Dictionary, _codec: RefCounted) -> void:
	_fights.clear()
	var open: Variant = saved.get("open")
	if not open is Array:
		return
	for entry: Variant in open:
		if entry is Dictionary and entry.has_all(["at", "last", "down", "lost", "workers", "down_value", "lost_value"]) and entry.get("place") is Array and entry.place.size() == 2:
			var fight: Dictionary = entry.duplicate()
			fight.place = Vector2(entry.place[0], entry.place[1])
			fight.best = {}
			fight.merge({"raided": 0, "gold": 0})
			fight.resumed = true
			_fights.append(fight)
