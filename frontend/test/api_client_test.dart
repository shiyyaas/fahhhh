import 'package:flutter_test/flutter_test.dart';

import 'support/fake_dio_adapter.dart';

void main() {
  test(
    'getAllPages follows totalPages and combines every page in order',
    () async {
      final adapter = FakeDioAdapter((request) {
        final page = request.queryParameters['page'] as int;
        return {
          'success': true,
          'page': page,
          'totalPages': 3,
          'items': ['item-$page-a', 'item-$page-b'],
        };
      });

      final items = await apiClientWith(adapter).getAllPages(
        '/things',
        listKey: 'items',
        errorMessage: 'Unable to load',
      );

      expect(items, [
        'item-1-a',
        'item-1-b',
        'item-2-a',
        'item-2-b',
        'item-3-a',
        'item-3-b',
      ]);
      expect(adapter.requests.map((r) => r.queryParameters['page']), [1, 2, 3]);
      expect(
        adapter.requests.every((r) => r.queryParameters['limit'] == 100),
        true,
      );
    },
  );

  test(
    'getAllPages stops after one request when totalPages is absent',
    () async {
      final adapter = FakeDioAdapter(
        (_) => {
          'success': true,
          'items': ['only'],
        },
      );

      final items = await apiClientWith(adapter).getAllPages(
        '/things',
        listKey: 'items',
        errorMessage: 'Unable to load',
      );

      expect(items, ['only']);
      expect(adapter.requests.length, 1);
    },
  );

  test('getAllPages surfaces the backend message when a page fails', () async {
    final adapter = FakeDioAdapter(
      (_) => {'success': false, 'message': 'Forbidden'},
    );

    expect(
      apiClientWith(adapter).getAllPages(
        '/things',
        listKey: 'items',
        errorMessage: 'Unable to load',
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Forbidden'),
        ),
      ),
    );
  });
}
