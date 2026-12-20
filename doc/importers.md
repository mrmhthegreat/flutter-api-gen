# Importers

Importers turn existing API descriptions into `endpoints:`. They run **offline** (file paths) or
fetch the spec once at generation time (`http(s)://` URLs). Imported endpoints are merged **under**
your `endpoints:`; a key you write wins, `enabled: false` removes an imported endpoint:

```yaml
endpoints:
  listWebsites: { auth: guest }        # only auth overridden; path, params, schema stay imported
  deleteWebsite: { enabled: false }    # drop it
```

Warnings from importers are shown by `validate` and `generate`.

## OpenAPI 3.x / Swagger 2.0

```yaml
api_sources:
  openapi:
    enabled: true
    source: ./docs/openapi.yaml       # JSON or YAML, file or URL
    include_tags: [websites]          # [] = all operations
    exclude_operations: [health]      # by operationId or generated name
    auth_map: { BearerAuth: bearer }  # security scheme name -> your auth profile
    default_auth: bearer              # when a scheme can't be mapped
```

| OpenAPI | Becomes |
|---|---|
| `operationId` (else `<method> <path>`) | Endpoint / method name (de-duplicated with `2`, `3`…) |
| `parameters` (path, query; path-item level included) | `path_params`, `query_params` (`?` unless `required`) |
| `requestBody` (`json`, `multipart/form-data`, `x-www-form-urlencoded`) / Swagger `body`, `formData` | `body_params` (`format: binary` / `type: file` → `File`) |
| `anyOf`/`oneOf` of one type and `null`, `type: [X, "null"]` | The type, nullable |
| `200` → `201` → `202` → `default` → first `2xx` response schema | `schema:` (`$ref`/`allOf` resolved; recursion cut to `Map`) |
| `security` | `auth:`: explicit `auth_map` → a profile named like the scheme → by scheme type (`http bearer`/`oauth2` → `bearer`, `basic`, `apiKey` → `api_key`) → `default_auth`. No security → `guest` |

Notes: properties not in `required` become nullable · `date`/`date-time` → `DateTime` · `enum` → `String` ·
other `oneOf`/`anyOf` → `dynamic` · a name used by both the path and the body becomes `id` and `bodyId` ·
required header parameters and external `$ref`s produce a warning · non-object request bodies are skipped with a warning (declare
`body_params` yourself) · model class names derive from the endpoint, not from `$ref` names.

## Postman Collection v2.1

```yaml
api_sources:
  postman:
    enabled: true
    collection: ./docs/my_api.postman_collection.json
    environment: ./docs/dev.postman_environment.json   # resolves {{vars}} in paths
    default_auth: bearer
```

* Folders are flattened; the request name becomes the method name.
* Path variables `:id` → `{id}` (`int` if the example value is numeric); enabled query params → optional.
* Bodies: raw **JSON objects** (types from values), `formdata` (`file` → `File`), `urlencoded`.
* The first saved example response (if valid JSON) becomes `mock_response`.
* Auth: request → folder → collection (`bearer`, `basic`, `apikey`, `noauth` → `guest`), then `default_auth`.
* Unresolved `{{variables}}` in paths produce a warning.

## GraphQL

```yaml
graphql:
  enabled: true
  endpoint: /graphql
  schema_source: ./docs/schema.graphql      # SDL file (introspection JSON is not supported)
  operations:
    getUserDashboard:
      auth: bearer
      document: |
        query GetUserDashboard($limit: Int = 10) {
          me { id name email }
          websites(limit: $limit) { id name url status }
        }
```

Generates `GraphqlService.getUserDashboard({int limit = 10})`. Behaviour:

* **Variables → typed parameters**: `Int`→`int`, `Float`→`double`, `String`/`ID`/enums→`String`, `Boolean`→`bool`,
  lists → `List<…>`, input objects → `Map<String, dynamic>`. `!` without default → `required`; a default
  literal becomes the Dart default; otherwise optional (`T?`, omitted when null).
* **Response models from the SDL + selection set**: `me { id name email }` yields a class with exactly those fields;
  nullability follows `!`; custom scalars named like `Date*`/`*Time*` → `DateTime`, other scalars → `dynamic`;
  aliases are honoured; inline fragments are flattened; unions → `dynamic`.
* Without `schema_source`, use `schema:` or `mock_response:` per operation; otherwise the result is `Map<String, dynamic>`.
* The service throws `GraphqlException` (an `ApiException`) when the response has `errors`.
* **Not supported**: subscriptions, introspection JSON, named fragments (the field degrades to `Map` with a warning).
* A selection of a field that doesn't exist in the SDL is a validation error with the field path.
