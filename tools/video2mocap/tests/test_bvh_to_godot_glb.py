import runpy
import sys
import types
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parents[1] / "scripts" / "blender" / "bvh_to_godot_glb.py"


class _FakeBone:
    def __init__(self, name: str):
        self.name = name


class _FakeBones(list):
    def __contains__(self, item):
        if isinstance(item, str):
            return any(b.name == item for b in self)
        return super().__contains__(item)

    def __getitem__(self, key):
        if isinstance(key, str):
            for b in self:
                if b.name == key:
                    return b
            raise KeyError(key)
        return super().__getitem__(key)


class _FakeStrip:
    def __init__(self, name: str, start: int, action):
        self.name = name
        self.start = start
        self.action = action


class _FakeStrips(list):
    def new(self, name: str, start: int, action):
        s = _FakeStrip(name, start, action)
        self.append(s)
        return s


class _FakeNlaTrack:
    def __init__(self):
        self.name = ""
        self.strips = _FakeStrips()


class _FakeNlaTracks(list):
    def new(self):
        t = _FakeNlaTrack()
        self.append(t)
        return t


def _run_script(monkeypatch, bone_names: list[str], extra_args: list[str]):
    bones = _FakeBones(_FakeBone(n) for n in bone_names)
    action = types.SimpleNamespace(name="orig_act", frame_range=(1.0, 25.0))
    nla_tracks = _FakeNlaTracks()
    selected = []
    armature = types.SimpleNamespace(
        name="Armature",
        type="ARMATURE",
        data=types.SimpleNamespace(bones=bones),
        animation_data=types.SimpleNamespace(action=action, nla_tracks=nla_tracks),
        select_set=lambda v: selected.append(v),
    )

    scene = types.SimpleNamespace(
        unit_settings=types.SimpleNamespace(system="", scale_length=0.0),
        render=types.SimpleNamespace(fps=30),
        frame_start=0,
        frame_end=0,
        objects=[armature],
    )
    view_layer = types.SimpleNamespace(objects=types.SimpleNamespace(active=None))

    export_calls = []
    import_calls = []

    bpy_mod = types.ModuleType("bpy")
    bpy_mod.context = types.SimpleNamespace(scene=scene, view_layer=view_layer)
    bpy_mod.ops = types.SimpleNamespace(
        wm=types.SimpleNamespace(read_factory_settings=lambda **kw: None),
        import_anim=types.SimpleNamespace(bvh=lambda **kw: import_calls.append(kw)),
        object=types.SimpleNamespace(select_all=lambda **kw: None),
        export_scene=types.SimpleNamespace(gltf=lambda **kw: export_calls.append(kw)),
    )

    monkeypatch.setitem(sys.modules, "bpy", bpy_mod)
    monkeypatch.setattr(sys, "argv", ["blender", "--", "in.bvh", "out.glb", *extra_args])

    runpy.run_path(str(SCRIPT_PATH), run_name="__main__")
    return {
        "bones": [b.name for b in bones],
        "armature": armature,
        "scene": scene,
        "nla_tracks": nla_tracks,
        "import_calls": import_calls,
        "export_calls": export_calls,
    }


def test_bvh_to_godot_glb_skips_remap_without_flag(monkeypatch):
    original_bones = ["Pelvis", "LeftUpLeg", "LeftLeg", "LeftToeBase", "LeftArm", "LeftForeArm"]
    res = _run_script(monkeypatch, original_bones, [])

    assert res["bones"] == original_bones
    assert res["armature"].name == "GeneralSkeleton"
    assert res["scene"].frame_start == 1 and res["scene"].frame_end == 25
    assert len(res["nla_tracks"]) == 1
    assert res["export_calls"][0]["filepath"] == "out.glb"
    assert res["export_calls"][0]["export_format"] == "GLB"


def test_bvh_to_godot_glb_remaps_humanoid_with_flag_and_sets_fps(monkeypatch):
    original_bones = ["Pelvis", "LeftUpLeg", "LeftLeg", "LeftToeBase", "LeftArm", "LeftForeArm"]
    res = _run_script(monkeypatch, original_bones, ["--remap-godot", "--fps", "60"])

    assert res["bones"] == ["Hips", "LeftUpperLeg", "LeftLowerLeg", "LeftToes", "LeftUpperArm", "LeftLowerArm"]
    assert res["scene"].render.fps == 60


def test_bvh_to_godot_glb_remaps_soma_bones_with_flag(monkeypatch):
    soma_bones = ["Pelvis", "LeftLeg", "LeftShin", "RightLeg", "RightShin"]
    res = _run_script(monkeypatch, soma_bones, ["--remap-godot"])

    assert res["bones"] == ["Hips", "LeftUpperLeg", "LeftLowerLeg", "RightUpperLeg", "RightLowerLeg"]
