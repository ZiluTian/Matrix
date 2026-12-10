# Archived counter runs

[`smoke/`](smoke/README.md) holds the verified counter build through
final GDS, including reports and the KLayout marker database. It is the
only archived run, and it predates the flow-log archive: there is no
`counter_flow.log` beside its reports, so per-stage wall times and
transcript-only checks are unavailable and the report files are the
evidence. Run `git lfs pull` after cloning to download the layout
files. For commands and expected outputs, see the [run
notes](smoke/README.md).
