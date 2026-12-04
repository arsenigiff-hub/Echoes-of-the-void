"""Articulate the existing textured radio. No extra receiver or tuning module."""
from pathlib import Path
from array import array
import bpy, bmesh, math, json
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'assetss/blender/shuttle_radio';OUT.mkdir(parents=True,exist_ok=True)
for old in list(bpy.data.scenes):
    if old.name.startswith(('ARIADNA | radio tuning attachment','ARIADNA | original radio controls')):
        for obj in list(old.objects):bpy.data.objects.remove(obj,do_unlink=True)
        bpy.data.scenes.remove(old)
scene=bpy.data.scenes.new('ARIADNA | original radio controls')
bpy.context.window.scene=scene
bpy.ops.import_scene.gltf(filepath=str(ROOT/'assetss/tripo/shuttle_radio.glb'))
source=next(o for o in scene.objects if o.type=='MESH')
for vertex in source.data.vertices:vertex.co=source.matrix_world@vertex.co
source.matrix_world.identity()
bm=bmesh.new();bm.from_mesh(source.data)
bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=0.000002)
bm.to_mesh(source.data);bm.free();source.data.update()
source.data.calc_loop_triangles()
image=next(n.image for mat in source.data.materials for n in mat.node_tree.nodes if n.type=='TEX_IMAGE' and n.image)
pixels=array('f',[0])*(image.size[0]*image.size[1]*4);image.pixels.foreach_get(pixels)
uvs=source.data.uv_layers.active.data
green=[];orange=[]
for tri in source.data.loop_triangles:
    verts=[source.data.vertices[i].co for i in tri.vertices]
    center=sum(verts,Vector())/3
    uv=sum((uvs[i].uv for i in tri.loops),Vector((0,0)))/3
    ix=max(0,min(image.size[0]-1,int(uv.x*image.size[0])))
    iy=max(0,min(image.size[1]-1,int(uv.y*image.size[1])))
    offset=(iy*image.size[0]+ix)*4;r,g,b=pixels[offset:offset+3]
    weight=(verts[1]-verts[0]).cross(verts[2]-verts[0]).length/2
    if .05<center.x<.4 and .32<center.z<.64 and center.y<-.205 and g>.05 and g>r*1.5 and g>b*1.5:
        green.append((center.copy(),weight))
    if -.4<center.x<-.1 and center.z>.65 and -.16<center.y<.14 and r>.2 and r>g*1.15 and g>b*1.3:
        orange.append((center.copy(),weight))
def mean(samples,fallback):
    return sum((p*w for p,w in samples),Vector())/sum(w for p,w in samples) if samples else Vector(fallback)
g=mean(green,(.25,-.27,.50));o=mean(orange,(-.27,-.05,.70))
bvh=BVHTree.FromPolygons([v.co for v in source.data.vertices],[list(p.vertices) for p in source.data.polygons])
green_hit=bvh.ray_cast(Vector((g.x,-1,g.z)),Vector((0,1,0)))[0]
orange_hit=bvh.ray_cast(Vector((o.x,o.y,.78)),Vector((0,0,-1)))[0]
assert green_hit is not None and orange_hit is not None
root=bpy.data.objects.new('ShuttleRadio',None);scene.collection.objects.link(root)
body=source.copy();body.data=source.data.copy();body.name='OriginalRadioBody';scene.collection.objects.link(body);body.parent=root
def boolean(obj,cutter,operation):
    modifier=obj.modifiers.new('Separate original control','BOOLEAN');modifier.operation=operation;modifier.solver='EXACT';modifier.object=cutter
    if hasattr(modifier,'use_hole_tolerant'):modifier.use_hole_tolerant=True
    bpy.ops.object.select_all(action='DESELECT');obj.select_set(True);bpy.context.view_layer.objects.active=obj
    bpy.ops.object.modifier_apply(modifier=modifier.name)
controls=[]
for name,pivot_point,center,radius,depth,rotation in [
    ('FrequencyKnob',green_hit,(g.x,-.265,g.z),.078,.12,(math.pi/2,0,0)),
    ('ReplayButton',orange_hit,(o.x,o.y,.713),.085,.116,(0,0,0)),
]:
    bpy.ops.mesh.primitive_cylinder_add(vertices=64,radius=radius,depth=depth,location=center,rotation=rotation)
    cutter=bpy.context.object
    moving=source.copy();moving.data=source.data.copy();moving.name=name+'Art';scene.collection.objects.link(moving)
    boolean(moving,cutter,'INTERSECT')
    assert 8<len(moving.data.polygons)<3000,(name,len(moving.data.polygons))
    boolean(body,cutter,'DIFFERENCE')
    bpy.data.objects.remove(cutter,do_unlink=True)
    pivot=bpy.data.objects.new(name,None);scene.collection.objects.link(pivot);pivot.parent=root;pivot.location=pivot_point
    moving.parent=pivot
    for v in moving.data.vertices:v.co-=pivot_point
    controls.append({'name':name,'pivot':list(pivot_point),'polygons':len(moving.data.polygons)})
bpy.data.objects.remove(source,do_unlink=True)
bpy.data.libraries.write(str(ROOT/'blender/shuttle_radio_animated.blend'),{scene},fake_user=True)
bpy.ops.object.select_all(action='DESELECT')
for obj in scene.objects:obj.select_set(True)
bpy.ops.export_scene.gltf(filepath=str(OUT/'shuttle_radio.glb'),use_selection=True,use_active_scene=True,export_yup=True,export_cameras=False,export_lights=False,export_animations=False)
print('ORIGINAL_RADIO_CONTROLS',json.dumps({'green_samples':len(green),'orange_samples':len(orange),'controls':controls}),flush=True)
