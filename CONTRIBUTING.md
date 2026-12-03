# Contributing

Thanks for helping! Small, focused PRs with tests are easiest to review.

## Setup

```bash
dart pub get
dart analyze --fatal-infos
dart format --output=none --set-exit-if-changed lib bin test/*.dart
dart test
```

## Where things live

See [docs/architecture.md](docs/architecture.md). In short: `lib/src/**` is the generator,
`lib/templates/**` are the Jinja templates, `test/**` the suite, `test/stubs` + `test/consumer` the compile/runtime harness.

## Rules of thumb

1. **Dart computes, templates lay out.** Put logic in generator code (tested), keep templates simple.
2. **Every change to generated output needs a test**: a compile variant in `test/e2e_test.dart`, and a runtime check in `test/consumer/tool/smoke.dart` when the behaviour is pure Dart.
3. **Every new config option** is read in `generator.dart`, added to `_knownKeys` (`validator.dart`), documented in `docs/configuration.md`, and covered by a validator test.
4. **Error messages name the YAML path** and say how to fix it. Tests assert on message text.
5. **Determinism**: no timestamps, no map-order dependence, no environment reads at generation time.
6. If a template starts using a new Flutter API, extend `test/stubs/flutter` **to match the real signature**, and make sure the `flutter-compile` CI job passes.

## Commits & PRs

Conventional-ish messages (`feat:`, `fix:`, `docs:`, `test:`). Update `CHANGELOG.md` under *Unreleased*.

## Documentation site

The site is built from the Markdown in `docs/`, `README.md`, `CHANGELOG.md`, `CONTRIBUTING.md` and `SECURITY.md`
by `tool/build_docs.py` (Python 3, `markdown` + `pygments`; no CDN, works offline). It fails on any broken internal link or anchor.

```bash
pip install -r tool/requirements-docs.txt
python tool/build_docs.py            # → site/   (open site/index.html, or: python -m http.server -d site)
make docs-test                       # also runs the behavioural tests (search, theme, copy buttons) in jsdom
```

Pages and their order are listed in `PAGES` at the top of `tool/build_docs.py`: add a Markdown file there to add a page.
Write links between docs as ordinary relative `.md` links (`[x](importers.md#graphql)`); the builder rewrites them,
and links to non-doc files (e.g. `example/app.yaml`) become links to the file on GitHub.

### Publishing to GitHub Pages

1. Push the repository to GitHub (default branch `main`).
2. **Settings → Pages → Build and deployment → Source: GitHub Actions.** (one time)
3. Push to `main`: `.github/workflows/docs.yml` builds, tests and deploys. The site appears at
   `https://<user-or-org>.github.io/<repo>/`. Pull requests build and test the docs without deploying.
4. Set the real repository URL in `pubspec.yaml` (`repository:`) so local builds link correctly; CI passes the URL automatically.

## Releasing (pub.dev)

Releases are automated: pushing a version tag publishes to pub.dev and creates a GitHub Release
(`.github/workflows/publish.yml`). No tokens are stored in GitHub; pub.dev trusts the workflow through short-lived OIDC credentials.

### One-time setup

1. **Publish the first version by hand.** Automated publishing can only be enabled for a package that already exists.
   ```bash
   dart pub publish --dry-run     # check what will be uploaded (≈ 80 KB)
   dart pub publish               # signs you in with your Google account
   ```
2. On pub.dev open the package → **Admin** → **Automated publishing** → *Enable publishing from GitHub Actions*:
   * Repository: `mrmhthegreat/flutter-api-gen`
   * Tag pattern: `v{{version}}`
3. *(optional)* Require approval for releases: create a GitHub environment named `pub.dev` with required reviewers, tick
   *Require a GitHub Actions environment* on pub.dev, and uncomment `environment: pub.dev` in `publish.yml`.

### Every release

1. Bump `version:` in `pubspec.yaml` and add a matching `## <version>` section to `CHANGELOG.md`.
2. Commit and push to `main`.
3. Tag and push the tag:
   ```bash
   git tag v0.1.1 && git push origin v0.1.1
   ```

The workflow first **verifies** that the tag equals the `pubspec.yaml` version and that `CHANGELOG.md` has an entry for it, runs format,
analysis and the full test suite, and does a `dart pub publish --dry-run`. Only if all of that passes does it publish, and then it creates
the GitHub Release using the changelog section as notes. A failed check publishes nothing.

Good to know: published versions are permanent (you can *retract* but not delete); what is uploaded is controlled by `.pubignore`
(when it exists, `.gitignore` is not used, so keep both in sync); `test/package_test.dart` checks pub.dev basics (name, description length,
topics, license, changelog entry) on every CI run.
