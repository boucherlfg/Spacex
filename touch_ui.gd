extends Control
## On-screen controls: floating thrust stick (left), hold buttons and tap buttons.
## Everything is hit-tested by hand so several fingers work at once.

signal button_pressed(button_name: String)

const STICK_R := 110.0
const HOLD_BUTTONS := ["up", "down", "rl", "rr", "clutch"]

var move := Vector2.ZERO   # x = strafe right (+), y = forward (+)
var vert := 0.0            # up (+) / down (-)
var roll := 0.0            # roll right (+)
var clutch := false
var started := false
var hud := ""
var active := {}           # toggle name -> bool (highlight)
var labels := {
	"up": "UP", "down": "DOWN", "rl": "ROLL L", "rr": "ROLL R",
	"clutch": "HOLD", "cal": "CALIB", "inv": "INV Y", "assist": "ASSIST",
}

var _stick_id := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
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
		"rl": [Vector2(s.x - 300, s.y - 100), 70.0],
		"rr": [Vector2(s.x - 120, s.y - 100), 70.0],
		"clutch": [Vector2(s.x - 120, s.y - 270), 70.0],
		"cal": [Vector2(s.x - 80, 70), 48.0],
		"inv": [Vector2(s.x - 190, 70), 48.0],
		"assist": [Vector2(s.x - 300, 70), 48.0],
	}


func _hit(p: Vector2) -> String:
	for n in _btns:
		var b: Array = _btns[n]
		if p.distance_to(b[0]) <= float(b[1]) * 1.15:
			return n
	return ""


func _stick_home() -> Vector2:
	return Vector2(200, get_viewport_rect().size.y - 170)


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
			elif _stick_id == -1 and t.position.x < s.x * 0.45 and t.position.y > s.y * 0.3:
				_stick_id = t.index
				_stick_origin = t.position
				_stick_pos = t.position
		else:
			_held.erase(t.index)
			if t.index == _stick_id:
				_stick_id = -1
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _stick_id:
			_stick_pos = d.position


func _process(_delta: float) -> void:
	_layout()
	if _stick_id != -1:
		var v: Vector2 = (_stick_pos - _stick_origin).limit_length(STICK_R) / STICK_R
		if v.length() < 0.1:
			v = Vector2.ZERO
		move = Vector2(v.x, -v.y)
	else:
		move = Vector2.ZERO
	var held_names: Array = _held.values()
	vert = (1.0 if held_names.has("up") else 0.0) - (1.0 if held_names.has("down") else 0.0)
	roll = (1.0 if held_names.has("rr") else 0.0) - (1.0 if held_names.has("rl") else 0.0)
	clutch = held_names.has("clutch")
	queue_redraw()


func _draw() -> void:
	var s: Vector2 = get_viewport_rect().size
	var font: Font = ThemeDB.fallback_font
	var white := Color(1, 1, 1, 0.7)

	# crosshair
	draw_arc(s / 2.0, 14.0, 0.0, TAU, 24, Color(1, 1, 1, 0.5), 2.0)
	draw_circle(s / 2.0, 2.0, Color(1, 1, 1, 0.8))

	# thrust stick
	var base: Vector2 = _stick_origin if _stick_id != -1 else _stick_home()
	draw_circle(base, STICK_R, Color(1, 1, 1, 0.08))
	draw_arc(base, STICK_R, 0.0, TAU, 48, Color(1, 1, 1, 0.45), 3.0)
	var knob: Vector2 = base
	if _stick_id != -1:
		knob = base + (_stick_pos - base).limit_length(STICK_R)
	draw_circle(knob, 42.0, Color(0.5, 0.8, 1.0, 0.45))
	if _stick_id == -1:
		draw_string(font, base + Vector2(-STICK_R, 8), "THRUST", HORIZONTAL_ALIGNMENT_CENTER, STICK_R * 2.0, 22, white)

	# buttons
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
		draw_string(font, Vector2(0, s.y / 2.0 + 30), "Hold phone in landscape. Tilt to turn, left stick to thrust.", HORIZONTAL_ALIGNMENT_CENTER, s.x, 26, white)
		draw_string(font, Vector2(0, s.y / 2.0 + 70), "Desktop: WASD thrust, Space/C up/down, arrows turn, Q/E roll, Shift hold.", HORIZONTAL_ALIGNMENT_CENTER, s.x, 22, white)
