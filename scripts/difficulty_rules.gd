extends RefCounted
## Standard preserves the existing timings. Difficulty is saved with the run.
const PROFILES := {
	"calm":{"reserve_seconds":300.0,"purge_seconds":4.5,"drive_hold_seconds":3.0},
	"standard":{"reserve_seconds":240.0,"purge_seconds":6.0,"drive_hold_seconds":4.0},
	"tense":{"reserve_seconds":180.0,"purge_seconds":7.5,"drive_hold_seconds":5.0}
}
static func current(tree: SceneTree) -> Dictionary:
	var database:=tree.root.get_node_or_null("ProfileDB")
	var name:=str(database.get("difficulty")) if database else "standard"
	return PROFILES.get(name,PROFILES.standard).duplicate()
