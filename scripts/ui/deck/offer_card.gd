class_name OfferCard
extends DeckPanel
## The one button of a beaten rival: accept the white flag and win. It has a
## fixed place beside the right thumb. `snapshot.field.offer` says
## who gives up, "" while nobody does.

const ACCEPT := &"field:accept"
## It appears during a fight: a tap this early was meant for the field.
const TAP_GUARD_MSEC := 700


func build() -> void:
	add_card(ACCEPT, {"caption": "Accept", "layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon("check"), "plain_icon": true,
		"look": DeckCard.Look.GOLD, "accessibility_name": "Accept their surrender and win"})
	hide()


func layout(geo: Dictionary) -> void:
	place(geo["offer"])
	cards[ACCEPT].place(geo["offer"])


func refresh(snapshot: Dictionary) -> void:
	var offer: String = (snapshot.get("field", {}) as Dictionary).get("offer", "")
	var offered: bool = offer != "" and not _is_under_a_bar()
	if offered:
		cards[ACCEPT].note = offer
	if offered and not visible:
		ignore_presses(TAP_GUARD_MSEC)
	elif not offered and visible:
		cancel_presses()
	visible = offered


## On the smallest phones an open bar or its line reaches this place.
func _is_under_a_bar() -> bool:
	if deck.bar_name == &"":
		return false
	var bar: DeckBar = deck.panel(deck.bar_name)
	return Rect2(global_position, size).intersects(bar.get_global_rect().merge(bar.line_rect))
