import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/dge_drawer_handle.dart';
import '../data/wallet_receipt.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';

Future<T?> walletDrawer<T>(BuildContext context, Widget child) =>
    showDgeBottomSheet<T>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      builder: (_) => child,
    );

class WalletSheet extends StatelessWidget {
  const WalletSheet({
    required this.title,
    required this.children,
    this.subtitle,
    this.icon,
    this.busy = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool busy;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return PopScope(
      canPop: !busy,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              Stack(
                children: [
                  DgeDrawerHandle(
                    label: '$title drawer handle',
                    enabled: !busy,
                  ),
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    child: IconButton(
                      tooltip: 'Close',
                      onPressed: busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (icon case final symbol?) ...[
                Center(child: _WalletIcon(symbol, size: 44)),
                const SizedBox(height: 8),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Text(
                  title,
                  style: styles.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
              if (subtitle case final subtitle?) ...[
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  style: styles.bodySmall?.copyWith(
                    color: const Color(0xFF626873),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 18),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

enum _FundingMethod {
  transfer(
    'Bank Transfer',
    'Fund by bank transfer',
    Icons.account_balance_outlined,
  ),
  card(
    'Debit Card',
    'Pay securely with your debit card',
    Icons.credit_card_outlined,
  );

  _FundingMethod(this.label, this.detail, this.icon);
  final String label;
  final String detail;
  final IconData icon;
}

Future<void> openWalletFunding(BuildContext context) async {
  final method = await walletDrawer<_FundingMethod>(
    context,
    WalletSheet(
      title: 'Top Up Wallet',
      subtitle: 'Select a payment method to fund your DGE account.',
      children: [
        for (final method in _FundingMethod.values) ...[
          _WalletOption(
            icon: method.icon,
            title: method.label,
            subtitle: method.detail,
            onTap: (context) => Navigator.pop(context, method),
          ),
          const SizedBox(height: 8),
        ],
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ),
      ],
    ),
  );
  if (!context.mounted || method == null) return;
  final deposit = await walletDrawer<WorkspaceRow>(
    context,
    _FundAccount(method: method),
  );
  if (!context.mounted || deposit == null) return;
  final receipt = await walletDrawer<WorkspaceRow>(
    context,
    _PaymentInstructions(deposit: deposit, method: method),
  );
  if (!context.mounted || receipt == null) return;
  await walletDrawer<void>(context, _ReceiptSheet(receipt: receipt));
}

class _FundAccount extends ConsumerStatefulWidget {
  const _FundAccount({required this.method});
  final _FundingMethod method;

  @override
  ConsumerState<_FundAccount> createState() => _FundAccountState();
}

class _FundAccountState extends ConsumerState<_FundAccount> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final cents = workspaceCents(_amount.text)!;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final deposit = await ref
          .read(workspaceApiProvider)
          .write('payments/deposit/initiate', data: {'amount': cents / 100});
      if (!mounted) return;
      if (deposit == null ||
          field(deposit, 'status') == 'failed' ||
          (_paymentLink(deposit) == null &&
              field(deposit, 'virtual_account_number') == null)) {
        throw const WorkspaceFailure(
          'Payment instructions are unavailable. Please retry.',
        );
      }
      final serverAmount = deposit['amount_naira'];
      final depositCents = serverAmount is num && serverAmount.isFinite
          ? (serverAmount * 100).round()
          : cents;
      Navigator.pop(context, {...deposit, 'deposit_cents': depositCents});
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WalletSheet(
    title: 'Fund Your Account',
    subtitle:
        'Enter the amount to pay by '
        '${widget.method.label.toLowerCase()} via Monnify.',
    icon: Icons.file_download_outlined,
    busy: _busy,
    children: [
      Form(
        key: _form,
        child: TextFormField(
          controller: _amount,
          enabled: !_busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _walletInput('Amount (NGN)', hint: '0.00', prefix: '₦ '),
          validator: (value) {
            final cents = workspaceCents(value ?? '');
            return cents == null || cents < 10000
                ? 'Enter at least ₦100.'
                : null;
          },
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Minimum deposit: ₦100',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 10),
      ValueListenableBuilder(
        valueListenable: _amount,
        builder: (context, value, _) => Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final amount in [1000, 5000, 10000, 50000])
              ChoiceChip(
                label: Text(
                  '₦${MaterialLocalizations.of(context).formatDecimal(amount)}',
                ),
                selected: workspaceCents(value.text) == amount * 100,
                onSelected: _busy ? null : (_) => _amount.text = '$amount',
              ),
          ],
        ),
      ),
      if (_error case final error?) _WalletError(error),
      const SizedBox(height: 12),
      _WalletButton(
        label: 'Continue to Payment',
        busy: _busy,
        onPressed: _submit,
      ),
    ],
  );
}

class _PaymentInstructions extends ConsumerStatefulWidget {
  const _PaymentInstructions({required this.deposit, required this.method});
  final WorkspaceRow deposit;
  final _FundingMethod method;

  @override
  ConsumerState<_PaymentInstructions> createState() =>
      _PaymentInstructionsState();
}

class _PaymentInstructionsState extends ConsumerState<_PaymentInstructions> {
  bool _busy = false;
  String? _message;

  Future<void> _verify(String id) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await ref
          .read(workspaceApiProvider)
          .write('payments/deposit/verify/${Uri.encodeComponent(id)}');
      if (!mounted) return;
      if (result?['verified'] == true) {
        Navigator.pop(context, {...widget.deposit, 'verification': result});
      } else {
        setState(
          () => _message =
              'Payment is awaiting confirmation. Check again after paying.',
        );
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _message = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkout(Uri link) async {
    try {
      if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // Recover if the platform cannot open the checkout.
    }
    if (mounted) setState(() => _message = 'Could not open the payment link.');
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.deposit;
    final link = _paymentLink(data);
    final reference = field(data, 'monnify_reference');
    final bank = field(data, 'virtual_bank_name');
    final account = field(data, 'virtual_account_number');
    final amount = data['deposit_cents'];
    return WalletSheet(
      title: 'Payment Instructions',
      subtitle: 'Complete payment in Monnify, then return here to check it.',
      icon: widget.method.icon,
      busy: _busy,
      children: [
        walletDetail('Payment gateway', 'Monnify'),
        walletDetail('Destination', 'DGE Deposit Wallet'),
        walletDetail('Amount', workspaceAmount(amount, currency: 'NGN')),
        if (reference != null) walletDetail('Reference', reference),
        if (account != null) ...[
          if (bank != null) walletDetail('Bank', bank),
          walletDetail('Account number', account),
          TextButton.icon(
            onPressed: _busy
                ? null
                : () => copyWalletValue(
                    context,
                    account,
                    'Account number copied.',
                  ),
            icon: const Icon(Icons.copy_outlined, size: 17),
            label: const Text('Copy Account Number'),
          ),
        ],
        if (link != null) ...[
          const SizedBox(height: 10),
          _WalletButton(
            label: 'Open Secure Payment Link',
            busy: false,
            onPressed: _busy ? null : () => _checkout(link),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => copyWalletValue(
                    context,
                    link.toString(),
                    'Payment link copied.',
                  ),
            child: const Text('Copy Payment Link'),
          ),
        ],
        if (_message case final message?) _WalletError(message),
        if (field(data, 'deposit_id') case final id?)
          OutlinedButton(
            onPressed: _busy ? null : () => _verify(id),
            child: ButtonLoadingLabel(
              label: 'Check Payment',
              loading: _busy,
              filled: false,
            ),
          ),
      ],
    );
  }
}

class _ReceiptSheet extends StatefulWidget {
  const _ReceiptSheet({required this.receipt});
  final WorkspaceRow receipt;

  @override
  State<_ReceiptSheet> createState() => _ReceiptSheetState();
}

class _ReceiptSheetState extends State<_ReceiptSheet> {
  final _checkedAt = DateTime.now();
  bool _busy = false;
  String? _error;

  Future<void> _download(List<(String, String)> rows) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await buildWalletReceipt(
        rows,
        await rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'),
      );
      await Printing.sharePdf(bytes: bytes, filename: 'dge-wallet-receipt.pdf');
    } on Exception {
      if (mounted) setState(() => _error = 'Could not open the PDF receipt.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.receipt;
    final status = field(objectField(data, 'verification'), 'status');
    final format = MaterialLocalizations.of(context);
    final rows = [
      ('Payment gateway', 'Monnify'),
      (
        'Checked at',
        '${format.formatShortDate(_checkedAt)} '
            '${format.formatTimeOfDay(TimeOfDay.fromDateTime(_checkedAt))}',
      ),
      ('Destination', 'DGE Deposit Wallet'),
      ('Amount', workspaceAmount(data['deposit_cents'], currency: 'NGN')),
      (
        'Status',
        switch (status) {
          'approved' || 'confirmed' => 'Wallet credited',
          'screened_pending' =>
            'Payment received. Wallet credit pending review.',
          _ => 'Payment confirmed',
        },
      ),
      if (field(data, 'monnify_reference') case final reference?)
        ('Reference', reference),
    ];
    return WalletSheet(
      title: 'Payment Receipt',
      subtitle: 'Monnify confirmed your payment.',
      icon: Icons.check_circle_outline,
      busy: _busy,
      children: [
        for (final (label, value) in rows) walletDetail(label, value),
        if (_error case final error?) _WalletError(error),
        const SizedBox(height: 14),
        _WalletButton(
          label: 'Download PDF Receipt',
          busy: _busy,
          onPressed: () => _download(rows),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

Uri? _paymentLink(WorkspaceRow deposit) {
  final link = Uri.tryParse(field(deposit, 'payment_link') ?? '');
  return link != null &&
          link.scheme == 'https' &&
          link.host.isNotEmpty &&
          link.userInfo.isEmpty
      ? link
      : null;
}

final FutureProvider<List<WorkspaceRow>> _banks = FutureProvider.autoDispose(
  (ref) => ref.watch(workspaceApiProvider).list('payments/bank-account'),
  retry: (_, _) => null,
);

final FutureProvider<List<WorkspaceRow>> _bankDirectory =
    FutureProvider.autoDispose((ref) async {
      final result = await ref
          .watch(workspaceApiProvider)
          .read('payments/banks');
      final rows = result?['banks'];
      if (rows is! List<Object?>) {
        throw const WorkspaceFailure('The bank directory is unavailable.');
      }
      return rows
          .whereType<WorkspaceRow>()
          .where(
            (bank) =>
                field(bank, 'name') != null && field(bank, 'code') != null,
          )
          .toList();
    }, retry: (_, _) => null);

Future<void> openWalletWithdrawal(BuildContext context) =>
    walletDrawer<void>(context, const _WithdrawalAccounts());

class _WithdrawalAccounts extends ConsumerWidget {
  const _WithdrawalAccounts();

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final saved = await walletDrawer<bool>(context, const _AddBankAccount());
    if (context.mounted && saved == true) ref.invalidate(_banks);
  }

  Future<void> _withdraw(BuildContext context, WorkspaceRow bank) async {
    final id = field(bank, 'id');
    if (id == null) return;
    final saved = await walletDrawer<bool>(
      context,
      _WithdrawalAmount(
        id: id,
        bankName: field(bank, 'bank_name') ?? 'your bank',
      ),
    );
    if (!context.mounted || saved != true) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Withdrawal requested.')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banks = ref.watch(_banks);
    return WalletSheet(
      title: 'Withdrawal Option',
      subtitle: 'Select the account to withdraw earnings to.',
      icon: Icons.account_balance_outlined,
      children: [
        banks.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) =>
              WorkspaceError(error, () => ref.invalidate(_banks)),
          data: (rows) => Column(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No bank accounts saved yet.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final row in rows)
                _WalletOption(
                  icon: Icons.account_balance_outlined,
                  title: field(row, 'bank_name') ?? 'Bank account',
                  subtitle: [
                    ?field(row, 'account_name'),
                    if (field(row, 'account_number') case final number?
                        when number.length >= 4)
                      '•••• ${number.substring(number.length - 4)}',
                  ].join(' · '),
                  onTap: (context) => _withdraw(context, row),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _WalletButton(
          label: 'Add Bank Account',
          icon: Icons.add_rounded,
          busy: false,
          onPressed: () => _add(context, ref),
        ),
      ],
    );
  }
}

class _WithdrawalAmount extends ConsumerStatefulWidget {
  const _WithdrawalAmount({required this.id, required this.bankName});

  final String id;
  final String bankName;

  @override
  ConsumerState<_WithdrawalAmount> createState() => _WithdrawalAmountState();
}

class _WithdrawalAmountState extends ConsumerState<_WithdrawalAmount> {
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final cents = workspaceCents(_amount.text);
    if (cents == null || cents < 10000) {
      setState(() => _error = 'Enter at least ₦100.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await workspaceConfirm(
        context,
        'Confirm Withdrawal',
        '${workspaceAmount(cents, currency: 'NGN')} to ${widget.bankName}',
      );
      if (!mounted || !confirmed) return;
      await ref
          .read(workspaceApiProvider)
          .write(
            'payments/withdrawal/request',
            data: {'amount': cents / 100, 'bank_account_id': widget.id},
          );
      if (mounted) Navigator.pop(context, true);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WalletSheet(
    title: 'Request Withdrawal',
    subtitle: 'Withdraw from your earnings wallet to ${widget.bankName}.',
    icon: Icons.north_east_rounded,
    busy: _busy,
    children: [
      TextField(
        controller: _amount,
        enabled: !_busy,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: _walletInput('Amount (NGN)', hint: '0.00', prefix: '₦ '),
      ),
      if (_error case final error?) _WalletError(error),
      const SizedBox(height: 12),
      _WalletButton(
        label: 'Review Withdrawal',
        busy: _busy,
        onPressed: _submit,
      ),
    ],
  );
}

class _AddBankAccount extends ConsumerStatefulWidget {
  const _AddBankAccount();

  @override
  ConsumerState<_AddBankAccount> createState() => _AddBankAccountState();
}

class _AddBankAccountState extends ConsumerState<_AddBankAccount> {
  final _form = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _manualCode = TextEditingController();
  WorkspaceRow? _bank;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _number.dispose();
    _manualCode.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final bank = await walletDrawer<WorkspaceRow>(context, const _BankPicker());
    if (mounted && bank != null) setState(() => _bank = bank);
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_bank == null || !_form.currentState!.validate()) {
      if (_bank == null) setState(() => _error = 'Select your bank.');
      return;
    }
    FocusScope.of(context).unfocus();
    final number = _number.text.trim();
    final code = field(_bank, 'code') ?? _manualCode.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(workspaceApiProvider);
      final verified = await api.write(
        'payments/bank-account/verify',
        data: {'account_number': number, 'bank_code': code},
      );
      if (!mounted) return;
      final name = field(verified, 'account_name');
      final bank = field(verified, 'bank_name');
      if (name == null || bank == null) {
        throw const WorkspaceFailure(
          'Bank verification did not return an account.',
        );
      }
      final approved = await workspaceConfirm(
        context,
        'Save Verified Account',
        '$name · $bank',
      );
      if (!mounted || !approved) return;
      await api.write(
        'payments/bank-account',
        data: {
          'account_number': number,
          'bank_code': code,
          'bank_name': bank,
          'account_name': name,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WalletSheet(
    title: 'Add Bank Account',
    subtitle: 'Enter your account details to verify and save.',
    busy: _busy,
    children: [
      _WalletOption(
        icon: Icons.account_balance_outlined,
        title: field(_bank, 'name') ?? 'Select your bank',
        subtitle: 'Bank',
        onTap: _busy ? null : (_) => _choose(),
      ),
      const SizedBox(height: 12),
      Form(
        key: _form,
        child: Column(
          spacing: 10,
          children: [
            if (_bank != null && field(_bank, 'code') == null)
              TextFormField(
                controller: _manualCode,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: _walletInput('Bank code'),
                validator: (text) =>
                    text == null || text.isEmpty ? 'Enter a bank code.' : null,
              ),
            TextFormField(
              controller: _number,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
              decoration: _walletInput(
                'Account number',
                hint: '10-digit account number',
              ),
              validator: (value) => RegExp(r'^\d{10}$').hasMatch(value ?? '')
                  ? null
                  : 'Enter a 10-digit account number.',
            ),
          ],
        ),
      ),
      if (_error case final error?) _WalletError(error),
      const SizedBox(height: 16),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Back'),
            ),
          ),
          Expanded(
            flex: 2,
            child: _WalletButton(
              label: 'Save Account',
              busy: _busy,
              onPressed: _save,
            ),
          ),
        ],
      ),
    ],
  );
}

class _BankPicker extends ConsumerStatefulWidget {
  const _BankPicker();

  @override
  ConsumerState<_BankPicker> createState() => _BankPickerState();
}

class _BankPickerState extends ConsumerState<_BankPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) => WalletSheet(
    title: 'Select Bank',
    children: [
      TextField(
        decoration: _walletInput('Search banks')
            .copyWith(prefixIcon: const Icon(Icons.search)),
        onChanged: (text) => setState(() => _query = text.trim().toLowerCase()),
      ),
      ref
          .watch(_bankDirectory)
          .when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => TextButton(
              onPressed: () => ref.invalidate(_bankDirectory),
              child: const Text('Retry Bank Directory'),
            ),
            data: (banks) {
              final matching = banks
                  .where(
                    (bank) =>
                        field(bank, 'name')!.toLowerCase().contains(_query),
                  )
                  .take(30)
                  .toList();
              return Column(
                children: [
                  if (matching.isEmpty)
                    const ListTile(title: Text('No matching banks.')),
                  for (final bank in matching)
                    ListTile(
                      title: Text(field(bank, 'name')!),
                      onTap: () => Navigator.pop(context, bank),
                    ),
                ],
              );
            },
          ),
      TextButton(
        onPressed: () => Navigator.pop(context, <String, Object?>{
          'name': 'Manual bank code',
        }),
        child: const Text('Enter Bank Code Manually'),
      ),
    ],
  );
}

class _WalletOption extends StatelessWidget {
  const _WalletOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final ValueChanged<BuildContext>? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: Color(0xFFE4E7EC)),
    ),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: _WalletIcon(icon),
      title: Text(title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right, color: dgeGold),
      onTap: onTap == null ? null : () => onTap!(context),
    ),
  );
}

class _WalletIcon extends StatelessWidget {
  const _WalletIcon(this.icon, {this.size = 36});
  final IconData icon;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: dgeGold.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: const Color(0xFF76570D), size: 20),
    ),
  );
}

class _WalletButton extends StatelessWidget {
  const _WalletButton({
    required this.label,
    required this.busy,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: busy ? null : onPressed,
    style: FilledButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: dgeGold,
      disabledBackgroundColor: busy ? dgeGold : null,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    child: ButtonLoadingLabel(label: label, icon: icon, loading: busy),
  );
}

class _WalletError extends StatelessWidget {
  const _WalletError(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 9),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}

InputDecoration _walletInput(String label, {String? hint, String? prefix}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      prefixText: prefix,
      filled: true,
      fillColor: const Color(0xFFF8F7F4),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );

Widget walletDetail(String label, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: Row(
    spacing: 10,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(color: Color(0xFF626873))),
      ),
      Expanded(flex: 2, child: SelectableText(value, textAlign: TextAlign.end)),
    ],
  ),
);

String? walletDate(BuildContext context, String date) {
  final local = DateTime.tryParse(date)?.toLocal();
  if (local == null) return null;
  final format = MaterialLocalizations.of(context);
  return '${format.formatMediumDate(local)} · '
      '${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

Future<void> copyWalletValue(
  BuildContext context,
  String data,
  String confirmation,
) async {
  var message = confirmation;
  try {
    await Clipboard.setData(ClipboardData(text: data));
  } on PlatformException {
    message = 'Could not copy. Please try again.';
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
