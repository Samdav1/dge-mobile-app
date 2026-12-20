import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_input.dart';
import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_drawer_handle.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_error_card.dart';
import 'ecosystem_providers.dart';
import 'listing_image_field.dart';
import 'service_category_picker.dart';

class CreateServiceDrawer extends ConsumerStatefulWidget {
  const CreateServiceDrawer({this.initialCategoryId, super.key});

  final String? initialCategoryId;

  @override
  ConsumerState<CreateServiceDrawer> createState() =>
      _CreateServiceDrawerState();
}

class _CreateServiceDrawerState extends ConsumerState<CreateServiceDrawer> {
  static const _imageTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'gif': 'image/gif',
  };
  static const _types = {
    'physical': 'Physical',
    'online': 'Online',
    'hybrid': 'Hybrid',
  };
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  final _percent = TextEditingController();
  final _keywords = TextEditingController();
  String? _type;
  String? _categoryId;
  bool _discount = false;
  bool _picking = false;
  bool _busy = false;
  EcosystemFailure? _error;
  String? _imageError;
  ({ServiceImage upload, Uint8List preview})? _image;

  @override
  void dispose() {
    for (final field in [_name, _description, _price, _percent, _keywords]) {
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
      final file = await ref.read(listingImagePickerProvider)([
        XTypeGroup(
          label: 'Service images',
          extensions: _imageTypes.keys.toList(),
          mimeTypes: _imageTypes.values.toSet().toList(),
          uniformTypeIdentifiers: const [
            'public.jpeg',
            'public.png',
            'org.webmproject.webp',
            'com.compuserve.gif',
          ],
        ),
      ]);
      if (file == null || !mounted) return;
      final mimeType = _imageTypes[file.name.split('.').last.toLowerCase()];
      if (mimeType == null) {
        setState(() => _imageError = 'Choose a JPG, PNG, WebP, or GIF image.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        if (bytes.isEmpty) {
          _imageError = 'Choose a JPG, PNG, WebP, or GIF image.';
        } else {
          _image = (
            preview: bytes,
            upload: (
              filename: file.name,
              mimeType: mimeType,
              length: bytes.length,
              openRead: file.openRead,
            ),
          );
        }
      });
    } on Exception {
      if (mounted) setState(() => _imageError = 'Could not read that image.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || _picking) return;
    final form = _form.currentState!;
    FocusScope.of(context).unfocus();
    final invalid = form.validateGranularly();
    if (invalid.isNotEmpty) {
      if (_error != null) setState(() => _error = null);
      await Scrollable.ensureVisible(
        invalid.first.context,
        duration: const Duration(milliseconds: 220),
        alignment: .1,
      );
      return;
    }
    form.save();
    final session = ref.read(authControllerProvider).session;
    if (session == null) {
      setState(
        () => _error = const EcosystemFailure(
          'Sign in to create a service.',
          kind: EcosystemFailureKind.signIn,
        ),
      );
      return;
    }
    final keywords = _keywords.text
        .split(',')
        .map((word) => word.trim())
        .where((word) => word.isNotEmpty)
        .join(', ');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(ecosystemRepositoryProvider)
          .saveService(
            session.accessToken,
            (
              name: _name.text.trim(),
              description: _description.text.trim(),
              price: _decimal(_price.text)!,
              type: _type!,
            ),
            categoryId: _categoryId,
            discountPercent: _discount ? _decimal(_percent.text) : null,
            keywords: keywords.isEmpty ? null : keywords,
            image: _image?.upload,
          );
      if (mounted) Navigator.pop(context, true);
    } on EcosystemFailure catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: !_busy,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: FractionallySizedBox(
          heightFactor: .94,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DgeDrawerHandle(
                  label: 'Create service drawer handle',
                  enabled: !_busy,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Create Services',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                        color: dgeGold,
                        tooltip: 'Close',
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _textField(
                            'Service Name *',
                            _name,
                            'Enter service name',
                            minLength: 10,
                            maxLength: 100,
                          ),
                          _textField(
                            'Description *',
                            _description,
                            'Enter description',
                            minLength: 50,
                            maxLength: 1000,
                            lines: 4,
                          ),
                          _textField(
                            'Price *',
                            _price,
                            'Enter price',
                            numeric: true,
                            currency: true,
                            validator: (value) {
                              final price = _decimal(value ?? '');
                              return price == null || price <= 0
                                  ? 'Enter a price greater than zero.'
                                  : null;
                            },
                          ),
                          const Text(
                            'Do you want to create a discount '
                            'for this service?',
                          ),
                          RadioGroup<bool>(
                            groupValue: _discount,
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _discount = value);
                              }
                            },
                            child: Wrap(
                              children: [
                                for (final (value, label) in [
                                  (true, 'Yes'),
                                  (false, 'No'),
                                ])
                                  InkWell(
                                    onTap: _busy
                                        ? null
                                        : () =>
                                              setState(() => _discount = value),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Radio<bool>(
                                          value: value,
                                          enabled: !_busy,
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 12,
                                          ),
                                          child: Text(label),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (_discount)
                            _textField(
                              'Discount Percentage *',
                              _percent,
                              'Enter percentage',
                              numeric: true,
                              validator: (value) {
                                final percent = _decimal(value ?? '');
                                return percent == null ||
                                        percent <= 0 ||
                                        percent > 100
                                    ? 'Use a percentage above 0, up to 100.'
                                    : null;
                              },
                            )
                          else
                            const SizedBox(height: 12),
                          const Text('Service Type *'),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String>(
                            initialValue: _type,
                            isExpanded: true,
                            decoration: dgeSelectDecoration(context),
                            hint: const Text('Select service type'),
                            items: [
                              for (final type in _types.entries)
                                DropdownMenuItem(
                                  value: type.key,
                                  child: Text(type.value),
                                ),
                            ],
                            onChanged: _busy ? null : (value) => _type = value,
                            validator: (value) =>
                                value == null ? 'Select a service type.' : null,
                          ),
                          const SizedBox(height: 20),
                          ServiceCategoryField(
                            initialCategoryId: widget.initialCategoryId,
                            enabled: !_busy,
                            onSaved: (value) => _categoryId = value,
                          ),
                          const SizedBox(height: 20),
                          _textField(
                            'Keywords (comma separated)',
                            _keywords,
                            'e.g. design, logo, branding',
                          ),
                          const Text('Service Image'),
                          const SizedBox(height: 6),
                          _imageField(),
                          const SizedBox(height: 24),
                          if (_error case final error?)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: EcosystemErrorCard(
                                failure: error,
                                fallbackTitle: 'Could not save your service',
                              ),
                            ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: dgeGold,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: _busy ? dgeGold : null,
                              minimumSize: const Size(0, 50),
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onPressed: _busy || _picking ? null : _submit,
                            child: ButtonLoadingLabel(
                              label: 'Create Service',
                              loading: _busy,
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

  Widget _textField(
    String label,
    TextEditingController controller,
    String hint, {
    int lines = 1,
    int? minLength,
    int? maxLength,
    bool numeric = false,
    bool currency = false,
    FormFieldValidator<String>? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: DgeInput(
      label: label,
      hint: hint,
      helperText: minLength == null ? null : 'At least $minLength characters',
      controller: controller,
      enabled: !_busy,
      currency: currency,
      maxLines: lines,
      maxLength: maxLength,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      validator:
          validator ??
          (minLength == null
              ? null
              : (value) {
                  final count = (value ?? '').trim().characters.length;
                  return count < minLength
                      ? 'Enter at least $minLength characters.'
                      : null;
                }),
    ),
  );

  Widget _imageField() {
    final image = _image;
    final enabled = !_busy && !_picking;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListingImageField(
          chooseLabel: 'Upload image',
          previewLabel: 'Selected service image',
          selection: image == null
              ? null
              : (bytes: image.preview, filename: image.upload.filename),
          picking: _picking,
          onPick: enabled ? _pickImage : null,
          onRemove: enabled
              ? () => setState(() {
                  _image = null;
                  _imageError = null;
                })
              : null,
        ),
        if (_imageError case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: const TextStyle(color: dgeGold)),
          ),
      ],
    );
  }

  double? _decimal(String input) {
    final value = double.tryParse(input.trim());
    return value != null && value.isFinite ? value : null;
  }
}
