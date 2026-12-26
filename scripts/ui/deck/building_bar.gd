class_name BuildingBar
extends DeckBar
## What the picked building makes and does. Orders go to `building:*`.
## `snapshot["building"]`: name, hp, max_hp, makes (offers), upgrades and
## specials (actions), cancel {what, type, count}, demolish, repair {note, why}, line.
## Places: 1 Demolish, or Repair while it is damaged and nobody attacks it, 2 and 3 what it makes, 4 and 5 upgrades, 6 its special
## order, 7 Cancel. A building that makes nothing has more upgrades and shows
## them in 3 and 2 as well.

const B := BuildingData.BuildingType
const MAKES := BuildingOrders.MAKES
const UPGRADES := BuildingOrders.UPGRADES
## The place of each upgrade, in the order the building lists them.
const UPGRADE_PLACES: Array[int] = [3, 4, 2, 1]
const DEMOLISH_MSEC := 600
const HEAD_WIDTH := 150.0

var _line: String = ""
var _head := Head.new()
## Card -> id of the order it shows.
var _orders: Dictionary[DeckCard, String] = {}
## Card -> the same order in Train or Upgrades.
var _elsewhere: Dictionary[StringName, StringName] = {}


func build() -> void:
	add_card(BuildingOrders.DEMOLISH, {"caption": "Demolish", "icon": CommandIcons.get_icon("clear"), "hold": DeckCard.Hold.CONFIRM,
		"hold_msec": DEMOLISH_MSEC, "visible": false, "tooltip_text": "Hold to tear this building down"})
	add_card(BuildingOrders.REPAIR, {"caption": "Repair", "icon": CommandIcons.get_icon("repair"), "visible": false})
	for id: StringName in MAKES:
		add_card(id, {"hold": DeckCard.Hold.REPEAT, "visible": false})
	for id: StringName in UPGRADES:
		add_card(id, {"visible": false, "hold": DeckCard.Hold.ONCE})
	add_card(BuildingOrders.SPECIAL, {"visible": false})
	add_card(BuildingOrders.CANCEL, {"visible": false})
	rows = [[BuildingOrders.DEMOLISH, MAKES[0], MAKES[1], UPGRADES[0], UPGRADES[1], BuildingOrders.SPECIAL, BuildingOrders.CANCEL]]
	add_child(_head)


func layout(geo: Dictionary) -> void:
	super(geo)
	var places: Array[Rect2] = DeckGeometry.bar(geo, [7])["slots"]
	cards[BuildingOrders.REPAIR].place(places[0])
	for index: int in UPGRADES.size():
		cards[UPGRADES[index]].place(places[UPGRADE_PLACES[index]])
	_head.position = line_rect.position - global_position
	_head.size = Vector2(HEAD_WIDTH, line_rect.size.y)
	# The sentence keeps to the right of the name.
	line_rect = line_rect.grow_individual(-HEAD_WIDTH - DeckGeometry.GAP, 0, 0, 0)


## A building has few cards and seven places: the free ones at the ends are the map's.
func _bands() -> Array[Array]:
	return [rows[0].filter(func(id: StringName) -> bool: return cards[id].visible)]


func refresh(snapshot: Dictionary) -> void:
	var data: Dictionary = snapshot.get("building", {})
	_line = data.get("line", "")
	if data.is_empty():
		for card: DeckCard in cards.values():
			card.visible = false
		_head.show_building("", 0, 1)
		return
	_elsewhere.clear()
	_head.show_building(data["name"], data["hp"], data["max_hp"], data["cancel"].get("what", "") == "site")
	var repair: Dictionary = data["repair"]
	cards[BuildingOrders.DEMOLISH].visible = data["demolish"] and repair.is_empty()
	cards[BuildingOrders.REPAIR].visible = not repair.is_empty()
	if not repair.is_empty():
		cards[BuildingOrders.REPAIR].apply({"note": repair["note"], "sign": CardPictures.man(UnitData.UnitType.VILLAGER), "look": DeckCard.Look.NORMAL if repair["why"] == "" else DeckCard.Look.GREY})
	for index: int in MAKES.size():
		var card: DeckCard = cards[MAKES[index]]
		card.visible = index < data["makes"].size()
		if card.visible:
			var offer: Dictionary = data["makes"][index]
			_elsewhere[MAKES[index]] = TrainOrders.id_of(offer["type"])
			card.apply(TrainBar.card_state(offer))
			card.caption = TrainBar.fitting([UnitData.get_kingdom_name(offer["type"], 0), DeckWords.unit(offer["type"])], card.size.x)
			card.accessibility_name = card.caption
	for index: int in UPGRADES.size():
		var card: DeckCard = cards[UPGRADES[index]]
		card.visible = index < data["upgrades"].size() and data["upgrades"][index]["block"] != "age"
		if card.visible:
			var action: Dictionary = data["upgrades"][index]
			_elsewhere[UPGRADES[index]] = StringName("upgrades:" + str(action["research"]))
			_let_go_if_new(card, action["id"])
			card.apply(_action_state(action, TrainBar.fitting(UpgradeText.names(action["research"]), card.size.x + TrainBar.NUMBER)))
			card.fresh = action.get("fresh", false)
			card.tooltip_text = "%s. %s" % [action["title"], action["about"]]
	var special: DeckCard = cards[BuildingOrders.SPECIAL]
	special.visible = not data["specials"].is_empty()
	if special.visible:
		var order: String = data["specials"][0]["id"]
		_let_go_if_new(special, FoundationRescue.ACTION if FoundationRescue.is_action(order) else order + str(data["specials"][0].get("active", "")))
		special.apply(_special_state(data["specials"][0]))
	_show_cancel(data["cancel"])


## A finger that came down for one order must not carry out the next one that
## takes its place: a bell that falls silent would ring again, and Cancel of the
## last man would stop the upgrade.
func _let_go_if_new(card: DeckCard, order: String) -> void:
	if _orders.get(card, "") != order:
		card.cancel_press()
	_orders[card] = order


func order_of(id: StringName) -> StringName:
	return _elsewhere.get(id, id)


func line_text() -> String:
	return _line


func _action_state(action: Dictionary, title: String) -> Dictionary:
	var block: String = action["block"]
	var state: Dictionary = {"caption": title, "accessibility_name": title, "icon": load(action["icon"]) if not action["icon"].is_empty() else null,
		"cost": action["cost"], "missing": action["missing"], "progress": action["progress"], "note": "", "sign": null, "badge": "", "look": DeckCard.Look.NORMAL}
	if action["progress"] >= 0.0:
		state["note"] = "Coming"
		state["sign"] = CommandIcons.get_icon("queue")
	elif block not in ["", "busy"]:
		state["look"] = DeckCard.Look.GREY
	return state


func _special_state(action: Dictionary) -> Dictionary:
	match action["id"]:
		Garrison.ACTION_BELL:
			var state: Dictionary = _action_state(action, "Bell")
			state["note"] = "To work" if action["active"] else "Hide all"
			state["sign"] = NoticeLane.BELL_SIGN[action["active"]]
			return state
		Garrison.ACTION_RELEASE:
			var state: Dictionary = _action_state(action, "Out")
			state["note"] = "%d inside" % action["inside"]
			state["sign"] = CommandIcons.get_icon("move")
			state["badge"] = str(action["inside"])
			return state
	var state: Dictionary = _action_state(action, "Builder")
	state["note"] = "Send"
	state["sign"] = CommandIcons.get_icon("build")
	return state


func _show_cancel(cancel: Dictionary) -> void:
	var card: DeckCard = cards[BuildingOrders.CANCEL]
	card.visible = not cancel.is_empty()
	if not card.visible:
		return
	_let_go_if_new(card, cancel["what"])
	match cancel["what"]:
		"site":
			card.apply({"caption": "Cancel", "note": "", "sign": null, "icon": CommandIcons.get_icon("clear"), "hold": DeckCard.Hold.CONFIRM, "hold_msec": DEMOLISH_MSEC})
		"unit":
			card.apply({"caption": "Cancel", "note": "Last", "sign": CommandIcons.get_icon("close"), "icon": load(UnitData.get_unit_icon_path(cancel["type"], 0)), "hold": DeckCard.Hold.REPEAT, "hold_msec": 0})
		"upgrade":
			card.apply({"caption": "Cancel", "note": "Upgrade", "sign": CommandIcons.get_icon("close"), "icon": CommandIcons.get_icon("research"), "hold": DeckCard.Hold.NONE, "hold_msec": 0})


## Its health, at the left end of the line, while some of it is missing.
class Head extends Control:
	var _title: String = ""
	var _share: float = 1.0
	var _is_site: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func show_building(title: String, hp: int, max_hp: int, is_site: bool = false) -> void:
		var share: float = snappedf(clampf(float(hp) / maxf(1.0, float(max_hp)), 0.0, 1.0), 0.01)
		if title != _title or share != _share or is_site != _is_site:
			_title = title
			_is_site = is_site
			_share = share
			queue_redraw()

	func _draw() -> void:
		if _title.is_empty() or _share >= 1.0 and not _is_site:
			return
		var bar := Rect2(2, 17, 90, 5)
		draw_rect(bar.grow(1), KingdomTheme.INK)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * _share, bar.size.y)), DeckCard.MINT if _is_site or _share > 0.5 else DeckCard.LACK)
