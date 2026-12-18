# Workspace Skills: Calibration and Prompt Engineering

Inspect, calibrate, create, and reset workspace skills via the API to steer autonomous research and assessment subagents in `/tmp/skills/` inside the Stitch Loop backend sandbox.

## 1. Inventory and Inspect Workspace Skills

List all skills in the target workspace with `stitch find skills --workspace=<workspaceId> --json` and inspect individual skill content with `stitch get skill insight-guidelines --workspace=<workspaceId> --json`.

- **Customizable (`isReadOnly: false`)**: `insight-guidelines`, `insight-workflow`, `solution-guidelines`, `solution-workflow`. These serve built-in system defaults (`isSystemDefault: true`, status `System Default`) until patched (`isSystemDefault: false`, status `Customized`).
- **Sealed (`isReadOnly: true`, status `Read-Only`)**: `system-overview`, `system-workflow`, `insight-protocol`, `solution-protocol`, `investigation-report-guidelines`, `stitch-design`, `run-web-app`. Attempting to patch these returns HTTP 400.

## 2. Resolve Grounded Context and Route Mappings

Screen IDs change whenever baselines are re-extracted or uploaded, so do not hardcode numeric Stitch Canvas screen IDs in skill templates. Query active context records with `stitch find contexts --workspace=<workspaceId> --json` and extract:

1. **`codebase_architecture_ui`** (`routes[]`): maps each application route (such as `/chapters`, `/telemetry`, `/`) to its verified `referenceScreenId`.
2. **`loop_cli_manifest`** (or `stitch_manifest`): holds the fallback project ID (`stitch.projectId`) and primary desktop reference screen (`stitch.referenceScreen.id`).
3. **Loop objective fallback**: if contexts are absent, inspect the active loop objective via `stitch find loops --workspace=<workspaceId> --json` for explicit screen references.

## 3. Upsert a Custom Skill

Loop uses server-side default skills (`stitch-design`, `run-web-app`, `insight-guidelines`, `solution-guidelines`). `stitch create loop` and `stitch loop setup` do not overwrite workspace skills. Do not patch built-in server skills (such as `insight-guidelines` or `solution-guidelines`) for Stitch Canvas design prompts, because patching freezes a Blobstore copy and stops the workspace from receiving server-side updates for both Sandwich and Weaver.

When a user explicitly requests custom workspace instructions, create a dedicated custom skill instead:

```bash
stitch create skill --workspace <workspaceId> --json '{"id":"<custom-skill-id>","description":"<Short description>","content":"<CUSTOM_SKILL_CONTENT>"}'
```

## 4. Verify Live Ingestion and Reversibility

- Confirm the update succeeded and verify live status with `stitch get skill <custom-skill-id> --workspace=<workspaceId> --json` (`"isSystemDefault": false`).
- Restore a customized built-in skill to its server-side default with `stitch api "workspaces/<workspaceId>/skills/<skill-id>:reset" -X POST`.
