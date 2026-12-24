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

var _hint: String = ""
## Upgrades that could be bought now.
var _payable: int = 0


func build() -> void:
	margin_below = MARGIN_BELOW_TOP
	for kind: String in STOCKS:
		add_card(StringName("town:" + kind), {"layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon(kind),
			"note": kind.capitalize(), "crew": 0, "hold": DeckCard.Hold.REPEAT,
			"tooltip_text": "Tap sends one more villager to %s" % kind})
	add_card(&"town:homes", {"layout": DeckCard.Layout.WIDE, "note": "Homes", "tooltip_text": "Build a House near home",
		"icon": load(BuildingBase.get_sprite_texture_path(BuildingData.BuildingType.HOUSE, 0))})
	add_card(&"town:age", {"layout": DeckCard.Layout.PAD, "icon": UP, "caption": "Age up", "tooltip_text": "The next age and upgrades", "draw_extra": _draw_payable})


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
		var idle: int = workers.get("idle", 0)
		card.badge = "!" if (town.get("dry", {}) as Dictionary).has(kind) else ("+%d" % idle if idle > 0 and town.get("needed", "") == kind else "")
		card.short = (town.get("short", {}) as Dictionary).has(kind)
		card.falling = (town.get("falling", {}) as Dictionary).has(kind)
		card.accessibility_name = "%s %s, villagers %d%s" % [kind.capitalize(), card.caption, card.crew, ", idle %d" % idle if idle > 0 else ""]
	_refresh_homes(snapshot, town.get("homes", {}))
	_refresh_age(snapshot.get("upgrades", {}), int(snapshot.get("age", 1)))
	_hint = str(town.get("hint", ""))


func line_text() -> String:
	return _hint


func order_of(id: StringName) -> StringName:
	return BuildBar.id_of(BuildingData.BuildingType.HOUSE) if id == &"town:homes" else id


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


func _refresh_homes(snapshot: Dictionary, homes: Dictionary) -> void:
	var card: DeckCard = cards[&"town:homes"]
	card.caption = "%d/%d" % [snapshot.get("population", 0), snapshot.get("population_cap", 0)]
	var coming: int = homes.get("coming", 0)
	card.note = "+%d" % coming if coming > 0 else ("The most" if homes.get("full", false) else "Homes")
	card.progress = homes.get("progress", -1.0) if coming > 0 else -1.0
	card.plus = not homes.get("full", false)
	card.look = DeckCard.Look.GOLD if homes.get("urgent", false) else DeckCard.Look.NORMAL
	card.accessibility_name = "Homes " + card.caption


func _refresh_age(upgrades: Dictionary, reached: int) -> void:
	var age: Dictionary = upgrades.get("age", {})
	var card: DeckCard = cards[&"town:age"]
	var last: bool = age.get("last", false)
	card.caption = "Upgrades" if last or reached > 1 else "Age up"
	card.ring = -1.0 if last else (float(age["progress"]) if float(age.get("progress", -1.0)) >= 0.0 else float(age.get("paid_share", 0.0)))
	# The deck lights the card while its bar is open.
	if deck.bar_name != &"upgrades":
		card.look = DeckCard.Look.GOLD if age.get("ready", false) else DeckCard.Look.NORMAL
	card.accessibility_name = card.caption
	var payable: int = upgrades.get("payable", 0)
	if payable != _payable:
		_payable = payable
		card.queue_redraw()
	if payable > 0:
		card.accessibility_name += ", %d to buy now" % payable


## How many upgrades could be paid right now, small in the corner.
func _draw_payable(card: DeckCard) -> void:
	if _payable <= 0:
		return
	var light: bool = card.look in [DeckCard.Look.LIT, DeckCard.Look.GOLD]
	card._draw_text(str(_payable), Rect2(card.size.x - 19, 2, 16, 16), KingdomTheme.INK if light else DeckCard.MINT, DeckCard.TEXT_SIZE)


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
