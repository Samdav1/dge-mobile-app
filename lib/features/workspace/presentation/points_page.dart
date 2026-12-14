import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_input.dart';
import '../data/points_api.dart';
import '../data/workspace_api.dart';
import 'wallet_payment_drawers.dart';
import 'workspace_ui.dart';

final FutureProvider<PointsSummary> _points =
    FutureProvider.autoDispose<PointsSummary>(
      (ref) => PointsSummary.load(ref.watch(workspaceApiProvider)),
      retry: (_, _) => null,
    );

enum _PointsTab { buy, history }

enum _PaymentMethod { wallet, gateway }

typedef _PurchaseResult = ({bool credited, PointsPayment? payment});

class DgePointsPage extends ConsumerStatefulWidget {
  const DgePointsPage({super.key});

  @override
  ConsumerState<DgePointsPage> createState() => _DgePointsPageState();
}

class _DgePointsPageState extends ConsumerState<DgePointsPage> {
  final _amount = TextEditingController();
  _PointsTab _tab = _PointsTab.buy;
  bool _opening = false;
  bool _paymentOpen = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  int? get _count {
    final text = _amount.text.trim();
    return RegExp(r'^\d+$').hasMatch(text) ? int.tryParse(text) : null;
  }

  Future<void> _refresh() async {
    ref.invalidate(_points);
    try {
      await ref.read(_points.future);
    } on WorkspaceFailure {
      // The page displays the retry state.
    }
  }

  Future<void> _fund() async {
    await openWalletFunding(context);
    if (mounted) await _refresh();
  }

  Future<void> _buy(PointsSummary snapshot, int count) async {
    if (_opening) return;
    FocusScope.of(context).unfocus();
    setState(() => _opening = true);
    try {
      final result = await walletDrawer<_PurchaseResult>(
        context,
        _PointsCheckout(snapshot: snapshot, count: count),
      );
      if (!mounted || result == null) return;
      if (result.credited) {
        _amount.clear();
        setState(() => _tab = _PointsTab.history);
        await _refresh();
        if (mounted) _notice('DGE Points added.');
      } else if (result.payment case final payment?) {
        setState(() => _tab = _PointsTab.history);
        await _openPayment(payment);
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openPayment(PointsPayment payment) async {
    if (_paymentOpen) return;
    _paymentOpen = true;
    try {
      final credited = await walletDrawer<bool>(
        context,
        _GatewayPayment(payment: payment),
      );
      if (!mounted) return;
      await _refresh();
      if (!mounted || credited != true) return;
      _amount.clear();
      _notice('Payment confirmed. DGE Points added.');
    } finally {
      _paymentOpen = false;
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_points);
    final snapshot = state.value;
    final count = _count;
    final valid =
        snapshot != null &&
        count != null &&
        count >= snapshot.minimum &&
        count <= 2147483647;
    return Scaffold(
      backgroundColor: _dark(context)
          ? const Color(0xFF121212)
          : dgeInputSurface,
      appBar: DgeAppBar(
        title: 'DGE Points',
        onBack: Navigator.of(context).maybePop,
        backgroundColor: _surface(context),
        bottomBorderColor: _border(context),
        actions: [
          IconButton(
            tooltip: 'Fair-use policy',
            onPressed: () => walletDrawer<void>(
              context,
              _PointsPolicy(bonus: snapshot?.welcomeBonus),
            ),
            icon: const Icon(Icons.info_outline),
          ),
        ],
      ),
      body: snapshot == null
          ? state.hasError
                ? WorkspaceError(state.error!, _refresh)
                : const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                children: [
                  _PointsHero(
                    summary: snapshot,
                    refreshing: state.isLoading,
                    onRefresh: _refresh,
                    onFund: _fund,
                  ),
                  if (state.hasError)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Could not refresh your points.'),
                      trailing: TextButton(
                        onPressed: _refresh,
                        child: const Text('Retry'),
                      ),
                    ),
                  const SizedBox(height: 16),
                  _PointsTabs(
                    selected: _tab,
                    onSelected: (tab) {
                      FocusScope.of(context).unfocus();
                      setState(() => _tab = tab);
                    },
                  ),
                  const SizedBox(height: 16),
                  if (_tab == _PointsTab.buy) ...[
                    Text(
                      'Choose an amount',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 8,
                        children: [
                          for (final preset in const [
                            10,
                            50,
                            100,
                            250,
                            500,
                            1000,
                          ])
                            ChoiceChip(
                              label: Text('+$preset'),
                              selected: count == preset,
                              showCheckmark: false,
                              onSelected: preset < snapshot.minimum
                                  ? null
                                  : (_) {
                                      _amount.text = '$preset';
                                      setState(() {});
                                    },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    DgeInput(
                      label: 'Custom amount',
                      hint: 'Enter points',
                      controller: _amount,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      errorText: _amount.text.trim().isNotEmpty && !valid
                          ? 'Enter a whole number of at least '
                                '${snapshot.minimum} points.'
                          : null,
                      onChanged: (_) => setState(() {}),
                    ),
                  ] else
                    _PointsHistory(
                      entries: snapshot.history,
                      onPayment: _openPayment,
                    ),
                ],
              ),
            ),
      bottomNavigationBar: snapshot == null || _tab != _PointsTab.buy
          ? null
          : _PointsFooter(
              points: valid ? count : null,
              cents: valid ? snapshot.totalFor(count) : null,
              onContinue:
                  valid && !_opening && !state.isLoading && !state.hasError
                  ? () => _buy(snapshot, count)
                  : null,
            ),
    );
  }
}

class _PointsTabs extends StatelessWidget {
  const _PointsTabs({required this.selected, required this.onSelected});

  final _PointsTab selected;
  final ValueChanged<_PointsTab> onSelected;

  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF22211D) : const Color(0xFFF0EDE6),
        border: Border.all(color: _border(context)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedAlign(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: selected == _PointsTab.buy
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.centerEnd,
                child: FractionallySizedBox(
                  widthFactor: .5,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: dark
                          ? const Color(0xFF403218)
                          : const Color(0xFFF8E9BD),
                      border: Border.all(color: dgeGold.withValues(alpha: .6)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final (tab, label, icon) in const [
                  (_PointsTab.buy, 'Buy Points', Icons.toll_outlined),
                  (_PointsTab.history, 'History', Icons.history_rounded),
                ])
                  Expanded(
                    child: Semantics(
                      selected: selected == tab,
                      button: true,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => onSelected(tab),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 8,
                              ),
                              child: Center(
                                child: Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.center,
                                  spacing: 6,
                                  children: [
                                    Icon(
                                      icon,
                                      size: 17,
                                      color: _tabInk(theme, dark, tab),
                                    ),
                                    Text(
                                      label,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(
                                            color: _tabInk(theme, dark, tab),
                                            fontWeight: selected == tab
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Color _tabInk(ThemeData theme, bool dark, _PointsTab tab) => selected == tab
      ? (dark ? const Color(0xFFF5DB93) : const Color(0xFF57400D))
      : theme.colorScheme.onSurfaceVariant;
}

class _PointsHero extends StatelessWidget {
  const _PointsHero({
    required this.summary,
    required this.refreshing,
    required this.onRefresh,
    required this.onFund,
  });

  final PointsSummary summary;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onFund;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF3B301B), Color(0xFF22211D), Color(0xFF171917)],
          stops: [0, .52, 1],
        ),
      ),
      child: Stack(
        children: [
          PositionedDirectional(
            top: -64,
            end: -54,
            child: IgnorePointer(
              child: SizedBox.square(
                dimension: 200,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final size in [200.0, 158.0, 116.0])
                      Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: dgeGold.withValues(alpha: .14),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    const Expanded(
                      child: Text(
                        'TOTAL DGE POINTS',
                        style: TextStyle(
                          color: Color(0xFFE0D9C9),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xFF30291D),
                            border: Border.all(color: const Color(0xFF695535)),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            child: Text(
                              '${_money(context, summary.rateCents, compact: true)} / pt',
                              style: const TextStyle(
                                color: Color(0xFFF7E5AF),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh points',
                      style: IconButton.styleFrom(
                        foregroundColor: const Color(0xFFF7E5AF),
                        backgroundColor: const Color(0xFF30291D),
                        side: const BorderSide(color: Color(0xFF695535)),
                      ),
                      onPressed: refreshing ? null : onRefresh,
                      icon: refreshing
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: dgeGold,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: MaterialLocalizations.of(context)
                            .formatDecimal(summary.balance),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 44,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                        ),
                        children: const [
                          TextSpan(
                            text: ' PTS',
                            style: TextStyle(
                              color: Color(0xFFF5CF75),
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '≈ ${_money(context, summary.equivalentCents)}',
                      style: const TextStyle(
                        color: Color(0xFF8BE3BE),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .06),
                    border: Border.all(color: Colors.white12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Row(
                      spacing: 8,
                      children: [
                        const CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(0xFF342B1C),
                          foregroundColor: Color(0xFFF5CF75),
                          child: Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 16,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Deposit wallet',
                                style: TextStyle(
                                  color: Color(0xFFD7CDBA),
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                _money(context, summary.walletCents),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Flexible(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            heightFactor: 1,
                            child: FilledButton.icon(
                              onPressed: onFund,
                              style: FilledButton.styleFrom(
                                backgroundColor: dgeGold,
                                foregroundColor: const Color(0xFF241A07),
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Fund'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _PointsFooter extends StatelessWidget {
  const _PointsFooter({
    required this.points,
    required this.cents,
    required this.onContinue,
  });

  final int? points;
  final int? cents;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) => Material(
    color: _surface(context),
    child: SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: _border(context))),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      points == null ? 'Choose points' : '$points PTS',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (cents case final total?) Text(_money(context, total)),
                  ],
                ),
              ),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  heightFactor: 1,
                  child: _PointsButton(
                    label: 'Continue',
                    icon: Icons.arrow_forward,
                    onPressed: onContinue,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PointsHistory extends StatelessWidget {
  const _PointsHistory({required this.entries, required this.onPayment});

  final List<PointsEntry> entries;
  final ValueChanged<PointsPayment> onPayment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: _surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: _border(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (entries.isEmpty)
            const ListTile(
              leading: Icon(Icons.history),
              title: Text('No points activity yet'),
            ),
          for (final (index, entry) in entries.indexed) ...[
            if (index > 0)
              Divider(height: 1, color: _border(context), indent: 62),
            _historyRow(context, theme, entry),
          ],
        ],
      ),
    );
  }

  Widget _historyRow(BuildContext context, ThemeData theme, PointsEntry entry) {
    final (kind, icon) = switch (entry.kind) {
      PointsEntryKind.bonus => ('Bonus', Icons.card_giftcard_outlined),
      PointsEntryKind.purchase => (
        'Purchase',
        Icons.account_balance_wallet_outlined,
      ),
      PointsEntryKind.service => ('Service', Icons.handshake_outlined),
      PointsEntryKind.ride => ('Ride', Icons.local_taxi_outlined),
      PointsEntryKind.adjustment => ('Adjustment', Icons.tune),
    };
    final completed = entry.status == 'successful';
    final positive = completed && entry.delta > 0;
    final gain = _dark(context)
        ? const Color(0xFF75DEB6)
        : const Color(0xFF047857);
    final tint = entry.kind == PointsEntryKind.bonus
        ? dgeGold
        : positive
        ? gain
        : theme.colorScheme.onSurfaceVariant;
    final date = entry.date?.toLocal();
    final detail = [
      kind,
      if (date != null)
        MaterialLocalizations.of(context).formatMediumDate(date),
      if (!completed && entry.status.isNotEmpty) workspaceStatus(entry.status),
    ].join(' · ');
    final amount = !completed || entry.delta == 0
        ? '${entry.delta.abs()} PTS'
        : '${positive ? '+' : '−'}${entry.delta.abs()} PTS';
    final payment = entry.payment;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: tint.withValues(alpha: .12),
        child: Icon(icon, size: 18, color: tint),
      ),
      title: Text(entry.title, style: theme.textTheme.titleSmall),
      subtitle: Text(detail),
      trailing: Text(
        amount,
        style: theme.textTheme.labelLarge?.copyWith(
          color: positive ? gain : theme.colorScheme.onSurface,
        ),
      ),
      onTap: payment == null ? null : () => onPayment(payment),
    );
  }
}

class _PointsCheckout extends ConsumerStatefulWidget {
  const _PointsCheckout({required this.snapshot, required this.count});

  final PointsSummary snapshot;
  final int count;

  @override
  ConsumerState<_PointsCheckout> createState() => _PointsCheckoutState();
}

class _PointsCheckoutState extends ConsumerState<_PointsCheckout> {
  late _PaymentMethod _method = _affordable
      ? _PaymentMethod.wallet
      : _PaymentMethod.gateway;
  bool _busy = false;
  bool _stale = false;
  String? _error;

  int get _total => widget.snapshot.totalFor(widget.count);
  bool get _affordable => widget.snapshot.walletCents >= _total;

  Future<void> _confirm() async {
    if (_busy || _stale) return;
    final api = ref.read(workspaceApiProvider);
    final method = _method;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final latest = await PointsSummary.load(api);
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (latest.rateNaira != widget.snapshot.rateNaira ||
          latest.minimum > widget.count ||
          (method == _PaymentMethod.wallet && latest.walletCents < _total)) {
        ref.invalidate(_points);
        setState(() {
          _stale = true;
          _error =
              'The rate, minimum, or wallet balance changed. '
              'Close this sheet and review the updated total.';
        });
        return;
      }
      final result = await api.write(
        method == _PaymentMethod.wallet
            ? 'points/buy/wallet'
            : 'points/buy/initiate',
        data: {'points': widget.count},
      );
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (result?['success'] != true) {
        throw const WorkspaceFailure(
          'The server could not confirm this purchase. '
          'Check your history before trying again.',
        );
      }
      if (method == _PaymentMethod.wallet) {
        Navigator.pop<_PurchaseResult>(context, (
          credited: true,
          payment: null,
        ));
      } else {
        final payment = PointsPayment.parse(result);
        if (payment == null) {
          throw const WorkspaceFailure(
            'Monnify checkout is unavailable. Check your points history.',
          );
        }
        Navigator.pop<_PurchaseResult>(context, (
          credited: false,
          payment: payment,
        ));
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WalletSheet(
    title: 'Confirm Purchase',
    icon: Icons.toll_outlined,
    busy: _busy,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: dgeInputSurface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            children: [
              walletDetail('Points to receive', '${widget.count} PTS'),
              walletDetail(
                'Rate per point',
                _money(context, widget.snapshot.rateCents),
              ),
              const Divider(),
              walletDetail('Total amount', _money(context, _total)),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      RadioGroup<_PaymentMethod>(
        groupValue: _method,
        onChanged: (value) {
          if (value != null && !_busy) setState(() => _method = value);
        },
        child: Column(
          children: [
            RadioListTile(
              contentPadding: EdgeInsets.zero,
              value: _PaymentMethod.wallet,
              enabled: !_busy && _affordable,
              title: const Text('Deposit Wallet'),
              subtitle: Text(
                _affordable
                    ? 'Balance ${_money(context, widget.snapshot.walletCents)}'
                    : 'Insufficient wallet balance',
              ),
            ),
            RadioListTile(
              contentPadding: EdgeInsets.zero,
              value: _PaymentMethod.gateway,
              enabled: !_busy,
              title: const Text('Payment Gateway'),
              subtitle: const Text('Pay with Monnify'),
            ),
          ],
        ),
      ),
      if (_error case final message?) _PointsError(message),
      _PointsButton(
        label: _method == _PaymentMethod.wallet
            ? 'Buy with Wallet'
            : 'Continue to Monnify',
        loading: _busy,
        onPressed: _stale ? null : _confirm,
      ),
    ],
  );
}

class _GatewayPayment extends ConsumerStatefulWidget {
  const _GatewayPayment({required this.payment});

  final PointsPayment payment;

  @override
  ConsumerState<_GatewayPayment> createState() => _GatewayPaymentState();
}

class _GatewayPaymentState extends ConsumerState<_GatewayPayment> {
  bool _busy = false;
  String? _error;

  Future<void> _open() async {
    try {
      if (await launchUrl(
        widget.payment.checkout,
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on Exception {
      // Keep the payment available when the device cannot open the link.
    }
    if (mounted) setState(() => _error = 'Could not open Monnify.');
  }

  Future<void> _verify() async {
    if (_busy) return;
    final api = ref.read(workspaceApiProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reference = Uri.encodeComponent(widget.payment.reference);
      final result = await api.write('points/buy/verify/$reference');
      if (!mounted || !identical(api, ref.read(workspaceApiProvider))) return;
      if (result?['success'] == true && result?['status'] == 'successful') {
        Navigator.pop(context, true);
      } else {
        setState(
          () => _error =
              'Payment is awaiting confirmation. Check again after paying.',
        );
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WalletSheet(
    title: 'Points Payment',
    subtitle: 'Complete checkout in Monnify, then return to verify payment.',
    busy: _busy,
    children: [
      walletDetail('Points', '${widget.payment.points} PTS'),
      walletDetail('Total', _money(context, widget.payment.totalCents)),
      walletDetail('Reference', widget.payment.reference),
      if (_error case final message?) _PointsError(message),
      _PointsButton(label: 'Open Monnify', onPressed: _busy ? null : _open),
      TextButton(
        onPressed: _busy ? null : _verify,
        child: ButtonLoadingLabel(
          label: 'Verify Payment',
          loading: _busy,
          filled: false,
        ),
      ),
    ],
  );
}

class _PointsPolicy extends StatelessWidget {
  const _PointsPolicy({this.bonus});

  final int? bonus;

  @override
  Widget build(BuildContext context) => WalletSheet(
    title: 'DGE Points Fair-Use Policy',
    children: [
      const _PolicyRule(
        title: 'Marketplace Services',
        icon: Icons.handshake_outlined,
        text:
            'Clients use 1 point when a negotiation is accepted. '
            'A 1-point deduction can also apply after 3 unagreed negotiations.',
      ),
      const _PolicyRule(
        title: 'Posted Jobs',
        icon: Icons.work_outline,
        text:
            'Providers use 1 point when their bid is accepted. '
            'A 1-point deduction can also apply after 3 unagreed attempts.',
      ),
      const _PolicyRule(
        title: 'Driving & Logistics',
        icon: Icons.local_taxi_outlined,
        text:
            'The passenger and driver each use 1 point when they agree to '
            'a ride. The passenger uses 2 points on completion. A 1-point '
            'deduction can apply after 3 unagreed negotiations.',
      ),
      if ((bonus ?? 0) > 0)
        _PolicyRule(
          title: 'Sign-Up Welcome Gift',
          icon: Icons.card_giftcard_outlined,
          text: 'New accounts currently receive $bonus DGE Points.',
        ),
    ],
  );
}

class _PolicyRule extends StatelessWidget {
  const _PolicyRule({
    required this.title,
    required this.icon,
    required this.text,
  });

  final String title;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Text(title),
    leading: Icon(icon, color: dgeInputGold),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    children: [Text(text)],
  );
}

class _PointsError extends StatelessWidget {
  const _PointsError(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}

class _PointsButton extends StatelessWidget {
  const _PointsButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: loading ? null : onPressed,
    style: FilledButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: dgeGold,
      disabledBackgroundColor: loading ? dgeGold : null,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    child: ButtonLoadingLabel(label: label, loading: loading, icon: icon),
  );
}

bool _dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;
Color _surface(BuildContext context) =>
    _dark(context) ? const Color(0xFF1D1D1D) : Colors.white;
Color _border(BuildContext context) =>
    _dark(context) ? const Color(0xFF383838) : const Color(0xFFECE8E1);

String _money(BuildContext context, int cents, {bool compact = false}) {
  final local = MaterialLocalizations.of(context);
  final whole = local.formatDecimal(cents.abs() ~/ 100);
  final fraction = cents.abs() % 100;
  final decimals = compact && fraction == 0
      ? ''
      : '.${fraction.toString().padLeft(2, '0')}';
  return '${cents < 0 ? '−' : ''}₦$whole$decimals';
}
