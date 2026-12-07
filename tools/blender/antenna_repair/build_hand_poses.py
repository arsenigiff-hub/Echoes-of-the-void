"""Fit antenna-only grips to the original anatomical skin.
Run Blender with blender/interaction_hands.blend before --python this script.
Shared radio/crank/oxygen poses and the original meshes are not rewritten.
"""
from pathlib import Path
import bpy,json,math
from mathutils import Vector
ROOT=Path(__file__).resolve().parents[3]
source=(ROOT/'tools/blender/build_interaction_poses.py').read_text(encoding='utf-8').split("result = {'format':")[0]
source=source.replace('np.sqrt(p[:,0]**2+p[:,1]**2)-.0315','np.sqrt(p[:,0]**2+p[:,1]**2)-.049')
scope={'__file__':str(ROOT/'tools/blender/build_interaction_poses.py')}
exec(compile(source,'pose_helpers','exec'),scope)
cover_scope={'__file__':str(ROOT/'tools/blender/build_interaction_poses.py')}
exec(compile(source.replace('**2)-.049','**2)-.039'),'cover_helpers','exec'),cover_scope)
scene=next(s for s in bpy.data.scenes if 'Right bare pilot hand' in s.name)
bpy.context.window.scene=scene
rig=next(o for o in scene.objects if o.type=='ARMATURE')
skin=next(o for o in scene.objects if o.type=='MESH')
result={}
for name in ['cover','connector']:
 scope['reset'](rig)
 center=Vector((-.047,.110,-.065)) if name=='cover' else Vector((-.047,.110,-.070))
 for finger in ['Index','Middle','Ring','Little']:
  scope['curl'](rig,finger,(.8,1.3,.9) if name=='cover' and finger!='Index' else (.3,.65,.45))
 scope['fit_thumb'](rig,Vector((-.070,.090,-.092)) if name=='cover' else Vector((-.070,.090,-.105)),1)
 for finger in ['Thumb','Index','Middle','Ring','Little']:
  (cover_scope if name=='cover' else scope)['clear_skin_from_control'](rig,skin,finger,center,0,'knob')
 rotations={}
 for finger in ['Thumb','Index','Middle','Ring','Little']:
  for j in [1,2,3]:
   q=rig.pose.bones[finger+str(j)].rotation_quaternion
   rotations[finger+str(j)]=[q.x,q.y,q.z,q.w]
 anchor=scope['tip'](rig,'Index') if name=='cover' else center
 result[name]={'rotations':rotations,'grip_origin':list(scope['C']@anchor),'grip_tilt':0.0}
(ROOT/'data/antenna_hand_poses.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print('ANTENNA_POSES_FIT')
