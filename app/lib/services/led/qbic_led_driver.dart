import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:spacepad/services/led/room_led_driver.dart';

/// Local REST API for the Qbic TD-1060 Slim.
///
/// Writes require an OAuth2 password-grant token for the panel's `admin`
/// user. Every LED reported by `GET /v1/led` is set to the same color.
class QbicLedDriver implements RoomLedDriver {
  QbicLedDriver({
    required String password,
    Uri? baseUri,
    http.Client Function()? clientFactory,
    this.timeout = const Duration(seconds: 2),
  })  : _password = password,
        _baseUri = baseUri ?? Uri.parse('http://localhost:8080'),
        _clientFactory = clientFactory ?? http.Client.new;

  static const username = 'admin';

  final String _password;
  final Uri _baseUri;
  final http.Client Function() _clientFactory;
  final Duration timeout;

  String? _authorization;
  String? _refreshToken;
  List<String>? _leds;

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
    final results = (jsonDecode(response.body) as Map)['results'];
    final leds = [
      for (final name in results as List)
        if (name is String && name.isNotEmpty) name
    ];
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
    final response = await _requestToken(client, {
      'grant_type': 'password',
      'username': username,
      'password': _password
    });
    _ensureSuccess(response, ['v1', 'oauth2', 'token']);
    return _readToken(response);
  }

  Future<http.Response> _requestToken(
          http.Client client, Map<String, String> grant) =>
      _send(client, 'POST', ['v1', 'oauth2', 'token'], jsonEncode(grant), null);

  String _readToken(http.Response response) {
    final data = jsonDecode(response.body) as Map;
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

  static bool _isSuccess(http.Response response) =>
      response.statusCode >= 200 && response.statusCode < 300;

  void _ensureSuccess(http.Response response, List<String> path) {
    if (_isSuccess(response)) return;
    String? detail;
    try {
      final data = jsonDecode(response.body);
      if (data is Map && data['detail'] is String) detail = data['detail'];
    } on FormatException {
      // Non-JSON error body; the status code is enough.
    }
    // Never include request bodies here: token requests carry the password.
    throw HttpException(
      'Qbic API returned HTTP ${response.statusCode}'
      '${detail == null ? '' : ': $detail'}',
      uri: _uri(path),
    );
  }
}
