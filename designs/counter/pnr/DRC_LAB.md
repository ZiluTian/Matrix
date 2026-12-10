# Lab: triage the 553 DRC markers

The [smoke run](runs/smoke/README.md) reached GDS with zero OpenROAD
detailed-route violations, yet the flat KLayout ASAP7 deck reports
**553 markers**. Both numbers are true: they check different rule sets.
This lab turns the marker database into a ranked list and asks you to
classify the top rule instead of treating the count as a pass/fail bit.

## 1. Summarize the archive

```bash
python3 tools/verification/drc_summary.py designs/counter/pnr/runs/smoke/6_drc.lyrdb --top 10
```

Archived result (re-running the command on the archived database
reproduces it exactly):

```text
553 markers in 7 categories
  V4.M5.AUX.2      354
  V2.M3.AUX.2      177
  LIG.S.4-5          8
  V1.S.4             8
  V5.M6.AUX.2        3
                     2
  M1.S.6             1
```

The near-blank sixth line is a category name, not a missing label: those
two markers carry a quoted whitespace-only category in the database. The
summarizer's `(unnamed)` fallback catches empty or bare category names
but not quoted-whitespace ones, so they print as a blank line. Treat the
blank line as its own category when triaging.

## 2. Read the top rule in the layout

Open the GDS and marker database together:

1. Load `runs/smoke/6_final.gds` in KLayout.
2. Open **Tools → Marker Browser** and load `runs/smoke/6_drc.lyrdb`.
3. Select `V4.M5.AUX.2` and zoom to a marker.

Use the marker's rule description and cell name to identify which
geometry the deck inspected. Compare a via marker with a spacing marker
from `LIG.S.4-5` or `V1.S.4`. The category alone does not establish the
cause. `(unnamed)` means the item did not carry a category name.

## 3. Compare the two DRC checks

| Check | Artifact | What it proves |
| --- | --- | --- |
| OpenROAD detailed router | `5_route_drc.rpt` (empty) | The router found no violations of the rules it enforces while routing. |
| KLayout flat deck | `6_drc_count.rpt`, `6_drc.lyrdb` | A separate rule deck found 553 markers on the streamed GDS. |

A zero router count is not a DRC sign-off. The flat deck is closer to a
foundry check, but this archive is still a teaching run: the deck version,
the cell library, and the absence of LVS mean it is **not** manufacturing
sign-off.

## 4. Exercise

Pick the most frequent category. For five markers, record:

- the cell or wire under the marker,
- whether the marker sits inside a standard cell, on a via array, or on a
  routed wire,
- whether the same geometry appears in a second run.

Then answer: is the marker a deck/library mismatch, a real spacing error,
or an artifact of how the GDS was streamed? Write the answer next to the
count. That is what a DRC triage report looks like; the raw count alone is
not one.

## 5. Reproduce

```bash
bash tools/verification/run_gds_drc.sh designs/counter/pnr/runs/smoke/6_final.gds build/counter-drc
python3 tools/verification/drc_summary.py build/counter-drc/6_drc.lyrdb --top 10
```

Use the same KLayout version as the archive (0.28.16) when comparing
counts. A different deck or KLayout release can change both the total and
the category names.
