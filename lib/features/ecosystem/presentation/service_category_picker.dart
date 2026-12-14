import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_input.dart';
import '../../../core/widgets/dge_app_bar.dart';
import '../../../core/widgets/dge_bottom_sheet.dart';
import '../domain/ecosystem_repository.dart';
import 'ecosystem_providers.dart';
import 'service_category_icon.dart';

final _categoryWords = RegExp('[a-z0-9]+');
final _categorySuffix = RegExp(r'(ing|ers?|ed|s)$');

bool matchesServiceCategory(ServiceCategory category, String query) {
  final terms = _categoryWords.allMatches(query.toLowerCase());
  final content = '${category.name} ${category.description ?? ''}'
      .toLowerCase();
  final words = _categoryWords
      .allMatches(content)
      .map((match) => match[0]!)
      .toList();
  return terms.isNotEmpty &&
      terms.every((match) {
        final word = match[0]!;
        final stem = word.replaceFirst(_categorySuffix, '');
        final prefix = stem.length >= 3 && word.length >= 5 ? stem : word;
        return words.any((candidate) => candidate.startsWith(prefix));
      });
}

class ServiceCategoryPicker extends StatefulWidget {
  const ServiceCategoryPicker({
    required this.categories,
    required this.selected,
    super.key,
  });

  final List<ServiceCategory> categories;
  final String? selected;

  @override
  State<ServiceCategoryPicker> createState() => _ServiceCategoryPickerState();
}

class _ServiceCategoryPickerState extends State<ServiceCategoryPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final rows = _query.isEmpty
        ? widget.categories
        : widget.categories
              .where((item) => matchesServiceCategory(item, _query))
              .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .78,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DgeInput(
                label: 'Find a category',
                prefixIcon: const Icon(Icons.search),
                textInputAction: TextInputAction.search,
                onChanged: (value) => setState(() => _query = value.trim()),
              ),
            ),
            if (rows.isEmpty)
              const ListTile(title: Text('No matching categories')),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final category = rows[index];
                  return ListTile(
                    leading: ServiceCategoryIcon(category),
                    title: Text(category.name),
                    selected: category.id == widget.selected,
                    onTap: () => Navigator.pop(context, category),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ServiceCategoryField extends ConsumerWidget {
  const ServiceCategoryField({
    required this.onSaved,
    required this.enabled,
    this.initialCategoryId,
    super.key,
  });

  final FormFieldSetter<String> onSaved;
  final bool enabled;
  final String? initialCategoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesProvider);
    return FormField<String>(
      initialValue: initialCategoryId,
      onSaved: onSaved,
      validator: (value) =>
          categories.value?.any((category) => category.id == value) == true
          ? null
          : 'Select a service category.',
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Category *'),
          const SizedBox(height: 6),
          categories.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => TextButton.icon(
              onPressed: () => ref.invalidate(categoriesProvider),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry loading categories'),
            ),
            data: (rows) {
              final visible = rows.take(10).toList();
              final selected = rows
                  .where((row) => row.id == field.value)
                  .firstOrNull;
              if (selected != null && !visible.contains(selected)) {
                visible.insert(0, selected);
              }
              final remaining = rows.length - visible.length;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (rows.isEmpty) const Text('No categories are available.'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final category in visible)
                        ChoiceChip(
                          label: Text(category.name),
                          selected: category.id == field.value,
                          selectedColor: dgeGold,
                          onSelected: !enabled
                              ? null
                              : (selected) => field.didChange(
                                  selected ? category.id : null,
                                ),
                        ),
                    ],
                  ),
                  if (remaining > 0)
                    TextButton.icon(
                      onPressed: !enabled
                          ? null
                          : () async {
                              FocusScope.of(context).unfocus();
                              final category =
                                  await showDgeBottomSheet<ServiceCategory>(
                                    context: context,
                                    builder: (_) => ServiceCategoryPicker(
                                      categories: rows,
                                      selected: field.value,
                                    ),
                                  );
                              if (field.mounted && category != null) {
                                field.didChange(category.id);
                              }
                            },
                      icon: const Icon(Icons.search, size: 18),
                      label: Text(
                        'Search $remaining more '
                        '${remaining == 1 ? 'category' : 'categories'}…',
                      ),
                    ),
                ],
              );
            },
          ),
          if (field.errorText case final error?)
            Semantics(
              liveRegion: true,
              child: Text(error, style: const TextStyle(color: dgeGold)),
            ),
        ],
      ),
    );
  }
}
