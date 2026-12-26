# Chinese 8-Ball Simulator — Physics & Geometry Specification

All quantities in the physics core (`core/`) use **double-precision IEEE 754 floating point** and **SI units** (meters `m`, kilograms `kg`, seconds `s`, radians `rad`).

---

## 1. Coordinate System (Right-Handed, Matching Godot 3D)

- **`+X`**: Table length, from Head/Baulk rail (`-L/2`) toward Foot rail (`+L/2`).
- **`+Y`**: Vertical UP (`Y = 0` is the cloth/slate playing plane; resting ball center is at `Y = R`).
- **`+Z`**: Table width, from Far/Top rail (`-W/2`) toward Near/Bottom rail (`+W/2`).

### Right-Handed Frame for a Shot (`aim_yaw = θ`)
- Aim forward unit vector: $\hat{\mathbf{u}} = (\cos\theta,\; 0,\; \sin\theta)$
- Up unit vector: $\hat{\mathbf{y}} = (0,\; 1,\; 0)$
- Right unit vector (from shooter's perspective): $\hat{\mathbf{r}} = \hat{\mathbf{u}} \times \hat{\mathbf{y}} = (-\sin\theta,\; 0,\; \cos\theta)$
  - Sanity check for $\theta = 0$: $\hat{\mathbf{u}} = (+1, 0, 0)$, $\hat{\mathbf{y}} = (0, 1, 0)$, $\hat{\mathbf{r}} = (0, 0, +1)$ (right is `+Z`).
- Cross-product identities:
  - $\hat{\mathbf{r}} \times \hat{\mathbf{u}} = +\hat{\mathbf{y}}$
  - $\hat{\mathbf{y}} \times \hat{\mathbf{u}} = -\hat{\mathbf{r}}$
  - $\hat{\mathbf{r}} \times \hat{\mathbf{y}} = -\hat{\mathbf{u}}$

---

## 2. Standard 9-Foot Chinese 8-Ball Table Geometry

### 2.1 Primary Constants

| Parameter | Symbol | Default Value | Notes |
| :--- | :--- | :--- | :--- |
| Playing length (cushion nose to nose) | $L$ | `2.540 m` | $x \in [-1.270, +1.270]$ |
| Playing width (cushion nose to nose) | $W$ | `1.270 m` | $z \in [-0.635, +0.635]$ |
| Ball diameter / radius | $D, R$ | `0.05715 m` / `0.028575 m` | Standard 2.25 in billiard ball |
| Ball mass | $m$ | `0.170 kg` | Standard phenolic ball |
| Ball moment of inertia | $I$ | $\frac{2}{5} m R^2$ | Solid uniform sphere |
| Cushion nose height above slate | $h_c$ | `0.03629 m` | $0.635 D$, $\Delta h = h_c - R \approx 0.27 R$ |
| Corner pocket opening (min jaw gap) | $w_{\text{corner}}$ | `0.085 m` | Tournament Chinese 8-ball (~1.49 $D$) |
| Side pocket opening (min jaw gap) | $w_{\text{side}}$ | `0.087 m` | Tournament Chinese 8-ball (~1.52 $D$) |
| Corner jaw arc radius | $r_{j,\text{corner}}$ | `0.045 m` | Snooker-style smooth rounded jaw |
| Side jaw arc radius | $r_{j,\text{side}}$ | `0.040 m` | Snooker-style smooth rounded jaw |
| Head spot / Baulk line | $x_{\text{head}}$ | `-0.635 m` | $L/4$ from head rail |
| Foot spot (apex ball of rack) | $x_{\text{foot}}$ | `+0.635 m` | $L/4$ from foot rail |

### 2.2 Exact C¹-Continuous Rounded Jaw Construction

Every straight cushion terminates **exactly tangent** to its adjacent rounded jaw circles (zero seams, zero corners, exact minimum pocket widths):

#### Corner Pockets (4 corners: $(s_x L/2,\; s_z W/2)$ with $s_x, s_z \in \{-1, +1\}$)
Let $t_c$ be the tangent setback distance from the virtual rail corner along each rail:
$$t_c = \frac{w_{\text{corner}} + 2 r_{j,\text{corner}}}{\sqrt{2}} - r_{j,\text{corner}}$$
For defaults ($w_{\text{corner}} = 0.085$, $r_{j,\text{corner}} = 0.045$): $t_c \approx 0.0787437\text{ m}$.

- **Long-rail jaw circle center**: $(s_x (L/2 - t_c),\; s_z (W/2 + r_{j,\text{corner}}))$, radius $r_{j,\text{corner}}$.
  - Tangent to long rail $z = s_z W/2$ at $x = s_x (L/2 - t_c)$.
- **Short-rail jaw circle center**: $(s_x (L/2 + r_{j,\text{corner}}),\; s_z (W/2 - t_c))$, radius $r_{j,\text{corner}}$.
  - Tangent to short rail $x = s_x L/2$ at $z = s_z (W/2 - t_c)$.
- Verify gap between centers: $\sqrt{2}(t_c + r_{j,\text{corner}}) - 2 r_{j,\text{corner}} = w_{\text{corner}} = 0.085\text{ m}$ exactly!
- **Corner pocket drop circle**:
  - Center: $(s_x (L/2 + 0.030),\; s_z (W/2 + 0.030))$
  - Drop radius: $r_{\text{drop,corner}} = 0.054\text{ m}$ (ball drops when its center enters this circle — approximately `12 mm` past the narrowest pinch point, ensuring balls grazing the jaws rattle/reject realistically before dropping).

#### Side Pockets (2 side pockets: $(0,\; s_z W/2)$ with $s_z \in \{-1, +1\}$)
Let $a_s = w_{\text{side}} / 2 = 0.0435\text{ m}$, $x_{s} = a_s + r_{j,\text{side}} = 0.0835\text{ m}$.
- **Left jaw circle center**: $(-x_s,\; s_z (W/2 + r_{j,\text{side}}))$, radius $r_{j,\text{side}}$.
- **Right jaw circle center**: $(+x_s,\; s_z (W/2 + r_{j,\text{side}}))$, radius $r_{j,\text{side}}$.
  - Both circles are C¹ tangent to the long rail $z = s_z W/2$ at $x = \pm x_s$, with exact minimum gap $2 a_s = w_{\text{side}} = 0.087\text{ m}$.
- **Side pocket drop circle**:
  - Center: $(0,\; s_z (W/2 + 0.082))$
  - Drop radius: $r_{\text{drop,side}} = 0.048\text{ m}$ (drop starts at $|z| = W/2 + 0.034\text{ m}$, safely past the rail edge so balls rolling along the rail never falsely fall in, and balls passing the throat drop cleanly).

#### Straight Cushion Segments (6 total)
1. Top-Left rail (`z = -W/2`, inward normal `(0, +1)`): `x` from `-(L/2 - t_c)` to `-x_s`
2. Top-Right rail (`z = -W/2`, inward normal `(0, +1)`): `x` from `+x_s` to `+(L/2 - t_c)`
3. Bottom-Left rail (`z = +W/2`, inward normal `(0, -1)`): `x` from `-(L/2 - t_c)` to `-x_s`
4. Bottom-Right rail (`z = +W/2`, inward normal `(0, -1)`): `x` from `+x_s` to `+(L/2 - t_c)`
5. Head (Left) rail (`x = -L/2`, inward normal `(+1, 0)`): `z` from `-(W/2 - t_c)` to `+(W/2 - t_c)`
6. Foot (Right) rail (`x = +L/2`, inward normal `(-1, 0)`): `z` from `-(W/2 - t_c)` to `+(W/2 - t_c)`

Total collision primitives: **6 straight cushion segments + 12 jaw circles + 6 pocket drop circles**.

---

## 3. Default Physical Parameters (`PhysicsConfig`)

| Parameter | Symbol | Default | Description |
| :--- | :--- | :--- | :--- |
| Gravity | $g$ | `9.81 m/s²` | Standard gravity |
| Sliding friction (cloth) | $\mu_s$ | `0.20` | Ball-cloth sliding friction |
| Rolling friction (cloth) | $\mu_r$ | `0.015` | Ball-cloth rolling resistance (medium-fast tournament cloth) |
| Spinning friction (cloth) | $\mu_{\text{sp}}$ | `0.044` | Vertical sidespin decay friction |
| Ball-ball restitution | $e_{bb}$ | `0.93` | Phenolic resin ball elasticity |
| Ball-ball friction | $\mu_{bb}$ | `0.06` | Tangential friction driving CIT & SIT throw |
| Cushion base restitution | $e_c$ | `0.78` | Rubber cushion normal restitution (mild speed attenuation) |
| Cushion friction | $\mu_c$ | `0.20` | Rail tangential friction (English rebound angle change) |
| Cue effective mass | $M_{\text{cue}}$ | `0.54 kg` | ~19 oz standard cue |
| Cue tip restitution | $e_{\text{tip}}$ | `0.72` | Medium-hard leather tip |
| Cue squirt factor | $k_{\text{squirt}}$ | `0.065` | Deflection constant (~1.5°–1.8° at half-tip English) |
| Cloth nap bias | $\mu_{\text{nap}}$ | `0.0` | Optional directional nap hook (0 = isotropic; >0 = +X nap) |
| Simulation substep | $\Delta t_{\text{sub}}$ | `0.0005 s` | 2000 Hz base physics substep with exact TOI CCD |
| Sample rate | $f_{\text{sample}}$ | `120 Hz` | Keyframe capture rate in `ShotRecord` |

---

## 4. Physical Equations

### 4.1 Cue-Ball Strike (`cue_impact`)

Given `aim_yaw`, `speed` ($v_{\text{cue}}$), normalized tip offset $(a, b)$ clamped to $\sqrt{a^2 + b^2} \le 0.80$, and cue elevation $\phi = \text{elevation\_deg} \cdot \pi / 180$:

1. Contact point offsets in meters:
   $$a_m = a R, \quad b_m = b R, \quad c_m = \sqrt{\max(0, R^2 - a_m^2 - b_m^2)}$$
2. Scalar impulse magnitude (exact rigid-body + cue mass coupling):
   $$J = \frac{(1 + e_{\text{tip}})\, m\, v_{\text{cue}}}{1 + \frac{m}{M_{\text{cue}}} + \frac{5}{2 R^2}(a_m^2 + b_m^2)}$$
3. Squirt (cue-ball lateral deflection off aim line due to horizontal tip offset $a$):
   $$\theta_{\text{squirt}} = -\arctan\!\left(k_{\text{squirt}} \cdot \frac{a_m c_m}{R^2}\right)$$
   - Because $\hat{\mathbf{u}}(\theta) = (\cos\theta, 0, \sin\theta)$ rotates toward $+\hat{\mathbf{r}}$ (right) as $\theta$ increases, hitting right English ($a > 0$) gives $\theta_{\text{squirt}} < 0$, deflecting the launch direction slightly left ($-\hat{\mathbf{r}}$).
   - Launch horizontal unit vector: $\theta_{\text{launch}} = \text{aim\_yaw} + \theta_{\text{squirt}}$, $\hat{\mathbf{u}}_{\text{launch}} = (\cos\theta_{\text{launch}},\; 0,\; \sin\theta_{\text{launch}})$.
4. Initial linear velocity on slate plane:
   $$\mathbf{v}_0 = \frac{J}{m} \cos\phi \cdot \hat{\mathbf{u}}_{\text{launch}}$$
5. Initial 3D angular velocity (computed from $\boldsymbol{\omega}_0 = \frac{1}{I}(\mathbf{r}_{\text{tip}} \times \mathbf{J}_{\text{3D}})$ where $\mathbf{J}_{\text{3D}} = J(\cos\phi\,\hat{\mathbf{u}} - \sin\phi\,\hat{\mathbf{y}})$ and $\mathbf{r}_{\text{tip}} = -c_m \hat{\mathbf{u}} + a_m \hat{\mathbf{r}} + b_m \hat{\mathbf{y}}$):
   - Forward rolling spin around $-\hat{\mathbf{r}}$ (topspin/backspin):
     $$\omega_{\text{roll}} = \frac{5}{2 m R^2} J \cdot (b_m \cos\phi + c_m \sin\phi)$$
     Wait — check cue elevation on `b`! When cue is elevated by $\phi$, the tip offset $b_m$ is specified perpendicular to the cue shaft axis! In the rotated cue frame (cue axis $\hat{\mathbf{u}}_c = \cos\phi\,\hat{\mathbf{u}} - \sin\phi\,\hat{\mathbf{y}}$, cue-up $\hat{\mathbf{y}}_c = \sin\phi\,\hat{\mathbf{u}} + \cos\phi\,\hat{\mathbf{y}}$, cue-right $\hat{\mathbf{r}}$):
     $$\mathbf{r}_{\text{tip}} = -c_m \hat{\mathbf{u}}_c + a_m \hat{\mathbf{r}} + b_m \hat{\mathbf{y}}_c, \quad \mathbf{J}_{\text{3D}} = J \hat{\mathbf{u}}_c$$
     Therefore:
     $$\mathbf{r}_{\text{tip}} \times \mathbf{J}_{\text{3D}} = J \big(a_m (\hat{\mathbf{r}} \times \hat{\mathbf{u}}_c) + b_m (\hat{\mathbf{y}}_c \times \hat{\mathbf{u}}_c)\big) = J \big(a_m \hat{\mathbf{y}}_c - b_m \hat{\mathbf{r}}\big)$$
     Expanding $\hat{\mathbf{y}}_c = \sin\phi\,\hat{\mathbf{u}} + \cos\phi\,\hat{\mathbf{y}}$ gives the **exact, compact 3D formula**:
     $$\boldsymbol{\omega}_0 = \frac{5 J}{2 m R^2} \Big( (a_m \sin\phi)\,\hat{\mathbf{u}} + (a_m \cos\phi)\,\hat{\mathbf{y}} - b_m\,\hat{\mathbf{r}} \Big)$$
   - Verification checks:
     - $\phi = 0, a = 0, b = +0.4$: $\boldsymbol{\omega}_0 = -\frac{v_0}{R} \hat{\mathbf{r}}$ → exact natural pure forward roll!
     - $\phi = 0, a = 0, b < 0$: $\boldsymbol{\omega}_0$ along $+\hat{\mathbf{r}}$ → backspin (draw shot)!
     - $\phi = 0, a > 0, b = 0$: $\boldsymbol{\omega}_0$ along $+\hat{\mathbf{y}}$ → right English (CCW viewed from above)!
     - $\phi > 0, a > 0, b = 0$: adds $+\hat{\mathbf{u}}$ spin component → contact patch slips toward $-\hat{\mathbf{r}}$ → cloth friction pushes ball toward $+\hat{\mathbf{r}}$ → authentic **swerve / massé curve to the right**!
6. **Elevated-Shot Slate-Pinch Cloth Impulse ($\phi > 0$)**:
   - Driving downward into the slate generates a momentary normal reaction impulse $N_{\text{slate}} = J \sin\phi$ at the bottom contact patch $\mathbf{r}_c = (0, -R, 0)$.
   - Compute initial contact slip velocity $\mathbf{v}_{c,\text{init}} = \mathbf{v}_0 + \boldsymbol{\omega}_0 \times \mathbf{r}_c$ (in XZ plane).
   - Apply bounded Coulomb pinch friction impulse opposing $\mathbf{v}_{c,\text{init}}$:
     $$J_f = \min\!\left(\mu_s J \sin\phi,\; \frac{2}{7} m |\mathbf{v}_{c,\text{init}}|\right), \qquad \mathbf{J}_f = -J_f \frac{\mathbf{v}_{c,\text{init}}}{|\mathbf{v}_{c,\text{init}}|}$$
     $$\Delta\mathbf{v}_0 = \frac{\mathbf{J}_f}{m}, \qquad \Delta\boldsymbol{\omega}_0 = \frac{5}{2 m R^2}(\mathbf{r}_c \times \mathbf{J}_f)$$
   - At $\phi = 0°$, $\sin\phi = 0 \Rightarrow J_f = 0$ (zero effect on horizontal strokes). At steep rail-frozen angles ($\phi \approx 25°\text{–}50°$), this reproduces the authentic downward cloth bite (slight forward check, partial backspin attenuation on elevated draw shots, and immediate lateral bite on elevated English shots).

### 4.1.1 3D Cue Clearance & Automatic Minimum Elevation (`compute_cue_clearance`)

When the cue ball rests near a cushion, wooden rail, leather pocket casting, or behind an obstructing object ball, the tapered 3D cue shaft ($r_{\text{cue}}(d) = 0.0063 + 0.0099 \cdot \min(d/1.48, 1)$ over $d \in [0.005, 1.78]\text{ m}$ including pullback) cannot pass through the table or other balls.
- Given `(TableGeometry, TableState, ShotInput)`, binary-search $\phi \in [0°, 72°]$ to compute the exact minimum elevation $\phi_{\min}$ such that along the entire backward cue centerline $\mathbf{P}(d, \phi) = \mathbf{C} + a_m \hat{\mathbf{r}} + b_m \hat{\mathbf{y}}_c(\phi) - (c_m + d)\hat{\mathbf{u}}_c(\phi)$:
  1. The bottom of the tapered shaft clears the exact rail/cushion/leather-casting height profile by a `3.5 mm` margin: $P_y(d,\phi) - r_{\text{cue}}(d)/\cos\phi \ge H_{\text{table}}(P_{xz}) + 0.0035$.
  2. The 3D cue shaft clears every other non-pocketed ball $B$ on the table: $|\mathbf{P}(d,\phi) - \mathbf{p}_B| \ge R + r_{\text{cue}}(d) + 0.003$.
- The UI maintains `user_elevation_deg` independently and applies `effective_elevation_deg = max(user_elevation_deg, min_elevation_deg)` identically to the 3D cue visual, live C++ aim preview, and shot simulation.

### 4.2 Cloth Motion (3-Phase Evolution)

Contact point velocity of ball bottom $\mathbf{r}_c = (0, -R, 0)$ relative to cloth:
$$\mathbf{v}_c = (v_x + R \omega_z,\; 0,\; v_z - R \omega_x)$$

1. **Sliding** ($|\mathbf{v}_c| > \varepsilon_{\text{slide}}$, $\varepsilon_{\text{slide}} = 10^{-4}\text{ m/s}$):
   - Sliding duration to pure roll (if uninterrupted): $t_{\text{roll}} = \frac{2 |\mathbf{v}_c|}{7 \mu_s g}$.
   - If $t_{\text{roll}} \le dt$, advance by $t_{\text{roll}}$ in sliding mode, snap cleanly to pure roll ($\omega_z = -v_x/R, \omega_x = v_z/R$), then integrate remaining $dt - t_{\text{roll}}$ in rolling mode.
   - Sliding accelerations:
     $$\mathbf{a} = -\mu_s g \frac{\mathbf{v}_c}{|\mathbf{v}_c|}, \qquad \alpha_x = -\frac{5}{2 R} a_z, \qquad \alpha_z = +\frac{5}{2 R} a_x$$
   - Vertical spin decay: $\Delta \omega_y = -\text{sign}(\omega_y) \min\!\left(|\omega_y|,\; \frac{5 \mu_{\text{sp}} g}{2 R} dt\right)$.
2. **Rolling** ($|\mathbf{v}_c| \le \varepsilon_{\text{slide}}$ and $|\mathbf{v}| > \varepsilon_{\text{vel}}$, $\varepsilon_{\text{vel}} = 10^{-4}\text{ m/s}$):
   - $\mathbf{a} = -\mu_r g \frac{\mathbf{v}}{|\mathbf{v}|}$ (clamped so $\mathbf{v}$ does not reverse past zero within $dt$).
   - Enforce pure roll: $\omega_z = -v_x / R$, $\omega_x = v_z / R$.
   - Decay $\omega_y$ with $\mu_{\text{sp}}$.
3. **Spinning in Place** ($|\mathbf{v}| \le \varepsilon_{\text{vel}}$ and $|\omega_y| > \varepsilon_{\text{spin}}$, $\varepsilon_{\text{spin}} = 10^{-3}\text{ rad/s}$):
   - $\mathbf{v} = \mathbf{0}$, $\omega_x = \omega_z = 0$, decay $\omega_y$ until `Stationary`.
4. **Orientation Quaternion Integration**:
   - $\mathbf{q}(t + dt) = \text{normalize}\big(\text{Quat::from\_axis\_angle}(\hat{\boldsymbol{\omega}}, |\boldsymbol{\omega}| dt) \cdot \mathbf{q}(t)\big)$.

### 4.3 Ball-Ball Collision (Restitution + CIT/SIT Throw)

For colliding balls $A$ and $B$ with $\mathbf{n} = \frac{\mathbf{p}_B - \mathbf{p}_A}{|\mathbf{p}_B - \mathbf{p}_A|}$ in XZ plane and closing normal speed $v_n = (\mathbf{v}_A - \mathbf{v}_B) \cdot \mathbf{n} > 0$:
1. Normal impulse:
   $$J_n = \frac{1 + e_{bb}}{2} m v_n$$
2. Surface contact velocities ($\mathbf{r}_A = +R\mathbf{n}$, $\mathbf{r}_B = -R\mathbf{n}$):
   $$\mathbf{v}_{\text{rel}} = (\mathbf{v}_A + \boldsymbol{\omega}_A \times \mathbf{r}_A) - (\mathbf{v}_B + \boldsymbol{\omega}_B \times \mathbf{r}_B)$$
   $$\mathbf{v}_t = \mathbf{v}_{\text{rel}} - (\mathbf{v}_{\text{rel}} \cdot \mathbf{n})\mathbf{n}$$
3. Tangential friction impulse (horizontal + vertical components):
   $$J_t = \min\!\left(\frac{m}{7} |\mathbf{v}_t|,\; \mu_{bb} J_n\right), \qquad \mathbf{J}_t = J_t \frac{\mathbf{v}_t}{|\mathbf{v}_t|}$$
4. Apply impulses (linear horizontal velocity projected to XZ slate plane; full 3D angular impulse):
   $$\Delta \mathbf{v}_A = -\frac{J_n \mathbf{n} + \mathbf{J}_{t,xz}}{m}, \qquad \Delta \mathbf{v}_B = +\frac{J_n \mathbf{n} + \mathbf{J}_{t,xz}}{m}$$
   $$\Delta \boldsymbol{\omega}_A = \frac{5}{2 m R^2} (\mathbf{r}_A \times (-\mathbf{J}_t)), \qquad \Delta \boldsymbol{\omega}_B = \frac{5}{2 m R^2} (\mathbf{r}_B \times (+\mathbf{J}_t))$$

### 4.4 Ball-Cushion & Ball-Jaw Collision (3D Cushion Height + Spin)

For a straight cushion segment or rounded jaw circle with inward unit normal $\mathbf{n}$ (pointing from rail/jaw surface toward ball center in XZ) and horizontal tangent $\hat{\mathbf{t}} = \hat{\mathbf{y}} \times \mathbf{n}$:
1. Closing speed: $v_n = -\mathbf{v} \cdot \mathbf{n} > 0$.
2. Cushion contact angle $\sin\alpha_c = \frac{h_c - R}{R}$, $\cos\alpha_c = \sqrt{1 - \sin^2\alpha_c}$, contact offset $\mathbf{r}_c = -R \cos\alpha_c\,\mathbf{n} + R \sin\alpha_c\,\hat{\mathbf{y}}$.
3. Speed-attenuated restitution: $e_{\text{eff}} = \text{clamp}(e_c - 0.015 \cdot v_n,\; 0.55,\; e_c)$.
4. Normal impulse: $J_n = (1 + e_{\text{eff}}) m v_n$.
5. Surface tangential speed along rail: $v_t = (\mathbf{v} + \boldsymbol{\omega} \times \mathbf{r}_c) \cdot \hat{\mathbf{t}}$.
6. Tangential friction impulse along $\hat{\mathbf{t}}$:
   $$J_t = -\text{sign}(v_t) \min\!\left(\mu_c J_n,\; \frac{m}{1 + \frac{5}{2}\cos^2\alpha_c} |v_t|\right)$$
7. Apply impulse $\mathbf{J} = J_n \mathbf{n} + J_t \hat{\mathbf{t}}$:
   $$\Delta \mathbf{v} = \frac{\mathbf{J}}{m}, \qquad \Delta \boldsymbol{\omega} = \frac{5}{2 m R^2}(\mathbf{r}_c \times \mathbf{J})$$

### 4.5 Sub-Stepped Continuous Collision Detection (TOI)

Inside each substep $\Delta t_{\text{sub}} = 0.0005\text{ s}$:
1. Compute earliest Time-Of-Impact `t_toi` across all active ball-ball pairs, ball-segment pairs, and ball-jaw-circle pairs (using quadratic swept-circle tests + static overlap resolution for resting/tightly packed racks).
2. Advance all active balls by `t_toi`, resolve collision(s) (with iterative impulse relaxation if multiple balls are simultaneously touching, as in a 16-ball rack break), emit `ShotEvent`, and repeat until the substep finishes.
3. Check pocket drop circles: if ball center enters a pocket drop circle, transition ball to `Pocketed`, emit `BallPocketed` event (recording pocket index `0..5`), and freeze ball below slate.
4. Stop simulation when all non-pocketed balls are `Stationary` (or safety cap `t_max = 30.0 s`).

---

## 5. Mandatory Automated Physics Test Criteria (`core/tests/test_physics.cpp`)

Every physics build must pass these quantitative checks:
1. **Geometry Watertightness**: Exact C¹ tangency between all 6 straight rails and 12 jaw arcs; exact corner opening = `85.0 mm ± 0.05 mm`; exact side opening = `87.0 mm ± 0.05 mm`.
2. **Pure Roll Sweet Spot**: Striking at `tip_y = +0.40, tip_x = 0, elevation = 0°` produces immediate pure rolling (`|v_c| < 1e-3 m/s`).
3. **Draw Shot (Backspin / 低杆)**: Striking straight into a stationary object ball with `tip_y = -0.60` causes the cue ball to reverse backward past the contact point (`Δx < -0.15 m`).
4. **Follow Shot (Topspin / 高杆)**: Striking straight into a stationary object ball with `tip_y = +0.60` causes the cue ball to follow forward past the contact point (`Δx > +0.25 m`).
5. **Squirt & Swerve (让点与扎杆弧线)**:
   - Level cue (`elevation = 0°`) with right English (`tip_x = +0.50`) deflects initially slightly left (`v_z < 0` when aiming `+X`).
   - Elevated cue (`elevation = 35°`) with right English (`tip_x = +0.50`) curves noticeably to the right (`z_final > +0.03 m`).
6. **Spin-Induced Throw (SIT / 齿轮效应)**: Straight-in shot with right English (`tip_x = +0.60`) throws the object ball measurably to the left (`z_obj < 0`) and imparts opposite (left) spin (`ω_y_obj < 0`).
7. **Cut-Induced Throw (CIT)**: 30° cut shot with zero sidespin throws the object ball slightly away from the frictionless center-to-center line (`0.5° < Δθ < 5.0°`).
8. **Cushion English Rebound (吃库变线)**: Shooting perpendicularly into the top rail (`z = -W/2`) with right English rebounds significantly toward `+X` (`angle > 10°`), symmetric for left English.
9. **Chinese 8-Ball Pocket Acceptance vs Jaw Rejection (进袋与响袋吐球)**:
   - Center-aimed shot into corner pocket drops cleanly (`Pocketed`).
   - Off-center grazing shot hitting the rounded jaw edge rattles/rejects back onto the table (stays unpocketed, emits `BallJaw` event).
10. **16-Ball Break Stability**: Full Chinese 8-ball rack break at `10.0 m/s` completes cleanly with zero NaNs, zero balls escaping table bounds, zero inter-ball overlaps at rest, and deterministic bit-identical replay on two runs.
