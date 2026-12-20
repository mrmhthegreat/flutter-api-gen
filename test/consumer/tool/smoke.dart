// Runtime smoke test for GENERATED code: real dio + a local HTTP server.
// Run via `dart run tool/smoke.dart` after generating into lib/generated.
import 'dart:convert';
import 'dart:io';

import 'package:consumer/generated/generated.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class MemStore implements KeyValueStore {
  final data = <String, String>{};
  bool broken = false;
  @override
  Future<String?> read(String key) async =>
      broken ? throw StateError('keystore locked') : data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
  @override
  Future<void> clear() async => data.clear();
}

var _failed = 0;
void check(bool ok, String msg) {
  if (ok) {
    stdout.writeln('  ok   $msg');
  } else {
    _failed++;
    stdout.writeln('  FAIL $msg');
  }
}

Future<void> main() async {
  const secret = 'topsecret', apiKey = 'key123';
  var validToken = 'tok1';
  var flakyHits = 0, rateHits = 0, refreshCalls = 0, refreshStatus = 200;
  String? seenApiKeyHeader;

  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((req) async {
    await utf8.decoder.bind(req).join();
    void send(
      int code,
      Object? json, [
      Map<String, String> headers = const {},
    ]) {
      req.response.statusCode = code;
      req.response.headers.contentType = ContentType.json;
      headers.forEach(req.response.headers.set);
      req.response.write(jsonEncode(json));
      req.response.close();
    }

    final authed = req.headers.value('authorization') == 'Bearer $validToken';
    switch ('${req.method} ${req.uri.path}') {
      case 'POST /api/auth/login':
        send(200, {
          'token': 'tok1',
          'refresh_token': 'r1',
          'user': {'id': 1, 'email': 'a@b.c', 'name': 'A', 'role': null},
        });
      case 'GET /api/dashboard':
        seenApiKeyHeader = req.headers.value('accept');
        authed
            ? send(200, {
                'user': {'id': 1, 'name': 'John'},
                'stats': {
                  'total_websites': 5,
                  'total_blogs': 42,
                  'total_views': 15420,
                },
                'recent_activity': [
                  {
                    'type': 'website_created',
                    'website_id': 5,
                    'timestamp': '2024-01-15T10:00:00Z',
                  },
                ],
              })
            : send(401, {'message': 'expired'});
      case 'POST /api/auth/refresh':
        refreshCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (refreshStatus != 200) {
          send(refreshStatus, {'message': 'refresh failed'});
          return;
        }
        validToken = 'tok2';
        send(200, {'token': 'tok2', 'refresh_token': 'r2'});
      case 'GET /flaky':
        flakyHits++;
        flakyHits < 3 ? send(503, {}) : send(200, {'ok': true});
      case 'GET /limited':
        rateHits++;
        rateHits == 1
            ? send(429, {'retry_after': 1}, {'retry-after': '1'})
            : send(200, {'ok': true});
      case 'POST /api/auth/register':
        send(422, {
          'message': 'Invalid',
          'errors': {
            'email': ['taken'],
          },
        });
      case 'GET /missing':
        send(404, {});
      case 'GET /api/analytics/websites/1':
        final ts = req.headers.value('x-timestamp') ?? '';
        final expected = Hmac(
          sha256,
          utf8.encode(secret),
        ).convert(utf8.encode('$apiKey|$ts')).toString();
        final ok = req.headers.value('x-api-key') == apiKey &&
            req.headers.value('x-signature') == expected &&
            ts.isNotEmpty;
        ok
            ? send(200, {
                'website_id': 1,
                'metrics': {
                  'page_views': 10,
                  'unique_visitors': 3,
                  'bounce_rate': 42.5,
                },
              })
            : send(400, {
                'error': {'message': 'bad signature'},
              });
      case 'GET /api/websites':
        send(200, {
          'data': [
            for (var i = 0; i < 3; i++)
              {
                'id': i + 1,
                'name': 'w$i',
                'url': 'https://x/$i',
                'status': 'active',
                'created_at': '2024-01-01T00:00:00Z',
              },
          ],
          'meta': {'current_page': 1, 'total_pages': 1},
        });
      default:
        send(404, {'message': 'no route ${req.uri.path}'});
    }
  });

  dotenv.env['API_BASE_URL'] = 'http://127.0.0.1:${server.port}';
  dotenv.env['API_KEY'] = apiKey;
  dotenv.env['SIGN_SECRET'] = secret;

  final store = MemStore();
  final c = AppContainer.create(storage: store);
  AppContainer.instance = c;

  stdout.writeln('auth');
  check(c.auth.status == AuthStatus.unknown, 'starts unknown');
  final ok = await c.auth.login(email: 'a@b.c', password: 'x');
  check(
    ok && c.auth.status == AuthStatus.authenticated,
    'login succeeds and authenticates',
  );
  check(
    store.data['auth_token'] == 'tok1' && store.data['refresh_token'] == 'r1',
    'tokens persisted under configured keys',
  );
  check(c.auth.user?['email'] == 'a@b.c', 'user parsed from user_path');

  stdout.writeln('models + bearer');
  final dash = await c.api.getDashboard();
  check(
    dash.stats.totalWebsites == 5 && dash.stats.totalViews == 15420,
    'nested model parsed (snake_case -> camelCase)',
  );
  check(
    dash.recentActivity.first.timestamp.year == 2024,
    'ISO string parsed to DateTime',
  );
  check(seenApiKeyHeader == 'application/json', 'global headers sent');
  final again = GetDashboardResponse.fromJson(dash.toJson());
  check(
    again == dash && again.hashCode == dash.hashCode,
    'toJson/fromJson round-trip keeps value equality (incl. lists)',
  );

  stdout.writeln('401 -> refresh -> retry');
  validToken = 'rotated-on-server';
  final dash2 = await c.api.getDashboard();
  check(
    refreshCalls == 1 &&
        store.data['auth_token'] == 'tok2' &&
        dash2.stats.totalBlogs == 42,
    'expired token refreshed once, request retried',
  );

  refreshCalls = 0;
  validToken = 'rotated-again';
  final many = await Future.wait([
    for (var i = 0; i < 5; i++) c.api.getDashboard(),
  ]);
  check(
    refreshCalls == 1 && many.length == 5,
    '5 parallel 401s share one refresh',
  );

  validToken = 'rotated-while-backend-down';
  refreshStatus = 501; // not in retry_status_codes: fails at once
  try {
    await c.api.getDashboard();
    check(false, 'should throw');
  } on ApiException catch (e) {
    check(
      e.statusCode == 401 &&
          c.auth.status == AuthStatus.authenticated &&
          store.data['refresh_token'] == 'r2',
      'a server error during refresh does not sign the user out',
    );
  }
  refreshStatus = 200;
  await c.api.getDashboard();

  store.broken = true;
  try {
    await c.api.getDashboard().timeout(const Duration(seconds: 5));
    check(false, 'should throw');
  } on ApiException catch (e) {
    check(
      e.message.contains('keystore locked'),
      'token storage failure surfaces as ApiException',
    );
  } catch (e) {
    check(false, 'token storage failure surfaces as ApiException (got $e)');
  }
  store.broken = false;

  stdout.writeln('retries');
  final sw = Stopwatch()..start();
  final flaky = await c.client.request<dynamic>('GET', '/flaky');
  check(
    flakyHits == 3 && (flaky.data as Map)['ok'] == true,
    'retries 503 with backoff until success (3 hits)',
  );
  final lim = await c.client.request<dynamic>('GET', '/limited');
  check(rateHits == 2 && lim.statusCode == 200, '429 honoured and retried');
  check(
    sw.elapsed.inMilliseconds >= 1500,
    'backoff and Retry-After delays were actually applied',
  );

  stdout.writeln('typed errors');
  try {
    await c.api.register(name: 'n', email: 'e@e.e', password: 'p');
    check(false, 'register should throw');
  } on ValidationException catch (e) {
    check(
      e.statusCode == 422 &&
          e.message == 'Invalid' &&
          (e.errors as Map)['email'] != null,
      '422 -> ValidationException with errors_path',
    );
  }
  final regOk = await c.auth.register(name: 'n', email: 'e@e.e', password: 'p');
  check(
    !regOk && c.auth.snapshot.error == 'Invalid',
    'AuthRepository surfaces ApiException message',
  );
  try {
    await c.client.request<dynamic>('GET', '/missing');
    check(false, '404 should throw');
  } on NotFoundException catch (e) {
    check(e.statusCode == 404, '404 -> NotFoundException');
  }

  stdout.writeln('custom HMAC auth profile');
  final an = await c.api.getAnalytics(websiteId: 1);
  check(
    an.metrics.pageViews == 10 && an.metrics.bounceRate == 42.5,
    'X-Signature/X-Timestamp computed correctly',
  );

  stdout.writeln('pagination controller');
  final pages = <int>[];
  final pc = PagedController<int>(
    limit: 2,
    fetch: (page, limit, search) async {
      pages.add(page);
      return page == 1 ? [1, 2] : [3];
    },
  );
  await pc.refresh();
  await pc.loadMore();
  await pc.loadMore(); // hasMore is false now: must not fetch again
  check(
    pc.items.length == 3 && !pc.hasMore && pages.length == 2,
    'loads pages until a short page, then stops',
  );
  await pc.setSearch('x');
  check(
    pages.length == 3 && pc.items.length == 2,
    'search resets and refetches',
  );

  stdout.writeln('listing through ApiService');
  final list = await c.api.listWebsites(limit: 20);
  check(
    list.data.length == 3 && list.data.first.name == 'w0',
    'OpenAPI-imported endpoint parsed into typed models',
  );

  refreshStatus = 401;
  validToken = 'revoked';
  try {
    await c.api.getDashboard();
    check(false, 'should throw');
  } on UnauthorizedException {
    check(
      c.auth.status == AuthStatus.unauthenticated && store.data.isEmpty,
      'a rejected refresh token ends the session',
    );
  }
  refreshStatus = 200;
  await c.auth.login(email: 'a@b.c', password: 'x');

  stdout.writeln('logout');
  await c.auth.logout();
  check(
    c.auth.status == AuthStatus.unauthenticated && store.data.isEmpty,
    'logout clears storage and state',
  );

  await server.close(force: true);
  stdout.writeln(
    _failed == 0
        ? '\nsmoke: all checks passed'
        : '\nsmoke: $_failed check(s) FAILED',
  );
  exit(_failed == 0 ? 0 : 1);
}
