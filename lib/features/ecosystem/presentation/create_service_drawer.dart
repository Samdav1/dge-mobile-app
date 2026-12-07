import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/button_loading_label.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_drawer_handle.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_providers.dart';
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
  String? _error;
  String? _imageError;
  ServiceImage? _image;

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
      final file = await openFile(
        acceptedTypeGroups: [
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
        ],
      );
      if (file == null || !mounted) return;
      final mimeType = _imageTypes[file.name.split('.').last.toLowerCase()];
      final length = await file.length();
      if (!mounted) return;
      setState(() {
        if (mimeType == null || length == 0) {
          _imageError = 'Choose a JPG, PNG, WebP, or GIF image.';
        } else {
          _image = (
            filename: file.name,
            mimeType: mimeType,
            length: length,
            openRead: file.openRead,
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
      setState(() => _error = 'Sign in to create a service.');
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
            image: _image,
          );
      if (mounted) Navigator.pop(context, true);
    } on EcosystemFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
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
                            decoration: _decoration(''),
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
                              child: _errorText(error),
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
    FormFieldValidator<String>? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            if (minLength != null && maxLength != null)
              ValueListenableBuilder(
                valueListenable: controller,
                builder: (context, value, _) {
                  final count = value.text.trim().characters.length;
                  return Text(
                    '$count/$maxLength (min $minLength)',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: dgeGold),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          label: label,
          child: TextFormField(
            controller: controller,
            enabled: !_busy,
            cursorErrorColor: dgeGold,
            maxLines: lines,
            maxLength: maxLength,
            keyboardType: numeric
                ? const TextInputType.numberWithOptions(decimal: true)
                : lines > 1
                ? TextInputType.multiline
                : TextInputType.text,
            decoration: _decoration(hint).copyWith(counterText: ''),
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
        ),
      ],
    ),
  );

  Widget _imageField() {
    final image = _image;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CustomPaint(
          foregroundPainter: const _ImageUploadBorder(),
          child: TextButton(
            onPressed: _busy || _picking ? null : _pickImage,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
              minimumSize: const Size(0, 126),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  backgroundColor: dgeGold.withValues(alpha: .12),
                  foregroundColor: dgeGold,
                  child: const Icon(Icons.file_upload_outlined),
                ),
                const SizedBox(height: 8),
                ButtonLoadingLabel(
                  label: image == null ? 'Upload image' : 'Replace image',
                  loading: _picking,
                  filled: false,
                ),
                if (image != null)
                  Text(
                    image.filename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
        if (image != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _busy || _picking
                  ? null
                  : () => setState(() {
                      _image = null;
                      _imageError = null;
                    }),
              child: const Text('Remove image'),
            ),
          ),
        if (_imageError case final error?) _errorText(error),
      ],
    );
  }

  Widget _errorText(String text) => Semantics(
    liveRegion: true,
    child: Text(text, style: const TextStyle(color: dgeGold)),
  );

  InputDecoration _decoration(String hint) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE0E2E7)),
    );
    final goldBorder = border.copyWith(
      borderSide: const BorderSide(color: dgeGold),
    );
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF8F7F4),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: border,
      enabledBorder: border,
      focusedBorder: goldBorder,
      errorBorder: goldBorder,
      focusedErrorBorder: goldBorder,
      errorStyle: const TextStyle(color: dgeGold),
    );
  }

  double? _decimal(String input) {
    final value = double.tryParse(input.trim());
    return value != null && value.isFinite ? value : null;
  }
}

class _ImageUploadBorder extends CustomPainter {
  const _ImageUploadBorder();

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(12),
        ),
      );
    final paint = Paint()
      ..color = dgeGold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in outline.computeMetrics()) {
      for (var distance = 0.0; distance < metric.length; distance += 9) {
        canvas.drawPath(
          metric.extractPath(distance, math.min(distance + 5, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ImageUploadBorder oldDelegate) => false;
}
