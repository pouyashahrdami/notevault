import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/markdown_note.dart';
import 'package:url_launcher/url_launcher.dart';

enum _ViewMode { edit, split, preview }

/// Editor for typed Markdown notes (`.md` files).
///
/// Saves automatically shortly after each change, when the app goes to the
/// background, and when the page closes.
class MarkdownEditorPage extends StatefulWidget {
  const new({super.key, required this.path});

  /// Note path including `.md`, relative to the notes folder.
  final String path;

  @override
  State<MarkdownEditorPage> createState() => _MarkdownEditorPageState();
}

class _MarkdownEditorPageState extends State<MarkdownEditorPage>
    with WidgetsBindingObserver {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _undo = UndoHistoryController();
  late String _path = widget.path;

  var _loaded = false;
  var _dirty = false;
  var _saving = false;
  var _lastSaved = '';
  Timer? _saveTimer;
  _ViewMode? _mode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    final bytes = FileManager.doesFileExist(_path)
        ? await FileManager.readFile(_path)
        : null;
    final text = bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
    if (!mounted) return;
    _lastSaved = text;
    _controller.text = text;
    _controller.addListener(_onChanged);
    setState(() => _loaded = true);
    if (text.isEmpty) _focusNode.requestFocus();
  }

  void _onChanged() {
    if (_controller.text == _lastSaved) return;
    if (!_dirty) setState(() => _dirty = true);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _save);
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    final text = _controller.text;
    if (text == _lastSaved || _saving) return;
    _saving = true;
    try {
      if (text.trim().isEmpty && !FileManager.doesFileExist(_path)) {
        // Don't create files for notes that were never written in
        _lastSaved = text;
      } else {
        await FileManager.writeFile(
          _path,
          utf8.encode(text),
          awaitWrite: true,
        );
        _lastSaved = text;
      }
      if (mounted) setState(() => _dirty = _controller.text != _lastSaved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    } finally {
      _saving = false;
    }
    // Text may have changed while we were writing
    if (_controller.text != _lastSaved) _onChanged();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == .paused || state == .inactive || state == .hidden) _save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _save();
    _controller.removeListener(_onChanged);
    _saveTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    _undo.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- editing

  /// Wraps the selection in [before]/[after], or inserts them around a
  /// placeholder when nothing is selected.
  void _wrap(String before, String after, {String placeholder = 'text'}) {
    final value = _controller.value;
    final sel = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final selected = sel.textInside(value.text);
    final inner = selected.isEmpty ? placeholder : selected;
    final newText = value.text.replaceRange(
      sel.start,
      sel.end,
      '$before$inner$after',
    );
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection(
        baseOffset: sel.start + before.length,
        extentOffset: sel.start + before.length + inner.length,
      ),
    );
    _focusNode.requestFocus();
  }

  /// Toggles [prefix] at the start of every selected line.
  void _linePrefix(String prefix) {
    final value = _controller.value;
    final text = value.text;
    final sel = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: text.length);
    final lineStart = text.lastIndexOf('\n', sel.start - 1) + 1;
    var lineEnd = text.indexOf('\n', sel.end);
    if (lineEnd == -1) lineEnd = text.length;

    final lines = text.substring(lineStart, lineEnd).split('\n');
    final allHave = lines.every((l) => l.startsWith(prefix));
    final headingRe = RegExp(r'^#{1,6} ');
    final changed = lines.map((l) {
      if (allHave) return l.substring(prefix.length);
      // Replace an existing heading level instead of stacking them
      if (prefix.startsWith('#')) l = l.replaceFirst(headingRe, '');
      return '$prefix$l';
    }).join('\n');

    final newText = text.replaceRange(lineStart, lineEnd, changed);
    final delta = changed.length - (lineEnd - lineStart);
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: sel.end + delta),
    );
    _focusNode.requestFocus();
  }

  void _insertBlock(String block) {
    final value = _controller.value;
    final text = value.text;
    final pos = value.selection.isValid ? value.selection.end : text.length;
    final needsNewline = pos > 0 && text[pos - 1] != '\n';
    final insert = '${needsNewline ? '\n' : ''}$block';
    _controller.value = TextEditingValue(
      text: text.replaceRange(pos, pos, insert),
      selection: TextSelection.collapsed(offset: pos + insert.length),
    );
    _focusNode.requestFocus();
  }

  /// Continues lists when pressing Enter at the end of a list item.
  TextEditingValue _continueLists(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length != oldValue.text.length + 1) return newValue;
    final pos = newValue.selection.baseOffset;
    if (pos <= 0 || newValue.text[pos - 1] != '\n') return newValue;

    final text = newValue.text;
    final prevLineStart = text.lastIndexOf('\n', pos - 2) + 1;
    final prevLine = text.substring(prevLineStart, pos - 1);
    final m = RegExp(
      r'^(\s*)([-*+] \[[ xX]\] |[-*+] |(\d+)\. |> )(.*)$',
    ).firstMatch(prevLine);
    if (m == null) return newValue;

    if (m.group(4)!.trim().isEmpty) {
      // Empty item: end the list instead
      final t = text.replaceRange(prevLineStart, pos, '\n');
      return TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(offset: prevLineStart + 1),
      );
    }

    var marker = m.group(2)!;
    if (m.group(3) != null) marker = '${int.parse(m.group(3)!) + 1}. ';
    if (marker.contains('[')) marker = marker.replaceFirst(RegExp(r'\[[xX]\]'), '[ ]');
    final insert = '${m.group(1)}$marker';
    return TextEditingValue(
      text: text.replaceRange(pos, pos, insert),
      selection: TextSelection.collapsed(offset: pos + insert.length),
    );
  }

  /// Ticks/unticks the [index]th task checkbox in the source.
  void _toggleCheckbox(int index) {
    final re = RegExp(r'^(\s*[-*+] )\[([ xX])\]', multiLine: true);
    final matches = re.allMatches(_controller.text).toList();
    if (index >= matches.length) return;
    final m = matches[index];
    final checked = m.group(2) != ' ';
    final start = m.start + m.group(1)!.length;
    _controller.text = _controller.text.replaceRange(
      start,
      start + 3,
      checked ? '[ ]' : '[x]',
    );
  }

  // ---------------------------------------------------------------- actions

  Future<void> _rename() async {
    final nameController = TextEditingController(
      text: MarkdownNote.displayName(_path),
    );
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename note'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, nameController.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    nameController.dispose();
    final cleaned = newName?.trim().replaceAll(RegExp(r'[/\\]'), '-');
    if (cleaned == null || cleaned.isEmpty) return;
    if (cleaned == MarkdownNote.displayName(_path)) return;

    await _save();
    final parent = _path.substring(0, _path.lastIndexOf('/') + 1);
    final target = MarkdownNote.uniquePath(
      '$parent$cleaned${MarkdownNote.extension}',
      currentPath: _path,
    );
    if (FileManager.doesFileExist(_path)) {
      await FileManager.moveFile(_path, target);
    }
    if (mounted) setState(() => _path = target);
  }

  Future<void> _share() async {
    await _save();
    if (!mounted) return;
    await FileManager.exportFile(
      _path.substring(_path.lastIndexOf('/') + 1),
      utf8.encode(_controller.text),
      context: context,
    );
  }

  // ---------------------------------------------------------------- UI

  _ViewMode _defaultMode(BoxConstraints c) =>
      c.maxWidth >= 900 ? .split : .edit;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        var mode = _mode ?? _defaultMode(constraints);
        if (mode == .split && !wide) mode = .edit;

        return Scaffold(
          appBar: AppBar(
            title: GestureDetector(
              onTap: _rename,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Flexible(
                    child: Text(
                      MarkdownNote.displayName(_path),
                      overflow: .ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _dirty ? Icons.cloud_queue : Icons.check,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            actions: [
              SegmentedButton<_ViewMode>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: [
                  const ButtonSegment(
                    value: .edit,
                    icon: Icon(Icons.edit_note),
                    tooltip: 'Write',
                  ),
                  if (wide)
                    const ButtonSegment(
                      value: .split,
                      icon: Icon(Icons.vertical_split),
                      tooltip: 'Write and preview',
                    ),
                  const ButtonSegment(
                    value: .preview,
                    icon: Icon(Icons.visibility),
                    tooltip: 'Preview',
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (s) {
                  setState(() => _mode = s.single);
                  if (s.single == .preview) _focusNode.unfocus();
                },
              ),
              IconButton(
                icon: const Icon(Icons.drive_file_rename_outline),
                tooltip: 'Rename',
                onPressed: _rename,
              ),
              IconButton(
                icon: const Icon(Icons.ios_share),
                tooltip: 'Share .md file',
                onPressed: _share,
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : switch (mode) {
                  .edit => _buildEditor(context),
                  .preview => _buildPreview(context),
                  .split => Row(
                    crossAxisAlignment: .stretch,
                    children: [
                      Expanded(child: _buildEditor(context)),
                      VerticalDivider(
                        width: 1,
                        color: colorScheme.outlineVariant,
                      ),
                      Expanded(child: _buildPreview(context)),
                    ],
                  ),
                },
        );
      },
    );
  }

  Widget _buildEditor(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Column(
      children: [
        Material(
          color: colorScheme.surfaceContainer,
          child: SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                _ToolButton('Undo', Icons.undo, () => _undo.undo()),
                _ToolButton('Redo', Icons.redo, () => _undo.redo()),
                const _ToolDivider(),
                _ToolButton('Heading 1', Icons.title, () => _linePrefix('# ')),
                _ToolButton(
                  'Heading 2',
                  Icons.format_size,
                  () => _linePrefix('## '),
                ),
                _ToolButton('Bold', Icons.format_bold, () => _wrap('**', '**')),
                _ToolButton(
                  'Italic',
                  Icons.format_italic,
                  () => _wrap('_', '_'),
                ),
                _ToolButton(
                  'Strikethrough',
                  Icons.format_strikethrough,
                  () => _wrap('~~', '~~'),
                ),
                const _ToolDivider(),
                _ToolButton(
                  'Bulleted list',
                  Icons.format_list_bulleted,
                  () => _linePrefix('- '),
                ),
                _ToolButton(
                  'Numbered list',
                  Icons.format_list_numbered,
                  () => _linePrefix('1. '),
                ),
                _ToolButton(
                  'Checklist',
                  Icons.check_box_outlined,
                  () => _linePrefix('- [ ] '),
                ),
                _ToolButton(
                  'Quote',
                  Icons.format_quote,
                  () => _linePrefix('> '),
                ),
                const _ToolDivider(),
                _ToolButton(
                  'Inline code',
                  Icons.code,
                  () => _wrap('`', '`', placeholder: 'code'),
                ),
                _ToolButton(
                  'Code block',
                  Icons.data_object,
                  () => _wrap('\n```\n', '\n```\n', placeholder: 'code'),
                ),
                _ToolButton(
                  'Link',
                  Icons.link,
                  () => _wrap('[', '](https://)', placeholder: 'link'),
                ),
                _ToolButton(
                  'Divider',
                  Icons.horizontal_rule,
                  () => _insertBlock('\n---\n'),
                ),
                _ToolButton(
                  'Table',
                  Icons.table_chart_outlined,
                  () => _insertBlock(
                    '\n| Column | Column |\n| --- | --- |\n| | |\n',
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: TextField(
            controller: _controller,
            focusNode: _focusNode,
            undoController: _undo,
            expands: true,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textAlignVertical: TextAlignVertical.top,
            inputFormatters: [TextInputFormatter.withFunction(_continueLists)],
            style: const TextStyle(
              fontFamily: 'FiraMono',
              fontSize: 15,
              height: 1.5,
            ),
            decoration: const InputDecoration(
              border: InputBorder.none,
              contentPadding: EdgeInsets.fromLTRB(20, 16, 20, 120),
              hintText: '# Title\n\nStart typing… Markdown is supported.',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreview(BuildContext context) {
    var checkboxIndex = 0;
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        checkboxIndex = 0;
        final text = _controller.text;
        if (text.trim().isEmpty) {
          return Center(
            child: Text(
              'Nothing to preview yet',
              style: TextStyle(color: ColorScheme.of(context).outline),
            ),
          );
        }
        return Markdown(
          data: previewSource(text),
          selectable: true,
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 120),
          extensionSet: md.ExtensionSet.gitHubFlavored,
          onTapLink: (text, href, title) {
            final uri = href == null ? null : Uri.tryParse(href);
            if (uri != null) launchUrl(uri, mode: .externalApplication);
          },
          checkboxBuilder: (checked) {
            final index = checkboxIndex++;
            return GestureDetector(
              onTap: () => _toggleCheckbox(index),
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(
                  checked ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 20,
                  color: ColorScheme.of(context).primary,
                ),
              ),
            );
          },
          styleSheet: _styleSheet(context),
        );
      },
    );
  }
}

/// Markdown merges a bullet list and a following checklist into one
/// "loose" list, and the preview widget then drops the checkboxes.
/// Using different bullet characters keeps them separate lists.
/// Only affects the preview; the saved file is untouched.
@visibleForTesting
String previewSource(String text) {
  final item = RegExp(r'^(\s*)[-*+] (\[[ xX]\] )?');
  var inFence = false;
  return text
      .split('\n')
      .map((line) {
        if (line.trimLeft().startsWith('```')) inFence = !inFence;
        if (inFence) return line;
        final m = item.firstMatch(line);
        if (m == null) return line;
        final bullet = m.group(2) == null ? '-' : '*';
        return '${m.group(1)}$bullet ${line.substring(m.end - (m.group(2)?.length ?? 0))}';
      })
      .join('\n');
}

/// Built from the app's theme (which comes from material_ui, not
/// flutter/material), with every colour set explicitly.
MarkdownStyleSheet _styleSheet(BuildContext context) {
  final cs = ColorScheme.of(context);
  final tt = TextTheme.of(context);
  final body = (tt.bodyLarge ?? const TextStyle(fontSize: 16)).copyWith(
    color: cs.onSurface,
    height: 1.55,
  );
  TextStyle heading(TextStyle? s, double size) =>
      (s ?? TextStyle(fontSize: size)).copyWith(
        color: cs.onSurface,
        fontWeight: FontWeight.w700,
        height: 1.3,
      );
  final code = TextStyle(
    fontFamily: 'FiraMono',
    fontSize: (body.fontSize ?? 16) * 0.88,
    color: cs.onSurface,
    backgroundColor: cs.surfaceContainerHighest,
  );
  return MarkdownStyleSheet(
    a: body.copyWith(
      color: cs.primary,
      decoration: TextDecoration.underline,
      decorationColor: cs.primary,
    ),
    p: body,
    pPadding: EdgeInsets.zero,
    code: code,
    h1: heading(tt.headlineMedium, 28),
    h1Padding: const EdgeInsets.only(top: 8),
    h2: heading(tt.headlineSmall, 24),
    h2Padding: const EdgeInsets.only(top: 6),
    h3: heading(tt.titleLarge, 20),
    h3Padding: EdgeInsets.zero,
    h4: heading(tt.titleMedium, 18),
    h4Padding: EdgeInsets.zero,
    h5: heading(tt.titleSmall, 16),
    h5Padding: EdgeInsets.zero,
    h6: heading(tt.titleSmall, 15),
    h6Padding: EdgeInsets.zero,
    em: body.copyWith(fontStyle: FontStyle.italic),
    strong: body.copyWith(fontWeight: FontWeight.w700),
    del: body.copyWith(decoration: TextDecoration.lineThrough),
    blockquote: body.copyWith(color: cs.onSurfaceVariant),
    img: body,
    checkbox: body.copyWith(color: cs.primary),
    blockSpacing: 12,
    listIndent: 24,
    listBullet: body,
    listBulletPadding: const EdgeInsets.only(right: 4),
    tableHead: body.copyWith(fontWeight: FontWeight.w700),
    tableBody: body,
    tableHeadAlign: TextAlign.start,
    tablePadding: const EdgeInsets.only(bottom: 4),
    tableBorder: TableBorder.all(color: cs.outlineVariant),
    tableColumnWidth: const FlexColumnWidth(),
    tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    tableCellsDecoration: const BoxDecoration(),
    tableVerticalAlignment: TableCellVerticalAlignment.middle,
    blockquotePadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
    blockquoteDecoration: BoxDecoration(
      color: cs.surfaceContainerLow,
      border: Border(left: BorderSide(color: cs.primary, width: 4)),
    ),
    codeblockPadding: const EdgeInsets.all(12),
    codeblockDecoration: BoxDecoration(
      color: cs.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: cs.outlineVariant, width: 1)),
    ),
    textScaler: MediaQuery.textScalerOf(context),
  );
}

class _ToolButton extends StatelessWidget {
  const new(this.tooltip, this.icon, this.onPressed);
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon),
    onPressed: onPressed,
  );
}

class _ToolDivider extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) =>
      const VerticalDivider(width: 16, indent: 12, endIndent: 12);
}
