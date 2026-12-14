import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_input.dart';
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
    final category = _JobHeaderPill(
      label: job.category ?? 'Service job',
      background: dark ? const Color(0xFF353535) : const Color(0xFFF3F1EC),
      foreground: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final status = job.status.replaceAll('_', ' ').trim();
    final open = status.toLowerCase() == 'open';
    final label = status.isEmpty
        ? 'Status unavailable'
        : '${status[0].toUpperCase()}${status.substring(1)}';
    Widget statusPill({bool onPhoto = false}) => _JobHeaderPill(
      label: label,
      showDot: open,
      background: onPhoto
          ? Colors.white.withValues(alpha: .94)
          : open
          ? (dark ? const Color(0xFF12362B) : const Color(0xFFECFDF5))
          : (dark ? const Color(0xFF353535) : const Color(0xFFF3F1EC)),
      foreground: open
          ? (dark && !onPhoto
                ? const Color(0xFF6EE7B7)
                : const Color(0xFF047857))
          : (onPhoto
                ? const Color(0xFF353535)
                : Theme.of(context).colorScheme.onSurfaceVariant),
    );

    final fallback = Wrap(
      spacing: 6,
      runSpacing: 5,
      children: [statusPill(), category],
    );
    final image = job.image;
    if (image == null) return fallback;
    return Image.network(
      image.toString(),
      width: double.infinity,
      height: 140,
      fit: BoxFit.cover,
      cacheWidth: 760,
      errorBuilder: (_, _, _) => fallback,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (frame == null && !wasSynchronouslyLoaded) return fallback;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                children: [
                  child,
                  PositionedDirectional(
                    top: 8,
                    end: 8,
                    start: 8,
                    child: Align(
                      alignment: AlignmentDirectional.topEnd,
                      child: statusPill(onPhoto: true),
                    ),
                  ),
                ],
              ),
            ),
            category,
          ],
        );
      },
    );
  }
}

class _JobHeaderPill extends StatelessWidget {
  const _JobHeaderPill({
    required this.label,
    required this.background,
    required this.foreground,
    this.showDot = false,
  });

  final String label;
  final Color background;
  final Color foreground;
  final bool showDot;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: background,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (showDot) Icon(Icons.circle, size: 6, color: foreground),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    ),
  );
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
  String? _priceError;
  String? _serviceError;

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
    final serviceValid =
        serviceId != null &&
        services.any((item) => item.service.id == serviceId);
    final priceValid = cents != null && cents > 0;
    if (!serviceValid || !priceValid) {
      setState(() {
        _serviceError = serviceValid ? null : 'Select an approved service.';
        _priceError = priceValid ? null : 'Enter a bid price above zero.';
        _error = null;
      });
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

  Future<void> _createService() async {
    final saved = await widget.createService(context);
    if (!mounted || saved != true) return;
    ref.invalidate(bidServicesProvider);
    ref.invalidate(ownedServicesProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Service submitted for review.')),
    );
  }

  void _usePreset(int cents) {
    final fraction = cents % 100;
    final amount = fraction == 0
        ? '${cents ~/ 100}'
        : '${cents ~/ 100}.${fraction.toString().padLeft(2, '0')}';
    _price.value = TextEditingValue(
      text: amount,
      selection: TextSelection.collapsed(offset: amount.length),
    );
    _clearPriceError();
  }

  void _clearPriceError() {
    if (_priceError != null) setState(() => _priceError = null);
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
    final locked = _submitting || services.isEmpty;
    final job = widget.job;
    final span = job.maxCents - job.minCents;
    final presets = span < 0
        ? const <int>{}
        : {job.minCents + span ~/ 4, job.minCents + span ~/ 2, job.maxCents};
    final text = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_submitting,
      child: _Sheet(
        title: 'Apply for Job',
        closeEnabled: !_submitting,
        footer: FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ).merge(goldLoadingStyle(loading: _submitting)),
          onPressed: locked ? null : () => _submit(services),
          child: ButtonLoadingLabel(loading: _submitting, label: 'Submit Bid'),
        ),
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: dgeInputSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(child: Text(job.title, style: text.titleSmall)),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('BUDGET', style: text.labelSmall),
                        Text(
                          jobBudget(context, job),
                          textAlign: TextAlign.end,
                          style: text.titleSmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (state.isLoading) const LinearProgressIndicator(minHeight: 2),
          if (state.hasError)
            _Retry(
              error: state.error,
              onPressed: () => ref.invalidate(bidServicesProvider),
            ),
          if (state is AsyncData<List<OwnedService>> && services.isEmpty)
            _ServiceRequired(onCreate: _createService),
          if (services.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: selected,
              isExpanded: true,
              decoration: dgeSelectDecoration(
                context,
                label: 'Select your approved service',
              ).copyWith(errorText: _serviceError),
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
                  : (value) => setState(() {
                      _serviceId = value;
                      _serviceError = null;
                    }),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DgeInput(
                label: 'Your bid price',
                hint: '0.00',
                controller: _price,
                currency: true,
                enabled: !locked,
                errorText: _priceError,
                onChanged: (_) => _clearPriceError(),
              ),
              const SizedBox(height: 4),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _price,
                builder: (context, _, _) => Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    for (final cents in presets)
                      if (cents > 0)
                        ChoiceChip(
                          label: Text(_money(context, cents)),
                          shape: const StadiumBorder(),
                          selected: _parsePrice() == cents,
                          selectedColor: dgeGold,
                          showCheckmark: false,
                          onSelected: locked ? null : (_) => _usePreset(cents),
                        ),
                  ],
                ),
              ),
            ],
          ),
          DgeInput(
            label: 'Cover message (optional)',
            hint: 'Briefly explain why you’re a great fit…',
            controller: _message,
            enabled: !locked,
            maxLines: 3,
            maxLength: 300,
            textCapitalization: TextCapitalization.sentences,
          ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

class _ServiceRequired extends StatelessWidget {
  const _ServiceRequired({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFDF6E3),
      border: Border.all(color: const Color(0xFFF3E2B3)),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Icon(Icons.shield_outlined, color: dgeInputGold, size: 20),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                'Service Profile Required',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const Text('You need an approved service before you can bid.'),
              FilledButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.arrow_forward, size: 16),
                iconAlignment: IconAlignment.end,
                style: FilledButton.styleFrom(
                  backgroundColor: dgeGold,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                label: const Text('Create Service Profile'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.title,
    required this.children,
    this.closeEnabled = true,
    this.footer,
  });

  final String title;
  final List<Widget> children;
  final bool closeEnabled;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            child: Row(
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
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(16, 4, 16, footer == null ? 20 : 12),
              children: footer == null
                  ? children
                  : [
                      for (var i = 0; i < children.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        children[i],
                      ],
                    ],
            ),
          ),
          if (footer case final button?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: button,
            ),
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
