import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../account/account_controller.dart';
import '../../account/ui/account_screen.dart';
import '../data/social_models.dart';
import '../feed_controller.dart';
import 'social_parts.dart';

/// Abre a tela de conta se ainda não entrou. Devolve se está logado no fim.
Future<bool> ensureSignedIn(BuildContext context) async {
  final account = context.read<AccountController>();
  if (account.signedIn) return true;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AccountScreen()));
  return account.signedIn;
}

/// Menu ⋯ de um post: ver perfil, apagar (se é seu) ou denunciar.
/// [onGone] é chamado quando o post some (apagado ou denunciado).
Future<void> showPostMenu(BuildContext context, SocialPost post, {VoidCallback? onGone, bool showProfile = true}) {
  final feed = context.read<FeedController>();
  return showSocialMenu(context, [
    if (showProfile && !post.mine)
      SocialMenuAction(Icons.person_outline_rounded, 'Ver perfil de ${post.author.name}',
          () => openPublicProfile(context, post.author)),
    if (post.mine)
      SocialMenuAction(Icons.delete_outline_rounded, 'Apagar post', () async {
        if (!await confirmDelete(context, 'este post') || !context.mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        try {
          await feed.delete(post.id);
          onGone?.call();
        } on BackendException catch (e) {
          messenger.showSnackBar(SnackBar(content: Text(e.message)));
        }
      }, destructive: true)
    else
      SocialMenuAction(Icons.flag_outlined, 'Denunciar post', () async {
        if (!await ensureSignedIn(context) || !context.mounted) return;
        if (await reportContent(context, target: 'post', id: post.id, what: 'post')) {
          // Some para quem denunciou; para os outros só depois de algumas denúncias.
          feed.removeLocally(post.id);
          onGone?.call();
        }
      }, destructive: true),
  ]);
}
