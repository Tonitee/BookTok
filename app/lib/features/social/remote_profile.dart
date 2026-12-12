import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../library/domain/book_format.dart';
import '../library/domain/library_item.dart';
import '../profile/data/sessions_repository.dart';
import '../profile/domain/reading_session.dart';
import '../profile/domain/reading_stats.dart';
import '../profile/profile_controller.dart';
import 'data/social_models.dart';

/// Perfil de outra pessoa no formato do [ProfileController], para as telas do
/// Perfil (cartão, mapa de dias, gráficos, conquistas) serem reaproveitadas
/// sem mudança. Só leitura: os dados vêm do servidor.
class RemoteProfileController extends ProfileController {
  RemoteProfileController({required super.settings, required super.library})
    : super(repository: SessionsRepository(Directory.systemTemp));

  ImageProvider? _avatar;
  PublicProfile? _profile;

  PublicProfile? get profile => _profile;

  void show(PublicProfile profile, {ImageProvider? avatar}) {
    _profile = profile;
    _avatar = avatar;
    // Cada dia vira uma sessão ao meio-dia (horário deste aparelho), então
    // as contas por dia do perfil batem com as do servidor.
    showStats(ReadingStats([
      for (final d in profile.days)
        ReadingSession(
          itemId: '',
          title: '',
          kind: ContentKind.book,
          start: d.date.add(const Duration(hours: 12)),
          end: d.date.add(Duration(hours: 12, seconds: d.seconds)),
          pages: d.pages,
        ),
    ]));
  }

  @override
  bool get isOwn => false;

  @override
  ImageProvider? get remoteAvatar => _avatar;

  @override
  String get name => _profile?.name ?? '';

  @override
  File? get avatar => null;

  @override
  Duration get dailyGoal => Duration(minutes: _profile?.reading.goalMinutes ?? 0);

  @override
  int get dailyGoalPages => _profile?.reading.goalPages ?? 0;

  @override
  ({LibraryItem item, DateTime when})? get lastRead => null;

  @override
  int finishedCount(ContentKind kind) => kind == ContentKind.comic ? _profile?.comicsRead ?? 0 : _profile?.booksRead ?? 0;
}
