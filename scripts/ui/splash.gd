class_name Splash
extends CanvasLayer
## The opening screen. The engine's boot splash shows the same picture
## (assets/brand/splash.png, made by tools/art/make_brand.py) while the game
## loads, so this takes over seamlessly: the picture drifts slowly closer, a
## thin orange bar fills with the real loading steps (and at least
## MIN_TIME, so it never just flashes), a tip shows under it, then it all
## fades into the menu. The music is already fading in underneath.

const PICTURE := preload("res://assets/brand/splash.png")
const BOLD := preload("res://assets/fonts/BarlowSemiCondensed-Bold.ttf")
const MEDIUM := preload("res://assets/fonts/BarlowSemiCondensed-Medium.ttf")
const ORANGE := Color(1.0, 0.5, 0.125)
const MIN_TIME := 2.6      ## seconds the bar takes at the least
const FADE := 0.55
## Never wait longer than this for the next loading step to report in: if one
## stalls or fails on some phone, the game still opens (playtest: a fresh iPhone
## install stayed on this screen). A long frame counts as MAX_STEP at most: the
## phone was busy building shaders then, not stuck.
const MAX_WAIT := 7.0
const MAX_STEP := 0.25
const TIPS := [
	"Pass close to traffic to score double.",
	"In Two-Way, the oncoming lanes score double.",
	"Tap the camera button to drive from the cockpit.",
	"Spend your cash in the garage on paint, rims and upgrades.",
	"Come back every day for a daily cash reward.",
]

var _root: Control
var _picture: TextureRect
var _fill: ColorRect
var _glow: ColorRect
var _pct: Label
var _t := 0.0
var _shown := 0.0     ## the bar as drawn, 0..1
var _target := 0.15   ## how far loading really is
var _leaving := false
var _quiet := 0.0     ## seconds since loading last moved on
var _timed_out := false


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS   # keeps running even if the game pauses
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # no taps reach the menu underneath
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	_picture = TextureRect.new()
	_picture.texture = PICTURE
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_picture)
	_picture.resized.connect(func(): _picture.pivot_offset = _picture.size * 0.5)

	# The loading bar: a hairline track, an orange fill with a soft glow,
	# LOADING on the left and the percentage on the right, a tip below.
	var box := Control.new()
	box.anchor_left = 0.27
	box.anchor_right = 0.73
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_top = -74.0
	box.offset_bottom = -30.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	var track := ColorRect.new()
	track.color = Color(1, 1, 1, 0.14)
	track.anchor_right = 1.0
	track.offset_top = 22.0
	track.offset_bottom = 25.0
	box.add_child(track)
	_glow = ColorRect.new()
	_glow.color = Color(ORANGE, 0.22)
	_glow.offset_top = 19.0
	_glow.offset_bottom = 28.0
	box.add_child(_glow)
	_fill = ColorRect.new()
	_fill.color = ORANGE
	_fill.offset_top = 22.0
	_fill.offset_bottom = 25.0
	box.add_child(_fill)
	var word := _label("LOADING", BOLD, 17, Color(1, 1, 1, 0.85))
	word.position = Vector2(0, -2)
	box.add_child(word)
	_pct = _label("0%", BOLD, 17, ORANGE)
	_pct.anchor_left = 1.0
	_pct.anchor_right = 1.0
	_pct.offset_left = -80.0
	_pct.offset_top = -2.0
	_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_pct)
	var tip := _label(TIPS[randi() % TIPS.size()], MEDIUM, 16, Color(1, 1, 1, 0.62))
	tip.anchor_right = 1.0
	tip.offset_top = 32.0
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tip)


func _label(text: String, f: Font, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Loading has reached `p` (0..1); 1.0 lets the screen leave once the bar is full.
func progress(p: float) -> void:
	if p > _target:
		_quiet = 0.0
	_target = maxf(_target, p)


func _process(dt: float) -> void:
	_t += dt
	_quiet += minf(dt, MAX_STEP)
	if _quiet > MAX_WAIT and _target < 1.0:
		_target = 1.0
		_timed_out = true
	# Slow drift closer, easing out: the car seems to roll toward you.
	var z := 1.0 + 0.055 * (1.0 - pow(1.0 - minf(_t / 6.0, 1.0), 2.0))
	_picture.scale = Vector2(z, z)
	var goal := minf(_target, _t / MIN_TIME)
	_shown = move_toward(_shown, goal, dt * 1.4)
	var w := (_fill.get_parent() as Control).size.x
	_fill.size.x = w * _shown
	_glow.size.x = w * _shown
	_pct.text = "%d%%" % int(round(_shown * 100.0))
	if _shown >= 1.0 and not _leaving:
		_leaving = true
		print("[startup] %6d ms  loading screen leaving%s" % [Time.get_ticks_msec(),
				" (timed out waiting for loading)" if _timed_out else ""])
		var tw := create_tween()
		tw.tween_interval(0.25)
		tw.tween_property(_root, "modulate:a", 0.0, FADE)
		tw.tween_callback(queue_free)
