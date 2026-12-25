extends "res://tools/deck_fixture.gd"
## A tap on a raid leads there, and its card back again: to the view and the
## people from before. And what became of a fight nobody watched.

const T := UnitData.UnitType

var _field: FieldOrders
var _raid_card: DeckCard
var _town: BuildingBase
var _raid_at: Vector2
var _riders: Array[Node2D] = []
var _out: Vector2


func _init() -> void:
	speed = 1.0


func run_cases() -> void:
	case_name = "deck_way_back"
	_field = main.deck_orders.handlers[&"field"]
	_raid_card = card(&"field:raid")
	_town = main._spawn_building(BuildingData.BuildingType.TOWN_CENTER, 0, map.world_to_tile(tc.global_position) + Vector2i(18, -18))
	_town.complete_instantly()
	_raid_at = _town.global_position + Vector2(40, 40)
	_out = map.tile_to_world(map.world_to_tile(tc.global_position) + Vector2i(4, 6))
	for index: int in 3:
		_riders.append(place(T.CAVALRY, 0, _out + Vector2(index * 24, 0)))
	await _back_again()
	await _those_who_went()
	await _it_goes_by_itself()
	await _another_raid()
	await _the_raid_he_watched()
	await _it_was_won()


func _back_again() -> void:
	var guard: UnitBase = place(T.INFANTRY, 0, _raid_at + Vector2(-60, 10))
	var raider: UnitBase = place(T.INFANTRY, 1, _raid_at)
	for unit: UnitBase in [guard, raider]:
		unit.damage = 0.01
	await _fly()
	expect(map.selection_mgr.selected == ([guard] as Array[Node2D]), "the soldier there is not picked")
	var there: Vector2 = map.camera.position
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption == "Back" and _raid_card.note == "to 3 soldiers" and _raid_card.look == DeckCard.Look.NORMAL, "after the flight the card says %s" % [notices()])
	# The second tap of a quick thumb, 0.4 s after the first.
	tap(&"field:raid")
	expect(map.camera.position == there, "a second quick tap leads back at once")
	await wait(0.6)
	tap(&"field:raid")
	expect(_is_home(), "Back does not lead back: %s" % map.camera.position)
	expect(map.selection_mgr.selected.size() == 3 and _riders.all(func(unit: Node2D) -> bool: return unit in map.selection_mgr.selected), "the Riders are not in the hand again")
	expect(line() == "3 picked.", "the line still speaks of the raid: %s" % line())
	await _quiet()
	remove([guard, raider])


## Who got another order in the meantime stays out of the hand.
func _those_who_went() -> void:
	await _fly()
	_riders[0].command_move(_out + Vector2(200, 0))
	await wait(0.8)
	expect(_raid_card.note == "to 2 soldiers", "the card counts who went elsewhere: %s" % _raid_card.note)
	tap(&"field:raid")
	expect(map.selection_mgr.selected.size() == 2 and _riders[0] not in map.selection_mgr.selected, "who was sent elsewhere is picked again")
	await _quiet()


func _it_goes_by_itself() -> void:
	# The player has looked back himself.
	await _fly()
	await look_at_place(_out)
	await wait(1.0)
	expect(_raid_card.caption != "Back" or not _raid_card.is_visible_in_tree(), "Back stays although he is back")
	await _quiet()
	# He picks others.
	var other: UnitBase = place(T.ARCHER, 0, _out + Vector2(-60, 0))
	await _fly()
	map.selection_mgr.select_single(other)
	await wait(1.0)
	expect(_raid_card.caption != "Back" or not _raid_card.is_visible_in_tree(), "Back stays although others are picked")
	await _quiet()
	remove([other])
	# Its time is over.
	await _fly()
	_field._back["until"] = Time.get_ticks_msec()
	await wait(1.0)
	expect(_field._back.is_empty() and (_raid_card.caption != "Back" or not _raid_card.is_visible_in_tree()), "Back stays for ever")
	await _quiet()


func _another_raid() -> void:
	await _fly()
	main.home_attacked.emit(tc.global_position + Vector2(60, 40))
	await wait(0.5)
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption.ends_with("at home") and _raid_card.look == DeckCard.Look.ALARM, "a new raid does not take the card: %s" % [notices()])
	await _quiet()


## The raid he saw before he left is no news that takes the way back.
func _the_raid_he_watched() -> void:
	await look_at_place(_out)
	main.home_attacked.emit(_out)
	await wait(0.5)
	main.home_attacked.emit(_raid_at)
	await wait(0.6)
	tap(&"field:raid")
	await wait(0.6)
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption == "Back" and _raid_card.note == "also at home", "the raid he watched takes the card: %s" % [notices()])
	await _quiet()


## Three fell at the shrine and nobody looked.
func _it_was_won() -> void:
	var shrine: Node2D = map.shrines[0]
	var guard: UnitBase = place(T.INFANTRY, 0, shrine.global_position)
	await look_at_place(_out)
	await frames(3)
	main._battlefield_feedback.report_attack("Warrior", shrine.global_position)
	await wait(0.6)
	expect(_raid_card.is_visible_in_tree(), "the fight at the shrine is not told")
	for index: int in 3:
		main._fight_report._add_fallen(1, T.INFANTRY, true, shrine.global_position)
	tap(&"field:raid")
	var name: String = ShrineBonus.name_of(shrine, map.shrines)
	expect(line() == "%s: they lost 3, you none." % (name.left(1).to_upper() + name.substr(1)), "a won fight says: %s" % line())
	expect(main._fight_report.tell_fallen(tc.global_position) == "", "a fight elsewhere is told as this one")
	remove([guard])
	await _quiet()


# --- Helpers ---

func _fly() -> void:
	map.selection_mgr.select_many(_riders)
	await look_at_place(_out)
	_field.notices.get("_seen").clear()
	main.home_attacked.emit(_raid_at)
	await wait(0.75)
	expect(_raid_card.is_visible_in_tree() and _raid_card.caption.ends_with("2nd town"), "the raid is not told: %s" % [notices()])
	tap(&"field:raid")
	expect(not _is_home(), "a tap on the raid does not go there")
	await wait(0.3)


func _is_home() -> bool:
	return map.camera.position.distance_to(_out) < 40.0


func _quiet() -> void:
	_field._hits.clear()
	_field._back = {}
	main._battlefield_feedback.fronts.clear()
	_field.notices = NoticeRules.new()
	map.selection_mgr.deselect_all()
	await wait(0.8)
