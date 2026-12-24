class_name OfferCard
extends DeckPanel
## The one button of a beaten rival: accept the white flag and win. It has the
## first place in the row of the notices, away from the battle.
## `snapshot.field.offer` says who gives up, "" while nobody does.

const ACCEPT := &"field:accept"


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
	visible = offer != ""
