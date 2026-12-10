extends Node
## Spatial protection for readable instrument faces; the rest of the frame keeps PS1.
class MaskCanvas extends Node2D:
	var patches: Array[Dictionary] = []
	func redraw_immediate() -> void:
		var item:=get_canvas_item()
		RenderingServer.canvas_item_clear(item)
		for patch in patches:
			var points: PackedVector2Array = patch.points
			var center := Vector2.ZERO
			for point in points: center += point
			center /= points.size()
			var outside := PackedVector2Array()
			for point in points: outside.append(point+(point-center).normalized()*3.0)
			var white := Color(patch.amount,patch.amount,patch.amount,1.0)
			for i in points.size():
				var next := (i+1)%points.size()
				RenderingServer.canvas_item_add_polygon(item,PackedVector2Array([points[i],points[next],outside[next],outside[i]]),PackedColorArray([white,white,Color(0,0,0,1),Color(0,0,0,1)]))
			RenderingServer.canvas_item_add_polygon(item,points,PackedColorArray([white]))

var ship: Node3D
var player: Player
var material: ShaderMaterial
var mask_view: SubViewport
var canvas: MaskCanvas
var targets: Array[Dictionary] = []
var active_patches := 0
var _registered := false
var _clock := 0.0
var _last_delta := 1.0/60.0
var _visibility_exclusions: Array[RID] = []

func configure(hub: Node3D, operator: Player, effect: ShaderMaterial) -> void:
	ship=hub;player=operator;material=effect

func _ready() -> void:
	mask_view=SubViewport.new()
	mask_view.name="InstrumentReadabilityTexture"
	mask_view.disable_3d=true
	mask_view.transparent_bg=true
	mask_view.render_target_update_mode=SubViewport.UPDATE_ONCE
	add_child(mask_view)
	canvas=MaskCanvas.new()
	var additive:=CanvasItemMaterial.new()
	additive.blend_mode=CanvasItemMaterial.BLEND_MODE_ADD
	canvas.material=additive
	mask_view.add_child(canvas)
	material.set_shader_parameter("readability_mask",mask_view.get_texture())
	material.set_shader_parameter("readability_enabled",false)
	if DisplayServer.get_name()!="headless":RenderingServer.frame_pre_draw.connect(_before_frame)

func _add(node: Node3D, points: PackedVector3Array, owner: Node3D, label: String, radius:=1.6, powered:=false) -> void:
	targets.append({"node":node,"points":points,"owner":owner,"label":label,"range":radius,"powered":powered,"amount":0.0,"visible":false,"next_check":0.0})

func _quad(mesh: MeshInstance3D, owner: Node3D, label: String) -> void:
	var quad:=mesh.mesh as QuadMesh
	if quad==null:return
	var half:=quad.size*.5
	_add(mesh,PackedVector3Array([Vector3(-half.x,-half.y,0),Vector3(half.x,-half.y,0),Vector3(half.x,half.y,0),Vector3(-half.x,half.y,0)]),owner,label)

func _surface(mesh: MeshInstance3D, rectangle: Rect2, owner: Node3D, label: String, ellipse:=false, powered:=false, front:=0.30) -> void:
	var center:=rectangle.get_center()
	var geometry:=mesh.mesh.generate_triangle_mesh()
	var start:=Vector3(center.x,center.y,front)
	var end:=Vector3(center.x,center.y,0.075)
	var hit:=geometry.intersect_segment(start,end)
	# A hose may cross in front of the generator's blue glass. Locate the glass
	# behind it; the world visibility check still suppresses an occluded patch.
	if label=="OxygenDisplay":
		for i in 8:
			if hit.is_empty() or hit.normal.z>=.3:break
			start=hit.position-Vector3(0,0,.0005)
			hit=geometry.intersect_segment(start,end)
	if hit.is_empty() or hit.normal.z<.3:return
	var points:=PackedVector3Array()
	if ellipse:
		for i in 20:
			var angle:=TAU*float(i)/20
			points.append(Vector3(center.x+cos(angle)*rectangle.size.x*.5,center.y+sin(angle)*rectangle.size.y*.5,hit.position.z+.001))
	else:
		for point in [rectangle.position,rectangle.position+Vector2(rectangle.size.x,0),rectangle.end,rectangle.position+Vector2(0,rectangle.size.y)]:
			points.append(Vector3(point.x,point.y,hit.position.z+.001))
	_add(mesh,points,owner,label,1.6,powered)

func _box(node: Node3D, owner: Node3D, label: String, radius:=1.15) -> void:
	var visuals: Array[Node]=node.find_children("*","MeshInstance3D",true,false)
	if node is MeshInstance3D:visuals.push_front(node)
	var points:=PackedVector3Array()
	for visual: MeshInstance3D in visuals:
		if visual.mesh==null:continue
		var bounds:=visual.get_aabb()
		for i in 8:
			var point:=bounds.position+Vector3(bounds.size.x if i&1 else 0,bounds.size.y if i&2 else 0,bounds.size.z if i&4 else 0)
			points.append(node.to_local(visual.to_global(point)))
	if not points.is_empty():_add(node,points,owner,label,radius)

func _register() -> void:
	var flow:=ship.get_node_or_null("StoryProgression")
	if flow==null or flow.get("ui")==null:return
	var ui: Node3D=flow.get("ui")
	for parent: Node3D in [ui.get("_paper_record"),ui.get("_paper_card"),ui.get("panel")]:
		for mesh: MeshInstance3D in parent.find_children("*","MeshInstance3D",true,false):
			if mesh.mesh is QuadMesh:_quad(mesh,parent,str(parent.name))
	var console:=ship.get_node("TripoConsole0") as Node3D
	for mesh: MeshInstance3D in console.find_children("*","MeshInstance3D",true,false):
		_surface(mesh,Rect2(-.19,.548,.38,.304),console,"NavigationCRT",false,true)
	var oxygen:=ship.get_node("TripoOxygenGenerator") as Node3D
	for mesh: MeshInstance3D in oxygen.find_children("*","MeshInstance3D",true,false):
		_surface(mesh,Rect2(.102,.676,.037,.028),oxygen,"OxygenDisplay",false,true,0.50)
		_surface(mesh,Rect2(-.2835,.5235,.061,.061),oxygen,"OxygenPressureLeft",true)
		_surface(mesh,Rect2(.2115,.5205,.067,.067),oxygen,"OxygenPressureRight",true)
	for key: String in ui.get("keys"):
		var node: Node3D=ui.get("keys")[key]
		if node:_box(node,ui.get("keypad"),"Key_"+key)
	# Radio hardware is already legible; protect only labels that the audit found
	# ambiguous, rather than clearing the receiver or the external service box.
	var wiring: Node3D=ship.get("_breaker_wiring")
	_visibility_exclusions=[player.get_rid(),ship.get_node("BreakerPanel").get_rid()]
	for side in [-1,1]:
		for i in 10:
			var center:=Vector3(.265*side,.756-.069*i,.234)
			var points:=PackedVector3Array()
			for offset in [Vector2(-.024,-.024),Vector2(.024,-.024),Vector2(.024,.024),Vector2(-.024,.024)]:
				points.append(center+Vector3(offset.x,offset.y,0))
			_add(wiring,points,wiring,"BreakerSymbol_%s_%d"%[side,i])
			targets[-1]["focus"]=wiring
	var solar:=ship.get_node_or_null("SolarRepair")
	if solar and solar.get("remote"):
		# These generous pick boxes are invisible; actual mesh collisions behind
		# them still participate in the visibility ray.
		for control: CollisionObject3D in solar.get("controls").values():
			_visibility_exclusions.append(control.get_rid())
		var art: Node3D=solar.get("art")
		for tag: MeshInstance3D in art.find_children("*Tag*Art","MeshInstance3D",true,false):
			_box(tag,art,str(tag.name),1.6)
		var glass: Node3D=solar.get("station").find_child("DiagnosticGlass*",true,false)
		for mesh: MeshInstance3D in glass.find_children("*","MeshInstance3D",true,false):
			_box(mesh,art,"SolarDiagnosticGlass",1.6)
	_registered=true

func _unoccluded(target: Dictionary, camera: Camera3D, point: Vector3) -> bool:
	var query:=PhysicsRayQueryParameters3D.create(camera.global_position,point,1)
	query.exclude=_visibility_exclusions
	var hit:=ship.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():return true
	var collider: Node=hit.collider
	var owner: Node3D=target.owner
	return (collider==owner or owner.is_ancestor_of(collider)) and hit.position.distance_to(point)<.035

func _process(delta: float) -> void:
	_clock+=delta
	_last_delta=delta
	if DisplayServer.get_name()=="headless":_update_mask(delta)

func _before_frame() -> void:
	# Tweens have finished by this point. Direct canvas commands avoid a second
	# deferred draw which would leave the cutout one frame behind held paper.
	if can_process() and is_processing():_update_mask(_last_delta)

func _update_mask(delta: float) -> void:
	if not is_inside_tree():return
	if not _registered:_register()
	if not is_instance_valid(player):return
	var camera:=get_viewport().get_camera_3d()
	if camera==null:return
	var screen_size:=get_viewport().get_visible_rect().size
	if screen_size.x<1 or screen_size.y<1:return
	var target_size:=Vector2i(maxi(1,int(screen_size.x*.5)),maxi(1,int(screen_size.y*.5)))
	var resized:=mask_view.size!=target_size
	mask_view.size=target_size
	var patches: Array[Dictionary] = []
	for target in targets:
		var node: Node3D=target.node
		if target.has("focus") and not target.focus.is_focused():
			target.amount=0.0;target.visible=false;target.next_check=0.0
			continue
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			target.amount=0.0;target.visible=false;target.next_check=0.0
			continue
		if target.powered and not bool(ship.get("powered")):
			target.amount=0.0;target.visible=false;target.next_check=0.0
			continue
		var center:=Vector3.ZERO
		for point: Vector3 in target.points:center+=node.to_global(point)
		center/=target.points.size()
		var distance:=camera.global_position.distance_to(center)
		if distance>float(target.range) or camera.is_position_behind(center):
			target.amount=0.0;target.visible=false;target.next_check=0.0
			continue
		if _clock>=float(target.next_check):
			target.visible=_unoccluded(target,camera,center)
			target.next_check=_clock+.12
		var wanted:=1.0-smoothstep(float(target.range)-.3,float(target.range),distance) if target.visible else 0.0
		target.amount=move_toward(float(target.amount),wanted,delta*8)
		if float(target.amount)<.001:continue
		var projected:=PackedVector2Array()
		var behind:=false
		for point: Vector3 in target.points:
			var world:=node.to_global(point)
			if camera.is_position_behind(world):behind=true;break
			projected.append(camera.unproject_position(world))
		if behind:continue
		var hull:=Geometry2D.convex_hull(projected)
		if hull.size()<4:continue
		hull.remove_at(hull.size()-1)
		var bounds:=Rect2(hull[0],Vector2.ZERO)
		for point in hull:bounds=bounds.expand(point)
		if bounds.size.x<10 or bounds.size.y<10 or bounds.get_area()>screen_size.x*screen_size.y*.65:continue
		if not bounds.intersects(Rect2(Vector2.ZERO,screen_size)):continue
		var scaled:=PackedVector2Array()
		for point in hull:scaled.append(point*.5)
		patches.append({"points":scaled,"amount":target.amount,"label":target.label})
	active_patches=patches.size()
	material.set_shader_parameter("readability_enabled",active_patches>0)
	if resized or canvas.patches!=patches:
		canvas.patches=patches
		canvas.redraw_immediate()
		mask_view.render_target_update_mode=SubViewport.UPDATE_ONCE

func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_before_frame):RenderingServer.frame_pre_draw.disconnect(_before_frame)
	if material:
		material.set_shader_parameter("readability_enabled",false)
		material.set_shader_parameter("readability_mask",null)
