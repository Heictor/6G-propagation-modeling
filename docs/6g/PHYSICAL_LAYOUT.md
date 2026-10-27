# Current organized 6G layout

- src/6g: active 6G propagation, B2 processing, CPEEE routing, figures and replay code.
- src/kbs: separately integrated KBS code, unchanged by this migration.
- Dataset/6G/Results: original 6G output tree, renamed without rewriting files.
- Dataset/6G/OpenStreetMaps: original map tree, renamed without rewriting files.
- Dataset/KBS: existing KBS inputs/results, unchanged.
- Dataset/Archives/repository: root RAR packages, if present.
- legacy/6g/mainOld.m: original historical script, unchanged and NOT on startup path.
- Resources: installers and literature not needed to relocate remain unchanged.
- docs/6g/PATH_PATCHES.diff: reviewed path-only code changes.
- provenance/6g_migration_manifest.json: local relocation and checksum evidence.

Use a fresh MATLAB session, cd to the repository ROOT, then:

```matlab
P = start_6g;
check_6g_layout;
check_kbs_layout;
```

Startup changes the current directory to the root for legacy relative paths and
adds ONLY active source and the map directory, never recursive genpath.
Inputs passed explicitly by callers are still caller-owned: use the new paths.
Do not launch propagation, case generation, freezing, Figure-6 or fleet campaigns
to test folder organization. No scientific revalidation is implied by checks.
No simulation budgets, seeds, radio constants or search logic were retuned.

The historical mainOld script retains its original implicit root writes and
experimental settings. It is not a supported entry point for the current pipeline.

Saved MAT/CSV/FIG/report contents are not rewritten. Stored old absolute/relative
paths may need explicit read-time translation in other future consumers. The
saved-siteviewer helper translates a MISSING old map path to the relocated map
of the same filename and emits a warning; it does not modify the saved recipe.
Other custom scripts outside the reviewed root 40 sources need separate review.
A fresh clone requires separately obtaining matching data; release/download
instructions, root README and licensing still need publication review.
