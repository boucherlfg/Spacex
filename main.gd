extends Node3D
## 6DOF first-person space flight prototype.
## Phone tilt -> angular velocity (pitch/yaw), buttons -> roll,
## stick -> thrust forward/back/strafe, buttons -> up/down.

const MAX_PITCH_RATE := 1.5   # rad/s
const MAX_YAW_RATE := 1.5
const MAX_ROLL_RATE := 1.8
const THRUST := 18.0          # m/s^2
const MAX_SPEED := 40.0
const ASSIST_DECEL := 10.0
const TILT_DEADZONE := 4.0    # degrees
const TILT_FULL := 30.0       # degrees for full rate
const SHIP_RADIUS := 1.5

var ship: Node3D
var ui: Control
var vel := Vector3.ZERO
var ang := Vector3.ZERO      # x pitch (nose up +), y yaw (right +), z roll (right +)
var asteroids: Array = []    # each: [Vector3 center, float radius]
var stars: MultiMeshInstance3D

var is_web := false
var tilt_ok := false
var cur_pitch := 0.0
var cur_wheel := 0.0
var neutral_pitch := 0.0
var neutral_wheel := 0.0
var invert_pitch := false
var assist := true
var was_clutch := false
var axis_t := Vector2(0, 1)   # screen-up direction in the device xy plane (from gravity at calibration)
var last_u := Vector3(0, 1, 0)
var last_angle := 0.0


func _ready() -> void:
	is_web = OS.has_feature("web")
	_build_world()
	_build_ship()
	_build_ui()
	if is_web:
		_init_web_sensors()


# ---------------------------------------------------------------- setup

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.01, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.45, 0.6)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_energy = 1.3
	add_child(sun)

	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i in 140:
		var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if dir.length() < 0.01:
			continue
		var pos := dir.normalized() * rng.randf_range(25.0, 260.0)
		var radius := rng.randf_range(1.5, 9.0)
		var mesh := SphereMesh.new()
		mesh.radius = 1.0
		mesh.height = 2.0
		mesh.radial_segments = 14
		mesh.rings = 7
		var mat := StandardMaterial3D.new()
		var g := rng.randf_range(0.25, 0.6)
		mat.albedo_color = Color(g * 1.1, g, g * 0.85)
		mat.roughness = 1.0
		mesh.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = pos
		mi.scale = Vector3(radius, radius * rng.randf_range(0.6, 1.0), radius * rng.randf_range(0.7, 1.0))
		mi.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		add_child(mi)
		asteroids.append([pos, radius])

	# stars: a shell of tiny unshaded spheres that follows the ship
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 1.0
	star_mesh.height = 2.0
	star_mesh.radial_segments = 4
	star_mesh.rings = 2
	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.albedo_color = Color(1, 1, 1)
	star_mesh.material = star_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = star_mesh
	mm.instance_count = 400
	for i in mm.instance_count:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if d.length() < 0.01:
			d = Vector3.UP
		var sc := rng.randf_range(1.0, 2.6)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(sc, sc, sc)), d.normalized() * 700.0))
	stars = MultiMeshInstance3D.new()
	stars.multimesh = mm
	add_child(stars)


func _build_ship() -> void:
	ship = Node3D.new()
	add_child(ship)
	var cam := Camera3D.new()
	cam.fov = 80.0
	cam.far = 2000.0
	cam.current = true
	ship.add_child(cam)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = preload("res://touch_ui.gd").new()
	layer.add_child(ui)
	ui.button_pressed.connect(_on_button)


func _init_web_sensors() -> void:
	JavaScriptBridge.eval("""
	(function () {
	  if (window._tiltInit) return;
	  window._tiltInit = true;
	  window._tilt = { b: 0, g: 0, ok: false };
	  var on = false;
	  function onO(e) {
	    if (e.beta !== null && e.gamma !== null) {
	      window._tilt.b = e.beta; window._tilt.g = e.gamma; window._tilt.ok = true;
	    }
	  }
	  function enable() {
	    if (on) return;
	    var D = window.DeviceOrientationEvent;
	    if (D && typeof D.requestPermission === 'function') {
	      D.requestPermission().then(function (r) {
	        if (r === 'granted') { on = true; window.addEventListener('deviceorientation', onO); }
	      }).catch(function () {});
	    } else {
	      on = true; window.addEventListener('deviceorientation', onO);
	    }
	    try {
	      var el = document.documentElement;
	      if (el.requestFullscreen && !document.fullscreenElement) {
	        el.requestFullscreen().then(function () {
	          if (screen.orientation && screen.orientation.lock) {
	            screen.orientation.lock('landscape').catch(function () {});
	          }
	        }).catch(function () {});
	      }
	    } catch (err) {}
	  }
	  document.addEventListener('click', enable);
	  document.addEventListener('touchend', enable);
	})();
	""", true)


# ---------------------------------------------------------------- input

func _on_button(button_name: String) -> void:
	match button_name:
		"cal":
			_calibrate()
		"inv":
			invert_pitch = not invert_pitch
		"assist":
			assist = not assist


func _update_axis() -> void:
	# Screen-up in device coordinates. Prefer gravity (works whatever the browser
	# reports for screen orientation); fall back to the reported angle when the
	# phone is lying nearly flat.
	var uxy := Vector2(last_u.x, last_u.y)
	if uxy.length() > 0.5:
		axis_t = uxy.normalized()
	else:
		axis_t = Vector2(sin(last_angle), cos(last_angle))


func _compute_tilt() -> void:
	var uxy := Vector2(last_u.x, last_u.y)
	var along := uxy.dot(axis_t)
	var side := uxy.dot(Vector2(axis_t.y, -axis_t.x))   # screen-right
	cur_pitch = atan2(last_u.z, along)                   # top edge tilted away from you = +
	cur_wheel = atan2(-side, sqrt(along * along + last_u.z * last_u.z))   # right edge down = +


func _calibrate() -> void:
	_update_axis()
	_compute_tilt()
	neutral_pitch = cur_pitch
	neutral_wheel = cur_wheel


func _read_tilt() -> void:
	if not is_web:
		return
	var s = JavaScriptBridge.eval(
		"(window._tilt && window._tilt.ok) ? (window._tilt.b + ',' + window._tilt.g + ',' + (screen.orientation ? screen.orientation.angle : (window.orientation || 0))) : ''",
		true)
	if typeof(s) != TYPE_STRING or s == "":
		tilt_ok = false
		return
	var p: PackedStringArray = s.split(",")
	if p.size() < 3:
		return
	var b := deg_to_rad(float(p[0]))
	var g := deg_to_rad(float(p[1]))
	var a := deg_to_rad(float(p[2]))
	# "up" direction expressed in the device frame (x right, y top, z out of screen)
	last_u = Vector3(-cos(b) * sin(g), sin(b), cos(b) * cos(g))
	last_angle = a
	if not tilt_ok:
		tilt_ok = true
		_update_axis()
		_compute_tilt()
		_calibrate()
		return
	_compute_tilt()


func _tilt_axis(delta_angle: float) -> float:
	var m := rad_to_deg(absf(delta_angle))
	if m < TILT_DEADZONE:
		return 0.0
	var t := clampf((m - TILT_DEADZONE) / (TILT_FULL - TILT_DEADZONE), 0.0, 1.0)
	return signf(delta_angle) * pow(t, 1.5)


func _key(k: Key) -> float:
	return 1.0 if Input.is_key_pressed(k) else 0.0


# ---------------------------------------------------------------- simulation

func _process(delta: float) -> void:
	_read_tilt()

	var clutch: bool = ui.clutch or Input.is_key_pressed(KEY_SHIFT)
	if was_clutch and not clutch:
		_calibrate()   # recentre when the clutch is released
	was_clutch = clutch

	# keyboard fallback (also lets you test on desktop)
	var kb_move := Vector2(_key(KEY_D) - _key(KEY_A), _key(KEY_W) - _key(KEY_S))
	var kb_vert := _key(KEY_SPACE) - _key(KEY_C)
	var kb_roll := _key(KEY_E) - _key(KEY_Q)
	var kb_pitch := _key(KEY_UP) - _key(KEY_DOWN)
	var kb_yaw := _key(KEY_RIGHT) - _key(KEY_LEFT)
	if not ui.started and (kb_move != Vector2.ZERO or kb_pitch != 0.0 or kb_yaw != 0.0):
		ui.started = true

	var pitch_in := kb_pitch
	var yaw_in := kb_yaw
	if tilt_ok and not clutch:
		pitch_in += -_tilt_axis(cur_pitch - neutral_pitch) * (-1.0 if invert_pitch else 1.0)
		yaw_in += _tilt_axis(cur_wheel - neutral_wheel)
	var roll_in: float = clampf(ui.roll + kb_roll, -1.0, 1.0)
	if not ui.started:
		pitch_in = 0.0
		yaw_in = 0.0
		roll_in = 0.0

	# angular velocity follows tilt
	var target := Vector3(
		clampf(pitch_in, -1.0, 1.0) * MAX_PITCH_RATE,
		clampf(yaw_in, -1.0, 1.0) * MAX_YAW_RATE,
		roll_in * MAX_ROLL_RATE)
	ang = ang.lerp(target, 1.0 - exp(-8.0 * delta))
	ship.rotate_object_local(Vector3(1, 0, 0), ang.x * delta)
	ship.rotate_object_local(Vector3(0, 1, 0), -ang.y * delta)
	ship.rotate_object_local(Vector3(0, 0, -1), ang.z * delta)
	ship.transform = ship.transform.orthonormalized()

	# thrust, relative to ship orientation
	var mv: Vector2 = (ui.move + kb_move).limit_length(1.0)
	var vt := clampf(ui.vert + kb_vert, -1.0, 1.0)
	var local := Vector3(mv.x, vt, -mv.y)
	if not ui.started:
		local = Vector3.ZERO
	if local.length() > 0.05:
		vel += ship.global_transform.basis * (local.limit_length(1.0) * THRUST) * delta
	elif assist:
		vel = vel.move_toward(Vector3.ZERO, ASSIST_DECEL * delta)
	vel = vel.limit_length(MAX_SPEED)
	ship.position += vel * delta

	# bump off asteroids
	for a in asteroids:
		var c: Vector3 = a[0]
		var min_d: float = float(a[1]) + SHIP_RADIUS
		var off := ship.position - c
		var dist := off.length()
		if dist < min_d and dist > 0.001:
			var n := off / dist
			ship.position = c + n * min_d
			var vn := vel.dot(n)
			if vn < 0.0:
				vel -= n * vn * 1.4

	stars.position = ship.position

	# HUD
	ui.active["assist"] = assist
	ui.active["inv"] = invert_pitch
	var tilt_txt := "tilt ON" if tilt_ok else ("tilt waiting..." if is_web else "keyboard")
	ui.hud = "SPD %d m/s   %s   P %d  W %d" % [int(vel.length()), tilt_txt, int(rad_to_deg(cur_pitch - neutral_pitch)), int(rad_to_deg(cur_wheel - neutral_wheel))]
