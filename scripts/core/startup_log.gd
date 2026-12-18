class_name StartupLog
extends RefCounted
## Start-up stage lines ("[startup] ms  what") for the device log and
## user://logs/godot.log (iPhone: Files > On My iPhone > FLOWLINE > logs).
## Fine-grained marks inside car and cockpit setup only print until the game
## has finished starting, so browsing the garage later stays quiet.
## Playtest: fresh iPhone installs of 1.1 stopped after "world built".

static var active := true


static func mark(what: String) -> void:
	if active:
		print("[startup] %6d ms  %s" % [Time.get_ticks_msec(), what])
