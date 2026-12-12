import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/backend_client.dart';
import 'data/account_api.dart';

/// Faz o login com o Google e devolve o idToken. Injetado para os testes.
typedef GoogleIdTokenProvider = Future<String?> Function(String serverClientId);

Future<void>? _googleInit;

/// Login do Google Sign-In (Android/iOS). Null se o usuário cancelar.
Future<String?> defaultGoogleIdToken(String serverClientId) async {
  final google = GoogleSignIn.instance;
  // initialize só pode ser chamado uma vez por execução do app.
  await (_googleInit ??= google.initialize(serverClientId: serverClientId));
  if (!google.supportsAuthenticate()) {
    throw const BackendException('O login com Google não está disponível neste aparelho.');
  }
  try {
    final account = await google.authenticate();
    return account.authentication.idToken;
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled) return null;
    throw BackendException('Não foi possível entrar com o Google (${e.code.name}).');
  }
}

/// Conta do usuário no Lido: token salvo no aparelho e dados básicos.
class AccountController extends ChangeNotifier {
  AccountController(this.prefs, this.client, {AccountApi? api, GoogleIdTokenProvider? googleIdToken})
    : api = api ?? AccountApi(client),
      _googleIdToken = googleIdToken ?? defaultGoogleIdToken {
    _token = prefs.getString(_kToken);
    final expires = DateTime.tryParse(prefs.getString(_kExpires) ?? '');
    if (_token != null && expires != null && expires.isBefore(DateTime.now())) _token = null;
    try {
      _user = AccountUser.fromJson(jsonDecode(prefs.getString(_kUser) ?? 'null'));
    } on FormatException {
      _user = null;
    }
    if (_user == null) _token = null;
    client.accessToken = () => _token;
    client.onSessionExpired = () => unawaited(signOut(expired: true));
  }

  static const _kToken = 'account.token';
  static const _kExpires = 'account.expiresAt';
  static const _kUser = 'account.user';

  final SharedPreferences prefs;
  final BackendClient client;
  final AccountApi api;
  final GoogleIdTokenProvider _googleIdToken;

  String? _token;
  AccountUser? _user;
  AuthProviders? _providers;
  bool _expired = false;

  bool get signedIn => _token != null && _user != null;
  AccountUser? get user => _user;
  String? get token => _token;

  /// A sessão caiu sozinha (token vencido ou recusado): a tela de conta avisa.
  bool get sessionExpired => _expired;

  /// Null enquanto não perguntou ao servidor.
  AuthProviders? get providers => _providers;

  Future<AuthProviders?> loadProviders() async {
    try {
      _providers = await api.providers();
      notifyListeners();
    } on BackendException {
      // Servidor dormindo ou sem banco: o botão do Google fica escondido.
    }
    return _providers;
  }

  Future<void> register({required String email, required String password, required String name}) async =>
      _save(await api.register(email.trim(), password, name.trim()));

  Future<void> signIn({required String email, required String password}) async =>
      _save(await api.login(email.trim(), password));

  /// Devolve false se o usuário cancelou.
  Future<bool> signInWithGoogle() async {
    final providers = _providers ?? await loadProviders();
    final clientId = providers?.googleClientId;
    if (providers?.google != true || clientId == null) {
      throw const BackendException('O login com Google ainda não foi ativado no servidor.');
    }
    final idToken = await _googleIdToken(clientId);
    if (idToken == null) return false;
    await _save(await api.google(idToken));
    return true;
  }

  Future<void> signOut({bool expired = false}) async {
    if (!signedIn) return;
    _token = null;
    _user = null;
    _expired = expired;
    await prefs.remove(_kToken);
    await prefs.remove(_kExpires);
    await prefs.remove(_kUser);
    if (!expired) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Não entrou com o Google, ou plugin ausente (testes/desktop).
      }
    }
    notifyListeners();
  }

  Future<void> deleteAccount() async {
    await api.deleteAccount();
    await signOut();
  }

  Future<void> _save(AuthResult result) async {
    _token = result.token;
    _user = result.user;
    _expired = false;
    await prefs.setString(_kToken, result.token);
    await prefs.setString(_kExpires, result.expiresAt.toIso8601String());
    await prefs.setString(_kUser, jsonEncode(result.user.toJson()));
    notifyListeners();
  }
}
