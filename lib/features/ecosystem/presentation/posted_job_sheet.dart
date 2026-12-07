import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';
import '../domain/job_location.dart';
import 'ecosystem_providers.dart';

String jobBudget(BuildContext context, PostedJob job) =>
    '${_money(context, job.minCents)} – ${_money(context, job.maxCents)}';

String _money(BuildContext context, int cents) {
  final whole = MaterialLocalizations.of(context).formatDecimal(cents ~/ 100);
  final fraction = cents % 100;
  final suffix = fraction == 0 ? '' : '.${fraction.toString().padLeft(2, '0')}';
  return '₦$whole$suffix';
}

String jobDate(BuildContext context, PostedJob job) =>
    MaterialLocalizations.of(context).formatMediumDate(job.createdAt.toLocal());

String jobPayment(PostedJob job) => switch (job.paymentMethod) {
  'platform' => 'Platform escrow',
  'cash' => 'Offline cash',
  _ => job.paymentMethod,
};

class PostedJobHero extends StatelessWidget {
  const PostedJobHero({required this.job, super.key});

  final PostedJob job;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF242424), Color(0xFF383838)]
              : const [Colors.white, Color(0xFFF0F0F0)],
        ),
      ),
      child: const Center(child: Icon(Icons.image_outlined, color: dgeGold)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: double.infinity,
        height: 142,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (job.image case final image?)
              Image.network(
                image.toString(),
                fit: BoxFit.cover,
                cacheWidth: 760,
                errorBuilder: (_, _, _) => placeholder,
              )
            else
              placeholder,
            PositionedDirectional(
              top: 8,
              end: 8,
              child: Chip(label: Text(job.status.toUpperCase())),
            ),
            PositionedDirectional(
              bottom: 8,
              start: 8,
              child: Chip(label: Text(job.category ?? 'Service job')),
            ),
          ],
        ),
      ),
    );
  }
}

class PostedJobDetailsSheet extends ConsumerWidget {
  const PostedJobDetailsSheet({
    required this.preview,
    required this.mine,
    required this.createService,
    super.key,
  });

  final PostedJob preview;
  final bool mine;
  final Future<bool?> Function(BuildContext) createService;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = jobDetailsProvider(preview.id);
    final state = ref.watch(provider);
    final job = state.value ?? preview;
    return _Sheet(
      title: 'Job Details',
      children: [
        PostedJobHero(job: job),
        const SizedBox(height: 12),
        Text(job.title, style: Theme.of(context).textTheme.titleLarge),
        Wrap(
          spacing: 6,
          children: [
            Chip(label: Text(jobBudget(context, job))),
            Chip(label: Text(jobPayment(job))),
            Chip(label: Text(jobDate(context, job))),
            if (job.poster case final poster?) Chip(label: Text('@$poster')),
            if (job.bidCount case final count?)
              Chip(label: Text('$count bids')),
          ],
        ),
        const SizedBox(height: 8),
        Text('Job Description', style: Theme.of(context).textTheme.titleSmall),
        Text(jobDescription(job.description)),
        if (jobLocationLabel(job.description).isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.place_outlined, color: dgeGold),
            title: Text(jobLocationLabel(job.description)),
          ),
        const SizedBox(height: 16),
        if (state.isLoading) const LinearProgressIndicator(),
        if (state.hasError)
          _Retry(error: state.error, onPressed: () => ref.invalidate(provider)),
        if (!mine && job.status == 'open')
          FilledButton.icon(
            onPressed: state is! AsyncData<PostedJob>
                ? null
                : () async {
                    final sent = await showDgeBottomSheet<bool>(
                      context: context,
                      enableDrag: false,
                      isDismissible: false,
                      builder: (_) => _JobApplication(
                        job: job,
                        createService: createService,
                      ),
                    );
                    if (!context.mounted || sent != true) return;
                    Navigator.of(context).pop(true);
                  },
            icon: const Icon(Icons.work_outline),
            label: const Text('Apply for This Job'),
          )
        else if (job.status != 'open')
          const Text('This job is closed for bids.'),
      ],
    );
  }
}

class _JobApplication extends ConsumerStatefulWidget {
  const _JobApplication({required this.job, required this.createService});

  final PostedJob job;
  final Future<bool?> Function(BuildContext) createService;

  @override
  ConsumerState<_JobApplication> createState() => _JobApplicationState();
}

class _JobApplicationState extends ConsumerState<_JobApplication> {
  final _price = TextEditingController();
  final _message = TextEditingController();
  String? _serviceId;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    _message.dispose();
    super.dispose();
  }

  int? _parsePrice() {
    final value = _price.text.trim();
    if (!RegExp(r'^[0-9]{1,10}(\.[0-9]{1,2})?$').hasMatch(value)) {
      return null;
    }
    final parts = value.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  }

  Future<void> _submit(List<OwnedService> services) async {
    if (_submitting) return;
    final session = ref.read(authControllerProvider).session;
    final serviceId = _serviceId;
    final cents = _parsePrice();
    if (session == null) return;
    if (serviceId == null ||
        !services.any((item) => item.service.id == serviceId) ||
        cents == null ||
        cents <= 0) {
      setState(
        () =>
            _error = 'Select an approved service and enter a valid bid price.',
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(ecosystemRepositoryProvider).bidOnJob(
        session.accessToken,
        widget.job.id,
        (serviceId: serviceId, cents: cents, message: _message.text.trim()),
      );
      if (!mounted) return;
      ref.invalidate(jobDetailsProvider(widget.job.id));
      ref.invalidate(postedJobsProvider);
      ref.invalidate(ecosystemEntriesProvider(EcosystemSection.requests));
      Navigator.of(context).pop(true);
    } on EcosystemFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(bidServicesProvider);
    final services = state is AsyncData<List<OwnedService>>
        ? state.value
        : const <OwnedService>[];
    final selected = services.any((item) => item.service.id == _serviceId)
        ? _serviceId
        : null;
    return PopScope(
      canPop: !_submitting,
      child: _Sheet(
        title: 'Apply for Job',
        closeEnabled: !_submitting,
        children: [
          Text(widget.job.title, style: Theme.of(context).textTheme.titleLarge),
          Text('Budget · ${jobBudget(context, widget.job)}'),
          const SizedBox(height: 16),
          if (state.isLoading) const LinearProgressIndicator(),
          if (state.hasError)
            _Retry(
              error: state.error,
              onPressed: () => ref.invalidate(bidServicesProvider),
            ),
          if (state is AsyncData<List<OwnedService>> && services.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    const Text(
                      'You need an approved service before you can bid.',
                    ),
                    TextButton(
                      onPressed: () async {
                        final saved = await widget.createService(context);
                        if (context.mounted && saved == true) {
                          ref.invalidate(bidServicesProvider);
                          ref.invalidate(ownedServicesProvider);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Service submitted for review.'),
                            ),
                          );
                        }
                      },
                      child: const Text('Create Service Profile'),
                    ),
                  ],
                ),
              ),
            ),
          if (services.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: selected,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select your approved service',
              ),
              items: [
                for (final listing in services)
                  DropdownMenuItem(
                    value: listing.service.id,
                    child: Text(
                      listing.service.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (value) => setState(() => _serviceId = value),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            enabled: !_submitting && services.isNotEmpty,
            decoration: const InputDecoration(
              labelText: 'Your bid price',
              prefixText: '₦ ',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _message,
            enabled: !_submitting && services.isNotEmpty,
            maxLines: 4,
            maxLength: 300,
            decoration: const InputDecoration(
              labelText: 'Cover message (optional)',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          if (_error case final error?)
            Semantics(liveRegion: true, child: Text(error)),
          FilledButton(
            style: goldLoadingStyle(loading: _submitting),
            onPressed: _submitting || services.isEmpty
                ? null
                : () => _submit(services),
            child: ButtonLoadingLabel(
              loading: _submitting,
              label: 'Submit Bid',
            ),
          ),
        ],
      ),
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.title,
    required this.children,
    this.closeEnabled = true,
  });

  final String title;
  final List<Widget> children;
  final bool closeEnabled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, color: dgeGold),
                onPressed: closeEnabled
                    ? () => Navigator.of(context).pop()
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}

class _Retry extends StatelessWidget {
  const _Retry({required this.error, required this.onPressed});

  final Object? error;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        error is EcosystemFailure
            ? (error! as EcosystemFailure).message
            : 'Could not load this information.',
      ),
      TextButton(onPressed: onPressed, child: const Text('Retry')),
    ],
  );
}
