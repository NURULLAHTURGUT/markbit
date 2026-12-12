import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/data/integrations/calendar_source.dart';
import 'package:markbit/data/integrations/ical.dart';

String _event(List<String> lines) =>
    ['BEGIN:VEVENT', ...lines, 'END:VEVENT'].join('\n');

void main() {
  final range = CalendarRange(DateTime(2026, 3), DateTime(2026, 7));
  List<CalendarEvent> parse(List<String> events) => parseIcal(
    ['BEGIN:VCALENDAR', ...events, 'END:VCALENDAR'].join('\n'),
    range,
    source: 'Team',
    color: 0,
  )..sort((a, b) => a.start.compareTo(b.start));

  final series = _event([
    'UID:standup',
    'DTSTART:20260402T090000Z',
    'DTEND:20260402T100000Z',
    'RRULE:FREQ=WEEKLY;COUNT=3',
    'SUMMARY:Standup',
  ]);
  String moved(String original, String start, [String title = 'Moved']) =>
      _event([
        'UID:standup',
        'RECURRENCE-ID$original',
        'DTSTART:$start',
        'SUMMARY:$title',
      ]);
  List<(String, DateTime)> summary(List<CalendarEvent> events) => [
    for (final e in events) (e.title, e.start.toUtc()),
  ];

  test('a moved occurrence replaces the original, in either order', () {
    final change = moved(':20260409T090000Z', '20260410T150000Z');
    for (final events in [
      [series, change],
      [change, series],
    ]) {
      expect(summary(parse(events)), [
        ('Standup', DateTime.utc(2026, 4, 2, 9)),
        ('Moved', DateTime.utc(2026, 4, 10, 15)),
        ('Standup', DateTime.utc(2026, 4, 16, 9)),
      ]);
    }
  });

  test('a changed occurrence keeps one entry, including the first', () {
    final events = parse([
      series,
      moved(':20260402T090000Z', '20260402T090000Z', 'Renamed'),
    ]);
    expect(events.map((e) => e.title), ['Renamed', 'Standup', 'Standup']);
  });

  test('cancelled occurrences disappear without shifting COUNT', () {
    final events = parse([
      _event([
        'UID:standup',
        'RECURRENCE-ID:20260409T090000Z',
        'STATUS:CANCELLED',
      ]),
      series,
    ]);
    expect(events.map((e) => e.start.toUtc()), [
      DateTime.utc(2026, 4, 2, 9),
      DateTime.utc(2026, 4, 16, 9),
    ]);
  });

  test('occurrences can move out of and into the visible range', () {
    expect(
      parse([
        series,
        moved(':20260409T090000Z', '20260801T090000Z'),
      ]).map((e) => e.title),
      ['Standup', 'Standup'],
    );
    final later = _event([
      'UID:standup',
      'DTSTART:20260801T090000Z',
      'RRULE:FREQ=WEEKLY;COUNT=2',
    ]);
    expect(
      summary(parse([later, moved(':20260808T090000Z', '20260520T090000Z')])),
      [('Moved', DateTime.utc(2026, 5, 20, 9))],
    );
  });

  test('RECURRENCE-ID matches the instant across time zone forms', () {
    final zoned = _event([
      'UID:standup',
      'DTSTART;TZID=America/New_York:20260301T090000',
      'RRULE:FREQ=WEEKLY;COUNT=2',
      'SUMMARY:Standup',
    ]);
    for (final original in [
      ';TZID=America/New_York:20260308T090000',
      ':20260308T130000Z',
      ';TZID=Europe/London:20260308T130000',
      ':20260308T090000',
    ]) {
      expect(summary(parse([zoned, moved(original, '20260309T130000Z')])), [
        ('Standup', DateTime.utc(2026, 3, 1, 14)),
        ('Moved', DateTime.utc(2026, 3, 9, 13)),
      ], reason: original);
    }
  });

  test('all-day occurrences are replaced or cancelled by date', () {
    final allDay = _event([
      'UID:break',
      'DTSTART;VALUE=DATE:20260402',
      'RRULE:FREQ=DAILY;COUNT=4',
    ]);
    final events = parse([
      _event([
        'UID:break',
        'RECURRENCE-ID;VALUE=DATE:20260403',
        'DTSTART;VALUE=DATE:20260410',
      ]),
      allDay,
      _event([
        'UID:break',
        'RECURRENCE-ID:20260404T000000Z',
        'STATUS:CANCELLED',
      ]),
    ]);
    expect(events.map((e) => e.start), [
      DateTime(2026, 4, 2),
      DateTime(2026, 4, 5),
      DateTime(2026, 4, 10),
    ]);
  });

  test('overrides affect only their UID and need a readable replacement', () {
    final events = parse([
      series,
      _event([
        'UID:other',
        'RECURRENCE-ID:20260409T090000Z',
        'STATUS:CANCELLED',
      ]),
      _event(['UID:standup', 'RECURRENCE-ID:20260416T090000Z']),
    ]);
    expect(events, hasLength(3));
  });

  test('moving onto a sibling slot keeps identifiers unique', () {
    final events = parse([
      series,
      moved(':20260409T090000Z', '20260416T090000Z'),
    ]);
    expect(events, hasLength(3));
    expect(events.map((e) => e.id).toSet(), hasLength(3));
  });

  group('RANGE=THISANDFUTURE', () {
    final weekly = _event([
      'UID:team',
      'DTSTART:20260601T100000Z',
      'DTEND:20260601T110000Z',
      'RRULE:FREQ=WEEKLY;COUNT=5',
      'SUMMARY:Planning',
      'LOCATION:Room A',
      'DESCRIPTION:Details',
    ]);
    String edit(String date, List<String> fields, {bool future = true}) =>
        _event([
          'UID:team',
          if (future)
            'RECURRENCE-ID;RANGE=THISANDFUTURE:$date'
          else
            'RECURRENCE-ID:$date',
          ...fields,
        ]);
    final later = edit('20260615T100000Z', [
      'DTSTART:20260615T140000Z',
      'DTEND:20260615T153000Z',
      'SUMMARY:New time',
      'LOCATION:Room B',
    ]);
    List<DateTime> times(List<CalendarEvent> events) =>
        events.map((e) => e.start.toUtc()).toList();

    test(
      'keeps the original slots and applies new start, duration and fields in either file order',
      () {
        for (final input in [
          [weekly, later],
          [later, weekly],
        ]) {
          final events = parse(input);
          expect(times(events), [
            for (final d in [1, 8, 15, 22, 29])
              DateTime.utc(2026, 6, d, d < 15 ? 10 : 14),
          ]);
          expect(events.map((e) => e.id), parse([weekly]).map((e) => e.id));
          expect(events.map((e) => e.end.difference(e.start).inMinutes), [
            60,
            60,
            90,
            90,
            90,
          ]);
          expect(events.map((e) => e.title), [
            'Planning',
            'Planning',
            'New time',
            'New time',
            'New time',
          ]);
          expect(events.last.location, 'Room B');
          expect(events.last.description, 'Details');
        }
      },
    );

    test(
      'single changes and cancellations are keyed by original time, never by the new time',
      () {
        final events = parse([
          edit('20260608T100000Z', ['DTSTART:20260620T080000Z'], future: false),
          edit('20260622T100000Z', ['DTSTART:20260609T110000Z'], future: false),
          later,
          weekly,
          edit('20260629T100000Z', ['STATUS:CANCELLED'], future: false),
        ]);
        expect(times(events), [
          DateTime.utc(2026, 6, 1, 10),
          DateTime.utc(2026, 6, 9, 11),
          DateTime.utc(2026, 6, 15, 14),
          DateTime.utc(2026, 6, 20, 8),
        ]);
      },
    );

    test(
      'consecutive range edits replace the offset and respect EXDATE and COUNT',
      () {
        final events = parse([
          edit('20260622T100000Z', [
            'DTSTART:20260621T070000Z',
            'DURATION:PT45M',
          ]),
          weekly.replaceFirst('SUMMARY:', 'EXDATE:20260608T100000Z\nSUMMARY:'),
          later,
        ]);
        expect(times(events), [
          DateTime.utc(2026, 6, 1, 10),
          DateTime.utc(2026, 6, 15, 14),
          DateTime.utc(2026, 6, 21, 7),
          DateTime.utc(2026, 6, 28, 7),
        ]);
        expect(events.last.end.toUtc(), DateTime.utc(2026, 6, 28, 7, 45));
      },
    );

    test(
      'a range cancellation needs no DTSTART and preserves a detached instance and other UIDs',
      () {
        final events = parse([
          weekly,
          edit('20260615T100000Z', ['STATUS:CANCELLED']),
          edit('20260622T100000Z', ['DTSTART:20260622T190000Z'], future: false),
          _event(['UID:other', 'DTSTART:20260629T100000Z']),
        ]);
        expect(times(events), [
          DateTime.utc(2026, 6, 1, 10),
          DateTime.utc(2026, 6, 8, 10),
          DateTime.utc(2026, 6, 22, 19),
          DateTime.utc(2026, 6, 29, 10),
        ]);
      },
    );

    test(
      'a duration-only change keeps the original start and updates later end times',
      () {
        final events = parse([
          weekly,
          edit('20260608T100000Z', [
            'DTSTART:20260608T100000Z',
            'DURATION:PT2H15M',
          ]),
        ]);
        expect(events.last.end.toUtc(), DateTime.utc(2026, 6, 29, 12, 15));
      },
    );

    test(
      'all-day changes carry the date offset and exclusive end across month boundaries',
      () {
        final events = parse([
          _event([
            'UID:trip',
            'DTSTART;VALUE=DATE:20260329',
            'RRULE:FREQ=DAILY;COUNT=4',
          ]),
          _event([
            'UID:trip',
            'RECURRENCE-ID;VALUE=DATE;range="thisandfuture":20260330',
            'DTSTART;VALUE=DATE:20260401',
            'DTEND;VALUE=DATE:20260404',
          ]),
        ]);
        expect(events.map((e) => e.start), [
          DateTime(2026, 3, 29),
          for (final d in [1, 2, 3]) DateTime(2026, 4, d),
        ]);
        expect(events.last.end, DateTime(2026, 4, 6));
        expect(events.every((e) => e.allDay), isTrue);
      },
    );

    test(
      'a UTC anchor matches a zoned series and the new wall time survives daylight saving',
      () {
        final events = parse([
          _event([
            'UID:ny',
            'DTSTART;TZID=America/New_York:20260301T090000',
            'DURATION:PT1H',
            'RRULE:FREQ=WEEKLY;COUNT=3',
          ]),
          _event([
            'UID:ny',
            'RECURRENCE-ID;RANGE=THISANDFUTURE:20260301T140000Z',
            'DTSTART;TZID=America/New_York:20260301T110000',
          ]),
        ]);
        expect(times(events), [
          DateTime.utc(2026, 3, 1, 16),
          DateTime.utc(2026, 3, 8, 15),
          DateTime.utc(2026, 3, 15, 15),
        ]);
        expect(events.last.end.toUtc(), DateTime.utc(2026, 3, 15, 16));
      },
    );

    test(
      'shifts into both edges of a narrow view, using the original UNTIL and BYDAY',
      () {
        final master = _event([
          'UID:team',
          'DTSTART:20260601T100000Z',
          'RRULE:FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20260624T100000Z',
          'DURATION:PT1H',
        ]);
        List<CalendarEvent> window(
          String newStart,
          DateTime from,
          DateTime to,
        ) => parseIcal(
          [
            'BEGIN:VCALENDAR',
            master,
            edit('20260603T100000Z', ['DTSTART:$newStart']),
            'END:VCALENDAR',
          ].join('\n'),
          CalendarRange(from, to),
          source: 'Team',
          color: 0,
        );
        expect(
          times(
            window(
              '20260527T100000Z',
              DateTime.utc(2026, 6, 14),
              DateTime.utc(2026, 6, 18),
            ),
          ),
          [DateTime.utc(2026, 6, 15, 10), DateTime.utc(2026, 6, 17, 10)],
        );
        expect(
          times(
            window(
              '20260610T100000Z',
              DateTime.utc(2026, 7, 1, 10, 30),
              DateTime.utc(2026, 7, 9),
            ),
          ),
          [DateTime.utc(2026, 7, 1, 10)],
        );
      },
    );

    test(
      'a UTC replacement still follows the original New York clock after DST',
      () {
        final events = parse([
          _event([
            'UID:ny',
            'DTSTART;TZID=America/New_York:20260301T090000',
            'RRULE:FREQ=WEEKLY;COUNT=2',
          ]),
          _event([
            'UID:ny',
            'RECURRENCE-ID;RANGE=THISANDFUTURE:20260301T140000Z',
            'DTSTART:20260301T160000Z',
          ]),
        ]);
        expect(times(events), [
          DateTime.utc(2026, 3, 1, 16),
          DateTime.utc(2026, 3, 8, 15),
        ]);
      },
    );

    test(
      'the most recent revision wins even when an older version appears last',
      () {
        final events = parse([
          weekly,
          edit('20260615T100000Z', [
            'SEQUENCE:3',
            'DTSTART:20260615T130000Z',
            'DTSTAMP:20260601T110000Z',
          ]),
          edit('20260615T100000Z', [
            'SEQUENCE:3',
            'DTSTART:20260615T120000Z',
            'DTSTAMP:20260601T100000Z',
          ]),
          edit('20260615T100000Z', ['SEQUENCE:2', 'STATUS:CANCELLED']),
        ]);
        expect(events, hasLength(5));
        expect(times(events).skip(2).map((e) => e.hour), [13, 13, 13]);
      },
    );

    test(
      'an older range remains active in a later view, including exclusions and explicit dates',
      () {
        final body = [
          'BEGIN:VCALENDAR',
          _event([
            'UID:team',
            'DTSTART:20200101T100000Z',
            'RRULE:FREQ=YEARLY',
            'RDATE:20260601T100000Z,20260602T100000Z',
            'EXDATE:20260602T100000Z',
          ]),
          edit('20210101T100000Z', [
            'DTSTART:20210101T150000Z',
            'DURATION:PT3H',
          ]),
          'END:VCALENDAR',
        ].join('\n');
        final events = parseIcal(
          body,
          CalendarRange(DateTime.utc(2026, 1, 1, 17), DateTime.utc(2026, 7)),
          source: 'Team',
          color: 1,
        );
        expect(times(events), [
          DateTime.utc(2026, 1, 1, 15),
          DateTime.utc(2026, 6, 1, 15),
        ]);
        expect(events.first.end.toUtc(), DateTime.utc(2026, 1, 1, 18));
      },
    );

    test(
      'monthly slots and skipped months stay anchored to the initial rule',
      () {
        final events = parse([
          _event([
            'UID:team',
            'DTSTART:20260131T100000Z',
            'RRULE:FREQ=MONTHLY;COUNT=3',
          ]),
          edit('20260331T100000Z', ['DTSTART:20260401T110000Z']),
        ]);
        expect(times(events), [
          DateTime.utc(2026, 4, 1, 11),
          DateTime.utc(2026, 6, 1, 11),
        ]);
      },
    );

    test(
      'a detached CalDAV occurrence without its master is still shown once',
      () {
        expect(times(parse([later])), [DateTime.utc(2026, 6, 15, 14)]);
      },
    );

    test('invalid range change leaves the complete series intact', () {
      expect(
        times(
          parse([
            weekly,
            edit('20260615T100000Z', ['DTSTART:bad']),
          ]),
        ),
        times(parse([weekly])),
      );
    });
  });
}
