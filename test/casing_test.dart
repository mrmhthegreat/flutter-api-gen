import 'package:flutter_api_gen/src/casing.dart';
import 'package:test/test.dart';

void main() {
  group('casing', () {
    test('camel / pascal / snake', () {
      expect(camel('created_at'), 'createdAt');
      expect(camel('X-Request-Id'), 'xRequestId');
      expect(pascal('getUserWebsites'), 'GetUserWebsites');
      expect(snake('WebsitesListScreen'), 'websites_list_screen');
    });
    test('dartIdent avoids reserved words and leading digits', () {
      expect(dartIdent('class'), 'classValue');
      expect(dartIdent('2fa'), 'n2fa');
      expect(dartIdent('created_at'), 'createdAt');
      expect(dartIdent('created_at', convert: false), 'created_at');
    });
  });
}
