# Ensemble

- Start with [llms.txt](llms.txt) for consumer choices and the version boundary. Check [Package.swift](Package.swift) and the app’s resolved dependency before recommending an API.
- Keep consumer examples usable with `import Ensemble`. Stream `map:` and producer `viewDataChange(for:)` return one `ViewDataChange` or `nil`. `set` and `fail` on `ViewData` are internal. Prefer [public examples](docs/testing.md) when explaining app integration.
- Keep source integration independent of any specific data library. The [Continuum example](docs/source-backed-data.md#adapt-continuum) belongs in the consuming app.
- Every `stream:` declaration requires `refresh: .resubscribe`, `.disabled` or `.perform { … }`. A silent return preserves the previous outcome. Keep `producer:` declarations independent of stream refresh policy.
- For source changes, check first read, connection, identity changes, cancellation and owner release. Exercise both `stream:` and `producer:` when changing shared behavior. Check [macro expansion](Tests/EnsembleMacrosTests/ViewDataSourceMacroTests.swift) and compile a consuming declaration when changing the macro.
- For presentation changes, preserve atomic snapshot delivery. Separate writes for one value and error can produce an extra animation transaction. Check phase and content motion independently, including retained rows in a list.
- Run `swift test` for package behavior. Keep [consumer tests](Tests/EnsembleConsumerTests) on plain `import Ensemble` and check new public call shapes there. For SwiftUI changes use the [sample scenarios](SampleApp/README.md) as well. `UI_TESTING` disables platform animations. Inspect motion with that flag omitted and distinguish visual checks from final-state assertions.
- When changing a public contract, update its Swift comments, affected guides, [README](README.md), [llms.txt](llms.txt), sample and [release notes](CHANGELOG.md) as applicable. Check the exact overload before calling an API deprecated.
