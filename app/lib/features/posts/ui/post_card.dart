import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/glass.dart';
import '../../../core/ui/goal_colors.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../../profile/profile_controller.dart';
import '../../reader/reader_launcher.dart';
import '../domain/quote_post.dart';
import '../posts_controller.dart';
import 'post_parts.dart';
import 'share_post.dart';

/// Um post no feed: quem postou e quando, o comentário, o trecho e o livro.
class PostCard extends StatelessWidget {
  const PostCard({super.key, required this.post});

  final QuotePost post;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = context.watch<ProfileController?>();
    final name = (profile?.name.trim().isNotEmpty ?? false) ? profile!.name.trim() : 'Você';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _MiniAvatar(photo: profile?.avatar, version: profile?.avatarVersion ?? 0, name: name),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: '  ·  ${relativeTime(post.createdAt)}',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              _PostMenu(post: post),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (post.comment != null) ...[
                  const SizedBox(height: 6),
                  Text(post.comment!, style: theme.textTheme.bodyLarge?.copyWith(height: 1.4)),
                ],
                const SizedBox(height: 12),
                QuoteBlock(quote: post.quote, fontSize: 16),
                const SizedBox(height: 12),
                PostBookLine(
                  itemId: post.itemId,
                  title: post.bookTitle,
                  author: post.bookAuthor,
                  location: post.location.label,
                  onTap: () => _openBook(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openBook(BuildContext context) {
    final library = context.read<LibraryController>();
    LibraryItem? item;
    for (final i in library.items) {
      if (i.id == post.itemId) item = i;
    }
    if (item == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Esse livro não está mais na biblioteca.')));
      return;
    }
    openReader(context, item);
  }
}

class _MiniAvatar extends StatelessWidget {
  const _MiniAvatar({required this.photo, required this.version, required this.name});

  final File? photo;
  final int version;
  final String name;

  @override
  Widget build(BuildContext context) {
    final color = GoalColors.time(context);
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();
    return SizedBox.square(
      dimension: 32,
      child: ClipOval(
        child: photo != null
            ? Image.file(photo!, key: ValueKey(version), fit: BoxFit.cover)
            : ColoredBox(
                color: color.withValues(alpha: 0.18),
                child: Center(
                  child: Text(
                    initial,
                    style: TextStyle(fontFamily: serifFamily, fontWeight: FontWeight.w700, color: color),
                  ),
                ),
              ),
      ),
    );
  }
}

enum _Action { share, edit, copy, delete }

class _PostMenu extends StatelessWidget {
  const _PostMenu({required this.post});

  final QuotePost post;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_Action>(
      tooltip: 'Opções do post',
      icon: const Icon(Icons.more_horiz_rounded, size: 20),
      onSelected: (a) => switch (a) {
        _Action.share => openPostShare(context, post),
        _Action.edit => _edit(context),
        _Action.copy => Clipboard.setData(ClipboardData(text: '“${post.quote}” — ${post.bookTitle}')),
        _Action.delete => _delete(context),
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: _Action.share, child: Text('Compartilhar imagem')),
        PopupMenuItem(value: _Action.edit, child: Text('Editar comentário')),
        PopupMenuItem(value: _Action.copy, child: Text('Copiar trecho')),
        PopupMenuItem(value: _Action.delete, child: Text('Apagar')),
      ],
    );
  }

  Future<void> _edit(BuildContext context) async {
    final posts = context.read<PostsController>();
    final text = TextEditingController(text: post.comment ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Comentário'),
        content: TextField(
          controller: text,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'O que esse trecho te fez pensar?'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, text.text), child: const Text('Salvar')),
        ],
      ),
    );
    text.dispose();
    if (result != null) await posts.updateComment(post.id, result);
  }

  Future<void> _delete(BuildContext context) async {
    final posts = context.read<PostsController>();
    final messenger = ScaffoldMessenger.of(context);
    await posts.delete(post.id);
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Post apagado'),
        action: SnackBarAction(label: 'Desfazer', onPressed: () => posts.restore(post)),
      ),
    );
  }
}
