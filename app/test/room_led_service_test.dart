import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:spacepad/models/display_data_model.dart';
import 'package:spacepad/services/led/qbic_led_driver.dart';
import 'package:spacepad/services/led/room_led_driver.dart';
import 'package:spacepad/services/room_led_service.dart';

class RecordingLedDriver extends RoomLedDriver {
  @override
  String get name => 'recording';

  final states = <RoomLedState>[];
  Completer<void>? pending;
  bool fail = false;

  @override
  Future<void> setState(RoomLedState state) async {
    states.add(state);
    if (fail) throw const HttpException('LED API unavailable');
    await pending?.future;
  }
}

void main() {
  test('disabled service does not claim a hardware driver', () async {
    final service = RoomLedService();
    expect(service.enabled, isFalse);
    await service.setState(RoomLedState.available);
  });

  test('deduplicates accepted colors and reapplies when forced', () async {
    final driver = RecordingLedDriver();
    final service = RoomLedService(driver: driver);
    await service.setState(RoomLedState.available);
    await service.setState(RoomLedState.available);
    await service.setState(RoomLedState.available, force: true);
    expect(driver.states, [RoomLedState.available, RoomLedState.available]);
  });

  test('serializes writes and skips superseded colors, leaving LED off',
      () async {
    final driver = RecordingLedDriver()..pending = Completer<void>();
    final service = RoomLedService(driver: driver);
    final first = service.setState(RoomLedState.available);
    await Future<void>.delayed(Duration.zero);
    final obsolete = service.setState(RoomLedState.reserved);
    final last = service.setState(RoomLedState.off, force: true);
    expect(driver.states, [RoomLedState.available]);
    driver.pending!.complete();
    await Future.wait([first, obsolete, last]);
    expect(driver.states, [RoomLedState.available, RoomLedState.off]);
  });

  test('failed color is retried after cooldown; off bypasses cooldown',
      () async {
    var now = DateTime(2026);
    final driver = RecordingLedDriver()..fail = true;
    final service = RoomLedService(driver: driver, now: () => now);
    await service.setState(RoomLedState.available);
    await service.setState(RoomLedState.available);
    expect(driver.states, [RoomLedState.available]);
    now = now.add(const Duration(seconds: 30));
    await service.setState(RoomLedState.available);
    driver.fail = false;
    await service.setState(RoomLedState.off, force: true);
    expect(driver.states, [
      RoomLedState.available,
      RoomLedState.available,
      RoomLedState.off,
    ]);
  });

  test('coalescing does not lose a forced off during failure cooldown',
      () async {
    final driver = RecordingLedDriver()..fail = true;
    final service = RoomLedService(driver: driver);
    await service.setState(RoomLedState.available);
    driver.fail = false;
    final forced = service.setState(RoomLedState.off, force: true);
    final tick = service.setState(RoomLedState.off);
    await Future.wait([forced, tick]);
    expect(driver.states, [RoomLedState.available, RoomLedState.off]);
  });

  test(
      'recognizes Qbic panel models without matching unrelated Android devices',
      () {
    for (final model in [
      'TD-1050',
      'TD-1050 Pro',
      'TD-1060 Slim',
      'Qbic TD1060Slim'
    ]) {
      expect(QbicLedDriver.supportsModel(model), isTrue, reason: model);
    }
    for (final model in ['Pixel 8', 'TD-1070', 'TD-10600', '']) {
      expect(QbicLedDriver.supportsModel(model), isFalse, reason: model);
    }
  });

  test(
      'applies changed credentials on the next write, including a reset to default',
      () async {
    final passwords = <String>[];
    var writes = 0;
    final driver = QbicLedDriver(
        clientFactory: () => MockClient((request) async {
              expect(request.url.origin, 'http://localhost:8080');
              switch (request.url.path) {
                case '/v1/oauth2/token':
                  passwords.add(jsonDecode(request.body)['password'] as String);
                  return http.Response('{"access_token":"token"}', 200);
                case '/v1/led':
                  return http.Response('{"results":["front_led"]}', 200);
                case '/v1/led/front_led':
                  writes++;
                  return http.Response('{}', 200);
                default:
                  fail('Unexpected Qbic request: ${request.url.path}');
              }
            }));
    final service = RoomLedService(driver: driver);
    for (final password in [null, 'custom', 'custom', '']) {
      final data = DisplayDataModel.fromJson({
        'display': {'id': 'room', 'name': 'Room'},
        'events': [],
        if (password != null) 'qbic_led_password': password,
      });
      expect(data.toJson(), isNot(contains('qbic_led_password')));
      service.configure(data);
      await service.setState(RoomLedState.available);
    }
    expect(passwords, ['12345678', 'custom', '12345678']);
    expect(writes, 3);
  });

  group('QbicLedDriver', () {
    late List<String> log;
    late Map<String, dynamic>? Function(http.Request) override;

    http.Client panel() => MockClient((request) async {
          final auth = request.headers['Authorization'];
          log.add('${request.method} ${request.url.path} ${auth ?? '-'}');
          expect(request.url.origin, 'http://localhost:8080');
          expect(request.followRedirects, isFalse);
          final custom = override(request);
          if (custom != null) {
            return http.Response(jsonEncode(custom['body']), custom['code']);
          }
          if (request.url.path == '/v1/oauth2/token') {
            final grant = jsonDecode(request.body) as Map;
            final ok = grant['grant_type'] == 'password'
                ? grant['username'] == 'admin' && grant['password'] == 'secret'
                : grant['refresh_token'] == 'r1';
            return ok
                ? http.Response(
                    jsonEncode({
                      'access_token': 't${log.length}',
                      'refresh_token': 'r1',
                      'token_type': 'Bearer',
                    }),
                    200)
                : http.Response(
                    jsonEncode({
                      'detail':
                          'Invalid_client, make sure username and password is correct.'
                    }),
                    400);
          }
          if (auth == null) {
            return http.Response(
                jsonEncode({
                  'detail': 'Invalid client. Authentication credentials '
                      'were not provided.'
                }),
                401);
          }
          if (request.url.path == '/v1/led') {
            return http.Response(
                jsonEncode({
                  'results': ['front_led', 'side_led']
                }),
                200);
          }
          expect(jsonDecode(request.body), {'red': 255, 'green': 0, 'blue': 0});
          return http.Response('{}', 200);
        });

    setUp(() {
      log = [];
      override = (_) => null;
    });

    test('logs in, discovers LEDs and reuses the token', () async {
      final driver = QbicLedDriver(password: 'secret', clientFactory: panel);
      await driver.setState(RoomLedState.reserved);
      await driver.setState(RoomLedState.reserved);
      expect(log, [
        'POST /v1/oauth2/token -',
        'GET /v1/led Bearer t1',
        'POST /v1/led/front_led Bearer t1',
        'POST /v1/led/side_led Bearer t1',
        'POST /v1/led/front_led Bearer t1',
        'POST /v1/led/side_led Bearer t1',
      ]);
    });

    test('refreshes an expired token and retries once', () async {
      final driver = QbicLedDriver(password: 'secret', clientFactory: panel);
      await driver.setState(RoomLedState.reserved);
      var expired = true;
      override = (request) {
        if (expired && request.headers['Authorization'] == 'Bearer t1') {
          expired = false;
          return {
            'code': 401,
            'body': {'detail': 'Invalid Authorization'}
          };
        }
        return null;
      };
      log.clear();
      await driver.setState(RoomLedState.reserved);
      expect(log, [
        'POST /v1/led/front_led Bearer t1',
        'POST /v1/oauth2/token -',
        'POST /v1/led/front_led Bearer t2',
        'POST /v1/led/side_led Bearer t2',
      ]);
    });

    test('reports rejected credentials without leaking the password', () async {
      final driver = QbicLedDriver(password: 'wrong', clientFactory: panel);
      await expectLater(
        driver.setState(RoomLedState.reserved),
        throwsA(isA<HttpException>()
            .having((e) => e.message, 'message', contains('HTTP 400'))
            .having((e) => e.toString(), 'text', isNot(contains('wrong')))),
      );
    });

    test('times out and closes the client', () async {
      final client =
          ClosingMockClient((_) => Completer<http.Response>().future);
      final driver = QbicLedDriver(
          password: 'secret',
          clientFactory: () => client,
          timeout: const Duration(milliseconds: 10));
      await expectLater(driver.setState(RoomLedState.available),
          throwsA(isA<TimeoutException>()));
      expect(client.closed, isTrue);
    });

    test('malformed token responses never include the response body in errors',
        () async {
      final driver = QbicLedDriver(
        clientFactory: () => MockClient(
            (_) async => http.Response('{"access_token":"sensitive"', 200)),
      );
      await expectLater(
          driver.setState(RoomLedState.off),
          throwsA(isA<FormatException>().having(
              (e) => e.toString(), 'message', isNot(contains('sensitive')))));
    });
  });
}

class ClosingMockClient extends MockClient {
  ClosingMockClient(super.fn);

  bool closed = false;

  @override
  void close() {
    closed = true;
    super.close();
  }
}
