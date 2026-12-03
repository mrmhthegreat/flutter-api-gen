# flutter_api_gen

**Flutter API generator: one YAML file (or an OpenAPI / Swagger, Postman or GraphQL spec) → a typed, tested Flutter API layer.**
Models, a Dio client with retries and token refresh, auth profiles, typed exceptions, GraphQL operations,
a Riverpod / Bloc / GetX / Provider adapter and (optionally) ready-to-run screens. Everything is generated **offline and deterministically**:
no live API calls, same input → same output.


[![CI](https://github.com/mrmhthegreat/flutter-api-gen/actions/workflows/ci.yml/badge.svg)](https://github.com/mrmhthegreat/flutter-api-gen/actions/workflows/ci.yml)
[![pub](https://img.shields.io/badge/pub-flutter-api-gen__flutter-blue)](https://pub.dev/packages/flutter-api-gen)
[![License: MIT](https://img.shields.io/badge/license-MIT-purple)](LICENSE)



```bash
dart pub global activate flutter_api_gen        # or: dart run flutter_api_gen:apigen ...
apigen init                            # writes a commented app.yaml
apigen validate                        # lists ALL problems at once
apigen generate                        # writes lib/generated/**
```

```dart
// main.dart: the whole app, if you let apigen generate the screens
Future<void> main() async {
  await dotenv.load();
  runApp(const GeneratedApp());
}
```

## Why

| You have | flutter_api_gen reads | You get |
|---|---|---|
| An OpenAPI / Swagger spec | `api_sources.openapi` | One typed method per operation, exact models |
| A Postman collection | `api_sources.postman` | Methods + models from saved example responses |
| A GraphQL SDL + operations | `graphql` | Typed operations; models from the *selection set* |
| Nothing but an example payload | `endpoints.*.mock_response` | Models inferred from the sample |
| A design in your head | `ui_config.screens` | Login, dashboard, paginated list, form, detail, settings |

Imported endpoints are merged **under** your hand-written `endpoints:`: override one key (say
`auth:`) without copying the whole operation.

## What gets generated

```
lib/generated/
├── generated.dart              single import for everything below
├── models/models.dart          immutable classes, fromJson/toJson, ==/hashCode, toString
├── core/
│   ├── api_client.dart         Dio: base url, timeouts, retry+backoff, Retry-After, 401→refresh→retry
│   ├── api_exceptions.dart     typed exceptions from error_handling + message extraction
│   ├── auth_interceptor.dart   none | basic | header | bearer | custom (HMAC / timestamp / uuid)
│   ├── token_storage.dart      secure_storage | shared_preferences
│   ├── app_container.dart      storage → client → services wiring (swap in tests)
│   └── (ui_utils, nav, paged_controller)   only with screens
├── api/api_service.dart        REST methods, typed params and returns
├── graphql/graphql_service.dart
├── auth/auth_repository.dart   login/register/social/refresh/logout (state-management agnostic)
├── auth/auth_controller.dart   adapter: Riverpod | Bloc (Cubit) | GetX | Provider
└── ui/                         theme, router (go_router | getx), GeneratedApp, screens/*
```

## A taste of the config

```yaml
name: my_app_api
project: { state_management: riverpod, routing: go_router, local_storage: secure_storage }

client_config:
  base_url: "${API_BASE_URL:-https://api.example.com}"   # → runtime dotenv lookup, never inlined
  max_retries: 3

auth_profiles:
  guest:  { type: none }
  bearer: { type: bearer, token: { storage_key: auth_token } }

api_sources:
  openapi: { enabled: true, source: ./docs/openapi.yaml, include_tags: [websites] }

endpoints:
  login:
    path: /api/auth/login
    method: POST
    auth: guest
    body_params: { email: String, password: String }
    schema:                      # explicit types, or use mock_response: for inference
      token: String
      user: { id: int, name: String, role: "String?" }
```

```dart
final api = AppContainer.instance.api;
final session = await api.login(email: 'a@b.c', password: '…');   // typed: LoginResponse
```

A complete, runnable example that exercises every feature is in [`example/app.yaml`](example/app.yaml).

## Guarantees (and how they are checked)

* **Validation reports everything at once**, with the YAML path of each problem.
* **Generated code compiles** for every state-management / routing / storage combination
  (`dart analyze --fatal-warnings` over a matrix, against real `dio`).
* **Generated code behaves**: a smoke test drives it against a local HTTP server: login, bearer,
  401→refresh→retry, 503 backoff, 429 `Retry-After`, typed errors, HMAC signing, pagination.
* **Deterministic**: byte-identical output across runs; ejected templates reproduce the built-ins exactly.

See [docs/testing.md](docs/testing.md) for what is and is not covered.

## Documentation

Browse the **[documentation site](https://mrmhthegreat.github.io/flutter-api-gen/)** (built from `docs/` and published by CI; see [Contributing](CONTRIBUTING.md#documentation-site) to build it locally), or read the Markdown directly:

* [Getting started](docs/getting-started.md): install, first run, wiring into an app
* [Configuration reference](docs/configuration.md): every key
* [Importers](docs/importers.md): OpenAPI, Postman, GraphQL (what is supported, what isn't)
* [Screens](docs/screens.md): the seven screen types and the action mini-language
* [Customising templates](docs/templates.md): override any file; full template-context reference
* [Architecture](docs/architecture.md): pipeline and design decisions
* [Testing](docs/testing.md) · [Troubleshooting](docs/troubleshooting.md)

## Requirements

Dart SDK ≥ 3.13 to run the generator (it uses the `jinja` package). Generated code targets
Flutter 3.x; the packages it needs are printed after every `generate`.

## Status

Pre-1.0. The config schema may still change between minor versions; see the [CHANGELOG](CHANGELOG.md).
Known limitations are listed in [docs/troubleshooting.md](docs/troubleshooting.md#known-limitations).

## License

MIT, see [LICENSE](LICENSE).
