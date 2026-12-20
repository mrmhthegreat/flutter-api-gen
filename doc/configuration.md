# Configuration reference

Legend: **req** required · *default* in italics. Unknown options produce a warning (they are never silently accepted).

## Conventions

* `"${VAR}"` / `"${VAR:-fallback}"` anywhere a value is emitted into code becomes a **runtime** `dotenv.env['VAR'] ?? 'fallback'` lookup. It is never resolved at generation time.
* Quote strings containing `{` `}` when written inside flow maps (`{ ... }`).
* A trailing `?` on a type makes it optional/nullable (`String?`).
* Relative file paths (`source`, `collection`, `schema_source`, `templates_dir`) resolve against the config file's directory.

## Top level

| Key | Meaning |
|---|---|
| `name` | Used in generated file headers and as the default app title. *`app_api`* |
| `output_dir` | Where files are written. *`lib/generated`* |
| `base_url` | Fallback base URL if `client_config.base_url` is absent. |

## `project`

| Key | Values | Default |
|---|---|---|
| `state_management` | `riverpod` · `bloc` · `getx` · `provider` | `riverpod` |
| `routing` | `go_router` · `getx` (forced to `getx` when `state_management: getx`) | `go_router` |
| `local_storage` | `secure_storage` · `shared_preferences` | `secure_storage` |
| `templates_dir` | Directory of `.j2` files that override built-ins ([details](templates.md)) | none |

## `generation`

| Key | Meaning | Default |
|---|---|---|
| `generate_auth_controller` | Emit the state-management adapter next to `AuthRepository` | `true` |
| `generate_screens` | Emit `ui/**` from `ui_config.screens` | `false` |

## `model_options`

| Key | Meaning | Default |
|---|---|---|
| `snake_case_to_camel` | `created_at` → `createdAt` (JSON key is preserved) | `true` |
| `generate_equality` | `==` / `hashCode` (deep for list fields) | `true` |
| `generate_toString` | `toString()` | `true` |
| `nullable_by_default` | Every field inferred from a `mock_response` becomes `T?` | `false` |

## `client_config`

| Key | Meaning | Default |
|---|---|---|
| `base_url` | Request base URL (env syntax allowed) | – |
| `timeout_ms` | Connect and receive timeout | `30000` |
| `max_retries` | Retries for retryable failures | `3` |
| `retry_status_codes` | HTTP statuses that are retried | `[429, 503]` |
| `logging` | Add Dio's `LogInterceptor` | `false` |
| `enable_connectivity_check` | Throw `NetworkException` when offline (needs `connectivity_plus` ≥ 6) | `false` |
| `global_headers` | Headers on every request (env syntax allowed) | – |

Retry behaviour: exponential backoff (500 ms, 1 s, 2 s, …) unless the response carries `Retry-After`
(seconds). Network-level failures (timeouts, connection errors) are retried too. **Multipart
(`FormData`) requests are never retried** because the stream can't be re-sent.

## `auth_profiles`

Endpoints select one with `auth: <name>`. The name `guest` is conventional for public endpoints.

| `type` | Fields | Sends |
|---|---|---|
| `none` | – | nothing |
| `basic` | `username.value`, `password.value` | `Authorization: Basic …` |
| `header` | `headers.<Name>: {source, value\|storage_key}` | each header |
| `bearer` | `token.name` (*Bearer*), `token.storage_key` | `Authorization: <name> <token>` read from storage per request |
| `custom` | `headers.*` + optional `signature_config` | arbitrary, incl. computed values |

Header `source`: `env` (value is a `${VAR}`), `static` (literal), `storage` (reads `storage_key`),
`auto` (`compute`: `timestamp_iso8601` · `unix_epoch_ms` · `uuid_v4`), `computed`
(`compute: hmac_signature`, needs `signature_config`).

```yaml
signature:
  type: custom
  headers:
    X-API-Key:   { source: env, value: "${API_KEY}" }
    X-Timestamp: { source: auto, compute: timestamp_iso8601 }
    X-Signature: { source: computed, compute: hmac_signature }
  signature_config:
    secret: { value: "${SIGN_SECRET}" }
    algorithm: hmac_sha256            # hmac_sha256 | hmac_sha512 | sha256
    fields: [X-API-Key, X-Timestamp]  # values joined with '|' and signed
```

> `bearer.token.storage_key` must equal `auth_flow.token_storage.token_key`, or requests read a
> token login never wrote. The validator warns when they differ.

## `auth_flow`

| Key | Meaning |
|---|---|
| `enabled` | Generates `AuthRepository`, the adapter, and wires `onUnauthorized` |
| `token_storage.{token_key, refresh_token_key, user_key}` | Storage keys (*auth_token*, *refresh_token*, *user_profile*) |
| `login.endpoint` **req** | Endpoint name |
| `login.{token_path, refresh_token_path, user_path}` | Dotted JSON paths into the login response (*token*, *refresh_token*, *user*) |
| `login.redirect_route` | Where `auth_form` login screens go on success (*home_route*) |
| `register.{endpoint, redirect_route}` | Enables `register(...)` and `auth_action: register`; success goes to `redirect_route` (*login_route*), or home if the API returned a token |
| `refresh.{enabled, endpoint, on_401}` | `on_401: true` makes the client call `refreshSession()` once and retry |
| `logout.endpoint` | Called best-effort; local storage is always cleared |
| `social_login.<provider>.{enabled, endpoint, client_id}` | Generates `loginWith<Provider>(...)`; the endpoint must take the token as its params |
| `routes.{login_route, home_route, onboarding_route}` | Used by router guards (*/login*, */home*) |
| `check_auth_on_start` | Call `checkAuth()` when `GeneratedApp` starts |
| `redirect_if_not_authenticated` | Router guard: unauthenticated users are sent to `login_route` (*true*) |

## `error_handling`

```yaml
422: { exception: ValidationException, errors_path: errors }
429: { exception: RateLimitException, retry_after_path: retry_after }
401: { exception: UnauthorizedException, message: "Authentication required" }
400: { exception: BadRequestException, message_path: error.message }
```

| Key | Meaning |
|---|---|
| `exception` | Class name (extends `ApiException`) |
| `message` | Fixed message; wins over the response body |
| `message_path` | Dotted path to the message in the body |
| `errors_path` | Adds `final dynamic errors` read from this path |
| `retry_after_path` | Adds `final int? retryAfter` read from this path |

Message resolution when no fixed `message` is set: `message_path` → body `message` → `error` → `detail` → `HTTP <status>`.
Statuses without an entry map to plain `ApiException`. `NetworkException` is always generated.

## `pagination`

Defaults for `paginated_list` screens: `default_limit` (*20*), `limit_param` (*limit*), `page_param`
(*page*), `offset_param` (*offset*). A screen only passes parameters its endpoint actually declares
under `query_params`. Page- and offset-based schemes are supported; cursor pagination is not.

## `api_sources` and `graphql`

See [importers](importers.md).

## `endpoints`

```yaml
endpoints:
  getWebsite:
    path: /api/websites/{id}
    method: GET                 # GET POST PUT PATCH DELETE (default GET)
    auth: bearer                # an auth_profiles key (default guest)
    path_params:  { id: int }   # every {placeholder} must be declared
    query_params: { q: "String?" }
    body_params:  { name: String, logo: File }   # File => multipart/form-data
    schema: { ... }             # OR mock_response: { ... }
```

* The key is the Dart method name (camel-cased).
* **Param types**: `String int double bool DateTime File num`, `List<T>`, `Map<String, dynamic>`.
* **Response** (first match wins): `schema:` → `mock_response:` → none (`Future<void>`).
* `enabled: false` removes an *imported* endpoint of the same name.
* `generation_mode` is obsolete (live probing was removed) and ignored; `generation_mode: live` is an error.

### `schema:` grammar

| You write | Dart |
|---|---|
| `String` `int` `double` `num` `bool` `DateTime` | same |
| `Map` | `Map<String, dynamic>` |
| `"String?"` | nullable |
| `List<int>` or `[ <schema> ]` | list |
| nested map `{ a: int }` | generated class named `<Endpoint>Response<Path>` |
| anything else | `dynamic` |

### `mock_response:` inference

`int`/`double`/`bool`/`String` → same · ISO-8601 strings → `DateTime` · objects → classes · lists → `List<first element type>`
(empty list → `List<dynamic>`) · `null` → `dynamic`. All fields are non-null unless the sample was `null` or
`nullable_by_default: true`. Prefer `schema:` when optionality matters.

## `ui_config`

See [screens](screens.md).
