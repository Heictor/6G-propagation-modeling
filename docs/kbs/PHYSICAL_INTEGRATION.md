# KBS physical integration

Active KBS source: src/kbs. Scientific inputs and outputs: Dataset/KBS.
Historical source: legacy/kbs (not on the startup path).
Historical documents: docs/original_kbs (not authoritative configuration).
Local copy evidence: provenance (ignored by Git).

Use a fresh MATLAB session, cd to the REPOSITORY ROOT, then:

```matlab
P = start_kbs;
check_kbs_layout;
```

These checks inspect paths/configuration only. They do not revalidate scientific
results. Do not run a frozen campaign or Figure-6 regeneration to test paths.
Do not add genpath(repository) to MATLAB's path: legacy code can shadow active code.
For the current 6G layout, see docs/6g/PHYSICAL_LAYOUT.md.
This document records the earlier KBS-only integration step.
Do not replace the root README or LICENSE with old staging documents.

The original KBS folder remains until the separate --retire-old operation is
requested after the metadata check. Retirement relocates it outside the checkout;
it does not delete its contents. The organized staging folder is also retained.
MAT/checkpoint contents and any embedded absolute paths remain unchanged. Stored
paths may need an explicit read-time resolver in future replay workflows.
Keep the external integration log private: it includes local paths and Git state.
