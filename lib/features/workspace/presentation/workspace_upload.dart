import 'package:dio/dio.dart' show DioMediaType;
import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_input.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../data/workspace_api.dart';
import 'workspace_ui.dart';

enum WorkspaceUploadKind { identity, portfolio, vehicle, license, avatar }

enum PortfolioMediaKind { photo, video }

final workspaceUploadPickerProvider =
    Provider<Future<XFile?> Function(List<XTypeGroup>)>(
      (_) =>
          (groups) => openFile(acceptedTypeGroups: groups),
    );

class WorkspaceUpload extends ConsumerStatefulWidget {
  const WorkspaceUpload({
    required this.kind,
    this.recordId,
    this.portfolioMediaKind,
    super.key,
  });

  final WorkspaceUploadKind kind;
  final String? recordId;
  final PortfolioMediaKind? portfolioMediaKind;

  @override
  ConsumerState<WorkspaceUpload> createState() => _WorkspaceUploadState();
}

class _WorkspaceUploadState extends ConsumerState<WorkspaceUpload> {
  static const _documentTypes = {
    'passport': 'Passport',
    'drivers_license': 'Driver’s license',
    'national_id': 'National ID',
    'utility_bill': 'Utility bill',
    'bank_statement': 'Bank statement',
  };
  final _number = TextEditingController();
  String? _type;
  XFile? _file;
  bool _picking = false;
  bool _sending = false;
  bool _uploaded = false;
  int? _progress;
  String? _error;

  bool get _identity => widget.kind == WorkspaceUploadKind.identity;
  bool get _portfolio => widget.kind == WorkspaceUploadKind.portfolio;

  String get _title => switch (widget.kind) {
    WorkspaceUploadKind.identity => 'Submit Identity Document',
    WorkspaceUploadKind.avatar => 'Change Profile Photo',
    WorkspaceUploadKind.portfolio => 'Upload Portfolio Media',
    WorkspaceUploadKind.vehicle => 'Upload Vehicle Photo',
    WorkspaceUploadKind.license => 'Upload Driver’s License',
  };

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    final portfolio = widget.kind == WorkspaceUploadKind.portfolio;
    try {
      final file = await ref.read(workspaceUploadPickerProvider)([
        if (widget.portfolioMediaKind != PortfolioMediaKind.video)
          const XTypeGroup(
            label: 'Images',
            extensions: ['jpg', 'jpeg', 'png'],
            uniformTypeIdentifiers: ['public.jpeg', 'public.png'],
          ),
        if (_identity)
          const XTypeGroup(
            label: 'PDF',
            extensions: ['pdf'],
            uniformTypeIdentifiers: ['com.adobe.pdf'],
          ),
        if (portfolio && widget.portfolioMediaKind != PortfolioMediaKind.photo)
          const XTypeGroup(
            label: 'Video',
            extensions: ['mp4', 'mov'],
            uniformTypeIdentifiers: [
              'public.mpeg-4',
              'com.apple.quicktime-movie',
            ],
          ),
      ]);
      if (mounted && file != null) setState(() => _file = file);
    } on Exception {
      if (mounted) setState(() => _error = 'Could not open the file picker.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    final file = _file;
    final type = _type;
    final number = _number.text.trim();
    if (_sending || _picking) return;
    if (file == null || (_identity && (type == null || number.isEmpty))) {
      setState(
        () => _error = 'Complete the required fields and choose a file.',
      );
      return;
    }
    setState(() {
      _sending = true;
      _progress = null;
      _error = null;
    });
    try {
      if (_identity || widget.kind == WorkspaceUploadKind.license) {
        final confirmed = await workspaceConfirm(
          context,
          'Submit verification file?',
          'The selected file will be sent to DGE for review.',
        );
        if (!mounted || !confirmed) return;
      }
      final length = await file.length();
      final limit = widget.kind == WorkspaceUploadKind.portfolio ? 100 : 20;
      if (length == 0 || length > limit * 1024 * 1024) {
        throw WorkspaceFailure('Choose a file smaller than $limit MB.');
      }
      if (!mounted) return;
      final contentType = switch (file.name.split('.').last.toLowerCase()) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'pdf' => 'application/pdf',
        'mp4' => 'video/mp4',
        'mov' => 'video/quicktime',
        _ => null,
      };
      final portfolioId = widget.recordId;
      if (widget.kind == WorkspaceUploadKind.portfolio && portfolioId == null) {
        throw const WorkspaceFailure(
          'Save your portfolio before adding media.',
        );
      }
      final (path, method) = switch (widget.kind) {
        WorkspaceUploadKind.identity => ('kyc/create_user_kyc', 'POST'),
        WorkspaceUploadKind.portfolio => (
          'portfolio/create_portfolio_media?portfolio_id='
              '${Uri.encodeQueryComponent(portfolioId!)}',
          'POST',
        ),
        WorkspaceUploadKind.avatar => ('profile/update_profile', 'PATCH'),
        WorkspaceUploadKind.vehicle => ('drivers/car-picture', 'PATCH'),
        WorkspaceUploadKind.license => ('drivers/license-picture', 'PATCH'),
      };
      await ref
          .read(workspaceApiProvider)
          .upload(
            path,
            method: method,
            fileField: switch (widget.kind) {
              WorkspaceUploadKind.identity => 'verification_file',
              WorkspaceUploadKind.avatar => 'avatar_file',
              _ => 'file',
            },
            filename: file.name,
            length: length,
            openRead: file.openRead,
            contentType: contentType == null
                ? null
                : DioMediaType.parse(contentType),
            fields: _identity
                ? {'id_type': type!, 'id_value': number}
                : const {},
            onSendProgress: !_portfolio
                ? null
                : (sent, total) {
                    if (!mounted || !_sending || total <= 0) return;
                    final progress = (sent * 100 ~/ total).clamp(0, 100);
                    if (progress != _progress) {
                      setState(() => _progress = progress);
                    }
                  },
          );
      if (!mounted) return;
      if (_portfolio) {
        setState(() => _uploaded = true);
      } else {
        Navigator.pop(context, true);
      }
    } on WorkspaceFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) {
        setState(() => _error = 'Could not read or upload this file.');
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending && !_uploaded,
    child: WorkspaceDrawer(
      title: _title,
      closeEnabled: !_sending && !_uploaded,
      children: _uploaded
          ? [
              const ListTile(
                leading: Icon(Icons.check_circle_outline),
                title: Text('Upload complete'),
                subtitle: Text('Your file was added to your portfolio.'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Done'),
              ),
            ]
          : [
              if (_identity) ...[
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: dgeSelectDecoration(
                    context,
                    label: 'Document type',
                  ),
                  items: [
                    for (final entry in _documentTypes.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: _sending
                      ? null
                      : (value) => setState(() => _type = value),
                ),
                DgeInput(
                  label: 'Document number',
                  controller: _number,
                  enabled: !_sending,
                  autocorrect: false,
                  enableSuggestions: false,
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _sending || _picking ? null : _pick,
                icon: const Icon(Icons.attach_file),
                label: Text(
                  _file == null ? 'Choose File' : 'Replace Selected File',
                ),
              ),
              if (_file case final file?)
                Text(file.name, overflow: TextOverflow.ellipsis),
              if (_portfolio && _sending) ...[
                const SizedBox(height: 12),
                Text(switch (_progress) {
                  null => 'Preparing upload…',
                  100 => 'Finishing upload…',
                  final progress => 'Uploading… $progress%',
                }),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: _progress == null || _progress == 100
                      ? null
                      : _progress! / 100,
                  semanticsLabel: 'Portfolio upload progress',
                ),
                const SizedBox(height: 10),
              ],
              if (_error case final error?)
                Semantics(liveRegion: true, child: Text(error)),
              FilledButton(
                style: goldLoadingStyle(loading: _sending),
                onPressed: _sending || _picking ? null : _submit,
                child: ButtonLoadingLabel(
                  loading: _sending,
                  label: 'Submit File',
                ),
              ),
            ],
    ),
  );
}
