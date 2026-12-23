extends RefCounted
## In the browser a touch the phone takes away (a swipe from the edge, a call,
## a notification) reaches Godot as an ordinary lift. This marks that lift as
## canceled before anything in the game sees it: the window's signal comes
## first, and every listener gets a copy of the same event.

const NO_FINGER := -1

## (index: int) -> bool: true once for a finger that was taken away.
var take_cancelled: Callable

var _mouse_finger: int = NO_FINGER
var _mouse_waits: bool = false
## Its mouse was marked; its own lift is the next event.
var _taken: int = NO_FINGER


## Null outside the browser. The caller keeps the result.
static func for_browser() -> RefCounted:
	if not OS.has_feature("web"):
		return null
	var shell: JavaScriptObject = JavaScriptBridge.get_interface("PocketWebShell")
	# An older page around a new game does not have it.
	if shell == null or not bool(JavaScriptBridge.eval("typeof PocketWebShell.takeCancelledTouch === 'function'", true)):
		return null
	var guard := new()
	guard.take_cancelled = func(index: int) -> bool: return bool(shell.takeCancelledTouch(index))
	return guard


func watch(window: Window) -> void:
	window.window_input.connect(mark)


func mark(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _mouse_waits:
				_mouse_finger = touch.index
				_mouse_waits = false
			_taken = NO_FINGER
		elif touch.index == _taken or bool(take_cancelled.call(touch.index)):
			_taken = NO_FINGER
			touch.canceled = true
	elif event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
		# The first finger is also a mouse, which comes just before its touch.
		var mouse := event as InputEventMouseButton
		if mouse.pressed:
			_mouse_waits = true
		elif _mouse_finger != NO_FINGER and bool(take_cancelled.call(_mouse_finger)):
			_taken = _mouse_finger
			mouse.canceled = true
