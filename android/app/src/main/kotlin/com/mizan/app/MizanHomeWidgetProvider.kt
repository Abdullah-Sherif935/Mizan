package com.mizan.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews

class MizanHomeWidgetProvider : AppWidgetProvider() {

    companion object {
        const val PREFS_NAME = "mizan_home_widget_prefs"
        const val ACTION_CYCLE_PERIOD = "com.mizan.app.widget.ACTION_CYCLE_PERIOD"
        const val EXTRA_WIDGET_ACTION = "mizan_widget_action"

        const val KEY_IS_AR = "is_ar"
        const val KEY_HIDE_BALANCES = "hide_balances"
        const val KEY_PERIOD_MODE = "period_mode"
        const val KEY_TOTAL_BALANCE = "total_balance"

        const val KEY_MONTHLY_LABEL = "monthly_label"
        const val KEY_MONTHLY_INCOME = "monthly_income"
        const val KEY_MONTHLY_EXPENSES = "monthly_expenses"

        const val KEY_YEARLY_LABEL = "yearly_label"
        const val KEY_YEARLY_INCOME = "yearly_income"
        const val KEY_YEARLY_EXPENSES = "yearly_expenses"

        const val KEY_ALL_LABEL = "all_label"
        const val KEY_ALL_INCOME = "all_income"
        const val KEY_ALL_EXPENSES = "all_expenses"

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, MizanHomeWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isEmpty()) return
            for (id in ids) {
                updateSingleWidget(context, manager, id)
            }
        }

        private fun pendingFlags(): Int {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
        }

        private fun buildLaunchIntent(context: Context, action: String, requestCode: Int): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                this.action = "com.mizan.app.widget.LAUNCH_$action"
                data = Uri.parse("mizan://widget/$action")
                putExtra(EXTRA_WIDGET_ACTION, action)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            return PendingIntent.getActivity(context, requestCode, intent, pendingFlags())
        }

        fun updateSingleWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val isAr = prefs.getBoolean(KEY_IS_AR, true)
            val hideBalances = prefs.getBoolean(KEY_HIDE_BALANCES, false)
            val periodMode = prefs.getString(KEY_PERIOD_MODE, "monthly") ?: "monthly"

            val totalBalanceRaw = prefs.getString(KEY_TOTAL_BALANCE, "0") ?: "0"

            val (periodTitle, incomeRaw, expenseRaw) = when (periodMode) {
                "yearly" -> Triple(
                    prefs.getString(KEY_YEARLY_LABEL, if (isAr) "السنة الحالية • سنوي" else "This Year • Yearly")!!,
                    prefs.getString(KEY_YEARLY_INCOME, "0")!!,
                    prefs.getString(KEY_YEARLY_EXPENSES, "0")!!
                )
                "all" -> Triple(
                    prefs.getString(KEY_ALL_LABEL, if (isAr) "كل الأوقات • الكل" else "All Time • All")!!,
                    prefs.getString(KEY_ALL_INCOME, "0")!!,
                    prefs.getString(KEY_ALL_EXPENSES, "0")!!
                )
                else -> Triple(
                    prefs.getString(KEY_MONTHLY_LABEL, if (isAr) "الشهر الحالي • شهري" else "This Month • Monthly")!!,
                    prefs.getString(KEY_MONTHLY_INCOME, "0")!!,
                    prefs.getString(KEY_MONTHLY_EXPENSES, "0")!!
                )
            }

            val mask = "••••••"
            val totalBalance = if (hideBalances) mask else totalBalanceRaw
            val incomeText = if (hideBalances) mask else incomeRaw
            val expenseText = if (hideBalances) mask else expenseRaw

            val views = RemoteViews(context.packageName, R.layout.mizan_home_widget)

            // Localized Labels & Values
            views.setTextViewText(R.id.widget_period_label, "$periodTitle ▾")
            views.setTextViewText(R.id.widget_brand_text, if (isAr) "ميزان" else "Mizan")

            views.setTextViewText(
                R.id.widget_balance_title,
                if (isAr) "إجمالي الحسابات" else "Total Accounts"
            )
            views.setTextViewText(R.id.widget_balance_value, totalBalance)

            views.setTextViewText(
                R.id.widget_income_title,
                if (isAr) "الدخل" else "Income"
            )
            views.setTextViewText(R.id.widget_income_value, incomeText)

            views.setTextViewText(
                R.id.widget_expense_title,
                if (isAr) "المصروفات" else "Expenses"
            )
            views.setTextViewText(R.id.widget_expense_value, expenseText)

            views.setTextViewText(
                R.id.widget_btn_expense_text,
                if (isAr) "مصروف" else "Expense"
            )
            views.setTextViewText(
                R.id.widget_btn_income_text,
                if (isAr) "دخل" else "Income"
            )

            // 1. Tap Period Pill -> Instant cycle Monthly -> Yearly -> All-Time on Home Screen
            val cycleIntent = Intent(context, MizanHomeWidgetProvider::class.java).apply {
                action = ACTION_CYCLE_PERIOD
            }
            val cyclePending = PendingIntent.getBroadcast(
                context,
                101,
                cycleIntent,
                pendingFlags()
            )
            views.setOnClickPendingIntent(R.id.widget_period_btn, cyclePending)

            // 2. Tap Brand or KPI row -> Open Mizan Dashboard
            val openHomePending = buildLaunchIntent(context, "open_home", 102)
            views.setOnClickPendingIntent(R.id.widget_brand_btn, openHomePending)
            views.setOnClickPendingIntent(R.id.widget_kpi_row, openHomePending)

            // 3. Tap "+ Expense" -> Open Mizan directly on Add Expense sheet
            val expensePending = buildLaunchIntent(context, "add_expense", 103)
            views.setOnClickPendingIntent(R.id.widget_btn_expense, expensePending)

            // 4. Tap "+ Income" -> Open Mizan directly on Add Income sheet
            val incomePending = buildLaunchIntent(context, "add_income", 104)
            views.setOnClickPendingIntent(R.id.widget_btn_income, incomePending)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateSingleWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_CYCLE_PERIOD) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val current = prefs.getString(KEY_PERIOD_MODE, "monthly") ?: "monthly"
            val next = when (current) {
                "monthly" -> "yearly"
                "yearly" -> "all"
                else -> "monthly"
            }
            prefs.edit().putString(KEY_PERIOD_MODE, next).apply()
            updateAllWidgets(context)
        }
    }
}
