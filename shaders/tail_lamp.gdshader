shader_type spatial;
// The player's tail lamps: red running light, much brighter red when
// braking, and the turn signal (the centre bar stays red) blinks amber in the lamp on that side (the
// car's own lamp, no separate indicator boxes: playtest).
render_mode cull_back;

uniform float glow = 2.6;          // red emission
uniform float amber = 2.6;         // turn-signal emission
uniform vec3 off_albedo : source_color = vec3(0.32, 0.02, 0.02);
uniform float blink_side = 0.0;    // -1 left, 1 right, 2 both (hazards), 3 whole lamp (bikes), 0 off

varying float side;

void vertex() {
	side = VERTEX.x;
}

void fragment() {
	float bl = (abs(blink_side) > 2.5 || abs(blink_side) > 1.5 && abs(side) > 0.25 || side * blink_side > 0.25) ? 1.0 : 0.0;
	ALBEDO = mix(off_albedo, vec3(0.9, 0.4, 0.04), bl);
	EMISSION = mix(vec3(1.0, 0.02, 0.012) * glow, vec3(1.0, 0.3, 0.0) * amber, bl);
	ROUGHNESS = 0.15;
}
