# Troubleshooting

## Validation messages

| Message | Fix |
|---|---|
| `Invalid YAML … While parsing a flow mapping, expected ',' or '}'` | Quote values with braces in `{ ... }` maps: `value: "${API_KEY}"`, `path: "/users/{id}"` |
| `endpoints.x.auth "y" is not defined under auth_profiles` | Add the profile or fix the name |
| `generation_mode: live is not supported` | Replace with `schema:` or `mock_response:`; see [configuration](configuration.md#endpoints) |
| `path uses {id} but path_params.id is missing` | Declare `path_params: { id: int }` |
| `bearer.token.storage_key … differs from … token_key` | Make both keys identical; otherwise requests send no token |
| `A screen with route /login is required` | Add an `auth_form` screen at `auth_flow.routes.login_route` |
| `… is not a field of the list item` | The `item_card`/placeholder names a field missing from the model; check `data_path` and the response schema |
| `graphql: field "x" does not exist on type T` | The selection set doesn't match the SDL |
| `… is not a supported option and is ignored` (warning) | Typo or an option from an older draft (`use_freezed`, `json_serializable`, …); remove it |

## Runtime

* **`dotenv` not initialised / `NotInitializedError`**: call `await dotenv.load()` before `runApp`, and list `.env` under `flutter: assets:`.
* **Authenticated requests carry no token**: `bearer.token.storage_key` ≠ `auth_flow.token_storage.token_key` (see above).
* **"Register AppContainer.instance.socialTokenProviders['google'] first"**: social buttons need your token callback; see [screens](screens.md#auth_form).
* **Uploads aren't retried**: intentional; `FormData` streams can't be re-sent.
* **Offline detection errors**: `enable_connectivity_check` needs `connectivity_plus` ≥ 6 (list-returning `checkConnectivity`).

## Known limitations

* Cursor-based pagination is not generated (page/offset only).
* OpenAPI: `oneOf`/`anyOf` of several types → `dynamic`; header parameters and external `$ref`s are not generated (you get a warning); enums → `String`; model names derive from endpoints, not `$ref` names; non-object request bodies are skipped.
* Postman: v2.1 only; raw bodies must be JSON objects.
* GraphQL: no subscriptions, no introspection JSON, no named fragments.
* Generated model `==` compares `Map` fields by reference (lists are compared deeply).
* Screens are generic scaffolds that read JSON maps; for custom UI use the services/adapters directly.
* Generating requires Dart ≥ 3.13.
