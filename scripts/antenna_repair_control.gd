extends Interactable
## A pickable surface belonging to a real moving antenna mesh.
var repair: Node
var action_id := ""
var prompt := ""

func interact(operator: CharacterBody3D) -> void:
	if is_instance_valid(repair): repair.call("use_control", action_id, operator)
