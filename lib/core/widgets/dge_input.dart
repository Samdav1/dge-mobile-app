import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const dgeInputSurface = Color(0xFFF8F7F4);
const dgeInputBorder = Color(0xFFE8E4DC);
const dgeInputGold = Color(0xFFB88A1E);
const dgeInputError = Color(0xFFDC2626);
const _radius = BorderRadius.all(Radius.circular(14));

class DgeInput extends StatefulWidget {
  const DgeInput({
    required this.label,
    this.hint,
    this.helperText,
    this.controller,
    this.focusNode,
    this.prefixIcon,
    this.suffixIcon,
    this.currency = false,
    this.enabled = true,
    this.autofocus = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.autofillHints,
    this.onChanged,
    this.onSubmitted,
    this.validator,
    this.errorText,
    super.key,
  });

  final String label;
  final String? hint;
  final String? helperText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool currency;
  final bool enabled;
  final bool autofocus;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final int maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FormFieldValidator<String>? validator;
  final String? errorText;

  @override
  State<DgeInput> createState() => _DgeInputState();
}

class _DgeInputState extends State<DgeInput> {
  final _localFocus = FocusNode();
  TextEditingController? _localController;

  TextEditingController get _controller =>
      widget.controller ?? (_localController ??= TextEditingController());

  @override
  void didUpdateWidget(covariant DgeInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == null && oldWidget.controller != null) {
      _localController ??= TextEditingController();
      _localController!.value = oldWidget.controller!.value;
    }
  }

  @override
  void dispose() {
    _localFocus.dispose();
    _localController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final validator = widget.validator;
    if (validator == null) return _input(context, widget.errorText);
    return FormField<String>(
      enabled: widget.enabled,
      validator: (_) => validator(_controller.text),
      builder: (field) => _input(
        context,
        widget.errorText ?? field.errorText,
        onEdited: field.didChange,
      ),
    );
  }

  Widget _input(
    BuildContext context,
    String? error, {
    ValueChanged<String>? onEdited,
  }) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final focus = widget.focusNode ?? _localFocus;
    final hasError = error != null;
    final disabled = !widget.enabled;
    final showCounter = widget.maxLines > 1;
    final stroke = dark ? const Color(0xFF42403A) : dgeInputBorder;
    final textColor = dark ? Colors.white : Colors.black;
    final muted = dark ? const Color(0xFFC4C8D0) : const Color(0xFF4B5563);
    final errorInk = dark ? const Color(0xFFFCA5A5) : dgeInputError;
    final ink = theme.textTheme.bodyMedium?.copyWith(
      color: textColor,
      fontFeatures: widget.currency
          ? const [FontFeature.tabularFigures()]
          : null,
    );
    final field = TextField(
      controller: _controller,
      focusNode: focus,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      obscureText: widget.obscureText,
      autocorrect: widget.autocorrect,
      enableSuggestions: widget.enableSuggestions,
      cursorColor: hasError ? errorInk : dgeInputGold,
      maxLines: widget.maxLines,
      maxLength: widget.maxLength,
      keyboardType:
          widget.keyboardType ??
          (widget.currency
              ? const TextInputType.numberWithOptions(decimal: true)
              : widget.maxLines > 1
              ? TextInputType.multiline
              : null),
      textInputAction: widget.textInputAction,
      textCapitalization: widget.textCapitalization,
      inputFormatters: widget.inputFormatters,
      autofillHints: widget.autofillHints,
      style: ink,
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: theme.textTheme.bodyMedium?.copyWith(color: muted),
        isDense: true,
        counterText: '',
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        prefixIcon: widget.currency
            ? _CurrencyPrefix(ink, stroke)
            : widget.prefixIcon,
        suffixIcon: disabled
            ? const Icon(Icons.lock_outline, size: 17)
            : widget.suffixIcon,
      ),
      onChanged: (value) {
        onEdited?.call(value);
        widget.onChanged?.call(value);
      },
      onSubmitted: widget.onSubmitted,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(
            widget.label,
            style: TextStyle(
              color: muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 6),
        ListenableBuilder(
          listenable: focus,
          child: Opacity(
            opacity: disabled ? .55 : 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(label: widget.label, child: field),
                if (showCounter)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 14,
                      end: 14,
                      bottom: 8,
                    ),
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _controller,
                      builder: (context, value, _) {
                        final count = value.text.characters.length;
                        final max = widget.maxLength;
                        return Text(
                          max == null ? '$count characters' : '$count / $max',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          builder: (context, child) {
            final focused = !disabled && focus.hasFocus;
            final color = switch ((disabled, hasError, focused)) {
              (true, _, _) =>
                (dark ? const Color(0xFF292722) : const Color(0xFFF3F1EC))
                    .withValues(alpha: .60),
              (_, true, _) =>
                dark ? const Color(0xFF351C1E) : const Color(0xFFFEF2F2),
              (_, _, true) => dark ? const Color(0xFF252422) : Colors.white,
              _ => dark ? const Color(0xFF1A1917) : dgeInputSurface,
            };
            return AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              constraints: const BoxConstraints(minHeight: 52),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                borderRadius: _radius,
                border: Border.all(
                  color: disabled
                      ? stroke
                      : hasError
                      ? dgeInputError
                      : focused
                      ? dgeInputGold
                      : stroke,
                  width: focused ? 1.5 : 1,
                ),
                boxShadow: [
                  if (focused && !hasError)
                    const BoxShadow(color: Color(0x1FB88A1E), spreadRadius: 4),
                ],
              ),
              child: child,
            );
          },
        ),
        if (error ?? widget.helperText case final detail?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: hasError,
              child: Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: hasError ? errorInk : muted,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CurrencyPrefix extends StatelessWidget {
  const _CurrencyPrefix(this.style, this.stroke);

  final TextStyle? style;
  final Color stroke;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 12, end: 10),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Text('₦', style: style?.copyWith(fontWeight: FontWeight.w700)),
        SizedBox(width: 1, height: 22, child: ColoredBox(color: stroke)),
      ],
    ),
  );
}

InputDecoration dgeSelectDecoration(
  BuildContext context, {
  String? label,
  String? hint,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  const border = OutlineInputBorder(borderRadius: _radius);
  final resting = border.copyWith(
    borderSide: BorderSide(
      color: dark ? const Color(0xFF42403A) : dgeInputBorder,
    ),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: dark ? const Color(0xFF1A1917) : dgeInputSurface,
    constraints: const BoxConstraints(minHeight: 52),
    border: resting,
    enabledBorder: resting,
    disabledBorder: resting,
    focusedBorder: border.copyWith(
      borderSide: const BorderSide(color: dgeInputGold, width: 1.5),
    ),
    errorBorder: border.copyWith(
      borderSide: const BorderSide(color: dgeInputError),
    ),
    focusedErrorBorder: border.copyWith(
      borderSide: const BorderSide(color: dgeInputError, width: 1.5),
    ),
  );
}
