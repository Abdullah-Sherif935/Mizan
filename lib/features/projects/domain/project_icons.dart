import 'package:material_ui/material_ui.dart';

class ProjectIconOption {
  const ProjectIconOption({
    required this.key,
    required this.icon,
    required this.labelEn,
    required this.labelAr,
  });

  final String key;
  final IconData icon;
  final String labelEn;
  final String labelAr;
}

/// 20 curated icons tailored for personal & business projects.
const List<ProjectIconOption> kProjectIcons = [
  ProjectIconOption(
    key: 'architecture',
    icon: Icons.architecture_outlined,
    labelEn: 'General',
    labelAr: 'عام',
  ),
  ProjectIconOption(
    key: 'home_work',
    icon: Icons.home_repair_service_rounded,
    labelEn: 'Home & Finishing',
    labelAr: 'تشطيب وشقة',
  ),
  ProjectIconOption(
    key: 'print',
    icon: Icons.print_rounded,
    labelEn: 'Printers',
    labelAr: 'طابعات',
  ),
  ProjectIconOption(
    key: 'two_wheeler',
    icon: Icons.two_wheeler_rounded,
    labelEn: 'Motorcycle',
    labelAr: 'موتوسيكل',
  ),
  ProjectIconOption(
    key: 'directions_car',
    icon: Icons.directions_car_rounded,
    labelEn: 'Car',
    labelAr: 'سيارة',
  ),
  ProjectIconOption(
    key: 'family',
    icon: Icons.family_restroom_rounded,
    labelEn: 'Family',
    labelAr: 'الأسرة',
  ),
  ProjectIconOption(
    key: 'favorite',
    icon: Icons.favorite_rounded,
    labelEn: 'Wedding',
    labelAr: 'زواج وخطوبة',
  ),
  ProjectIconOption(
    key: 'person',
    icon: Icons.person_rounded,
    labelEn: 'Personal',
    labelAr: 'شخصي',
  ),
  ProjectIconOption(
    key: 'store',
    icon: Icons.storefront_rounded,
    labelEn: 'Shop & Store',
    labelAr: 'متجر ومحل',
  ),
  ProjectIconOption(
    key: 'business',
    icon: Icons.business_center_rounded,
    labelEn: 'Business',
    labelAr: 'عمل وتجارة',
  ),
  ProjectIconOption(
    key: 'laptop',
    icon: Icons.laptop_mac_rounded,
    labelEn: 'Tech & Freelance',
    labelAr: 'برمجة وتقنية',
  ),
  ProjectIconOption(
    key: 'construction',
    icon: Icons.construction_rounded,
    labelEn: 'Construction',
    labelAr: 'بناء وصيانة',
  ),
  ProjectIconOption(
    key: 'school',
    icon: Icons.school_rounded,
    labelEn: 'Education',
    labelAr: 'تعليم وكورسات',
  ),
  ProjectIconOption(
    key: 'flight',
    icon: Icons.flight_takeoff_rounded,
    labelEn: 'Travel',
    labelAr: 'سفر ورحلات',
  ),
  ProjectIconOption(
    key: 'medical',
    icon: Icons.medical_services_rounded,
    labelEn: 'Health',
    labelAr: 'صحة وعلاج',
  ),
  ProjectIconOption(
    key: 'shopping',
    icon: Icons.shopping_bag_rounded,
    labelEn: 'Shopping',
    labelAr: 'تسوق ومشتريات',
  ),
  ProjectIconOption(
    key: 'restaurant',
    icon: Icons.restaurant_rounded,
    labelEn: 'Food & Cafe',
    labelAr: 'مطعم وكافيه',
  ),
  ProjectIconOption(
    key: 'savings',
    icon: Icons.savings_rounded,
    labelEn: 'Investment',
    labelAr: 'استثمار وادخار',
  ),
  ProjectIconOption(
    key: 'fitness',
    icon: Icons.fitness_center_rounded,
    labelEn: 'Sports',
    labelAr: 'رياضة',
  ),
  ProjectIconOption(
    key: 'star',
    icon: Icons.auto_awesome_rounded,
    labelEn: 'Special',
    labelAr: 'مميز',
  ),
];

/// 10 curated premium brand-harmonious project colors.
const List<String> kProjectColors = [
  '#0284C7', // Ocean Blue
  '#0F766E', // Mizan Teal
  '#059669', // Emerald Green
  '#16A34A', // Fresh Green
  '#D97706', // Warm Amber
  '#EA580C', // Vibrant Orange
  '#DC2626', // Crimson Red
  '#E11D48', // Rose Pink
  '#7C3AED', // Royal Purple
  '#475569', // Slate Charcoal
];

IconData projectIconData(String? key) {
  if (key == null || key.isEmpty) return Icons.architecture_outlined;
  for (final opt in kProjectIcons) {
    if (opt.key == key) return opt.icon;
  }
  return Icons.architecture_outlined;
}
