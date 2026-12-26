class_name FirstLessons
extends RefCounted
## Things worth knowing after the guided start. Each is told once in a
## player's life (SPEND a few times), when it is of use and nobody is fighting. `next()` is a pure
## rule. The ones still to come are kept in GameManager.lessons_left.

const AGE := "age"
const ANSWER := "answer"
const CAMP := "camp"
const FIRST := "first"
const HOUSE := "house"
const JOBS := "jobs"
const PAIR := "pair"
const SHRINE := "shrine"
const SITE := "site"
const SPEND := "spend"
## The most pressing first.
const ALL: Array[String] = [HOUSE, SITE, JOBS, SHRINE, ANSWER, AGE, FIRST, PAIR, SPEND, CAMP]
const SPEND_TIMES := 4


## The lesson that fits now, {"id", "text", "target": the card to point at}, or {}.
## Those on places and order bring "place" and "row", too (PlaceLessons).
## `facts`: wake (seconds until the site wakes, INF when it does
## not sleep), hold (seconds to hold it), bar (the open one), answer {type, against,
## count}, house_due, idle (a villager has nothing to do and nobody is picked), shrine_full (nobody of yours is there), shrine_pays (what), age_ready (Age II can be paid), age_name, age_brings, age_plans ("Raiders or Settlers"), spend {food, says, target} while food lies idle, first and pair (PlaceLessons), walkers ("3 villagers" or "").
static func next(facts: Dictionary, left: Array[String]) -> Dictionary:
	for id: String in ALL:
		if id in left:
			var told: Dictionary = tell(id, facts)
			if not told.is_empty():
				return told
	return {}


## This lesson with the numbers of now, or {} when it is of no use now.
static func tell(id: String, facts: Dictionary) -> Dictionary:
	var text: String = ""
	var target: StringName = &""
	var more: Dictionary = {}
	match id:
		HOUSE:
			if facts.get("house_due", false) and facts.get("bar", &"") != &"build":
				text = "Tap Homes to build a House. Everyone needs a place to live."
				target = &"town:homes"
		JOBS:
			if facts.get("idle", false):
				text = "Nobody picked? Tap a job and the right people go."
		SHRINE:
			if facts.get("shrine_full", false):
				text = "A shrine is full again. Send soldiers for %d %s." % [ShrineBonus.GIFT, facts.get("shrine_pays", "wood")]
				target = &"army:all"
		SITE:
			var wake: float = facts.get("wake", INF)
			if wake > 0.0 and wake <= SacredChip.NEAR_SECONDS:
				text = "The Sacred Site opens soon. Hold its ring for %s to win." % SacredChip.clock(facts["hold"])
				target = &"field:sacred"
		ANSWER:
			var answer: Dictionary = facts.get("answer", {})
			if not answer.is_empty() and facts.get("bar", &"") != &"train":
				text = "They have %d %s. %s beat them: look in Train." % [answer["count"],
					DeckWords.units(answer["against"]) if answer["count"] > 1 else DeckWords.unit(answer["against"]), DeckWords.units(answer["type"])]
				target = &"pad:train"
		AGE:
			if facts.get("age_ready", false):
				var open: bool = facts.get("bar", &"") == &"upgrades"
				text = "Choose %s. Both bring %s." % [facts["age_plans"], facts["age_brings"]] if open else "Tap Age up for %s. It brings %s." % [facts["age_name"], facts["age_brings"]]
				target = &"upgrades:age" if open else &"town:age"
		FIRST, PAIR:
			more = facts.get(id, {})
			text = more.get("text", "")
			target = more.get("target", &"")
		SPEND:
			var spend: Dictionary = facts.get("spend", {})
			if not spend.is_empty():
				text = "%d food lies idle. %s" % [spend["food"], spend["says"]]
				target = spend["target"]
		CAMP:
			if facts.get("walkers", "") != "":
				text = "%s walk a long way. Tap Build, then Camp." % facts["walkers"]
				target = &"build:camp"
	return {} if text.is_empty() else {"id": id, "text": text, "target": target}.merged(more)
