# Example

`app.yaml` exercises every feature: OpenAPI + Postman imports, GraphQL (typed from `docs/schema.graphql`),
all auth profiles, social login, and seven screens.

```bash
dart run ../bin/apigen.dart validate -c app.yaml
dart run ../bin/apigen.dart generate -c app.yaml -o /tmp/generated
```

Fixtures in `docs/`: `openapi.yaml`, `my_api.postman_collection.json`, `dev.postman_environment.json`, `schema.graphql`.
Paths in `app.yaml` are relative to the config file.
