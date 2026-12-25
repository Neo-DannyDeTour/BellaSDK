import numpy as np
import pytest
from synth import stand, walk

from video2mocap.process.footlock import FootLockConfig, Leg, lock_feet, place_on_ground
from video2mocap.rigs import TEST_HUMANOID_PROFILE


def test_place_on_ground_returns_sole_offset_and_shifts_motion():
    m = stand(seconds=1.0)
    m.root_pos[:, 1] += 0.25
    contacts = {"LeftToeBase": np.ones(m.num_frames, dtype=bool)}
    sole_offset = 0.06

    grounded, ground_height = place_on_ground(m, ["LeftToeBase"], contacts, sole_offset=sole_offset)

    assert ground_height == pytest.approx(sole_offset)
    gpos, _ = grounded.fk()
    toe_y = gpos[:, grounded.skeleton.index("LeftToeBase"), 1]
    assert np.median(toe_y) == pytest.approx(sole_offset, abs=1e-6)
    assert grounded.meta["history"][-1]["op"] == "place_on_ground"


def test_place_on_ground_empty_contacts_preserves_sole_offset():
    m = stand(seconds=1.0)
    contacts = {"LeftToeBase": np.zeros(m.num_frames, dtype=bool)}

    grounded, ground_height = place_on_ground(m, ["LeftToeBase"], contacts, sole_offset=0.04)

    assert ground_height == pytest.approx(0.04)
    assert np.allclose(grounded.root_pos, m.root_pos)


def test_lock_feet_preserves_nonzero_sole_offset():
    m = stand(seconds=1.5)
    m.root_pos[:, 0] += np.linspace(0.0, 0.06, m.num_frames)
    contacts = {
        "LeftToeBase": np.ones(m.num_frames, dtype=bool),
        "RightToeBase": np.ones(m.num_frames, dtype=bool),
    }
    sole_offset = 0.05

    grounded, ground_height = place_on_ground(
        m, TEST_HUMANOID_PROFILE.contact_joints, contacts, sole_offset=sole_offset
    )
    assert ground_height == pytest.approx(sole_offset)

    locked = lock_feet(grounded, TEST_HUMANOID_PROFILE.legs, contacts, ground_height=ground_height)
    gpos, _ = locked.fk()
    left_y = gpos[:, locked.skeleton.index("LeftToeBase"), 1]
    right_y = gpos[:, locked.skeleton.index("RightToeBase"), 1]
    assert np.allclose(left_y, sole_offset, atol=5e-3)
    assert np.allclose(right_y, sole_offset, atol=5e-3)


@pytest.mark.parametrize("anchor_mode", ["first_third", "mean", "first"])
def test_lock_feet_anchor_modes_and_snap_disabled(anchor_mode):
    m = walk(seconds=2.0)
    T = m.num_frames
    mask = np.zeros(T, dtype=bool)
    mask[2:14] = True
    contacts = {"LeftToeBase": mask}
    leg = Leg("LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase")

    cfg = FootLockConfig(blend_frames=3, anchor=anchor_mode, snap_to_ground=False)
    locked = lock_feet(m, [leg], contacts, cfg=cfg, ground_height=0.0)

    assert locked.contacts["LeftToeBase"].sum() == 12
    assert locked.meta["history"][-1]["op"] == "foot_lock"
    gpos, _ = locked.fk()
    toe_pos = gpos[2:14, locked.skeleton.index("LeftToeBase")]
    # During the locked stance run, toe stays tightly pinned to the anchor
    assert np.linalg.norm(toe_pos - toe_pos[0], axis=-1).max() < 5e-3


def test_lock_feet_ankle_only_and_missing_contact_key():
    m = walk(seconds=1.0)
    mask = np.zeros(m.num_frames, dtype=bool)
    mask[2:12] = True
    leg_ankle = Leg("LeftUpLeg", "LeftLeg", "LeftFoot", toe=None)
    leg_missing = Leg("RightUpLeg", "RightLeg", "RightFoot", toe="RightToeBase")

    locked = lock_feet(m, [leg_ankle, leg_missing], {"LeftFoot": mask}, ground_height=0.09)
    gpos, _ = locked.fk()
    assert np.allclose(gpos[2:12, locked.skeleton.index("LeftFoot"), 1], 0.09, atol=5e-3)
