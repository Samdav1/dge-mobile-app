import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../data/workspace_api.dart';
import 'wallet_payment_drawers.dart';
import 'workspace_ui.dart';

const _walletPath = 'wallets/get_user_wallet';
const _transactionPath = 'transactions/transactions/user/';
const _depositPath = 'payments/deposit/history';
const _withdrawalPath = 'payments/withdrawal/history';

final FutureProviderFamily<List<WorkspaceRow>, String> _walletRows =
    FutureProvider.autoDispose.family<List<WorkspaceRow>, String>(
      (ref, path) => ref.watch(workspaceApiProvider).list(path),
      retry: (_, _) => null,
    );
final FutureProvider<WorkspaceRow?> _walletMember = FutureProvider.autoDispose(
  (ref) => ref.watch(workspaceApiProvider).read('users/me'),
  retry: (_, _) => null,
);

class WorkspaceWallet extends ConsumerStatefulWidget {
  const WorkspaceWallet({super.key});

  static Color canvasColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF141414)
      : const Color(0xFFF8F7F4);

  @override
  ConsumerState<WorkspaceWallet> createState() => _WorkspaceWalletState();
}

class _WorkspaceWalletState extends ConsumerState<WorkspaceWallet> {
  bool _hideBalance = false;
  DateTime? _lastBalanceRead;

  Future<void> _refresh() async {
    await Future.wait<void>([
      for (final path in [_walletPath, _transactionPath, _depositPath])
        _reloadWalletRows(ref, path),
    ]);
  }

  Future<void> _runPaymentFlow(Future<void> Function(BuildContext) flow) async {
    await flow(context);
    if (!mounted) return;
    for (final path in [
      _walletPath,
      _transactionPath,
      _depositPath,
      _withdrawalPath,
    ]) {
      ref.invalidate(_walletRows(path));
    }
  }

  void _openHistory({required bool statement}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => _History(statement: statement)),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_walletRows(_walletPath), (_, state) {
      if (state is AsyncData<List<WorkspaceRow>> && !state.isLoading) {
        setState(() => _lastBalanceRead = DateTime.now());
      }
    });
    final balances = ref.watch(_walletRows(_walletPath));
    final transactions = ref.watch(_walletRows(_transactionPath));
    final deposits = ref.watch(_walletRows(_depositPath)).value;
    final depositTimes = {
      for (final row in deposits ?? const <WorkspaceRow>[])
        ?field(row, 'monnify_reference'):
            ?(field(row, 'updated_at') ?? field(row, 'created_at')),
    };
    final member = ref.watch(_walletMember).value;
    final rows = balances.value ?? const <WorkspaceRow>[];
    final deposit = rows
        .where((row) => field(row, 'wallet_type') == 'deposit')
        .firstOrNull;
    final earnings = rows
        .where((row) => field(row, 'wallet_type') == 'earnings')
        .firstOrNull;
    final currencies = rows
        .map((row) => field(row, 'currency') ?? 'NGN')
        .toSet();
    final amounts = rows.map((row) => _cents(row['balance_cents'])).toList();
    final total =
        amounts.isEmpty || amounts.contains(null) || currencies.length != 1
        ? null
        : amounts.nonNulls.fold<int>(0, (sum, value) => sum + value);
    final referralEarnings = transactions.value
        ?.where(_isReferralCredit)
        .fold<int>(0, (sum, row) => sum + (_cents(row['amount_cents']) ?? 0));
    return ColoredBox(
      color: WorkspaceWallet.canvasColor(context),
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_walletMember);
          await _refresh();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          children: [
            _WalletBalanceCard(
              name: field(member, 'username') ?? 'Wallet balance',
              amount: _walletMoney(
                context,
                total,
                currency: currencies.length == 1 ? currencies.single : 'NGN',
              ),
              hidden: _hideBalance,
              ready: deposit != null,
              loading: balances.isLoading,
              lastRead: _lastBalanceRead,
              onVisibility: () => setState(() => _hideBalance = !_hideBalance),
              onRefresh: _refresh,
              onStatement: () => _openHistory(statement: true),
              onTopUp: deposit == null
                  ? null
                  : () => _runPaymentFlow(openWalletFunding),
              onWithdraw: () => _runPaymentFlow(openWalletWithdrawal),
            ),
            if (balances.hasError)
              _WalletRetry(
                label: 'Could not load wallet balances.',
                onRetry: () => ref.invalidate(_walletRows(_walletPath)),
              )
            else if (balances.hasValue && rows.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('No wallet is available yet.'),
              ),
            const SizedBox(height: 18),
            const _WalletSectionLabel(
              Icons.account_balance_outlined,
              'Wallet partitions',
            ),
            const SizedBox(height: 8),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: _WalletPartition(
                    label: 'Deposit',
                    icon: Icons.south_west_rounded,
                    amount: _walletMoney(
                      context,
                      _cents(deposit?['balance_cents']),
                      currency: field(deposit, 'currency') ?? 'NGN',
                    ),
                    hidden: _hideBalance,
                  ),
                ),
                Expanded(
                  child: _WalletPartition(
                    label: 'Earnings',
                    icon: Icons.north_east_rounded,
                    amount: _walletMoney(
                      context,
                      _cents(earnings?['balance_cents']),
                      currency: field(earnings, 'currency') ?? 'NGN',
                    ),
                    hidden: _hideBalance,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _ReferralCard(
              code: field(member, 'referral_code'),
              hidden: _hideBalance,
              amount: _walletMoney(context, referralEarnings),
            ),
            const SizedBox(height: 16),
            _WalletSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Recent Transactions',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      TextButton(
                        onPressed: () => _openHistory(statement: false),
                        child: const Text('See All'),
                      ),
                    ],
                  ),
                  transactions.when(
                    loading: () => const _WalletLoadingLine(),
                    error: (_, _) => _WalletRetry(
                      label: 'Could not load transactions.',
                      onRetry: () =>
                          ref.invalidate(_walletRows(_transactionPath)),
                    ),
                    data: (items) => Column(
                      children: [
                        if (items.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Text('No transactions yet.'),
                          ),
                        for (final (index, row) in items.take(3).indexed) ...[
                          if (index != 0) const Divider(height: 1),
                          _TransactionRow(
                            row: row,
                            hidden: _hideBalance,
                            recordedAt: depositTimes[field(row, 'reference')],
                          ),
                        ],
                      ],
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
}

class _WalletLoadingLine extends StatelessWidget {
  const _WalletLoadingLine();

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    minHeight: 1,
    color: dgeGold,
    backgroundColor: dgeGold.withValues(alpha: .20),
    trackGap: 0,
    stopIndicatorRadius: 0,
    semanticsLabel: 'Loading wallet',
  );
}

class _WalletBalanceCard extends StatelessWidget {
  const _WalletBalanceCard({
    required this.name,
    required this.amount,
    required this.hidden,
    required this.ready,
    required this.loading,
    required this.lastRead,
    required this.onVisibility,
    required this.onRefresh,
    required this.onStatement,
    required this.onTopUp,
    required this.onWithdraw,
  });

  final String name;
  final String amount;
  final bool hidden;
  final bool ready;
  final bool loading;
  final DateTime? lastRead;
  final VoidCallback onVisibility;
  final VoidCallback onRefresh;
  final VoidCallback onStatement;
  final VoidCallback? onTopUp;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF171717), Color(0xFF28251D)],
          begin: AlignmentDirectional.bottomStart,
          end: AlignmentDirectional.topEnd,
        ),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: dgeGold.withValues(alpha: .28)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        'DGE SPACE DIGITAL WALLET',
                        style: styles.labelSmall?.copyWith(
                          color: dgeGold,
                          letterSpacing: .7,
                        ),
                      ),
                      Text(
                        name,
                        style: styles.titleMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: .11),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: onStatement,
                  child: const Text('Statement'),
                ),
              ],
            ),
            const SizedBox(height: 15),
            Text(
              'TOTAL BALANCE',
              style: styles.labelSmall?.copyWith(
                color: const Color(0xFFBCB8AD),
                letterSpacing: .6,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _HeroBalance(amount: hidden ? '••••••' : amount),
                ),
                IconButton(
                  tooltip: hidden ? 'Show balance' : 'Hide balance',
                  onPressed: onVisibility,
                  icon: Icon(
                    hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 19,
                    color: const Color(0xFFBCB8AD),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh wallet',
                  onPressed: loading ? null : onRefresh,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 19,
                    color: Color(0xFFBCB8AD),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (ready)
                  const _WalletPill('Active', positive: true, dark: true),
                if (lastRead case final time?)
                  Text(
                    'Updated ${_balanceReadTime(context, time)}',
                    style: styles.bodySmall?.copyWith(
                      color: const Color(0xFFBCB8AD),
                    ),
                  ),
              ],
            ),
            SizedBox(
              height: 24,
              child: Center(
                child: loading
                    ? const _WalletLoadingLine()
                    : const Divider(color: Color(0xFF49443A), height: 1),
              ),
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: _WalletAction(
                    label: 'Top Up',
                    icon: Icons.add_rounded,
                    filled: true,
                    onTap: onTopUp,
                  ),
                ),
                Expanded(
                  child: _WalletAction(
                    label: 'Withdraw',
                    icon: Icons.arrow_upward_rounded,
                    filled: false,
                    onTap: onWithdraw,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _balanceReadTime(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(time));

class _HeroBalance extends StatelessWidget {
  const _HeroBalance({required this.amount});

  final String amount;

  @override
  Widget build(BuildContext context) {
    final decimal = amount.lastIndexOf('.');
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text.rich(
        TextSpan(
          text: decimal < 0 ? amount : amount.substring(0, decimal),
          children: [
            if (decimal >= 0)
              TextSpan(
                text: amount.substring(decimal),
                style: TextStyle(
                  fontSize: 22,
                  letterSpacing: -.2,
                  color: Colors.white.withValues(alpha: .60),
                ),
              ),
          ],
        ),
        maxLines: 1,
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
          color: Colors.white,
          fontSize: 38,
          fontWeight: FontWeight.w700,
          letterSpacing: -.8,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _WalletAction extends StatelessWidget {
  const _WalletAction({
    required this.label,
    required this.icon,
    required this.filled,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      backgroundColor: filled ? dgeGold : Colors.white.withValues(alpha: .12),
      foregroundColor: Colors.white,
      disabledForegroundColor: const Color(0xFFB9B3A5),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: filled
          ? null
          : BorderSide(color: Colors.white.withValues(alpha: .14)),
    ),
    icon: Icon(icon, size: 18),
    label: Text(label, textAlign: TextAlign.center),
  );
}

class _WalletSectionLabel extends StatelessWidget {
  const _WalletSectionLabel(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [
      Icon(icon, size: 16, color: dgeGold),
      Flexible(
        child: Text(
          label.toUpperCase(),
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(letterSpacing: .5),
        ),
      ),
    ],
  );
}

class _WalletPartition extends StatelessWidget {
  const _WalletPartition({
    required this.label,
    required this.icon,
    required this.amount,
    required this.hidden,
  });
  final String label;
  final IconData icon;
  final String amount;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final styles = theme.textTheme;
    final dark = theme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF232323) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: dark ? const Color(0xFF3D392F) : const Color(0xFFECE8E1),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 9,
          children: [
            Row(
              spacing: 6,
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: dgeGold.withValues(alpha: .15),
                  foregroundColor: dark ? dgeGold : const Color(0xFF76570D),
                  child: Icon(icon, size: 15),
                ),
                Expanded(
                  child: Text(
                    label.toUpperCase(),
                    style: styles.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      letterSpacing: .5,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              hidden ? '••••••' : amount,
              style: styles.titleMedium?.copyWith(
                color: dark ? Colors.white : const Color(0xFF18181B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReferralCard extends StatelessWidget {
  const _ReferralCard({
    required this.code,
    required this.hidden,
    required this.amount,
  });
  final String? code;
  final bool hidden;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final styles = theme.textTheme;
    final dark = theme.brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFF0D995) : const Color(0xFF76570D);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF302719) : const Color(0xFFFDF6E3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: dark ? const Color(0xFF594828) : const Color(0xFFEFE0B8),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Refer & Earn',
                  style: styles.titleSmall?.copyWith(color: ink),
                ),
                Text(
                  'Earned: ${hidden ? '••••••' : amount}',
                  style: styles.labelMedium?.copyWith(color: ink),
                ),
              ],
            ),
            Text(
              'Earn 5% of a friend’s first completed deposit.',
              style: styles.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (code case final referral?)
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: dark ? const Color(0xFF211D17) : Colors.white,
                  shape: const StadiumBorder(),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          referral,
                          style: styles.labelLarge?.copyWith(letterSpacing: 1),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy referral code',
                      color: ink,
                      onPressed: () => copyWalletValue(
                        context,
                        referral,
                        'Referral code copied.',
                      ),
                      icon: const Icon(Icons.copy_outlined, size: 18),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WalletSurface extends StatelessWidget {
  const _WalletSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: dark ? const Color(0xFF222222) : Colors.white,
      margin: EdgeInsets.zero,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
        side: BorderSide(
          color: dark ? const Color(0xFF3C3C3C) : const Color(0xFFECE8E1),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: child,
      ),
    );
  }
}

class _WalletPill extends StatelessWidget {
  const _WalletPill(this.label, {required this.positive, this.dark = false});

  final String label;
  final bool positive;
  final bool dark;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: positive
          ? (dark ? const Color(0xFF153F2B) : const Color(0xFFDCF7E8))
          : dgeGold.withValues(alpha: .15),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: positive
              ? (dark ? const Color(0xFF9DE8BD) : const Color(0xFF0C6540))
              : (dark ? const Color(0xFFF6D681) : const Color(0xFF76570D)),
        ),
      ),
    ),
  );
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({
    required this.row,
    this.hidden = false,
    this.fallbackType,
    this.recordedAt,
  });

  final WorkspaceRow row;
  final bool hidden;
  final String? fallbackType;
  final String? recordedAt;

  @override
  Widget build(BuildContext context) {
    final type = field(row, 'type') ?? fallbackType;
    final status = field(row, 'status');
    final incoming = ['deposit', 'refund', 'escrow_release'].contains(type);
    final outgoing = ['withdrawal', 'payment'].contains(type);
    final shortStatus = switch (status) {
      'pending' || 'screened_pending' || 'processing' => 'Pending',
      'failed' => 'Failed',
      _ => null,
    };
    final timestamp = field(row, 'created_at') ?? recordedAt;
    final dateLabel = _transactionTime(context, timestamp);
    final title = _isReferralCredit(row)
        ? 'Referral reward'
        : workspaceStatus(type);
    final description = switch (type) {
      'deposit' => _isReferralCredit(row) ? 'Refer & Earn' : 'Wallet funding',
      'payment' => 'Service payment',
      'escrow_release' => 'Service escrow',
      'withdrawal' => 'Bank transfer',
      _ => null,
    };
    final cents = _cents(row['amount_cents']);
    final amount = _walletMoney(
      context,
      cents,
      currency: field(row, 'currency') ?? 'NGN',
    );
    final signedAmount = cents == null || cents <= 0
        ? amount
        : incoming
        ? '+$amount'
        : outgoing
        ? '−$amount'
        : amount;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final neutral = dark ? Colors.white : const Color(0xFF18181B);
    final credit = dark ? const Color(0xFF8EE8B3) : const Color(0xFF047857);
    final accent = incoming ? credit : theme.colorScheme.onSurfaceVariant;

    return InkWell(
      onTap: () => walletDrawer<void>(
        context,
        WalletSheet(
          title: title,
          children: [
            walletDetail('Amount', hidden ? '••••••' : amount),
            if (status != null) walletDetail('Status', workspaceStatus(status)),
            if (field(row, 'reference') ?? field(row, 'monnify_reference')
                case final reference?)
              walletDetail('Reference', reference),
            if (timestamp case final date?)
              walletDetail('Date', walletDate(context, date) ?? date),
            if (field(row, 'rejection_reason') case final reason?)
              walletDetail('Reason', reason),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          spacing: 8,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(
                  incoming
                      ? Icons.south_west_rounded
                      : Icons.north_east_rounded,
                  size: 19,
                  color: accent,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  if (description != null)
                    Text(
                      description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 4,
                  children: [
                    Text(
                      hidden ? '••••••' : signedAmount,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: incoming && !hidden ? credit : neutral,
                      ),
                    ),
                    if (dateLabel != null)
                      Text(
                        dateLabel,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (shortStatus != null)
                      _WalletPill(shortStatus, positive: false, dark: dark),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String? _transactionTime(BuildContext context, String? timestamp) {
  final value = DateTime.tryParse(timestamp ?? '')?.toLocal();
  if (value == null) return null;
  final now = DateTime.now();
  final format = MaterialLocalizations.of(context);
  final sameDay =
      value.year == now.year &&
      value.month == now.month &&
      value.day == now.day;
  return '${sameDay ? 'Today' : format.formatShortMonthDay(value)}, '
      '${format.formatTimeOfDay(TimeOfDay.fromDateTime(value))}';
}

class _History extends ConsumerStatefulWidget {
  const _History({required this.statement});
  final bool statement;

  @override
  ConsumerState<_History> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<_History> {
  String _path = _transactionPath;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(_walletRows(_path));
    return Scaffold(
      backgroundColor: WorkspaceWallet.canvasColor(context),
      appBar: DgeAppBar(
        title: widget.statement ? 'Wallet Statement' : 'All Transactions',
      ),
      body: Column(
        children: [
          if (widget.statement)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  for (final (path, title) in [
                    (_transactionPath, 'All'),
                    (_depositPath, 'Deposits'),
                    (_withdrawalPath, 'Withdrawals'),
                  ])
                    ChoiceChip(
                      label: Text(title),
                      selected: _path == path,
                      onSelected: (_) => setState(() => _path = path),
                    ),
                ],
              ),
            ),
          Expanded(
            child: state.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => WorkspaceError(
                error,
                () => ref.invalidate(_walletRows(_path)),
              ),
              data: (rows) => RefreshIndicator(
                onRefresh: () => _reloadWalletRows(ref, _path),
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  itemCount: rows.isEmpty ? 1 : rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, index) => rows.isEmpty
                      ? const Center(child: Text('No transactions yet.'))
                      : _WalletSurface(
                          child: _TransactionRow(
                            row: rows[index],
                            fallbackType: switch (_path) {
                              _depositPath => 'deposit',
                              _withdrawalPath => 'withdrawal',
                              _ => null,
                            },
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

class _WalletRetry extends StatelessWidget {
  const _WalletRetry({required this.label, required this.onRetry});
  final String label;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      TextButton(onPressed: onRetry, child: const Text('Retry')),
    ],
  );
}

Future<void> _reloadWalletRows(WidgetRef ref, String path) async {
  final provider = _walletRows(path);
  ref.invalidate(provider);
  try {
    await ref.read(provider.future);
  } on WorkspaceFailure {
    // The corresponding section displays its retry action.
  }
}

int? _cents(Object? value) =>
    value is num && value.isFinite ? value.round() : null;

bool _isReferralCredit(WorkspaceRow row) =>
    field(row, 'status') == 'completed' &&
    (field(row, 'reference')?.startsWith('REF-BONUS-') ?? false);

String _walletMoney(
  BuildContext context,
  int? cents, {
  String currency = 'NGN',
}) {
  if (cents == null) return '—';
  final amount = cents.abs();
  final whole = MaterialLocalizations.of(context).formatDecimal(amount ~/ 100);
  final fraction = (amount % 100).toString().padLeft(2, '0');
  final symbol = currency == 'NGN' ? '₦' : '$currency ';
  return '${cents < 0 ? '−' : ''}$symbol$whole.$fraction';
}
