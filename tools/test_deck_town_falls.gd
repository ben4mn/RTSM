extends "res://tools/deck_fixture.gd"
## A Town Center falls and another one still stands: a fanfare, and how many are left. The
## last one ends the match as before.

const T := UnitData.UnitType
const S := UnitBase.State
const B := BuildingData.BuildingType
const NO_TOWNS: Array = [[0, 0], [0, 0]]

var _field: FieldOrders
var _their_town: BuildingBase


func _init() -> void:
	screen = Vector2i(867, 669)
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_town_falls"
	_field = main.deck_orders.handlers[&"field"]
	_their_town = main._player_buildings[1].filter(func(entry: BuildingBase) -> bool: return entry.building_type == B.TOWN_CENTER)[0]
	await _theirs_while_they_fight()
	await _a_site_is_no_town()
	await _where_the_next_one_is()
	await _two_at_once()
	await _yours()
	await _what_the_server_tells()
	await _the_last_one()


## Soldiers in hand raze it, some of them still on their way: news, also in the fight, and
## nobody says "Route blocked".
func _theirs_while_they_fight() -> void:
	var town: BuildingBase = _town(1, tc_tile() + Vector2i(14, -14))
	var men: Array[Node2D] = []
	for index: int in 6:
		men.append(place(T.INFANTRY, 0, town.global_position + Vector2(-60 - index * 45, 110 + index * 10)))
	await look_at_place(town.global_position)
	await wait(0.6)
	main.deck_orders.refresh()
	map.selection_mgr.select_many(men)
	await frames(3)
	tap_at(screen_of(town.global_position + Vector2(0, 30)))
	expect(men.all(func(man: UnitBase) -> bool: return man.attack_building_target == town), "fixture: %d attack it, '%s'" % [men.filter(func(man: UnitBase) -> bool: return man.attack_building_target == town).size(), line()])
	map.selection_mgr.select_many(men)
	await step_until(func() -> bool: return men.any(func(man: UnitBase) -> bool: return man.current_state == S.ATTACKING), 6.0)
	_quiet()
	town.take_damage(town.hp)
	expect(await _is_told("Their Town Center fell / 1 more stands"), "their Town Center falls and the notices say %s" % [notices()])
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "the match is over although one stands")
	var said: Array[String] = []
	for turn: int in 20:
		await wait(0.1)
		if line() not in said:
			said.append(line())
	expect(not said.any(func(text: String) -> bool: return text.begins_with("Route blocked")), "as it falls the line says %s" % [said])
	# Where they walk by themselves afterwards is no order of yours (small 6:07 in round 13).
	map.selection_mgr.select_many(men)
	men[0]._on_navigation_unreachable(men[0].global_position)
	expect(not line().begins_with("Route blocked"), "a man finds no way after it has fallen: '%s'" % line())
	tap_at(open_ground())
	map.selection_mgr.select_many(men)
	men[0]._on_navigation_unreachable(men[0].global_position)
	expect(line().begins_with("Route blocked"), "a man finds no way where you sent him: '%s'" % line())
	remove(men)


## A site that burns down is no town.
func _a_site_is_no_town() -> void:
	await _wait_for_silence()
	var site: BuildingBase = main._spawn_building(B.TOWN_CENTER, 1, tc_tile() + Vector2i(14, -14))
	site.state = BuildingBase.State.CONSTRUCTING
	site.build_progress = 0.5
	site._destroy()
	await wait(0.6)
	expect(not _tells("Town Center fell"), "a site of theirs burns down: %s" % [notices()])


## A tap leads to the next one, but only when you have seen it.
func _where_the_next_one_is() -> void:
	await _wait_for_silence()
	var town: BuildingBase = _town(1, tc_tile() + Vector2i(14, -14))
	var scout: UnitBase = place(T.SCOUT, 0, town.global_position + Vector2(-120, 60))
	await look_at_place(town.global_position)
	await wait(0.8)
	expect(_known() == 1, "fixture: one knows %d of their towns" % _known())
	town._destroy()
	expect(await _is_told("Their Town Center fell / 1 more stands"), "the second time the notices say %s" % [notices()])
	await wait(1.2)
	expect(_known() == 0, "fixture: one still knows %d of their towns" % _known())
	var view: Vector2 = map.camera.position
	tap(_news())
	expect(line() == "You have not found it yet." and map.camera.position == view, "a tap for a town one has not seen: '%s'" % line())
	map.fog_of_war.reveal_all()
	map.remember_visible_building(_their_town)
	await wait(0.8)
	tap(_news())
	await wait(0.5)
	expect(FieldOrders.tiles_between(map.camera.position, _their_town.global_position) < 8.0, "a tap leads %.0f tiles beside their town" % FieldOrders.tiles_between(map.camera.position, _their_town.global_position))
	remove([scout])


## Two fall in one moment: both are told, the second with what is left then.
func _two_at_once() -> void:
	await _wait_for_silence()
	var first: BuildingBase = _town(1, tc_tile() + Vector2i(14, -14))
	var second: BuildingBase = _town(1, tc_tile() + Vector2i(20, -20))
	first._destroy()
	expect(await _is_told("Their Town Center fell / 2 more stand"), "with two left the notices say %s" % [notices()])
	second._destroy()
	expect(await _is_told("Their Town Center fell / 1 more stands"), "right after the first one the notices say %s" % [notices()])


func _yours() -> void:
	await _wait_for_silence()
	var town: BuildingBase = _town(0, tc_tile() + Vector2i(14, -14))
	town._destroy()
	expect(await _is_told("Your Town Center fell / 1 more stands"), "yours falls and the notices say %s" % [notices()])
	expect(not _tells("Town Center lost"), "it is told twice: %s" % [notices()])
	expect(GameManager.current_state == GameManager.GameState.PLAYING, "the match is lost although one stands")


## A guest hears it from the server's numbers, which come as JSON, and after a page that
## was loaded again he does not hear it once more.
func _what_the_server_tells() -> void:
	await _wait_for_silence()
	expect(main._stats[1]["fallen_towns"] == [main._stats[0]["fallen_towns"][1], main._stats[0]["fallen_towns"][0]], "the other side hears %s, yours %s" % [main._stats[1]["fallen_towns"], main._stats[0]["fallen_towns"]])
	var numbers: Dictionary = main._stats[0].duplicate(true)
	numbers["fallen_towns"][1] = [int(numbers["fallen_towns"][1][0]) + 1, 1]
	main._stats[0] = JSON.parse_string(JSON.stringify(numbers))
	expect(await _is_told("Their Town Center fell / 1 more stands"), "from the server's numbers the notices say %s" % [notices()])
	await _wait_for_silence()
	numbers["fallen_towns"][1][0] += 1
	main._stats[0] = JSON.parse_string(JSON.stringify(numbers))
	GameManager.game_time += 60.0
	await wait(0.6)
	expect(not _tells("Town Center fell"), "after the page was loaded again: %s" % [notices()])


func _the_last_one() -> void:
	await _wait_for_silence()
	_their_town._destroy()
	await wait(0.3)
	expect(GameManager.current_state != GameManager.GameState.PLAYING and not _tells("Town Center fell"), "the last one falls: %s, state %d" % [notices(), GameManager.current_state])


# --- Helpers ---

func _town(side: int, tile: Vector2i) -> BuildingBase:
	var town: BuildingBase = main._spawn_building(B.TOWN_CENTER, side, tile)
	town.complete_instantly()
	return town


func _known() -> int:
	return (main.deck_orders.handlers[&"army"] as ArmyOrders)._their_towns().size()


func _tells(part: String) -> bool:
	return notices().any(func(text: String) -> bool: return part in text)


func _is_told(text: String) -> bool:
	for turn: int in 30:
		await wait(0.1)
		if text in notices():
			return true
	return false


## The card of that news.
func _news() -> StringName:
	return &"news:first" if card(&"news:first").is_visible_in_tree() and "Town Center" in card(&"news:first").caption else &"news:second"


func _quiet() -> void:
	_field.notices = NoticeRules.new()
	_field.get("_hits").clear()


func _wait_for_silence() -> void:
	_quiet()
	await wait(0.9)
