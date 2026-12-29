# Rigging & Animation Pipeline (`references/animate.md`)

Standardizes humanoid/creature rigging, mocap clip cleanup, procedural `bpy` animation, Godot 4.8 `SkeletonProfileHumanoid` retargeting, `SpringBoneSimulator3D` / `LookAtModifier3D` secondary motion, and Dual Cycles + Godot MCP visual QA.

*(Shared coordinate, uniform-scale, and Swarm serialization rules live in `../SKILL.md`.)*

---

## Track Decision (Ask 1 Tight Round)
Confirm track + specs with defaults before rigging/scripting:
1. **Track**: `Track A (Humanoid/Creature Character)` vs `Track B (Mechanical/Prop/Creature via Blender bpy)`.
2. **Execution Tier**: `Solo` (1–2 clips) vs `Swarm` (Hero rig or `>= 4` clip pack).
3. **Clip List & Timing**: e.g. `idle` (loop), `walk` (loop, in-place), `run` (loop, in-place), `attack` (one-shot), `hit_react` (one-shot).
4. **Root Motion**: `In-Place` (Godot `CharacterBody3D` drives velocity — default) vs `Root Motion` (extracted to ground `Root` bone `Y=0`).
5. **Target Auto-Rigger (Track A)**:
   - `AccuRIG`: Fast default for clean A-pose humanoids (`bella_hero` style).
   - `UniRig / SkinTokens`: Preferred for non-humanoids, creatures, quadrupeds, or asymmetric AI topologies where AccuRIG markers fail.
   - `Mixamo`: Clean T-pose humanoids + standard mocap library clips.

---

## Track A: Humanoid / Creature Rigging & Mocap Pipeline

### 1. Pre-Rig Mesh Gate (Fixes Auto-Rig Slop)
Before rigging or uploading meshes to UniRig, AccuRIG, or Mixamo:
- **Tri-Count Budget Split**:
  - **Standard NPCs / Combatants**: `6,000–15,000` tris.
  - **Hero Humans (multi-slot Head/Eyes/HairCards/Outfit)**: `35,000–60,000` tris (matching `references/models.md`; keep hair cards and facial cavities cleanly separated before skin weight transfer).
- Remove doubles (`dist <= 0.0005`), recalculate outward normals, max-4 bone influences per vertex.
- Orientation: facing **`+Y` in Blender (`-Z` forward in Godot)** via `export_yup=True` (raw AI/Mixamo meshes facing `-Y` export to `+Z` unless rotated `180°` around Z before export), feet resting cleanly at **`Z = 0` (`Y = 0` in Godot)**, **uniform scale `1.0`** (applied via `Ctrl+A`).
- **De-fuse limbs**: Thighs, armpits, and fingers MUST have clearance gaps. If fingers are fused into mittens, map as 1-joint mitten or separate digits in Blender first.
- **Detach rigid gear**: Holsters, pouches, helmets, and weapons belong on `BoneAttachment3D` in Godot — remove from skinned body mesh to avoid rubbery bending.

### 2. Auto-Rigging & Clip Capture
- **A-Pose Humanoid**: **AccuRIG** -> set shoulder/wrist/elbow/hip/knee/ankle markers -> export base FBX (`With Skin`, T-pose rest or A-pose preserved).
- **Non-Humanoid / Creature / Weird Topology**: **UniRig / SkinTokens** -> predict skeleton hierarchy -> inspect bone placement in Blender before committing skin weights -> export `.glb`/`.fbx`.
- **T-Pose Humanoid**: **Mixamo** (`mixamo.com`).
  - Base character: `With Skin`.
  - Animation clips: `Without Skin`, `60 fps`, `Keyframe Reduction: Uniform`.
  - **CRITICAL**: Check **`In Place`** on `walk` / `run` / `strafe` clips (unless explicitly using root-motion extraction) to prevent rubber-band snapping on loop reset.

### 3. Headless Blender Cleanup -> Single `AnimationLibrary` `.glb`
Never export the full character mesh 10 times for 10 clips. Combine all animations onto ONE rig using `tools/blender/common/armature.py` + `tools/blender/common/exporter.py`:
1. Import base rigged `.fbx`/`.glb` once (`Ctrl+A` -> apply Rotation & Scale to guarantee uniform `1.0`).
2. Import each animation `.fbx`, retarget/copy `Action` to base armature, delete temporary duplicate armatures.
3. **Loop Seam Trim (Anti-Hitch Rule)**: For cyclic clips (`idle`, `walk`, `run`), `frame_end = original_end - 1` because frame `0` and frame `N` are identical poses (keeping both causes a 2-frame stutter every loop!).
4. Push each cleaned action to an NLA track via `push_action_to_nla(arm_obj, action, track_name=clip_name)`.
5. Export one `.glb` via `export_godot_glb(filepath, export_animations=True)`.

### 4. Godot 4.8 `SkeletonProfileHumanoid` Retargeting
1. Double-click `.glb` in Godot FileSystem -> **Import** dock.
2. Select `Skeleton3D` -> **Retarget** -> assign shared `BoneMap` resource (`SkeletonProfileHumanoid`) and save it as `.tres` so future packs reuse the same map.
3. Verify all primary bones map green; check `Fix Silhouette` if A-pose -> T-pose shoulder offsets twist.
4. Set `Loop Mode = Linear` on cyclic tracks (`idle`, `walk`, `run`), keep `None` on one-shots (`jump`, `attack`, `death`).
5. **Reimport** -> extract animations into a shared `AnimationLibrary` `.res` for modular player/enemy scenes.

### 5. Godot 4.8 Secondary Motion (`SpringBoneSimulator3D` + `LookAtModifier3D`)
> **HARD PREREQUISITE — UNIFORM `1.0` SCALE**: Both `SpringBoneSimulator3D` and `LookAtModifier3D` require exact uniform scale `(1.0, 1.0, 1.0)` on the `Skeleton3D` and parent rig. Never scale characters via root `Node3D.scale` to fix height — re-export at target meters from Blender.

- **`SpringBoneSimulator3D` (Hair Tails, Coat Hems, Straps, Chains)**:
  - Add as a child of `Skeleton3D` (processed after `AnimationTree` evaluation).
  - Configure chain root/end bones with conservative `stiffness`, `drag`, and `gravity` tuned to prevent jitter at 60 FPS.
  - Attach `SpringBoneCollisionCapsule3D` / `SpringBoneCollisionSphere3D` colliders to head, chest, and thighs so hair/coats never clip through the body.
  - Gate distant NPCs by disabling `active = false` outside `VisibleOnScreenNotifier3D` or distance threshold.
- **`LookAtModifier3D` (Head / Neck / Eye Gaze Tracking)**:
  - Add as a child of `Skeleton3D` targeting the `Head` / `Neck` (and optional `LeftEye` / `RightEye`) bones.
  - Use **`-Z` forward / `+Y` up** primary/secondary axes matching the BellaSDK rig invariant.
  - Clamp yaw/pitch angle limits (`use_angle_limitation = true`) and smooth `duration` (`0.15–0.30 s`) so NPCs never snap their necks backwards.

---

## Track B: Mechanical / Creature / Interactive Props (`bpy`)

Use the headless Blender pipeline instead of manual keyframes when building doors, valves, turrets, pistons, or custom rigs:
```bash
python3 tools/blender/run.py <generator_script>
```
Reuse `tools/blender/common/armature.py` (`create_armature`, `add_bone`, `parent_mesh_to_armature`, `create_action`, `push_action_to_nla`) and `tools/blender/common/exporter.py` (`export_godot_glb`).

### Motion Anti-Slop Checklist (For `bpy` Keyframes & Critic Review)
- **No linear robotic arcs**: Use `BEZIER` interpolation with ease-in/ease-out; reserve `LINEAR` only for continuous spinning motors/fans.
- **Anticipation & Follow-Through**: Heavy doors, valves, levers, and melee swings need `2–4` frames windup and `5–10%` settle overshoot at stops.
- **Weight Shift & Overlap**: On bipeds/creatures, hips lead chest by `2–3` frames, arms counter-rotate shoulders, head stabilizes gaze.
- **Foot Lock**: Planted foot world position stays flat on floor `Y = 0` throughout stance phase (zero ice-skating).

---

## Dual Visual Motion QA Gate (MANDATORY)

### Gate A — Offline Cycles 5-Frame Motion Strip (`render_qa_sheet.py anim`)
Before importing `.glb` into Godot, render a 5-frame (`0%, 25%, 50%, 75%, 100%`) contact strip for each key clip and verify with `read_file`:
```bash
/snap/bin/blender --background --python tools/blender/render_qa_sheet.py -- \
  anim --input assets/models/<slug>/<slug>.glb \
  --action <clip_name> \
  --output /tmp/<slug>_<clip_name>_qa.png
```
**Reject and fix** if limbs clip through torso/floor, knees/elbows invert, rest pose explodes, or loop start/end poses visibly jump. Delete `/tmp/<slug>_<clip_name>_qa.png` after PASS.

### Gate B — In-Engine Godot 4.8 MCP Animation Gate (MANDATORY)
- Run `godot --headless --import --quit` (exit `0`).
- Open `res://tools/lookdev/lookdev_stage.tscn` via Godot Antigravity MCP, mount the rigged scene under `AssetMount`, and scrub/play each key clip via `godot_editor_animation` + `godot_editor_screenshot`.
- Verify in-engine: retargeted `SkeletonProfileHumanoid` proportions match rest pose, loop transitions show zero 2-frame hitch, feet stay planted on `Y = 0`, `SpringBoneSimulator3D` chains settle without explosion/clipping, and `LookAtModifier3D` respects angle limits.

---

## Prompt Templates (Motion Specs & Video-to-Mocap Reference)

### Template A: `bpy` Procedural / Keyframe Action Prompt
```text
Animate [RIG/PROP NAME] in Blender 5.3 using tools/blender/common/armature.py + exporter.py at 60 FPS:
- Clips: [clip_name: frames, loop=true/false]
- Mechanics: [e.g. heavy iron lever pulls down 45 deg over 14 frames with 3-frame resistance anticipation, snaps past latch, rebounds 4 deg and settles over 8 frames]
- Axis & Pivot: [hinge axis, bottom-center origin, +Y up / -Z forward in Godot, uniform scale 1.0]
- Interpolation: Bezier ease-in/out on impacts, trim duplicate loop end frame (N-1), push all actions to NLA strips, export single GLB.
```

### Template B: AI Video Reference Prompt (For Video-to-Mocap / Pose Reference)
```text
Full-body motion study of a single [CHARACTER/SOLDIER] performing [EXACT ACTION, e.g. cautious crouched tactical walk holding heavy rifle], locked static tripod camera at chest height, clean three-quarter front view showing full body from head to boots with generous floor margin, flat studio gray background, steady uniform tempo, zero camera pan, zero zoom, zero cuts, crisp silhouette with clear foot contacts on flat ground.
```

---

## 60 FPS Godot `AnimationTree` Rules
- Drive transitions via `AnimationTree` (`AnimationNodeStateMachine` + `BlendSpace1D`/`2D` with `0.10–0.18s` crossfade) — never manually swap animations in `_process()`.
- Gate distant `AnimationTree` and `SpringBoneSimulator3D` evaluation via `VisibleOnScreenNotifier3D` or `distance_squared_to()` checks.
- Trigger footsteps, mechanical clunks, and hitboxes via **Call Method Tracks** inside the clip -> route audio through `AudioPool.play_sfx_3d()`.
