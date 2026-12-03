# Architecture

```
app.yaml ──► AppConfig.load ──► resolveSources()  ──►  analyze()  ──►  Generator  ──►  files ──► dart format
              (YAML → map)       OpenAPI/Postman        structural      context +        (Jinja)
                                 merge under            checks, then    template plan
                                 endpoints:             Project.build   per feature flag
                                                        + semantic checks
```

| Stage | Code | Notes |
|---|---|---|
| Load | `config.dart` | Plain maps, no codegen types. `${VAR}` is left untouched on purpose. |
| Import | `sources/{openapi,postman}.dart` | Produce the same `endpoints:` shape a human writes; merged with `deepMerge`. |
| Analyze | `validator.dart` → `project.dart` | Structural checks first (cheap, config only). Only if clean, specs are built and *semantic* checks run (screens vs. models). **Collects every issue**, never fails fast. |
| Specs | `schema.dart`, `endpoints.dart`, `sources/graphql.dart`, `ui/screens.dart` | Turn config into plain strings/maps (`signature`, `parse`, action `code`…). |
| Plan + render | `generator.dart` | One template per output file, chosen by feature flags. Renders with `Environment(FileSystemLoader)`; user dir first. |
| Write | `Generator.write` | Creates directories, formats via `dart format`. |

## Decisions

* **Offline & deterministic.** Live probing was removed: it needs credentials, is flaky in CI, and makes output depend on server state. Types come from `schema:`, `mock_response:`, an OpenAPI/Postman file or a GraphQL SDL, all checked into your repo.
* **Dart computes, templates lay out.** Logic-light templates are easy to override and review; generator code is unit-tested.
* **Secrets stay out of source.** `${VAR}` becomes a runtime lookup; the generator never reads the environment.
* **One auth core, thin adapters.** `AuthRepository` (a `ChangeNotifier`) holds all auth logic; Riverpod/Bloc/GetX/Provider files are ~40-line adapters. Screens use the repository, so they work with any choice.
* **`AppContainer` is the seam.** Storage → `ApiClient` → services are wired in one place and replaceable in tests.
* **Everything validated before writing.** A failed validation writes nothing.
* **Models carry value semantics.** Deep `==`/`hashCode` (lists included) so state-management diffing works.

## Adding things

| To add | Touch |
|---|---|
| A state-management backend | template `auth/auth_controller.<name>.dart.j2`, `supportedState`, package map in `generator.dart` |
| A screen type | `ui/screens/<type>.dart.j2`, a builder method in `ui/screens.dart`, `screenTypes` |
| An importer | `sources/<x>.dart` returning `Map<String, Json>`; call it in `AppConfig.resolveSources` |
| A config option | read it in `generator.dart` `_context`, add it to `_knownKeys` in `validator.dart`, document it, add a test |
