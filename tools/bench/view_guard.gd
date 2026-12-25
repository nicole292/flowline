extends Node
## Stops a benchmark that does not measure what was asked for. NOT part of the
## game: the bench scripts add it as an autoload to a temporary copy, after the probe.
##   - an option that neither the game nor the loaded probe knows: BENCH FAIL, exit code 3
##   - another view on screen than --cam= asked for: BENCH FAIL, exit code 3
## Otherwise it prints the view that is really on screen, whenever that changes:
##   BENCH VIEW cockpit (asked: cockpit) | car vanta, cabin 14 objects, mirrors 2 ...
## (Written after --view=cockpit, which the game ignores, had labelled outside views
## as cockpit in two reports.) tests/test_bench_guard.gd keeps the lists complete.

const GAME_OPTIONS := "angles autopilot bench brake-at car cam cam-dist cap cash census crash-at dirt district env finish flow-at fps hitch-ms lineup livery memlog menu menu-at menu-dist mode model nitro-at no-autopause no-daily no-hud no-merge nodelog paint pause-at phone play pop-at popup profile quit-at restart road-at safe safe-gfx screen seed shot-prefix shot-results shots showcase skin slow slow-gpu smooth-cam splash splash-shots steer supersample tab theme turbo-at uncapped wreck-at"
const PROBE_OPTIONS := {
	"bench_probe": "bp-cap bp-dense bp-loop bp-name bp-secs bp-swap bp-warm",
	"glow_probe": "gp-after gp-blocks gp-brake gp-env gp-look gp-mirror gp-move gp-out gp-tunnel",
	"headlight_probe": "hp-after hp-blocks hp-fade",
	"material_probe": "mp-after mp-blocks mp-dense mp-env mp-here mp-lights mp-look mp-mat mp-mirror mp-move mp-out mp-own mp-places mp-set mp-side mp-tunnel mp-two",
	"room_probe": "rp-after rp-blocks rp-env rp-look rp-out rp-places rp-side",
	"shadow_probe": "sp-after sp-blocks sp-cam sp-env sp-look sp-out sp-places sp-reach sp-step sp-time",
	"startup_probe": "sp-again sp-cap sp-car sp-early sp-interrupt sp-keys sp-night sp-quit sp-shot sp-toggle sp-view",
	"traffic_probe": "tp-cars tp-dist tp-env tp-fov tp-full tp-out tp-time tp-yaw",
}
const VIEWS := ["near", "top", "cockpit"]
const SETTLE := 4   ## frames a view may take to be complete after a change

var game: Node
var a := {}
var wanted := ""
var seen := ""        ## the last view reported
var verified := false
var failed := false
var _wrong := 0


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000
	get_tree().node_added.connect(_on_node)


func _on_node(n: Node) -> void:
	if game or n.get_parent() != get_tree().root or not "sim" in n:
		return
	var probe := ""
	for p in get_tree().root.get_children():   # the probe has read the options already (on a phone they come another way)
		var file: String = p.get_script().resource_path.get_file().get_basename() if p.get_script() else ""
		if PROBE_OPTIONS.has(file):
			probe = file
			a = p.a
	game = n
	var bad := check_options(a, probe)
	if bad != "":
		fail(bad)
		return
	wanted = a.get("cam", "")


## What is wrong with these options, or "".
static func check_options(options: Dictionary, probe: String) -> String:
	var known: PackedStringArray = (GAME_OPTIONS + " " + PROBE_OPTIONS.get(probe, "")).split(" ", false)
	for k: String in options:
		if not known.has(k):
			return "unknown option --%s (the game and %s would ignore it)" % [k, probe if probe != "" else "no probe"]
	if options.has("cam"):
		if not VIEWS.has(options["cam"]):
			return "unknown view --cam=%s, there are: %s" % [options["cam"], ", ".join(VIEWS)]
		if not (options.has("play") or options.has("autopilot")):
			return "--cam=%s without --play or --autopilot: the view only exists in a race" % options["cam"]
	return ""


## The view really on screen, from what is shown and not from what was asked for:
## near, top, cockpit, or "mixed: ..." with what does not fit together.
static func view_of(g: Node) -> String:
	var cam: Camera3D = g.camera
	var inside: bool = g.cockpit.is_visible_in_tree()
	var odd := []
	if cam.get_viewport().get_camera_3d() != cam:
		odd.append("another camera draws")
	if cam.hood != inside:
		odd.append("camera %s, cabin %s" % ["inside" if cam.hood else "outside", "shown" if inside else "hidden"])
	if g.player_view._body_shown == inside:
		odd.append("car body %s" % ("shown inside" if inside else "hidden outside"))
	if inside:
		if g.cockpit._model == null or g._cockpit_car != g._loaded_car:
			odd.append("cabin of '%s' for car '%s'" % [g._cockpit_car, g._loaded_car])
		if g.cockpit._mirror_cam == null:
			odd.append("no mirrors")
	if g.process_mode != Node.PROCESS_MODE_DISABLED:   # a probe may freeze the game and move the camera itself
		var d: float = cam.global_position.distance_to(g.player_root.global_position)
		if inside != (d < 3.0):
			odd.append("camera %.1f m from the car" % d)
	if not odd.is_empty():
		return "mixed: " + ", ".join(odd)
	if inside:
		return "cockpit"
	return "top" if cam.height > 4.0 else "near"


func _process(_delta: float) -> void:
	if game == null or failed or not is_instance_valid(game) or game.state != 1:   # State.PLAYING
		_wrong = 0
		return
	var asked: String = wanted if wanted != "" else str(game.save.settings.get("camera", "near"))
	var v := view_of(game)
	if v != asked:
		_wrong += 1
		if _wrong > SETTLE:
			fail("asked for the view '%s', on screen: '%s'" % [asked, v])
		return
	_wrong = 0
	verified = true
	var line := "%s (asked: %s) | %s" % [v, asked, describe(game)]
	if line != seen:
		seen = line
		print("BENCH VIEW " + line)


## A probe changes the view on purpose.
func expect(view: String) -> void:
	wanted = view
	_wrong = 0


static func describe(g: Node) -> String:
	var s := "car %s" % g._loaded_car
	if g.cockpit.is_visible_in_tree():
		s += ", cabin %d objects, mirrors %d" % [g.cockpit.find_children("*", "GeometryInstance3D", true, false).size(),
				1 + int(g.cockpit._side_vp != null and not g.cockpit.bike and g.cockpit.side_mirror_live)]
	return s


func fail(why: String) -> void:
	failed = true
	print("BENCH FAIL " + why)
	get_tree().quit(3)


func _exit_tree() -> void:
	if not failed and wanted != "" and not verified:
		print("BENCH FAIL the view '%s' was never on screen" % wanted)
