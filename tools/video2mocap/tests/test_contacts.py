import numpy as np
import pytest
from synth import stand, walk

from video2mocap.process.contacts import (
    ContactConfig,
    clean_mask,
    contact_runs,
    detect_contacts,
    estimate_ground_height,
    rolling_ground,
)


def test_estimate_and_rolling_ground():
    h = np.linspace(0.0, 1.0, 100)
    assert estimate_ground_height(h, percentile=5.0) == pytest.approx(np.percentile(h, 5.0))

    # Window >= T returns constant array
    g_full = rolling_ground(h, window=200, percentile=10.0)
    assert g_full.shape == h.shape
    assert np.allclose(g_full, np.percentile(h, 10.0))

    # Window < T tracks a rising slope smoothly
    g_roll = rolling_ground(h, window=20, percentile=10.0)
    assert g_roll.shape == h.shape
    assert g_roll[-1] > g_roll[0]


def test_clean_mask_and_contact_runs():
    # Interior gap of 2 is filled, leading/trailing False preserved, short run of 2 dropped
    raw = np.array([False, True, True, True, True, False, False, True, True, True, False, False, False, True, True])
    cleaned = clean_mask(raw, min_len=4, max_gap=2)
    assert contact_runs(cleaned) == [(1, 10)]


def test_detect_contacts_standing_and_walking():
    s = stand(seconds=1.5)
    c_stand = detect_contacts(s, ["LeftToeBase", "RightToeBase"])
    assert c_stand["LeftToeBase"].all() and c_stand["RightToeBase"].all()

    w = walk(seconds=3.0)
    c_walk = detect_contacts(w, ["LeftToeBase", "RightToeBase"])
    assert 0.2 < c_walk["LeftToeBase"].mean() < 0.8
    assert 0.2 < c_walk["RightToeBase"].mean() < 0.8


@pytest.mark.parametrize("speed_enter", [0.0, -0.1])
def test_detect_contacts_zero_or_negative_speed_enter_mps(speed_enter):
    w = walk(seconds=2.0)
    cfg = ContactConfig(speed_enter_mps=speed_enter, speed_exit_mps=0.45)
    contacts = detect_contacts(w, ["LeftToeBase"], cfg=cfg)
    assert contacts["LeftToeBase"].dtype == bool
    assert contacts["LeftToeBase"].shape == (w.num_frames,)


def test_detect_contacts_merges_estimator_contacts():
    s = stand(seconds=1.0)
    # Give high speed thresholds impossible to trigger geometrically, then supply estimator contacts
    est = np.zeros(s.num_frames, dtype=bool)
    est[5:20] = True
    s.contacts = {"LeftToeBase": est}
    cfg = ContactConfig(height_enter_m=-1.0, height_exit_m=0.1, use_estimator_contacts=True, min_contact_frames=4)
    contacts = detect_contacts(s, ["LeftToeBase"], cfg=cfg)
    assert np.array_equal(contacts["LeftToeBase"], est)
