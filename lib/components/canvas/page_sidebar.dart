import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/canvas_gesture_detector.dart';
import 'package:saber/components/canvas/canvas_preview.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';

/// Which panel the [PageSidebar] shows.
enum PageSidebarTab { pages, search }

/// A panel on the right of the editor, like GoodNotes and Samsung Notes:
/// thumbnails of every page, and search through the PDF and typed text.
class PageSidebar extends StatefulWidget {
  const new({
    super.key,
    required this.coreInfo,
    required this.transformationController,
    required this.getCurrentPageIndex,
    required this.initialTab,
    required this.onClose,
  });

  final EditorCoreInfo coreInfo;
  final TransformationController transformationController;
  final int Function() getCurrentPageIndex;
  final PageSidebarTab initialTab;
  final VoidCallback onClose;

  static const double width = 200;

  @override
  State<PageSidebar> createState() => _PageSidebarState();
}

class _PageSidebarState extends State<PageSidebar> {
  late var tab = widget.initialTab;

  void goToPage(int pageIndex) => CanvasGestureDetector.scrollToPage(
    pageIndex: pageIndex,
    pages: widget.coreInfo.pages,
    screenWidth: MediaQuery.sizeOf(context).width,
    transformationController: widget.transformationController,
  );

  @override
  void didUpdateWidget(covariant PageSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) tab = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Material(
      color: colorScheme.surfaceContainer,
      elevation: 6,
      child: SizedBox(
        width: PageSidebar.width,
        child: Column(
          children: [
            Padding(
              padding: const .fromLTRB(8, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<PageSidebarTab>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      segments: const [
                        ButtonSegment(
                          value: .pages,
                          icon: Icon(Icons.view_agenda_outlined),
                          tooltip: 'Pages',
                        ),
                        ButtonSegment(
                          value: .search,
                          icon: Icon(Icons.search),
                          tooltip: 'Search',
                        ),
                      ],
                      selected: {tab},
                      onSelectionChanged: (selection) =>
                          setState(() => tab = selection.first),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('closeSidebar'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: widget.onClose,
                  ),
                ],
              ),
            ),
            Expanded(
              child: switch (tab) {
                .pages => _PageThumbnails(
                  coreInfo: widget.coreInfo,
                  transformationController: widget.transformationController,
                  getCurrentPageIndex: widget.getCurrentPageIndex,
                  goToPage: goToPage,
                ),
                .search => _PageSearch(
                  coreInfo: widget.coreInfo,
                  goToPage: goToPage,
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PageThumbnails extends StatefulWidget {
  const new({
    required this.coreInfo,
    required this.transformationController,
    required this.getCurrentPageIndex,
    required this.goToPage,
  });

  final EditorCoreInfo coreInfo;
  final TransformationController transformationController;
  final int Function() getCurrentPageIndex;
  final ValueChanged<int> goToPage;

  @override
  State<_PageThumbnails> createState() => _PageThumbnailsState();
}

class _PageThumbnailsState extends State<_PageThumbnails> {
  static const _thumbWidth = 140.0;
  static const _labelHeight = 26.0;
  static const _verticalPadding = 12.0;

  late final ScrollController scrollController;
  late int currentPageIndex = widget.getCurrentPageIndex();

  List<EditorPage> get pages => widget.coreInfo.pages;

  double _itemHeight(int index) {
    final size = pages[index].size;
    return _thumbWidth * size.height / size.width +
        _labelHeight +
        _verticalPadding;
  }

  double _offsetOf(int index) {
    var offset = 0.0;
    for (var i = 0; i < index && i < pages.length; i++) {
      offset += _itemHeight(i);
    }
    return offset;
  }

  @override
  void initState() {
    super.initState();
    // Open with the current page in view, a little below the top.
    scrollController = ScrollController(
      initialScrollOffset: (_offsetOf(currentPageIndex) - 40).clamp(
        0,
        double.infinity,
      ),
    );
    widget.transformationController.addListener(_onCanvasMoved);
  }

  void _onCanvasMoved() {
    final index = widget.getCurrentPageIndex();
    if (index == currentPageIndex || !mounted) return;
    setState(() => currentPageIndex = index);
    _keepCurrentPageVisible();
  }

  void _keepCurrentPageVisible() {
    if (!scrollController.hasClients) return;
    final top = _offsetOf(currentPageIndex);
    final bottom = top + _itemHeight(currentPageIndex);
    final position = scrollController.position;
    if (top < position.pixels) {
      scrollController.jumpTo(top.clamp(0, position.maxScrollExtent));
    } else if (bottom > position.pixels + position.viewportDimension) {
      scrollController.jumpTo(
        (bottom - position.viewportDimension).clamp(
          0,
          position.maxScrollExtent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final mediaQuery = MediaQuery.of(context);
    final textTheme = TextTheme.of(context);

    return Scrollbar(
      controller: scrollController,
      interactive: true,
      thumbVisibility: pages.length > 20,
      child: ListView.builder(
        controller: scrollController,
        itemCount: pages.length,
        itemExtentBuilder: (index, _) =>
            index < pages.length ? _itemHeight(index) : null,
        itemBuilder: (context, index) {
          final page = pages[index];
          final selected = index == currentPageIndex;
          final thumbHeight = _thumbWidth * page.size.height / page.size.width;
          return Padding(
            key: ValueKey('pageThumb$index'),
            padding: const .symmetric(vertical: _verticalPadding / 2),
            child: InkWell(
              borderRadius: const .all(.circular(6)),
              onTap: () {
                widget.goToPage(index);
                setState(() => currentPageIndex = index);
              },
              child: Column(
                children: [
                  Container(
                    width: _thumbWidth,
                    height: thumbHeight,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: selected
                            ? colorScheme.primary
                            : colorScheme.outlineVariant,
                        width: selected ? 3 : 1,
                      ),
                      borderRadius: const .all(.circular(4)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: MediaQuery(
                      // Render PDF pages at thumbnail resolution
                      // instead of full page resolution.
                      data: mediaQuery.copyWith(
                        devicePixelRatio:
                            mediaQuery.devicePixelRatio *
                            _thumbWidth /
                            page.size.width,
                      ),
                      child: FittedBox(
                        child: CanvasPreview(
                          pageIndex: index,
                          height: null,
                          coreInfo: widget.coreInfo,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: _labelHeight,
                    child: Center(
                      child: Text(
                        '${index + 1}',
                        style: textTheme.labelMedium?.copyWith(
                          color: selected ? colorScheme.primary : null,
                          fontWeight: selected ? .bold : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    widget.transformationController.removeListener(_onCanvasMoved);
    scrollController.dispose();
    super.dispose();
  }
}

/// One search hit: a page and a short piece of text around the match.
class PageSearchHit {
  const new({
    required this.pageIndex,
    required this.snippet,
    required this.matchStart,
    required this.matchEnd,
  });

  final int pageIndex;
  final String snippet;
  final int matchStart;
  final int matchEnd;

  /// Finds every match of [query] in [text] (case-insensitive)
  /// and returns a hit with some context around each one.
  static List<PageSearchHit> findAll(
    String text,
    String query, {
    required int pageIndex,
    int radius = 40,
  }) {
    final hits = <PageSearchHit>[];
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return hits;
    final flat = text.replaceAll(RegExp(r'\s+'), ' ');
    final haystack = flat.toLowerCase();
    var from = 0;
    while (true) {
      final index = haystack.indexOf(needle, from);
      if (index < 0) break;
      final start = (index - radius).clamp(0, flat.length);
      final end = (index + needle.length + radius).clamp(0, flat.length);
      final prefix = start > 0 ? '…' : '';
      final suffix = end < flat.length ? '…' : '';
      hits.add(
        PageSearchHit(
          pageIndex: pageIndex,
          snippet: '$prefix${flat.substring(start, end)}$suffix',
          matchStart: prefix.length + index - start,
          matchEnd: prefix.length + index - start + needle.length,
        ),
      );
      from = index + needle.length;
    }
    return hits;
  }
}

class _PageSearch extends StatefulWidget {
  const new({required this.coreInfo, required this.goToPage});

  final EditorCoreInfo coreInfo;
  final ValueChanged<int> goToPage;

  @override
  State<_PageSearch> createState() => _PageSearchState();
}

class _PageSearchState extends State<_PageSearch> {
  /// Page text is cached for the life of the panel,
  /// so the PDF is only read once.
  static final _textCache = Expando<Map<int, String>>();

  final controller = TextEditingController();
  Timer? _debounce;
  var _searchId = 0;

  List<PageSearchHit> hits = const [];
  var searching = false;
  var pagesSearched = 0;
  int? selectedHit;

  Map<int, String> get _cache =>
      _textCache[widget.coreInfo] ??= <int, String>{};

  Future<String> _textOfPage(int pageIndex) async {
    final cached = _cache[pageIndex];
    if (cached != null) return cached;
    final page = widget.coreInfo.pages[pageIndex];
    final buffer = StringBuffer();
    final background = page.backgroundImage;
    if (background is PdfEditorImage) {
      try {
        buffer.write(await background.loadPageText());
      } catch (_) {
        // A page without a text layer (e.g. a scan) has nothing to search.
      }
    }
    buffer
      ..write(' ')
      ..write(page.quill.controller.document.toPlainText());
    return _cache[pageIndex] = buffer.toString();
  }

  void _onChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _search);
  }

  Future<void> _search() async {
    final query = controller.text.trim();
    final searchId = ++_searchId;
    if (query.isEmpty) {
      setState(() {
        hits = const [];
        searching = false;
        pagesSearched = 0;
        selectedHit = null;
      });
      return;
    }

    setState(() {
      hits = [];
      searching = true;
      pagesSearched = 0;
      selectedHit = null;
    });

    final pages = widget.coreInfo.pages;
    for (var i = 0; i < pages.length; i++) {
      final text = await _textOfPage(i);
      if (!mounted || searchId != _searchId) return;
      final pageHits = PageSearchHit.findAll(text, query, pageIndex: i);
      setState(() {
        if (pageHits.isNotEmpty) hits = [...hits, ...pageHits];
        pagesSearched = i + 1;
      });
    }
    if (!mounted || searchId != _searchId) return;
    setState(() => searching = false);
  }

  void _openHit(int index) {
    if (index < 0 || index >= hits.length) return;
    FocusScope.of(context).unfocus(); // hide the keyboard
    setState(() => selectedHit = index);
    widget.goToPage(hits[index].pageIndex);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final total = widget.coreInfo.pages.length;

    return Column(
      children: [
        Padding(
          padding: const .symmetric(horizontal: 8, vertical: 4),
          child: TextField(
            key: const ValueKey('pdfSearchField'),
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search this note',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: const OutlineInputBorder(),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        controller.clear();
                        _search();
                      },
                    ),
            ),
            onChanged: _onChanged,
            onSubmitted: (_) {
              _debounce?.cancel();
              _search();
            },
          ),
        ),
        if (controller.text.trim().isNotEmpty)
          Padding(
            padding: const .symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    searching
                        ? 'Searching $pagesSearched / $total…'
                        : hits.isEmpty
                        ? 'No matches'
                        : selectedHit == null
                        ? '${hits.length} matches'
                        : '${selectedHit! + 1} of ${hits.length}',
                    style: textTheme.labelSmall,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Previous',
                  icon: const Icon(Icons.keyboard_arrow_up),
                  onPressed: hits.isEmpty
                      ? null
                      : () => _openHit(
                          ((selectedHit ?? 0) - 1) % hits.length,
                        ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Next',
                  icon: const Icon(Icons.keyboard_arrow_down),
                  onPressed: hits.isEmpty
                      ? null
                      : () => _openHit(
                          selectedHit == null
                              ? 0
                              : (selectedHit! + 1) % hits.length,
                        ),
                ),
              ],
            ),
          ),
        if (searching) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView.separated(
            itemCount: hits.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final hit = hits[index];
              final selected = index == selectedHit;
              return InkWell(
                onTap: () => _openHit(index),
                child: Container(
                  color: selected ? colorScheme.secondaryContainer : null,
                  padding: const .symmetric(horizontal: 10, vertical: 8),
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        'Page ${hit.pageIndex + 1}',
                        style: textTheme.labelMedium?.copyWith(
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          style: textTheme.bodySmall,
                          children: [
                            TextSpan(
                              text: hit.snippet.substring(0, hit.matchStart),
                            ),
                            TextSpan(
                              text: hit.snippet.substring(
                                hit.matchStart,
                                hit.matchEnd,
                              ),
                              style: TextStyle(
                                backgroundColor: colorScheme.tertiaryContainer,
                                color: colorScheme.onTertiaryContainer,
                                fontWeight: .bold,
                              ),
                            ),
                            TextSpan(text: hit.snippet.substring(hit.matchEnd)),
                          ],
                        ),
                        maxLines: 4,
                        overflow: .ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    controller.dispose();
    super.dispose();
  }
}
