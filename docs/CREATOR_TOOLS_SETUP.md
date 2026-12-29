# BellaSDK Creator Tools Setup Guide

This guide explains how to set up and run BellaSDK's Python, headless Blender, SFX, motion-capture, and release-packaging workflows on a clean clone without manual path edits.

## 1. Create a Python Virtual Environment

Use Python 3.11+ from the repository root:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
```

On Windows (PowerShell):

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
```

## 2. Requirements Files Overview

BellaSDK splits Python dependencies into tiers so fast CI lint/docs jobs stay lightweight while asset-creation and AI workflows remain reproducible:

| Requirements File | Purpose | Key Packages |
| --- | --- | --- |
| `requirements.txt` | Root CI/dev entrypoint (`-r requirements-lint.txt` + `-r requirements-docs.txt`) | `gdtoolkit`, `mkdocs`, `mkdocs-material` |
| `requirements-lint.txt` | GDScript formatting & linting (`gdformat`, `gdlint`) | `gdtoolkit==4.5.0` |
| `requirements-docs.txt` | Static API documentation builds | `mkdocs==1.6.1`, `mkdocs-material==9.8.2` |
| `tools/requirements-core.txt` | Blender prop/texture generators, decal scripts, VFX flipbooks, mesh tools | `pillow`, `numpy`, `scipy`, `requests`, `python-dotenv`, `trimesh` |
| `tools/requirements-ai.txt` | Optional AI audio via TangoFlux (`tools/generate_sfx.py`), video-to-BVH (`tools/scripts/video_to_bvh.py`), and Colab utilities (includes `-r requirements-core.txt`) | `torch`, `torchaudio`, `tangoflux`, `diffusers`, `mediapipe`, `opencv-python`, `rembg`, `huggingface_hub` |
| `tools/video2mocap/pyproject.toml` | Standalone `video2mocap` package (managed separately) | `pip install -e ".[dev,video]"` inside `tools/video2mocap/` |

Install the tier you need:

```bash
# GDScript lint + MkDocs only
pip install -r requirements.txt

# Core creator tools (Blender prop textures, decals, VFX, trimesh)
pip install -r tools/requirements-core.txt

# Full creator + AI/ML tools (SFX generation, video_to_bvh, rembg)
pip install -r tools/requirements-ai.txt
```

## 3. Environment Variables

All creator tools resolve the repository root automatically via `tools/blender/common/paths.py` without hardcoded author paths. Optional overrides are available through environment variables:

| Variable | Default | Description |
| --- | --- | --- |
| `BELLASDK_ROOT` | Auto-detected repo root | Overrides the resolved BellaSDK repository root for outputs and asset lookups. |
| `BELLASDK_REFS_DIR` | *(unset)* | Optional local directory containing private reference photos. Generators fall back to procedural synthesis when unset. |
| `EXPORT_DIR` | *(unset; pass positional `<export-dir>` or set `EXPORT_DIR`)* | Directory containing `BellaSDK_Linux/` and `BellaSDK_Windows/` for `tools/scripts/publish_release.sh` (for example `./build`). |
| `BLENDER_BIN` | Auto-detected `blender` | Explicit path to the headless Blender executable used by `tools/blender/run.py`. |
| `BELLASDK_SIGNAGE_RAW_DIR` | `<repo_root>/assets/decals/signage/raw` | Input directory for raw signage renders in `tools/scripts/process_signage_decals.py`. |

## 4. Running Headless Blender Generators

Use `tools/blender/run.py` to execute prop, prefab, and VFX scripts in headless Blender background mode:

```bash
# List built-in generators under tools/blender/generators/
python3 tools/blender/run.py --list

# Run a generator by name
python3 tools/blender/run.py generate_energy_cell_and_wall_generator

# Run any prop or VFX script by path
python3 tools/blender/run.py tools/blender/props/concrete_ribbed_planter.py
python3 tools/blender/run.py tools/blender/props/build_rail_winch_kit.py
python3 tools/blender/run.py tools/blender/generate_ceiling_dust_flipbook.py
```

### Custom Output Directories (`--output-dir`)

Generators that write outside `assets/models/<slug>` or export multi-asset kits accept an optional `--output-dir` flag (forwarded automatically after `--` by `tools/blender/run.py`):

```bash
python3 tools/blender/run.py tools/blender/props/build_rail_winch_kit.py --output-dir /tmp/winch_out
python3 tools/blender/run.py tools/blender/generators/generate_energy_cell_and_wall_generator.py --output-dir /tmp/interactables_out
python3 tools/blender/run.py tools/blender/generate_ceiling_dust_flipbook.py --output-dir /tmp/vfx_out
```

### Custom Blender Binary

If Blender is installed outside standard paths (`/snap/bin/blender`, `/usr/bin/blender`, `/usr/local/bin/blender`, or `PATH`):

```bash
BLENDER_BIN=/path/to/blender python3 tools/blender/run.py --list
# or
python3 tools/blender/run.py --blender-bin /path/to/blender tools/blender/props/concrete_ribbed_planter.py
```

## 5. AI Audio (SFX) and Motion Capture Workflows

After installing `tools/requirements-ai.txt`:

```bash
# Generate sound effects (ElevenLabs API via .env or local TangoFlux)
python3 tools/generate_sfx.py --help

# Convert video to BVH motion capture
python3 tools/scripts/video_to_bvh.py --help
```

For the standalone `video2mocap` package, follow its dedicated setup in `tools/video2mocap/pyproject.toml`:

```bash
cd tools/video2mocap
pip install -e ".[dev,video]"
ruff check .
pytest
```

## 6. Packaging Releases (`publish_release.sh`)

`tools/scripts/publish_release.sh` packages exported `BellaSDK_Linux/` and `BellaSDK_Windows/` folders into versioned zip archives and publishes them via GitHub CLI (`gh`):

```bash
# Pass the exported builds directory as the second positional argument
./tools/scripts/publish_release.sh v1.0.2 ./build

# Or specify the export directory via the EXPORT_DIR environment variable
EXPORT_DIR=./build ./tools/scripts/publish_release.sh v1.0.2
```

Both `BellaSDK_Linux/` and `BellaSDK_Windows/` are validated before zipping; if either folder is missing, the script exits with an actionable error message.

## 7. Portability Guard (Pre-commit & CI)

Hardcoded machine-specific paths under `tools/` are blocked locally by pre-commit (`check-tools-portability`) and in CI (`.github/workflows/code-quality.yml`). Run the check manually at any time:

```bash
python3 tools/scripts/check_tools_portability.py
```
