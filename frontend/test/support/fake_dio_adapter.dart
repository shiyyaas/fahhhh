import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fahhhh/core/network/api_client.dart';

typedef FakeResponder = Object? Function(RequestOptions request);

class FakeDioAdapter implements HttpClientAdapter {
  final FakeResponder respond;
  final List<RequestOptions> requests = [];

  final int Function(RequestOptions request)? statusCode;

  FakeDioAdapter(this.respond, {this.statusCode});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(respond(options)),
      statusCode?.call(options) ?? 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ApiClient apiClientWith(FakeDioAdapter adapter, {SharedPreferences? prefs}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
  dio.httpClientAdapter = adapter;
  FlutterSecureStorage.setMockInitialValues({});
  return ApiClient(customDio: dio, prefs: prefs);
}
