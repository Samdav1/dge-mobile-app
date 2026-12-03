import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/dge_app_bar.dart';
import '../domain/ecosystem_repository.dart';

class ServiceCategoryIcon extends StatelessWidget {
  const ServiceCategoryIcon(
    this.category, {
    this.compact = false,
    this.color,
    super.key,
  });

  final ServiceCategory category;
  final bool compact;
  final Color? color;

  static final _emoji = RegExp(
    r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}]',
    unicode: true,
  );
  static final _iconKey = RegExp('[^a-z0-9]');
  static const _icons = <String, IconData>{
    'briefcase': Icons.work_outline,
    'chefhat': Icons.soup_kitchen_outlined,
    'utensils': Icons.restaurant_outlined,
    'cookingpot': Icons.soup_kitchen_outlined,
    'conciergebell': Icons.room_service_outlined,
    'building': Icons.apartment_outlined,
    'building2': Icons.apartment_outlined,
    'lightbulb': Icons.lightbulb_outline,
    'sparkles': Icons.auto_awesome_outlined,
    'brush': Icons.cleaning_services_outlined,
    'broom': Icons.cleaning_services_outlined,
    'wind': Icons.air,
    'fan': Icons.air,
    'truck': Icons.local_shipping_outlined,
    'house': Icons.cottage_outlined,
    'home': Icons.cottage_outlined,
    'wrench': Icons.build_outlined,
    'hammer': Icons.handyman_outlined,
    'droplet': Icons.water_drop_outlined,
    'zap': Icons.bolt_outlined,
    'laptop': Icons.laptop_outlined,
    'scissors': Icons.content_cut,
    'car': Icons.directions_car_outlined,
    'camera': Icons.camera_alt_outlined,
    'graduationcap': Icons.school_outlined,
    'heartpulse': Icons.monitor_heart_outlined,
    'leaf': Icons.eco_outlined,
    'paintbucket': Icons.format_paint_outlined,
    'package': Icons.inventory_2_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final value = category.icon?.trim() ?? '';
    final key = value.toLowerCase().replaceAll(_iconKey, '');
    final inferred =
        inferServiceIcon(category.name) ??
        inferServiceIcon(category.description ?? '');
    final generic =
        const {
          'briefcase',
          'package',
          'box',
          'grid',
          'layoutgrid',
        }.contains(key) ||
        const {'📦', '💼'}.contains(value);
    final named = _icons[key];
    final hasSpecificEmoji =
        value.length <= 24 && _emoji.hasMatch(value) && !generic;
    final icon = generic ? inferred : named ?? inferred;
    final initial = category.name.trim().characters.firstOrNull?.toUpperCase();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground =
        color ?? (compact ? IconTheme.of(context).color : Colors.white);
    final child = hasSpecificEmoji
        ? Text(value, style: TextStyle(fontSize: compact ? 13 : 19))
        : icon != null
        ? Icon(icon, size: compact ? 14 : 20, color: foreground)
        : Text(
            initial ?? '•',
            style: TextStyle(
              color: foreground,
              fontWeight: FontWeight.w800,
              fontSize: compact ? 13 : 17,
            ),
          );
    if (compact) return ExcludeSemantics(child: child);
    return ExcludeSemantics(
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              dgeGold,
              Color.alphaBlend(
                Colors.black.withValues(alpha: dark ? .12 : .08),
                dgeGold,
              ),
            ],
          ),
          border: Border.all(color: dgeGold.withValues(alpha: .20)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      ),
    );
  }
}

IconData? inferServiceIcon(String text) {
  final name = text.toLowerCase();
  for (final (pattern, icon) in _serviceIcons) {
    if (pattern.hasMatch(name)) return icon;
  }
  return null;
}

final _serviceIcons = <(RegExp, IconData)>[
  (RegExp(r'\b3d print\w*\b'), Icons.print_outlined),
  (RegExp(r'\b(3d model\w*|cad|3d render\w*)\b'), Icons.view_in_ar_outlined),
  (RegExp(r'\b(animation|animator\w*|motion graphics)\b'), Icons.animation),

  (RegExp(r'\b(chandelier|lighting|light fixture)\b'), Icons.lightbulb_outline),
  (RegExp(r'\b(carpet|rug|upholstery)\b'), Icons.texture),
  (
    RegExp(r'\b(hvac|air duct|air conditioning|ventilation|cooling)\b'),
    Icons.air,
  ),
  (RegExp(r'\b(plumb\w*|water damage|drain\w*)\b'), Icons.plumbing_outlined),
  (RegExp(r'\b(electric\w*|solar|wiring)\b'), Icons.bolt_outlined),
  (
    RegExp(
      r'\b(chef\w*|cooking|catering|caterer\w*|dining|banquet|baker\w*)\b',
    ),
    Icons.restaurant_outlined,
  ),
  (
    RegExp(r'\b(sanitation|disinfect\w*|janitor\w*|deep clean\w*)\b'),
    Icons.sanitizer_outlined,
  ),
  (RegExp(r'\b(office|commercial) clean\w*\b'), Icons.apartment_outlined),
  (RegExp(r'\b(estate|housekeep\w*|residential)\b'), Icons.cottage_outlined),
  (
    RegExp(r'\b(move\w*|courier\w*|delivery|transport\w*|logistics|packing)\b'),
    Icons.local_shipping_outlined,
  ),
  (RegExp(r'\b(clean\w*|laundry|wash\w*)\b'), Icons.cleaning_services_outlined),
  (RegExp(r'\b(garden\w*|landscap\w*|lawn|tree\w*)\b'), Icons.eco_outlined),
  (RegExp(r'\b(paint\w*|decorat\w*)\b'), Icons.format_paint_outlined),
  (RegExp(r'\b(carpent\w*|construct\w*|masonry)\b'), Icons.handyman_outlined),
  (
    RegExp(r'\b(maintenance|repair\w*|handyman|mechanic\w*)\b'),
    Icons.build_outlined,
  ),
  (RegExp(r'\b(photo\w*|video\w*|film\w*)\b'), Icons.camera_alt_outlined),
  (
    RegExp(r'\b(software|tech\w*|web|app|computer\w*|develop\w*)\b'),
    Icons.laptop_outlined,
  ),
  (RegExp(r'\b(barber\w*|salon|hair|beauty|stylist\w*)\b'), Icons.content_cut),
  (
    RegExp(r'\b(health|fitness|wellness|medical|nurs\w*)\b'),
    Icons.monitor_heart_outlined,
  ),
  (
    RegExp(r'\b(tutor\w*|teach\w*|training|educat\w*)\b'),
    Icons.school_outlined,
  ),
  (RegExp(r'\b(security|guard\w*|locksmith\w*)\b'), Icons.shield_outlined),
  (RegExp(r'\b(legal|lawyer\w*|law|solicitor\w*)\b'), Icons.gavel_outlined),
  (
    RegExp(r'\b(account\w*|finance|tax|bookkeep\w*)\b'),
    Icons.calculate_outlined,
  ),
  (RegExp(r'\b(consult\w*|business|admin\w*)\b'), Icons.work_outline),
];
