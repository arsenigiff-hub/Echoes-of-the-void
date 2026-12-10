extends Node3D
## The final span of the existing A2 harness, joined to the real plug at both poses.
const SIDES := 12
const RINGS := 49
const ENTRY := Vector3(.085,0,.145)
var cable: MeshInstance3D
var plug: Node3D
var boot: MeshInstance3D
var anchor := Vector3.ZERO
var _yellow: Material
var _rubber: StandardMaterial3D

func configure(span: MeshInstance3D, connector: Node3D, fixed_end: Vector3) -> void:
	cable=span
	plug=connector
	anchor=fixed_end
	for surface in cable.mesh.get_surface_count():
		var candidate:=cable.mesh.surface_get_material(surface)
		if candidate and "Ochre" in candidate.resource_name:_yellow=candidate
	assert(_yellow!=null,"A2 harness needs its original ochre material")
	_rubber=StandardMaterial3D.new()
	_rubber.albedo_color=Color(.035,.030,.023)
	_rubber.roughness=.88
	boot=MeshInstance3D.new()
	boot.name="CableStrainRelief"
	boot.layers=1<<14
	boot.mesh=_make_boot()
	plug.add_child(boot)
	rebuild()

func _make_boot() -> ArrayMesh:
	# A seated base and tapered flexible ribs, rather than a detached flat cap.
	var radii=[.031,.033,.026,.028,.023,.026,.021,.024,.020,.022,.020,.020,.020]
	var centers:=PackedVector3Array()
	for i in 12:
		var angle:=PI*.5*i/11
		centers.append(Vector3(.046*(1-cos(angle)),0,.099+.046*sin(angle)))
	centers.append(Vector3(.090,0,.145))
	var vertices:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var indices:=PackedInt32Array()
	for ring in centers.size():
		var tangent:=(centers[mini(ring+1,centers.size()-1)]-centers[maxi(0,ring-1)]).normalized()
		var across:=Vector3.UP.cross(tangent).normalized()
		var up:=tangent.cross(across)
		for side in SIDES:
			var a:=TAU*side/SIDES
			var radial:=across*cos(a)+up*sin(a)
			vertices.append(centers[ring]+radial*radii[ring])
			normals.append(radial)
		if ring>0:_join(indices,ring-1)
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,_rubber)
	return mesh

func _join(indices: PackedInt32Array, ring: int) -> void:
	for side in SIDES:
		var a:=ring*SIDES+side
		var b:=ring*SIDES+(side+1)%SIDES
		indices.append_array(PackedInt32Array([a,a+SIDES,b,b,a+SIDES,b+SIDES]))

func rebuild() -> void:
	var end:=to_local(plug.to_global(ENTRY))
	var p1:=anchor+Vector3(-.25,0,0)
	var p2:=end+Vector3(.25,0,0)
	var conversion:=cable.global_transform.affine_inverse()*global_transform
	var vertices:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var yellow_indices:=PackedInt32Array()
	var dark_indices:=PackedInt32Array()
	for ring in RINGS:
		var t:=float(ring)/(RINGS-1)
		var center:=anchor.bezier_interpolate(p1,p2,end,t)
		var tangent:=anchor.bezier_derivative(p1,p2,end,t).normalized()
		var side:=Vector3.UP.cross(tangent).normalized()
		var up:=tangent.cross(side).normalized()
		var band:=false
		for mark in [.18,.47,.76]:
			if absf(t-mark)<.025:band=true
		var radius:=.021 if band else .020
		for i in SIDES:
			var a:=TAU*i/SIDES
			var normal:=side*cos(a)+up*sin(a)
			vertices.append(conversion*(center+normal*radius))
			normals.append((conversion.basis*normal).normalized())
		if ring>0:_join(dark_indices if band else yellow_indices,ring-1)
	var mesh:=ArrayMesh.new()
	for indices in [yellow_indices,dark_indices]:
		var arrays:=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=vertices
		arrays[Mesh.ARRAY_NORMAL]=normals
		arrays[Mesh.ARRAY_INDEX]=indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,_yellow)
	mesh.surface_set_material(1,_rubber)
	cable.mesh=mesh
	# The original span's body is created by the parent after configure(). Keep
	# its collision on the same curve as the visible harness throughout insertion.
	for shape: CollisionShape3D in cable.find_children("*","CollisionShape3D",true,false):
		shape.shape=mesh.create_trimesh_shape()
