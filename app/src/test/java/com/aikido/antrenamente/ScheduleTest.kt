package com.aikido.antrenamente

import com.aikido.antrenamente.data.Backup
import com.aikido.antrenamente.data.BackupCodec
import com.aikido.antrenamente.domain.CalendarEvent
import com.aikido.antrenamente.domain.Entry
import com.aikido.antrenamente.domain.Kind
import com.aikido.antrenamente.domain.Question
import com.aikido.antrenamente.domain.Schedule
import com.aikido.antrenamente.domain.Status
import com.aikido.antrenamente.domain.trainingCount
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth

class ScheduleTest {
    private val start = LocalDate.of(2026, 11, 3) // Tuesday
    private val wed = LocalDate.of(2026, 11, 4)
    private val thu = LocalDate.of(2026, 11, 5)
    private val fri = LocalDate.of(2026, 11, 6)
    private val sat = LocalDate.of(2026, 11, 7)
    private val sun = LocalDate.of(2026, 11, 8)
    private val mon = LocalDate.of(2026, 11, 9)

    private fun pendingDays(entries: List<Entry>, today: LocalDate) =
        Schedule.pending(entries, start, today).map { it.date }

    private fun answered(date: LocalDate) = Entry(date, Kind.TRAINING, Status.PRESENT, null)

    @Test
    fun trainingDaysAreMondayWednesdayFriday() {
        assertEquals(
            listOf(true, false, true, false, true, false, false),
            (0L..6L).map { Schedule.isTrainingDay(mon.plusDays(it)) },
        )
    }

    @Test
    fun asksAboutTodayOnATrainingDay() {
        assertEquals(listOf(fri), pendingDays(listOf(answered(wed)), fri))
    }

    @Test
    fun unansweredDayIsAskedAgainOnTheNextDay() {
        assertEquals(listOf(wed), pendingDays(emptyList(), thu))
    }

    @Test
    fun fridayStillOpenOnTheWeekendAndMondayIsAdded() {
        val entries = listOf(answered(wed))
        assertEquals(listOf(fri), pendingDays(entries, sat))
        assertEquals(listOf(fri), pendingDays(entries, sun))
        assertEquals(listOf(fri, mon), pendingDays(entries, mon))
    }

    @Test
    fun todayIsNotAskedBeforeTheQuestionTime() {
        val at = { hour: Int, minute: Int -> fri.atTime(hour, minute) }
        val questionTime = LocalTime.of(21, 0)
        val days = { hour: Int, minute: Int ->
            Schedule.due(emptyList(), start, at(hour, minute), questionTime).map { it.date }
        }
        assertEquals(listOf(wed), days(1, 23))
        assertEquals(listOf(wed), days(20, 59))
        assertEquals(listOf(wed, fri), days(21, 0))
    }

    @Test
    fun yesterdayIsAskedFromMidnight() {
        val questions = Schedule.due(listOf(answered(wed)), start, sat.atTime(0, 5), LocalTime.of(21, 0))
        assertEquals(listOf(fri), questions.map { it.date })
    }

    @Test
    fun stageTodayAlsoWaitsForTheQuestionTime() {
        val stage = Entry(sat, Kind.STAGE, null, "Stagiu")
        val entries = listOf(answered(wed), answered(fri), stage)
        val time = LocalTime.of(21, 0)
        assertEquals(emptyList<LocalDate>(), Schedule.due(entries, start, sat.atTime(10, 0), time).map { it.date })
        assertEquals(listOf(sat), Schedule.due(entries, start, sat.atTime(21, 30), time).map { it.date })
    }

    @Test
    fun nothingAskedOnARestDayWhenEverythingIsAnswered() {
        assertEquals(emptyList<LocalDate>(), pendingDays(listOf(answered(wed), answered(fri)), sat))
    }

    @Test
    fun daysBeforeTrackingStartAreNeverAsked() {
        assertEquals(emptyList<LocalDate>(), pendingDays(emptyList(), start))
    }

    @Test
    fun stageOnARandomDayIsAskedOnlyOnceItArrives() {
        val stage = Entry(sat, Kind.STAGE, null, "Stagiu Perpelici")
        val entries = listOf(answered(wed), answered(fri), stage)
        assertEquals(emptyList<LocalDate>(), pendingDays(entries, fri))
        val question = Schedule.pending(entries, start, sat).single()
        assertEquals(sat, question.date)
        assertTrue(question.text(sat).contains("Stagiu Perpelici"))
    }

    @Test
    fun questionSaysTodayOnlyForToday() {
        val training = Question(fri, Kind.TRAINING, null)
        assertEquals("Ai fost azi la antrenament?", training.text(fri))
        assertEquals("Ai fost la antrenament vineri, 6 noiembrie?", training.text(sat))
        val stage = Question(sat, Kind.STAGE, "Stagiu")
        assertEquals("Ai fost azi la „Stagiu”?", stage.text(sat))
        assertEquals("Ai fost la „Stagiu” sâmbătă, 7 noiembrie?", stage.text(mon))
    }

    @Test
    fun stageOnATrainingDayProducesOneQuestion() {
        val stage = Entry(fri, Kind.STAGE, null, "Stagiu")
        val questions = Schedule.pending(listOf(answered(wed), stage), start, fri)
        assertEquals("Stagiu", questions.single().title)
    }

    @Test
    fun notHeldCountsAsAnsweredButNotInStats() {
        val entries = listOf(
            answered(wed),
            Entry(fri, Kind.TRAINING, Status.NOT_HELD, null),
            Entry(mon, Kind.TRAINING, Status.ABSENT, null),
        )
        assertEquals(emptyList<LocalDate>(), pendingDays(entries, mon))
        val stats = Schedule.stats(entries, start, mon)
        assertEquals(1, stats.present)
        assertEquals(1, stats.absent)
        assertEquals(50, stats.percent)
        // Friday was not held, so only Wednesday and Monday are sessions.
        assertEquals(2, stats.scheduled)
    }

    @Test
    fun monthCountsEverySessionIncludingFutureOnes() {
        // September 2026 has 13 Mondays, Wednesdays and Fridays; only the first week is answered.
        val sep = YearMonth.of(2026, 9)
        val entries = listOf(
            Entry(sep.atDay(2), Kind.TRAINING, Status.PRESENT, null),
            Entry(sep.atDay(4), Kind.TRAINING, Status.ABSENT, null),
        )
        val stats = Schedule.monthStats(entries, sep)
        assertEquals(13, stats.scheduled)
        assertEquals(1, stats.present)
        assertEquals(50, stats.percent)
    }

    @Test
    fun stageOnARestDayCountsAndNotHeldDoesNot() {
        val feb = YearMonth.of(2026, 2) // 12 Mondays, Wednesdays and Fridays
        val entries = listOf(
            Entry(feb.atDay(2), Kind.TRAINING, Status.PRESENT, null),
            Entry(feb.atDay(14), Kind.STAGE, Status.PRESENT, "Stagiu"), // Saturday
            Entry(feb.atDay(27), Kind.TRAINING, Status.NOT_HELD, null), // Friday
        )
        assertEquals(12, Schedule.monthStats(entries, feb).scheduled)
    }

    @Test
    fun daysBeforeTheFirstRecordedDayAreNotCounted() {
        val entries = listOf(Entry(LocalDate.of(2026, 2, 2), Kind.TRAINING, Status.PRESENT, null))
        assertEquals(0, Schedule.monthStats(entries, YearMonth.of(2026, 1)).scheduled)
        // Mondays, Wednesdays and Fridays from 2 February to 31 December 2026.
        assertEquals(143, Schedule.yearStats(entries, 2026).scheduled)
    }

    @Test
    fun romanianCountWording() {
        assertEquals("1 antrenament", trainingCount(1))
        assertEquals("13 antrenamente", trainingCount(13))
        assertEquals("20 de antrenamente", trainingCount(20))
        assertEquals("101 antrenamente", trainingCount(101))
        assertEquals("120 de antrenamente", trainingCount(120))
    }

    @Test
    fun nextTrainingSkipsRestDays() {
        assertEquals(mon, Schedule.nextTraining(emptyList(), fri))
        assertEquals(fri, Schedule.nextTraining(emptyList(), wed))
        assertFalse(Schedule.isTrainingDay(sat))
    }

    @Test
    fun nextTrainingSkipsDaysMarkedNotHeld() {
        val vacationMonday = Entry(mon, Kind.VACATION, Status.NOT_HELD, "Vacanță")
        // Monday (the vacation day) is skipped, landing on Wednesday instead.
        assertEquals(mon.plusDays(2), Schedule.nextTraining(listOf(vacationMonday), fri))
    }

    @Test
    fun vacationDaysAreNeverAskedAboutEvenLater() {
        val vacation = listOf(
            Entry(fri, Kind.VACATION, Status.NOT_HELD, "Vacanță"),
            Entry(mon, Kind.VACATION, Status.NOT_HELD, "Vacanță"),
        )
        // Other unanswered training days in the window are expected to stay pending; only the
        // vacation days themselves must never show up, whether checked right away or much later.
        assertTrue(pendingDays(vacation, mon).none { it == fri || it == mon })
        assertTrue(pendingDays(vacation, mon.plusDays(14)).none { it == fri || it == mon })
    }

    @Test
    fun vacationIsExcludedFromStatsAndUpcomingEvents() {
        val feb = YearMonth.of(2026, 2) // 12 Mondays, Wednesdays and Fridays
        val entries = listOf(
            Entry(feb.atDay(2), Kind.TRAINING, Status.PRESENT, null),
            Entry(feb.atDay(4), Kind.VACATION, Status.NOT_HELD, "Vacanță"),
            Entry(feb.atDay(6), Kind.VACATION, Status.NOT_HELD, "Vacanță"),
        )
        val stats = Schedule.monthStats(entries, feb)
        assertEquals(10, stats.scheduled) // 12 sessions minus the two vacation days
        assertEquals(1, stats.present)

        val upcoming = Schedule.upcomingEvents(entries, feb.atDay(1))
        assertTrue(upcoming.none { it.kind == Kind.VACATION })
    }

    private fun event(title: String, from: String, to: String, day: LocalDate = mon) =
        CalendarEvent(title, day.atTime(LocalTime.parse(from)), day.atTime(LocalTime.parse(to)))

    @Test
    fun onlyEventsOverlappingTheTrainingHourConflict() {
        val events = listOf(
            event("Înainte", "18:00", "20:00"), // ends exactly when training starts
            event("Ședință", "19:30", "20:30"),
            event("Cină", "20:45", "22:00"),
            event("După", "21:00", "22:00"), // starts exactly when training ends
        )
        assertEquals(listOf("Ședință", "Cină"), Schedule.conflicts(events, mon).map { it.title })
    }

    @Test
    fun eventCoveringTheWholeTrainingConflicts() {
        assertEquals(1, Schedule.conflicts(listOf(event("Concert", "19:00", "23:00")), mon).size)
    }

    @Test
    fun calendarIsCheckedOnlyOnPlainUnansweredTrainingDays() {
        assertTrue(Schedule.checksCalendar(emptyList(), mon))
        assertFalse(Schedule.checksCalendar(emptyList(), sat))
        assertFalse(Schedule.checksCalendar(listOf(answered(mon)), mon))
        assertFalse(Schedule.checksCalendar(listOf(Entry(mon, Kind.VACATION, Status.NOT_HELD, "Vacanță")), mon))
        assertFalse(Schedule.checksCalendar(listOf(Entry(mon, Kind.STAGE, null, "Stagiu")), mon))
    }

    @Test
    fun conflictQuestionWording() {
        val meeting = event("Ședință", "19:30", "20:30")
        assertEquals(
            "Ai „Ședință” la 19:30. Mai mergi la antrenament azi?",
            Schedule.conflictQuestion(listOf(meeting), mon),
        )
        assertEquals(
            "Ai „Ședință” la 19:30 și încă 2 evenimente. Mai mergi la antrenament azi?",
            Schedule.conflictQuestion(listOf(meeting, meeting, meeting), mon),
        )
        val trip = CalendarEvent("Deplasare", sun.atTime(10, 0), mon.atTime(23, 0))
        assertEquals("Ai „Deplasare”. Mai mergi la antrenament azi?", Schedule.conflictQuestion(listOf(trip), mon))
    }

    @Test
    fun backupRoundTripKeepsEveryField() {
        val backup = Backup(
            start,
            listOf(
                answered(wed),
                Entry(fri, Kind.TRAINING, Status.NOT_HELD, null),
                Entry(sat, Kind.STAGE, null, "Stagiu „Dorin” Marchis"),
            ),
        )
        assertEquals(backup, BackupCodec.decode(BackupCodec.encode(backup)))
    }

    @Test(expected = Exception::class)
    fun malformedBackupIsRejected() {
        BackupCodec.decode("""{"trackingStart":"2026-11-03","entries":[{"date":"nope"}]}""")
    }

    @Test
    fun conflictPromptStaysUntilAnsweredOrTrainingStarts() {
        val events = listOf(CalendarEvent("Film", wed.atTime(20, 0), wed.atTime(22, 0)))
        val prompt = { entries: List<Entry>, going: LocalDate?, hour: Int ->
            Schedule.conflictPrompt(entries, events, going, wed.atTime(hour, 0))
        }
        assertEquals("Ai „Film” la 20:00. Mai mergi la antrenament azi?", prompt(emptyList(), null, 19))
        assertEquals(prompt(emptyList(), null, 19), prompt(emptyList(), mon, 9))
        assertNull(prompt(emptyList(), wed, 19))
        assertNull(prompt(listOf(answered(wed)), null, 19))
        assertNull(prompt(emptyList(), null, 20))
        assertNull(Schedule.conflictPrompt(emptyList(), emptyList(), null, wed.atTime(19, 0)))
    }
}
