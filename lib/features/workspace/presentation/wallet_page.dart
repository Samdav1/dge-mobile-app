import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';

final FutureProviderFamily<List<WorkspaceRow>, String> _walletRows =
    FutureProvider.autoDispose.family<List<WorkspaceRow>, String>(
      (ref, path) => ref.watch(workspaceApiProvider).list(path),
      retry: (_, _) => null,
    );

class WorkspaceWallet extends ConsumerWidget {
  const WorkspaceWallet({super.key});

  Future<void> _fund(BuildContext context, WidgetRef ref) async {
    WorkspaceRow? deposit;
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: 'Fund Your Account',
        fields: const ['Amount (NGN)'],
        button: 'Generate Payment Instructions',
        submit: (values) async {
          final cents = workspaceCents(values['Amount (NGN)']!);
          if (cents == null) {
            throw const WorkspaceFailure('Enter a valid amount.');
          }
          deposit = await ref
              .read(workspaceApiProvider)
              .write(
                'payments/deposit/initiate',
                data: {'amount': cents / 100},
              );
        },
      ),
    );
    if (!context.mounted || saved != true) return;
    final link = Uri.tryParse(field(deposit, 'payment_link') ?? '');
    final account = field(deposit, 'virtual_account_number');
    final confirmed = await workspaceDrawer<bool>(
      context,
      WorkspaceDrawer(
        title: 'Payment Instructions',
        children: [
          if (field(deposit, 'monnify_reference') case final reference?)
            SelectableText('Reference · $reference'),
          if (account != null) ...[
            Text(field(deposit, 'virtual_bank_name') ?? 'Bank transfer'),
            SelectableText(account),
          ],
          if (link != null &&
              link.scheme == 'https' &&
              link.host.isNotEmpty &&
              link.userInfo.isEmpty) ...[
            FilledButton(
              onPressed: () async {
                final opened = await launchUrl(
                  link,
                  mode: LaunchMode.externalApplication,
                );
                if (!opened && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not open payment link.'),
                    ),
                  );
                }
              },
              child: const Text('Open Secure Payment Link'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: link.toString())),
              child: const Text('Copy Payment Link'),
            ),
          ],
          if (field(deposit, 'deposit_id') case final id?)
            _DepositVerification(id: id),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Payment confirmed.')));
    }
    if (context.mounted) ref.invalidate(_walletRows);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _walletRows('wallets/get_user_wallet');
    return ref
        .watch(provider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) =>
              WorkspaceError(error, () => ref.invalidate(provider)),
          data: (rows) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Digital Wallet',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (rows.isEmpty)
                const ListTile(title: Text('No wallet is available.')),
              for (final wallet in rows)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: Text(
                      workspaceAmount(
                        wallet['balance_cents'],
                        currency: field(wallet, 'currency'),
                      ),
                    ),
                    subtitle: Text(
                      workspaceStatus(field(wallet, 'wallet_type')),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => _fund(context, ref),
                child: const Text('Fund Your Account'),
              ),
              OutlinedButton(
                onPressed: () async {
                  await workspaceDrawer<void>(context, const _BankAccounts());
                  if (context.mounted) ref.invalidate(_walletRows);
                },
                child: const Text('Withdraw or Manage Banks'),
              ),
              for (final (title, path) in [
                ('All Transactions', 'transactions/transactions/user/'),
                ('Deposit History', 'payments/deposit/history'),
                ('Withdrawal History', 'payments/withdrawal/history'),
              ])
                ListTile(
                  title: Text(title),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => _History(title: title, path: path),
                    ),
                  ),
                ),
            ],
          ),
        );
  }
}

class _DepositVerification extends ConsumerStatefulWidget {
  const _DepositVerification({required this.id});

  final String id;

  @override
  ConsumerState<_DepositVerification> createState() =>
      _DepositVerificationState();
}

class _DepositVerificationState extends ConsumerState<_DepositVerification> {
  bool _busy = false;
  String? _status;

  Future<void> _verify() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final result = await ref
          .read(workspaceApiProvider)
          .write('payments/deposit/verify/${Uri.encodeComponent(widget.id)}');
      if (!mounted) return;
      if (result?['verified'] == true) {
        ref.invalidate(_walletRows);
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context, true);
        }
      } else {
        setState(
          () => _status =
              field(result, 'message') ??
              'Payment is awaiting confirmation. Check again after paying.',
        );
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _status = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_status case final status?)
        Semantics(liveRegion: true, child: Text(status)),
      OutlinedButton(
        onPressed: _busy ? null : _verify,
        child: ButtonLoadingLabel(
          loading: _busy,
          label: 'Check Payment',
          filled: false,
        ),
      ),
    ],
  );
}

final FutureProvider<List<WorkspaceRow>> _supportedBanks =
    FutureProvider.autoDispose((ref) async {
      final result = await ref
          .watch(workspaceApiProvider)
          .read('payments/banks');
      final banks = result?['banks'];
      if (banks is! List<Object?>) {
        throw const WorkspaceFailure('The bank directory is unavailable.');
      }
      return banks
          .whereType<WorkspaceRow>()
          .where(
            (bank) =>
                field(bank, 'name') != null && field(bank, 'code') != null,
          )
          .toList();
    }, retry: (_, _) => null);

class _BankPicker extends ConsumerStatefulWidget {
  const _BankPicker();

  @override
  ConsumerState<_BankPicker> createState() => _BankPickerState();
}

class _BankPickerState extends ConsumerState<_BankPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) => WorkspaceDrawer(
    title: 'Select Bank',
    children: [
      TextField(
        decoration: const InputDecoration(
          labelText: 'Search banks',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (value) =>
            setState(() => _query = value.trim().toLowerCase()),
      ),
      ref
          .watch(_supportedBanks)
          .when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => TextButton(
              onPressed: () => ref.invalidate(_supportedBanks),
              child: const Text('Retry Bank Directory'),
            ),
            data: (banks) {
              final matches = banks
                  .where(
                    (bank) =>
                        field(bank, 'name')!.toLowerCase().contains(_query),
                  )
                  .toList();
              if (matches.isEmpty) {
                return const ListTile(title: Text('No matching banks.'));
              }
              return SizedBox(
                height: 280,
                child: ListView.builder(
                  primary: false,
                  itemCount: matches.length,
                  itemBuilder: (_, index) {
                    final bank = matches[index];
                    return ListTile(
                      title: Text(field(bank, 'name')!),
                      onTap: () => Navigator.pop(context, field(bank, 'code')),
                    );
                  },
                ),
              );
            },
          ),
      TextButton(
        onPressed: () => Navigator.pop(context, ''),
        child: const Text('Enter Bank Code Manually'),
      ),
    ],
  );
}

class _BankAccounts extends ConsumerWidget {
  const _BankAccounts();

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final bankCode = await workspaceDrawer<String>(
      context,
      const _BankPicker(),
    );
    if (bankCode == null || !context.mounted) return;
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: 'Add Bank Account',
        fields: [if (bankCode.isEmpty) 'Bank code', 'Account number'],
        button: 'Verify Account',
        submit: (values) async {
          final number = values['Account number']!;
          final code = values['Bank code'] ?? bankCode;
          if (!RegExp(r'^\d{10}$').hasMatch(number) || code.isEmpty) {
            throw const WorkspaceFailure(
              'Enter a bank code and a 10-digit account number.',
            );
          }
          final api = ref.read(workspaceApiProvider);
          final verified = await api.write(
            'payments/bank-account/verify',
            data: {'account_number': number, 'bank_code': code},
          );
          final name = field(verified, 'account_name');
          final bank = field(verified, 'bank_name');
          if (name == null || bank == null) {
            throw const WorkspaceFailure(
              'Bank verification did not return an account.',
            );
          }
          if (!context.mounted) {
            throw const WorkspaceFailure('Bank setup was closed.');
          }
          final confirmed = await workspaceConfirm(
            context,
            'Save Verified Account',
            '$name · $bank',
          );
          if (!confirmed || !context.mounted) {
            throw const WorkspaceFailure('Bank account wasn’t saved.');
          }
          await api.write(
            'payments/bank-account',
            data: {
              'account_number': number,
              'bank_code': code,
              'bank_name': bank,
              'account_name': name,
            },
          );
        },
      ),
    );
    if (context.mounted && saved == true) {
      ref.invalidate(_walletRows('payments/bank-account'));
    }
  }

  Future<void> _withdraw(
    BuildContext context,
    WidgetRef ref,
    WorkspaceRow bank,
  ) async {
    final id = field(bank, 'id');
    if (id == null) return;
    final saved = await workspaceDrawer<bool>(
      context,
      WorkspaceForm(
        title: 'Request Withdrawal',
        fields: const ['Amount (NGN)'],
        button: 'Review Withdrawal',
        submit: (values) async {
          final cents = workspaceCents(values['Amount (NGN)']!);
          if (cents == null) {
            throw const WorkspaceFailure('Enter a valid amount.');
          }
          final confirmed = await workspaceConfirm(
            context,
            'Confirm Withdrawal',
            '${workspaceAmount(cents, currency: 'NGN')} to '
                '${field(bank, 'bank_name') ?? 'your bank'}',
          );
          if (!context.mounted || !confirmed) {
            throw const WorkspaceFailure('Withdrawal wasn’t submitted.');
          }
          await ref
              .read(workspaceApiProvider)
              .write(
                'payments/withdrawal/request',
                data: {'amount': cents / 100, 'bank_account_id': id},
              );
        },
      ),
    );
    if (context.mounted && saved == true) {
      ref.invalidate(_walletRows);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Withdrawal requested.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _walletRows('payments/bank-account');
    final state = ref.watch(provider);
    return WorkspaceDrawer(
      title: 'Withdrawal Options',
      children: [
        state.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) =>
              WorkspaceError(error, () => ref.invalidate(provider)),
          data: (rows) => Column(
            children: [
              if (rows.isEmpty)
                const ListTile(title: Text('No bank accounts added.')),
              for (final bank in rows)
                ListTile(
                  title: Text(field(bank, 'bank_name') ?? 'Bank account'),
                  subtitle: Text(field(bank, 'account_name') ?? ''),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _withdraw(context, ref, bank),
                ),
            ],
          ),
        ),
        FilledButton(
          onPressed: () => _add(context, ref),
          child: const Text('Add Bank Account'),
        ),
      ],
    );
  }
}

class _History extends ConsumerWidget {
  const _History({required this.title, required this.path});

  final String title;
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _walletRows(path);
    return WorkspacePage(
      title: title,
      body: ref
          .watch(provider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                WorkspaceError(error, () => ref.invalidate(provider)),
            data: (rows) => ListView(
              children: [
                if (rows.isEmpty)
                  const ListTile(title: Text('No transactions yet.')),
                for (final row in rows)
                  ListTile(
                    title: Text(
                      workspaceAmount(
                        row['amount_cents'],
                        currency: field(row, 'currency') ?? 'NGN',
                      ),
                    ),
                    subtitle: Text(
                      [
                        if (field(row, 'type') case final type?)
                          workspaceStatus(type),
                        workspaceStatus(field(row, 'status')),
                        ?(field(row, 'reference') ??
                            field(row, 'monnify_reference')),
                        ?field(row, 'rejection_reason'),
                      ].join(' · '),
                    ),
                  ),
              ],
            ),
          ),
    );
  }
}
