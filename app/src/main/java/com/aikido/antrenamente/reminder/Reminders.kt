package com.aikido.antrenamente.reminder

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.aikido.antrenamente.MainActivity
import com.aikido.antrenamente.R
import com.aikido.antrenamente.data.DeviceCalendar
import com.aikido.antrenamente.data.Store
import com.aikido.antrenamente.domain.Question
import com.aikido.antrenamente.domain.Schedule
import com.aikido.antrenamente.domain.Status
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZonedDateTime

object Reminders {
    private const val CHANNEL_ID = "questions"
    private const val NOTIFICATION_ID = 1
    private const val EXTRA_DATE = "date"
    private const val EXTRA_STATUS = "status"
    internal const val EXTRA_REFRESH = "refresh"
    internal const val EXTRA_CONFLICT = "conflict"
    private const val CONFLICT_NOTIFICATION_ID = 2

    /** Arms the next daily check. Re-arming replaces the previous alarm. */
    fun schedule(context: Context) {
        scheduleConflictCheck(context)
        val time = Store.get(context).reminderTime
        val now = ZonedDateTime.now(ZoneId.systemDefault())
        var next = now.with(time).withSecond(0).withNano(0)
        if (!next.isAfter(now)) next = next.plusDays(1)
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP,
            next.toInstant().toEpochMilli(),
            PendingIntent.getBroadcast(
                context,
                0,
                Intent(context, ReminderReceiver::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

    // A question about today says "azi"; if it is still unanswered after midnight, it is
    // re-posted with its date instead.
    private fun scheduleMidnightRefresh(context: Context) {
        val midnight = LocalDate.now().plusDays(1).atStartOfDay(ZoneId.systemDefault()).plusMinutes(1)
        context.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP,
            midnight.toInstant().toEpochMilli(),
            PendingIntent.getBroadcast(
                context,
                1,
                Intent(context, ReminderReceiver::class.java).putExtra(EXTRA_REFRESH, true),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

    private fun conflictAlarm(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        2,
        Intent(context, ReminderReceiver::class.java).putExtra(EXTRA_CONFLICT, true),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /** Arms the calendar check an hour before the next training, or disarms it when turned off. */
    private fun scheduleConflictCheck(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        if (!Store.get(context).calendarCheck) {
            alarms.cancel(conflictAlarm(context))
            return
        }
        val now = ZonedDateTime.now(ZoneId.systemDefault())
        var next = now.with(Schedule.CONFLICT_CHECK_TIME).withSecond(0).withNano(0)
        if (!next.isAfter(now)) next = next.plusDays(1)
        while (!Schedule.isTrainingDay(next.toLocalDate())) next = next.plusDays(1)
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.toInstant().toEpochMilli(), conflictAlarm(context))
    }

    /** The calendar clash to ask about right now, if any. Shown in the notification and in the app. */
    fun conflictPrompt(context: Context): String? {
        val store = Store.get(context)
        if (!store.calendarCheck) return null
        val now = LocalDateTime.now()
        val events = DeviceCalendar.events(context, now.toLocalDate())
        return Schedule.conflictPrompt(store.entries.value, events, store.goingOn.value, now)
    }

    /** "Merg" records no answer: the usual question still comes after training. */
    fun going(context: Context, date: LocalDate) {
        Store.get(context).setGoingOn(date)
        NotificationManagerCompat.from(context).cancel(CONFLICT_NOTIFICATION_ID)
    }

    /** Asks whether the user still goes to today's training when the calendar has a clashing event. */
    internal fun checkConflicts(context: Context) {
        // A late alarm is useless once training has started; the prompt is null then.
        val text = conflictPrompt(context) ?: return
        val today = LocalDate.now()
        notify(context, CONFLICT_NOTIFICATION_ID) {
            setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .addAction(0, "Merg", conflictAnswer(context, today, null))
                .addAction(0, "Nu merg", conflictAnswer(context, today, Status.ABSENT))
        }
    }

    private fun conflictAnswer(context: Context, date: LocalDate, status: Status?): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            if (status == null) 10 else 11,
            Intent(context, AnswerReceiver::class.java)
                .putExtra(EXTRA_CONFLICT, true)
                .putExtra(EXTRA_DATE, date.toString())
                .putExtra(EXTRA_STATUS, status?.name),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    /** Asks the oldest open question, or clears the notification when nothing is due. */
    fun showNext(context: Context) {
        val question = dueQuestions(context).firstOrNull()
        if (question == null) {
            NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
        } else {
            post(context, question)
        }
    }

    /** After an answer given in the app: moves on only if a notification is already showing. */
    fun syncActive(context: Context) {
        val active = context.getSystemService(NotificationManager::class.java)
            .activeNotifications.any { it.id == NOTIFICATION_ID }
        if (active) showNext(context)
        if (!Schedule.checksCalendar(Store.get(context).entries.value, LocalDate.now())) {
            NotificationManagerCompat.from(context).cancel(CONFLICT_NOTIFICATION_ID)
        }
    }

    private fun dueQuestions(context: Context): List<Question> {
        val store = Store.get(context)
        return Schedule.due(store.entries.value, store.trackingStart, LocalDateTime.now(), store.reminderTime)
    }

    private fun post(context: Context, question: Question) {
        val today = LocalDate.now()
        val text = question.text(today)
        if (question.date == today) scheduleMidnightRefresh(context)
        notify(context, NOTIFICATION_ID) {
            setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .addAction(0, "Am fost", answer(context, question.date, Status.PRESENT))
                .addAction(0, "N-am fost", answer(context, question.date, Status.ABSENT))
        }
    }

    private fun notify(context: Context, id: Int, content: NotificationCompat.Builder.() -> NotificationCompat.Builder) {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Întrebări despre antrenamente",
                NotificationManager.IMPORTANCE_HIGH,
            ),
        )
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Antrenamente Aikido")
            .setContentIntent(open)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .content()
            .build()
        try {
            manager.notify(id, notification)
        } catch (_: SecurityException) {
            // Permission revoked between the check and the call; the app still shows the question.
        }
    }

    private fun answer(context: Context, date: LocalDate, status: Status): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            status.ordinal + 1,
            Intent(context, AnswerReceiver::class.java)
                .putExtra(EXTRA_DATE, date.toString())
                .putExtra(EXTRA_STATUS, status.name),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    internal fun handleAnswer(context: Context, intent: Intent) {
        val date = intent.getStringExtra(EXTRA_DATE)?.let(LocalDate::parse) ?: return
        val status = intent.getStringExtra(EXTRA_STATUS)?.let(Status::valueOf)
        if (intent.getBooleanExtra(EXTRA_CONFLICT, false)) {
            if (status == null) return going(context, date)
            Store.get(context).setStatus(date, status)
            NotificationManagerCompat.from(context).cancel(CONFLICT_NOTIFICATION_ID)
            syncActive(context)
            return
        }
        if (status == null) return
        Store.get(context).setStatus(date, status)
        showNext(context)
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getBooleanExtra(Reminders.EXTRA_REFRESH, false)) {
            Reminders.syncActive(context)
            return
        }
        if (intent.getBooleanExtra(Reminders.EXTRA_CONFLICT, false)) {
            Reminders.checkConflicts(context)
            Reminders.schedule(context)
            return
        }
        Reminders.showNext(context)
        Reminders.schedule(context)
    }
}

class AnswerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Reminders.handleAnswer(context, intent)
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Reminders.schedule(context)
    }
}
