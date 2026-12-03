import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_providers.dart';
import 'posted_job_sheet.dart';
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
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const _ListingEditor()),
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
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => PostedJobDetailsSheet(
        preview: job,
        mine: widget.mine,
        createService: (context) => Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => const _ListingEditor(isService: true),
          ),
        ),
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
          _Surface(
            child: InkWell(
              onTap: () => _openJob(job),
              borderRadius: BorderRadius.circular(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PostedJobHero(job: job),
                  const SizedBox(height: 10),
                  Text(
                    job.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      Chip(label: Text(jobBudget(context, job))),
                      Chip(label: Text(jobPayment(job))),
                      if (job.bidCount case final count?)
                        Chip(label: Text('$count bids')),
                    ],
                  ),
                  Text(
                    job.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (job.poster case final poster?)
                        Text('Posted by @$poster'),
                      Text(jobDate(context, job)),
                    ],
                  ),
                ],
              ),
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
  final _search = TextEditingController();
  String _statusFilter = '';
  int _offset = 0;
  int _tab = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([OwnedService? service]) async {
    final saved = await openServiceEditor(context, original: service);
    if (!mounted || saved != true) return;
    ref.invalidate(ownedServicesProvider);
    ref.invalidate(servicesProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          service == null ? 'Service created.' : 'Service updated.',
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
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: FilledButton.icon(
            onPressed: _edit,
            style: FilledButton.styleFrom(
              backgroundColor: dgeGold,
              foregroundColor: const Color(0xFF211A0A),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Create New Service'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (index, title) in [
                  'My Services',
                  'Ongoing Jobs',
                  'Submitted',
                  'Posted',
                ].indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(title),
                      selected: _tab == index,
                      onSelected: (_) => setState(() => _tab = index),
                    ),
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

  Future<void> _viewService(OwnedService listing) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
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
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final needle = _search.text.trim().toLowerCase();
    final filtered = listings.where(
      (listing) =>
          (_statusFilter.isEmpty || listing.status == _statusFilter) &&
          (listing.service.name.toLowerCase().contains(needle) ||
              listing.service.description.toLowerCase().contains(needle)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Surface(
          child: Row(
            children: [
              for (final (label, count) in [
                ('Listed', listings.length),
                (
                  'Approved',
                  listings
                      .where((listing) => listing.status == 'approved')
                      .length,
                ),
                (
                  'Pending',
                  listings
                      .where((listing) => listing.status == 'pending_review')
                      .length,
                ),
              ])
                Expanded(
                  child: Column(
                    children: [
                      Text(label),
                      Text(
                        '$count',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _input(_search, 'Search this page', onChanged: (_) => setState(() {})),
        Wrap(
          spacing: 6,
          children: [
            for (final status in [
              '',
              'approved',
              'pending_review',
              'draft',
              'rejected',
            ])
              ChoiceChip(
                label: Text(status.isEmpty ? 'All' : _status(status)),
                selected: _statusFilter == status,
                onSelected: (_) => setState(() => _statusFilter = status),
              ),
          ],
        ),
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
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit'),
                    ),
                    FilledButton(
                      onPressed: () => _viewService(listing),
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

Future<bool?> openServiceEditor(
  BuildContext context, {
  OwnedService? original,
  String? categoryId,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute<bool>(
    builder: (_) => _ListingEditor(
      isService: true,
      original: original,
      initialCategoryId: categoryId,
    ),
  ),
);

class _ListingEditor extends ConsumerStatefulWidget {
  const _ListingEditor({
    this.isService = false,
    this.original,
    this.initialCategoryId,
  });

  final bool isService;
  final OwnedService? original;
  final String? initialCategoryId;

  @override
  ConsumerState<_ListingEditor> createState() => _ListingEditorState();
}

class _ListingEditorState extends ConsumerState<_ListingEditor> {
  late final _name = TextEditingController(text: widget.original?.service.name);
  late final _description = TextEditingController(
    text: widget.original?.service.description,
  );
  late final _amount = TextEditingController(
    text: widget.original == null ? '' : _price(widget.original!.service.price),
  );
  final _maximum = TextEditingController();
  late String? _categoryId = widget.initialCategoryId;
  late String _type = widget.original?.type ?? 'physical';
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    for (final controller in [_name, _description, _amount, _maximum]) {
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
    final maximum = _cents(_maximum.text.trim());
    final category = _categoryId;
    if (name.isEmpty ||
        description.isEmpty ||
        amount == null ||
        (!widget.isService &&
            (category == null || maximum == null || maximum < amount))) {
      setState(() {
        _message = widget.isService
            ? 'Enter a name, description, and valid price.'
            : 'Enter the job details and a valid budget range.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final repository = ref.read(ecosystemRepositoryProvider);
      if (widget.isService) {
        await repository.saveService(
          session.accessToken,
          (
            name: name,
            description: description,
            price: amount / 100,
            type: _type,
          ),
          original: widget.original,
          categoryId: category,
        );
      } else {
        await repository.postJob(session.accessToken, (
          title: name,
          description: description,
          categoryId: category!,
          minCents: amount,
          maxCents: maximum!,
        ));
      }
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
    final title = widget.isService
        ? widget.original == null
              ? 'Create Service'
              : 'Edit Service'
        : 'Post Job';
    return Scaffold(
      appBar: DgeAppBar(title: title),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _input(
            _name,
            widget.isService ? 'Service name' : 'Job title',
            enabled: !_busy,
          ),
          _input(_description, 'Description', lines: 4, enabled: !_busy),
          if (widget.isService)
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Service type'),
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _type = value!),
              items: [
                for (final type in ['physical', 'online', 'hybrid'])
                  DropdownMenuItem(value: type, child: Text(_status(type))),
              ],
            )
          else
            _CategoryPicker(
              value: _categoryId,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _categoryId = value),
            ),
          _input(
            _amount,
            widget.isService ? 'Price' : 'Minimum budget',
            numeric: true,
            enabled: !_busy,
          ),
          if (!widget.isService)
            _input(_maximum, 'Maximum budget', numeric: true, enabled: !_busy),
          if (_message case final message?)
            Semantics(liveRegion: true, child: Text(message)),
          const SizedBox(height: 12),
          FilledButton(
            style: goldLoadingStyle(loading: _busy),
            onPressed: _busy ? null : _submit,
            child: ButtonLoadingLabel(
              loading: _busy,
              label: widget.isService ? 'Save service' : 'Publish job',
            ),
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
          foregroundColor: const Color(0xFF211A0A),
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
