import http.client
import json
import sys
import types

import pytest

from video2mocap.scan import catastro


class _FakeResp:
    def __init__(self, data: bytes):
        self._data = data

    def read(self) -> bytes:
        return self._data

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        return False


def test_get_retries_and_succeeds(monkeypatch):
    attempts = {"n": 0}
    sleeps = []

    def fake_urlopen(_req, timeout=60):
        attempts["n"] += 1
        if attempts["n"] < 2:
            raise OSError("temporary failure")
        return _FakeResp(b"ok-payload")

    monkeypatch.setattr(catastro.urllib.request, "urlopen", fake_urlopen)
    monkeypatch.setattr(catastro.time, "sleep", lambda s: sleeps.append(s))

    assert catastro._get("https://example.test", tries=3) == b"ok-payload"
    assert attempts["n"] == 2
    assert sleeps == [5]


def test_get_raises_after_exhausting_tries(monkeypatch):
    monkeypatch.setattr(catastro.urllib.request, "urlopen", lambda *_a, **_kw: (_ for _ in ()).throw(OSError("down")))
    monkeypatch.setattr(catastro.time, "sleep", lambda _s: None)

    with pytest.raises(OSError, match="down"):
        catastro._get("https://example.test", tries=2)


def _install_fake_geo_modules(monkeypatch):
    class FakePoint:
        def __init__(self, x: float, y: float):
            self.x = x
            self.y = y

    class FakePolygon:
        def __init__(self, coords):
            self.coords = list(coords)
            xs = [c[0] for c in self.coords]
            ys = [c[1] for c in self.coords]
            self.bounds = (min(xs), min(ys), max(xs), max(ys))
            self.is_valid = True
            self.area = (self.bounds[2] - self.bounds[0]) * (self.bounds[3] - self.bounds[1])

        def buffer(self, _d):
            return self

        def representative_point(self):
            return FakePoint((self.bounds[0] + self.bounds[2]) / 2.0, (self.bounds[1] + self.bounds[3]) / 2.0)

        def contains(self, pt):
            x0, y0, x1, y1 = self.bounds
            return x0 <= pt.x <= x1 and y0 <= pt.y <= y1

    shapely_mod = types.ModuleType("shapely")
    geom_mod = types.ModuleType("shapely.geometry")
    geom_mod.Polygon = FakePolygon
    geom_mod.shape = lambda g: FakePolygon(g["coordinates"][0])
    ops_mod = types.ModuleType("shapely.ops")
    ops_mod.transform = lambda fn, poly: FakePolygon([fn(x, y) for x, y in poly.coords])

    pyproj_mod = types.ModuleType("pyproj")

    class FakeTransformer:
        @staticmethod
        def from_crs(_src, _dst, always_xy=True):
            return FakeTransformer()

        def transform(self, x, y):
            return (x * 100.0, y * 100.0)

    pyproj_mod.Transformer = FakeTransformer

    monkeypatch.setitem(sys.modules, "shapely", shapely_mod)
    monkeypatch.setitem(sys.modules, "shapely.geometry", geom_mod)
    monkeypatch.setitem(sys.modules, "shapely.ops", ops_mod)
    monkeypatch.setitem(sys.modules, "pyproj", pyproj_mod)
    return FakePolygon


def test_area_polygon_utm_and_parcels_in(monkeypatch, tmp_path):
    FakePolygon = _install_fake_geo_modules(monkeypatch)

    geojson = {
        "type": "FeatureCollection",
        "features": [
            {
                "properties": {"NOM": "Other"},
                "geometry": {"type": "Polygon", "coordinates": [[[0, 0], [1, 0], [1, 1], [0, 1]]]},
            },
            {
                "properties": {"NOM": "el Raval"},
                "geometry": {"type": "Polygon", "coordinates": [[[0, 0], [2, 0], [2, 2], [0, 2]]]},
            },
        ],
    }
    gj_path = tmp_path / "barris.geojson"
    gj_path.write_text(json.dumps(geojson), encoding="utf-8")

    poly = catastro.area_polygon_utm(gj_path, "el Raval")
    assert poly.bounds == (0.0, 0.0, 200.0, 200.0)

    gml = (
        "<wfs>"
        "<cp:CadastralParcel id='1'>"
        "<cp:nationalCadastralReference>RC_B</cp:nationalCadastralReference>"
        "<gml:posList>10 10 30 10 30 30 10 30</gml:posList>"
        "<cp:areaValue>400.0</cp:areaValue>"
        "</cp:CadastralParcel>"
        "<cp:CadastralParcel id='2'>"
        "<cp:nationalCadastralReference>RC_A</cp:nationalCadastralReference>"
        "<gml:posList>50 50 70 50 70 70 50 70</gml:posList>"
        "</cp:CadastralParcel>"
        "<cp:CadastralParcel id='3'>"
        "<cp:nationalCadastralReference>RC_OUT</cp:nationalCadastralReference>"
        "<gml:posList>500 500 520 500 520 520 500 520</gml:posList>"
        "</cp:CadastralParcel>"
        "</wfs>"
    ).encode("iso-8859-1")

    monkeypatch.setattr(catastro, "_get", lambda _url: gml)
    monkeypatch.setattr(catastro.time, "sleep", lambda _s: None)

    parcels = catastro.parcels_in(FakePolygon([(0, 0), (200, 0), (200, 200), (0, 200)]), tile_m=250.0, delay_s=0.0)
    assert [p["rc"] for p in parcels] == ["RC_A", "RC_B"]
    assert parcels[0]["area_m2"] == 400.0
    assert parcels[1]["area_m2"] == 400.0


def test_fetch_photos_handles_ok_no_photo_error_and_resume(monkeypatch, tmp_path):
    monkeypatch.setattr(catastro.time, "sleep", lambda _s: None)
    valid_jpg = b"\xff\xd8\xff" + b"\x00" * 9000

    responses = {
        "RC1": valid_jpg,
        "RC2": b"<html>no photo</html>",
        "RC3": http.client.HTTPException("503"),
    }
    requested = []

    def fake_get(url):
        rc = url.split("ReferenciaCatastral=")[-1]
        requested.append(rc)
        val = responses[rc]
        if isinstance(val, Exception):
            raise val
        return val

    monkeypatch.setattr(catastro, "_get", fake_get)

    parcels = [{"rc": "RC1"}, {"rc": "RC2"}, {"rc": "RC3"}]
    logs = []
    idx = catastro.fetch_photos(parcels, tmp_path, delay_s=0.0, log=logs.append)

    assert idx["RC1"]["status"] == "ok"
    assert (tmp_path / "RC1.jpg").read_bytes() == valid_jpg
    assert idx["RC2"]["status"] == "no_photo"
    assert not (tmp_path / "RC2.jpg").exists()
    assert idx["RC3"]["status"] == "error"
    assert logs

    # Second run skips ok and no_photo, retries only error (RC3)
    requested.clear()
    responses["RC3"] = valid_jpg
    idx2 = catastro.fetch_photos(parcels, tmp_path, delay_s=0.0, log=logs.append)
    assert requested == ["RC3"]
    assert idx2["RC3"]["status"] == "ok"
