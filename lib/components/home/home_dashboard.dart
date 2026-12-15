import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/home/pdf_import_progress.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:saber/data/markdown_note.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/editor/editor.dart';

/// The top of the Recent page: a greeting, quick actions,
/// the last note to pick up again, and shortcuts to folders.
class HomeDashboard extends StatefulWidget {
  const new({super.key, required this.recentFiles});

  /// Recently opened notes, most recent first.
  final List<String> recentFiles;

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> {
  List<String> folders = const [];

  @override
  void initState() {
    super.initState();
    _loadFolders();
  }

  Future<void> _loadFolders() async {
    final DirectoryChildren? children;
    try {
      children = await FileManager.getChildrenOfDirectory('/');
    } catch (e) {
      // e.g. storage not ready yet; the folder shortcuts are optional
      return;
    }
    final directories = children?.directories;
    if (!mounted || directories == null) return;
    setState(() => folders = directories);
  }

  static String greeting(DateTime now) => switch (now.hour) {
    < 5 => 'Good night',
    < 12 => 'Good morning',
    < 17 => 'Good afternoon',
    _ => 'Good evening',
  };

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = TextTheme.of(context);
    final colorScheme = ColorScheme.of(context);
    final now = DateTime.now();
    final lastNote = widget.recentFiles.firstOrNull;

    return Padding(
      padding: const .symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(greeting(now), style: textTheme.headlineSmall),
          Text(
            '${_weekdays[now.weekday - 1]}, ${_months[now.month - 1]} ${now.day}',
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          _QuickActions(),
          if (lastNote != null) ...[
            const SizedBox(height: 20),
            const _SectionTitle('Pick up where you left off'),
            _ContinueCard(filePath: lastNote),
          ],
          if (folders.isNotEmpty) ...[
            const SizedBox(height: 20),
            const _SectionTitle('Folders'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final folder in folders)
                  ActionChip(
                    avatar: const Icon(Icons.folder_outlined, size: 18),
                    label: Text(folder),
                    onPressed: () =>
                        context.go(HomeRoutes.browseFilePath('/$folder')),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          const _SectionTitle('Recent'),
        ],
      ),
    );
  }
}

class const _SectionTitle(final String text) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const .only(bottom: 8),
    child: Text(
      text,
      style: TextTheme.of(context).titleSmall
          ?.copyWith(color: ColorScheme.of(context).primary),
    ),
  );
}

class _QuickActions extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final actions = <(IconData, String, VoidCallback)>[
      (Icons.edit_outlined, 'New note', () => context.push(RoutePaths.edit)),
      (
        Icons.all_inclusive,
        'Canvas',
        () => context.push(RoutePaths.editInfinite()),
      ),
      (
        Icons.article_outlined,
        'Markdown',
        () => context.push(
          RoutePaths.markdownFilePath(MarkdownNote.newFilePath('/')),
        ),
      ),
      (
        Icons.draw_outlined,
        'Whiteboard',
        () => context.go(HomeRoutes.routes[2].path),
      ),
      if (Editor.canRasterPdf)
        (
          Icons.picture_as_pdf_outlined,
          'Import PDFs',
          () => pickAndImportPdfs(context, '/'),
        ),
      (Icons.search, 'Search', () => context.push(RoutePaths.search)),
    ];
    return SingleChildScrollView(
      scrollDirection: .horizontal,
      clipBehavior: .none,
      child: Row(
        spacing: 12,
        children: [
          for (final (icon, label, onTap) in actions)
            _QuickAction(icon: icon, label: label, onTap: onTap),
        ],
      ),
    );
  }
}

class const _QuickAction({
  required final IconData icon,
  required final String label,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Material(
      color: colorScheme.secondaryContainer,
      borderRadius: .circular(16),
      child: InkWell(
        borderRadius: .circular(16),
        onTap: onTap,
        child: SizedBox(
          width: 112,
          height: 88,
          child: Column(
            mainAxisAlignment: .center,
            spacing: 8,
            children: [
              Icon(icon, color: colorScheme.onSecondaryContainer),
              Text(
                label,
                style: TextTheme.of(context).labelLarge
                    ?.copyWith(color: colorScheme.onSecondaryContainer),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class const _ContinueCard({required final String filePath})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final isMarkdown = MarkdownNote.isMarkdown(filePath);
    final name = isMarkdown
        ? p.basenameWithoutExtension(filePath)
        : p.basename(filePath);
    final folder = p.dirname(filePath);
    final thumbnail = isMarkdown
        ? null
        : FileManager.getFile('$filePath${Editor.extension}.p');
    final invert =
        Theme.of(context).brightness == .dark &&
        stows.editorAutoInvert.value &&
        !stows.fixedPaperNotes.value.contains(filePath);

    return Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: .circular(16),
      clipBehavior: .antiAlias,
      child: InkWell(
        onTap: () => context.push(RoutePaths.openNote(filePath)),
        child: SizedBox(
          height: 120,
          child: Row(
            children: [
              SizedBox(
                width: 96,
                height: 120,
                child: thumbnail != null && thumbnail.existsSync()
                    ? InvertWidget(
                        invert: invert,
                        child: ColoredBox(
                          color: Colors.white,
                          child: Image(
                            image: isThisATest
                                // Avoid FileImages in tests
                                ? MemoryImage(thumbnail.readAsBytesSync())
                                : FileImage(File(thumbnail.path)),
                            fit: .fitWidth,
                            alignment: .topCenter,
                          ),
                        ),
                      )
                    : ColoredBox(
                        color: colorScheme.secondaryContainer,
                        child: Icon(
                          isMarkdown
                              ? Icons.article_outlined
                              : Icons.description_outlined,
                          size: 36,
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const .all(16),
                  child: Column(
                    mainAxisAlignment: .center,
                    crossAxisAlignment: .start,
                    spacing: 4,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: .ellipsis,
                        style: textTheme.titleMedium,
                      ),
                      if (folder != '/' && folder != '.')
                        Text(
                          folder.substring(1),
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const .only(right: 16),
                child: FilledButton.tonalIcon(
                  onPressed: () => context.push(RoutePaths.openNote(filePath)),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Open'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
