class_name TouchControls
extends Control
## On-screen controls for phones and tablets (Android / iOS).
##
## The desktop game is keyboard, mouse and gamepad only. This layer adds what a
## touch screen needs: a movement stick, a camera stick, the four move buttons and
## jump, dodge, lock-on, descend and pause. It feeds the same InputMap actions the
## joypad uses, so the battle code does not know or care where the input comes from.
##
## Multi-touch is handled by hand in _input(): every finger keeps its own index, so
## moving and aiming at the same time works. The layer is IGNORE for the GUI: while
## it is hidden (menus, pause, result) taps fall through to the menu, which already
## works with the touch-to-mouse emulation Godot does by default.

## True while a battle is on screen and the pad is taking input. The camera and the
## click-to-capture handler read it to ignore the mouse events Godot emulates from
## the same touches.
static var active_any := false

## Set from main: the battle scene (main.gd).
var main
## Test on a desktop with --touch: let the mouse drive the pad too.
var allow_mouse := false

var active := false

var _font: Font = ThemeDB.fallback_font
var _touches := {}          # finger index -> control id ("move", "cam" or a button)
var _stick_vec := {"move": Vector2.ZERO, "cam": Vector2.ZERO}
var _fed := {}              # action -> true, so releases only touch what we pressed
var _held := {}             # button id -> action
var _last_size := Vector2.ZERO


func _ready() -> void:
	name = "TouchControls"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	set_process_input(false)
	visible = false


func _process(_delta: float) -> void:
	if size != _last_size:
		_last_size = size
		queue_redraw()


## main calls this every physics tick with whether the battle wants touch input.
func set_active(v: bool) -> void:
	if v == active:
		return
	active = v
	active_any = v
	if v:
		# The HUD glyphs follow the device in use; the touches this pad handles
		# never reach Controls.notice(), so claim the touch labels here.
		Controls.last_device = "touch"
	visible = v
	set_process_input(v)
	if v:
		queue_redraw()
	else:
		_release_all()


# ------------------------------------------------------------------ geometry

## The usable part of the screen, 0..1. On iPhone/iPad this keeps the pad out of the
## notch and away from the home indicator; elsewhere it is the whole window.
func _safe_rect() -> Rect2:
	if not OS.has_feature("mobile"):
		return Rect2(0.0, 0.0, 1.0, 1.0)
	var win := DisplayServer.window_get_size()
	var sa := DisplayServer.get_display_safe_area()
	if win.x <= 0 or win.y <= 0 or sa.size.x <= 0 or sa.size.y <= 0:
		return Rect2(0.0, 0.0, 1.0, 1.0)
	return Rect2(
		Vector2(float(sa.position.x) / win.x, float(sa.position.y) / win.y),
		Vector2(float(sa.size.x) / win.x, float(sa.size.y) / win.y))


func _sx(f: float, sr: Rect2) -> float:
	return size.x * (sr.position.x + f * sr.size.x)


func _sy(f: float, sr: Rect2) -> float:
	return size.y * (sr.position.y + f * sr.size.y)


## Everything the pad draws, in canvas coordinates, scaled to the window.
func _layout() -> Dictionary:
	var m := minf(size.x, size.y)
	var sr := _safe_rect()
	# Placed around the HUD rather than on top of it: the move plates own the left
	# bottom corner, the battle log the right one, and the player plates the top
	# corners, so the sticks sit above those and pause goes top centre.
	return {
		"move": {"c": Vector2(_sx(0.10, sr), _sy(0.60, sr)), "r": m * 0.125},
		"cam": {"c": Vector2(_sx(0.89, sr), _sy(0.70, sr)), "r": m * 0.092},
		"buttons": {
			"mov1": {"c": Vector2(_sx(0.625, sr), _sy(0.68, sr)), "r": m * 0.062, "label": "1"},
			"mov2": {"c": Vector2(_sx(0.685, sr), _sy(0.78, sr)), "r": m * 0.062, "label": "2"},
			"mov3": {"c": Vector2(_sx(0.625, sr), _sy(0.88, sr)), "r": m * 0.062, "label": "3"},
			"mov4": {"c": Vector2(_sx(0.565, sr), _sy(0.78, sr)), "r": m * 0.062, "label": "4"},
			"jump": {"c": Vector2(_sx(0.80, sr), _sy(0.56, sr)), "r": m * 0.056, "label": "A"},
			"dodge": {"c": Vector2(_sx(0.875, sr), _sy(0.56, sr)), "r": m * 0.056, "label": "B"},
			"lock_on": {"c": Vector2(_sx(0.725, sr), _sy(0.56, sr)), "r": m * 0.05, "label": "L"},
			"descend": {"c": Vector2(_sx(0.245, sr), _sy(0.60, sr)), "r": m * 0.042, "label": "V"},
		},
		"pause": {"c": Vector2(_sx(0.50, sr), _sy(0.06, sr)), "r": m * 0.042},
	}


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if not active:
		return
	var l := _layout()
	_stick(l.move, _stick_vec.move, true)
	_stick(l.cam, _stick_vec.cam, false)
	for id in l.buttons:
		var b: Dictionary = l.buttons[id]
		_round_button(b.c, b.r, b.label, _touches.values().has(id) or _held.has(id))
	# Pause, top right: two bars.
	var p: Dictionary = l.pause
	var on := _touches.values().has("pause")
	draw_circle(p.c, p.r, Color(1, 1, 1, 0.30 if on else 0.13), true, -1.0, true)
	draw_arc(p.c, p.r, 0.0, TAU, 48, Color(1, 1, 1, 0.45), 2.0, true)
	var bar: float = p.r * 0.18
	var tall: float = p.r * 0.42
	draw_rect(Rect2(p.c + Vector2(-bar * 1.8, -tall), Vector2(bar, tall * 2.0)), Color(1, 1, 1, 0.85))
	draw_rect(Rect2(p.c + Vector2(bar * 0.8, -tall), Vector2(bar, tall * 2.0)), Color(1, 1, 1, 0.85))
	# Labels for the sticks, small and out of the thumb's way.
	_text("MOVE", Vector2(l.move.c.x, l.move.c.y + l.move.r * 1.16), int(l.move.r * 0.28), Color(1, 1, 1, 0.35))
	_text("LOOK", Vector2(l.cam.c.x, l.cam.c.y + l.cam.r * 1.18), int(l.cam.r * 0.28), Color(1, 1, 1, 0.35))


func _stick(circle: Dictionary, v: Vector2, move: bool) -> void:
	var c: Vector2 = circle.c
	var r: float = circle.r
	var tint := Color(0.55, 0.85, 1.0) if move else Color(1.0, 0.78, 0.45)
	draw_circle(c, r, Color(0, 0, 0, 0.18), true, -1.0, true)
	draw_circle(c, r, Color(tint, 0.08), true, -1.0, true)
	draw_arc(c, r, 0.0, TAU, 64, Color(tint, 0.55), 3.0, true)
	draw_arc(c, r * 0.55, 0.0, TAU, 48, Color(tint, 0.22), 2.0, true)
	var thumb := c + v * r * 0.55
	draw_circle(thumb, r * 0.42, Color(tint, 0.38), true, -1.0, true)
	draw_arc(thumb, r * 0.42, 0.0, TAU, 48, Color(tint, 0.75), 2.0, true)


func _round_button(c: Vector2, r: float, label: String, on: bool) -> void:
	draw_circle(c, r, Color(0, 0, 0, 0.18), true, -1.0, true)
	draw_circle(c, r, Color(1, 1, 1, 0.26 if on else 0.12), true, -1.0, true)
	draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.62 if on else 0.40), 2.5, true)
	_text(label, c, int(r * 1.05), Color(1, 1, 1, 0.92))


func _text(txt: String, center: Vector2, px: int, col: Color) -> void:
	if px < 8:
		return
	var ts := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	draw_string(_font, center + Vector2(-ts.x * 0.5, ts.y * 0.32), txt,
		HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


# ------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_begin(event.index, event.position)
		else:
			_end(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_move(event.index, event.position)
		get_viewport().set_input_as_handled()
	elif allow_mouse and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin(-1, event.position)
		else:
			_end(-1)
	elif allow_mouse and event is InputEventMouseMotion and _touches.has(-1):
		_move(-1, event.position)


func _begin(index: int, pos: Vector2) -> void:
	if _touches.has(index):
		return
	var l := _layout()
	if pos.distance_to(l.move.c) <= l.move.r * 1.25:
		_touches[index] = "move"
		_aim_stick("move", pos)
		return
	if pos.distance_to(l.cam.c) <= l.cam.r * 1.25:
		_touches[index] = "cam"
		_aim_stick("cam", pos)
		return
	if pos.distance_to(l.pause.c) <= l.pause.r * 1.4:
		_touches[index] = "pause"
		queue_redraw()
		if main and main.has_method("toggle_pause"):
			main.toggle_pause()
		return
	for id in l.buttons:
		var b: Dictionary = l.buttons[id]
		if pos.distance_to(b.c) <= b.r * 1.2:
			_touches[index] = id
			_press(id)
			return


func _move(index: int, pos: Vector2) -> void:
	if not _touches.has(index):
		return
	var id: String = _touches[index]
	if id == "move" or id == "cam":
		_aim_stick(id, pos)


func _end(index: int) -> void:
	if not _touches.has(index):
		return
	var id: String = _touches[index]
	_touches.erase(index)
	if id == "move" or id == "cam":
		_stick_vec[id] = Vector2.ZERO
		_feed_stick(id, Vector2.ZERO)
	elif id == "pause":
		pass
	else:
		_release(id)
	queue_redraw()


func _aim_stick(kind: String, pos: Vector2) -> void:
	var l := _layout()
	var circle: Dictionary = l[kind]
	var v: Vector2 = (pos - circle.c) / circle.r
	if v.length() > 1.0:
		v = v.normalized()
	var len := v.length()
	if len > 0.08:
		v = v * ((len - 0.08) / 0.92)
	else:
		v = Vector2.ZERO
	_stick_vec[kind] = v
	_feed_stick(kind, v)
	queue_redraw()


func _feed_stick(kind: String, v: Vector2) -> void:
	var p := "move" if kind == "move" else "cam"
	_feed(p + "_left", maxf(-v.x, 0.0))
	_feed(p + "_right", maxf(v.x, 0.0))
	_feed(p + "_down", maxf(v.y, 0.0))
	_feed(p + "_up", maxf(-v.y, 0.0))


func _feed(action: String, strength: float) -> void:
	if strength > 0.06:
		Input.action_press(action, strength)
		_fed[action] = true
	elif _fed.has(action):
		Input.action_release(action)
		_fed.erase(action)


func _press(id: String) -> void:
	if not InputMap.has_action(id):
		return
	Input.action_press(id)
	_held[id] = id
	queue_redraw()


func _release(id: String) -> void:
	if _held.has(id):
		Input.action_release(id)
		_held.erase(id)
	queue_redraw()


func _release_all() -> void:
	for a in _fed.keys():
		if InputMap.has_action(a):
			Input.action_release(a)
	_fed.clear()
	for a in _held.keys():
		if InputMap.has_action(a):
			Input.action_release(a)
	_held.clear()
	_touches.clear()
	_stick_vec = {"move": Vector2.ZERO, "cam": Vector2.ZERO}


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		_release_all()
		active_any = false
