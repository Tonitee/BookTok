import '../../../core/backend_client.dart';
import 'social_models.dart';

/// Chamadas do feed social na API (/api/feed, /api/posts, /api/users...).
class SocialApi {
  SocialApi(this.client);

  final BackendClient client;

  Future<FeedPage> feed({String? before}) async =>
      FeedPage.fromJson(await client.getJson('/api/feed', {'before': ?before}));

  Future<FeedPage> userPosts(String userId, {String? before}) async =>
      FeedPage.fromJson(await client.getJson('/api/users/$userId/posts', {'before': ?before}));

  Future<PostThread> thread(String postId) async {
    final json = await client.getJson('/api/posts/$postId');
    return PostThread(
      SocialPost.fromJson(json['post']),
      [for (final c in (json['comments'] as List? ?? const [])) SocialComment.fromJson(c)],
    );
  }

  Future<SocialPost> createPost(PostDraft draft) async =>
      SocialPost.fromJson(await client.postJson('/api/posts', draft.toJson()));

  Future<void> deletePost(String postId) => client.sendJson('DELETE', '/api/posts/$postId');

  Future<SocialComment> comment(String postId, String text, {String? parentId}) async => SocialComment.fromJson(
    await client.postJson('/api/posts/$postId/comments', {'text': text, 'parentId': ?parentId}),
  );

  Future<void> deleteComment(String commentId) => client.sendJson('DELETE', '/api/comments/$commentId');

  /// [target] é `post`, `comment` ou `user`.
  Future<void> report(String target, String id, {String? reason}) =>
      client.sendJson('POST', '/api/reports', {'targetType': target, 'targetId': id, 'reason': ?reason});

  Future<PublicProfile> profile(String userId) async =>
      PublicProfile.fromJson(await client.getJson('/api/users/$userId'));

  Future<void> updateProfile({String? name, int? goalMinutes, int? goalPages, int? utcOffsetMinutes}) =>
      client.sendJson('PUT', '/api/me/profile', {
        'name': ?name,
        'goalMinutes': ?goalMinutes,
        'goalPages': ?goalPages,
        'utcOffsetMinutes': ?utcOffsetMinutes,
      });

  Future<void> uploadAvatar(List<int> jpeg) => client.sendBytes('PUT', '/api/me/avatar', jpeg, contentType: 'image/jpeg');

  Future<void> deleteAvatar() => client.sendJson('DELETE', '/api/me/avatar');

  /// Endereço da foto de alguém; null se não tem foto.
  Uri? avatarUri(SocialAuthor author) => author.avatarVersion == null
      ? null
      : client.uri('/api/users/${author.id}/avatar', {'v': '${author.avatarVersion}'});
}
