import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mizan/features/auth/data/auth_repository.dart';
import 'package:mizan/features/onboarding/presentation/onboarding_screen.dart';
import 'package:mizan/shared/widgets/mizan_brand.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'OnboardingScreen inside MaterialApp.builder + MizanAmbientBackground + Offstage Stack renders full-screen',
    (tester) async {
      SharedPreferences.setMockInitialValues({'mizan_locale': 'ar'});
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var completed = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            builder: (context, child) {
              return MizanAmbientBackground(
                child: SizedBox.expand(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Offstage(
                        offstage: true,
                        child: child ?? const SizedBox.shrink(),
                      ),
                      Positioned.fill(
                        child: OnboardingScreen(
                          isUpdateTour: true,
                          onComplete: () => completed = true,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
            home: const Scaffold(body: Text('Hidden Home')),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify full-screen non-zero render box (regression test for 0x0 loose-Stack collapse)
      final screenSize = tester.getSize(find.byType(OnboardingScreen));
      expect(screenSize.width, 390);
      expect(screenSize.height, 844);

      // Verify Arabic slide 1 content is visible
      expect(find.text('نظام محاسبي حقيقي لكل حساباتك'), findsOneWidget);
      expect(find.text('تخطي'), findsOneWidget);
      expect(find.text('التالي'), findsOneWidget);

      // Test live EN toggle inside Onboarding
      await tester.tap(find.text('EN'));
      await tester.pumpAndSettle();
      expect(find.text('True Double-Entry Personal Accounting'), findsOneWidget);

      // Switch back to AR
      await tester.tap(find.text('عربي'));
      await tester.pumpAndSettle();
      expect(find.text('نظام محاسبي حقيقي لكل حساباتك'), findsOneWidget);

      // Step through all 6 slides to the end
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text('التالي'));
        await tester.pumpAndSettle();
      }

      expect(find.text('ابدأ استخدام ميزان'), findsOneWidget);
      await tester.tap(find.text('ابدأ استخدام ميزان'));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    },
  );
}
