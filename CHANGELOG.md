# Changelog

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com), versioning: [SemVer](https://semver.org) (pre-1.0: minor versions may break the config schema).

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
