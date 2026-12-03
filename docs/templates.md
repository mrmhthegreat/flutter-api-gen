# Customising templates

Every generated file comes from a [Jinja](https://pub.dev/packages/jinja) template in
`lib/templates/`. To change output, override a template, never edit generated files.

```bash
apigen eject --to my_templates     # copies all built-in .j2 files
```

```yaml
project:
  templates_dir: ./my_templates        # relative to the config file
```

Lookup order: `templates_dir` first, then the built-ins, **per file**. Delete the ejected files you
don't change so you keep receiving upstream fixes. (Ejected templates reproduce the built-in output
byte for byte; this is tested.)

## Which template produces what

| Template | Output | When |
|---|---|---|
| `models/models.dart.j2` | `models/models.dart` | any model exists |
| `core/{api_exceptions,token_storage,auth_interceptor,api_client,app_container}.dart.j2` | `core/*.dart` | always |
| `api/api_service.dart.j2` | `api/api_service.dart` | endpoints exist |
| `graphql/graphql_service.dart.j2` | `graphql/graphql_service.dart` | graphql enabled |
| `auth/auth_repository.dart.j2` | `auth/auth_repository.dart` | `auth_flow.enabled` |
| `auth/auth_controller.<sm>.dart.j2` | `auth/auth_controller.dart` | auth + `generate_auth_controller` |
| `core/{ui_utils,paged_controller}.dart.j2`, `core/nav.<routing>.dart.j2` | `core/*.dart` | screens (paged_controller: only with lists) |
| `ui/{app_theme,app_router.<routing>,generated_app.<routing>}.dart.j2` | `ui/*.dart` | screens |
| `ui/screens/<type>.dart.j2` | `ui/screens/<screen>.dart` (`paginated_list` and `list` share `list`) | per screen |
| `barrel.dart.j2` | `generated.dart` | always |

**Adding a state-management backend** = add `auth/auth_controller.<name>.dart.j2` and list `<name>` in
`supportedState` (`lib/src/validator.dart`) plus its package in `generator.dart`.

## Design rule

*Dart computes strings, templates lay them out.* Parameter lists, query/body maps, path interpolation, parse
expressions and screen action code are precomputed (`signature`, `query`, `body`, `parse`, `…code`), so templates
stay almost logic-free. When you need a different shape, change the template; when you need different *values*, that's generator code.

## Template context

Rendering uses [Jinja](https://pub.dev/packages/jinja) with `trim_blocks` and `lstrip_blocks`; autoescape is off.
Filters: `camel`, `pascal`, `snake`, `quote` (Dart string literal), `dart_expr` (env-aware literal).

Shared context (all templates):

| Key | Content |
|---|---|
| `package` | `name` from the config |
| `pkgs` | list of pub packages the output needs |
| `models` | `[{name, fields: [{jsonKey, name, type, isList, nullable, fromJson, toJson}]}]` |
| `endpoints` | `[{name, method, auth, path, signature, callArgs, query, body, returnType, hasResponse, parse, firstBodyParam}]` |
| `errors` | `[{status, exception, message, messagePath, errorsPath, retryAfterPath}]` |
| `profiles` | `[{name, type, lines}]` (Dart statements for the interceptor) |
| `client` | `{baseUrl, timeoutMs, maxRetries, retryCodes, logging, connectivity, headers: [{key, value}]}` |
| `storage`, `sm`, `routing` | chosen options |
| `authOn`, `hasEndpoints`, `screensOn` | feature flags |
| `auth` | `{login, refresh, logout, register, social: [{provider, Provider, endpoint, clientId}], tokenKey, refreshKey, userKey, tokenPath, refreshPath, userPath, on401, loginRoute, homeRoute}` (the endpoint entries have the `endpoints` shape) |
| `graphql` | `{on, endpoint, ops: [{name, kind, auth, signature, variables, document, returnType, parse}]}` |
| `opts` | `{equality, toString}` |
| `ui` | `{seed, material3, themeMode, home, login, publicRoutes, guard, checkOnStart, routes: [{pattern, pathLiteral, name, file, isParam}]}` |
| `screens` | all screens (see below) |
| `exports` | (barrel only) generated relative paths |
| `cfg` | the raw config map |

Screen templates additionally receive `s`: `{name, file, route, type, routeParams, title, …}` plus type-specific keys
(`fields`, `callArgs`, `call`, `sections`, `card`, `delete`, `actions`, `onSuccess`, …). Each action is `{kind, code}` where `code`
is a ready Dart statement block. Read the built-in screen templates for the exact keys each type uses.

Values documented as Dart expressions (`path`, `query`, `body`, `parse`, `call`) are **already valid Dart**; print them unquoted.
