import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:spacepad/models/display_data_model.dart';
import 'package:spacepad/services/led/room_led_driver.dart';

class QbicLedDriver extends RoomLedDriver {
  QbicLedDriver({
    String password = defaultPassword,
    http.Client Function()? clientFactory,
    this.timeout = const Duration(seconds: 2),
  })  : _password = password,
        _clientFactory = clientFactory ?? http.Client.new;

  static const defaultPassword = '12345678';
  static final _baseUri = Uri.parse('http://localhost:8080');
  static final _model = RegExp(r'^(qbic)?td(1050|1060)(slim|pro)?$');

  static bool supportsModel(String model) =>
      _model.hasMatch(model.toLowerCase().replaceAll(RegExp(r'[\s_-]'), ''));

  final String _password;
  final http.Client Function() _clientFactory;
  final Duration timeout;

  String? _authorization;
  String? _refreshToken;
  List<String>? _leds;

  @override
  String get name => 'qbic';

  @override
  QbicLedDriver forDisplay(DisplayDataModel data) {
    final override = data.qbicLedPassword;
    final password =
        override == null || override.isEmpty ? defaultPassword : override;
    if (password == _password) return this;

    return QbicLedDriver(
        password: password, clientFactory: _clientFactory, timeout: timeout);
  }

  @override
  Future<void> setState(RoomLedState state) async {
    final client = _clientFactory();
    try {
      final leds = _leds ??= await _listLeds(client);
      final body = jsonEncode(
          {'red': state.red, 'green': state.green, 'blue': state.blue});
      for (final led in leds) {
        await _authorized(client, 'POST', ['v1', 'led', led], body);
      }
    } finally {
      // Closing also aborts a timed-out request before the next color is sent.
      client.close();
    }
  }

  Future<List<String>> _listLeds(http.Client client) async {
    final response = await _authorized(client, 'GET', ['v1', 'led']);
    final results = _readObject(response)['results'];
    if (results is! List) {
      throw const FormatException('Invalid Qbic LED list.');
    }
    final leds =
        results.whereType<String>().where((name) => name.isNotEmpty).toList();
    if (leds.isEmpty) {
      throw HttpException('Qbic panel reports no LEDs.',
          uri: _uri(['v1', 'led']));
    }
    return leds;
  }

  Future<http.Response> _authorized(
    http.Client client,
    String method,
    List<String> path, [
    String? body,
  ]) async {
    _authorization ??= await _authenticate(client);
    var response = await _send(client, method, path, body, _authorization);
    if (response.statusCode == HttpStatus.unauthorized) {
      _authorization = await _authenticate(client);
      response = await _send(client, method, path, body, _authorization);
    }
    _ensureSuccess(response, path);
    return response;
  }

  Future<String> _authenticate(http.Client client) async {
    _authorization = null;
    final refreshToken = _refreshToken;
    _refreshToken = null;
    if (refreshToken != null) {
      final response = await _requestToken(client,
          {'grant_type': 'refresh_token', 'refresh_token': refreshToken});
      if (_isSuccess(response)) return _readToken(response);
    }
    final response = await _requestToken(client,
        {'grant_type': 'password', 'username': 'admin', 'password': _password});
    _ensureSuccess(response, ['v1', 'oauth2', 'token']);
    return _readToken(response);
  }

  Future<http.Response> _requestToken(
          http.Client client, Map<String, String> grant) =>
      _send(client, 'POST', ['v1', 'oauth2', 'token'], jsonEncode(grant), null);

  String _readToken(http.Response response) {
    final data = _readObject(response);
    final accessToken = data['access_token'];
    if (accessToken is! String || accessToken.isEmpty) {
      throw HttpException('Qbic token response has no access token.',
          uri: _uri(['v1', 'oauth2', 'token']));
    }
    final refreshToken = data['refresh_token'];
    _refreshToken = refreshToken is String ? refreshToken : null;
    final tokenType = data['token_type'];
    return '${tokenType is String ? tokenType : 'Bearer'} $accessToken';
  }

  Future<http.Response> _send(http.Client client, String method,
      List<String> path, String? body, String? authorization) {
    final request = http.Request(method, _uri(path))
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json';
    if (authorization != null) request.headers['Authorization'] = authorization;
    if (body != null) request.body = body;
    return client.send(request).then(http.Response.fromStream).timeout(timeout);
  }

  Uri _uri(List<String> path) => _baseUri.replace(pathSegments: path);

  static Map<String, dynamic> _readObject(http.Response response) {
    try {
      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      // The decoder includes the response body in its error, even for tokens.
      throw const FormatException('Qbic API returned invalid JSON.');
    }
    throw const FormatException('Expected an object from the Qbic API.');
  }

  static bool _isSuccess(http.Response response) =>
      response.statusCode >= 200 && response.statusCode < 300;

  void _ensureSuccess(http.Response response, List<String> path) {
    if (_isSuccess(response)) return;
    throw HttpException(
      'Qbic API returned HTTP ${response.statusCode}',
      uri: _uri(path),
    );
  }
}
