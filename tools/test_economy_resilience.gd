extends Node
## What the economy lacks, from isolated facts. The deck marks its stocks from it.

const ASSESSMENT = preload("res://scripts/managers/economy_assessment.gd")


var _failures: Array[String] = []


func _ready() -> void:
	_assessment_cases()
	for failure: String in _failures:
		push_error("[FAIL] economy_resilience: " + failure)
	if _failures.is_empty():
		print("[PASS] economy_resilience: what the economy lacks")
	get_tree().quit(0 if _failures.is_empty() else 1)


func _assessment_cases() -> void:
	var base: Dictionary = {"workers": 0, "food": 36, "refund_food": 0, "active_worker_producer": true}
	var cases: Array[Dictionary] = [
		{"change": {}, "word": "Lost economy"},
		{"change": {"active_worker_producer": false, "food": 500}, "word": "No workers"},
		{"change": {"refund_food": 50}, "word": "Refund!"},
		{"change": {"queued_workers": 1}, "word": "Worker paid"},
		{"change": {"food": 50}, "word": "Train worker"},
		{"change": {"workers": 2, "recovering": 2}, "word": "Sheltering"},
		{"change": {"workers": 3, "food_workers": 2, "food": 0}, "word": ""},
		{"change": {"workers": 3, "food_workers": 0}, "word": "No food!"},
		{"change": {"workers": 4, "food_workers": 2}, "word": ""},
	]
	for entry: Dictionary in cases:
		var facts: Dictionary = base.duplicate(true)
		facts.merge(entry.change, true)
		var before: Dictionary = facts.duplicate(true)
		_expect(ASSESSMENT.attention(facts) == entry.word, "wrong word for the economy: %s: %s" % [entry, ASSESSMENT.attention(facts)])
		_expect(facts == before, "assessment mutated economic facts")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
