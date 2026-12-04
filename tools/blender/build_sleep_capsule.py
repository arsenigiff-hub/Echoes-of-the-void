"""Preserve the original textured capsule and separate its raised lid for animation."""
from pathlib import Path
import bpy, bmesh, numpy as np
from mathutils import Vector, Quaternion

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'assetss/blender/sleep_capsule'
OUT.mkdir(parents=True,exist_ok=True)
scene=bpy.data.scenes.new('ARIADNA | articulated original capsule')
bpy.context.window.scene=scene
bpy.ops.import_scene.gltf(filepath=str(ROOT/'assetss/tripo/shuttle_sleep_capsule.glb'))
source=next(o for o in scene.objects if o.type=='MESH')
for v in source.data.vertices:v.co=source.matrix_world@v.co
source.matrix_world.identity()
points=np.array([list(v.co) for v in source.data.vertices if v.co.z>.48])
normal=Vector(np.linalg.svd(points-points.mean(axis=0),full_matrices=False)[2][-1])
if normal.z<0:normal=-normal
axis=normal.cross(Vector((0,0,1))).normalized()
angle=normal.angle(Vector((0,0,1)))
cut=.425
pivot_point=Vector((0,.465,cut))
root=bpy.data.objects.new('SleepCapsule',None);scene.collection.objects.link(root)
pivot=bpy.data.objects.new('LidPivot',None);scene.collection.objects.link(pivot)
pivot.parent=root;pivot.location=pivot_point
closed=bpy.data.objects.new('LidClosedPose',None);scene.collection.objects.link(closed)
closed.parent=root;closed.location=pivot_point
closed.rotation_mode='QUATERNION';closed.rotation_quaternion=Quaternion(axis,angle)
for name,upper in [('CapsuleBody',False),('CapsuleLid',True)]:
    obj=source.copy();obj.data=source.data.copy();obj.name=name;scene.collection.objects.link(obj)
    bm=bmesh.new();bm.from_mesh(obj.data)
    bmesh.ops.bisect_plane(bm,geom=list(bm.verts)+list(bm.edges)+list(bm.faces),dist=1e-6,plane_co=(0,0,cut),plane_no=(0,0,1),clear_inner=upper,clear_outer=not upper)
    loose=[v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm,geom=loose,context='VERTS')
    bm.to_mesh(obj.data);bm.free();obj.data.update()
    if upper:
        obj.parent=pivot
        for v in obj.data.vertices:v.co-=pivot_point
    else:obj.parent=root
bpy.data.objects.remove(source,do_unlink=True)
bpy.data.libraries.write(str(ROOT/'blender/sleep_capsule_animated.blend'),{scene},fake_user=True)
bpy.ops.object.select_all(action='DESELECT')
for obj in scene.objects:obj.select_set(True)
bpy.ops.export_scene.gltf(filepath=str(OUT/'sleep_capsule.glb'),use_selection=True,use_active_scene=True,export_yup=True,export_cameras=False,export_lights=False,export_animations=False)
print('CAPSULE_EXPORTED',{'angle':angle,'axis':list(axis),'normal':list(normal)},flush=True)
