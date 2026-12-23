# Diagnostic codes

Every mimesis crate and tool reports errors as diagnostics, one JSON object per line (the format is in [spec 0009](../specs/0009-assets-schema.md#diagnostics-enginediag-enginediagdiag-issue-b-diag)):

```json
{"code":"TRK011","severity":"error","file":"games/gilt_coast/tracks/lantern_point.track","line":14,"col":29,"message":"curve radius 20 m is below the 25 m minimum","fix":"raise the radius to at least 25"}
```

A code's meaning never changes and a code is never reused: one that is dropped stays here with severity `retired`. To add one, put it in [`engine/diag/codes.txt`](../engine/diag/codes.txt), then copy it into `engine/diag/src/codes.rt` and the table below. `scripts/check-diag.sh` compares the three and prints the lines that are missing.

| Code | Severity | Meaning |
|---|---|---|
| <a id="bud001"></a>BUD001 | error | budget exceeded |
| <a id="bud002"></a>BUD002 | warning | budget unmeasured; an error when the budget is required |
| <a id="bud003"></a>BUD003 | info | within budget |
| <a id="trk001"></a>TRK001 | error | syntax error |
| <a id="trk002"></a>TRK002 | error | unknown keyword or option |
| <a id="trk003"></a>TRK003 | error | missing track, start or segment statement |
| <a id="trk004"></a>TRK004 | error | close auto cannot close the loop |
| <a id="trk005"></a>TRK005 | error | statement given twice but allowed once |
| <a id="trk006"></a>TRK006 | error | value out of range |
| <a id="trk010"></a>TRK010 | error | track crosses or nearly touches itself |
| <a id="trk011"></a>TRK011 | error | curve radius below 25 m |
| <a id="trk012"></a>TRK012 | error | grade above 12 % |
| <a id="trk013"></a>TRK013 | error | track length outside 1.5 to 6 km |
| <a id="trk020"></a>TRK020 | error | feature, range, checkpoint or trigger outside the track |
| <a id="trk021"></a>TRK021 | error | checkpoints not increasing, or fewer than 2 on a loop |
| <a id="trk022"></a>TRK022 | error | laps given without close |
| <a id="trk030"></a>TRK030 | warning | generator could not meet the whole request |
