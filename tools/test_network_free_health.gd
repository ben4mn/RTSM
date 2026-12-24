extends SceneTree
## The second age's free health online: a client shows what the server says,
## however often it reconnects, and never adds the ten itself.
var failures: Array[String] = []
var session: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	session = root.get_node("NetworkSession")
	root.get_node("AudioManager").set_all_enabled(false)
	session.set_process(false)
	await _join()
	_show(1, 25.0, {})
	_expect_health(25.0, "the first age")
	_show(2, 35.0, {"villager_hp": 10.0})
	_expect_health(35.0, "the second age arrives")
	for again: int in 2:
		await _join()
		_show(2, 35.0, {"villager_hp": 10.0})
		_show(2, 35.0, {"villager_hp": 10.0})
		_expect_health(35.0, "reconnected %d times" % (again + 1))
	_show(3, 35.0, {"villager_hp": 10.0})
	_expect_health(35.0, "the third age")
	for failure: String in failures:
		push_error("[FAIL] network_free_health: " + failure)
	if failures.is_empty():
		print("[PASS] network_free_health: the ten once, through two reconnects")
	quit(0 if failures.is_empty() else 1)


func _join() -> void:
	var before: Variant = session.adapter
	session._client_packet({"op": "matched", "protocol": session.PROTOCOL, "slot": 1, "seed": 101, "match": 41, "civilizations": [0, 0]})
	for frame: int in 600:
		await process_frame
		if is_instance_valid(session.adapter) and session.adapter != before:
			break
	session.adapter.set_process(false)


## One of mine and one of the opponent's; the guest is slot 1.
func _show(age: int, health: float, modifiers: Dictionary) -> void:
	var actors: Array = []
	for owner: int in 2:
		actors.append({"id": owner + 1, "kind": "unit", "type": 0, "owner": owner, "x": 0.0, "y": 1152.0, "state": 0, "stance": 0, "hp": health - 5.0, "max_hp": health})
	session.adapter.apply_snapshot({"actors": actors, "player": {"age": age}, "modifiers": modifiers.duplicate()})


func _expect_health(health: float, moment: String) -> void:
	for id: int in [1, 2]:
		var unit: Node = session.adapter.entities[id]
		if unit.max_hp != health or unit.hp != health - 5.0:
			failures.append("%s: %.0f of %.0f health and not %.0f of %.0f" % [moment, unit.hp, unit.max_hp, health - 5.0, health])
