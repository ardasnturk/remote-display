# Contributing

Issues and pull requests are welcome.

* The Swift package at the root holds everything testable. Add a test with a change: `swift test`.
* After changing `project.yml`, run `xcodegen generate`.
* New strings go in `scripts/l10n/source.py` with all nine languages. Then run
  `python3 scripts/l10n/source.py && python3 scripts/l10n.py`. In
  `Sources/RemoteDisplayClient`, wrap strings in `L("…")` so they come from the
  package's own catalog.
* A change to the wire protocol updates [docs/PROTOCOL.md](docs/PROTOCOL.md) and,
  if old apps can't understand it, `DisplayProtocol.version`.
