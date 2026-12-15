# agent_jobs

MATLAB job scripts queued through the local compute runner
(see the *Self Hosting* page, "Local Compute Runner for Agents").

These are **read-only probes**: they inspect the deposits and the repo and
print what they find. None of them writes outside `NJR_OUT_DIR`.

| Script | Purpose |
| --- | --- |
| `njr_uavcost_inventory.m` | Locate the analysis code and the deposit files; report the B1 CSV columns and the case `.mat` variables. |
| `njr_uavcost_probe.m` | Report the fields inside `caseData`, one route CSV's header, and the B1 lat/lon extent against the altitude layers. |
| `njr_uavcost_locate.m` | Find the CN pair-level outputs in `Results/`, since the deposited route archive holds only the KBS Figure 6 campaign. |

Queue them with `script` set to the path relative to the repo root, e.g.
`agent_jobs/njr_uavcost_locate.m`.
