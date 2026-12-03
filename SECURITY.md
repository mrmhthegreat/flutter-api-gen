# Security policy

## Reporting

Please report vulnerabilities **privately** (GitHub *Security → Report a vulnerability*, or email the maintainers) rather than in a public issue. We aim to acknowledge within 3 working days.

## Design notes relevant to security

* Secrets are never read at generation time. `"${VAR}"` becomes a runtime `dotenv.env['VAR']` lookup, so API keys/signing secrets don't land in generated source. Do not commit your `.env`.
* Anything compiled into a mobile app can be extracted. Treat HMAC secrets and API keys shipped in the client as *public to determined users*; use them for attribution/rate-limiting, not as real authentication.
* Tokens are stored via `flutter_secure_storage` by default; `shared_preferences` is **not encrypted**, choose it only for low-sensitivity apps.
* The generator fetches a spec over the network only when you configure an `http(s)://` OpenAPI/Postman source. Prefer pinned local files in CI.
