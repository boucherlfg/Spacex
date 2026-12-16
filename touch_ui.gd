extends Control
## On-screen controls: two floating sticks (left = thrust, right = look),
## hold buttons and tap buttons. Hit-tested by hand so several fingers work at once.

signal button_pressed(button_name: String)

const STICK_R := 110.0
const HOLD_BUTTONS := ["up", "down", "rl", "rr"]

var move := Vector2.ZERO   # x = strafe right (+), y = forward (+)
var look := Vector2.ZERO   # x = yaw right (+), y = pitch up (+)
var vert := 0.0            # up (+) / down (-)
var roll := 0.0            # roll right (+)
var started := false
var hud := ""
var active := {}           # toggle name -> bool (highlight)
var labels := {
	"up": "UP", "down": "DOWN", "rl": "ROLL L", "rr": "ROLL R",
	"inv": "INV Y", "assist": "ASSIST",
}

# stick state: name -> {id, origin, pos}
var _sticks := {
	"move": {"id": -1, "origin": Vector2.ZERO, "pos": Vector2.ZERO},
	"look": {"id": -1, "origin": Vector2.ZERO, "pos": Vector2.ZERO},
}
var _held := {}            # touch index -> button name
var _btns := {}            # button name -> [center, radius]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _layout() -> void:
	var s: Vector2 = get_viewport_rect().size
	_btns = {
		"up": [Vector2(75, s.y - 500), 52.0],
		"down": [Vector2(75, s.y - 385), 52.0],
		"rl": [Vector2(s.x / 2.0 - 90, s.y - 80), 60.0],
		"rr": [Vector2(s.x / 2.0 + 90, s.y - 80), 60.0],
		"inv": [Vector2(s.x - 80, 70), 48.0],
		"assist": [Vector2(s.x - 190, 70), 48.0],
	}


func _hit(p: Vector2) -> String:
	for n in _btns:
		var b: Array = _btns[n]
		if p.distance_to(b[0]) <= float(b[1]) * 1.15:
			return n
	return ""


func _stick_home(which: String) -> Vector2:
	var s: Vector2 = get_viewport_rect().size
	return Vector2(200, s.y - 170) if which == "move" else Vector2(s.x - 200, s.y - 170)


func _stick_value(which: String) -> Vector2:
	var st: Dictionary = _sticks[which]
	if int(st["id"]) == -1:
		return Vector2.ZERO
	var v: Vector2 = ((st["pos"] as Vector2) - (st["origin"] as Vector2)).limit_length(STICK_R) / STICK_R
	if v.length() < 0.1:
		return Vector2.ZERO
	return Vector2(v.x, -v.y)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			if not started:
				started = true
				return
			var b := _hit(t.position)
			var s: Vector2 = get_viewport_rect().size
			if b != "":
				_held[t.index] = b
				if not HOLD_BUTTONS.has(b):
					button_pressed.emit(b)
			elif t.position.y > s.y * 0.2:
				var which := "move" if t.position.x < s.x * 0.5 else "look"
				var st: Dictionary = _sticks[which]
				if int(st["id"]) == -1:
					st["id"] = t.index
					st["origin"] = t.position
					st["pos"] = t.position
		else:
			_held.erase(t.index)
			for w in _sticks:
				if int(_sticks[w]["id"]) == t.index:
					_sticks[w]["id"] = -1
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		for w in _sticks:
			if int(_sticks[w]["id"]) == d.index:
				_sticks[w]["pos"] = d.position


func _process(_delta: float) -> void:
	_layout()
	move = _stick_value("move")
	look = _stick_value("look")
	var held_names: Array = _held.values()
	vert = (1.0 if held_names.has("up") else 0.0) - (1.0 if held_names.has("down") else 0.0)
	roll = (1.0 if held_names.has("rr") else 0.0) - (1.0 if held_names.has("rl") else 0.0)
	queue_redraw()


func _draw_stick(which: String, title: String, font: Font) -> void:
	var st: Dictionary = _sticks[which]
	var is_on: bool = int(st["id"]) != -1
	var base: Vector2 = (st["origin"] as Vector2) if is_on else _stick_home(which)
	draw_circle(base, STICK_R, Color(1, 1, 1, 0.08))
	draw_arc(base, STICK_R, 0.0, TAU, 48, Color(1, 1, 1, 0.45), 3.0)
	var knob: Vector2 = base
	if is_on:
		knob = base + ((st["pos"] as Vector2) - base).limit_length(STICK_R)
	draw_circle(knob, 42.0, Color(0.5, 0.8, 1.0, 0.45))
	if not is_on:
		draw_string(font, base + Vector2(-STICK_R, 8), title, HORIZONTAL_ALIGNMENT_CENTER, STICK_R * 2.0, 22, Color(1, 1, 1, 0.7))


func _draw() -> void:
	var s: Vector2 = get_viewport_rect().size
	var font: Font = ThemeDB.fallback_font
	var white := Color(1, 1, 1, 0.7)

	# crosshair
	draw_arc(s / 2.0, 14.0, 0.0, TAU, 24, Color(1, 1, 1, 0.5), 2.0)
	draw_circle(s / 2.0, 2.0, Color(1, 1, 1, 0.8))

	_draw_stick("move", "THRUST", font)
	_draw_stick("look", "LOOK", font)

	var held_names: Array = _held.values()
	for n in _btns:
		var b: Array = _btns[n]
		var c: Vector2 = b[0]
		var r: float = b[1]
		var on: bool = held_names.has(n) or bool(active.get(n, false))
		draw_circle(c, r, Color(0.5, 0.8, 1.0, 0.45) if on else Color(1, 1, 1, 0.1))
		draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.5), 3.0)
		draw_string(font, c + Vector2(-r, 8), String(labels.get(n, n)), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 20, white)

	draw_string(font, Vector2(24, 40), hud, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, white)

	if not started:
		draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.7))
		draw_string(font, Vector2(0, s.y / 2.0 - 20), "TAP TO START", HORIZONTAL_ALIGNMENT_CENTER, s.x, 64, Color.WHITE)
		draw_string(font, Vector2(0, s.y / 2.0 + 30), "Hold phone in landscape. Left stick thrusts, right stick looks.", HORIZONTAL_ALIGNMENT_CENTER, s.x, 26, white)
		draw_string(font, Vector2(0, s.y / 2.0 + 70), "Desktop: WASD thrust, Space/C up/down, arrows look, Q/E roll.", HORIZONTAL_ALIGNMENT_CENTER, s.x, 22, white)
