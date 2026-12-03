import 'package:flutter_api_gen/src/schema.dart';
import 'package:test/test.dart';

void main() {
  group('SchemaBuilder from mock_response', () {
    test('builds nested models, lists and DateTime', () {
      final sb = SchemaBuilder();
      final r = sb.fromMock('GetAnalyticsResponse', {
        'website_id': 1,
        'metrics': {'bounce_rate': 42.5},
        'tags': ['a'],
        'created_at': '2024-01-01T00:00:00Z',
      });
      expect(r.dartType, 'GetAnalyticsResponse');
      expect(
        sb.models.keys,
        containsAll(['GetAnalyticsResponse', 'GetAnalyticsResponseMetrics']),
      );
      final f = sb.models['GetAnalyticsResponse']!.fields;
      expect(f.firstWhere((x) => x.name == 'createdAt').type, 'DateTime');
      expect(f.firstWhere((x) => x.name == 'tags').type, 'List<String>');
      expect(f.firstWhere((x) => x.name == 'websiteId').type, 'int');
    });

    test('root list of objects parses with map/toList', () {
      final sb = SchemaBuilder();
      final r = sb.fromMock('Items', [
        {'id': 1},
      ]);
      expect(r.dartType, 'List<ItemsItem>');
      expect(r.parseExpr, contains('ItemsItem.fromJson'));
    });

    test('nullable_by_default and null values', () {
      final sb = SchemaBuilder(nullableByDefault: true);
      sb.fromMock('X', {'a': 1});
      expect(sb.models['X']!.fields.single.nullable, isTrue);
      final sb2 = SchemaBuilder();
      sb2.fromMock('Y', {'a': null, 'b': 1});
      final fs = sb2.models['Y']!.fields;
      expect(fs.firstWhere((x) => x.name == 'a').type, 'dynamic');
      expect(fs.firstWhere((x) => x.name == 'b').nullable, isFalse);
    });

    test('snake_case_to_camel can be disabled', () {
      final sb = SchemaBuilder(snakeToCamel: false);
      sb.fromMock('X', {'created_at': 1});
      expect(sb.models['X']!.fields.single.name, 'created_at');
    });
  });

  group('SchemaBuilder from explicit schema', () {
    test('honours ? suffix, List<> and nested maps', () {
      final sb = SchemaBuilder();
      sb.fromSchema('Login', {
        'role': 'String?',
        'id': 'int',
        'tags': 'List<String>',
        'user': {'name': 'String'},
        'maybe': {
          '__nullable__': {'a': 'int'},
        },
      });
      final f = sb.models['Login']!.fields;
      expect(f.firstWhere((x) => x.name == 'role').nullable, isTrue);
      expect(f.firstWhere((x) => x.name == 'id').nullable, isFalse);
      expect(f.firstWhere((x) => x.name == 'tags').type, 'List<String>');
      expect(f.firstWhere((x) => x.name == 'maybe').nullable, isTrue);
      expect(sb.models.keys, contains('LoginUser'));
    });

    test('resolvePath / fieldsAt follow model fields', () {
      final sb = SchemaBuilder();
      final r = sb.fromSchema('P', {
        'data': [
          {'id': 'int', 'name': 'String'},
        ],
        'meta': {'total': 'int'},
      });
      expect(
        sb
            .fieldsAt(r.ty, 'data', listElement: true)!
            .map((f) => f.jsonKey)
            .toList(),
        equals(['id', 'name']),
      );
      expect(sb.fieldsAt(r.ty, 'meta')!.single.jsonKey, 'total');
      expect(sb.resolvePath(r.ty, 'nope'), isNull);
    });
  });
}
