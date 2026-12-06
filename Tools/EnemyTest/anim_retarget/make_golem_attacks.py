"""Bake dedicated AirGrab, EmpRoar, ShieldChannel and ShieldBreak golem clips.

The historical attack baker was absent from this checkout. This replacement reads
the engine's ANIM v1..5 / HFBX v5..6 files without FBX SDK or Blender. Existing
attack assets are never overwritten. Requires numpy; paths are repo relative.
New motion is authored in component space, solved into local quaternions, with
two-bone IK preserving the imported limb lengths and planted foot positions.
"""
from pathlib import Path
import argparse
import struct
import json
import math
import numpy as np

ROOT = Path(__file__).resolve().parents[3]
ASSETS = ROOT / 'DefaultProject/Content/FBX/BossGolem'
FPS = 30
# All times are montage seconds. Keep BossGolem.lua CONFIG in sync.
AIRGRAB_TAKEOFF = .60  # airGrabTakeoff
AIRGRAB_CATCH = 1.08   # airGrabCatch
AIRGRAB_LAND = 1.65    # airGrabLand
AIRGRAB_LENGTH = 4.2   # airGrabLength
EMP_RELEASE = 1.25     # empRelease
EMP_LENGTH = 3.2       # empLength
SHIELD_HOLD_FROM = 1.1 # shieldHoldFrom
SHIELD_HOLD_TO = 7.1   # shieldHoldTo (six real seconds; fixed play rate 1)
SHIELD_EXPLOSION = 8.0 # shieldExplosionAt
SHIELD_LENGTH = 9.4    # shieldLength
SHIELD_BREAK_LENGTH = .9 # shieldBreakLength

class Reader:
    def __init__(self, path): self.data = path.read_bytes(); self.o = 0
    def unpack(self, fmt):
        value = struct.unpack_from('<' + fmt, self.data, self.o)
        self.o += struct.calcsize('<' + fmt)
        return value[0] if len(value) == 1 else value
    def string(self):
        n = self.unpack('I'); value = self.data[self.o:self.o+n].decode('utf8'); self.o += n; return value
    def array(self, n, width):
        value = np.frombuffer(self.data, '<f4', n * width, self.o).reshape(n, width).astype(float)
        self.o += n * width * 4; return value

def read_clip(name):
    r = Reader(ASSETS / ('BossGolem_root_' + name + '.anim.bin'))
    magic, version = r.unpack('II'); assert magic == 0x4d494e41
    r.string()
    if version >= 2: r.string()
    if version >= 4: r.unpack('BB')
    if version >= 5: r.unpack('B')
    num, den, length, count, keys = r.unpack('iifii')
    tracks = {}
    for _ in range(count):
        bone = r.string(); tracks[bone] = (r.array(keys, 3), r.array(keys, 4), r.array(keys, 3))
    return tracks, length

def read_skeleton():
    r = Reader(ASSETS / 'BossGolem.fbx.bin')
    magic, version, kind, mode, outputs = r.unpack('IIIII')
    assert magic == 0x58424648 and version in (5, 6) and kind == 2
    r.string(); r.unpack('qQ')
    for stride in (64, 4, 12):
        count = r.unpack('I'); r.o += count * stride
    for _ in range(r.unpack('I')): r.string(); r.unpack('4f'); r.string(); r.string()
    r.unpack('6f')
    count = r.unpack('I'); r.o += count * 20
    bones = []
    for _ in range(r.unpack('I')):
        name = r.string(); parent = r.unpack('i'); p = np.array(r.unpack('3f')); q = np.array(r.unpack('4f')); s = np.array(r.unpack('3f'))
        r.unpack('16f'); bones.append((name, parent, p, q, s))
    assert r.o == len(r.data)
    return bones

def unit(v): return v / max(np.linalg.norm(v), 1e-9)
def qmul(a, b):
    av, bv = a[:3], b[:3]
    return np.r_[a[3]*bv + b[3]*av + np.cross(av, bv), a[3]*b[3] - np.dot(av, bv)]
def qinv(q): return np.r_[-q[:3], q[3]] / np.dot(q, q)
def qrot(q, v): return qmul(qmul(q, np.r_[v, 0]), qinv(q))[:3]
def quat(axis, degrees):
    a = math.radians(degrees) / 2; return np.r_[unit(np.array(axis))*math.sin(a), math.cos(a)]
def between(a, b):
    a, b = unit(a), unit(b); d = np.dot(a, b)
    if d < -.9999:
        axis = np.cross(a, [1, 0, 0])
        if np.linalg.norm(axis) < .01: axis = np.cross(a, [0, 1, 0])
        return quat(axis, 180)
    return unit(np.r_[np.cross(a, b), 1+d])
def slerp(a, b, t):
    d = np.dot(a, b)
    if d < 0: b = -b; d = -d
    if d > .9995: return unit(a + (b-a)*t)
    angle = math.acos(np.clip(d, -1, 1)); return (a*math.sin((1-t)*angle)+b*math.sin(t*angle))/math.sin(angle)

BONES = None
INDEX = None
def fk(pose):
    p, q, s = [], [], []
    for i, (_, parent, *_) in enumerate(BONES):
        a, b, c = pose[i]
        if parent < 0: p.append(a.copy()); q.append(b.copy()); s.append(c.copy())
        else:
            p.append(p[parent] + qrot(q[parent], a * s[parent]))
            q.append(qmul(q[parent], b)); s.append(s[parent] * c)
    return np.array(p), np.array(q), np.array(s)

def sample(name, seconds=0):
    tracks, length = read_clip(name)
    pose = []
    for bone, _, p, q, s in BONES:
        if bone not in tracks: pose.append([p.copy(), q.copy(), s.copy()]); continue
        values = tracks[bone]; u = np.clip(seconds/max(length, .001), 0, 1)*(len(values[0])-1)
        i = min(int(u), len(values[0])-2); t = u-i
        pose.append([values[0][i]*(1-t)+values[0][i+1]*t,
                     slerp(values[1][i], values[1][i+1], t), values[2][i]*(1-t)+values[2][i+1]*t])
    return pose

def clone(p): return [[a.copy() for a in b] for b in p]
def blend(a, b, u):
    u = np.clip(u, 0, 1); u = u*u*(3-2*u)
    return [[x[0]*(1-u)+y[0]*u, slerp(x[1], y[1], u), x[2]*(1-u)+y[2]*u] for x,y in zip(a,b)]
def _rotate_local(pose, bone, axis, angle):
    i = INDEX[bone]; pose[i][1] = unit(qmul(pose[i][1], quat(axis, angle)))
def rotate_world(pose, bone, axis, angle):
    i = INDEX[bone]; _, wq, _ = fk(pose); parent = BONES[i][1]
    want = qmul(quat(axis, angle), wq[i]); pose[i][1] = unit(qmul(qinv(wq[parent]), want)) if parent >= 0 else want
def aim_bone(pose, bone, child, target):
    i, j = INDEX[bone], INDEX[child]; wp, wq, _ = fk(pose); parent = BONES[i][1]
    want = qmul(between(wp[j]-wp[i], np.array(target)-wp[i]), wq[i])
    pose[i][1] = unit(qmul(qinv(wq[parent]), want)) if parent >= 0 else want

def two_bone(pose, upper, lower, end, target, pole):
    wp, _, _ = fk(pose); a,b,c = (wp[INDEX[n]] for n in (upper,lower,end))
    l1,l2 = np.linalg.norm(b-a),np.linalg.norm(c-b); d = np.array(target)-a; axis = unit(d)
    distance = np.clip(np.linalg.norm(d), abs(l1-l2)+.01, l1+l2-.01)
    along = (l1*l1-l2*l2+distance*distance)/(2*distance)
    bend = unit(np.array(pole)-a-axis*np.dot(np.array(pole)-a,axis))
    knee = a+axis*along+bend*math.sqrt(max(0,l1*l1-along*along))
    aim_bone(pose,upper,lower,knee); aim_bone(pose,lower,end,target)

def _pelvis_down(pose, amount):
    i=INDEX['pelvis']; parent=BONES[i][1]; _,q,s=fk(pose)
    pose[i][0] += qrot(qinv(q[parent]),np.array([0.,0.,-amount])) / s[parent]
def pin_feet(pose, reference, kneel=False):
    wp,wq,_ = fk(reference)
    for side in ('l','r'):
        ankle = wp[INDEX['foot_'+side]].copy()
        two_bone(pose,'thigh_'+side,'calf_'+side,'foot_'+side,ankle,ankle+np.array([150,0,70]))
        # Match world foot orientation, so lowering the pelvis never rolls a foot.
        _,pq,_=fk(pose); i=INDEX['foot_'+side]; parent=BONES[i][1]
        pose[i][1]=unit(qmul(qinv(pq[parent]),wq[i]))

def solve_arm(pose, side, target, pole):
    two_bone(pose,'upperarm_'+side,'lowerarm_'+side,'hand_'+side,target,pole)
def solve_upper_body(pose, lean=0, spread=0):
    for bone in ('spine_02','spine_03','spine_04','spine_05'):
        if bone in INDEX: rotate_world(pose,bone,[0,1,0],lean/4)
    if spread:
        wp,_,_=fk(pose)
        for side,sign in (('l',-1),('r',1)):
            shoulder=wp[INDEX['upperarm_'+side]]
            solve_arm(pose,side,shoulder+np.array([30,sign*spread,-10]),shoulder+np.array([-60,sign*150,20]))

def solve_hammer(pose, grip=(25, 12, 62), two_hands=True):
    """Weapon_r's +X points to the hammer head (verified weighted mesh bounds).
    Point the shaft down and put the other hand on its exposed upper handle.
    Preserve weapon-to-hand offset and all limb lengths.
    """
    solve_arm(pose,'r',np.array(grip),np.array([-35,70,75]))
    wp,wq,_=fk(pose); wi=INDEX['weapon_r']; hi=INDEX['hand_r']; parent=BONES[hi][1]
    desired=qmul(between(qrot(wq[wi],[1,0,0]),[0,0,-1]),wq[wi])
    hand_q=qmul(desired,qinv(pose[wi][1]))
    pose[hi][1]=unit(qmul(qinv(wq[parent]),hand_q))
    if two_hands:
        wp,_,_=fk(pose);target=wp[wi]+[0,0,17]
        solve_arm(pose,'l',target,np.array([10,-65,90]))

def bake_keys(keys, length, motion=None):
    poses=[]
    for frame in range(round(length*FPS)+1):
        t=frame/FPS
        for (ta,a),(tb,b) in zip(keys,keys[1:]):
            if ta<=t<=tb+1e-5: pose=blend(a,b,(t-ta)/max(tb-ta,1e-6)); break
        else: pose=clone(keys[-1][1])
        if motion: motion(pose,t)
        for _,q,_ in pose: assert np.isfinite(q).all() and abs(np.linalg.norm(q)-1)<1e-4
        poses.append(pose)
    return poses

def write_clip(name, poses, length):
    def string(v): b=v.encode(); return struct.pack('<I',len(b))+b
    out=bytearray(struct.pack('<II',0x4d494e41,5))
    out+=string('root|'+name)+string('FBX/BossGolem/BossGolem.fbx.bin')
    out+=struct.pack('<BBBii fii',0,0,0,FPS,1,length,len(BONES),len(poses))
    for i,(bone,*_) in enumerate(BONES):
        out+=string(bone)
        for j in range(3): out+=np.asarray([p[i][j] for p in poses],dtype='<f4').tobytes()
    out+=struct.pack('<ii',0,0)
    dest=ASSETS/('BossGolem_root_'+name+'.anim.bin');dest.write_bytes(out)
    montage={'BlendInTime':.12,'BlendOutTime':.2,'Loop':False,'Notifies':[], 'PlayRate':1.0,
        'Sections':[{'EndTime':length,'Name':'Default','NextSection':'','StartTime':0.0}],
        'Sequence':'FBX/BossGolem/'+dest.name,'Skeleton':'FBX/BossGolem/BossGolem.fbx.bin',
        'Slot':'FullBody','Version':1,'PreviewMesh':'FBX/BossGolem/BossGolem.fbx.bin'}
    (ROOT/'DefaultProject/Content/Animations'/('Golem'+name+'.animmontage')).write_text(json.dumps(montage,indent=2)+'\n')
    print(f'{name}: {len(poses)} frames, {length:.2f}s -> {dest}')

def bake_airgrab():
    idle=sample('Idle1'); crouch=clone(idle); _pelvis_down(crouch,38)
    solve_upper_body(crouch,28); pin_feet(crouch,idle)
    wp,_,_=fk(crouch); shoulder=wp[INDEX['upperarm_l']]
    solve_arm(crouch,'l',shoulder+[-30,-15,-30],shoulder+[-50,-60,-20])
    reach=clone(idle); _pelvis_down(reach,8); solve_upper_body(reach,-12)
    wp,_,_=fk(reach); shoulder=wp[INDEX['upperarm_l']]
    solve_arm(reach,'l',shoulder+[8,-8,52],shoulder+[25,-60,25])
    for side in ('l','r'): rotate_world(reach,'thigh_'+side,[0,1,0],-25); rotate_world(reach,'calf_'+side,[0,1,0],50)
    pull=clone(reach); wp,_,_=fk(pull); shoulder=wp[INDEX['upperarm_l']]
    solve_arm(pull,'l',shoulder+[35,-10,12],shoulder+[5,-60,25]); solve_upper_body(pull,22)
    slam=clone(crouch); _pelvis_down(slam,12); solve_upper_body(slam,28); pin_feet(slam,idle)
    wp,_,_=fk(slam)
    solve_arm(slam,'l',[55,-24,18],[40,-70,55])
    shoulder=wp[INDEX['upperarm_r']]; solve_arm(slam,'r',shoulder+[-10,48,-15],shoulder+[-40,60,20])
    def air(p,t):
        if t<=AIRGRAB_TAKEOFF or t>=AIRGRAB_LAND: pin_feet(p,idle)
        if AIRGRAB_TAKEOFF<t<AIRGRAB_LAND:
            u=(t-AIRGRAB_TAKEOFF)/(AIRGRAB_CATCH-AIRGRAB_TAKEOFF) if t<=AIRGRAB_CATCH else (AIRGRAB_LAND-t)/(AIRGRAB_LAND-AIRGRAB_CATCH)
            p[INDEX['root']][0][2]+= (1-(1-u)**2)*(.5/.021)
    keys=[(0,idle),(.5,crouch),(AIRGRAB_TAKEOFF,crouch),(.96,reach),(AIRGRAB_CATCH,reach),(1.25,pull),
          (AIRGRAB_LAND,slam),(2.8,slam),(AIRGRAB_LENGTH,idle)]
    write_clip('AirGrab',bake_keys(keys,AIRGRAB_LENGTH,air),AIRGRAB_LENGTH)

def bake_emproar():
    idle=sample('Idle1'); charge=clone(idle);_pelvis_down(charge,28);solve_upper_body(charge,30);pin_feet(charge,idle)
    wp,_,_=fk(charge)
    for side,sgn in (('l',-1),('r',1)):
        shoulder=wp[INDEX['upperarm_'+side]]
        solve_arm(charge,side,shoulder+[25,-sgn*10,-30],shoulder+[-10,sgn*60,0])
    solve_hammer(charge,grip=(20,20,62),two_hands=False)
    release=clone(idle);_pelvis_down(release,5);solve_upper_body(release,-30,52);pin_feet(release,idle)
    rotate_world(release,'neck_01',[0,1,0],-20)
    def tremor(p,t):
        pin_feet(p,idle)
        if .25<t<EMP_RELEASE-.12:
            rotate_world(p,'spine_03',[1,0,0],math.sin(t*72)*1.5*(t/EMP_RELEASE))
            pin_feet(p,idle)
    keys=[(0,idle),(.65,charge),(EMP_RELEASE-.16,charge),(EMP_RELEASE,release),(EMP_RELEASE+.3,release),
          (2.3,charge),(EMP_LENGTH,idle)]
    write_clip('EmpRoar',bake_keys(keys,EMP_LENGTH,tremor),EMP_LENGTH)

def shield_pose():
    idle=sample('Idle1'); pose=sample('Groggy',1.2);solve_upper_body(pose,8)
    # One-knee silhouette from a vetted local pose, with newly authored hands/shaft.
    wp,_,_=fk(pose)
    for side,sign in (('l',-1),('r',1)):
        solve_arm(pose,side,[30,sign*4,85+sign*7],[0,sign*65,85])
    rotate_world(pose,'neck_01',[0,1,0],18)
    solve_hammer(pose)
    return pose

def bake_shieldchannel():
    idle=sample('Idle1'); hold=shield_pose(); raised=clone(idle);solve_upper_body(raised,-12)
    wp,_,_=fk(raised)
    for side,sign in (('l',-1),('r',1)):
        shoulder=wp[INDEX['upperarm_'+side]]
        solve_arm(raised,side,shoulder+[15,sign*8,50],shoulder+[-30,sign*60,30])
    finish=clone(hold);_pelvis_down(finish,6);solve_upper_body(finish,16)
    def breathe(p,t):
        if SHIELD_HOLD_FROM<=t<=SHIELD_HOLD_TO:
            rotate_world(p,'spine_03',[0,1,0],math.sin(t*2.6)*1.3+math.sin(t*48)*.35)
            solve_hammer(p)
    keys=[(0,idle),(.45,raised),(SHIELD_HOLD_FROM,hold),(SHIELD_HOLD_TO,hold),
          (7.65,raised),(SHIELD_EXPLOSION,finish),(8.5,finish),(SHIELD_LENGTH,idle)]
    write_clip('ShieldChannel',bake_keys(keys,SHIELD_LENGTH,breathe),SHIELD_LENGTH)

def bake_shieldbreak():
    hold=shield_pose(); recoil=clone(hold);solve_upper_body(recoil,-42,145)
    idle=sample('Groggy',0)
    keys=[(0,hold),(.25,recoil),(.48,recoil),(SHIELD_BREAK_LENGTH,idle)]
    write_clip('ShieldBreak',bake_keys(keys,SHIELD_BREAK_LENGTH),SHIELD_BREAK_LENGTH)

if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('clip',choices=['airgrab','emproar','shieldchannel','shieldbreak','all','inspect'])
    args=ap.parse_args();BONES=read_skeleton();INDEX={b[0]:i for i,b in enumerate(BONES)}
    if args.clip=='inspect':
        pose=sample('Idle1');wp,_,_=fk(pose)
        for name in ('root','pelvis','upperarm_l','lowerarm_l','hand_l','weapon_l','upperarm_r','lowerarm_r','hand_r','weapon_r','thigh_l','calf_l','foot_l'):
            print(name, wp[INDEX[name]].round(2), 'local',pose[INDEX[name]][0].round(2))
    else:
        for name,fn in [('airgrab',bake_airgrab),('emproar',bake_emproar),('shieldchannel',bake_shieldchannel),('shieldbreak',bake_shieldbreak)]:
            if args.clip in (name,'all'):fn()
