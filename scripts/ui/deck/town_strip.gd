class_name TownStrip
extends DeckPanel
## Stocks with their villagers, Homes and Age up. Orders go to `town:*`.

const PLACES: Dictionary[StringName, String] = {
	&"town:food": "food", &"town:wood": "wood", &"town:gold": "gold", &"town:homes": "homes", &"town:age": "age",
}
const STOCKS: Array[String] = ["food", "wood", "gold"]
const UP := preload("res://assets/ui/icons/arrow_up.svg")
const FLIGHT_SECONDS := 0.3
const FLYER := Vector2(34, 34)
## Above the finger, so that the thumb does not hide him.
const CARRIED_OFFSET := Vector2(0, -34)

var _carried: TextureRect
var _hint: String = ""


func build() -> void:
	for kind: String in STOCKS:
		var card: DeckCard = add_card(StringName("town:" + kind), {"layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon(kind),
			"note": kind.capitalize(), "crew": 0, "hold": DeckCard.Hold.REPEAT, "draggable": true,
			"tooltip_text": "Tap sends one more villager to %s. Drag it onto another stock to move one there" % kind})
		card.acted.connect(_follow_finger)
	add_card(&"town:homes", {"layout": DeckCard.Layout.WIDE, "note": "Homes", "tooltip_text": "Build a House near home",
		"icon": load(BuildingBase.get_sprite_texture_path(BuildingData.BuildingType.HOUSE, 0))})
	add_card(&"town:age", {"layout": DeckCard.Layout.PAD, "icon": UP, "caption": "Age up", "tooltip_text": "The next age and upgrades"})
	_carried = _villager()
	_carried.hide()


func layout(geo: Dictionary) -> void:
	place(geo["strip"])
	for id: StringName in PLACES:
		cards[id].place(geo[PLACES[id]])


func refresh(snapshot: Dictionary) -> void:
	var stocks: Dictionary = snapshot.get("resources", {})
	var workers: Dictionary = snapshot.get("workers", {})
	var town: Dictionary = snapshot.get("town", {})
	for kind: String in STOCKS:
		var card: DeckCard = cards[StringName("town:" + kind)]
		card.caption = str(int(stocks.get(kind, 0)))
		card.crew = int(workers.get(kind, 0))
		card.badge = "!" if (town.get("dry", {}) as Dictionary).has(kind) else ""
		card.plus = int(workers.get("idle", 0)) > 0 and card.badge.is_empty()
		card.short = (town.get("short", {}) as Dictionary).has(kind)
		card.falling = (town.get("falling", {}) as Dictionary).has(kind)
		card.accessibility_name = "%s %s, villagers %d" % [kind.capitalize(), card.caption, card.crew]
	_refresh_homes(snapshot, town.get("homes", {}))
	_refresh_age((snapshot.get("upgrades", {}) as Dictionary).get("age", {}))
	_hint = str(town.get("hint", ""))


func line_text() -> String:
	return _hint


## A villager flies from a point of the screen to the stock he now works for.
func fly(from: Vector2, kind: String) -> void:
	var chip: Rect2 = cards[StringName("town:" + kind)].get_global_rect()
	if GameManager.reduced_motion:
		return
	var flyer: TextureRect = _villager()
	flyer.global_position = from.clamp(Vector2.ZERO, get_viewport_rect().size) - FLYER * 0.5
	var tween: Tween = flyer.create_tween().set_ignore_time_scale()
	tween.tween_property(flyer, "global_position", chip.get_center() - FLYER * 0.5, FLIGHT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(flyer.queue_free)


## The stock under a point, or "".
func stock_at(point: Vector2) -> String:
	for kind: String in STOCKS:
		if cards[StringName("town:" + kind)].get_global_rect().grow(DeckGeometry.GAP * 0.5).has_point(point):
			return kind
	return ""


func _refresh_homes(snapshot: Dictionary, homes: Dictionary) -> void:
	var card: DeckCard = cards[&"town:homes"]
	card.caption = "%d/%d" % [snapshot.get("population", 0), snapshot.get("population_cap", 0)]
	var coming: int = homes.get("coming", 0)
	card.note = "+%d" % coming if coming > 0 else "Homes"
	card.progress = homes.get("progress", -1.0) if coming > 0 else -1.0
	card.plus = not homes.get("full", false)
	card.look = DeckCard.Look.GOLD if homes.get("urgent", false) else DeckCard.Look.NORMAL
	card.accessibility_name = "Homes " + card.caption


func _refresh_age(age: Dictionary) -> void:
	var card: DeckCard = cards[&"town:age"]
	var last: bool = age.get("last", false)
	card.caption = "Upgrades" if last else "Age up"
	card.ring = -1.0 if last else (float(age["progress"]) if float(age.get("progress", -1.0)) >= 0.0 else float(age.get("paid_share", 0.0)))
	# The deck lights the card while its bar is open.
	if deck.bar_name != &"upgrades":
		card.look = DeckCard.Look.GOLD if age.get("ready", false) else DeckCard.Look.NORMAL
	card.accessibility_name = card.caption


func _follow_finger(id: StringName, args: Dictionary) -> void:
	var dragging: bool = args["kind"] in [&"drag_start", &"drag_move"]
	_carried.visible = dragging
	var over: String = stock_at(args["position"]) if dragging else ""
	if dragging:
		var at: Vector2 = (args["position"] as Vector2) + CARRIED_OFFSET - FLYER * 0.5
		_carried.global_position = at.max(Vector2(at.x, global_position.y - DeckGeometry.GAP))
	for kind: String in STOCKS:
		var card: DeckCard = cards[StringName("town:" + kind)]
		card.look = DeckCard.Look.PICKED if kind == over and card.id != id else DeckCard.Look.NORMAL


func _villager() -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = load(UnitData.get_unit_icon_path(UnitData.UnitType.VILLAGER, 0))
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.size = FLYER
	picture.z_index = 1
	add_child(picture)
	return picture
