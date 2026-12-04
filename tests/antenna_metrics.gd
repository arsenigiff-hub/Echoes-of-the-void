extends RefCounted
## Test-only observation of real hand skeletons and articulated hardware.
var failures: Array[String] = []
var samples := 0
var full_contact_samples := 0
var max_wrist := 0.0
var max_contact := 0.0
var max_reach := 0.0
var max_upper_length_error := 0.0
var max_lower_length_error := 0.0
var pivot_samples := {}
var observed_colliders := {}
var collider_contact_rest := {}
var action_metrics := {}

func check(condition: bool, message: String) -> void:
	if not condition and not failures.has(message):
		failures.append(message)
		print("ANTENNA_CHECK_FAIL ",message)

func observe(controller: Node3D) -> void:
	var pivots: Dictionary = controller.get("pivots")
	for label: String in pivots:
		var pivot: Node3D = pivots[label]
		if not is_instance_valid(pivot): continue
		if not pivot_samples.has(label): pivot_samples[label] = {}
		var angles := pivot.rotation.snapped(Vector3.ONE*0.01)
		var origin := pivot.transform.origin.snapped(Vector3.ONE*0.0001)
		pivot_samples[label][str(origin) + ":" + str(angles)] = true
	for body: PhysicsBody3D in controller.find_children("*","PhysicsBody3D",true,false):
		observed_colliders[str(body.get_path())] = body.global_transform
		var action: String = str(body.get("action_id"))
		var contacts: Dictionary = controller.get("contacts")
		if contacts.has(action):
			var contact: Node3D = contacts[action]
			var relative := contact.global_transform.affine_inverse()*body.global_transform
			var path := str(body.get_path())
			if not collider_contact_rest.has(path): collider_contact_rest[path] = relative
			else:
				var rest: Transform3D = collider_contact_rest[path]
				check(relative.origin.distance_to(rest.origin)<0.001,"collider drifts away from its moving contact: "+action)
	var hand: Node3D = controller.get("hand")
	if not is_instance_valid(hand) or not hand.visible: return
	samples += 1
	var skeleton: Skeleton3D = hand.get("skeleton")
	skeleton.force_update_all_bone_transforms()
	var bones: Array = hand.get("limb_bones")
	var upper := skeleton.get_bone_global_pose(bones[0])
	var forearm := skeleton.get_bone_global_pose(bones[1])
	var wrist := skeleton.get_bone_global_pose(bones[2])
	var lengths: Vector2 = hand.get("limb_lengths")
	var upper_error := absf(upper.origin.distance_to(forearm.origin)-lengths.x)
	var lower_error := absf(forearm.origin.distance_to(wrist.origin)-lengths.y)
	max_upper_length_error = maxf(max_upper_length_error,upper_error)
	max_lower_length_error = maxf(max_lower_length_error,lower_error)
	check(upper_error<0.001,"upper arm changes anatomical length")
	check(lower_error<0.001,"forearm changes anatomical length")
	for index in bones:
		check(skeleton.get_bone_pose_scale(index).is_equal_approx(Vector3.ONE),"an arm bone is scaled")
	if float(hand.get("contact_amount"))<0.98: return
	full_contact_samples += 1
	var angle := rad_to_deg(acos(clampf((wrist.origin-forearm.origin).normalized().dot(wrist.basis.y.normalized()),-1,1)))
	max_wrist = maxf(max_wrist,angle)
	max_contact = maxf(max_contact,float(hand.get("contact_error")))
	max_reach = maxf(max_reach,float(hand.get("reach_error")))
	var action := str(controller.get("_action"))
	if action == "crank" and float(hand.get("contact_amount")) > 0.999:
		var shaft: Node3D = controller.get("contacts")["crank"]
		check(absf(hand.global_basis.x.normalized().dot(shaft.global_basis.y.normalized())) > 0.999, "bar grip is perpendicular to the actual handle axle")
		var elbow_q := skeleton.get_bone_pose_rotation(bones[1]).normalized()
		var pronation := Quaternion(0, elbow_q.y, 0, elbow_q.w).normalized()
		var swing := (elbow_q * pronation.inverse()).normalized()
		if swing.get_angle() > 0.01:
			check(absf(swing.get_axis().x) > 0.999, "elbow bends sideways instead of in its hinge plane")
		check(absf(wrapf(2.0 * atan2(pronation.y, pronation.w), -PI, PI)) <= deg_to_rad(80.1), "forearm pronation exceeds the antenna pose limit")

	if not action_metrics.has(action): action_metrics[action] = {"samples":0,"wrist":0.0,"contact":0.0,"reach":0.0}
	var metrics: Dictionary = action_metrics[action]
	metrics.samples += 1
	metrics.wrist = maxf(float(metrics.wrist), angle)
	metrics.contact = maxf(float(metrics.contact), float(hand.get("contact_error")))
	metrics.reach = maxf(float(metrics.reach), float(hand.get("reach_error")))
	check(angle<55.0,"full-contact wrist exceeds 55 degrees")
	check(float(hand.get("contact_error"))<0.004,"hand loses contact with the moving hardware")
	check(float(hand.get("reach_error"))<0.003,"hardware lies beyond anatomical reach")

func report() -> Dictionary:
	var coverage := {}
	for label in pivot_samples: coverage[label] = pivot_samples[label].size()
	return {"hand_samples":samples,"full_contact_samples":full_contact_samples,
		"max_wrist_degrees":max_wrist,"max_contact_metres":max_contact,
		"max_reach_error_metres":max_reach,"max_upper_length_error_metres":max_upper_length_error,
		"max_lower_length_error_metres":max_lower_length_error,"pivot_pose_counts":coverage,
		"observed_colliders":observed_colliders.size(),"by_action":action_metrics,"failures":failures}
