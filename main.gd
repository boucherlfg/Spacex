extends Node3D
## 6DOF first-person space flight prototype.
## Right stick -> angular velocity (pitch/yaw), buttons -> roll,
## left stick -> thrust forward/back/strafe, buttons -> up/down.

const MAX_PITCH_RATE := 1.5   # rad/s
const MAX_YAW_RATE := 1.5
const MAX_ROLL_RATE := 1.8
const THRUST := 18.0          # m/s^2
const MAX_SPEED := 40.0
const ASSIST_DECEL := 10.0
const SHIP_RADIUS := 1.5

var ship: Node3D
var ui: Control
var vel := Vector3.ZERO
var ang := Vector3.ZERO      # x pitch (nose up +), y yaw (right +), z roll (right +)
var asteroids: Array = []    # each: [Vector3 center, float radius]
var stars: MultiMeshInstance3D

var invert_pitch := false
var assist := true

func _ready() -> void:
	_build_world()
	_build_ship()
	_build_ui()
	if OS.has_feature("web"):
		_init_web_fullscreen()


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


func _init_web_fullscreen() -> void:
	# Best effort: go fullscreen + lock landscape on the first tap.
	JavaScriptBridge.eval("""
	(function () {
	  if (window._fsInit) return;
	  window._fsInit = true;
	  function go() {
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
	  document.addEventListener('click', go);
	  document.addEventListener('touchend', go);
	})();
	""", true)


# ---------------------------------------------------------------- input

func _on_button(button_name: String) -> void:
	match button_name:
		"inv":
			invert_pitch = not invert_pitch
		"assist":
			assist = not assist


func _key(k: Key) -> float:
	return 1.0 if Input.is_key_pressed(k) else 0.0


# ---------------------------------------------------------------- simulation

func _process(delta: float) -> void:
	# keyboard fallback (also lets you test on desktop)
	var kb_move := Vector2(_key(KEY_D) - _key(KEY_A), _key(KEY_W) - _key(KEY_S))
	var kb_vert := _key(KEY_SPACE) - _key(KEY_C)
	var kb_roll := _key(KEY_E) - _key(KEY_Q)
	var kb_pitch := _key(KEY_UP) - _key(KEY_DOWN)
	var kb_yaw := _key(KEY_RIGHT) - _key(KEY_LEFT)
	if not ui.started and (kb_move != Vector2.ZERO or kb_pitch != 0.0 or kb_yaw != 0.0):
		ui.started = true

	var look: Vector2 = ui.look
	var pitch_in: float = look.y * (-1.0 if invert_pitch else 1.0) + kb_pitch
	var yaw_in: float = look.x + kb_yaw
	var roll_in: float = clampf(ui.roll + kb_roll, -1.0, 1.0)
	if not ui.started:
		pitch_in = 0.0
		yaw_in = 0.0
		roll_in = 0.0

	# angular velocity follows the look stick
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

	ui.active["assist"] = assist
	ui.active["inv"] = invert_pitch
	ui.hud = "SPD %d m/s" % int(vel.length())
