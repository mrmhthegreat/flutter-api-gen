# Testing

```bash
dart pub get
dart test                  # everything (≈ a few minutes: the e2e tests run `dart analyze`/`dart run`)
dart test test/schema_test.dart test/sources_test.dart test/validator_test.dart   # fast unit tests
```

## Layers

| Layer | Files | Proves |
|---|---|---|
| Unit | `casing_test`, `schema_test`, `sources_test`, `validator_test` | type inference, importers, GraphQL parsing, every validation rule and message |
| Rendering | `render_test` | determinism, feature-flag plan, runtime env lookups (no inlined secrets), template override, dependency list |
| CLI | `cli_test` | exit codes, `--dry-run`, `init`, `eject` (ejected templates ≡ built-ins) |
| Compile matrix | `e2e_test` | the generated code **compiles** (`dart analyze --fatal-warnings`) for: Riverpod+go_router+secure storage+GraphQL+screens · Bloc+shared_preferences · GetX · Provider+GetX routing · guard off · API-only · GraphQL-only |
| Runtime | `e2e_test` → `test/consumer/tool/smoke.dart` | the generated client **works** against a local HTTP server using real `dio`: login & token persistence, bearer auth, nested/DateTime models, value equality, 401→refresh→retry, 503 backoff, 429 `Retry-After`, typed errors, HMAC-signed requests, pagination controller, OpenAPI-imported endpoint, logout |

## The consumer harness

`test/consumer/` is a tiny package that depends on real `dio` and `crypto`. Flutter-only packages
(`flutter`, `go_router`, `get`, Riverpod, Bloc, secure storage, …) are replaced by **API stubs** in
`test/stubs/` so everything can be compiled with the plain Dart SDK, no Flutter install needed.

**Limits to be aware of:**

* The stubs mirror the API subset flutter_api_gen emits. If a template starts using a new Flutter API, extend the stub *and* check it against the real signature.
* Widgets are compiled, not rendered: screen *behaviour* (layout, gestures) is not exercised by the Dart-only suite.
* Therefore CI also has a `flutter-compile` job that generates into a real `flutter create` app and runs `flutter analyze` for each state-management/routing stack. **Treat that job as the authority for UI code.**

## Writing tests

* New config option or rule → a case in `validator_test.dart` (assert on the message text).
* New template behaviour → a runtime check in `smoke.dart` if it is pure Dart, otherwise a compile variant in `e2e_test.dart`.
* Test YAML snippets in flow style must quote braces: `path: "/a/{id}"`.
