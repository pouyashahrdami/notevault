import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/markdown_note.dart';
import 'package:saber/data/note_search.dart';
import 'package:saber/data/routes.dart';

/// Search note names, folders, and Markdown text.
class SearchPage extends StatefulWidget {
  const new({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<NoteSearchResult>? _results;
  var _searchId = 0;

  void _onChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () => _run(query));
  }

  Future<void> _run(String query) async {
    final id = ++_searchId;
    if (query.trim().isEmpty) {
      setState(() => _results = null);
      return;
    }
    final results = await NoteSearch.search(query);
    if (!mounted || id != _searchId) return;
    setState(() => _results = results);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final words = NoteSearch.terms(_controller.text);
    final results = _results;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _run,
          decoration: InputDecoration(
            hintText: 'Search notes, folders and Markdown text',
            border: InputBorder.none,
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _controller.clear();
                      _run('');
                    },
                  ),
          ),
        ),
      ),
      body: results == null
          ? Center(
              child: Text(
                'Type to search your notes',
                style: TextStyle(color: colorScheme.outline),
              ),
            )
          : results.isEmpty
          ? Center(
              child: Text(
                'No notes match "${_controller.text.trim()}"',
                style: TextStyle(color: colorScheme.outline),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: results.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
              itemBuilder: (context, i) {
                final r = results[i];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: colorScheme.secondaryContainer,
                    child: Icon(
                      r.isMarkdown ? Icons.article_outlined : Icons.draw,
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                  title: _Highlighted(
                    text: MarkdownNote.displayName(r.path),
                    words: words,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: .start,
                    children: [
                      if (r.folder.isNotEmpty)
                        Text(
                          r.folder,
                          style: TextStyle(color: colorScheme.primary),
                        ),
                      if (r.snippet != null)
                        _Highlighted(
                          text: r.snippet!,
                          words: words,
                          maxLines: 2,
                        ),
                    ],
                  ),
                  onTap: () => context.push(RoutePaths.openNote(r.path)),
                );
              },
            ),
    );
  }
}

/// Text with every occurrence of [words] in bold.
class _Highlighted extends StatelessWidget {
  const new({required this.text, required this.words, this.maxLines});

  final String text;
  final List<String> words;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final lower = text.toLowerCase();
    final marks = List.filled(text.length, false);
    for (final w in words) {
      for (var i = lower.indexOf(w); i != -1; i = lower.indexOf(w, i + 1)) {
        for (var j = i; j < i + w.length && j < text.length; j++) {
          marks[j] = true;
        }
      }
    }

    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || marks[i] != marks[start]) {
        spans.add(
          TextSpan(
            text: text.substring(start, i),
            style: marks[start]
                ? TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                    backgroundColor: colorScheme.primaryContainer,
                  )
                : null,
          ),
        );
        start = i;
      }
    }

    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
