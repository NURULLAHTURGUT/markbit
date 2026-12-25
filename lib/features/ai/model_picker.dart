// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/ai_notifier.dart';
import '../../application/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/platform_info.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../data/repository/settings_store.dart';
import '../../domain/ai/ai_model.dart';
import '../settings/connections/ai_provider_presets.dart';
import '../../core/widgets/kit/text_menu.dart';

/// What the model popover hands back: a model, an effort or both.
typedef ModelChoice = ({String? model, String? effort, String? endpoint});

/// The label shown for a reasoning effort ('' is the provider default).
String effortLabel(BuildContext context, String effort) =>
    context.tr(switch (effort) {
      '' => 'Automatic',
      'none' => 'None',
      'minimal' => 'Minimal',
      'low' => 'Low',
      'medium' => 'Medium',
      'high' => 'High',
      'xhigh' => 'Extra High',
      'max' => 'Max',
      _ => effort,
    });

/// The company behind a model, guessed from its ID (OpenRouter's
/// `vendor/model`) or its display name ("Meta: …"), shown with its logo.
class ModelVendor {
  const ModelVendor(this.id, this.name, this.mark, this.color, [this.brand]);
  final String id, name, mark;
  final Color color;
  final Brand? brand;

  static const _known = <(List<String>, ModelVendor)>[
    (
      ['openai', 'gpt', 'o1', 'o3', 'o4', 'chatgpt', 'davinci', 'codex'],
      ModelVendor('openai', 'OpenAI', 'O', Color(0xFF10A37F), Brand.openAi),
    ),
    (
      ['anthropic', 'claude'],
      ModelVendor(
        'anthropic',
        'Anthropic',
        'A',
        Color(0xFFD97757),
        Brand.anthropic,
      ),
    ),
    (
      ['google', 'gemini', 'gemma', 'palm', 'learnlm'],
      ModelVendor('google', 'Google', 'G', Color(0xFF4285F4), Brand.gemini),
    ),
    (
      ['meta', 'llama', 'muse'],
      ModelVendor('meta', 'Meta', 'M', Color(0xFF0866FF), Brand.meta),
    ),
    (
      ['mistral', 'mixtral', 'codestral', 'ministral', 'pixtral', 'devstral'],
      ModelVendor('mistral', 'Mistral', 'M', Color(0xFFFA520F), Brand.mistral),
    ),
    (
      ['deepseek'],
      ModelVendor(
        'deepseek',
        'DeepSeek',
        'D',
        Color(0xFF4D6BFE),
        Brand.deepSeek,
      ),
    ),
    (
      ['qwen', 'qwq', 'alibaba'],
      ModelVendor('qwen', 'Qwen', 'Q', Color(0xFF615CED), Brand.qwen),
    ),
    (
      ['x-ai', 'xai', 'grok'],
      ModelVendor('xai', 'xAI', 'X', Color(0xFF8A8A8A), Brand.xAi),
    ),
    (
      ['microsoft', 'phi', 'wizardlm'],
      ModelVendor(
        'microsoft',
        'Microsoft',
        'M',
        Color(0xFF00A4EF),
        Brand.microsoft,
      ),
    ),
    (
      ['nvidia', 'nemotron'],
      ModelVendor('nvidia', 'NVIDIA', 'N', Color(0xFF76B900), Brand.nvidia),
    ),
    (
      ['cohere', 'command'],
      ModelVendor('cohere', 'Cohere', 'C', Color(0xFF39594D), Brand.cohere),
    ),
    (
      ['perplexity', 'sonar'],
      ModelVendor(
        'perplexity',
        'Perplexity',
        'P',
        Color(0xFF20808D),
        Brand.perplexity,
      ),
    ),
    (
      ['moonshotai', 'moonshot', 'kimi'],
      ModelVendor(
        'moonshot',
        'Moonshot',
        'K',
        Color(0xFF8A8A8A),
        Brand.moonshot,
      ),
    ),
    (
      ['z-ai', 'zhipu', 'glm', 'thudm'],
      ModelVendor('zhipu', 'Zhipu', 'Z', Color(0xFF3859FF), Brand.zhipu),
    ),
    (
      ['minimax'],
      ModelVendor('minimax', 'MiniMax', 'M', Color(0xFFE2167E), Brand.miniMax),
    ),
    (
      ['amazon', 'nova'],
      ModelVendor('amazon', 'Amazon', 'A', Color(0xFFFF9900), Brand.amazonNova),
    ),
    (
      ['bytedance', 'doubao', 'seed'],
      ModelVendor(
        'bytedance',
        'ByteDance',
        'B',
        Color(0xFF325AB4),
        Brand.byteDance,
      ),
    ),
    (
      ['baidu', 'ernie'],
      ModelVendor('baidu', 'Baidu', 'B', Color(0xFF2932E1), Brand.baidu),
    ),
    (
      ['tencent', 'hunyuan'],
      ModelVendor('tencent', 'Tencent', 'T', Color(0xFF0052D9), Brand.tencent),
    ),
  ];

  static const other = ModelVendor('other', 'Other', '•', Color(0xFF8A8A8A));

  static ModelVendor? _match(String word) {
    final w = word.toLowerCase().trim();
    if (w.isEmpty) return null;
    for (final (keys, vendor) in _known) {
      if (keys.any((k) => w == k || w.startsWith(k))) return vendor;
    }
    return null;
  }

  /// The ID's organisation part wins ("nvidia/llama-…" is NVIDIA), then the
  /// model part, then a "Vendor: Model" display name.
  static ModelVendor of(String modelId, [String? name]) {
    for (final part in modelId.split('/')) {
      if (_match(part.split(':').first) case final v?) return v;
    }
    if (name != null && name.contains(':')) {
      if (_match(name.split(':').first) case final v?) return v;
    }
    return other;
  }
}

/// The vendor's logo beside a model name (a letter mark when unknown).
class VendorMark extends StatelessWidget {
  const VendorMark(this.vendor, {super.key, this.size = 16});
  final ModelVendor vendor;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (vendor.brand case final brand?) {
      return SizedBox.square(
        dimension: size,
        child: Center(child: BrandLogo(brand, size * .92, tile: false)),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: vendor.color.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: Text(
        vendor.mark,
        style: TextStyle(
          color: vendor.color,
          fontSize: size * .62,
          height: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Opens the model popover above [anchor]. Picking a model closes it;
/// reasoning changes apply in place through [onEffort].
Future<ModelChoice?> showModelPopover({
  required BuildContext context,
  required BuildContext anchor,
  required String current,
  required String effort,
  required List<String> Function(String model) effortsOf,
}) {
  final box = anchor.findRenderObject()! as RenderBox;
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final rect = Rect.fromPoints(
    box.localToGlobal(Offset.zero, ancestor: overlay),
    box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
  );
  return Navigator.of(context).push(
    _PopoverRoute<ModelChoice>(
      anchor: rect,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      child: ModelPopover(
        current: current,
        effort: effort,
        effortsOf: effortsOf,
      ),
    ),
  );
}

class _PopoverRoute<T> extends PopupRoute<T> {
  _PopoverRoute({
    required this.anchor,
    required this.child,
    required this.barrierLabel,
  });
  final Rect anchor;
  final Widget child;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 160);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 110);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => CustomSingleChildLayout(
    delegate: _AboveAnchor(anchor),
    child: RepaintBoundary(child: child),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Motion.curve,
      reverseCurve: Curves.easeIn,
    );
    return FadeTransition(
      opacity: curved,
      child: AnimatedBuilder(
        animation: curved,
        child: child,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, 6 * (1 - curved.value)),
          child: child,
        ),
      ),
    );
  }
}

/// Puts the popover above the anchor, right edges aligned, inside the
/// window; below it when there is no room above.
class _AboveAnchor extends SingleChildLayoutDelegate {
  const _AboveAnchor(this.anchor);
  final Rect anchor;
  static const _margin = 8.0, _gap = 6.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        Size(
          constraints.maxWidth - _margin * 2,
          constraints.maxHeight - _margin * 2,
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = (anchor.right - child.width).clamp(
      _margin,
      size.width - child.width - _margin,
    );
    var y = anchor.top - _gap - child.height;
    if (y < _margin) {
      y = (anchor.bottom + _gap).clamp(
        _margin,
        size.height - child.height - _margin,
      );
    }
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_AboveAnchor old) => old.anchor != anchor;
}

extension on AppPalette {
  /// Quiet chip fill that still reads on the dark popover.
  Color get chipFill => isDark ? Colors.white.withValues(alpha: .07) : fill;
}

const _favoritesKey = 'ai_favorite_models_v1';

class ModelPopover extends ConsumerStatefulWidget {
  const ModelPopover({
    super.key,
    required this.current,
    required this.effort,
    required this.effortsOf,
  });

  final String current, effort;
  final List<String> Function(String model) effortsOf;

  @override
  ConsumerState<ModelPopover> createState() => _ModelPopoverState();
}

/// A model in the list with the provider that serves it.
typedef _Entry = ({AiModel model, String endpoint});

class _ModelPopoverState extends ConsumerState<ModelPopover> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();

  /// 'favorites' or a provider's endpoint key.
  late String _tab;
  late String _effort = widget.effort;
  int _highlight = 0;

  /// `endpointKey|modelId`; older entries are bare model IDs of the
  /// provider that was active then.
  Set<String> _favorites = {};

  static const _rowHeight = 34.0;

  String get _currentKey =>
      SettingsStore.endpointKey(ref.read(settingsProvider).aiBaseUrl);

  List<({AiProviderPreset preset, String endpoint})> _providers() {
    final base = ref.watch(settingsProvider).aiBaseUrl;
    final list = connectedAiProviders(
      ref.read(sharedPrefsProvider),
      ref.read(settingsStoreProvider),
      base,
    );
    final key = SettingsStore.endpointKey(base);
    if (base.trim().isNotEmpty &&
        !list.any((l) => SettingsStore.endpointKey(l.endpoint) == key)) {
      // The active endpoint always has a tab, even when it is not one of
      // the presets (or was set up before providers were tracked).
      final preset = aiProviderPresets.firstWhere(
        (p) => SettingsStore.endpointKey(p.endpoint) == key,
        orElse: () => customAiProvider,
      );
      list.insert(0, (preset: preset, endpoint: base));
    }
    return list;
  }

  String? _endpointOf(String tab) {
    if (tab == 'favorites') return null;
    for (final link in _providers()) {
      if (SettingsStore.endpointKey(link.endpoint) == tab) return link.endpoint;
    }
    return null;
  }

  String _favoriteId(String endpoint, String model) =>
      '${SettingsStore.endpointKey(endpoint)}|$model';

  bool _isFavorite(String endpoint, String model) =>
      _favorites.contains(_favoriteId(endpoint, model)) ||
      (SettingsStore.endpointKey(endpoint) == _currentKey &&
          _favorites.contains(model));

  AsyncValue<List<AiModel>> _catalog(String endpoint) =>
      SettingsStore.endpointKey(endpoint) == _currentKey
      ? ref.watch(aiModelsProvider)
      : ref.watch(aiEndpointModelsProvider(endpoint));

  @override
  void initState() {
    super.initState();
    _favorites = {
      ...ref.read(sharedPrefsProvider).getStringList(_favoritesKey) ?? [],
    };
    _tab = _currentKey;
    _search.addListener(() => setState(() => _highlight = 0));
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toggleFavorite(String endpoint, String id) {
    setState(() {
      final key = _favoriteId(endpoint, id);
      if (_isFavorite(endpoint, id)) {
        _favorites
          ..remove(key)
          ..remove(id);
      } else {
        _favorites.add(key);
      }
    });
    ref
        .read(sharedPrefsProvider)
        .setStringList(_favoritesKey, _favorites.toList()..sort());
  }

  /// The rows of the selected tab; a search looks through the selected
  /// provider (or every favorite).
  ({List<_Entry> rows, AsyncValue<List<AiModel>> catalog}) _visible(
    List<({AiProviderPreset preset, String endpoint})> providers,
  ) {
    final query = _search.text.trim().toLowerCase();
    bool hit(AiModel m) =>
        query.isEmpty || '${m.id} ${m.name}'.toLowerCase().contains(query);

    if (_tab == 'favorites') {
      final rows = <_Entry>[];
      AsyncValue<List<AiModel>> state = const AsyncData([]);
      for (final link in providers) {
        final key = SettingsStore.endpointKey(link.endpoint);
        final wanted = _favorites.any(
          (f) =>
              f.startsWith('$key|') || (key == _currentKey && !f.contains('|')),
        );
        if (!wanted) continue;
        final catalog = _catalog(link.endpoint);
        if (catalog.isLoading) state = catalog;
        for (final m in catalog.asData?.value ?? const <AiModel>[]) {
          if (_isFavorite(link.endpoint, m.id) && hit(m)) {
            rows.add((model: m, endpoint: link.endpoint));
          }
        }
      }
      return (rows: rows, catalog: state);
    }
    final endpoint = _endpointOf(_tab) ?? ref.read(settingsProvider).aiBaseUrl;
    final catalog = _catalog(endpoint);
    final rows = [
      for (final m in catalog.asData?.value ?? const <AiModel>[])
        if (hit(m)) (model: m, endpoint: endpoint),
    ];
    if (SettingsStore.endpointKey(endpoint) == _currentKey && query.isEmpty) {
      final i = rows.indexWhere((r) => r.model.id == widget.current);
      if (i > 0) rows.insert(0, rows.removeAt(i));
    }
    return (rows: rows, catalog: catalog);
  }

  void _pick(String id, [String? endpoint]) => Navigator.pop<ModelChoice>(
    context,
    (model: id, effort: null, endpoint: endpoint ?? _endpointOf(_tab)),
  );

  void _setEffort(String effort) {
    setState(() => _effort = effort);
    Navigator.pop<ModelChoice>(context, (
      model: null,
      effort: effort,
      endpoint: null,
    ));
  }

  void _ensureVisible() {
    if (!_scroll.hasClients) return;
    final top = _highlight * _rowHeight;
    final view = _scroll.position.viewportDimension;
    final offset = _scroll.offset;
    if (top < offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > offset + view) {
      _scroll.jumpTo(top + _rowHeight - view);
    }
  }

  KeyEventResult _onKey(List<_Entry> visible, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final ctrl =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (ctrl) {
      const digits = [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit9,
      ];
      final n = digits.indexOf(key);
      if (n >= 0 && n < visible.length) {
        _pick(visible[n].model.id, visible[n].endpoint);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowDown && visible.isNotEmpty) {
      setState(() => _highlight = (_highlight + 1) % visible.length);
      _ensureVisible();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && visible.isNotEmpty) {
      setState(
        () => _highlight = (_highlight - 1 + visible.length) % visible.length,
      );
      _ensureVisible();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (visible.isNotEmpty) {
        final e = visible[_highlight.clamp(0, visible.length - 1)];
        _pick(e.model.id, e.endpoint);
      } else if (_search.text.trim().isNotEmpty) {
        _pick(_search.text.trim());
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      Navigator.pop(context);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final providers = _providers();
    final view = _visible(providers);
    final visible = view.rows;
    final active = ref.watch(aiModelsProvider).asData?.value ?? const [];
    final currentModel = active
        .where((m) => m.id == widget.current)
        .firstOrNull;
    final efforts = ['', ...widget.effortsOf(widget.current)];
    final endpoint = _endpointOf(_tab) ?? ref.watch(settingsProvider).aiBaseUrl;
    final host = Uri.tryParse(endpoint)?.authority ?? '';

    return Material(
      type: MaterialType.transparency,
      child: Container(
        key: const ValueKey('ai-model-popover'),
        width: 620,
        height: 400,
        decoration: BoxDecoration(
          color: p.bgPrimary,
          borderRadius: BorderRadius.circular(Rad.lg),
          border: Border.all(color: p.border),
          boxShadow: p.shadowDropdown,
        ),
        clipBehavior: Clip.antiAlias,
        child: Focus(
          onKeyEvent: (_, e) => _onKey(visible, e),
          child: Column(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _rail(context, providers),
                    VerticalDivider(width: 1, color: p.separator),
                    Expanded(child: _models(context, view.catalog, visible)),
                    VerticalDivider(width: 1, color: p.separator),
                    SizedBox(
                      width: 200,
                      child: _reasoning(context, currentModel, efforts),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.separator),
              _footer(context, host),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rail(
    BuildContext context,
    List<({AiProviderPreset preset, String endpoint})> providers,
  ) {
    final p = context.palette;
    Widget tile(String id, String tip, Widget icon) {
      final selected = _tab == id;
      return Tooltip(
        message: tip,
        preferBelow: false,
        child: AppPressable(
          key: ValueKey('ai-model-tab-$id'),
          onTap: () => setState(() {
            _tab = id;
            _highlight = 0;
            _search.clear();
          }),
          builder: (context, st) => SizedBox(
            height: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 0,
                  top: 10,
                  bottom: 10,
                  child: AnimatedContainer(
                    duration: Motion.fast,
                    width: 2,
                    decoration: BoxDecoration(
                      color: selected ? p.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: Motion.fast,
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? p.fill
                        : st.hovered
                        ? p.menuHover
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(Rad.btn),
                  ),
                  child: icon,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: 52,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: Sp.xs),
        children: [
          tile(
            'favorites',
            context.tr('Favorites'),
            Icon(
              LucideIcons.star,
              size: Density.icon,
              color: _tab == 'favorites' ? p.text : p.iconSecondary,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Divider(height: 1, color: p.separator),
          ),
          for (final link in providers)
            tile(
              SettingsStore.endpointKey(link.endpoint),
              link.preset.brand.name,
              BrandLogo(link.preset.brand, 18, tile: false),
            ),
        ],
      ),
    );
  }

  Widget _models(
    BuildContext context,
    AsyncValue<List<AiModel>> catalog,
    List<_Entry> visible,
  ) {
    final p = context.palette;
    final query = _search.text.trim();
    Widget message(IconData icon, String text) => Center(
      child: Padding(
        padding: const EdgeInsets.all(Sp.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: p.textFaint),
            const SizedBox(height: Sp.sm),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ],
        ),
      ),
    );

    final Widget list;
    if (catalog.isLoading && visible.isEmpty) {
      list = Center(
        child: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: p.textFaint),
        ),
      );
    } else if (visible.isEmpty) {
      list = message(
        catalog.hasError ? LucideIcons.cloudOff : LucideIcons.search,
        catalog.hasError
            ? context.tr(
                'Could not load models. You can enter a model ID below.',
              )
            : _tab == 'favorites' && query.isEmpty
            ? context.tr('Star a model to keep it here.')
            : context.tr('No models found'),
      );
    } else {
      list = ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(horizontal: Sp.xs, vertical: 2),
        itemExtent: _rowHeight,
        itemCount: visible.length,
        itemBuilder: (context, i) {
          final e = visible[i];
          return _ModelRow(
            model: e.model,
            index: i,
            current:
                e.model.id == widget.current &&
                SettingsStore.endpointKey(e.endpoint) == _currentKey,
            highlighted: i == _highlight,
            favorite: _isFavorite(e.endpoint, e.model.id),
            onTap: () => _pick(e.model.id, e.endpoint),
            onHover: () {
              if (_highlight != i) setState(() => _highlight = i);
            },
            onFavorite: () => _toggleFavorite(e.endpoint, e.model.id),
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.sm, Sp.sm, Sp.sm, Sp.xs),
          child: ListenableBuilder(
            listenable: _searchFocus,
            builder: (context, _) => AnimatedContainer(
              duration: Motion.fast,
              height: 34,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: _searchFocus.hasFocus ? p.accent : p.separator,
                  ),
                ),
              ),
              child: Row(
                children: [
                  const SizedBox(width: Sp.xs),
                  Icon(LucideIcons.search, size: 15, color: p.textMuted),
                  const SizedBox(width: Sp.sm),
                  Expanded(
                    child: TextField(
                      contextMenuBuilder: fieldMenu,
                      key: const ValueKey('ai-model-search'),
                      controller: _search,
                      focusNode: _searchFocus,
                      autofocus: true,
                      style: TextStyle(fontSize: Fs.small, color: p.text),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: context.tr('Search models…'),
                        hintStyle: TextStyle(
                          fontSize: Fs.small,
                          color: p.textFaint,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: list),
        if (query.isNotEmpty &&
            _tab != 'favorites' &&
            !visible.any((e) => e.model.id == query))
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.xs, 0, Sp.xs, Sp.xs),
            child: AppPressable(
              key: const ValueKey('ai-model-use-id'),
              onTap: () => _pick(query),
              builder: (context, st) => Container(
                height: _rowHeight,
                padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                decoration: BoxDecoration(
                  color: st.hovered ? p.menuHover : Colors.transparent,
                  borderRadius: BorderRadius.circular(Rad.btn),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.cornerDownLeft,
                      size: 14,
                      color: p.textMuted,
                    ),
                    const SizedBox(width: Sp.sm),
                    Expanded(
                      child: Text(
                        context.tr('Use model ID: {id}', {'id': query}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.text, fontSize: Fs.small),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _reasoning(
    BuildContext context,
    AiModel? model,
    List<String> efforts,
  ) {
    final p = context.palette;
    final name = model?.name ?? widget.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 34,
          margin: const EdgeInsets.fromLTRB(Sp.sm, Sp.sm, Sp.sm, Sp.xs),
          padding: const EdgeInsets.symmetric(horizontal: Sp.xs),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.separator)),
          ),
          child: Row(
            children: [
              Text(
                context.tr('Reasoning'),
                style: TextStyle(
                  color: p.textMuted,
                  fontSize: Fs.small,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: Sp.sm),
              Expanded(
                child: Text(
                  name,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: Sp.xs, vertical: 2),
            children: [
              for (final e in efforts)
                AppPressable(
                  key: ValueKey('ai-effort-$e'),
                  onTap: () => _setEffort(e),
                  builder: (context, st) => Container(
                    height: _rowHeight,
                    padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                    decoration: BoxDecoration(
                      color: st.hovered ? p.menuHover : Colors.transparent,
                      borderRadius: BorderRadius.circular(Rad.btn),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            effortLabel(context, e),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: e == _effort ? p.text : p.textMuted,
                              fontSize: Fs.small,
                              fontWeight: e == _effort
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (e == _effort)
                          Icon(LucideIcons.check, size: 15, color: p.text),
                      ],
                    ),
                  ),
                ),
              if (efforts.length == 1)
                Padding(
                  padding: const EdgeInsets.all(Sp.sm),
                  child: Text(
                    context.tr('This model has no reasoning options.'),
                    style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _footer(BuildContext context, String host) {
    final p = context.palette;
    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
        child: Row(
          children: [
            AppPressable(
              key: const ValueKey('ai-model-refresh'),
              onTap: () => ref.invalidate(aiModelsProvider),
              builder: (context, st) => Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                decoration: BoxDecoration(
                  color: st.hovered ? p.menuHover : p.chipFill,
                  borderRadius: BorderRadius.circular(Rad.btn),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.refreshCw, size: 13, color: p.textMuted),
                    const SizedBox(width: 6),
                    Text(
                      context.tr('Refresh'),
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: Fs.caption,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: Text(
                '↑↓ ${context.tr('to navigate')} · ↵ ${context.tr('to select')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.textFaint, fontSize: Fs.micro),
              ),
            ),
            if (host.isNotEmpty) ...[
              Icon(LucideIcons.server, size: 13, color: p.textFaint),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({
    required this.model,
    required this.index,
    required this.current,
    required this.highlighted,
    required this.favorite,
    required this.onTap,
    required this.onHover,
    required this.onFavorite,
  });

  final AiModel model;
  final int index;
  final bool current, highlighted, favorite;
  final VoidCallback onTap, onHover, onFavorite;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MouseRegion(
      onHover: (_) => onHover(),
      child: AppPressable(
        key: ValueKey('ai-model-row-${model.id}'),
        onTap: onTap,
        pressScale: 1,
        builder: (context, st) => Container(
          padding: const EdgeInsets.only(left: Sp.sm, right: Sp.xs),
          decoration: BoxDecoration(
            color: highlighted ? p.menuHover : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.btn),
          ),
          child: Row(
            children: [
              VendorMark(ModelVendor.of(model.id, model.name)),
              const SizedBox(width: Sp.sm),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Tooltip(
                        message: model.id,
                        waitDuration: const Duration(milliseconds: 600),
                        child: Text(
                          model.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.text,
                            fontSize: Fs.small,
                            fontWeight: current
                                ? FontWeight.w500
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                    if (current) ...[
                      const SizedBox(width: 6),
                      Icon(LucideIcons.check, size: 14, color: p.textMuted),
                    ],
                  ],
                ),
              ),
              if (model.images)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(LucideIcons.image, size: 12, color: p.textFaint),
                ),
              if (highlighted || favorite)
                Tooltip(
                  message: context.tr(
                    favorite ? 'Remove from favorites' : 'Add to favorites',
                  ),
                  child: AppPressable(
                    key: ValueKey('ai-model-star-${model.id}'),
                    onTap: onFavorite,
                    builder: (context, st) => Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        LucideIcons.star,
                        size: 13,
                        color: favorite
                            ? const Color(0xFFE5A50A)
                            : st.hovered
                            ? p.text
                            : p.textFaint,
                      ),
                    ),
                  ),
                ),
              if (index < 9) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.chipFill,
                    borderRadius: BorderRadius.circular(Rad.sm),
                  ),
                  child: Text(
                    '${PlatformInfo.modKey}+${index + 1}',
                    style: TextStyle(color: p.textMuted, fontSize: Fs.micro),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
