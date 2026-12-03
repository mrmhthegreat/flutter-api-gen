# Screens

Enable with `generation.generate_screens: true` and describe screens under `ui_config.screens`.
Run the result with `runApp(const GeneratedApp());`.

```yaml
ui_config:
  theme: { primary_color: "#2563EB", use_material3: true, dark_mode: system }   # light | dark | system
  screens:
    - name: WebsitesListScreen       # PascalCase, unique → ui/screens/websites_list_screen.dart
      route: /websites               # unique; may contain :params
      type: paginated_list
      endpoint: listWebsites
```

Every screen is validated against your endpoints and response models **before** anything is written:
unknown endpoints, fields that don't exist in the model, bad `data_path`, missing route params,
unknown routes in `navigate(...)`, duplicate names/routes, unsupported icons… all reported at once.

A `home_route` screen is required; with auth enabled a `login_route` screen is required too
(`auth_flow.routes`, defaults `/home` and `/login`).

## Routing, guard and app shell

`routing: go_router` (default) builds a `GoRouter` with `refreshListenable: auth` and a redirect guard:
unknown status → `/splash`, unauthenticated → login, authenticated on a public route → home. Public
routes are the `auth_form` screens plus `onboarding_route`. `routing: getx` (forced by
`state_management: getx`) generates `GetPage`s and performs the same redirects in `GeneratedApp`.
Static routes are registered before parameterised ones (`/websites/create` before `/websites/:id`).
`redirect_if_not_authenticated: false` disables the guard.

Screens receive route parameters as `params` (`Map<String, String>`) and navigate through the generated
`AppNav` facade, so the same screen code works for both routers.

## Actions (the `on_tap` mini-language)

| Action | Effect |
|---|---|
| `navigate(/websites/{id})` | push route; `{id}` is read from the tapped list item (or from the current route's params elsewhere); a list refreshes when the pushed screen pops with `true` |
| `pop` | go back |
| `pop_and_refresh(/websites)` | pop with result `true` (so the previous list reloads); navigates to the path if there is nothing to pop |
| `logout` | calls `auth.logout()` then goes to the login route (needs `auth_flow`) |

Icons must come from a vetted list (`add`, `delete`, `edit`, `search`, `settings`, `home`, `logout`, `person`,
`refresh`, `share`, `web`, …; the validator prints all allowed names when you use another).

## Screen types

### `auth_form`
```yaml
- { name: LoginScreen, route: /login, type: auth_form, auth_action: login,   # login | register
    social: [google],                                                       # needs auth_flow.social_login.google
    fields: [ { param: email, input: email }, { param: password, input: password } ],  # default: all body params
    footer_links: [ { text: "Create an account", on_tap: "navigate(/register)" } ] }
```
Fields come from the login/register endpoint's `body_params`. Social buttons call
`AppContainer.instance.socialTokenProviders['google']`, a callback **you** register that returns the provider's
token (e.g. from `google_sign_in`); flutter_api_gen deliberately has no SDK dependency.

### `dashboard`
```yaml
- { name: HomeScreen, route: /home, type: dashboard, endpoint: getDashboard, pull_to_refresh: true,
    app_bar: { title: Home, actions: [ { icon: settings, on_tap: "navigate(/settings)" } ] },
    sections:
      - { widget: metric_grid, source: stats, title: Overview, fields: [total_websites] }   # fields optional
      - { widget: activity_list, source: recent_activity, title_field: type, subtitle_field: timestamp } }
```
`metric_grid` shows the scalar entries of the object at `source` as cards; `activity_list` renders a list of objects.
The endpoint must not require parameters.

### `paginated_list` / `list`
```yaml
- { name: WebsitesListScreen, route: /websites, type: paginated_list, endpoint: listWebsites,
    data_path: data, search_param: search, limit: 20, empty_text: "Nothing here yet",
    app_bar: { title: "My Websites", actions: [ { icon: add, on_tap: "navigate(/websites/create)" } ] },
    item_card: { title: name, subtitle: url, badge: status, leading: name, on_tap: "navigate(/websites/{id})" },
    swipe_delete: { endpoint: deleteWebsite, confirm: true } }
```
`paginated_list` adds infinite scroll (page or offset, per `pagination:`); `list` loads once. `data_path` is the
dotted path to the list in the response (omit when the response *is* the list). Item fields are validated
against the model. `swipe_delete` fills the delete endpoint's path param from the item's same-named field, else `id`.

### `form`
```yaml
- { name: CreateWebsiteScreen, route: /websites/create, type: form, endpoint: createWebsite,
    on_success: "pop_and_refresh(/websites)", success_message: "Created", submit_label: Save,
    fields: [ { param: name, label: "Website Name" }, { param: url, input: url },
              { param: description, input: multiline_text } ] }
```
Inputs: `text` `email` `password` `url` `number` `multiline_text` `switch`; default is inferred from the param's name and type.
Supported param types: `String`, `int`, `double`, `bool`. Required params that are not in `fields:` are an error.
Path params of the endpoint come from the route (`/websites/:id/edit`). `ApiException`s are shown inline.

### `detail`
```yaml
- { name: WebsiteDetailScreen, route: /websites/:id, type: detail, endpoint: getWebsiteById, fields: [name, url] }
```
Shows the response as key/value rows (all keys, or `fields`).

### `settings`
```yaml
- { name: SettingsScreen, route: /settings, type: settings,
    sections: [ { title: Account, items: [ { title: "Sign out", icon: logout, on_tap: logout } ] } ] }
```

## Scope

Generated screens are functional, theme-aware Material scaffolds meant to get a feature working fast and
to be a clean starting point. They intentionally read data as JSON maps (`toJson()`), so they stay generic.
For bespoke UI, use `AppContainer.instance.api` / the state-management adapter from your own widgets, or
[override the screen templates](templates.md).
