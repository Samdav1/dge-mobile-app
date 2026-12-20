import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/dge_input.dart';
import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../workspace/presentation/inbox_page.dart';
import '../../workspace/presentation/negotiations_page.dart';
import '../../workspace/presentation/notification_center.dart';
import '../../workspace/presentation/notification_feed.dart';
import '../../workspace/presentation/rides_page.dart';
import '../../workspace/presentation/points_page.dart';
import '../../workspace/presentation/wallet_page.dart';
import '../domain/ecosystem_repository.dart';
import '../domain/discovery_ranking.dart';
import 'account_page.dart';
import 'ecosystem_error_card.dart';
import 'ecosystem_providers.dart';
import 'marketplace_pages.dart';
import 'service_category_icon.dart';
import 'service_category_picker.dart';
import 'job_contract_drawers.dart';

typedef _DiscoveryInput = (List<CatalogService>, List<ServiceCategory>);
typedef _CategoryInput = (List<ServiceCategory>, String, bool);

final ProviderFamily<DiscoveryRanking, _DiscoveryInput> _ranking = Provider
    .autoDispose
    .family<DiscoveryRanking, _DiscoveryInput>(
      (ref, input) => DiscoveryRanking(
        input.$1.take(EcosystemRepository.catalogPageSize).toList(),
        input.$2,
      ),
    );

final ProviderFamily<List<ServiceCategory>, _CategoryInput> _orderedCategories =
    Provider.autoDispose.family<List<ServiceCategory>, _CategoryInput>((
      ref,
      input,
    ) {
      final (categories, query, ascending) = input;
      final result = categories
          .where((c) => query.isEmpty || matchesServiceCategory(c, query))
          .toList();
      result.sort((a, b) {
        final order = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        if (order == 0) return a.id.compareTo(b.id);
        return ascending ? order : -order;
      });
      return result;
    });

class EcosystemPage extends ConsumerStatefulWidget {
  const EcosystemPage({super.key});

  @override
  ConsumerState<EcosystemPage> createState() => _EcosystemPageState();
}

class _EcosystemPageState extends ConsumerState<EcosystemPage> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _categoryScroll = ScrollController();
  Timer? _debounce;
  String _searchText = '';
  String? _categoryId;
  String? _serviceType;
  int _offset = 0;
  int _tab = 0;
  int _categoryStart = 0;
  bool _loadingMoreCategories = false;
  bool _ascending = true;
  bool _gridView = false;
  bool _browseAll = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    _categoryScroll.dispose();
    super.dispose();
  }

  void _setSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 260),
      () => _applySearch(value),
    );
  }

  void _applySearch(String value) {
    if (_categoryScroll.hasClients) _categoryScroll.jumpTo(0);
    setState(() {
      _searchText = value.trim();
      _categoryStart = 0;
      _offset = 0;
    });
  }

  void _selectCategory(String? category, {ServiceCategory? item}) {
    _debounce?.cancel();
    _searchFocus.unfocus();
    final input = _search.text.trim();
    if (input.isNotEmpty &&
        item != null &&
        matchesServiceCategory(item, input)) {
      _search.clear();
    }
    setState(() {
      _searchText = _search.text.trim();
      if (_categoryId == null && category != null) _gridView = true;
      _categoryId = category;
      _serviceType = null;
      _browseAll = false;
      _offset = 0;
    });
    _scrollToTop();
  }

  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _scrollCategoryFilters() {
    if (!_categoryScroll.hasClients) return;
    final position = _categoryScroll.position;
    final target = position.extentAfter < 2
        ? position.minScrollExtent
        : (position.pixels + position.viewportDimension * .75).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          );
    if (MediaQuery.disableAnimationsOf(context)) {
      _categoryScroll.jumpTo(target);
    } else {
      _categoryScroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _openSection(EcosystemSection section) {
    if (section == EcosystemSection.notifications) {
      if (!ref.read(notificationFeedProvider).isLoading) {
        ref.invalidate(notificationFeedProvider);
      }
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => switch (section) {
          EcosystemSection.notifications => const NotificationCenter(),
          EcosystemSection.ongoing => const NegotiationsPage(
            acceptedOnly: true,
          ),
          _ => _SectionPage(section: section),
        },
      ),
    );
  }

  void _openRides() {
    Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => const RidesPage()));
  }

  void _openAccount() {
    final navigator = Navigator.of(context);
    final dashboard = ModalRoute.of(context);
    void openTab(int value) {
      if (!mounted) return;
      setState(() => _tab = value);
      navigator.popUntil((route) => route == dashboard || route.isFirst);
    }

    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AccountPage(
          navigation: _EcosystemNavigation(selected: _tab, onSelected: openTab),
          onNegotiations: () => navigator.push<void>(
            MaterialPageRoute<void>(
              builder: (_) => NegotiationsPage(
                navigation: _EcosystemNavigation(
                  selected: 1,
                  onSelected: openTab,
                ),
                onBrowseJobs: () => openTab(3),
              ),
            ),
          ),
          onBookRide: _openRides,
          onNotifications: () => _openSection(EcosystemSection.notifications),
          onEscrow: () => _openSection(EcosystemSection.escrow),
          onPoints: () => navigator.push<void>(
            MaterialPageRoute<void>(builder: (_) => const DgePointsPage()),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inbox = _tab == 4;
    final inboxCanvas = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF141414)
        : const Color(0xFFF2F4F6);
    final actions = [
      if (_tab == 0)
        IconButton(
          tooltip: 'Search services',
          onPressed: () {
            _scrollToTop();
            _searchFocus.requestFocus();
          },
          icon: const Icon(Icons.search),
        ),
      NotificationBell(
        onPressed: () => _openSection(EcosystemSection.notifications),
      ),
      IconButton(
        tooltip: 'Account',
        onPressed: _openAccount,
        icon: const Icon(Icons.account_circle, color: dgeGold),
      ),
    ];
    return PopScope<void>(
      canPop: _tab != 0 || _categoryId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tab == 0 && _categoryId != null) _leaveCategory();
      },
      child: Scaffold(
        backgroundColor: inbox
            ? inboxCanvas
            : _tab == 2
            ? WorkspaceWallet.canvasColor(context)
            : Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF191919)
            : const Color(0xFFF8F6FA),
        appBar: DgeAppBar(
          title: ['Ecosystem', 'My Jobs', 'Wallet', 'Posted Jobs', ''][_tab],
          backgroundColor: inbox ? inboxCanvas : null,
          actions: actions,
        ),
        bottomNavigationBar: _EcosystemNavigation(
          selected: _tab,
          onSelected: (value) => setState(() => _tab = value),
        ),
        body: switch (_tab) {
          0 => _catalog(),
          1 => ServicesPortfolio(
            ongoing: JobContractsList(
              openAcceptedRequests: () =>
                  _openSection(EcosystemSection.ongoing),
            ),
          ),
          2 => const WorkspaceWallet(),
          3 => const JobBoard(),
          _ => const WorkspaceInbox(),
        },
      ),
    );
  }

  void _leaveCategory() {
    _search.clear();
    _selectCategory(null);
  }

  Widget _catalog() {
    final theme = Theme.of(context);
    final categories = ref.watch(categoriesProvider);
    final query = (
      search: _searchText,
      categoryId: _categoryId,
      offset: _offset,
      type: _serviceType,
    );
    final provider = servicesProvider(query);
    final services = ref.watch(provider);
    final filtered =
        _browseAll ||
        _categoryId != null ||
        _searchText.isNotEmpty ||
        _offset > 0;

    Future<void> refresh() async {
      ref.invalidate(categoriesProvider);
      ref.invalidate(provider);
      try {
        await Future.wait([
          ref.read(categoriesProvider.future),
          ref.read(provider.future),
        ]);
      } on Exception {
        // The providers render a retry state.
      }
    }

    if (_categoryId case final categoryId?) {
      final items = categories.value ?? const <ServiceCategory>[];
      return _browseCategory(
        categoryId: categoryId,
        categories: items,
        services: services,
        refresh: refresh,
        retry: () => ref.invalidate(provider),
      );
    }

    return RefreshIndicator(
      onRefresh: refresh,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Discover Services',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _openRides,
                    icon: const Icon(Icons.local_taxi_outlined, size: 16),
                    label: const Text('Book ride'),
                  ),
                ],
              ),
              Text(
                'Find service providers and specialists.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              _catalogSearch(),
              const SizedBox(height: 10),
              categories.when(
                data: _categoryPanel,
                loading: () => const LinearProgressIndicator(),
                error: (error, _) =>
                    _Retry(error, () => ref.invalidate(categoriesProvider)),
              ),
              const SizedBox(height: 14),
              services.when(
                data: (items) => filtered
                    ? _results(
                        items
                            .take(EcosystemRepository.catalogPageSize)
                            .toList(),
                        canGoNext:
                            items.length > EcosystemRepository.catalogPageSize,
                      )
                    : _featured(items, categories.value ?? const []),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) =>
                    _Retry(error, () => ref.invalidate(provider)),
              ),
              const SizedBox(height: 18),
              _Card(
                child: ListTile(
                  leading: const _GoldIcon(Icons.shield_outlined),
                  title: const Text('DGE Escrow & Trust'),
                  subtitle: const Text(
                    'View your protected payments and contracts.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openSection(EcosystemSection.escrow),
                ),
              ),
              if (!filtered && (services.value?.isNotEmpty ?? false))
                _CatalogActionButton(
                  label: 'Browse all services',
                  onPressed: () {
                    setState(() {
                      _browseAll = true;
                      _offset = 0;
                    });
                    _scrollToTop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _catalogSearch({bool inCategory = false}) => DgeInput(
    label: inCategory
        ? 'Search this category'
        : 'Search services or categories',
    controller: _search,
    focusNode: _searchFocus,
    textInputAction: TextInputAction.search,
    prefixIcon: const Icon(Icons.search),
    onChanged: _setSearch,
    onSubmitted: (value) {
      _debounce?.cancel();
      _applySearch(value);
    },
    suffixIcon: _searchText.isEmpty
        ? null
        : IconButton(
            tooltip: 'Clear search',
            icon: const Icon(Icons.close),
            onPressed: () {
              _search.clear();
              _debounce?.cancel();
              _applySearch('');
            },
          ),
  );

  Widget _browseCategory({
    required String categoryId,
    required List<ServiceCategory> categories,
    required AsyncValue<List<CatalogService>> services,
    required Future<void> Function() refresh,
    required VoidCallback retry,
  }) {
    final theme = Theme.of(context);
    final category = categories
        .where((item) => item.id == categoryId)
        .firstOrNull;
    final name = category?.name ?? 'Category';
    return RefreshIndicator(
      onRefresh: refresh,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _leaveCategory,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('Back to Ecosystem'),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              _Card(
                radius: 20,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _catalogSearch(inCategory: true),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: categories.isEmpty
                            ? null
                            : () => _pickCategory(categories, categoryId),
                        child: Row(
                          children: [
                            const Icon(Icons.category_outlined, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.expand_more, size: 18),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      DropdownButtonFormField<String>(
                        key: ValueKey((categoryId, _serviceType)),
                        initialValue: _serviceType ?? '',
                        decoration:
                            dgeSelectDecoration(
                              context,
                              label: 'Service type',
                            ).copyWith(
                              isDense: true,
                              prefixIcon: const Icon(Icons.tune, size: 18),
                            ),
                        items: const [
                          DropdownMenuItem(value: '', child: Text('All Types')),
                          DropdownMenuItem(
                            value: 'online',
                            child: Text('Online'),
                          ),
                          DropdownMenuItem(
                            value: 'physical',
                            child: Text('In person'),
                          ),
                          DropdownMenuItem(
                            value: 'hybrid',
                            child: Text('Hybrid'),
                          ),
                        ],
                        onChanged: (value) => setState(() {
                          _serviceType = value == '' ? null : value;
                          _offset = 0;
                        }),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              services.when(
                data: (items) {
                  if (items.isEmpty && _offset == 0) {
                    final filtered =
                        _searchText.isNotEmpty || _serviceType != null;
                    return _emptyCategory(category, name, filtered: filtered);
                  }
                  return _Card(
                    radius: 20,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: _results(
                        items
                            .take(EcosystemRepository.catalogPageSize)
                            .toList(),
                        categoryName: name,
                        canGoNext:
                            items.length > EcosystemRepository.catalogPageSize,
                      ),
                    ),
                  );
                },
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                ),
                error: (error, _) => _Retry(error, retry),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickCategory(
    List<ServiceCategory> categories,
    String selected,
  ) async {
    final category = await showDgeBottomSheet<ServiceCategory>(
      context: context,
      builder: (_) =>
          ServiceCategoryPicker(categories: categories, selected: selected),
    );
    if (mounted && category != null) {
      _selectCategory(category.id, item: category);
    }
  }

  Widget _emptyCategory(
    ServiceCategory? category,
    String name, {
    required bool filtered,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: dgeGold.withValues(alpha: .08),
        border: Border.all(color: dgeGold.withValues(alpha: .34)),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          if (category == null)
            const _GoldIcon(Icons.inventory_2_outlined)
          else
            ServiceCategoryIcon(category),
          const SizedBox(height: 14),
          Text(
            filtered ? 'No matching services' : 'No services yet',
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            filtered
                ? 'Try another search or service type.'
                : 'No approved services are listed in $name yet.',
            style: TextStyle(color: colors.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          _CatalogActionButton(
            label: filtered ? 'Clear filters' : 'List Your Service',
            onPressed: filtered
                ? () {
                    _debounce?.cancel();
                    _search.clear();
                    setState(() {
                      _searchText = '';
                      _serviceType = null;
                      _offset = 0;
                    });
                  }
                : () async {
                    final saved = await openServiceEditor(
                      context,
                      categoryId: _categoryId,
                    );
                    if (!mounted || saved != true) return;
                    ref.invalidate(ownedServicesProvider);
                    ref.invalidate(servicesProvider);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Service submitted for review.'),
                      ),
                    );
                  },
          ),
        ],
      ),
    );
  }

  Future<void> _showMoreCategories(int start) async {
    if (_loadingMoreCategories) return;
    setState(() => _loadingMoreCategories = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    setState(() => _categoryStart = start + 8);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) setState(() => _loadingMoreCategories = false);
  }

  Widget _categoryPanel(List<ServiceCategory> categories) {
    final searching = _searchText.isNotEmpty;
    final sorted = ref.watch(
      _orderedCategories((categories, _searchText, _ascending)),
    );
    final lastStart = sorted.isEmpty ? 0 : ((sorted.length - 1) ~/ 8) * 8;
    final start = _categoryStart.clamp(0, lastStart);
    final visible = sorted.skip(start).take(8);
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(14) / 14;
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.labelLarge;
    final countStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final titleLine =
        scaler.scale(titleStyle?.fontSize ?? 14) * (titleStyle?.height ?? 1.4);
    final countLine =
        scaler.scale(countStyle?.fontSize ?? 12) * (countStyle?.height ?? 1.4);
    final tileHeight = (22 + 2 * titleLine + countLine).ceilToDouble().clamp(
      62.0,
      double.infinity,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 38 + 14 * (scale - 1).clamp(0, 2),
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(
                    dragDevices: {
                      ...ScrollConfiguration.of(context).dragDevices,
                      PointerDeviceKind.mouse,
                    },
                  ),
                  child: ListView.builder(
                    controller: _categoryScroll,
                    primary: false,
                    scrollDirection: Axis.horizontal,
                    itemCount: sorted.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) return _chip('All', null);
                      final category = sorted[index - 1];
                      return _chip(category.name, category.id, item: category);
                    },
                  ),
                ),
              ),
            ),
            if (sorted.isNotEmpty)
              IconButton(
                tooltip: 'Scroll category filters',
                onPressed: _scrollCategoryFilters,
                color: dgeGold,
                icon: const Icon(Icons.chevron_right),
              ),
          ],
        ),
        if (_categoryId == null) ...[
          const SizedBox(height: 8),
          _SectionTitle(
            searching ? 'Matching categories' : 'Service Categories',
            singleLine: true,
            detail: '${sorted.length} categories',
            action: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(40, 44),
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: () => setState(() {
                _ascending = !_ascending;
                _categoryStart = 0;
              }),
              child: Text(_ascending ? 'A–Z' : 'Z–A'),
            ),
          ),
          if (sorted.isEmpty)
            Text(
              searching
                  ? 'No categories match your search.'
                  : 'No categories are available.',
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final minTileWidth = 150 * scale.clamp(1, 1.5);
              final columns = ((constraints.maxWidth + 8) / (minTileWidth + 8))
                  .floor()
                  .clamp(1, constraints.maxWidth >= 640 ? 3 : 2);
              final width =
                  (constraints.maxWidth - 8 * (columns - 1)) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final category in visible)
                    SizedBox(
                      width: width,
                      height: tileHeight,
                      child: _Card(
                        child: InkWell(
                          onTap: () =>
                              _selectCategory(category.id, item: category),
                          child: Padding(
                            padding: const EdgeInsets.all(9),
                            child: Row(
                              children: [
                                ServiceCategoryIcon(category),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        category.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: titleStyle,
                                      ),
                                      if (category.count case final count?)
                                        Text(
                                          '$count available',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: countStyle,
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (start > 0)
            TextButton(
              onPressed: () => setState(() => _categoryStart = start - 8),
              child: const Text('Previous categories'),
            ),
          if (sorted.length > start + 8 || _loadingMoreCategories)
            _CatalogActionButton(
              label: 'Show more categories',
              loading: _loadingMoreCategories,
              onPressed: () => _showMoreCategories(start),
            ),
        ],
      ],
    );
  }

  Widget _chip(String label, String? category, {ServiceCategory? item}) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          avatar: item == null
              ? const Icon(Icons.grid_view_rounded, size: 14)
              : ServiceCategoryIcon(
                  item,
                  compact: true,
                  color: _categoryId == category ? Colors.white : null,
                ),
          selectedColor: dgeGold,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          labelPadding: const EdgeInsets.symmetric(horizontal: 5),
          showCheckmark: false,
          iconTheme: IconThemeData(
            color: _categoryId == category ? Colors.white : null,
          ),
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF242424)
              : const Color(0xFFEFECEF),
          labelStyle: TextStyle(
            color: _categoryId == category ? Colors.white : null,
            fontWeight: FontWeight.w600,
          ),
          visualDensity: VisualDensity.compact,
          side: BorderSide.none,
          selected: _categoryId == category,
          onSelected: (_) => _selectCategory(category, item: item),
        ),
      );

  Widget _featured(
    List<CatalogService> services,
    List<ServiceCategory> categories,
  ) {
    if (services.isEmpty) {
      return const Text('No approved services are available.');
    }
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final highlightHeight =
        212 + 110 * (textScale - 1).clamp(0, double.infinity);
    final ranking = ref.watch(_ranking((services, categories)));
    final highlights = ranking.highlights;
    final reviewed = ranking.reviewed;
    final prices = ranking.prices;
    final spotlights = ranking.spotlights;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Verified Highlights', detail: 'Priority'),
        const SizedBox(height: 8),
        SizedBox(
          height: highlightHeight.toDouble(),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: highlights.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) => _highlight(highlights[index]),
          ),
        ),
        const SizedBox(height: 20),
        if (spotlights.isNotEmpty) ...[
          _SectionTitle(
            'Category Spotlights',
            singleLine: true,
            action: TextButton(
              onPressed: () {
                setState(() => _categoryStart = 0);
                _scrollToTop();
              },
              child: const Text('View All'),
            ),
          ),
          for (final category in spotlights)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _Card(
                child: ListTile(
                  leading: ServiceCategoryIcon(category),
                  title: Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: category.description == null
                      ? null
                      : Text(
                          category.description!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: _CatalogBadge(
                    'From ₦${_price(prices[category.id]!)}',
                  ),
                  onTap: () => _selectCategory(category.id, item: category),
                ),
              ),
            ),
          const SizedBox(height: 20),
        ],
        if (reviewed.isNotEmpty) ...[
          const _SectionTitle('Top Rated & Reviews'),
          for (final service in reviewed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: dgeGold,
                        foregroundColor: Colors.white,
                        child: Text(_initials(service.provider)),
                      ),
                      title: Text(service.provider),
                      subtitle: Text(
                        '${service.averageRating!.toStringAsFixed(1)} ★ · '
                        '${service.reviews.length} reviews',
                      ),
                      trailing: FilledButton(
                        onPressed: () => _openService(service),
                        child: const Text('Book'),
                      ),
                      onTap: () => _openService(service),
                    ),
                    if (service.reviews.first.comment.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          '“${service.reviews.first.comment}”',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _highlight(CatalogService service) => SizedBox(
    width: 176,
    child: _Card(
      radius: 17,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                _ServiceImage(service, height: 72),
                if (service.averageRating case final rating?)
                  PositionedDirectional(
                    end: 5,
                    top: 5,
                    child: _CatalogBadge('★ ${rating.toStringAsFixed(1)}'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              service.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              '₦${_price(service.price)}',
              style: const TextStyle(color: dgeGold),
            ),
            const Spacer(),
            OutlinedButton(
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.hovered)
                      ? Colors.white
                      : dgeGold,
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.hovered)
                      ? dgeGold
                      : Colors.white,
                ),
                overlayColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.hovered) &&
                          !states.contains(WidgetState.pressed) &&
                          !states.contains(WidgetState.focused)
                      ? Colors.transparent
                      : null,
                ),
                side: const WidgetStatePropertyAll(BorderSide(color: dgeGold)),
              ),
              onPressed: () => _openService(service),
              child: const Text('Request service'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _results(
    List<CatalogService> items, {
    required bool canGoNext,
    String? categoryName,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SectionTitle(
        categoryName ??
            (_searchText.isEmpty ? 'Available services' : 'Search results'),
        detail: categoryName == null
            ? null
            : '${items.length}${canGoNext ? '+' : ''} '
                  '${items.length == 1 ? 'service' : 'services'}',
        action: IconButton(
          tooltip: _gridView ? 'Show service list' : 'Show service grid',
          onPressed: () => setState(() => _gridView = !_gridView),
          icon: Icon(_gridView ? Icons.view_list_outlined : Icons.grid_view),
        ),
      ),
      if (items.isEmpty) const Text('No services match your filters.'),
      if (_gridView)
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 600
                ? 3
                : constraints.maxWidth < 300
                ? 1
                : 2;
            final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final service in items)
                  SizedBox(
                    width: width,
                    child: _Card(
                      child: InkWell(
                        onTap: () => _openService(service),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                              child: _ServiceImage(service, height: 96),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    service.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  _ServiceLabels(service),
                                  const SizedBox(height: 6),
                                  Text(
                                    '₦${_price(service.price)}',
                                    style: const TextStyle(
                                      color: dgeGold,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    service.provider,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        )
      else
        for (final service in items)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: _Card(
              child: ListTile(
                leading: SizedBox(
                  width: 48,
                  child: _ServiceImage(service, height: 44),
                ),
                title: Text(service.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text(service.provider), _ServiceLabels(service)],
                ),
                trailing: Text('₦${_price(service.price)}'),
                onTap: () => _openService(service),
              ),
            ),
          ),
      if (_offset > 0 || canGoNext)
        OverflowBar(
          alignment: MainAxisAlignment.center,
          children: [
            if (_offset > 0)
              TextButton(
                onPressed: () =>
                    _goToPage(_offset - EcosystemRepository.catalogPageSize),
                child: const Text('Previous'),
              ),
            if (canGoNext)
              TextButton(
                onPressed: () =>
                    _goToPage(_offset + EcosystemRepository.catalogPageSize),
                child: const Text('Next'),
              ),
          ],
        ),
    ],
  );

  void _goToPage(int offset) {
    setState(() => _offset = offset);
    _scrollToTop();
  }

  Future<void> _openService(CatalogService service) async {
    final destination = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => _ServicePage(
          service: service,
          onNotifications: () => _openSection(EcosystemSection.notifications),
          onAccount: _openAccount,
          onBookRide: _openRides,
        ),
      ),
    );
    if (mounted && destination != null) {
      setState(() => _tab = destination);
    }
  }
}

class _EcosystemNavigation extends StatelessWidget {
  const _EcosystemNavigation({
    required this.selected,
    required this.onSelected,
  });

  static const _barHeight = 62.0;

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF202020) : Colors.white;
    final muted = dark ? const Color(0xFFAAAAAF) : const Color(0xFF8E8E93);
    return CustomPaint(
      painter: _WalletNavigationSurface(surface: surface, dark: dark),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: _WalletNavigationSurface.rise),
            child: NavigationBarTheme(
              data: NavigationBarThemeData(
                iconTheme: WidgetStateProperty.resolveWith(
                  (states) => IconThemeData(
                    size: 22,
                    color: states.contains(WidgetState.selected)
                        ? dgeGold
                        : muted,
                  ),
                ),
                labelTextStyle: WidgetStateProperty.resolveWith(
                  (states) => theme.textTheme.labelSmall?.copyWith(
                    fontSize: 11,
                    color: states.contains(WidgetState.selected)
                        ? theme.colorScheme.onSurface
                        : muted,
                  ),
                ),
              ),
              child: NavigationBar(
                height: _barHeight,
                elevation: 0,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                indicatorColor: Colors.transparent,
                selectedIndex: selected,
                onDestinationSelected: onSelected,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.hub_outlined),
                    label: 'Ecosystem',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.work_outline),
                    label: 'My Jobs',
                  ),
                  NavigationDestination(
                    icon: SizedBox.square(dimension: 24),
                    label: 'Wallet',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.assignment_outlined),
                    label: 'Posted',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.inbox_outlined),
                    label: 'Inbox',
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 3,
            left: 0,
            right: 0,
            child: Center(
              child: ExcludeSemantics(
                child: GestureDetector(
                  key: const ValueKey('raised-wallet-tab'),
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelected(2),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected == 2 ? dgeGold : surface,
                      border: Border.all(
                        color: selected == 2 ? surface : dgeGold,
                        width: selected == 2 ? 3 : 1.5,
                      ),
                      boxShadow: [
                        if (selected == 2)
                          BoxShadow(
                            color: dgeGold.withValues(alpha: .35),
                            offset: const Offset(0, 4),
                            blurRadius: 12,
                          ),
                      ],
                    ),
                    child: Icon(
                      Icons.account_balance_wallet_outlined,
                      color: selected == 2 ? Colors.white : dgeGold,
                      size: 23,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WalletNavigationSurface extends CustomPainter {
  const _WalletNavigationSurface({required this.surface, required this.dark});

  static const rise = 19.0;
  final Color surface;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    final shoulder = center.clamp(0.0, 64.0);
    final path = Path()
      ..moveTo(0, rise)
      ..lineTo(center - shoulder, rise)
      ..cubicTo(
        center - shoulder * .62,
        rise,
        center - shoulder * .60,
        0,
        center,
        0,
      )
      ..cubicTo(
        center + shoulder * .60,
        0,
        center + shoulder * .62,
        rise,
        center + shoulder,
        rise,
      )
      ..lineTo(size.width, rise)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawShadow(
      path,
      Colors.black.withValues(alpha: dark ? .30 : .12),
      8,
      true,
    );
    canvas.drawPath(path, Paint()..color = surface);
  }

  @override
  bool shouldRepaint(_WalletNavigationSurface oldDelegate) =>
      oldDelegate.surface != surface || oldDelegate.dark != dark;
}

class _ServicePage extends ConsumerStatefulWidget {
  const _ServicePage({
    required this.service,
    required this.onNotifications,
    required this.onAccount,
    required this.onBookRide,
  });

  final CatalogService service;
  final VoidCallback onNotifications;
  final VoidCallback onAccount;
  final VoidCallback onBookRide;

  @override
  ConsumerState<_ServicePage> createState() => _ServicePageState();
}

class _ServicePageState extends ConsumerState<_ServicePage> {
  int _reviewOffset = 0;
  static const _reviewPageSize = 8;
  bool _submitting = false;
  bool _sent = false;
  ServiceOffer? _draftOffer;
  String? _message;
  EcosystemFailure? _failure;

  Future<void> _request([ServiceOffer? offer]) async {
    if (_submitting || _sent) return;
    final session = ref.read(authControllerProvider).session;
    if (session == null) {
      setState(() {
        _failure = const EcosystemFailure(
          'Sign in again before applying for this service.',
          kind: EcosystemFailureKind.signIn,
        );
      });
      return;
    }
    setState(() {
      _submitting = true;
      _message = null;
      _failure = null;
    });
    try {
      final repository = ref.read(ecosystemRepositoryProvider);
      if (offer == null) {
        await repository.requestService(session.accessToken, widget.service);
      } else {
        await repository.requestService(
          session.accessToken,
          widget.service,
          offer: offer,
        );
      }
      if (!mounted) return;
      ref.invalidate(ecosystemEntriesProvider(EcosystemSection.requests));
      setState(() {
        _sent = true;
        _message = 'Request sent to ${widget.service.provider}.';
      });
    } on EcosystemFailure catch (error) {
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _negotiate() async {
    final offer = await showDgeBottomSheet<ServiceOffer>(
      context: context,
      builder: (_) => _ServiceOfferSheet(
        listedPrice: widget.service.price,
        initial: _draftOffer,
      ),
    );
    if (!mounted || offer == null) return;
    _draftOffer = offer;
    await _request(offer);
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final names = categories
        .where((item) => service.categoryIds.contains(item.id))
        .map((item) => item.name)
        .join(', ');
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? const Color(0xFF191919)
          : const Color(0xFFF8F6FA),
      appBar: DgeAppBar(
        title: '',
        actions: [
          IconButton(
            tooltip: 'Book ride',
            icon: const Icon(Icons.local_taxi_outlined),
            onPressed: widget.onBookRide,
          ),
          NotificationBell(onPressed: widget.onNotifications),
          IconButton(
            tooltip: 'Account',
            icon: const Icon(Icons.account_circle, color: dgeGold),
            onPressed: widget.onAccount,
          ),
        ],
      ),
      bottomNavigationBar: _EcosystemNavigation(
        selected: 0,
        onSelected: (value) => Navigator.pop(context, value),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
            children: [
              Text(
                'Service Details',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              _Card(
                radius: 22,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ServiceImage(
                        service,
                        height: (MediaQuery.sizeOf(context).width * .46).clamp(
                          144.0,
                          248.0,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        service.name,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 5),
                      _ServiceLabels(service, showRating: false),
                      const SizedBox(height: 12),
                      Text(
                        '₦${_price(service.price)}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (service.description.isNotEmpty) ...[
                        Text(
                          'About the Service',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          service.description,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ],
                      if (names.isNotEmpty) ...[
                        const Divider(height: 24),
                        Text(
                          'Category · $names',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 16),
                      Text(
                        'Service Reviews',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (service.reviews.isEmpty)
                        Text(
                          'No reviews yet.',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      for (final review
                          in service.reviews
                              .skip(_reviewOffset)
                              .take(_reviewPageSize))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _ServiceReviewCard(review),
                        ),
                      if (service.reviews.length > _reviewPageSize)
                        OverflowBar(
                          children: [
                            if (_reviewOffset > 0)
                              TextButton(
                                onPressed: () => setState(
                                  () => _reviewOffset -= _reviewPageSize,
                                ),
                                child: const Text('Previous reviews'),
                              ),
                            if (_reviewOffset + _reviewPageSize <
                                service.reviews.length)
                              TextButton(
                                onPressed: () => setState(
                                  () => _reviewOffset += _reviewPageSize,
                                ),
                                child: const Text('Next reviews'),
                              ),
                          ],
                        ),
                      const SizedBox(height: 10),
                      if (_failure case final error?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: EcosystemErrorCard(
                            failure: error,
                            fallbackTitle: 'Could not send your request',
                          ),
                        ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: dgeGold,
                          disabledBackgroundColor: _submitting ? dgeGold : null,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: _submitting || _sent ? null : _request,
                        child: ButtonLoadingLabel(
                          loading: _submitting,
                          label: 'Apply',
                        ),
                      ),
                      const SizedBox(height: 6),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: dgeGold,
                          side: const BorderSide(color: dgeGold),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: _submitting || _sent ? null : _negotiate,
                        child: const Text('Make Negotiation'),
                      ),
                      if (_message case final message?)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(message),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _ServiceProviderCard(service),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServiceReviewCard extends StatelessWidget {
  const _ServiceReviewCard(this.review);

  final ServiceReview review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = review.createdAt;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? const Color(0xFF303030)
            : const Color(0xFFF5F5F7),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.account_circle_outlined, size: 22),
              if (date != null)
                Text(
                  MaterialLocalizations.of(context)
                      .formatMediumDate(date.toLocal()),
                  style: theme.textTheme.labelSmall,
                ),
              Semantics(
                label: '${review.rating} out of 5 stars',
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(
                      5,
                      (index) => Icon(
                        index < review.rating ? Icons.star : Icons.star_outline,
                        size: 15,
                        color: dgeGold,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (review.comment.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(review.comment, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

class _ServiceProviderCard extends StatelessWidget {
  const _ServiceProviderCard(this.service);

  final CatalogService service;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Card(
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: dgeGold,
                foregroundColor: Colors.white,
                child: Text(_initials(service.provider)),
              ),
              title: Text(
                service.provider,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Service provider'),
            ),
            if (service.providerBio case final bio?) Text(bio),
            const Divider(height: 24),
            Text('Contact Information', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            if (service.publicLinks.isEmpty)
              Text(
                'No public contact links listed.',
                style: theme.textTheme.bodySmall,
              ),
            for (final entry in service.publicLinks.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _GoldIcon(
                  entry.key == 'website' ? Icons.language : Icons.link,
                ),
                title: Text(
                  entry.key == 'website'
                      ? 'Website'
                      : entry.key.replaceFirst(
                          entry.key[0],
                          entry.key[0].toUpperCase(),
                        ),
                ),
                subtitle: Text(entry.value.host),
                trailing: const Icon(Icons.open_in_new, size: 17),
                onTap: () async {
                  if (!await launchUrl(
                        entry.value,
                        mode: LaunchMode.externalApplication,
                      ) &&
                      context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Could not open this link.'),
                      ),
                    );
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ServiceOfferSheet extends StatefulWidget {
  const _ServiceOfferSheet({required this.listedPrice, this.initial});

  final num listedPrice;
  final ServiceOffer? initial;

  @override
  State<_ServiceOfferSheet> createState() => _ServiceOfferSheetState();
}

class _ServiceOfferSheetState extends State<_ServiceOfferSheet> {
  late final _priceInput = TextEditingController(
    text: widget.initial == null ? '' : _price(widget.initial!.cents / 100),
  );
  late final _messageInput = TextEditingController(
    text: widget.initial?.message,
  );
  String? _error;

  @override
  void dispose() {
    _priceInput.dispose();
    _messageInput.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = _priceInput.text.trim();
    if (!RegExp(r'^[0-9]{1,10}(\.[0-9]{1,2})?$').hasMatch(amount)) {
      setState(() => _error = 'Enter a valid proposed price.');
      return;
    }
    final parts = amount.split('.');
    final cents =
        int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
    if (cents == 0) {
      setState(() => _error = 'Enter a price above zero.');
      return;
    }
    Navigator.of(context)
        .pop<ServiceOffer>((cents: cents, message: _messageInput.text.trim()));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Make Negotiation',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        Text('Listed price · ${_price(widget.listedPrice)}'),
        const SizedBox(height: 12),
        DgeInput(
          label: 'Proposed price',
          controller: _priceInput,
          currency: true,
          errorText: _error,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: 10),
        DgeInput(
          label: 'Message (optional)',
          controller: _messageInput,
          maxLines: 3,
          maxLength: 300,
        ),
        FilledButton(onPressed: _submit, child: const Text('Send Offer')),
      ],
    ),
  );
}

class _SectionPage extends StatelessWidget {
  const _SectionPage({required this.section});

  final EcosystemSection section;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: section != EcosystemSection.escrow
        ? null
        : Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF121212)
        : const Color(0xFFF8F7F4),
    appBar: DgeAppBar(
      backgroundColor:
          section == EcosystemSection.escrow &&
              Theme.of(context).brightness == Brightness.light
          ? Colors.white
          : null,
      title: switch (section) {
        EcosystemSection.notifications => 'Notifications',
        EcosystemSection.escrow => 'Escrow Contracts',
        _ => 'Service requests',
      },
    ),
    body: section == EcosystemSection.escrow
        ? const JobContractsList(escrowHub: true)
        : _SectionBody(section: section),
  );
}

class _SectionBody extends ConsumerWidget {
  const _SectionBody({required this.section});

  final EcosystemSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ecosystemEntriesProvider(section);
    return ref
        .watch(provider)
        .when(
          data: (items) => RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(provider);
              try {
                await ref.read(provider.future);
              } on Exception {
                // The provider renders a retry state.
              }
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: items.isEmpty ? 1 : items.length,
              itemBuilder: (context, index) {
                if (items.isEmpty) {
                  return const Center(child: Text('Nothing to show yet.'));
                }
                final item = items[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _Card(
                    child: ListTile(
                      title: Text(item.title),
                      subtitle: item.subtitle == null
                          ? null
                          : Text(item.subtitle!),
                    ),
                  ),
                );
              },
            ),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              Center(child: _Retry(error, () => ref.invalidate(provider))),
        );
  }
}

class _Retry extends StatelessWidget {
  const _Retry(this.error, this.retry);

  final Object error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        error is EcosystemFailure
            ? (error as EcosystemFailure).message
            : 'Something went wrong.',
      ),
      TextButton(onPressed: retry, child: const Text('Retry')),
    ],
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.radius = 13});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF242424)
        : Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
    child: child,
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(
    this.title, {
    this.detail,
    this.action,
    this.singleLine = false,
  });

  final String title;
  final String? detail;
  final Widget? action;
  final bool singleLine;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        fit: singleLine ? FlexFit.tight : FlexFit.loose,
        child: Text(
          title,
          maxLines: singleLine ? 1 : null,
          overflow: singleLine ? TextOverflow.ellipsis : null,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
      if (detail case final label?) ...[
        const SizedBox(width: 7),
        DecoratedBox(
          decoration: BoxDecoration(
            color: dgeGold.withValues(alpha: .19),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: dgeGold),
            ),
          ),
        ),
      ],
      if (action case final trailing?) ...[
        if (!singleLine) const Spacer(),
        trailing,
      ],
    ],
  );
}

class _GoldIcon extends StatelessWidget {
  const _GoldIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(
      color: dgeGold.withValues(alpha: .21),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Icon(icon, size: 19, color: dgeGold),
  );
}

class _ServiceImage extends StatelessWidget {
  const _ServiceImage(this.service, {required this.height});

  final CatalogService service;
  final double height;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: dgeGold.withValues(alpha: .16),
      child: Center(
        child: Icon(
          inferServiceIcon(service.name) ??
              inferServiceIcon(service.description) ??
              Icons.design_services_outlined,
          color: dgeGold,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: service.image == null
            ? placeholder
            : LayoutBuilder(
                builder: (context, constraints) {
                  final pixels =
                      constraints.maxWidth *
                      MediaQuery.devicePixelRatioOf(context);
                  final width = ((pixels / 64).ceil() * 64).clamp(64, 960);
                  return Image.network(
                    service.image.toString(),
                    cacheWidth: width,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => placeholder,
                  );
                },
              ),
      ),
    );
  }
}

String _price(num amount) =>
    amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2);

String _initials(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .where((part) => part.isNotEmpty)
    .take(2)
    .map((part) => part.characters.first.toUpperCase())
    .join();

class _CatalogActionButton extends StatelessWidget {
  const _CatalogActionButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Center(
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: dgeGold,
          disabledBackgroundColor: dgeGold,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const StadiumBorder(),
        ),
        onPressed: loading ? null : onPressed,
        child: ButtonLoadingLabel(label: label, loading: loading),
      ),
    ),
  );
}

class _ServiceLabels extends StatelessWidget {
  const _ServiceLabels(this.service, {this.showRating = true});

  final CatalogService service;
  final bool showRating;

  @override
  Widget build(BuildContext context) {
    final type = switch (service.type) {
      'online' => 'Online',
      'physical' => 'In person',
      'hybrid' => 'Hybrid',
      _ => null,
    };
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      children: [
        if (service.status == 'approved') const _CatalogBadge('Approved'),
        if (type != null) _CatalogBadge(type),
        if (showRating && service.averageRating != null)
          _CatalogBadge('★ ${service.averageRating!.toStringAsFixed(1)}'),
      ],
    );
  }
}

class _CatalogBadge extends StatelessWidget {
  const _CatalogBadge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: dgeGold,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
      ),
    ),
  );
}
