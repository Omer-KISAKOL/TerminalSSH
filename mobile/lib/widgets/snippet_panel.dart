import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../models/snippet.dart';
import '../services/snippet_service.dart';
import '../theme/app_theme.dart';
import 'snippet_editor_sheet.dart';

enum SnippetPanelMode { settings, terminal }

class SnippetPanel extends StatefulWidget {
  const SnippetPanel({
    super.key,
    required this.snippetService,
    this.mode = SnippetPanelMode.settings,
    this.onApply,
    this.onClose,
    this.compact = false,
    this.height,
  });

  final SnippetService snippetService;
  final SnippetPanelMode mode;
  final void Function(String content, {required bool appendNewline})? onApply;
  final VoidCallback? onClose;
  final bool compact;

  /// Yalnızca compact modda: panelin sabit yüksekliği. Ayarlar modunda liste sayfayla birlikte kayar.
  final double? height;

  @override
  State<SnippetPanel> createState() => _SnippetPanelState();
}

class _SnippetPanelState extends State<SnippetPanel> {
  List<Snippet> _snippets = [];
  bool _loading = true;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadSnippets();
  }

  Future<void> _loadSnippets() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final snippets = await widget.snippetService.listSnippets();
      if (!mounted) return;
      setState(() => _snippets = snippets);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Snippet> get _filteredSnippets {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _snippets;
    return _snippets.where((snippet) {
      return snippet.name.toLowerCase().contains(q) ||
          snippet.content.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _openEditor({Snippet? snippet}) async {
    final result = await SnippetEditorSheet.show(context, snippet: snippet);
    if (result == null || !mounted) return;

    await widget.snippetService.saveSnippet(
      id: result.id,
      name: result.name,
      content: result.content,
    );
    await _loadSnippets();
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    if (oldIndex == newIndex) return;

    final previous = _snippets;
    final next = [..._snippets];
    next.insert(newIndex, next.removeAt(oldIndex));
    setState(() => _snippets = next);

    try {
      final saved = await widget.snippetService.reorderSnippets(next.map((s) => s.id).toList());
      if (!mounted) return;
      setState(() => _snippets = saved);
    } catch (error) {
      if (!mounted) return;
      setState(() => _snippets = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _deleteSnippet(Snippet snippet) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Snippet sil')),
        content: Text(tr('"{name}" snippet\'ini silmek istiyor musunuz?', {'name': snippet.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('İptal'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Sil'))),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    await widget.snippetService.deleteSnippet(snippet.id);
    await _loadSnippets();
  }

  Widget _cardFor(Snippet snippet) {
    return _SnippetCard(
      snippet: snippet,
      mode: widget.mode,
      onRun: widget.onApply == null
          ? null
          : () => widget.onApply!(snippet.content, appendNewline: true),
      onPaste: widget.onApply == null
          ? null
          : () => widget.onApply!(snippet.content, appendNewline: false),
      onEdit: () => _openEditor(snippet: snippet),
      onDelete: () => _deleteSnippet(snippet),
    );
  }

  Widget _buildList() {
    final snippets = _filteredSnippets;
    const padding = EdgeInsets.fromLTRB(12, 0, 12, 12);
    // Ayarlar sayfasında liste kendi içinde kaymaz; sayfa kaydırması kullanılır.
    final inline = !widget.compact;
    final physics = inline ? const NeverScrollableScrollPhysics() : null;

    // Arama aktifken sıralama kapalı; yalnızca tam listede sürükle-bırak çalışır.
    if (_query.trim().isNotEmpty) {
      return ListView.separated(
        shrinkWrap: inline,
        physics: physics,
        padding: padding,
        itemCount: snippets.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (context, index) => _cardFor(snippets[index]),
      );
    }

    return ReorderableListView.builder(
      shrinkWrap: inline,
      physics: physics,
      padding: padding,
      buildDefaultDragHandles: false,
      itemCount: snippets.length,
      onReorder: _reorder,
      proxyDecorator: (child, _, __) => Material(color: Colors.transparent, child: child),
      itemBuilder: (context, index) {
        final snippet = snippets[index];
        return Padding(
          key: ValueKey(snippet.id),
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(Icons.drag_indicator, size: 20, color: AppColors.textMuted),
                ),
              ),
              Expanded(child: _cardFor(snippet)),
            ],
          ),
        );
      },
    );
  }

  Widget _fill(bool inline, Widget child) {
    return inline
        ? Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: child)
        : Expanded(child: child);
  }

  @override
  Widget build(BuildContext context) {
    final inline = !widget.compact;

    final content = Column(
      mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(
            children: [
              if (widget.compact)
                Expanded(
                  child: Text(tr('Snippet\'ler'), style: Theme.of(context).textTheme.titleSmall),
                )
              else
                const Spacer(),
              TextButton.icon(
                onPressed: () => _openEditor(),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr('Yeni')),
              ),
              if (widget.onClose != null)
                IconButton(
                  tooltip: tr('Kapat'),
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close, size: 20),
                  color: AppColors.greenMuted,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TextField(
            onChanged: (value) => setState(() => _query = value),
            style: Theme.of(context).textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: tr('Snippet ara…'),
              prefixIcon: const Icon(Icons.search, size: 18),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ),
        if (_loading)
          _fill(inline, Center(child: CircularProgressIndicator(color: AppColors.green)))
        else if (_error != null)
          _fill(
            inline,
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _loadSnippets, child: Text(tr('Tekrar dene'))),
                  ],
                ),
              ),
            ),
          )
        else if (_filteredSnippets.isEmpty)
          _fill(inline, Center(child: Text(tr('Henüz snippet yok.'))))
        else
          inline ? _buildList() : Expanded(child: _buildList()),
      ],
    );

    if (widget.compact) {
      return Container(
        height: widget.height ?? 280,
        decoration: BoxDecoration(
          color: AppColors.card,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: content,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: content,
    );
  }
}

class _SnippetCard extends StatelessWidget {
  const _SnippetCard({
    required this.snippet,
    required this.mode,
    required this.onEdit,
    required this.onDelete,
    this.onRun,
    this.onPaste,
  });

  final Snippet snippet;
  final SnippetPanelMode mode;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onRun;
  final VoidCallback? onPaste;

  @override
  Widget build(BuildContext context) {
    final actionStyle = TextButton.styleFrom(
      minimumSize: const Size(40, 32),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Text('{}', style: TextStyle(color: AppColors.greenMuted, fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  snippet.name,
                  style: Theme.of(context).textTheme.labelLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  snippet.content,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace', height: 1.2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (mode == SnippetPanelMode.terminal) ...[
            TextButton(style: actionStyle, onPressed: onRun, child: const Text('RUN')),
            TextButton(style: actionStyle, onPressed: onPaste, child: const Text('PASTE')),
          ],
          IconButton(
            tooltip: tr('Düzenle'),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 18),
            visualDensity: VisualDensity.compact,
            color: AppColors.greenMuted,
          ),
          IconButton(
            tooltip: tr('Sil'),
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, size: 18),
            visualDensity: VisualDensity.compact,
            color: AppColors.greenMuted,
          ),
        ],
      ),
    );
  }
}
