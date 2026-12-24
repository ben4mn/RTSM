extends RefCounted
## What the rival does with the two plans (Plans): which one it takes. What a
## rival with Raiders rides at is in Raiders.

## Seat to plan, for tools that measure one plan against the other.
static var forced: Dictionary[int, String] = {}


## The Mason and everybody who opens with two Town Centers settle, as does a
## beginner's rival. The others raid.
static func choice(ai: AIController) -> String:
	if GameManager.get_player_age(ai.player_id) + 1 != TechData.PLAN_AGE:
		return ""
	if forced.has(ai.player_id):
		return forced[ai.player_id]
	return "settlers" if ai.get_opening_strategy() in ["two_tc_boom", "adaptive"] else "raiders"


static func is_raider(ai: AIController) -> bool:
	return GameManager.has_research(ai.player_id, "plan_raiders")
