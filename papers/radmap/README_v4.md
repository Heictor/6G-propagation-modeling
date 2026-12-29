# RADMAP manuscript v4 (EAAI, Elsevier cas-dc)

- main_radmap_v1.tex — v4 source, Elsevier double-column template (cas-dc.cls, cas-common.sty, cas-model2-names.bst).
- Figures are not in this ZIP; they are in the repository at commit ebddb56 under papers/radmap/figures/ (PNG 600 dpi + PDF).
- scripts/build_figures_v3.py — builds the 19 single-panel data figures from the frozen CSVs (branch radmap-exp-v1, commit b79fc21).
- scripts/build_pred_figures.py — builds the predicted-field slice/section figures from radmap_inputs_v1.0_<City>_<N>.npz and the model prediction .npy files.
- Compile: pdflatex main_radmap_v1.tex (run twice for references).
