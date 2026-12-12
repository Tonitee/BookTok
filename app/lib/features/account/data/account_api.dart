import '../../../core/backend_client.dart';

/// Conta no servidor do Lido.
class AccountUser {
  const AccountUser({
    required this.id,
    required this.name,
    this.email,
    this.hasPassword = false,
    this.hasGoogle = false,
  });

  final String id;
  final String name;
  final String? email;
  final bool hasPassword;
  final bool hasGoogle;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'hasPassword': hasPassword,
    'hasGoogle': hasGoogle,
  };

  static AccountUser? fromJson(Object? json) {
    if (json is! Map || json['id'] == null) return null;
    return AccountUser(
      id: '${json['id']}',
      name: json['name'] as String? ?? '',
      email: json['email'] as String?,
      hasPassword: json['hasPassword'] as bool? ?? false,
      hasGoogle: json['hasGoogle'] as bool? ?? false,
    );
  }
}

class AuthResult {
  const AuthResult(this.token, this.expiresAt, this.user);
  final String token;
  final DateTime expiresAt;
  final AccountUser user;

  static AuthResult fromJson(Map<String, Object?> json) => AuthResult(
    json['token'] as String,
    DateTime.tryParse(json['expiresAt'] as String? ?? '') ?? DateTime.now().add(const Duration(days: 30)),
    AccountUser.fromJson(json['user'])!,
  );
}

/// Formas de entrar que o servidor aceita agora.
class AuthProviders {
  const AuthProviders({this.google = false, this.googleClientId});
  final bool google;
  final String? googleClientId;
}

class AccountApi {
  const AccountApi(this.client);
  final BackendClient client;

  Future<AuthResult> register(String email, String password, String name) async => AuthResult.fromJson(
    await client.postJson('/api/auth/register', {'email': email, 'password': password, 'name': name}),
  );

  Future<AuthResult> login(String email, String password) async =>
      AuthResult.fromJson(await client.postJson('/api/auth/login', {'email': email, 'password': password}));

  Future<AuthResult> google(String idToken) async =>
      AuthResult.fromJson(await client.postJson('/api/auth/google', {'idToken': idToken}));

  Future<AuthProviders> providers() async {
    final json = await client.getJson('/api/auth/providers');
    return AuthProviders(google: json['google'] == true, googleClientId: json['googleClientId'] as String?);
  }

  Future<AccountUser?> me() async => AccountUser.fromJson(await client.getJson('/api/me'));

  Future<void> deleteAccount() => client.sendJson('DELETE', '/api/me');
}
