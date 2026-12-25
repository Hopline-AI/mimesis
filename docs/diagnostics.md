# Diagnostic codes

Every mimesis crate and tool reports errors as diagnostics, one JSON object per line (the format is in [spec 0009](../specs/0009-assets-schema.md#diagnostics-enginediag-enginediagdiag-issue-b-diag)):

```json
{"code":"TRK011","severity":"error","file":"games/gilt_coast/tracks/lantern_point.track","line":14,"col":29,"message":"curve radius 20 m is below the 25 m minimum","fix":"raise the radius to at least 25"}
```

A code's meaning never changes and a code is never reused: one that is dropped stays here with severity `retired`. To add one, put it in [`engine/diag/codes.txt`](../engine/diag/codes.txt), then copy it into `engine/diag/src/codes.rt` and the table below. `scripts/check-diag.sh` compares the three and prints the lines that are missing.

A code's three letters name what reports it: `BUD` budgets (spec 0012), `CAP` capture (0014), `CLI` the command line and `MCP` the MCP server (0010), `GAM` the game (0013), `RND` render and `AUD` audio (0007), `SCN` scene files (0005), `STY` style and assets (0011), `TRK` tracks (0009). Other specs add theirs with their first code. The agent interface (`tools/agent_diag`) adds `tick`, `entity`, `docs` and `seq` to the line above.

| Code | Severity | Meaning |
|---|---|---|
| <a id="aud001"></a>AUD001 | error | unknown key in a sound recipe |
| <a id="aud002"></a>AUD002 | error | sound recipe syntax error |
| <a id="aud003"></a>AUD003 | error | sound recipe value out of range |
| <a id="aud004"></a>AUD004 | error | sound recipe key given twice |
| <a id="aud005"></a>AUD005 | error | sound recipe incomplete or silent |
| <a id="bud001"></a>BUD001 | error | budget exceeded |
| <a id="bud002"></a>BUD002 | warning | budget unmeasured; an error when the budget is required |
| <a id="bud003"></a>BUD003 | info | within budget |
| <a id="cli001"></a>CLI001 | error | usage error |
| <a id="cli002"></a>CLI002 | error | unknown flag |
| <a id="cli003"></a>CLI003 | error | command not implemented yet |
| <a id="cli004"></a>CLI004 | error | a file the command needs can't be read |
| <a id="cli900"></a>CLI900 | error | internal fault |
| <a id="ecs001"></a>ECS001 | error | component set full |
| <a id="ecs002"></a>ECS002 | error | entity beyond the world's capacity |
| <a id="ecs003"></a>ECS003 | error | entity capacity over 16,777,215 |
| <a id="ecs004"></a>ECS004 | error | world too large to allocate |
| <a id="gam020"></a>GAM020 | error | race replay never finished |
| <a id="gam021"></a>GAM021 | error | unknown track or tuning hash |
| <a id="inp001"></a>INP001 | error | input map header is not mimesis-input 1 |
| <a id="inp002"></a>INP002 | error | input map syntax error |
| <a id="inp003"></a>INP003 | error | unknown key in an input map |
| <a id="inp004"></a>INP004 | error | action given twice |
| <a id="inp005"></a>INP005 | error | more than 32 actions |
| <a id="inp006"></a>INP006 | error | double_tap window out of range |
| <a id="mcp001"></a>MCP001 | error | tool arguments don't fit its input schema |
| <a id="obj001"></a>OBJ001 | error | OBJ or MTL syntax error: a statement with the wrong number of values, or a value that isn't one |
| <a id="obj002"></a>OBJ002 | error | an OBJ coordinate outside the world, 16384 m from the origin, or a number outside the fixed-point range |
| <a id="obj003"></a>OBJ003 | error | an OBJ face index that is 0 or names a vertex, texture coordinate or normal not defined before it |
| <a id="obj004"></a>OBJ004 | error | an OBJ face with fewer than 3 or more than 16 corners |
| <a id="obj005"></a>OBJ005 | warning | an OBJ statement the importer ignores, reported once per keyword |
| <a id="obj006"></a>OBJ006 | warning | a material library or material that isn't there, so its faces are white |
| <a id="obj007"></a>OBJ007 | error | an OBJ file with no faces |
| <a id="obj008"></a>OBJ008 | error | an OBJ with more than 65535 materials |
| <a id="pak001"></a>PAK001 | error | the pack is shorter than its header says |
| <a id="pak002"></a>PAK002 | error | not an .mpak file |
| <a id="pak003"></a>PAK003 | error | a pack version or flags this build doesn't read |
| <a id="pak004"></a>PAK004 | error | the pack's CRC-32 doesn't match its bytes |
| <a id="pak005"></a>PAK005 | error | the pack's table of entries is invalid |
| <a id="pak006"></a>PAK006 | error | a mesh breaks the mesh invariants |
| <a id="pak007"></a>PAK007 | error | a texture's pixels don't match its size |
| <a id="pak008"></a>PAK008 | error | an asset is over its limits |
| <a id="pak009"></a>PAK009 | error | two assets have the same path hash |
| <a id="png001"></a>PNG001 | error | not a PNG file |
| <a id="png002"></a>PNG002 | error | the PNG ends early or has bytes after its end |
| <a id="png003"></a>PNG003 | error | a PNG chunk's CRC-32 doesn't match |
| <a id="png004"></a>PNG004 | error | the PNG's header is invalid |
| <a id="png005"></a>PNG005 | error | a PNG bit depth the decoder doesn't read |
| <a id="png006"></a>PNG006 | error | an interlaced PNG |
| <a id="png007"></a>PNG007 | error | the PNG is over 2048 pixels on a side |
| <a id="png008"></a>PNG008 | error | the PNG's image data is corrupt |
| <a id="png009"></a>PNG009 | error | the PNG's palette is missing or too short |
| <a id="png010"></a>PNG010 | error | a critical PNG chunk the decoder doesn't know |
| <a id="rnd001"></a>RND001 | error | scene singleton given more than once |
| <a id="rnd002"></a>RND002 | error | mesh larger than the upload limit |
| <a id="rnd003"></a>RND003 | error | no free resource slot |
| <a id="rnd010"></a>RND010 | error | ragged glyph rows in a font |
| <a id="rnd011"></a>RND011 | warning | debug line limit reached |
| <a id="rpl001"></a>RPL001 | error | replay header is not mimesis-replay 1 |
| <a id="rpl002"></a>RPL002 | error | replay syntax error |
| <a id="rpl003"></a>RPL003 | error | replay runs or hash lines don't fit its ticks |
| <a id="rpl004"></a>RPL004 | error | a file the replay pins has changed since it was recorded |
| <a id="rpl005"></a>RPL005 | error | replay from another schema |
| <a id="rpl006"></a>RPL006 | warning | replay recorded by another engine build |
| <a id="rpl007"></a>RPL007 | error | state hash differs from the replay's h line |
| <a id="sch001"></a>SCH001 | error | a schema file doesn't start with the line mimesis-schema 1 |
| <a id="sch002"></a>SCH002 | error | schema syntax error |
| <a id="sch003"></a>SCH003 | error | a schema name defined twice, or one the generated code uses |
| <a id="sch004"></a>SCH004 | error | a component, resource or event id used twice or retired |
| <a id="sch005"></a>SCH005 | error | unknown schema type or enum |
| <a id="sch006"></a>SCH006 | error | a range the field's type doesn't allow |
| <a id="sch007"></a>SCH007 | error | a default that isn't the field's type or is outside its range |
| <a id="sch008"></a>SCH008 | error | an option the kind doesn't take, such as derived on a resource |
| <a id="sch009"></a>SCH009 | error | a schema file or list that can't be read |
| <a id="sch010"></a>SCH010 | error | a schema number out of bounds: an id, a cap, an array length or an enum value |
| <a id="sch011"></a>SCH011 | error | a generated file out of date with the schema |
| <a id="scn001"></a>SCN001 | error | scene syntax error |
| <a id="scn002"></a>SCN002 | error | entity name given twice |
| <a id="scn003"></a>SCN003 | error | parent not an entity above |
| <a id="scn004"></a>SCN004 | error | component line before any entity |
| <a id="scn005"></a>SCN005 | error | capacity line after the first entity |
| <a id="scn006"></a>SCN006 | error | name over 31 bytes |
| <a id="scn007"></a>SCN007 | error | value out of range |
| <a id="scn008"></a>SCN008 | error | capacity, component or field given twice |
| <a id="scn009"></a>SCN009 | error | unknown component |
| <a id="scn010"></a>SCN010 | error | unknown field |
| <a id="scn011"></a>SCN011 | error | value of the wrong kind for its field |
| <a id="scn012"></a>SCN012 | error | required field missing |
| <a id="scn013"></a>SCN013 | error | component not held in scene files |
| <a id="scn014"></a>SCN014 | error | prefab file not found |
| <a id="scn015"></a>SCN015 | error | prefab includes itself |
| <a id="scn016"></a>SCN016 | error | prefabs nested more than 4 deep |
| <a id="scn017"></a>SCN017 | error | prefab path outside the game directory |
| <a id="scn018"></a>SCN018 | error | prefab without an entity |
| <a id="scn019"></a>SCN019 | error | capacity line in a prefab |
| <a id="scn020"></a>SCN020 | error | parent chain more than 16 deep |
| <a id="snp001"></a>SNP001 | error | not a snapshot: no MSNP at the start |
| <a id="snp002"></a>SNP002 | error | snapshot format version or flags not supported |
| <a id="snp003"></a>SNP003 | error | snapshot checksum mismatch |
| <a id="snp004"></a>SNP004 | error | snapshot from another schema |
| <a id="snp005"></a>SNP005 | error | snapshot body malformed |
| <a id="snp006"></a>SNP006 | error | snapshot world too large |
| <a id="sty001"></a>STY001 | error | unknown preset key |
| <a id="sty010"></a>STY010 | error | golden image differs |
| <a id="sty011"></a>STY011 | error | renderer driver differs from the golden |
| <a id="sty020"></a>STY020 | error | pixels outside the palette |
| <a id="sty021"></a>STY021 | warning | gold share outside its band |
| <a id="sty022"></a>STY022 | warning | dark share outside its band |
| <a id="sty023"></a>STY023 | warning | highlight share outside its band |
| <a id="sty024"></a>STY024 | warning | HUD text contrast outside its band |
| <a id="sty025"></a>STY025 | warning | edge density outside its band |
| <a id="sty026"></a>STY026 | warning | horizon row away from the preset horizon |
| <a id="sty030"></a>STY030 | error | mesh over its triangle budget |
| <a id="sty031"></a>STY031 | error | texture not a power of two or over its size limit |
| <a id="sty032"></a>STY032 | error | texel colour outside the palette |
| <a id="sty033"></a>STY033 | error | texel alpha other than 0 or 255 |
| <a id="sty034"></a>STY034 | error | asset provenance missing or unknown |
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
