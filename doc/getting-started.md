# Getting started

## 1. Install

```bash
dart pub global activate flutter_api_gen
```

(or add it as a dev dependency and run `dart run flutter_api_gen:apigen ...`).

## 2. Create a config

```bash
cd my_flutter_app
apigen init          # writes app.yaml, heavily commented
```

Edit it. At minimum you need `name`, an `auth_profiles` entry for every auth mode you use,
and some `endpoints` (hand-written, imported, or both).

> **YAML gotcha.** Inside `{ ... }` flow maps, `${VAR}` and `{id}` contain braces and must be
> quoted: `value: "${API_KEY}"`, `path: "/users/{id}"`. In block style (one key per line) quoting
> is optional but harmless.

## 3. Validate

```bash
apigen validate -c app.yaml
```

Output uses `✗` for errors (exit code 1) and `!` for warnings. Every problem is listed with its
YAML path, so you fix them in one pass.

## 4. Generate

```bash
apigen generate -c app.yaml            # writes output_dir (default lib/generated)
apigen generate --dry-run              # list files, write nothing
apigen generate -o lib/api --no-format # custom dir, skip `dart format`
```

It ends with the dependencies the generated code needs:

```
flutter pub add connectivity_plus crypto dio flutter_dotenv flutter_riverpod flutter_secure_storage go_router
```

Run that command once (and again when you change state management, storage or routing).

## 5. Wire it into your app

Environment variables (`${API_BASE_URL}` …) are read at runtime with `flutter_dotenv`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'generated/generated.dart';

Future<void> main() async {
  await dotenv.load();               // .env must be listed under flutter: assets: in pubspec.yaml
  runApp(const GeneratedApp());      // only if you generated screens
}
```

Without generated screens, just use the container:

```dart
final c = AppContainer.instance;
await c.auth.checkAuth();
final ok = await c.auth.login(email: 'a@b.c', password: 'secret');
final site = await c.api.getWebsiteById(id: 7);        // typed model
final data = await c.graphql.getUserDashboard(limit: 5);
```

In tests, replace the singleton: `AppContainer.instance = AppContainer.create(storage: FakeStore(), dio: fakeDio);`

### State management

`auth/auth_controller.dart` adapts `AuthRepository` to your choice. All four expose the same methods
(`checkAuth`, `login`, `register`, `loginWith<Provider>`, `logout`) and the same `AuthSnapshot`
(`status`, `loading`, `error`, `user`):

| `state_management` | Generated | Use |
|---|---|---|
| `riverpod` | `authControllerProvider` (`NotifierProvider`) | `ref.watch(authControllerProvider)` |
| `bloc` | `AuthCubit` | `BlocProvider(create: (_) => AuthCubit())` |
| `getx` | `AuthController` | `Get.put(AuthController())` |
| `provider` | `AuthProvider` | `ChangeNotifierProvider(create: (_) => AuthProvider())` |

Generated **screens** do not depend on this choice; they talk to `AuthRepository` directly.

## 6. Re-generate freely

Generated files are overwritten on every run, so never edit them by hand. To change the output,
[customise the templates](templates.md) instead.
