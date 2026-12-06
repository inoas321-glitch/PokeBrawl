class_name TouchControls
extends Control
## On-screen controls for phones and tablets (Android / iOS).
##
## The desktop game is keyboard, mouse and gamepad only. This layer adds what a
## touch screen needs, in three contexts:
##  - battle: a movement stick, a camera stick, the four move buttons and jump,
##    dodge, lock-on and descend, plus swipe anywhere else to rotate the camera.
##  - pause: RESUME / QUIT buttons.
##  - result (after the KO choices appear): REMATCH / MENU buttons.
## Menus keep the game's own tap zones (they work through the mouse emulation
## Godot does from touches), so this layer stays out of their way there.
##
## Multi-touch is handled by hand in _input(): every finger keeps its own index,
## so moving, aiming and pressing a move at the same time works. Stick output is
## smoothed (the out vector chases the finger with a short lag), which makes both
## the movement and the camera turn gradual instead of steppy.

## True while this layer is taking input. The camera and the click-to-capture
## handler read it to ignore the mouse events Godot emulates from the same touches.
static var active_any := false

## Set from main: the battle scene (main.gd).
var main
## Test on a desktop with --touch: let the mouse drive the pad too.
var allow_mouse := false

var active := false
var _ctx := "battle"

var _font: Font = ThemeDB.fallback_font
var _touches := {}          # finger index -> control id
var _stick_vec := {"move": Vector2.ZERO, "cam": Vector2.ZERO}   # finger target
var _stick_out := {"move": Vector2.ZERO, "cam": Vector2.ZERO}   # smoothed output
var _fed := {}              # action -> true, so releases only touch what we pressed
var _held := {}             # button id -> action
var _last_size := Vector2.ZERO
var _sb_normal: StyleBoxFlat
var _sb_pressed: StyleBoxFlat

const LOOK_SENS := 0.0035
const SMOOTH := 30.0


func _ready() -> void:
	name = "TouchControls"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	set_process_input(false)
	visible = false
	_sb_normal = _make_sb(Color(0, 0, 0, 0.38), Color(1, 1, 1, 0.55))
	_sb_pressed = _make_sb(Color(0.35, 0.62, 1.0, 0.50), Color(1, 1, 1, 0.95))


func _make_sb(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(20)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _context() -> String:
	if main == null:
		return "battle"
	var menu = main.get("menu")
	if menu and menu.is_open:
		return "menu"
	if main.get("player") == null:
		return "none"
	if main.paused:
		return "pause"
	if main._end_t > main.CHOICES_AT:
		return "result"
	if main._end_t >= 0.0 or main.intro_t > 0.0:
		return "none"
	return "battle"


func _process(delta: float) -> void:
	if size != _last_size:
		_last_size = size
		queue_redraw()
	if not active:
		return
	var ctx := _context()
	if ctx != _ctx:
		_ctx = ctx
		_release_all()
	visible = ctx != "none"
	if ctx == "battle":
		# Smooth the stick outputs toward the fingers, then feed the actions.
		var w := 1.0 - exp(-SMOOTH * maxf(delta, 0.001))
		for kind in ["move", "cam"]:
			var out: Vector2 = (_stick_out[kind] as Vector2).lerp(_stick_vec[kind], w)
			if out.length() < 0.002 and (_stick_vec[kind] as Vector2) == Vector2.ZERO:
				out = Vector2.ZERO
			_stick_out[kind] = out
			_feed_stick(kind, out)
		queue_redraw()
	elif ctx == "pause" or ctx == "result":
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
	if not v:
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
## Battle controls sit around the HUD rather than on top of it: the move plates own
## the left bottom corner, the battle log the right one, and the player plates the
## top corners, so the sticks sit above those and pause goes top centre.
func _layout() -> Dictionary:
	var m := minf(size.x, size.y)
	var sr := _safe_rect()
	var panel_s := Vector2(m * 0.37, m * 0.115)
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
		"back": {"c": Vector2(_sx(0.085, sr), _sy(0.88, sr)), "s": Vector2(m * 0.20, m * 0.095)},
		"panel": {
			"a": {"c": Vector2(_sx(0.36, sr), _sy(0.84, sr)), "s": panel_s},
			"b": {"c": Vector2(_sx(0.64, sr), _sy(0.84, sr)), "s": panel_s},
		},
	}


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if not active or _ctx == "none":
		return
	if _ctx == "menu":
		var bl: Dictionary = _layout().back
		_rect_button(bl.c, bl.s, "BACK", false)
		return
	if _ctx == "pause" or _ctx == "result":
		_panel()
		return
	var l := _layout()
	_stick(l.move, _stick_out.move, true)
	_stick(l.cam, _stick_out.cam, false)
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


func _panel() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.22))
	var l := _layout()
	var labels := ["RESUME", "QUIT"] if _ctx == "pause" else ["REMATCH", "MENU"]
	for i in 2:
		var id := "a" if i == 0 else "b"
		var b: Dictionary = l.panel[id]
		_rect_button(b.c, b.s, labels[i], _touches.values().has(id))
	var head := "PAUSED" if _ctx == "pause" else ""
	if head != "":
		_text(head, Vector2(size.x * 0.5, size.y * 0.30), int(minf(size.x, size.y) * 0.07), Color(1, 1, 1, 0.85))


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


func _rect_button(c: Vector2, s: Vector2, label: String, on: bool) -> void:
	draw_style_box(_sb_pressed if on else _sb_normal, Rect2(c - s * 0.5, s))
	var px := int(s.y * 0.40)
	while px > 10 and _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > s.x * 0.86:
		px -= 2
	_text(label, c, px, Color(1, 1, 1, 0.95))


func _text(txt: String, center: Vector2, px: int, col: Color) -> void:
	if px < 8:
		return
	var ts := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	draw_string(_font, center + Vector2(-ts.x * 0.5, ts.y * 0.32), txt,
		HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


# ------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	if not active or _ctx == "none":
		return
	if _ctx == "menu":
		# Menus own their taps (their tap zones); only the BACK button is ours, and
		# everything else falls through untouched.
		if (event is InputEventScreenTouch and event.pressed) or (allow_mouse and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
			if _back_hit(event.position):
				_tap_action("menu_back")
				get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_begin(event.index, event.position)
		else:
			_end(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_move(event.index, event.position, event.relative)
		get_viewport().set_input_as_handled()
	elif allow_mouse and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin(-1, event.position)
		else:
			_end(-1)
	elif allow_mouse and event is InputEventMouseMotion and _touches.has(-1):
		_move(-1, event.position, event.relative)


## Fallback for the overlay buttons, through the unhandled-input path as well:
## if _input is ever skipped for this node, the same taps still land here. A tap
## _input already handled never reaches this far, so nothing fires twice.
func _unhandled_input(event: InputEvent) -> void:
	if not active or _ctx == "battle" or _ctx == "none":
		return
	if _ctx == "menu":
		if event is InputEventScreenTouch and event.pressed and _back_hit(event.position):
			_tap_action("menu_back")
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch and event.pressed:
		_begin(event.index, event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_move(event.index, event.position, event.relative)
		get_viewport().set_input_as_handled()


func _begin(index: int, pos: Vector2) -> void:
	if _touches.has(index):
		return
	var l := _layout()
	if _ctx == "pause" or _ctx == "result":
		for id in ["a", "b"]:
			var b: Dictionary = l.panel[id]
			if Rect2(b.c - b.s * 0.5, b.s).grow(28.0).has_point(pos):
				_touches[index] = id
				_panel_press(id)
				queue_redraw()
				return
		return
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
	# Anywhere else: drag to rotate the camera, like swiping in other mobile games.
	_touches[index] = "lookdrag"


func _back_hit(pos: Vector2) -> bool:
	var b: Dictionary = _layout().back
	return Rect2(b.c - b.s * 0.5, b.s).grow(24.0).has_point(pos)


## A synthetic press+release of a menu action, so event-driven handlers (the
## menus' back, for instance) see it exactly like a real button.
func _tap_action(action: String) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	Input.parse_input_event(e)
	var e2 := InputEventAction.new()
	e2.action = action
	e2.pressed = false
	Input.parse_input_event(e2)
	queue_redraw()


## Tap test for the overlay buttons, callable from any input path (the pad's own
## _input/_unhandled_input, or the HUD's). Returns true when the tap landed on a
## button and was acted on.
func overlay_tap(pos: Vector2) -> bool:
	var ctx := _context()
	if ctx == "menu":
		if _back_hit(pos):
			_ctx = ctx
			_tap_action("menu_back")
			return true
		return false
	if ctx == "pause" or ctx == "result":
		var l := _layout()
		for id in ["a", "b"]:
			var b: Dictionary = l.panel[id]
			if Rect2(b.c - b.s * 0.5, b.s).grow(28.0).has_point(pos):
				_ctx = ctx
				_panel_press(id)
				return true
	return false


func _panel_press(id: String) -> void:
	if main == null:
		return
	if _ctx == "pause":
		if id == "a":
			main.toggle_pause()
		else:
			main.back_to_menu()
	elif _ctx == "result":
		if id == "a":
			if main.net == null:
				main.rematch()
			else:
				main._vote_rematch(main.net.me)
		else:
			if main.net:
				main._to_selection(true)
			else:
				main.back_to_menu()
	queue_redraw()


func _move(index: int, pos: Vector2, rel: Vector2) -> void:
	if not _touches.has(index):
		return
	var id: String = _touches[index]
	if id == "move" or id == "cam":
		_aim_stick(id, pos)
	elif id == "lookdrag":
		_look_by(rel)


## Swipe to look: turns the battle camera with the finger, mirroring the mouse
## handler in battle_camera.gd (including the lock-on flick between targets).
func _look_by(rel: Vector2) -> void:
	if main == null or main.camera == null:
		return
	var cam = main.camera
	var r := rel.limit_length(90.0)
	if cam.target and is_instance_valid(cam.target) and cam.target.locked:
		cam._mouse_sweep += r.x
		if absf(cam._mouse_sweep) > 140.0:
			cam.target.switch_target(1 if cam._mouse_sweep > 0.0 else -1)
			cam._mouse_sweep = 0.0
	cam.yaw -= r.x * LOOK_SENS
	cam.pitch = clampf(cam.pitch - r.y * LOOK_SENS, -1.1, 0.35)
	cam._manual = 0.0


func _end(index: int) -> void:
	if not _touches.has(index):
		return
	var id: String = _touches[index]
	_touches.erase(index)
	if id == "move" or id == "cam":
		_stick_vec[id] = Vector2.ZERO
	elif id == "a" or id == "b" or id == "pause" or id == "lookdrag":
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
	_stick_out = {"move": Vector2.ZERO, "cam": Vector2.ZERO}


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		_release_all()
		active_any = false
