# Changelog

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com), versioning: [SemVer](https://semver.org) (pre-1.0: minor versions may break the config schema).

## Unreleased

## 0.2.0

...
### Fixed
- **Generated code that did not compile** when: a path, query and body parameter share a name (`PUT /users/{id}` with an `id` in the body → `id` and `bodyId`); two JSON keys map to one field name (`created_at` + `createdAt`); a key is `hashCode`, `toString`… or contains `$`; an object has no fields; an endpoint is named after a Dart keyword; two statuses in `error_handling` share one exception; a GraphQL variable is called `data`.
- **Wrong requests**: path placeholders with dashes (`/admins/{admin-id}`) were sent literally; text path parameters were not percent-encoded; `DateTime` in a JSON body failed to encode and `List<File>` was not uploaded.
- **Sessions**: parallel 401s now share one token refresh (rotating refresh tokens were rejected, which signed the user out); a timeout, offline state or 5xx during refresh no longer signs the user out; a 401 from the refresh call itself no longer recurses.
- `model_options.snake_case_to_camel` and `nullable_by_default` were validated but never applied.
- A mock list is typed from all its elements, not only the first (missing keys → nullable, `1` and `2.5` → `double`).
- OpenAPI: `properties` next to `allOf`, `allOf` around an enum, `anyOf: [X, null]`, `type: [X, "null"]`, `allOf` request bodies, and response types such as `application/json; charset=utf-8` or `application/hal+json`.
- Malformed configs (a list where a map is expected, a missing `source`, a `4xx` status key) report a message instead of a stack trace.

### Added
- Warnings for required OpenAPI header parameters and external `$ref`s, which used to be dropped silently.

### Changed
- Pass text path parameters unencoded: the generated method encodes them.
- If you ejected `api_client`, `auth_interceptor`, `api_exceptions` or `auth_repository`, eject them again (or port the changes).

## 0.1.0

First release.

### Added
- CLI: `generate` (`--dry-run`, `-o`, `--no-format`), `validate`, `init`, `eject`.
- Offline, deterministic generation from one YAML file; **live API probing intentionally not supported**.
- Models from `schema:` or `mock_response:` (nested classes, lists, `DateTime`, nullability, deep `==`/`hashCode`).
- Dio `ApiClient`: retries with exponential backoff, `Retry-After`, 401 → refresh → retry, connectivity check, logging.
- Typed exceptions from `error_handling`, with message/errors/retry-after extraction.
- Auth profiles: `none`, `basic`, `header`, `bearer`, `custom` (timestamp, uuid, HMAC signature).
- `AuthRepository` (login, register, social, refresh, logout) with adapters for Riverpod, Bloc, GetX and Provider.
- Importers: OpenAPI 3.x / Swagger 2.0, Postman v2.1; merged under hand-written `endpoints:`.
- GraphQL: typed operations; response models derived from SDL + selection set.
- Screens: `auth_form`, `dashboard`, `paginated_list`, `list`, `detail`, `form`, `settings`; go_router and GetX routing; auth guard; theme.
- Validation that reports all problems at once, including unknown options and cross-references (screens ↔ models).
- Template override via `project.templates_dir` and `eject`.
- Test suite: unit, rendering, CLI, compile matrix and a runtime smoke test of the generated client.
- Automated release: pushing a `v<version>` tag verifies, publishes to pub.dev (OIDC, no secrets) and creates a GitHub Release.
- Documentation site (GitHub Pages) with search, dark mode and SEO metadata.
