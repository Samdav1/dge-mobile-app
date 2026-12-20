import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/widgets/dge_input.dart';
import '../../../core/widgets/dge_bottom_sheet.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../ecosystem/domain/ecosystem_repository.dart';
import '../../ecosystem/presentation/ecosystem_error_card.dart';
import '../data/workspace_api.dart';

final workspaceDioProvider = Provider<Dio>(
  (_) => throw const WorkspaceFailure('Connect to the backend to continue.'),
);

final workspaceApiProvider = Provider<WorkspaceApi>((ref) {
  final token = ref.watch(
    authControllerProvider.select((state) => state.session?.accessToken),
  );
  return WorkspaceApi(ref.watch(workspaceDioProvider), token ?? '');
});

String? field(WorkspaceRow? row, String key) {
  final value = row?[key];
  return value is String && value.isNotEmpty ? value : null;
}

WorkspaceRow? objectField(WorkspaceRow? row, String key) {
  final value = row?[key];
  return value is WorkspaceRow ? value : null;
}

String workspaceStatus(String? value) {
  if (value == null || value.isEmpty) return 'Unknown';
  return '${value[0].toUpperCase()}${value.substring(1).replaceAll('_', ' ')}';
}

String workspaceAmount(Object? cents, {String? currency}) {
  if (cents is! int) return 'Amount unavailable';
  final value = (cents / 100).toStringAsFixed(2);
  return currency == null ? value : '$currency $value';
}

int? workspaceCents(String value) {
  final input = value.trim();
  if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(input)) return null;
  final parts = input.split('.');
  final amount =
      100 * int.parse(parts.first) +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  return amount == 0 ? null : amount;
}

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({required this.title, required this.body, super.key});

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: DgeAppBar(title: title),
    body: body,
  );
}

class WorkspaceDrawer extends StatelessWidget {
  const WorkspaceDrawer({
    required this.title,
    required this.children,
    this.closeEnabled = true,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final bool closeEnabled;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            IconButton(
              onPressed: closeEnabled ? () => Navigator.pop(context) : null,
              icon: const Icon(Icons.close),
              tooltip: 'Close',
            ),
          ],
        ),
        ...children,
      ],
    ),
  );
}

Future<T?> workspaceDrawer<T>(BuildContext context, Widget child) =>
    showDgeBottomSheet<T>(context: context, builder: (_) => child);

class WorkspaceError extends StatelessWidget {
  const WorkspaceError(this.error, this.retry, {super.key});

  final Object error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          error is WorkspaceFailure
              ? (error as WorkspaceFailure).message
              : 'Could not load this screen.',
        ),
        TextButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  );
}

Future<bool> workspaceConfirm(
  BuildContext context,
  String title,
  String detail,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => Theme(
        data: AppTheme.light,
        child: AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    ) ??
    false;

class WorkspaceForm extends StatefulWidget {
  const WorkspaceForm({
    required this.title,
    required this.fields,
    required this.submit,
    this.button = 'Save',
    this.initial = const {},
    this.choices = const {},
    this.currencyFields = const {},
    this.messageFields = const {},
    this.validators = const {},
    this.errorCardTitle,
    this.refreshErrorAction,
    super.key,
  });

  final String title;
  final List<String> fields;
  final String button;
  final Map<String, String> initial;
  final Map<String, List<String>> choices;
  final Set<String> currencyFields;
  final Set<String> messageFields;
  final Map<String, FormFieldValidator<String>> validators;
  final String? errorCardTitle;
  final String? refreshErrorAction;
  final Future<void> Function(Map<String, String>) submit;

  @override
  State<WorkspaceForm> createState() => _WorkspaceFormState();
}

class _WorkspaceFormState extends State<WorkspaceForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _controllers = {
    for (final key in widget.fields)
      key: TextEditingController(text: widget.initial[key]),
  };
  bool _busy = false;
  EcosystemFailure? _error;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy ||
        _error?.requiresRefresh == true ||
        !_form.currentState!.validate()) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.submit({
        for (final entry in _controllers.entries)
          entry.key: entry.value.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } on EcosystemFailure catch (error) {
      if (mounted) setState(() => _error = error);
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = EcosystemFailure(error.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Form(
      key: _form,
      child: WorkspaceDrawer(
        title: widget.title,
        closeEnabled: !_busy,
        children: [
          for (final entry in _controllers.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: widget.choices.containsKey(entry.key)
                  ? DropdownButtonFormField<String>(
                      initialValue: entry.value.text,
                      decoration: dgeSelectDecoration(
                        context,
                        label: entry.key,
                      ),
                      items: [
                        for (final value in {
                          ...widget.choices[entry.key]!,
                          widget.initial[entry.key] ?? '',
                        })
                          DropdownMenuItem(
                            value: value,
                            child: Text(
                              value.isEmpty
                                  ? 'Select an option'
                                  : workspaceStatus(value),
                            ),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) => entry.value.text = value ?? '',
                    )
                  : DgeInput(
                      label: entry.key,
                      controller: entry.value,
                      enabled: !_busy,
                      currency: widget.currencyFields.contains(entry.key),
                      validator: widget.validators[entry.key],
                      maxLines: widget.messageFields.contains(entry.key)
                          ? 3
                          : 1,
                    ),
            ),
          if (_error case final error?)
            if (widget.errorCardTitle case final title?)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: EcosystemErrorCard(failure: error, fallbackTitle: title),
              )
            else
              Semantics(liveRegion: true, child: Text(error.message)),
          if (_error?.requiresRefresh == true &&
              widget.refreshErrorAction != null)
            FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(widget.refreshErrorAction!),
            )
          else
            FilledButton(
              style: goldLoadingStyle(loading: _busy),
              onPressed: _busy || _error?.requiresRefresh == true
                  ? null
                  : _save,
              child: ButtonLoadingLabel(loading: _busy, label: widget.button),
            ),
        ],
      ),
    ),
  );
}
