"""Animate only authored triangles of the original oxygen generator.

No replacement props or new exterior geometry: the open rest pose is identical
to the source GLB. The door, flow knob and purge cap retain their original UVs.
Run inside Blender (including via blender_execute_code).
"""
from pathlib import Path
import bpy, bmesh, json
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'assetss/blender/oxygen_repair'
OUT.mkdir(parents=True, exist_ok=True)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath=str(ROOT / 'assetss/tripo/shuttle_oxygen_generator.glb'))
source = next(o for o in bpy.context.scene.objects if o.type == 'MESH')
original = source.data.copy()
groups = {'NativeFilterDoor': [], 'NativeFlowControl': [], 'NativePurgeButton': [], 'CabinetArt': []}
for face in original.polygons:
    x,y,z = face.center
    # Work in Blender coordinates: -Y is the existing front face, Z is height.
    if x > .178 and y < -.170 and .145 < z < .500:
        key = 'NativeFilterDoor'
    elif (x-.143)**2 + (z-.552)**2 < .026**2 and y < -.115:
        key = 'NativeFlowControl'
    elif abs(x-.025) < .013 and abs(z-.568) < .012 and y < -.118:
        key = 'NativePurgeButton'
    else: key = 'CabinetArt'
    groups[key].append(face.index)

def empty(name, at, parent=None):
    node = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(node)
    node.location = at
    bpy.context.view_layer.update()
    if parent:
        world = node.matrix_world.copy()
        node.parent = parent
        node.matrix_world = world
    return node

root = empty('OxygenNativeModel', (0,0,0))
pivots = {
    'NativeFilterDoor': (.175,-.145,.312),
    'NativeFlowControl': (.143,-.115,.552),
    'NativePurgeButton': (.025,-.122,.568),
}
for key, ids in groups.items():
    assert ids, f'No source triangles in {key}'
    data = original.copy()
    bm = bmesh.new()
    bm.from_mesh(data)
    bm.faces.ensure_lookup_table()
    keep = set(ids)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context='FACES')
    bm.to_mesh(data)
    bm.free()
    obj = bpy.data.objects.new(key+'Art' if key in pivots else key, data)
    bpy.context.scene.collection.objects.link(obj)
    pivot = empty(key, pivots[key], root) if key in pivots else root
    bpy.context.view_layer.update()
    obj.parent = pivot
    obj.matrix_world = source.matrix_world.copy()
    print('NATIVE_PART', key, len(data.polygons), flush=True)

bpy.data.objects.remove(source, do_unlink=True)
assert sum(len(ids) for ids in groups.values()) == len(original.polygons)
bpy.context.scene.name = 'ECHOES | original oxygen generator, native controls'
bpy.context.view_layer.update()
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'blender/oxygen_native_controls.blend'))
bpy.ops.export_scene.gltf(filepath=str(OUT/'native_generator.glb'), export_format='GLB', export_yup=True, export_animations=False, export_lights=False, export_cameras=False)
(OUT/'native_geometry_audit.json').write_text(json.dumps({
    'source': 'assetss/tripo/shuttle_oxygen_generator.glb',
    'source_faces': len(original.polygons),
    'partition_faces': {k:len(v) for k,v in groups.items()},
    'added_faces': 0,
},indent=2),encoding='utf-8')
print('NATIVE_OXYGEN_EXPORTED',flush=True)
