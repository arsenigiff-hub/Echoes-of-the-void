# Kerr lookup generation

Python dependencies: NumPy and SciPy. Godot 4.7.2 packs native `Image` resources;
GPU texture import/compression is not used. Units: G=c=M=1, spin a/M=0.9.
Equations/conventions: [James et al. (2015), Appendix A.1](https://arxiv.org/abs/1502.03808).
These are point rays, not the paper's DNGR ray bundles. See `docs/KERR_BLACK_HOLE.md`.

From the project root, PowerShell:

```powershell
python tools/physics/kerr/generate_reference.py --size 256
python tools/physics/kerr/generate_bank.py --workers 4
python tools/physics/kerr/repair_saved_invalid.py
python tools/physics/kerr/summarize_bank.py
& D:\Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tools/physics/kerr/pack_luts.gd
```

Default outputs are `.codex_qa/kerr/physics` and `.codex_qa/kerr/bank`.
Override with `KERR_REFERENCE_OUTPUT` / `KERR_LUT_OUTPUT`; the packer accepts
`-- --source=D:/absolute/bank/path`. It writes `assetss/full_story/kerr/*.res`
and `data/kerr_luts.json`. Never pack a bank with failed validation.

The reference has six 256² faces. The 35-cell bank reuses that reference at
r25/theta80 and integrates an inward 256² face plus five 128² faces elsewhere.
Peripheral faces are enlarged with class-aware interpolation. Generating every
bank is expensive; completed validated cells resume without recomputation.
Worker count is bounded at four and by available memory. Select a pending cell
with `--observer-r 24 --observer-theta 80 --workers 1`.

The numerical sources are retained with the accepted data's provenance and
validation reports under `assetss/full_story/kerr/validation/`. The archived
7 December run is `.codex_qa/kerr_black_hole_20261207/`; it is not required by
the shipped game. No Windows export is part of this procedure.
