import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../projects/domain/project_icons.dart';
import '../data/categories_repository.dart';

class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final categoriesAsync = ref.watch(categoriesProvider);

    Future<void> openCreate() async {
      final nameCtrl = TextEditingController();
      final nameArCtrl = TextEditingController();
      CategoryType type = CategoryType.expense;
      final existingCount = categoriesAsync.asData?.value.length ?? 0;
      String selectedColor = kProjectColors[existingCount % kProjectColors.length];

      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(ctx).bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.t('add_category'),
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                SegmentedButton<CategoryType>(
                  segments: [
                    ButtonSegment(value: CategoryType.expense, label: Text(l10n.t('expense'))),
                    ButtonSegment(value: CategoryType.income, label: Text(l10n.t('income'))),
                  ],
                  selected: {type},
                  onSelectionChanged: (s) => setS(() => type = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.isArabic ? 'اسم التصنيف' : 'Category Name (English)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameArCtrl,
                  decoration: InputDecoration(
                    labelText: l10n.isArabic
                        ? 'الاسم بالعربية (اختياري)'
                        : 'Arabic Name (Optional)',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: kProjectColors.map((hex) {
                    final color = AppColors.parseHex(hex);
                    final sel = selectedColor == hex;
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => setS(() => selectedColor = hex),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: sel
                              ? Border.all(
                                  color: Theme.of(ctx).colorScheme.onSurface,
                                  width: 2.5,
                                )
                              : null,
                        ),
                        child: sel ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final user = ref.read(currentUserProvider);
                    if (user == null || nameCtrl.text.trim().isEmpty) return;
                    await ref.read(categoriesRepositoryProvider).createCategory(
                          userId: user.id,
                          name: nameCtrl.text,
                          nameAr: nameArCtrl.text.trim().isEmpty && l10n.isArabic
                              ? nameCtrl.text
                              : nameArCtrl.text,
                          type: type,
                          colorHex: selectedColor,
                        );
                    ref.invalidate(categoriesProvider);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: Text(l10n.t('save')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('categories')),
        actions: [
          IconButton(onPressed: openCreate, icon: const Icon(Icons.add_circle_outline)),
        ],
      ),
      body: categoriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorStateView(
          message: e.toString(),
          onRetry: () => ref.invalidate(categoriesProvider),
        ),
        data: (cats) {
          final incomeCats = cats.where((c) => c.type == CategoryType.income).toList();
          final expenseCats = cats.where((c) => c.type == CategoryType.expense).toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(l10n.t('income'),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ...incomeCats.map((c) => _CategoryTile(category: c, isArabic: l10n.isArabic)),
              const SizedBox(height: 18),
              Text(l10n.t('expense'),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ...expenseCats.map((c) => _CategoryTile(category: c, isArabic: l10n.isArabic)),
            ],
          );
        },
      ),
    );
  }
}

class _CategoryTile extends ConsumerWidget {
  const _CategoryTile({required this.category, required this.isArabic});
  final CategoryModel category;
  final bool isArabic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = AppColors.parseHex(category.colorHex);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MizanCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.label_outline, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                category.localizedName(isArabic),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (!category.isSystem)
              IconButton(
                tooltip: 'Archive',
                icon: const Icon(Icons.archive_outlined, size: 20),
                onPressed: () async {
                  await ref.read(categoriesRepositoryProvider).updateCategory(
                        id: category.id,
                        name: category.name,
                        nameAr: category.nameAr,
                        isArchived: true,
                      );
                  ref.invalidate(categoriesProvider);
                },
              ),
          ],
        ),
      ),
    );
  }
}
