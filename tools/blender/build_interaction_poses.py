"""Authored finger poses and grip frames for the existing anatomical flight arms.

No mesh, skin weights or introductory animations are replaced. The editable
Blender actions and their local joint rotations share the original rest rig.
"""
from pathlib import Path
import bpy, json, math
import numpy as np
from mathutils import Vector, Matrix, Euler, Quaternion

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'assetss/intro/hands/interaction_poses.json'
QA = ROOT / '.codex_qa/hands_20261202'
QA.mkdir(parents=True, exist_ok=True)
C = Matrix.Rotation(-math.pi / 2, 4, 'X')
FINGERS = ('Thumb', 'Index', 'Middle', 'Ring', 'Little')


def reset(rig):
    for bone in rig.pose.bones:
        bone.rotation_mode = 'QUATERNION'
        bone.matrix_basis = Matrix.Identity(4)


def curl(rig, finger, angles):
    for joint, angle in enumerate(angles, 1):
        rig.pose.bones[finger + str(joint)].rotation_quaternion = Quaternion((1, 0, 0), -angle)


def tip(rig, finger, deltas=None):
    chain = []
    bone = rig.data.bones[finger + 'Tip']
    while bone is not None:
        chain.append(bone)
        bone = bone.parent
    result = Matrix.Identity(4)
    for bone in reversed(chain):
        rest = bone.parent.matrix_local.inverted() @ bone.matrix_local if bone.parent else bone.matrix_local
        delta = (deltas or {}).get(bone.name, rig.pose.bones[bone.name].matrix_basis)
        result = result @ rest @ delta
    return result.translation


def fit_thumb(rig, target, side):
    # Thumb opposition has its own axes; copying four finger curls is incorrect.
    initial = [-.25, .10 * side, -.55 * side, -.30, -.25]
    limits = [(-.75, .75), (-.8, .8), (-1.25, 1.25), (-1.2, .15), (-1.1, .10)]

    def matrices(values):
        return {'Thumb1': Euler(values[:3], 'XYZ').to_matrix().to_4x4(),
                'Thumb2': Matrix.Rotation(values[3], 4, 'X'),
                'Thumb3': Matrix.Rotation(values[4], 4, 'X')}

    def cost(values):
        distance = (tip(rig, 'Thumb', matrices(values)) - target).length_squared
        return distance * 10000 + sum((a-b)**2 for a, b in zip(values, initial)) * .001

    values = initial[:]
    for step in (.24, .12, .06, .03, .015, .0075, .00375):
        for iteration in range(24):
            improved = False
            for axis in range(5):
                best = cost(values)
                choice = values[axis]
                for sign in (-1, 1):
                    trial = values[:]
                    trial[axis] = max(limits[axis][0], min(limits[axis][1], values[axis] + step * sign))
                    score = cost(trial)
                    if score < best:
                        best, choice = score, trial[axis]
                if choice != values[axis]:
                    values[axis] = choice
                    improved = True
            if not improved:
                break
    for name, matrix in matrices(values).items():
        rig.pose.bones[name].rotation_quaternion = matrix.to_quaternion()
    return (tip(rig, 'Thumb') - target).length


def fit_bar_finger(rig, finger, center, offset):
    initial = [.44 + offset, 1.35, 1.05]
    limits = [(.05, 1.1), (.15, 1.65), (.1, 1.35)]
    current = tip(rig, finger)
    target = Vector((current.x, center.y - .013, center.z - .006))

    def matrices(values):
        return {finger + str(i+1): Matrix.Rotation(-angle, 4, 'X') for i, angle in enumerate(values)}

    def cost(values):
        point = tip(rig, finger, matrices(values))
        return (point-target).length_squared*10000 + sum((a-b)**2 for a,b in zip(values,initial))*.002

    values = initial[:]
    for step in (.20,.10,.05,.025,.0125,.00625,.003125):
        for iteration in range(20):
            improved = False
            for axis in range(3):
                best, choice = cost(values), values[axis]
                for sign in (-1,1):
                    trial = values[:]
                    trial[axis] = max(limits[axis][0], min(limits[axis][1],values[axis]+step*sign))
                    score = cost(trial)
                    if score < best: best, choice = score, trial[axis]
                if choice != values[axis]:
                    values[axis] = choice
                    improved = True
            if not improved: break
    curl(rig, finger, values)


def clear_skin_from_control(rig, skin, finger, center, tilt, kind):
    """Fit the actual weighted skin around the solid control, not just bones."""
    names = [finger + str(i) for i in (1,2,3)]
    group_ids = {skin.vertex_groups[n].index:i for i,n in enumerate(names)}
    points, weights = [], []
    for v in skin.data.vertices:
        w = [0.0,0.0,0.0]
        for g in v.groups:
            if g.group in group_ids: w[group_ids[g.group]]=g.weight
        if sum(w)>.01:
            points.append([*v.co,1.0]); weights.append(w)
    stride=max(1,len(points)//2400)
    points=np.asarray(points[::stride],dtype=float)
    weights=np.asarray(weights[::stride],dtype=float)
    original=points[:,:3]
    rests=[rig.data.bones[n].matrix_local.copy() for n in names]
    local=[rig.data.bones[n].parent.matrix_local.inverted()@rig.data.bones[n].matrix_local for n in names]
    inverse=[np.asarray(m.inverted()) for m in rests]
    parent=rig.data.bones['Hand'].matrix_local
    thumb=finger=='Thumb'
    first=rig.pose.bones[names[0]].rotation_quaternion.to_euler('XYZ')
    initial=([*first] if thumb else [first.x])+[rig.pose.bones[n].rotation_quaternion.to_euler('XYZ').x for n in names[1:]]
    limits=([(-.85,.85),(-1,1),(-1.25,1.25),(-1.2,.15),(-1.1,.10)] if thumb else [(-1.35,-.02),(-1.8,-.05),(-1.4,-.02)])
    rotation=np.asarray(Matrix.Rotation(-tilt,3,'X'))
    middle=np.asarray(center)
    tip_rest=rig.data.bones[names[-1]].matrix_local.inverted()@rig.data.bones[finger+'Tip'].matrix_local

    def transforms(values):
        matrices=[]; pose=parent.copy()
        for i in range(3):
            delta=(Euler(values[:3],'XYZ').to_matrix().to_4x4() if thumb and i==0 else Matrix.Rotation(values[i+2] if thumb else values[i],4,'X'))
            pose=pose@local[i]@delta; matrices.append(pose.copy())
        return matrices
    reference_tip=(transforms(initial)[-1]@tip_rest).translation.copy()

    def cost(values):
        posed=transforms(values)
        vertices=original.copy()
        for i in range(3):
            deformed=points@(np.asarray(posed[i])@inverse[i]).T
            vertices+=(deformed[:,:3]-original)*weights[:,i,None]
        p=(vertices-middle)@rotation.T
        if kind=='bar':
            signed=np.maximum(np.sqrt(p[:,1]**2+p[:,2]**2)-.013, np.abs(p[:,0])-.06)
        else:
            signed=np.maximum.reduce([np.sqrt(p[:,0]**2+p[:,1]**2)-.0315, -.024-p[:,2],p[:,2]-.008])
        penetration=np.maximum(.0005-signed,0)
        collision=penetration.max(initial=0)**2*2e7+np.mean(penetration**2)*5e6
        contact=np.min(np.abs(signed))**2*1e5
        prior=sum((a-b)**2 for a,b in zip(values,initial))*.015
        tip_motion=((posed[-1]@tip_rest).translation-reference_tip).length_squared*200
        return collision+contact+prior+tip_motion
    values=initial[:]
    for step in (.24,.12,.06,.03,.015,.0075,.00375):
        for iteration in range(16):
            changed=False
            for axis in range(len(values)):
                best,choice=cost(values),values[axis]
                for sign in (-1,1):
                    trial=values[:];trial[axis]=max(limits[axis][0],min(limits[axis][1],values[axis]+step*sign))
                    score=cost(trial)
                    if score<best:best,choice=score,trial[axis]
                if choice!=values[axis]:values[axis]=choice;changed=True
            if not changed:break
    for i,name in enumerate(names):
        rig.pose.bones[name].rotation_quaternion=(Euler(values[:3],'XYZ').to_quaternion() if thumb and i==0 else Quaternion((1,0,0),values[i+2] if thumb else values[i]))


result = {'format': 'anatomical_grips_v1', 'sides': {}}
summary = []
scenes = set()
actions = set()
for side_name in ('Right', 'Left'):
    scene = next(s for s in bpy.data.scenes if side_name + ' bare pilot hand' in s.name)
    bpy.context.window.scene = scene
    scenes.add(scene)
    rig = next(o for o in scene.objects if o.type == 'ARMATURE')
    skin = next(o for o in scene.objects if o.type == 'MESH')
    side = 1 if side_name == 'Right' else -1
    poses = {}
    for pose_name in ('knob', 'bar'):
        rig.animation_data_clear()
        reset(rig)
        if pose_name == 'knob':
            curl(rig, 'Index', (.25, .65, .45))
            for finger, offset in (('Middle', 0), ('Ring', .05), ('Little', .12)):
                curl(rig, finger, (.65 + offset, 1.12, .78))
            tilt = math.radians(25)
            axis = Vector((0, -math.sin(tilt), math.cos(tilt)))
            gap = Vector((.23 * side, 1, 0))
            gap = (gap - axis * gap.dot(axis)).normalized()
            index = tip(rig, 'Index')
            error = fit_thumb(rig, index - gap * .064, side)
            center = (index + tip(rig, 'Thumb')) / 2
        else:
            center = Vector((0, .122, -.040))
            for finger, offset in (('Index', 0), ('Middle', .02), ('Ring', .06), ('Little', .16)):
                curl(rig, finger, (.44 + offset, 1.35, 1.05))
                fit_bar_finger(rig, finger, center, offset)
            tilt = math.radians(25)
            error = fit_thumb(rig, Vector((-.024 * side, .121, -.023)), side)
        for finger in FINGERS:
            clear_skin_from_control(rig,skin,finger,center,tilt,pose_name)
        bpy.context.view_layer.update()
        rotations = {}
        for finger in FINGERS:
            for joint in range(1, 4):
                bone = rig.pose.bones[finger + str(joint)]
                q = bone.rotation_quaternion
                rotations[bone.name] = [q.x, q.y, q.z, q.w]
        grip = C @ center
        poses[pose_name] = {
            'rotations': rotations,
            'grip_origin': list(grip),
            'grip_tilt': tilt,
            'tips': {name: list(C @ tip(rig, name)) for name in FINGERS},
        }
        # A real editable action for each grasp; the game consumes these poses.
        rig.animation_data_create()
        action = bpy.data.actions.new(side_name + ' | ' + pose_name + ' grip')
        action.use_fake_user = True
        actions.add(action)
        rig.animation_data.action = action
        for frame in (1, 20):
            for finger in FINGERS:
                for joint in range(1, 4):
                    rig.pose.bones[finger + str(joint)].keyframe_insert('rotation_quaternion', frame=frame)
        marker = bpy.data.objects.new(side_name + '_' + pose_name + '_GripFrame', None)
        scene.collection.objects.link(marker)
        marker.matrix_world = Matrix.Translation(center) @ Matrix.Rotation(tilt, 4, 'X')
        marker.empty_display_type = 'ARROWS'
        marker.empty_display_size = .035
        marker['purpose'] = 'Hardware center and orientation inside the closed fingers'
        summary.append({'side':side_name, 'pose':pose_name, 'thumb_error':round(error, 5),
                        'center':list(center), 'tips':{f:list(tip(rig,f)) for f in ('Index','Thumb','Middle')}})
    result['sides'][side_name.lower()] = poses
    rig.animation_data_clear()
    reset(rig)
OUT.write_text(json.dumps(result, indent=2), encoding='utf-8')
bpy.data.libraries.write(str(ROOT / 'blender/interaction_hands.blend'), scenes | actions, fake_user=True)
(QA / 'pose_summary.json').write_text(json.dumps(summary, indent=2), encoding='utf-8')
print('INTERACTION_POSES_AUTHORED', json.dumps(summary), flush=True)
