import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_drawer_handle.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../workspace/data/workspace_api.dart';
import '../../workspace/presentation/workspace_ui.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_providers.dart';
import 'job_location_options.dart';
import 'service_category_picker.dart';

class PostJobDrawer extends ConsumerStatefulWidget {
  const PostJobDrawer({super.key});

  @override
  ConsumerState<PostJobDrawer> createState() => _PostJobDrawerState();
}

class _PostJobDrawerState extends ConsumerState<PostJobDrawer> {
  static const _imageTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
  };
  static const int _imageLimit = 2 * 1024 * 1024;
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _region = TextEditingController();
  final _city = TextEditingController();
  final _minimum = TextEditingController();
  final _maximum = TextEditingController();
  String _country = 'Nigeria';
  String _payment = 'platform';
  String? _category;
  String? _imagePath;
  String? _imageName;
  Uint8List? _imageBytes;
  String? _imageError;
  String? _error;
  bool _picking = false;
  bool _posting = false;
  bool _locationEdited = false;
  bool _profileLocation = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLocation());
  }

  Future<void> _loadLocation() async {
    try {
      final profile = await ref
          .read(workspaceApiProvider)
          .readOptional('profile/get_profile');
      if (!mounted || _locationEdited || _posting || profile == null) return;
      final country = field(profile, 'country');
      final region = field(profile, 'state');
      final city = field(profile, 'city');
      if (country == null && region == null && city == null) return;
      setState(() {
        if (country != null) _country = country;
        _region.text = region ?? '';
        _city.text = city ?? '';
        _profileLocation = true;
      });
    } on WorkspaceFailure {
      // The location can be entered manually without a profile.
    }
  }

  @override
  void dispose() {
    for (final field in [
      _title,
      _description,
      _region,
      _city,
      _minimum,
      _maximum,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    setState(() {
      _picking = true;
      _imageError = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'Job cover images',
            extensions: _imageTypes.keys.toList(),
            mimeTypes: _imageTypes.values.toSet().toList(),
            uniformTypeIdentifiers: const [
              'public.jpeg',
              'public.png',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
      if (!mounted || file == null) return;
      final length = await file.length();
      if (!mounted) return;
      if (length <= 0 ||
          length > _imageLimit ||
          !_imageTypes.containsKey(file.name.split('.').last.toLowerCase())) {
        setState(
          () => _imageError = 'Choose a PNG, JPG or WebP image up to 2 MB.',
        );
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > _imageLimit) {
        setState(() => _imageError = 'Choose an image up to 2 MB.');
        return;
      }
      setState(() {
        _imageName = file.name;
        _imageBytes = bytes;
        _imagePath = null;
      });
    } on Exception {
      if (mounted) setState(() => _imageError = 'Could not open that image.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_posting || _picking) return;
    FocusScope.of(context).unfocus();
    final form = _form.currentState!;
    final invalid = form.validateGranularly();
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(
        invalid.first.context,
        duration: const Duration(milliseconds: 200),
      );
      return;
    }
    form.save();
    final session = ref.read(authControllerProvider).session;
    if (session == null) {
      setState(() => _error = 'Sign in to post a job.');
      return;
    }
    setState(() {
      _posting = true;
      _error = null;
    });
    try {
      final repository = ref.read(ecosystemRepositoryProvider);
      final bytes = _imageBytes;
      final filename = _imageName;
      if (_imagePath == null && bytes != null && filename != null) {
        _imagePath = await repository.uploadJobImage(session.accessToken, (
          filename: filename,
          mimeType: _imageTypes[filename.split('.').last.toLowerCase()]!,
          length: bytes.length,
          openRead: () => Stream.value(bytes),
        ));
      }
      if (!mounted) return;
      await repository.postJob(
        session.accessToken,
        (
          title: _title.text.trim(),
          description: _description.text.trim(),
          categoryId: _category!,
          minCents: workspaceCents(_minimum.text)!,
          maxCents: workspaceCents(_maximum.text)!,
        ),
        location: (
          country: _country,
          state: _region.text.trim(),
          city: _city.text.trim(),
        ),
        paymentMethod: _payment,
        imagePath: _imagePath,
      );
      if (mounted) Navigator.pop(context, true);
    } on EcosystemFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_posting,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .94,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                DgeDrawerHandle(
                  label: 'Post a job drawer handle',
                  enabled: !_posting,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Post a Job',
                              style: theme.textTheme.headlineSmall,
                            ),
                            Text(
                              'Request help from service providers',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _posting
                            ? null
                            : () => Navigator.pop(context),
                        tooltip: 'Close',
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                    child: Form(
                      key: _form,
                      child: Column(
                        spacing: 20,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _field(
                            _title,
                            'Job Title *',
                            hint: 'e.g. Need a logo designer',
                            validator: (value) =>
                                _required(value, 'a job title'),
                          ),
                          _field(
                            _description,
                            'Description *',
                            lines: 4,
                            hint: 'Describe the work and what you expect',
                            validator: (value) =>
                                _required(value, 'a description'),
                          ),
                          ServiceCategoryField(
                            enabled: !_posting,
                            onSaved: (value) => _category = value,
                          ),
                          _location(),
                          _budget(),
                          DropdownButtonFormField<String>(
                            decoration: _decoration('Payment Method *'),
                            initialValue: _payment,
                            isExpanded: true,
                            items: const [
                              DropdownMenuItem(
                                value: 'platform',
                                child: Text('Platform Wallet'),
                              ),
                              DropdownMenuItem(
                                value: 'cash',
                                child: Text('Offline (Cash) Payment'),
                              ),
                            ],
                            onChanged: _posting
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() => _payment = value);
                                    }
                                  },
                          ),
                          _cover(),
                          if (_error case final error?)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: dgeGold,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: _posting
                                  ? dgeGold
                                  : null,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _posting || _picking ? null : _submit,
                            child: ButtonLoadingLabel(
                              label: 'Post Job',
                              loading: _posting,
                            ),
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
      ),
    );
  }

  Widget _location() {
    final theme = Theme.of(context);
    final regions = jobRegions[_country];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFF8F7F4),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  color: dgeGold,
                  size: 20,
                ),
                Text('Job Location', style: theme.textTheme.titleSmall),
                if (_profileLocation)
                  Text('From your profile', style: theme.textTheme.bodySmall),
              ],
            ),
            _dropdown(
              label: 'Country *',
              selected: _country,
              values: {...jobCountries, _country},
              onChanged: (value) => setState(() {
                _markLocationEdited();
                _country = value;
                _region.clear();
                _city.clear();
              }),
            ),
            if (regions == null)
              _field(
                _region,
                'State / Region *',
                onChanged: (_) => setState(_markLocationEdited),
                validator: (text) => _required(text, 'a state or region'),
              )
            else
              _dropdown(
                label: 'State / Region *',
                selected: _region.text.isEmpty ? null : _region.text,
                values: {...regions, if (_region.text.isNotEmpty) _region.text},
                onChanged: (value) => setState(() {
                  _markLocationEdited();
                  _region.text = value;
                  _city.clear();
                }),
              ),
            _field(
              _city,
              'City / Town / Locality',
              hint: 'e.g. Ikeja, Lekki, Garki',
              onChanged: (_) => setState(_markLocationEdited),
            ),
          ],
        ),
      ),
    );
  }

  void _markLocationEdited() {
    _locationEdited = true;
    _profileLocation = false;
  }

  Widget _dropdown({
    required String label,
    required String? selected,
    required Set<String> values,
    required ValueChanged<String> onChanged,
  }) => DropdownButtonFormField<String>(
    key: ValueKey((label, _country, selected)),
    initialValue: selected,
    isExpanded: true,
    menuMaxHeight: 330,
    decoration: _decoration(label).copyWith(fillColor: Colors.white),
    items: [
      for (final value in values)
        DropdownMenuItem(
          value: value,
          child: Text(value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: _posting
        ? null
        : (value) {
            if (value != null) onChanged(value);
          },
    validator: (value) => value == null ? 'Select a region.' : null,
  );

  Widget _budget() => Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Budget Range (NGN) *',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      Row(
        spacing: 10,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _field(
              _minimum,
              'Min',
              numeric: true,
              validator: (value) =>
                  workspaceCents(value ?? '') == null ? 'Enter a budget' : null,
            ),
          ),
          Expanded(
            child: _field(
              _maximum,
              'Max',
              numeric: true,
              validator: (value) {
                final maximum = workspaceCents(value ?? '');
                final minimum = workspaceCents(_minimum.text);
                if (maximum == null) return 'Enter a budget';
                return minimum != null && maximum < minimum
                    ? 'Below minimum'
                    : null;
              },
            ),
          ),
        ],
      ),
      Text(
        _payment == 'platform'
            ? 'Your wallet balance must cover the maximum budget.'
            : 'Pay the provider directly. Wallet funds are not required.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );

  Widget _cover() {
    final bytes = _imageBytes;
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cover Image (optional)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (bytes != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              bytes,
              height: 124,
              fit: BoxFit.cover,
              cacheWidth: 720,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        OutlinedButton(
          onPressed: _posting || _picking ? null : _pickImage,
          style: OutlinedButton.styleFrom(
            minimumSize: Size.fromHeight(bytes == null ? 104 : 44),
            side: const BorderSide(color: dgeGold),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (bytes == null) const Icon(Icons.add_photo_alternate_outlined),
              ButtonLoadingLabel(
                label: bytes == null ? 'Choose cover image' : 'Replace image',
                loading: _picking,
                filled: false,
              ),
              if (bytes == null) const Text('PNG, JPG or WebP · 2 MB max'),
            ],
          ),
        ),
        if (bytes != null)
          TextButton(
            onPressed: _posting || _picking
                ? null
                : () => setState(() {
                    _imageBytes = null;
                    _imageName = null;
                    _imagePath = null;
                    _imageError = null;
                  }),
            child: const Text('Remove image'),
          ),
        if (_imageError case final error?)
          Semantics(liveRegion: true, child: Text(error)),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    int lines = 1,
    bool numeric = false,
    FormFieldValidator<String>? validator,
    ValueChanged<String>? onChanged,
  }) => TextFormField(
    controller: controller,
    enabled: !_posting,
    maxLines: lines,
    textCapitalization: numeric
        ? TextCapitalization.none
        : TextCapitalization.sentences,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : lines > 1
        ? TextInputType.multiline
        : TextInputType.text,
    decoration: _decoration(
      label,
      hint: hint,
    ).copyWith(prefixText: numeric ? '₦ ' : null),
    validator: validator,
    onChanged: onChanged,
  );

  InputDecoration _decoration(String label, {String? hint}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF8F7F4),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: dgeGold),
      ),
    );
  }
}

String? _required(String? value, String field) =>
    (value ?? '').trim().isEmpty ? 'Enter $field.' : null;
