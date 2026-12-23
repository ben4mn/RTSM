class_name BuildingBar
extends DeckBar
## What the picked building makes and does. Orders go to `building:*`.
## `snapshot["building"]`: name, hp, max_hp, makes (offers), upgrades and
## specials (actions), cancel {what, type, count}, demolish, line.
## Places: 1 Demolish, 2 and 3 what it makes, 4 and 5 upgrades, 6 its special
## order, 7 Cancel. A building that makes nothing has more upgrades and shows
## them in 3 and 2 as well.

const B := BuildingData.BuildingType
const MAKES := BuildingOrders.MAKES
const UPGRADES := BuildingOrders.UPGRADES
## The place of each upgrade, in the order the building lists them.
const UPGRADE_PLACES: Array[int] = [3, 4, 2, 1]
const DEMOLISH_MSEC := 600
## What an upgrade does, in the few letters a card has.
const EFFECTS: Dictionary[String, String] = {
	"loom": "+10 health", "wheelbarrow": "Carry +33%", "hand_cart": "Work +15%", "double_bit_axe": "Wood +20%", "gold_panning": "Gold +20%",
	"horse_collar": "Farms +75", "forging": "Attack +1", "iron_casting": "Attack +1", "scale_mail": "Armor +1", "chain_mail": "Armor +1",
	"fletching": "Range +1", "stone_keep": "Towers +", "man_at_arms": "Stronger", "champion": "Stronger", "crossbowman": "Stronger",
	"knight": "Stronger", "chivalry": "Charge x2", "yeomen": "Range +1", "yam": "Faster",
}
const PLAIN: Dictionary[int, String] = {UnitData.UnitType.VILLAGER: "Villager", UnitData.UnitType.SCOUT: "Scout", UnitData.UnitType.TRADER: "Trader",
	UnitData.UnitType.INFANTRY: "Warrior", UnitData.UnitType.ARCHER: "Archer", UnitData.UnitType.CAVALRY: "Horseman", UnitData.UnitType.SIEGE: "Siege"}
const HEAD_WIDTH := 150.0

var _line: String = ""
var _head := Head.new()


func build() -> void:
	add_card(BuildingOrders.DEMOLISH, {"caption": "Demolish", "icon": CommandIcons.get_icon("clear"), "hold": DeckCard.Hold.CONFIRM,
		"hold_msec": DEMOLISH_MSEC, "visible": false, "tooltip_text": "Hold to tear this building down"})
	for id: StringName in MAKES:
		add_card(id, {"hold": DeckCard.Hold.REPEAT, "visible": false})
	for id: StringName in UPGRADES:
		add_card(id, {"visible": false})
	add_card(BuildingOrders.SPECIAL, {"visible": false})
	add_card(BuildingOrders.CANCEL, {"visible": false})
	rows = [[BuildingOrders.DEMOLISH, MAKES[0], MAKES[1], UPGRADES[0], UPGRADES[1], BuildingOrders.SPECIAL, BuildingOrders.CANCEL]]
	add_child(_head)


func layout(geo: Dictionary) -> void:
	super(geo)
	var places: Array[Rect2] = DeckGeometry.bar(geo, [7])["slots"]
	for index: int in UPGRADES.size():
		cards[UPGRADES[index]].place(places[UPGRADE_PLACES[index]])
	_head.position = line_rect.position - global_position
	_head.size = Vector2(HEAD_WIDTH, line_rect.size.y)
	# The sentence keeps to the right of the name.
	line_rect = line_rect.grow_individual(-HEAD_WIDTH - DeckGeometry.GAP, 0, 0, 0)


func refresh(snapshot: Dictionary) -> void:
	var data: Dictionary = snapshot.get("building", {})
	_line = data.get("line", "")
	if data.is_empty():
		for card: DeckCard in cards.values():
			card.visible = false
		_head.show_building("", 0, 1)
		return
	_head.show_building(data["name"], data["hp"], data["max_hp"], data["cancel"].get("what", "") == "site")
	cards[BuildingOrders.DEMOLISH].visible = data["demolish"]
	for index: int in MAKES.size():
		var card: DeckCard = cards[MAKES[index]]
		card.visible = index < data["makes"].size()
		if card.visible:
			var offer: Dictionary = data["makes"][index]
			card.apply(TrainBar.card_state(offer, PLAIN[offer["type"]], card.size.x))
	for index: int in UPGRADES.size():
		var card: DeckCard = cards[UPGRADES[index]]
		card.visible = index < data["upgrades"].size()
		if card.visible:
			var action: Dictionary = data["upgrades"][index]
			var effect: String = EFFECTS.get(action["research"], action["title"])
			card.apply(_action_state(action, TrainBar.fitting([effect, effect.replace(" ", "")], card.size.x + TrainBar.NUMBER)))
			card.tooltip_text = "%s. %s" % [action["title"], action["about"]]
	var special: DeckCard = cards[BuildingOrders.SPECIAL]
	special.visible = not data["specials"].is_empty()
	if special.visible:
		special.apply(_special_state(data["specials"][0]))
	_show_cancel(data["cancel"])


func line_text() -> String:
	return _line


func _action_state(action: Dictionary, title: String) -> Dictionary:
	var block: String = action["block"]
	var state: Dictionary = {"caption": title, "accessibility_name": title, "icon": load(action["icon"]) if not action["icon"].is_empty() else null,
		"cost": action["cost"], "missing": action["missing"], "progress": action["progress"], "note": "", "badge": "", "look": DeckCard.Look.NORMAL}
	if action["progress"] >= 0.0:
		state["note"] = "Coming"
	elif not block.is_empty():
		state["look"] = DeckCard.Look.GREY
		if block == "age":
			state["note"] = TrainBar.AGES[action["age"]]
	return state


func _special_state(action: Dictionary) -> Dictionary:
	match action["id"]:
		Garrison.ACTION_BELL:
			var state: Dictionary = _action_state(action, "Bell")
			state["note"] = "To work" if action["active"] else "Hide all"
			return state
		Garrison.ACTION_RELEASE:
			var state: Dictionary = _action_state(action, "Out")
			state["note"] = "%d inside" % action["inside"]
			return state
		EmergencyLevy.ACTION:
			return _action_state(action, "Levy")
		FarmPlots.ACTION_RESEED:
			return _action_state(action, "Reseed")
	var state: Dictionary = _action_state(action, "Builder")
	state["note"] = "Send"
	return state


func _show_cancel(cancel: Dictionary) -> void:
	var card: DeckCard = cards[BuildingOrders.CANCEL]
	card.visible = not cancel.is_empty()
	if not card.visible:
		return
	match cancel["what"]:
		"site":
			card.apply({"caption": "Cancel", "note": "", "icon": CommandIcons.get_icon("clear"), "hold": DeckCard.Hold.CONFIRM, "hold_msec": DEMOLISH_MSEC})
		"unit":
			card.apply({"caption": "Cancel", "note": "Last", "icon": load(UnitData.get_unit_icon_path(cancel["type"], 0)), "hold": DeckCard.Hold.REPEAT, "hold_msec": 0})
		"upgrade":
			card.apply({"caption": "Cancel", "note": "Upgrade", "icon": CommandIcons.get_icon("undo"), "hold": DeckCard.Hold.NONE, "hold_msec": 0})


## Name and health, at the left end of the line.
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
		if _title.is_empty():
			return
		draw_string_outline(DeckCard.FACE, Vector2(2, 12), _title, HORIZONTAL_ALIGNMENT_LEFT, size.x, 15, 6, KingdomTheme.INK)
		draw_string(DeckCard.FACE, Vector2(2, 12), _title, HORIZONTAL_ALIGNMENT_LEFT, size.x, 15, KingdomTheme.PARCHMENT)
		var bar := Rect2(2, 17, 90, 5)
		draw_rect(bar.grow(1), KingdomTheme.INK)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * _share, bar.size.y)), DeckCard.MINT if _is_site or _share > 0.5 else DeckCard.LACK)
