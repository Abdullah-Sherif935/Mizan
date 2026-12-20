import 'dart:async';
import 'dart:io' show Platform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../features/budgets/data/budgets_repository.dart';
import '../../features/circles/data/circles_repository.dart';
import '../../features/debts/data/debts_repository.dart';
import '../../features/projects/data/projects_repository.dart';
import '../../features/recurring/data/recurring_repository.dart';
import '../../features/settings/presentation/preferences_controller.dart';
import '../config/supabase_client.dart';

/// Top-level background handler required by Firebase Cloud Messaging (Android/iOS).
/// Runs in an isolated engine when a data/push notification arrives while app is backgrounded/terminated.
@pragma('vm:entry-point')
Future<void> mizanFirebaseBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {}
}

/// Unified local scheduled notifications + Firebase Cloud Messaging (FCM) push service.
///
/// - 100% Free: Local scheduled notifications run offline via Android AlarmManager/BootReceiver;
///   Remote Push uses Firebase Cloud Messaging (free Spark tier).
/// - Multi-platform safe: gracefully no-ops native APIs when running on Flutter Web or tests.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const _chDailyId = 'mizan_daily_reminders';
  static const _chDebtId = 'mizan_debt_reminders';
  static const _chRecurringId = 'mizan_recurring_reminders';
  static const _chBudgetId = 'mizan_budget_alerts';
  static const _chCircleId = 'mizan_circle_reminders';
  static const _chPushId = 'mizan_push_channel';

  static const int _dailyReminderId = 1001;
  static const int _debtBaseId = 2000;
  static const int _debtInstallmentBaseId = 2500;
  static const int _recurringBaseId = 3000;
  static const int _budgetBaseId = 4000;
  static const int _projectBudgetBaseId = 4500;
  static const int _circleBaseId = 5000;
  static const int _testNotificationId = 9001;

  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  StreamSubscription<String>? _tokenRefreshSub;
  bool _initialized = false;
  bool _firebaseReady = false;
  String? _currentFcmToken;
  final Set<String> _notifiedBudgetKeys = {};

  bool get isFirebaseReady => _firebaseReady;
  String? get currentFcmToken => _currentFcmToken;
  bool get isMobileNative => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      tz_data.initializeTimeZones();
      _configureLocalTimezone();
    } catch (_) {}

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
        macOS: darwinInit,
      );
      await _local.initialize(settings: initSettings);
      await _createAndroidChannels();
    } catch (_) {
      // Safe fallback in headless test environments
    }

    if (isMobileNative) {
      await _initFirebaseMessaging();
    }
  }

  void _configureLocalTimezone() {
    final offset = DateTime.now().timeZoneOffset;
    // Prefer Egypt/Cairo when matching UTC+2/+3, else find first matching timezone offset
    try {
      final cairo = tz.getLocation('Africa/Cairo');
      if (tz.TZDateTime.now(cairo).timeZoneOffset == offset) {
        tz.setLocalLocation(cairo);
        return;
      }
    } catch (_) {}

    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (tz.TZDateTime.now(loc).timeZoneOffset == offset) {
        tz.setLocalLocation(loc);
        return;
      }
    }
  }

  Future<void> _createAndroidChannels() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final androidPlugin =
        _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;

    const channels = [
      AndroidNotificationChannel(
        _chDailyId,
        'Daily Expense Reminders',
        description: 'Daily reminder to log your income and expenses in Mizan.',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _chDebtId,
        'Debt Due Reminders',
        description: 'Reminders before and on personal debt due dates.',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _chRecurringId,
        'Recurring Bills & Income',
        description: 'Reminders when recurring bills, rent, or salary are due.',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _chBudgetId,
        'Budget Limit Alerts',
        description: 'Alerts when spending approaches or exceeds a monthly budget.',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _chCircleId,
        'Savings Circle Reminders',
        description: 'Monthly payment and payout turn reminders for your savings circles (Gam’eya).',
        importance: Importance.high,
      ),
      AndroidNotificationChannel(
        _chPushId,
        'Mizan Updates & Push Alerts',
        description: 'Important announcements and real-time push notifications from Mizan.',
        importance: Importance.high,
      ),
    ];

    for (final ch in channels) {
      await androidPlugin.createNotificationChannel(ch);
    }
  }

  Future<void> _initFirebaseMessaging() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      FirebaseMessaging.onBackgroundMessage(mizanFirebaseBackgroundHandler);

      // Display foreground FCM messages cleanly in the system notification shade
      FirebaseMessaging.onMessage.listen((RemoteMessage msg) async {
        final notif = msg.notification;
        final title = notif?.title ?? (msg.data['title'] as String?) ?? 'Mizan';
        final body = notif?.body ?? (msg.data['body'] as String?) ?? '';
        if (body.isEmpty && notif == null) return;
        await _local.show(
          id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
          title: title,
          body: body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              _chPushId,
              'Mizan Updates & Push Alerts',
              importance: Importance.high,
              priority: Priority.high,
              icon: '@mipmap/ic_launcher',
            ),
            iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
          ),
        );
      });

      _firebaseReady = true;
    } catch (_) {
      // Firebase config (google-services.json) not present in this build; local notifications still work 100%.
      _firebaseReady = false;
    }
  }

  /// Requests Android 13+ / iOS runtime notification permissions.
  Future<bool> requestPermissions() async {
    await initialize();
    if (kIsWeb) return true;
    var granted = true;

    try {
      if (Platform.isAndroid) {
        final androidPlugin =
            _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        final res = await androidPlugin?.requestNotificationsPermission();
        if (res != null) granted = res;
      } else if (Platform.isIOS) {
        final iosPlugin =
            _local.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        final res = await iosPlugin?.requestPermissions(alert: true, badge: true, sound: true);
        if (res != null) granted = res;
      }

      if (_firebaseReady) {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        granted = granted &&
            (settings.authorizationStatus == AuthorizationStatus.authorized ||
                settings.authorizationStatus == AuthorizationStatus.provisional);
      }
    } catch (_) {}

    return granted;
  }

  /// Registers the device's FCM token in Supabase (`user_device_tokens`) & subscribes to broadcast topics.
  Future<void> syncFcmRegistration({
    required SupabaseClient client,
    required String userId,
    required String localeCode,
    required bool enabled,
  }) async {
    await initialize();
    if (!_firebaseReady || !isMobileNative) return;

    try {
      final messaging = FirebaseMessaging.instance;
      if (!enabled) {
        await messaging.unsubscribeFromTopic('mizan_all');
        await messaging.unsubscribeFromTopic('mizan_ar');
        await messaging.unsubscribeFromTopic('mizan_en');
        return;
      }

      await messaging.subscribeToTopic('mizan_all');
      if (localeCode == 'ar') {
        await messaging.subscribeToTopic('mizan_ar');
        await messaging.unsubscribeFromTopic('mizan_en');
      } else {
        await messaging.subscribeToTopic('mizan_en');
        await messaging.unsubscribeFromTopic('mizan_ar');
      }

      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _currentFcmToken = token;
        await client.from('user_device_tokens').upsert(
          {
            'user_id': userId,
            'fcm_token': token,
            'platform': Platform.isAndroid ? 'android' : 'ios',
            'locale': localeCode,
          },
          onConflict: 'user_id,fcm_token',
        );
      }

      await _tokenRefreshSub?.cancel();
      // ignore: deprecated_member_use
      _tokenRefreshSub = messaging.onTokenRefresh.listen((newToken) async {
        _currentFcmToken = newToken;
        try {
          await client.from('user_device_tokens').upsert(
            {
              'user_id': userId,
              'fcm_token': newToken,
              'platform': Platform.isAndroid ? 'android' : 'ios',
              'locale': localeCode,
            },
            onConflict: 'user_id,fcm_token',
          );
        } catch (_) {}
      });
    } catch (_) {}
  }

  /// Removes this device's FCM token from Supabase when signing out.
  Future<void> unregisterOnSignOut(SupabaseClient client) async {
    if (_currentFcmToken == null) return;
    try {
      await client.from('user_device_tokens').delete().eq('fcm_token', _currentFcmToken!);
    } catch (_) {}
    _currentFcmToken = null;
  }

  /// Cancels old scheduled notifications and schedules fresh Daily, Debt (due dates + custom
  /// installment date/time reminders), and Recurring background reminders.
  Future<void> rescheduleAll({
    required UserPreferences prefs,
    List<DebtRecord> debts = const [],
    List<DebtReminderRecord> debtReminders = const [],
    List<RecurringRule> recurringRules = const [],
    List<SavingsCircleSummary> circles = const [],
  }) async {
    await initialize();
    if (!isMobileNative) return;

    try {
      await _local.cancelAll();
      if (!prefs.notificationsEnabled) return;

      final isAr = prefs.localeCode == 'ar';

      // 1. Daily Expense Reminder
      if (prefs.dailyReminderEnabled) {
        final now = tz.TZDateTime.now(tz.local);
        var scheduled = tz.TZDateTime(
          tz.local,
          now.year,
          now.month,
          now.day,
          prefs.dailyReminderHour,
          prefs.dailyReminderMinute,
        );
        if (scheduled.isBefore(now)) {
          scheduled = scheduled.add(const Duration(days: 1));
        }

        await _local.zonedSchedule(
          id: _dailyReminderId,
          title: isAr ? 'تذكير ميزان اليومي' : 'Mizan Daily Reminder',
          body: isAr
              ? 'لا تنسَ تسجيل مصروفاتك ومعاملاتك اليوم للحفاظ على دقة حساباتك.'
              : 'Remember to log today’s expenses and income to keep your balances accurate.',
          scheduledDate: scheduled,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              _chDailyId,
              'Daily Expense Reminders',
              importance: Importance.high,
              priority: Priority.high,
              icon: '@mipmap/ic_launcher',
            ),
            iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
        );
      }

      // 2. Debt Due Date Reminders (1 day before + on due date at 9:00 AM)
      if (prefs.debtRemindersEnabled) {
        final now = tz.TZDateTime.now(tz.local);
        int idx = 0;
        for (final d in debts) {
          if (idx >= 40) break;
          if (d.dueDate == null ||
              d.status == DebtStatus.settled ||
              d.status == DebtStatus.cancelled) {
            continue;
          }
          final due = d.dueDate!.toLocal();
          final dayBefore = tz.TZDateTime(tz.local, due.year, due.month, due.day, 9, 0)
              .subtract(const Duration(days: 1));
          final onDay = tz.TZDateTime(tz.local, due.year, due.month, due.day, 9, 0);

          if (dayBefore.isAfter(now)) {
            await _local.zonedSchedule(
              id: _debtBaseId + (idx * 2),
              title: isAr ? 'تذكير موعد دين غداً' : 'Debt Due Tomorrow',
              body: isAr
                  ? '${d.counterpartyName}: متبقي ${d.remainingAmount.format()}'
                  : '${d.counterpartyName}: ${d.remainingAmount.format()} remaining',
              scheduledDate: dayBefore,
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails(
                  _chDebtId,
                  'Debt Due Reminders',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
                iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
              ),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            );
          }

          if (onDay.isAfter(now)) {
            await _local.zonedSchedule(
              id: _debtBaseId + (idx * 2) + 1,
              title: isAr ? 'موعد استحقاق دين اليوم' : 'Debt Due Today',
              body: isAr
                  ? '${d.counterpartyName}: المتبقي ${d.remainingAmount.format()}'
                  : '${d.counterpartyName}: ${d.remainingAmount.format()} is due today',
              scheduledDate: onDay,
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails(
                  _chDebtId,
                  'Debt Due Reminders',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
                iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
              ),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            );
          }
          idx++;
        }

        // 2b. Custom Debt Installment Reminders (exact user-chosen date, time & planned amount)
        final debtById = {for (final d in debts) d.id: d};
        int instIdx = 0;
        for (final rem in debtReminders) {
          if (instIdx >= 60) break;
          if (rem.isCompleted) continue;
          final debt = debtById[rem.debtId];
          if (debt != null &&
              (debt.status == DebtStatus.settled || debt.status == DebtStatus.cancelled)) {
            continue;
          }
          final localTime = rem.remindAt.toLocal();
          final scheduled = tz.TZDateTime(
            tz.local,
            localTime.year,
            localTime.month,
            localTime.day,
            localTime.hour,
            localTime.minute,
          );
          if (!scheduled.isAfter(now)) continue;

          final person = debt?.counterpartyName ?? (isAr ? 'دين' : 'Debt');
          final noteSuffix =
              (rem.note != null && rem.note!.trim().isNotEmpty) ? ' (${rem.note!.trim()})' : '';
          await _local.zonedSchedule(
            id: _debtInstallmentBaseId + instIdx,
            title: isAr ? 'موعد سداد دين: $person' : 'Debt Repayment Reminder: $person',
            body: isAr
                ? 'المبلغ المحدد: ${rem.plannedAmount.format()}$noteSuffix'
                : 'Planned amount: ${rem.plannedAmount.format()}$noteSuffix',
            scheduledDate: scheduled,
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                _chDebtId,
                'Debt Due Reminders',
                importance: Importance.high,
                priority: Priority.high,
                icon: '@mipmap/ic_launcher',
              ),
              iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          );
          instIdx++;
        }
      }

      // 3. Recurring Transaction Reminders (on nextRunDate at 9:00 AM)
      if (prefs.recurringRemindersEnabled) {
        final now = tz.TZDateTime.now(tz.local);
        int idx = 0;
        for (final r in recurringRules) {
          if (idx >= 40) break;
          if (!r.isActive) continue;
          final next = r.nextRunDate.toLocal();
          final runAt = tz.TZDateTime(tz.local, next.year, next.month, next.day, 9, 0);
          if (runAt.isAfter(now)) {
            await _local.zonedSchedule(
              id: _recurringBaseId + idx,
              title: isAr ? 'معاملة متكررة مستحقة اليوم' : 'Recurring Transaction Due',
              body: isAr
                  ? '${r.title} (${r.amount.format()})'
                  : '${r.title} (${r.amount.format()}) is scheduled today.',
              scheduledDate: runAt,
              notificationDetails: const NotificationDetails(
                android: AndroidNotificationDetails(
                  _chRecurringId,
                  'Recurring Bills & Income',
                  importance: Importance.high,
                  priority: Priority.high,
                  icon: '@mipmap/ic_launcher',
                ),
                iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
              ),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            );
          }
          idx++;
        }
      }

      // 4. Savings Circles (Gam'eya) Monthly Payment Day & Payout Turn Reminders
      if (prefs.debtRemindersEnabled || prefs.recurringRemindersEnabled) {
        final now = tz.TZDateTime.now(tz.local);
        int cSlot = 0;
        for (final circle in circles) {
          if (cSlot >= 25) break;
          if (circle.status != SavingsCircleStatus.active) continue;

          final nextDue = circle.nextDueDate;
          final nextMonth = circle.nextUnpaidMonth;
          if (nextDue != null) {
            final onDay = tz.TZDateTime(tz.local, nextDue.year, nextDue.month, nextDue.day, 9, 0);
            if (circle.reminderDaysBefore > 0) {
              final beforeDay = onDay.subtract(Duration(days: circle.reminderDaysBefore));
              if (beforeDay.isAfter(now)) {
                await _local.zonedSchedule(
                  id: _circleBaseId + (cSlot * 4),
                  title: isAr
                      ? 'تذكير قسط جمعية: ${circle.name}'
                      : 'Savings Circle Payment Soon: ${circle.name}',
                  body: isAr
                      ? 'متبقي ${circle.reminderDaysBefore} يوم على سداد قسط شهر $nextMonth (${circle.monthlyAmount.format()})'
                      : '${circle.reminderDaysBefore} day(s) left for Month $nextMonth installment (${circle.monthlyAmount.format()})',
                  scheduledDate: beforeDay,
                  notificationDetails: const NotificationDetails(
                    android: AndroidNotificationDetails(
                      _chCircleId,
                      'Savings Circle Reminders',
                      importance: Importance.high,
                      priority: Priority.high,
                      icon: '@mipmap/ic_launcher',
                    ),
                    iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
                  ),
                  androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
                );
              }
            }
            if (onDay.isAfter(now)) {
              await _local.zonedSchedule(
                id: _circleBaseId + (cSlot * 4) + 1,
                title: isAr
                    ? 'موعد قسط الجمعية اليوم: ${circle.name}'
                    : 'Circle Installment Due Today: ${circle.name}',
                body: isAr
                    ? 'قسط شهر $nextMonth: ${circle.monthlyAmount.format()} (يوم ${circle.paymentDay} من الشهر)'
                    : 'Month $nextMonth installment: ${circle.monthlyAmount.format()} (Day ${circle.paymentDay})',
                scheduledDate: onDay,
                notificationDetails: const NotificationDetails(
                  android: AndroidNotificationDetails(
                    _chCircleId,
                    'Savings Circle Reminders',
                    importance: Importance.high,
                    priority: Priority.high,
                    icon: '@mipmap/ic_launcher',
                  ),
                  iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
                ),
                androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              );
            }
          }

          // Schedule reminder for the next upcoming unreceived payout turn
          final pendingPayouts = circle.pendingPayouts;
          if (pendingPayouts.isNotEmpty) {
            final nextPayout = pendingPayouts.first;
            final pDate = circle.dueDateForMonth(nextPayout.monthNumber);
            final pSched = tz.TZDateTime(tz.local, pDate.year, pDate.month, pDate.day, 10, 0);
            if (pSched.isAfter(now)) {
              await _local.zonedSchedule(
                id: _circleBaseId + (cSlot * 4) + 2,
                title: isAr
                    ? 'موعد قبض دور الجمعية: ${circle.name}'
                    : 'Circle Payout Turn: ${circle.name}',
                body: isAr
                    ? 'دور شهر ${nextPayout.monthNumber}: ${nextPayout.expectedAmount.format()}'
                    : 'Month ${nextPayout.monthNumber} payout: ${nextPayout.expectedAmount.format()}',
                scheduledDate: pSched,
                notificationDetails: const NotificationDetails(
                  android: AndroidNotificationDetails(
                    _chCircleId,
                    'Savings Circle Reminders',
                    importance: Importance.high,
                    priority: Priority.high,
                    icon: '@mipmap/ic_launcher',
                  ),
                  iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
                ),
                androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              );
            }
          }
          cSlot++;
        }
      }
    } catch (_) {}
  }

  /// Checks BOTH active monthly budgets (overall + category) AND active project budgets
  /// after an expense and fires an instant alert if 80% or 100% is crossed.
  Future<void> checkAndNotifyBudgets({
    required UserPreferences prefs,
    required List<BudgetProgressItem> budgets,
    List<ProjectSummary> projects = const [],
  }) async {
    if (!prefs.notificationsEnabled || !prefs.budgetAlertsEnabled || !isMobileNative) return;
    await initialize();
    final isAr = prefs.localeCode == 'ar';
    final today = DateTime.now().toIso8601String().split('T').first;

    int idx = 0;
    for (final b in budgets) {
      if (!b.isOverBudget && !b.isNearLimit) continue;
      final level = b.isOverBudget ? 'over' : 'near';
      final dedupeKey = '${b.budgetId}_${level}_$today';
      if (_notifiedBudgetKeys.contains(dedupeKey)) continue;
      _notifiedBudgetKeys.add(dedupeKey);

      final name = (isAr && b.categoryNameAr != null && b.categoryNameAr!.isNotEmpty)
          ? b.categoryNameAr!
          : (b.categoryName ?? b.name);
      final title = b.isOverBudget
          ? (isAr ? 'تجاوزت الميزانية!' : 'Budget Exceeded!')
          : (isAr ? 'اقتربت من حد الميزانية' : 'Approaching Budget Limit');
      final body = isAr
          ? '$name: وصل الإنفاق إلى ${b.spentAmount.format()} من ${b.budgetAmount.format()} (${b.usagePct.toStringAsFixed(0)}%)'
          : '$name: spent ${b.spentAmount.format()} of ${b.budgetAmount.format()} (${b.usagePct.toStringAsFixed(0)}%)';

      try {
        await _local.show(
          id: _budgetBaseId + (idx++),
          title: title,
          body: body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              _chBudgetId,
              'Budget Limit Alerts',
              importance: Importance.high,
              priority: Priority.high,
              icon: '@mipmap/ic_launcher',
            ),
            iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
          ),
        );
      } catch (_) {}
    }

    // Also alert on Project Budgets (80% / 100%)
    int projIdx = 0;
    for (final p in projects) {
      if (p.status != ProjectStatus.active || p.budgetAmount == null) continue;
      final ratio = p.budgetUsageRatio;
      if (ratio == null || ratio < 0.8) continue;
      final isOver = p.isOverBudget || ratio >= 1.0;
      final level = isOver ? 'over' : 'near';
      final dedupeKey = 'proj_${p.id}_${level}_$today';
      if (_notifiedBudgetKeys.contains(dedupeKey)) continue;
      _notifiedBudgetKeys.add(dedupeKey);

      final pct = (ratio * 100).toStringAsFixed(0);
      final title = isOver
          ? (isAr ? 'تجاوزت ميزانية المشروع!' : 'Project Budget Exceeded!')
          : (isAr ? 'اقتربت من ميزانية المشروع' : 'Approaching Project Budget');
      final body = isAr
          ? '${p.name}: وصل الصرف إلى ${p.totalSpent.format()} من ${p.budgetAmount!.format()} ($pct%)'
          : '${p.name}: spent ${p.totalSpent.format()} of ${p.budgetAmount!.format()} ($pct%)';

      try {
        await _local.show(
          id: _projectBudgetBaseId + (projIdx++),
          title: title,
          body: body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              _chBudgetId,
              'Budget Limit Alerts',
              importance: Importance.high,
              priority: Priority.high,
              icon: '@mipmap/ic_launcher',
            ),
            iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
          ),
        );
      } catch (_) {}
    }
  }

  /// Fires an immediate test notification so the user can confirm background notifications work.
  /// Returns true if permission was granted and notification was dispatched on mobile.
  Future<bool> sendTestNotification({required bool isArabic}) async {
    await initialize();
    if (!isMobileNative) return false;
    final granted = await requestPermissions();
    if (!granted) return false;
    await _local.show(
      id: _testNotificationId,
      title: isArabic ? 'إشعار تجريبي من ميزان' : 'Mizan Test Notification',
      body: isArabic
          ? 'نظام الإشعارات في الخلفية يعمل بنجاح! ستصلك تنبيهات الديون والميزانية والتذكير اليومي.'
          : 'Background notifications are active! You will receive debt, budget, and daily reminders.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _chPushId,
          'Mizan Updates & Push Alerts',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      ),
    );
    return true;
  }
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService.instance;
});

/// Helper to synchronize FCM registration + reschedule all local background reminders cleanly.
Future<void> refreshUserNotifications(WidgetRef ref) async {
  final svc = ref.read(notificationServiceProvider);
  final prefs = ref.read(preferencesProvider);
  final client = ref.read(supabaseClientProvider);
  final user = client.auth.currentUser;

  if (user != null) {
    await svc.syncFcmRegistration(
      client: client,
      userId: user.id,
      localeCode: prefs.localeCode,
      enabled: prefs.notificationsEnabled,
    );
  }

  final debts = ref.read(debtsListProvider).asData?.value ?? const <DebtRecord>[];
  final debtReminders =
      ref.read(allDebtRemindersProvider).asData?.value ?? const <DebtReminderRecord>[];
  final recurring = ref.read(recurringRulesProvider).asData?.value ?? const <RecurringRule>[];
  final circles = ref.read(circlesListProvider).asData?.value ?? const <SavingsCircleSummary>[];

  await svc.rescheduleAll(
    prefs: prefs,
    debts: debts,
    debtReminders: debtReminders,
    recurringRules: recurring,
    circles: circles,
  );
}
