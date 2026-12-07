class_name Perf
extends RefCounted
## Tiny frame profiler (Phase 11): each system adds the time its _process
## took; the F3 screen and the --dw-perf run read the averages.

static var enabled := true
static var totals := {}
static var frames := 0


static func add(label: String, start_usec: int) -> void:
	if enabled:
		totals[label] = int(totals.get(label, 0)) + (Time.get_ticks_usec() - start_usec)


## Call once per frame (the game does).
static func frame() -> void:
	frames += 1


static func reset() -> void:
	totals.clear()
	frames = 0


## label -> average milliseconds per frame, biggest first.
static func report() -> Array:
	var out := []
	for k in totals:
		out.append([k, float(totals[k]) / 1000.0 / maxf(1.0, float(frames))])
	out.sort_custom(func(a, b): return a[1] > b[1])
	return out


static func summary(top: int = 5) -> String:
	var parts := PackedStringArray()
	for e in report().slice(0, top):
		parts.append("%s %.2f" % [e[0], e[1]])
	return "ms/frame: " + ", ".join(parts)
