class_name OfferCard
extends DeckPanel
## The one button of a beaten rival: accept the white flag and win. It has the
## first place in the row of the notices, away from the battle.
## `snapshot.field.offer` says who gives up, "" while nobody does.

const ACCEPT := &"field:accept"
## It appears during a fight: a tap this early was meant for the field. Until
## then it is drawn dim.
const TAP_GUARD_MSEC := 700
const DIM := 0.45

var _rise: Tween


func build() -> void:
	add_card(ACCEPT, {"caption": "Accept", "layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon("check"), "plain_icon": true,
		"look": DeckCard.Look.GOLD, "loud": true, "accessibility_name": "Accept their surrender and win"})
	hide()


func layout(geo: Dictionary) -> void:
	place(geo["offer"])
	cards[ACCEPT].place(geo["offer"])


func refresh(snapshot: Dictionary) -> void:
	var offer: String = (snapshot.get("field", {}) as Dictionary).get("offer", "")
	if offer != "":
		cards[ACCEPT].note = offer
	if (offer != "") == visible:
		return
	visible = offer != ""
	if visible:
		_wake_up()
	else:
		cancel_presses()


func _wake_up() -> void:
	ignore_presses(TAP_GUARD_MSEC)
	cards[ACCEPT].modulate.a = DIM
	if _rise != null:
		_rise.kill()
	_rise = create_tween().set_ignore_time_scale()
	_rise.tween_interval(TAP_GUARD_MSEC / 1000.0)
	_rise.tween_property(cards[ACCEPT], "modulate:a", 1.0, 0.0)
