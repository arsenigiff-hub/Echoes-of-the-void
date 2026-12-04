extends Interactable
## Physical, ray-picked control belonging to the EVA service assembly.
var repair: Node
var action_id := ""
var prompt := ""
func interact(operator: CharacterBody3D) -> void:
	if is_instance_valid(repair): repair.use_control(action_id, operator)
