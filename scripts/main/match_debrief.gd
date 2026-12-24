extends RefCounted
## Why a match was lost and one thing to try, from this match's own receipts.
## Says nothing when nothing was measured.

const BATTLE_RECEIPTS := preload("res://scripts/main/battle_receipts.gd")


## {"why": String, "try": String}, or {} without a known reason.
static func explain(stats: Dictionary) -> Dictionary:
	var counter: Dictionary = BATTLE_RECEIPTS.get_counter_lesson(
		stats.get("battle", {}), int(stats.get("player_civilization", 0)), int(stats.get("opponent_civilization", 0)))
	if not counter.is_empty():
		return {"why": counter.why, "try": counter["try"]}
	var reason: String = str(stats.get("victory_reason", ""))
	var learning: Dictionary = stats.get("learning", {})
	if "Sacred" in reason:
		return _sacred(stats, learning)
	if "Town Center" in reason:
		return _losses(learning, "your Town Center fell", "Bring your army home at the first attack warning.")
	if "urrender" in reason:
		return _losses(learning, "you surrendered", "Play on when you are behind. One good fight can turn a match.")
	return {}


static func _sacred(stats: Dictionary, learning: Dictionary) -> Dictionary:
	var standard: bool = int(stats.get("match_mode", SkirmishData.MatchMode.STANDARD)) == SkirmishData.MatchMode.STANDARD
	var advice: String = "Keep soldiers in the ring. That runs their clock down." if standard else "Step into the ring to stop their clock, then clear it."
	if learning.is_empty():
		return {"why": "The rival held the Sacred Site.", "try": advice}
	var contests: int = int(learning.get("objective_contests", 0))
	if contests == 0 and int(learning.get("objective_captures", 0)) == 0:
		return {"why": "The rival held the Sacred Site and you never fought for it.", "try": advice}
	if contests == 0:
		return {"why": "You held the Sacred Site for a while, then the rival kept it.", "try": advice}
	return {"why": "The rival held the Sacred Site, though you fought for it %s." % ("once" if contests == 1 else "%d times" % contests), "try": advice}


## What went wrong before the end, or only the end with its own advice.
static func _losses(learning: Dictionary, end: String, advice: String) -> Dictionary:
	var army_losses: int = int(learning.get("army_losses", 0))
	var army_replacements: int = int(learning.get("army_replacements", 0))
	var worker_losses: int = int(learning.get("worker_losses", 0))
	if learning.has("paid_army") and int(learning.paid_army) == 0:
		return {"why": "%s before you trained a soldier." % _sentence(end), "try": "Your Barracks stands from the start. Train Warriors early."}
	if worker_losses >= 3 and worker_losses > int(learning.get("worker_replacements", 0)):
		return {"why": "You lost %d Villagers. Then %s." % [worker_losses, end], "try": "Ring the town bell when raiders reach your Villagers."}
	if army_losses > army_replacements:
		return {"why": "You lost %d soldiers and replaced %s. Then %s." % [army_losses, "none" if army_replacements == 0 else str(army_replacements), end], "try": "Keep recruiting while your army fights."}
	return {"why": _sentence(end) + ".", "try": advice}


static func _sentence(words: String) -> String:
	return words[0].to_upper() + words.substr(1)
