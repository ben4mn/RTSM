class_name SacredChip
extends DeckPanel
## Who holds the Sacred Site and for how long still. It is there once the site
## matters. A tap looks at the site and nothing else.

## The last stretch of a victory, and of the sleep before the site wakes.
const NEAR_SECONDS := 60.0
const OURS := Color("8fe3b4")
const THEIRS := Color("ff9d8a")


func build() -> void:
	add_card(&"field:sacred", {"layout": DeckCard.Layout.WIDE, "icon": CommandIcons.get_icon("sacred"), "plain_icon": true, "tooltip_text": "Show the Sacred Site"})
	hide()


func layout(geo: Dictionary) -> void:
	place(geo["sacred"])
	cards[&"field:sacred"].place(geo["sacred"])


func refresh(snapshot: Dictionary) -> void:
	var facts: Dictionary = describe((snapshot.get("field", {}) as Dictionary).get("sacred", {}))
	visible = not facts.is_empty()
	if visible:
		cards[&"field:sacred"].apply(facts)


## `status` is SacredSite.get_status() with two more keys: "seen" (you have
## explored its ground) and "wake_total". Returns the card's fields, or {}
## while the site does not matter yet.
static func describe(status: Dictionary) -> Dictionary:
	if status.is_empty():
		return {}
	var owner: int = int(status.get("owner", -1))
	var phase: String = status.get("phase", "neutral")
	var wake: float = float(status.get("wake_remaining", 0.0))
	if not status.get("seen", false) and owner < 0 and phase == "neutral" and wake > NEAR_SECONDS:
		return {}
	var remaining: float = float(status.get("remaining", 0.0))
	var note: String = "Free" if owner < 0 else ("Yours" if owner == 0 else "Theirs")
	var time: float = remaining
	var ring: float = 1.0 - remaining / maxf(1.0, float(status.get("total", 1.0)))
	if wake > 0.0:
		time = wake
		ring = 1.0 - wake / maxf(1.0, float(status.get("wake_total", wake)))
	match phase:
		"contested":
			note = "Fight"
		"capturing":
			note = "Taking" if owner == 0 else "Enemy"
			ring = float(status.get("capture_progress", 0.0))
		"neutralizing":
			note = "Losing" if owner == 0 else "Taking"
			ring = float(status.get("capture_progress", 0.0))
		"unguarded":
			# Without a soldier in the ring the time you held it runs away again.
			note = "Empty" if owner == 0 else "Theirs"
	if wake > 0.0:
		# It cannot win yet; the ring's color says whose men stand there.
		note = "Wakes"
	var look := DeckCard.Look.NORMAL
	if wake <= 0.0 and remaining <= NEAR_SECONDS and status.get("clock_ticking", false):
		look = DeckCard.Look.GOLD if owner == 0 else DeckCard.Look.ALARM
	return {"caption": clock(time), "note": note, "ring": ring, "look": look,
		"ring_color": OURS if owner == 0 else (THEIRS if owner == 1 else KingdomTheme.PARCHMENT),
		"accessibility_name": "Sacred Site, %s, %s" % [note, clock(time)]}


## What a tap on the chip says.
static func sentence(status: Dictionary, soldiers: int) -> String:
	if soldiers > 0:
		return "Tap the site to send them"
	var wake: float = float(status.get("wake_remaining", 0.0))
	if wake > 0.0:
		return "It pays gold now. In %s it can win the match." % clock(wake)
	var time: String = clock(float(status.get("remaining", 0.0)))
	if status.get("phase", "") == "unguarded" and int(status.get("owner", -1)) == 0:
		return "Nobody guards it. Send a soldier into the ring."
	match int(status.get("owner", -1)):
		0: return "Keep a soldier in the ring for %s to win" % time
		1: return "They win in %s. Send soldiers into the ring." % time
	return "Hold the ring for %s to win" % time


static func clock(seconds: float) -> String:
	var whole: int = maxi(0, ceili(seconds))
	return "%d:%02d" % [whole / 60, whole % 60]
