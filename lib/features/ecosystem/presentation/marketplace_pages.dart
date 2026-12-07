import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';
import 'create_service_drawer.dart';
import 'ecosystem_providers.dart';
import 'posted_job_sheet.dart';
import 'post_job_drawer.dart';
import 'job_card.dart';
import '../domain/job_location.dart';
import 'job_contract_drawers.dart';

class JobBoard extends ConsumerStatefulWidget {
  const JobBoard({super.key, this.mine = false});

  final bool mine;

  @override
  ConsumerState<JobBoard> createState() => _JobBoardState();
}

class _JobBoardState extends ConsumerState<JobBoard> {
  final _search = TextEditingController();
  final _country = TextEditingController();
  final _state = TextEditingController();
  final _city = TextEditingController();
  String? _categoryId;
  bool _showFilters = true;
  bool _nearMe = false;
  bool _recentFirst = true;

  @override
  void dispose() {
    for (final controller in [_search, _country, _state, _city]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _post() async {
    final saved = await showDgeBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      builder: (_) => const PostJobDrawer(),
    );
    if (!mounted || saved != true) return;
    ref.invalidate(postedJobsProvider);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Job posted.')));
  }

  late JobQuery _query = (
    search: '',
    country: '',
    state: '',
    city: '',
    categoryId: null,
    mine: widget.mine,
    nearMe: false,
  );

  void _applyFilters() {
    FocusScope.of(context).unfocus();
    setState(() {
      _query = (
        search: _search.text.trim(),
        country: _country.text.trim(),
        state: _state.text.trim(),
        city: _city.text.trim(),
        categoryId: _categoryId,
        mine: widget.mine,
        nearMe: _nearMe,
      );
    });
  }

  Future<void> _openJob(PostedJob job) async {
    final sent = await showDgeBottomSheet<bool>(
      context: context,
      builder: (_) => PostedJobDetailsSheet(
        preview: job,
        mine: widget.mine,
        createService: openServiceEditor,
      ),
    );
    if (!mounted || sent != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Bid submitted.')));
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final provider = postedJobsProvider(query);
    final jobs = ref.watch(provider);
    final location = [
      query.country,
      query.state,
      query.city,
    ].where((label) => label.isNotEmpty).join(' › ');
    return RefreshIndicator(
      onRefresh: () => _refresh(ref, provider),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _PageIntro(
            title: widget.mine ? 'Submitted Jobs' : 'Job Board',
            description: widget.mine
                ? 'Track the jobs you posted.'
                : 'Find or commission local executive services.',
            button: 'Post Job',
            onPressed: _post,
          ),
          if (!widget.mine) ...[
            const SizedBox(height: 16),
            SearchBar(
              controller: _search,
              hintText: 'Search open jobs',
              leading: const Icon(Icons.search),
              onSubmitted: (_) => _applyFilters(),
              trailing: [
                IconButton(
                  tooltip: 'Apply job search',
                  onPressed: _applyFilters,
                  icon: const Icon(Icons.arrow_forward),
                ),
              ],
              elevation: const WidgetStatePropertyAll(0),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  label: const Text('Filters'),
                  avatar: const Icon(Icons.tune, size: 16),
                  selected: _showFilters,
                  onSelected: (value) => setState(() => _showFilters = value),
                ),
                FilterChip(
                  label: const Text('Jobs Near Me'),
                  avatar: const Icon(Icons.near_me_outlined, size: 16),
                  selected: _nearMe,
                  onSelected: (value) {
                    _nearMe = value;
                    _applyFilters();
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.location_on_outlined, size: 16),
                  label: Text(location.isEmpty ? 'All locations' : location),
                  onPressed: () => setState(() => _showFilters = !_showFilters),
                ),
              ],
            ),
            if (_showFilters)
              _Surface(
                child: Column(
                  children: [
                    _CategoryPicker(
                      value: _categoryId,
                      onChanged: (value) => setState(() => _categoryId = value),
                    ),
                    _input(_country, 'Country'),
                    _input(_state, 'State'),
                    _input(_city, 'City / Area'),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final city in [
                          'Lagos',
                          'Abuja',
                          'Port Harcourt',
                          'Ibadan',
                        ])
                          ActionChip(
                            label: Text(city),
                            onPressed: () {
                              _country.text = 'Nigeria';
                              _state.clear();
                              _city.text = city;
                              _nearMe = false;
                              _applyFilters();
                            },
                          ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: _applyFilters,
                        child: const Text('Apply filters'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          jobs.when(
            loading: _loading,
            error: (error, _) => _error(error, () => ref.invalidate(provider)),
            data: (items) => items.isEmpty
                ? _EmptyPanel(
                    icon: Icons.work_outline,
                    title: widget.mine
                        ? 'No submitted jobs'
                        : 'No open service jobs',
                    description: location.isEmpty
                        ? 'Post a job to tell providers what you need.'
                        : 'There are no matching jobs in $location.',
                    action: FilledButton(
                      onPressed: _post,
                      child: const Text('Post a job'),
                    ),
                  )
                : _jobCards(items),
          ),
        ],
      ),
    );
  }

  Widget _jobCards(List<PostedJob> jobs) {
    final sorted = [...jobs]
      ..sort(
        (a, b) => _recentFirst
            ? b.createdAt.compareTo(a.createdAt)
            : a.createdAt.compareTo(b.createdAt),
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.mine
                    ? 'Your service requests'
                    : 'Available Service Requests',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _recentFirst = !_recentFirst),
              icon: const Icon(Icons.sort, size: 18),
              label: Text(_recentFirst ? 'Most recent' : 'Oldest first'),
            ),
          ],
        ),
        for (final job in sorted)
          JobCardSurface(
            onTap: () => _openJob(job),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                PostedJobHero(job: job),
                JobCardHeading(
                  title: job.title,
                  amount: jobBudget(context, job),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  children: [
                    JobCardStatus(
                      label: jobPayment(job),
                      icon: job.paymentMethod == 'cash'
                          ? Icons.payments_outlined
                          : Icons.lock_outline,
                    ),
                    if (job.bidCount case final count?)
                      JobCardStatus(
                        label: '$count bids',
                        icon: Icons.people_outline,
                      ),
                  ],
                ),
                if (jobLocationLabel(job.description).isNotEmpty)
                  Row(
                    spacing: 5,
                    children: [
                      const Icon(
                        Icons.place_outlined,
                        color: dgeGold,
                        size: 16,
                      ),
                      Expanded(child: Text(jobLocationLabel(job.description))),
                    ],
                  ),
                if (jobDescription(job.description).isNotEmpty)
                  JobCardNote(text: jobDescription(job.description)),
                JobCardMetadata(
                  name: job.poster,
                  role: 'Posted by',
                  date: jobDate(context, job),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class ServicesPortfolio extends ConsumerStatefulWidget {
  const ServicesPortfolio({required this.ongoing, super.key});

  final Widget ongoing;

  @override
  ConsumerState<ServicesPortfolio> createState() => _ServicesPortfolioState();
}

class _ServicesPortfolioState extends ConsumerState<ServicesPortfolio> {
  String _statusFilter = '';
  int _offset = 0;
  int _tab = 0;

  Future<void> _edit([OwnedService? service]) async {
    final saved = await openServiceEditor(context, original: service);
    if (!mounted || saved != true) return;
    ref.invalidate(ownedServicesProvider);
    ref.invalidate(servicesProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          service == null
              ? 'Service submitted for review.'
              : 'Service updated.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = ownedServicesProvider(_offset);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: FilledButton.icon(
            onPressed: _edit,
            style: FilledButton.styleFrom(
              backgroundColor: dgeGold,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
            icon: const Icon(Icons.add, size: 20),
            label: const Text('Create New Service'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 6,
              children: [
                for (final (index, title) in [
                  'My Services',
                  'Ongoing Jobs',
                  'Submitted',
                  'Posted',
                ].indexed)
                  _PortfolioPill(
                    label: title,
                    selected: _tab == index,
                    onTap: () => setState(() => _tab = index),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: switch (_tab) {
            1 => widget.ongoing,
            2 => const JobContractsList(showSubmissions: true),
            3 => const JobBoard(mine: true),
            _ => RefreshIndicator(
              onRefresh: () => _refresh(ref, provider),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                children: [
                  ref
                      .watch(provider)
                      .when(
                        loading: _loading,
                        error: (error, _) =>
                            _error(error, () => ref.invalidate(provider)),
                        data: _portfolio,
                      ),
                ],
              ),
            ),
          },
        ),
      ],
    );
  }

  Future<void> _viewService(OwnedService listing) => showDgeBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  listing.service.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Close service',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text('${_status(listing.status)} · ${_status(listing.type)}'),
          Text('Listed price · ${_price(listing.service.price)}'),
          const SizedBox(height: 12),
          Text(listing.service.description),
        ],
      ),
    ),
  );

  Widget _portfolio(List<OwnedService> listings) {
    final theme = Theme.of(context);
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final filtered = listings.where(
      (listing) => _statusFilter.isEmpty || listing.status == _statusFilter,
    );
    final metricBorder = BorderSide(color: dgeGold.withValues(alpha: .24));
    final metrics = [
      ('Listed', listings.length),
      ('Approved', listings.where((item) => item.status == 'approved').length),
      (
        'Pending',
        listings.where((item) => item.status == 'pending_review').length,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          elevation: 5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: metricBorder,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
            child: Row(
              children: [
                for (final (index, (label, count)) in metrics.indexed)
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: index == 0
                            ? null
                            : BorderDirectional(start: metricBorder),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          spacing: 4,
                          children: [
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              '$count',
                              style: theme.textTheme.headlineSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              for (final status in [
                '',
                'approved',
                'pending_review',
                'draft',
                'rejected',
              ])
                _PortfolioPill(
                  label: status.isEmpty ? 'All' : _status(status),
                  selected: _statusFilter == status,
                  onTap: () => setState(() => _statusFilter = status),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (filtered.isEmpty)
          const _EmptyPanel(
            icon: Icons.design_services_outlined,
            title: 'No matching services',
            description: 'Create a listing or adjust your filters.',
          ),
        for (final listing in filtered)
          _Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Chip(label: Text(_status(listing.status))),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _ListingImage(listing.service.image),
                  title: Text(listing.service.name),
                  subtitle: Text(_status(listing.type)),
                  trailing: Text(_price(listing.service.price)),
                ),
                for (final category in categories)
                  if (listing.service.categoryIds.contains(category.id))
                    Text('Category · ${category.name}'),
                if (listing.service.description.isNotEmpty)
                  Text(
                    listing.service.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (listing.service.averageRating case final rating?)
                  Text(
                    '${rating.toStringAsFixed(1)} ★ · '
                    '${listing.service.reviews.length} reviews',
                  ),
                const SizedBox(height: 8),
                OverflowBar(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _edit(listing),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit'),
                    ),
                    FilledButton(
                      onPressed: () => _viewService(listing),
                      style: FilledButton.styleFrom(
                        backgroundColor: dgeGold,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('View Service'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        OverflowBar(
          alignment: MainAxisAlignment.center,
          children: [
            if (_offset > 0)
              TextButton(
                onPressed: () =>
                    setState(() => _offset -= EcosystemRepository.pageSize),
                child: const Text('Previous'),
              ),
            if (listings.length == EcosystemRepository.pageSize)
              TextButton(
                onPressed: () =>
                    setState(() => _offset += EcosystemRepository.pageSize),
                child: const Text('Next'),
              ),
          ],
        ),
      ],
    );
  }
}

class _PortfolioPill extends StatelessWidget {
  const _PortfolioPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      shape: const StadiumBorder(),
      backgroundColor: colors.surface,
      selectedColor: dgeGold,
      side: selected
          ? BorderSide.none
          : BorderSide(color: colors.outlineVariant),
      labelStyle: TextStyle(
        color: selected ? Colors.white : colors.onSurface,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }
}

Future<bool?> openServiceEditor(
  BuildContext context, {
  OwnedService? original,
  String? categoryId,
}) {
  if (original == null) {
    return showDgeBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      builder: (_) => CreateServiceDrawer(initialCategoryId: categoryId),
    );
  }
  return Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => _EditServicePage(original: original),
    ),
  );
}

class _EditServicePage extends ConsumerStatefulWidget {
  const _EditServicePage({required this.original});

  final OwnedService original;

  @override
  ConsumerState<_EditServicePage> createState() => _EditServicePageState();
}

class _EditServicePageState extends ConsumerState<_EditServicePage> {
  late final _name = TextEditingController(text: widget.original.service.name);
  late final _description = TextEditingController(
    text: widget.original.service.description,
  );
  late final _amount = TextEditingController(
    text: _price(widget.original.service.price),
  );
  late String _type = widget.original.type;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    for (final controller in [_name, _description, _amount]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final session = ref.read(authControllerProvider).session;
    if (session == null) return;
    final name = _name.text.trim();
    final description = _description.text.trim();
    final amount = _cents(_amount.text.trim());
    if (name.isEmpty || description.isEmpty || amount == null) {
      setState(() => _message = 'Enter a name, description, and valid price.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await ref.read(ecosystemRepositoryProvider).saveService(
        session.accessToken,
        (
          name: name,
          description: description,
          price: amount / 100,
          type: _type,
        ),
        original: widget.original,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on EcosystemFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const DgeAppBar(title: 'Edit Service'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _input(_name, 'Service name', enabled: !_busy),
          _input(_description, 'Description', lines: 4, enabled: !_busy),
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Service type'),
            onChanged: _busy ? null : (value) => setState(() => _type = value!),
            items: [
              for (final type in ['physical', 'online', 'hybrid'])
                DropdownMenuItem(value: type, child: Text(_status(type))),
            ],
          ),
          _input(_amount, 'Price', numeric: true, enabled: !_busy),
          if (_message case final message?)
            Semantics(liveRegion: true, child: Text(message)),
          const SizedBox(height: 12),
          FilledButton(
            style: goldLoadingStyle(loading: _busy),
            onPressed: _busy ? null : _submit,
            child: ButtonLoadingLabel(loading: _busy, label: 'Save service'),
          ),
        ],
      ),
    );
  }
}

class _CategoryPicker extends ConsumerWidget {
  const _CategoryPicker({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(categoriesProvider)
      .when(
        loading: _loading,
        error: (error, _) =>
            _error(error, () => ref.invalidate(categoriesProvider)),
        data: (categories) => DropdownButtonFormField<String>(
          initialValue: categories.any((category) => category.id == value)
              ? value
              : null,
          decoration: const InputDecoration(labelText: 'Service category'),
          isExpanded: true,
          onChanged: onChanged,
          items: [
            const DropdownMenuItem(child: Text('Select category')),
            for (final category in categories)
              DropdownMenuItem(value: category.id, child: Text(category.name)),
          ],
        ),
      );
}

class _PageIntro extends StatelessWidget {
  const _PageIntro({
    required this.title,
    required this.description,
    required this.button,
    required this.onPressed,
  });

  final String title;
  final String description;
  final String button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(description),
          ],
        ),
      ),
      const SizedBox(width: 8),
      FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: dgeGold,
          foregroundColor: Colors.white,
        ),
        icon: const Icon(Icons.add, size: 18),
        label: Text(button),
      ),
    ],
  );
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF242424)
        : Colors.white,
    elevation: 0,
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({
    required this.icon,
    required this.title,
    required this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) => _Surface(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icon, color: dgeGold, size: 42),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(description, textAlign: TextAlign.center),
          if (action case final button?) ...[
            const SizedBox(height: 16),
            button,
          ],
        ],
      ),
    ),
  );
}

class _ListingImage extends StatelessWidget {
  const _ListingImage(this.uri);

  final Uri? uri;

  @override
  Widget build(BuildContext context) {
    const fallback = Icon(Icons.design_services_outlined, color: dgeGold);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: 48,
        child: uri == null
            ? fallback
            : Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                cacheWidth: 144,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

Widget _input(
  TextEditingController controller,
  String label, {
  bool enabled = true,
  bool numeric = false,
  int lines = 1,
  ValueChanged<String>? onChanged,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: TextField(
    controller: controller,
    enabled: enabled,
    maxLines: lines,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
  ),
);

Widget _loading() => const Center(child: CircularProgressIndicator());

Widget _error(Object error, VoidCallback retry) => Column(
  children: [
    Text(
      error is EcosystemFailure ? error.message : 'Could not load this list.',
    ),
    TextButton(onPressed: retry, child: const Text('Retry')),
  ],
);

Future<void> _refresh<T>(WidgetRef ref, FutureProvider<T> provider) async {
  ref.invalidate(provider);
  try {
    await ref.read(provider.future);
  } on Exception {
    // The screen displays the corresponding retry action.
  }
}

int? _cents(String input) {
  if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(input)) return null;
  final parts = input.split('.');
  final whole = int.parse(parts.first);
  final fraction = parts.length == 1
      ? 0
      : int.parse(parts.last.padRight(2, '0'));
  return 100 * whole + fraction;
}

String _price(num value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);

String _status(String status) => status
    .split('_')
    .where((part) => part.isNotEmpty)
    .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
    .join(' ');
