extends "res://tools/deck_fixture.gd"
## Where one builds and what one builds first can be seen and is taught: the
## step of the first match, the two lessons, the plates on the map and the gift
## on the cards.

const B := BuildingData.BuildingType
const Stage := GuidedStart.Stage

var guide: GuidedStart
var _orders: BuildOrders


func _init() -> void:
	case_name = "place_lessons"
	screen = Vector2i(867, 669)


func boot() -> bool:
	SkirmishData.town_only = false
	GameManager.guided_opening_enabled = true
	GameManager.lessons_left.clear()
	if not await super():
		return false
	guide = main.deck_orders.handlers[&"start"]
	_orders = main.deck_orders.handlers[&"build"]
	return true


func run_cases() -> void:
	guide.visit.call_off()
	await _the_step()
	await _in_the_hand()
	await _the_lesson_later()
	await _what_first()
	await _a_camp()
	await _the_guide()


## Build, House, the gold square: each named when the one before is done.
func _the_step() -> void:
	map.selection_mgr.deselect_all()
	guide._told.assign(GuidedStart.MOMENTS)
	guide._won_told = true
	guide._go_on(Stage.WHERE)
	await look_at_place(tc.global_position + Vector2(-900, 500))
	await wait(0.6)
	expect(line() == "A House helps the Barracks beside it. Tap Build, then House." and card(&"pad:build").pointed, "the step begins: %s" % line())
	tap(&"pad:build")
	await wait(0.6)
	expect(line() == "Tap House. Then you choose its place." and card(&"build:house").pointed, "the open row: %s" % line())
	tap(&"build:house")
	await wait(1.4)
	var offer: Dictionary = _orders.fresh.offer
	expect(line() == "Tap the gold square: beside a House the Barracks trains 25% faster." and not offer.is_empty(), "the square: %s %s" % [line(), offer])
	if offer.is_empty():
		return
	var place: Vector2 = _orders.sites.center_of(B.HOUSE, offer["tile"])
	expect(guide.beacon.visible and guide.beacon.global_position == place and _orders.is_in_sight(place), "the view did not go to the square, or no arrow over it")
	expect(_orders.marks.plates.size() == 1 and _orders.marks.plates[0]["text"] == "+25%", "the square does not say what it brings: %s" % [_orders.marks.plates])
	await _picture("square")
	tap_at(screen_of(place))
	await wait(0.6)
	expect(guide._places.is_pair_known() and main._guided_stage == Stage.HOW_TO_WIN, "the tap ends the step: %s" % line())
	expect(not guide.beacon.visible, "the arrow stays")
	await _picture("pair")
	guide._go_on(Stage.FREE_PLAY)
	expect(FirstLessons.PAIR not in GameManager.lessons_left and FirstLessons.FIRST in GameManager.lessons_left, "what he has done comes again: %s" % [GameManager.lessons_left])
	GameManager.lessons_left.clear()
	deck.close_bar()
	for building: BuildingBase in main._player_buildings[0].duplicate():
		if building.building_type == B.HOUSE:
			building.complete_instantly()
	await wait(0.4)
	expect(_orders._helped.size() == 1, "nobody saw that the Barracks is helped now")


## A plate over everything the building in the hand would help.
func _in_the_hand() -> void:
	give(3000)
	GameManager.players[0].age = 2
	_put(B.FARM, _orders.sites.near_home(B.FARM))
	await look_at_place(tc.global_position)
	deck.open_bar(&"build")
	await wait(0.5)
	expect(_orders.marks.links.size() == 1 and _orders.marks.plates.size() == 1, "the open row does not show the pair that stands: %d" % _orders.marks.links.size())
	touch(0, center(&"build:camp"), true)
	var free: Vector2 = get_viewport().get_visible_rect().size * Vector2(0.5, 0.3)
	for part: int in 8:
		move(0, center(&"build:camp").lerp(free, part / 8.0), center(&"build:camp").lerp(free, (part + 1) / 8.0))
		await frames(1)
	expect(_orders._dragged == &"build:camp" and _orders.marks.plates.any(func(plate: Dictionary) -> bool: return plate["text"] == "+20%"), "the Farm does not call the Camp: %s" % [_orders.marks.plates])
	await _picture("camp_in_hand")
	touch(0, card(&"build:camp").get_global_rect().get_center(), false)
	await wait(0.4)
	deck.close_bar()
	await wait(0.8)


## Whoever has finished the first match gets the same as a lesson.
func _the_lesson_later() -> void:
	expect(guide._places.pair().is_empty(), "he knows it, and is told: %s" % guide._places.pair())
	for building: BuildingBase in main._player_buildings[0].duplicate():
		if building.building_type == B.HOUSE:
			building.take_damage(1000000)
	await step(2.0)
	GameManager.lessons_left.assign([FirstLessons.PAIR])
	guide._places._searched_at = -PlaceLessons.SEARCH_MSEC
	guide._lesson_wait = 0.0
	await _lesson_begins()  # The fallen House was a raid for a while.
	expect(line() == "A House helps the Barracks beside it. Tap Build, then House." and GameManager.lessons_left.is_empty(), "the lesson: %s" % line())
	tap(&"pad:build")
	await wait(0.5)
	tap(&"build:house")
	await wait(1.2)
	expect(line().begins_with("Tap the gold square") and guide.beacon.visible, "its second half: %s" % line())
	tap(LessonPlate.BUTTON)
	await wait(0.5)
	expect(not deck.panel(&"start").visible and not guide.beacon.visible, "OK does not close it: %s" % line())
	deck.close_bar()
	for building: BuildingBase in main._player_buildings[0].duplicate():
		if building.building_type == B.HOUSE:
			building.complete_instantly()
	await wait(0.8)


func _lesson_begins() -> void:
	for look: int in 150:
		if line() == guide._text and line() != "":
			return
		await wait(0.2)


## The three cards wear a gift until one of them is on its way.
func _what_first() -> void:
	give(3000)
	GameManager.lessons_left.assign([FirstLessons.FIRST])
	guide._lesson_wait = 0.0
	await _lesson_begins()
	expect(line() == "Your first Range, Stable or Smithy brings a gift. Tap Build." and card(&"pad:build").pointed, "the lesson: %s" % line())
	tap(&"pad:build")
	await wait(0.6)
	expect(line() == PlaceLessons.GIFTS, "in the open row: %s" % line())
	expect(card(&"build:range").gift and card(&"build:stable").gift and not card(&"build:barracks").gift and not card(&"build:house").gift, "the wrong cards wear the gift")
	await _picture("gifts")
	tap(&"build:range")
	await wait(0.6)
	expect(guide._lesson.is_empty() and not card(&"build:range").gift and not card(&"build:stable").gift, "the first is on its way, and the gift is still offered: %s" % line())
	deck.close_bar()
	await wait(0.5)
	deck.open_bar(&"upgrades")
	await wait(0.5)
	expect(deck.panel(&"upgrades").cards.values().all(func(each: DeckCard) -> bool: return not each.gift), "Attack still promises it")
	deck.close_bar()
	await wait(0.5)


## The line of a Camp ends at what it will serve, and only where it saves a way.
func _a_camp() -> void:
	var sites: BuildSites = _orders.sites
	var mine: ResourceNode = null
	for source: Variant in map.resource_nodes.values():
		if is_instance_valid(source) and source.resource_type == "gold" and source.remaining > 0 and not sites.has_drop_off(map.world_to_tile(source.global_position), "gold", 12):
			mine = source
			break
	expect(mine != null, "no gold away from home")
	if mine == null:
		return
	var spot: Vector2i = map.world_to_tile(mine.global_position)
	place(UnitData.UnitType.SCOUT, 0, mine.global_position + Vector2(60, 60))
	await step(1.5)
	var tile: Vector2i = spot + Vector2i(3, 0)
	expect(sites.sources_at(B.RESOURCE_CAMP, tile).has("gold"), "a Camp beside gold: %s" % sites.sources_at(B.RESOURCE_CAMP, tile))
	expect(sites.sources_at(B.HOUSE, tile).is_empty(), "a House serves nothing")
	_put(B.RESOURCE_CAMP, spot + Vector2i(2, 0))
	expect(not sites.sources_at(B.RESOURCE_CAMP, tile + Vector2i(1, 0)).has("gold"), "a second Camp behind the first saves nothing")


func _the_guide() -> void:
	for row: Array in PlaceLegend.rows():
		expect(row[0] != null and row[1] != null and row[2] != "", "the Guide has no picture of %s" % row[2])
	main.hud._toggle_hotkey_panel()
	await frames(4)
	for scroll: ScrollContainer in main.hud._hotkey_panel.find_children("*", "ScrollContainer", true, false) + main.hud._hotkey_panel.get_parent().find_children("*", "ScrollContainer", true, false):
		scroll.scroll_vertical = 215
	await frames(4)
	await _picture("guide")
	expect(main.hud._hotkey_panel.find_child("PlaceLegend", true, false) != null, "the Guide does not show the pairs")
	main.hud.close_secondary_surface()


func _put(type: int, tile: Vector2i) -> void:
	(main._spawn_building(type, 0, tile) as BuildingBase).complete_instantly()


## For the eye, with --out=<folder> and a display.
func _picture(title: String) -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%d_%s.png" % [arg.trim_prefix("--out="), screen.x, title])
