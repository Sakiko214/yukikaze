extends RefCounted
## Pure-logic touch layer (upstream D4 decision), testable without rendering:
##  - radial dead-zone 8 px: |v| < 8 -> Vector2.ZERO; |v| >= 8 -> unit vector
##    (magnitude 1). Documented curve: binary normalization — partial-
##    deflection scaling is a possible later refinement, current contract is
##    magnitude-1 at/above the dead-zone edge.
##  - multi-touch fire counted as a Set of pointer indices: each pointer-down
##    adds, pointer-up removes, fire_count() is the live count.

const DEAD_ZONE_PX := 8.0

var fire_pointers: Dictionary = {}   # pointer-index -> true (Set semantics)

func stick_vector(v: Vector2) -> Vector2:
	var len := v.length()
	if len < DEAD_ZONE_PX:
		return Vector2.ZERO
	return v / len

func pointer_down(index: int) -> void:
	fire_pointers[index] = true

func pointer_up(index: int) -> void:
	fire_pointers.erase(index)

func fire_count() -> int:
	return fire_pointers.size()

func clear() -> void:
	fire_pointers.clear()