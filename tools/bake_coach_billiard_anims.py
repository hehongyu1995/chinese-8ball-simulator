#!/usr/bin/env python3
"""
Bake 5 Chinese 8-Ball billiard animations onto coach_avatar.glb in Blender 5.x,
preserving the exact 23-bone rig, 42K-tri mesh, 2 materials, 4 JPEG textures,
and all 7 existing animations (total 12 animations).

Usage:
  /opt/homebrew/bin/blender --background --python tools/bake_coach_billiard_anims.py
"""

import math
import os
import bpy
from mathutils import Euler, Matrix, Quaternion, Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
GLB_PATH = os.path.join(REPO_ROOT, "godot", "assets", "models", "coach", "coach_avatar.glb")
BACKUP_GLB = (
    "/Users/hehongyu/.t3/userdata/providers/antigravity/"
    "ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/"
    "antigravity-acp/brain/725a4051-05ae-4501-bf32-a0b443f2c86e/scratch/"
    "coach_avatar_backup.glb"
)
PREVIEW_DIR = (
    "/Users/hehongyu/.t3/userdata/providers/antigravity/"
    "ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/"
    "antigravity-acp/brain/725a4051-05ae-4501-bf32-a0b443f2c86e/scratch"
)

EXISTING_ANIMS = [
    "idle_lounge",
    "idle_watch",
    "react_talk",
    "react_cheer",
    "react_tease",
    "react_nudge",
    "react_celebrate",
]

NEW_ANIMS = [
    "walk_cycle",
    "billiard_stance_enter",
    "billiard_aim_stroke",
    "billiard_shoot",
    "billiard_stance_exit",
]

FPS = 30
FLOOR_Z = 0.0
TABLE_CLOTH_Z = 0.78


def clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def smoothstep(t: float) -> float:
    t = clamp(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def smootherstep(t: float) -> float:
    t = clamp(t, 0.0, 1.0)
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def vlerp(a: Vector, b: Vector, t: float) -> Vector:
    return a.lerp(b, t)


def deg(a: float) -> float:
    return math.radians(a)


def rot_x(rad: float) -> Matrix:
    return Matrix.Rotation(rad, 3, "X")


def rot_y(rad: float) -> Matrix:
    return Matrix.Rotation(rad, 3, "Y")


def rot_z(rad: float) -> Matrix:
    return Matrix.Rotation(rad, 3, "Z")


class RigSolver:
    """World-space pose helper & analytic 2-bone IK solver for the 23-bone CoachRig."""

    def __init__(self, arm_obj: bpy.types.Object):
        self.arm = arm_obj
        self.bones = arm_obj.data.bones
        self.pbones = arm_obj.pose.bones

        # Cache rest armature-space transforms (CoachRig is at world identity).
        self.rest_mat = {b.name: b.matrix_local.copy() for b in self.bones}
        self.rest_rot = {b.name: b.matrix_local.to_3x3().copy() for b in self.bones}
        self.rest_head = {b.name: b.head_local.copy() for b in self.bones}
        self.rest_tail = {b.name: b.tail_local.copy() for b in self.bones}
        self.rest_len = {b.name: (b.tail_local - b.head_local).length for b in self.bones}
        self.rest_dir = {
            b.name: (b.tail_local - b.head_local).normalized() for b in self.bones
        }

        self.ankle_z_rest_l = self.rest_head["foot_l"].z
        self.ankle_z_rest_r = self.rest_head["foot_r"].z

        # Cache anatomical rest elbow hinge axes (d1_rest x d2_rest)
        self.elbow_hinge_rest = {}
        for side in ("l", "r"):
            d1 = self.rest_dir[f"upperarm_{side}"]
            d2 = self.rest_dir[f"lowerarm_{side}"]
            n = d1.cross(d2)
            if n.length < 1e-5:
                n = Vector((0.0, 0.0, 1.0))
            self.elbow_hinge_rest[side] = n.normalized()

    def reset_pose(self) -> None:
        for pb in self.pbones:
            pb.rotation_mode = "QUATERNION"
            pb.location = Vector((0.0, 0.0, 0.0))
            pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
            pb.scale = Vector((1.0, 1.0, 1.0))
        bpy.context.view_layer.update()

    def capture_pose(self) -> dict:
        snap = {}
        for pb in self.pbones:
            snap[pb.name] = (
                pb.location.copy(),
                pb.rotation_quaternion.copy(),
            )
        return snap

    def apply_pose_snapshot(self, snap: dict) -> None:
        for name, (loc, q) in snap.items():
            pb = self.pbones[name]
            pb.rotation_mode = "QUATERNION"
            pb.location = loc.copy()
            pb.rotation_quaternion = q.copy()
            pb.scale = Vector((1.0, 1.0, 1.0))
        bpy.context.view_layer.update()

    def blend_poses(self, snap_a: dict, snap_b: dict, t: float) -> None:
        for name in snap_a:
            loc_a, q_a = snap_a[name]
            loc_b, q_b = snap_b[name]
            pb = self.pbones[name]
            pb.rotation_mode = "QUATERNION"
            pb.location = loc_a.lerp(loc_b, t)
            qb_compat = q_b.copy()
            if q_a.dot(qb_compat) < 0.0:
                qb_compat.negate()
            pb.rotation_quaternion = q_a.slerp(qb_compat, t).normalized()
            pb.scale = Vector((1.0, 1.0, 1.0))
        bpy.context.view_layer.update()

    def set_world_rot(self, bone_name: str, r_desired: Matrix) -> None:
        """Set pose bone rotation_quaternion so its world 3x3 orientation equals r_desired."""
        pb = self.pbones[bone_name]
        if pb.parent is not None:
            r_parent_pose = pb.parent.matrix.to_3x3()
            r_parent_rest = self.rest_rot[pb.parent.name]
            r_zero = r_parent_pose @ r_parent_rest.inverted() @ self.rest_rot[bone_name]
        else:
            r_zero = self.rest_rot[bone_name]
        r_basis = r_zero.inverted() @ r_desired
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = r_basis.to_quaternion().normalized()
        bpy.context.view_layer.update()

    def set_world_delta(self, bone_name: str, r_world_delta: Matrix) -> None:
        """Rotate bone from its rest world orientation by r_world_delta."""
        self.set_world_rot(bone_name, r_world_delta @ self.rest_rot[bone_name])

    def set_pelvis_world(
        self,
        world_pos: Vector,
        pitch_fwd_deg: float,
        yaw_left_deg: float,
        roll_right_deg: float,
    ) -> None:
        """
        Position and orient pelvis in Blender world space:
          - pitch_fwd_deg > 0: bow forward toward -Y
          - yaw_left_deg > 0: turn left (+X); < 0: turn right (open right hip back)
          - roll_right_deg > 0: tilt pelvis down on right side
        """
        pb = self.pbones["pelvis"]
        r_world = rot_z(deg(yaw_left_deg)) @ rot_x(deg(pitch_fwd_deg)) @ rot_y(deg(-roll_right_deg))
        self.set_world_delta("pelvis", r_world)
        delta_world = world_pos - self.rest_head["pelvis"]
        pb.location = self.rest_rot["pelvis"].inverted() @ delta_world
        bpy.context.view_layer.update()

    def set_spine_chain(
        self,
        pelvis_pitch: float,
        pelvis_yaw: float,
        pelvis_roll: float,
        spine_pitch: tuple,
        spine_yaw: tuple,
        spine_roll: tuple,
        neck_pitch: float,
        neck_yaw: float,
        head_pitch: float,
        head_yaw: float,
        head_roll: float = 0.0,
    ) -> None:
        """Apply incremental world-space rotations along spine_01..03, neck_01, Head."""
        p, y, r = pelvis_pitch, pelvis_yaw, pelvis_roll
        for idx, bname in enumerate(("spine_01", "spine_02", "spine_03")):
            p += spine_pitch[idx]
            y += spine_yaw[idx]
            r += spine_roll[idx]
            rw = rot_z(deg(y)) @ rot_x(deg(p)) @ rot_y(deg(-r))
            self.set_world_delta(bname, rw)

        rw_neck = rot_z(deg(neck_yaw)) @ rot_x(deg(neck_pitch)) @ rot_y(deg(-r * 0.15))
        self.set_world_delta("neck_01", rw_neck)

        rw_head = rot_z(deg(head_yaw)) @ rot_x(deg(head_pitch)) @ rot_y(deg(-head_roll))
        self.set_world_delta("Head", rw_head)

    def solve_leg_ik(
        self,
        side: str,
        ankle_target: Vector,
        knee_pole_world: Vector,
        foot_yaw_deg: float,
        foot_pitch_deg: float = 0.0,
        ball_counter_pitch_deg: float = 0.0,
    ) -> None:
        """
        Analytic 2-bone leg IK with zero axial twist.
        foot_yaw_deg > 0 turns toes left (+X); < 0 turns toes right (-X).
        foot_pitch_deg > 0 lifts heel (plantarflexion / toe-off); < 0 lifts toes (heel-strike).
        """
        thigh_n = f"thigh_{side}"
        calf_n = f"calf_{side}"
        foot_n = f"foot_{side}"
        ball_n = f"ball_{side}"

        pb_thigh = self.pbones[thigh_n]
        hip_pos = pb_thigh.head.copy()
        L1 = self.rest_len[thigh_n]
        L2 = self.rest_len[calf_n]

        to_t = ankle_target - hip_pos
        d = to_t.length
        d_min = abs(L1 - L2) + 0.02
        d_max = (L1 + L2) * 0.997
        if d < 1e-6:
            to_t = Vector((0.0, 0.0, -1.0))
            d = d_min
        u = to_t / d
        d_clamped = clamp(d, d_min, d_max)
        t_eff = hip_pos + u * d_clamped

        cos_a = clamp(
            (L1 * L1 + d_clamped * d_clamped - L2 * L2) / (2.0 * L1 * d_clamped),
            -1.0,
            1.0,
        )
        x = L1 * cos_a
        h = math.sqrt(max(0.0, L1 * L1 - x * x))

        p = knee_pole_world - u * knee_pole_world.dot(u)
        if p.length < 1e-5:
            p = Vector((0.0, -1.0, 0.0))
        p.normalize()

        knee_pos = hip_pos + u * x + p * h
        d1 = (knee_pos - hip_pos).normalized()
        d2 = (t_eff - knee_pos).normalized()

        def make_leg_mat(bone_dir: Vector, fwd_pole: Vector) -> Matrix:
            y_ax = bone_dir.normalized()
            z_ax = (-fwd_pole) - y_ax * (-fwd_pole).dot(y_ax)
            if z_ax.length < 1e-5:
                z_ax = Vector((0.0, 1.0, 0.0))
            z_ax.normalize()
            x_ax = y_ax.cross(z_ax).normalized()
            z_ax = x_ax.cross(y_ax).normalized()
            return Matrix((x_ax, y_ax, z_ax)).transposed()

        self.set_world_rot(thigh_n, make_leg_mat(d1, p))
        self.set_world_rot(calf_n, make_leg_mat(d2, p))

        r_foot_world = rot_z(deg(foot_yaw_deg)) @ rot_x(deg(foot_pitch_deg))
        self.set_world_delta(foot_n, r_foot_world)

        r_ball_world = rot_z(deg(foot_yaw_deg)) @ rot_x(deg(foot_pitch_deg + ball_counter_pitch_deg))
        self.set_world_delta(ball_n, r_ball_world)

    def solve_arm_ik(
        self,
        side: str,
        wrist_target: Vector,
        elbow_pole_world: Vector,
        clavicle_delta_euler_deg: tuple = (0.0, 0.0, 0.0),
        hand_align_dir: Vector = None,
        hand_palm_down: bool = False,
        max_twist_deg: float = 85.0,
    ) -> None:
        """
        Analytic 2-bone arm IK with damped anatomical elbow hinge alignment
        so shoulder/elbow mesh skinning stays completely smooth with zero twisting.
        """
        clav_n = f"clavicle_{side}"
        up_n = f"upperarm_{side}"
        lo_n = f"lowerarm_{side}"
        hand_n = f"hand_{side}"

        cx, cy, cz = clavicle_delta_euler_deg
        r_clav_delta = rot_z(deg(cz)) @ rot_x(deg(cx)) @ rot_y(deg(cy))
        self.set_world_delta(clav_n, r_clav_delta)

        pb_up = self.pbones[up_n]
        sh_pos = pb_up.head.copy()
        L1 = self.rest_len[up_n]
        L2 = self.rest_len[lo_n]

        to_t = wrist_target - sh_pos
        d = to_t.length
        d_min = abs(L1 - L2) + 0.04
        d_max = (L1 + L2) * 0.985
        if d < 1e-6:
            to_t = Vector((0.0, -1.0, 0.0))
            d = d_min
        u = to_t / d
        d_clamped = clamp(d, d_min, d_max)
        t_eff = sh_pos + u * d_clamped

        cos_a = clamp(
            (L1 * L1 + d_clamped * d_clamped - L2 * L2) / (2.0 * L1 * d_clamped),
            -1.0,
            1.0,
        )
        x = L1 * cos_a
        h = math.sqrt(max(0.0, L1 * L1 - x * x))

        p = elbow_pole_world - u * elbow_pole_world.dot(u)
        if p.length < 1e-5:
            p = Vector((1.0 if side == "l" else -1.0, 0.3, 0.2))
        p.normalize()

        elbow_pos = sh_pos + u * x + p * h
        d1 = (elbow_pos - sh_pos).normalized()
        d2 = (t_eff - elbow_pos).normalized()

        # Swing rest upperarm direction d1_rest -> d1
        d1_rest = self.rest_dir[up_n]
        q1_swing = d1_rest.rotation_difference(d1)
        r1_swing = q1_swing.to_matrix()

        # Align carried rest elbow hinge normal with target plane normal (d1 x d2), safely clamped
        n_carried = (r1_swing @ self.elbow_hinge_rest[side]).normalized()
        n_target = d1.cross(d2)
        if n_target.length > 1e-4:
            n_target.normalize()
            nc_p = n_carried - d1 * n_carried.dot(d1)
            nt_p = n_target - d1 * n_target.dot(d1)
            if nc_p.length > 1e-4 and nt_p.length > 1e-4:
                nc_p.normalize()
                nt_p.normalize()
                sin_t = d1.dot(nc_p.cross(nt_p))
                cos_t = clamp(nc_p.dot(nt_p), -1.0, 1.0)
                twist_angle = clamp(math.atan2(sin_t, cos_t), deg(-max_twist_deg), deg(max_twist_deg))
                r1_twist = Matrix.Rotation(twist_angle, 3, d1)
            else:
                r1_twist = Matrix.Identity(3)
        else:
            r1_twist = Matrix.Identity(3)

        r1_world_delta = r1_twist @ r1_swing
        self.set_world_delta(up_n, r1_world_delta)

        d2_carried = (r1_world_delta @ self.rest_dir[lo_n]).normalized()
        q2_swing = d2_carried.rotation_difference(d2)
        r2_world_delta = q2_swing.to_matrix() @ r1_world_delta
        self.set_world_delta(lo_n, r2_world_delta)

        if hand_align_dir is not None:
            r_hand_carried = r2_world_delta @ self.rest_rot[hand_n]
            hd_carried = (r2_world_delta @ self.rest_dir[hand_n]).normalized()
            hd_target = hand_align_dir.normalized()
            qh = hd_carried.rotation_difference(hd_target)
            r_hand = qh.to_matrix() @ r_hand_carried
            if hand_palm_down:
                palm_cur = r_hand.col[2].normalized()
                want_palm = Vector((0.0, 0.0, -1.0))
                pc = palm_cur - hd_target * palm_cur.dot(hd_target)
                wp = want_palm - hd_target * want_palm.dot(hd_target)
                if pc.length > 1e-4 and wp.length > 1e-4:
                    pc.normalize()
                    wp.normalize()
                    ang = math.atan2(hd_target.dot(pc.cross(wp)), clamp(pc.dot(wp), -1.0, 1.0))
                    ang = clamp(ang, deg(-55.0), deg(55.0))
                    r_hand = Matrix.Rotation(ang, 3, hd_target) @ r_hand
            self.set_world_rot(hand_n, r_hand)
        else:
            self.set_world_delta(hand_n, r2_world_delta)


def build_billiard_stance_pose(
    solver: RigSolver,
    stroke_delta_y: float = 0.0,
    breath: float = 0.0,
    body_follow: float = 0.0,
) -> None:
    """
    Pro Chinese 8-Ball right-handed bent-over stance (athletic hip-hinged straight back):
      - Character faces -Y (shot line), +X = Left, -X = Right, +Z = Up.
      - Table cloth sits at Z = 0.78m; cue line sits cleanly outside right hip at X = -0.14m, Z = 0.822m.
      - Pelvis hinges ~48 deg at hips and shifts slightly +X/+Y so cue NEVER clips hip/skirt,
        while chin sits right over the cue line at Z ~ 1.05-1.10m!
    """
    solver.reset_pose()

    # Pelvis: hinged cleanly at hips, shifted slightly left (+X) & back (+Y) to clear cue line at X=-0.14
    pelvis_pos = Vector((0.068, 0.165 + body_follow * 0.010, 0.862 + breath * 0.003))
    pelvis_pitch = 53.0 + breath * 0.3 + body_follow * 0.8
    pelvis_yaw = -28.0    # Open right hip back toward +Y
    pelvis_roll = -2.5

    solver.set_pelvis_world(pelvis_pos, pelvis_pitch, pelvis_yaw, pelvis_roll)

    # Athletic straight-backed pro lean: 53 -> 59 -> 64 -> 68 deg forward!
    # Drops chin cleanly to ~1.08m (30cm above cloth) and puts shoulders effortlessly over the rail
    solver.set_spine_chain(
        pelvis_pitch=pelvis_pitch,
        pelvis_yaw=pelvis_yaw,
        pelvis_roll=pelvis_roll,
        spine_pitch=(6.0, 5.0 + breath * 0.35, 4.0 + breath * 0.35),
        spine_yaw=(1.0, 1.0, 0.5),
        spine_roll=(-1.5, -1.5, -1.0),
        # Lift neck & head to sight dead-level straight down the cue line (-Y)!
        neck_pitch=24.0,
        neck_yaw=-6.0,
        head_pitch=4.0,
        head_yaw=0.0,
        head_roll=0.0,
    )

    # Legs firmly planted on Z = 0.0:
    # Left foot forward with vertical shin; right leg back & nearly straight (pro snooker base)
    left_ankle = Vector((0.185, -0.140, solver.ankle_z_rest_l))
    right_ankle = Vector((-0.115, 0.345, solver.ankle_z_rest_r))

    solver.solve_leg_ik(
        side="l",
        ankle_target=left_ankle,
        knee_pole_world=Vector((0.18, -1.0, 0.05)),
        foot_yaw_deg=8.0,
        foot_pitch_deg=0.0,
        ball_counter_pitch_deg=0.0,
    )
    solver.solve_leg_ik(
        side="r",
        ankle_target=right_ankle,
        knee_pole_world=Vector((-0.36, -0.92, 0.05)),
        foot_yaw_deg=-30.0,
        foot_pitch_deg=0.0,
        ball_counter_pitch_deg=0.0,
    )

    # Left Bridge Arm: reaches effortlessly onto green cloth (Z = 0.78m) along cue line X = -0.14m
    # Wrist sits at (-0.110, -0.575, 0.808) -> palm & bridge fingers rest directly on Z=0.78-0.80m!
    left_wrist = Vector((-0.110, -0.575, 0.808))
    solver.solve_arm_ik(
        side="l",
        wrist_target=left_wrist,
        elbow_pole_world=Vector((0.90, 0.08, -0.10)),
        clavicle_delta_euler_deg=(2.0, 0.0, -4.0),
        hand_align_dir=Vector((-0.18, -0.96, -0.20)),
        hand_palm_down=True,
        max_twist_deg=65.0,
    )

    # Right Grip Arm: elbow held high & slightly back/out, forearm drops cleanly near 90 deg pendulum!
    # Grip hand travels cleanly along cue line X = -0.148m, Z = 0.822m (55cm behind bridge hand)
    pendulum_arc_z = -0.009 * (stroke_delta_y / 0.11) ** 2
    right_wrist = Vector((-0.148, -0.025 + stroke_delta_y, 0.822 + pendulum_arc_z))
    solver.solve_arm_ik(
        side="r",
        wrist_target=right_wrist,
        elbow_pole_world=Vector((-0.32, 0.72, 0.92)),
        clavicle_delta_euler_deg=(2.0, 0.0, 5.0),
        hand_align_dir=Vector((0.04, -0.55, -0.83)),
        hand_palm_down=False,
        max_twist_deg=70.0,
    )


def build_walk_pose(solver: RigSolver, u: float) -> None:
    """
    Graceful, tall billiard-lounge walk cycle in heels.
    u in [0, 1) periodic (u=0 and u=1 are mathematically identical).
    Left foot strikes at u=0.0; right foot strikes at u=0.5.
    """
    solver.reset_pose()
    two_pi = 2.0 * math.pi

    # Tall poised pelvis: Z ~ 0.935m with 2.2cm gentle bounce and soft lateral sway
    pelvis_z = 0.934 + 0.011 * math.sin(2.0 * two_pi * u - math.pi * 0.5)
    pelvis_x = 0.018 * math.sin(two_pi * u)
    pelvis_y = 0.008
    pelvis_yaw = -5.5 * math.cos(two_pi * u)
    pelvis_roll = -3.0 * math.sin(two_pi * u)
    pelvis_pitch = 2.5 + 0.8 * math.sin(2.0 * two_pi * u)

    solver.set_pelvis_world(Vector((pelvis_x, pelvis_y, pelvis_z)), pelvis_pitch, pelvis_yaw, pelvis_roll)

    counter_yaw = 4.8 * math.cos(two_pi * u)
    solver.set_spine_chain(
        pelvis_pitch=pelvis_pitch,
        pelvis_yaw=pelvis_yaw,
        pelvis_roll=pelvis_roll,
        spine_pitch=(-0.6, -0.6, -0.5),
        spine_yaw=(counter_yaw * 0.30, counter_yaw * 0.35, counter_yaw * 0.35),
        spine_roll=(-pelvis_roll * 0.35, -pelvis_roll * 0.35, -pelvis_roll * 0.30),
        neck_pitch=0.5,
        neck_yaw=0.0,
        head_pitch=0.0,
        head_yaw=0.0,
        head_roll=0.0,
    )

    def eval_foot(phase: float, side_sign: float, ankle_z0: float):
        p = phase % 1.0
        stride_half = 0.200
        x_base = 0.082 * side_sign
        if p < 0.54:
            s = p / 0.54
            y = lerp(-stride_half, stride_half, s)
            if s < 0.12:
                k = smoothstep(s / 0.12)
                pitch = lerp(-6.0, 0.0, k)
                ankle_lift = lerp(0.009, 0.0, k)
                ball_cp = -pitch * 0.4
            elif s < 0.38:
                pitch = 0.0
                ankle_lift = 0.0
                ball_cp = 0.0
            else:
                k = smoothstep((s - 0.38) / 0.16)
                pitch = lerp(0.0, 18.0, k)
                ankle_lift = 0.100 * math.sin(deg(pitch))
                ball_cp = -pitch
            z = ankle_z0 + ankle_lift
        else:
            s = (p - 0.54) / 0.46
            y = lerp(stride_half, -stride_half, smootherstep(s))
            lift_env = math.sin(math.pi * s) ** 1.15
            end_blend = lerp(0.100 * math.sin(deg(18.0)), 0.009, s)
            z = ankle_z0 + end_blend + 0.048 * lift_env
            pitch = lerp(18.0, -6.0, smoothstep(s))
            ball_cp = lerp(-18.0, 2.4, smoothstep(s))
        return Vector((x_base, y, z)), pitch, ball_cp

    l_ankle, l_pitch, l_bcp = eval_foot(u, +1.0, solver.ankle_z_rest_l)
    r_ankle, r_pitch, r_bcp = eval_foot((u + 0.5) % 1.0, -1.0, solver.ankle_z_rest_r)

    solver.solve_leg_ik("l", l_ankle, Vector((0.06, -1.0, 0.04)), 2.5, l_pitch, l_bcp)
    solver.solve_leg_ik("r", r_ankle, Vector((-0.06, -1.0, 0.04)), -2.5, r_pitch, r_bcp)

    # Graceful FK arm swing directly from rest A-pose (zero elbow-twist artifacts!)
    # Left leg forward at u=0 -> left arm swings gently BACK (+Y, i.e. -X rot around world X),
    # right arm swings gently FORWARD (-Y, i.e. +X rot around world X).
    # Wait: verify world X rot on downward rest arm (0, 0, -1):
    #   rot_x(+theta) @ (0, 0, -1) = (0, +sin(theta), -cos(theta)) -> BACK (+Y)!
    #   rot_x(-theta) @ (0, 0, -1) = (0, -sin(theta), -cos(theta)) -> FORWARD (-Y)!
    swing_wave = math.cos(two_pi * u)  # +1 at u=0 (left leg forward -> left arm back, right arm forward)

    for side, s_sign, arm_phase in (("l", +1.0, swing_wave), ("r", -1.0, -swing_wave)):
        # arm_phase > 0 means arm swings BACK (+Y); < 0 means arm swings FORWARD (-Y)
        clav_n = f"clavicle_{side}"
        up_n = f"upperarm_{side}"
        lo_n = f"lowerarm_{side}"
        hand_n = f"hand_{side}"

        # Subtle clavicle relaxation
        solver.set_world_delta(clav_n, rot_z(deg(-2.0 * s_sign * arm_phase)))

        # Bring arm slightly closer to body side (adduction around world Y:
        # for left +X side, rot_y(+adduct) moves +X toward -Z (downward inward);
        # for right -X side, rot_y(-adduct) moves -X toward -Z (downward inward))
        adduct = deg(9.0 * s_sign)
        swing_pitch = deg(13.5 * arm_phase)  # + = back, - = forward
        r_up = rot_x(swing_pitch) @ rot_y(adduct)
        solver.set_world_delta(up_n, r_up)

        # Gentle natural elbow bend forward (-X rotation moves downward forearm toward -Y forward!)
        # More bend when swinging forward (arm_phase < 0), straighter when swinging back
        elbow_bend = deg(-10.0 - 11.0 * max(0.0, -arm_phase))
        r_lo = rot_x(swing_pitch + elbow_bend) @ rot_y(adduct * 0.75)
        solver.set_world_delta(lo_n, r_lo)

        # Soft relaxed wrist following forearm
        r_hand = rot_x(swing_pitch + elbow_bend * 0.85) @ rot_y(adduct * 0.5)
        solver.set_world_delta(hand_n, r_hand)


def create_or_replace_action(arm_obj: bpy.types.Object, name: str) -> bpy.types.Action:
    if arm_obj.animation_data:
        for trk in list(arm_obj.animation_data.nla_tracks):
            if trk.name == name:
                arm_obj.animation_data.nla_tracks.remove(trk)
    old_act = bpy.data.actions.get(name)
    if old_act is not None:
        bpy.data.actions.remove(old_act)

    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    slot = act.slots.new(id_type="OBJECT", name=arm_obj.name)
    arm_obj.animation_data.action = act
    arm_obj.animation_data.action_slot = slot
    return act


def keyframe_all_bones(
    arm_obj: bpy.types.Object,
    frame: int,
    prev_quats: dict,
) -> None:
    """Insert location/rotation/scale keyframes on all 23 bones with quaternion continuity."""
    for pb in arm_obj.pose.bones:
        pb.rotation_mode = "QUATERNION"
        q = pb.rotation_quaternion.normalized()
        if pb.name in prev_quats and q.dot(prev_quats[pb.name]) < 0.0:
            q.negate()
        pb.rotation_quaternion = q
        prev_quats[pb.name] = q.copy()

        pb.keyframe_insert(data_path="location", frame=frame)
        pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
        pb.keyframe_insert(data_path="scale", frame=frame)


def finalize_action_to_nla(arm_obj: bpy.types.Object, act: bpy.types.Action, frame_end: int) -> None:
    slot = act.slots[0] if act.slots else None
    if slot is not None:
        for layer in act.layers:
            for strip in layer.strips:
                cb = strip.channelbag(slot)
                if cb:
                    for fc in cb.fcurves:
                        for kp in fc.keyframe_points:
                            kp.interpolation = "LINEAR"

    trk = arm_obj.animation_data.nla_tracks.new()
    trk.name = act.name
    strip = trk.strips.new(act.name, 1, act)
    strip.action_frame_start = 0.0
    strip.action_frame_end = float(frame_end)
    strip.frame_start = 1.0
    strip.frame_end = float(frame_end + 1)
    # Keep muted until all 5 actions finish baking so earlier tracks never contaminate view_layer.update()!
    trk.mute = True


def inspect_grounding_and_pose(arm_obj: bpy.types.Object, label: str, frame: int) -> dict:
    bpy.context.view_layer.update()
    mw = arm_obj.matrix_world
    info = {}
    for bname in ("pelvis", "spine_03", "Head", "hand_l", "hand_r", "foot_l", "ball_l", "foot_r", "ball_r"):
        pb = arm_obj.pose.bones[bname]
        info[bname] = ((mw @ pb.head), (mw @ pb.tail))
    fl_z = info["ball_l"][0].z
    fl_toe_z = info["ball_l"][1].z
    fr_z = info["ball_r"][0].z
    fr_toe_z = info["ball_r"][1].z
    hl = info["hand_l"][0]
    hr = info["hand_r"][0]
    hd = info["Head"][0]
    print(
        f"  [{label:5s} f={frame:2d}] Head=({hd.x:+.2f},{hd.y:+.2f},{hd.z:+.2f}) "
        f"LHand=({hl.x:+.2f},{hl.y:+.2f},{hl.z:+.2f}) "
        f"RHand=({hr.x:+.2f},{hr.y:+.2f},{hr.z:+.2f}) "
        f"FootL_ballZ={fl_z:+.3f}/toeZ={fl_toe_z:+.3f} "
        f"FootR_ballZ={fr_z:+.3f}/toeZ={fr_toe_z:+.3f}"
    )
    return info


def bake_all_new_animations(arm_obj: bpy.types.Object) -> None:
    solver = RigSolver(arm_obj)

    for trk in arm_obj.animation_data.nla_tracks:
        trk.mute = True

    # Capture idle_lounge frame 0 exact pose for seamless enter/exit transitions!
    act_idle = bpy.data.actions["idle_lounge"]
    arm_obj.animation_data.action = act_idle
    if act_idle.slots:
        arm_obj.animation_data.action_slot = act_idle.slots[0]
    bpy.context.scene.frame_set(0)
    bpy.context.view_layer.update()
    idle_snap = solver.capture_pose()

    # Clear active action before building snapshots so scene frame never overrides pose
    arm_obj.animation_data.action = None

    build_billiard_stance_pose(solver, stroke_delta_y=0.0, breath=0.0, body_follow=0.0)
    stance_neutral_snap = solver.capture_pose()

    build_billiard_stance_pose(solver, stroke_delta_y=-0.125, breath=0.0, body_follow=1.0)
    shoot_end_snap = solver.capture_pose()

    # ------------------------------------------------------------------
    # ANIM 1: walk_cycle (30 frames / 1.0s, seamless loop)
    # ------------------------------------------------------------------
    print("\n--- Baking walk_cycle (0..30) ---")
    act = create_or_replace_action(arm_obj, "walk_cycle")
    prev_q = {}
    for f in range(0, 31):
        u = (f % 30) / 30.0
        build_walk_pose(solver, u)
        keyframe_all_bones(arm_obj, f, prev_q)
        if f in (0, 8, 15, 23, 30):
            inspect_grounding_and_pose(arm_obj, "walk", f)
    finalize_action_to_nla(arm_obj, act, 30)

    # ------------------------------------------------------------------
    # ANIM 2: billiard_stance_enter (24 frames / 0.8s, non-looping)
    # ------------------------------------------------------------------
    print("\n--- Baking billiard_stance_enter (0..24) ---")
    act = create_or_replace_action(arm_obj, "billiard_stance_enter")
    prev_q = {}
    l_ank_idle = Vector((0.136, -0.043, solver.ankle_z_rest_l))
    r_ank_idle = Vector((-0.109, 0.170, solver.ankle_z_rest_r))
    l_ank_stance = Vector((0.185, -0.140, solver.ankle_z_rest_l))
    r_ank_stance = Vector((-0.115, 0.345, solver.ankle_z_rest_r))

    for f in range(0, 25):
        t = f / 24.0
        s = smootherstep(t)
        if f == 0:
            solver.apply_pose_snapshot(idle_snap)
        elif f == 24:
            solver.apply_pose_snapshot(stance_neutral_snap)
        else:
            solver.blend_poses(idle_snap, stance_neutral_snap, s)
            step_l = smoothstep(clamp(t / 0.65, 0.0, 1.0))
            step_r = smoothstep(clamp((t - 0.15) / 0.72, 0.0, 1.0))
            lift_l = 0.025 * math.sin(math.pi * step_l)
            lift_r = 0.032 * math.sin(math.pi * step_r)
            cur_l_ank = vlerp(l_ank_idle, l_ank_stance, step_l) + Vector((0.0, 0.0, lift_l))
            cur_r_ank = vlerp(r_ank_idle, r_ank_stance, step_r) + Vector((0.0, 0.0, lift_r))
            solver.solve_leg_ik("l", cur_l_ank, Vector((0.16, -1.0, 0.05)), lerp(4.0, 8.0, step_l))
            solver.solve_leg_ik("r", cur_r_ank, Vector((-0.34, -0.92, 0.05)), lerp(-12.0, -30.0, step_r))

        keyframe_all_bones(arm_obj, f, prev_q)
        if f in (0, 12, 24):
            inspect_grounding_and_pose(arm_obj, "enter", f)
    finalize_action_to_nla(arm_obj, act, 24)

    # ------------------------------------------------------------------
    # ANIM 3: billiard_aim_stroke (36 frames / 1.2s, seamless loop)
    # ------------------------------------------------------------------
    print("\n--- Baking billiard_aim_stroke (0..36) ---")
    act = create_or_replace_action(arm_obj, "billiard_aim_stroke")
    prev_q = {}
    for f in range(0, 37):
        u = (f % 36) / 36.0
        stroke_y = -0.070 * math.sin(2.0 * math.pi * u)
        breath = math.sin(2.0 * math.pi * u)
        build_billiard_stance_pose(solver, stroke_delta_y=stroke_y, breath=breath, body_follow=0.0)
        keyframe_all_bones(arm_obj, f, prev_q)
        if f in (0, 9, 18, 27, 36):
            inspect_grounding_and_pose(arm_obj, "aim", f)
    finalize_action_to_nla(arm_obj, act, 36)

    # ------------------------------------------------------------------
    # ANIM 4: billiard_shoot (22 frames / 0.733s, non-looping)
    # ------------------------------------------------------------------
    print("\n--- Baking billiard_shoot (0..22) ---")
    act = create_or_replace_action(arm_obj, "billiard_shoot")
    prev_q = {}
    for f in range(0, 23):
        if f <= 8:
            k = smoothstep(f / 8.0)
            stroke_y = lerp(0.0, 0.115, k)
            follow = 0.0
        elif f <= 13:
            k = (f - 8.0) / 5.0
            k_punch = smoothstep(k ** 0.82)
            stroke_y = lerp(0.115, -0.125, k_punch)
            follow = smoothstep(k)
        else:
            stroke_y = -0.125
            follow = 1.0
        build_billiard_stance_pose(solver, stroke_delta_y=stroke_y, breath=0.0, body_follow=follow)
        keyframe_all_bones(arm_obj, f, prev_q)
        if f in (0, 8, 11, 13, 22):
            inspect_grounding_and_pose(arm_obj, "shoot", f)
    finalize_action_to_nla(arm_obj, act, 22)

    # ------------------------------------------------------------------
    # ANIM 5: billiard_stance_exit (22 frames / 0.733s, non-looping)
    # ------------------------------------------------------------------
    print("\n--- Baking billiard_stance_exit (0..22) ---")
    act = create_or_replace_action(arm_obj, "billiard_stance_exit")
    prev_q = {}
    for f in range(0, 23):
        t = f / 22.0
        s = smootherstep(t)
        if f == 0:
            solver.apply_pose_snapshot(shoot_end_snap)
        elif f == 22:
            solver.apply_pose_snapshot(idle_snap)
        else:
            solver.blend_poses(shoot_end_snap, idle_snap, s)
            step_l = smoothstep(clamp((t - 0.12) / 0.78, 0.0, 1.0))
            step_r = smoothstep(clamp((t - 0.20) / 0.75, 0.0, 1.0))
            lift_l = 0.025 * math.sin(math.pi * step_l)
            lift_r = 0.030 * math.sin(math.pi * step_r)
            cur_l_ank = vlerp(l_ank_stance, l_ank_idle, step_l) + Vector((0.0, 0.0, lift_l))
            cur_r_ank = vlerp(r_ank_stance, r_ank_idle, step_r) + Vector((0.0, 0.0, lift_r))
            solver.solve_leg_ik("l", cur_l_ank, Vector((0.16, -1.0, 0.05)), lerp(8.0, 4.0, step_l))
            solver.solve_leg_ik("r", cur_r_ank, Vector((-0.34, -0.92, 0.05)), lerp(-30.0, -12.0, step_r))

        keyframe_all_bones(arm_obj, f, prev_q)
        if f in (0, 11, 22):
            inspect_grounding_and_pose(arm_obj, "exit", f)
    finalize_action_to_nla(arm_obj, act, 22)

    # Restore idle_lounge as active action and unmute all NLA tracks
    arm_obj.animation_data.action = act_idle
    if act_idle.slots:
        arm_obj.animation_data.action_slot = act_idle.slots[0]
    for trk in arm_obj.animation_data.nla_tracks:
        trk.mute = False


def render_verification_previews(arm_obj: bpy.types.Object) -> None:
    """Render 3 verification views (side aim, 3/4 aim, 3/4 walk) with reference table & cue."""
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.display.shading.show_shadows = True
    scene.display.shading.show_cavity = True
    scene.render.resolution_x = 960
    scene.render.resolution_y = 720
    scene.render.image_settings.file_format = "PNG"

    # Floor plane at Z = 0.0
    bpy.ops.mesh.primitive_plane_add(size=5.0, location=(0.0, -0.5, 0.0))
    floor = bpy.context.active_object
    floor.name = "_RefFloor"

    # Reference billiard table cloth box: top exactly at Z = 0.78m, edge starts at Y = -0.35m
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0.0, -1.05, TABLE_CLOTH_Z - 0.04))
    table = bpy.context.active_object
    table.name = "_RefTable"
    table.scale = (1.60, 1.40, 0.08)

    # Reference cue stick along shot line X = -0.140, Z = 0.818 (from tip Y = -0.92 to butt Y = +0.55)
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=16,
        radius=0.011,
        depth=1.47,
        location=(-0.140, -0.185, 0.818),
        rotation=(deg(90.0), 0.0, 0.0),
    )
    cue = bpy.context.active_object
    cue.name = "_RefCue"

    # Reference cue ball at (-0.140, -0.96, 0.78 + 0.0286)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.0286, location=(-0.140, -0.96, TABLE_CLOTH_Z + 0.0286))
    ball = bpy.context.active_object
    ball.name = "_RefBall"

    for obj, col in (
        (floor, (0.20, 0.21, 0.24, 1.0)),
        (table, (0.12, 0.48, 0.22, 1.0)),
        (cue, (0.86, 0.68, 0.38, 1.0)),
        (ball, (0.96, 0.95, 0.92, 1.0)),
    ):
        mat = bpy.data.materials.new(name=f"_Mat_{obj.name}")
        mat.diffuse_color = col
        obj.data.materials.append(mat)

    cam_data = bpy.data.cameras.new("_PreviewCam")
    cam_data.lens = 42.0
    cam_obj = bpy.data.objects.new("_PreviewCam", cam_data)
    scene.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    def aim_cam(loc: tuple, target: tuple):
        cam_obj.location = Vector(loc)
        direction = Vector(target) - cam_obj.location
        cam_obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

    def set_action_frame(act_name: str, frame: int):
        for trk in arm_obj.animation_data.nla_tracks:
            trk.mute = True
        act = bpy.data.actions[act_name]
        arm_obj.animation_data.action = act
        if act.slots:
            arm_obj.animation_data.action_slot = act.slots[0]
        scene.frame_set(frame)
        bpy.context.view_layer.update()

    # 1. Side profile of billiard_aim_stroke (neutral frame 0) — full head-to-heel framing
    set_action_frame("billiard_aim_stroke", 0)
    table.hide_render = False
    cue.hide_render = False
    ball.hide_render = False
    aim_cam((-2.75, -0.22, 0.88), (0.0, -0.18, 0.68))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "coach_billiard_aim_side.png")
    bpy.ops.render.render(write_still=True)

    # 2. 3/4 Front-Right view of billiard_aim_stroke
    aim_cam((-1.70, -1.95, 1.38), (-0.05, -0.15, 0.72))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "coach_billiard_aim_3q.png")
    bpy.ops.render.render(write_still=True)

    # 3. 3/4 view of walk_cycle mid-stride (frame 5) — full head-to-heel framing
    set_action_frame("walk_cycle", 5)
    table.hide_render = True
    cue.hide_render = True
    ball.hide_render = True
    aim_cam((-2.25, -2.05, 1.12), (0.0, 0.0, 0.88))
    scene.render.filepath = os.path.join(PREVIEW_DIR, "coach_billiard_walk.png")
    bpy.ops.render.render(write_still=True)


def main() -> None:
    src_glb = BACKUP_GLB if os.path.exists(BACKUP_GLB) else GLB_PATH
    print(f"Loading source GLB: {src_glb}")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.render.fps_base = 1.0

    bpy.ops.import_scene.gltf(filepath=src_glb)

    arm_obj = bpy.data.objects.get("CoachRig")
    mesh_obj = bpy.data.objects.get("CoachAvatar")
    assert arm_obj is not None and arm_obj.type == "ARMATURE", "CoachRig not found!"
    assert mesh_obj is not None and mesh_obj.type == "MESH", "CoachAvatar not found!"
    assert len(arm_obj.data.bones) == 23, f"Expected 23 bones, got {len(arm_obj.data.bones)}"

    for obj in list(bpy.data.objects):
        if obj not in (arm_obj, mesh_obj):
            bpy.data.objects.remove(obj, do_unlink=True)

    bake_all_new_animations(arm_obj)

    action_names = sorted(a.name for a in bpy.data.actions)
    print(f"\nTotal actions in file ({len(action_names)}): {action_names}")
    for req in EXISTING_ANIMS + NEW_ANIMS:
        assert req in bpy.data.actions, f"Missing required animation: {req}"

    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    mesh_obj.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj

    print(f"Exporting updated GLB to: {GLB_PATH}")
    bpy.ops.export_scene.gltf(
        filepath=GLB_PATH,
        export_format="GLB",
        use_selection=True,
        export_image_format="AUTO",
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_frame_step=1,
        export_optimize_animation_size=True,
        export_anim_single_armature=True,
        export_nla_strips=False,
    )
    print(f"Export complete! File size: {os.path.getsize(GLB_PATH) / (1024 * 1024):.2f} MiB")

    render_verification_previews(arm_obj)
    print("Verification previews rendered cleanly.")


if __name__ == "__main__":
    main()
