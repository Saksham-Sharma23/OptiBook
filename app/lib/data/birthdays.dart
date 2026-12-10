import 'models/customer.dart';

/// How many days ahead Home looks for birthdays, today included.
const kBirthdayDays = 7;

/// Phone preference: customers already wished, by id, with the year of that birthday.
const kBirthdaysWishedPref = 'birthdaysWished';

/// A customer's birthday coming up in the next [kBirthdayDays] days.
class UpcomingBirthday {
  const UpcomingBirthday({required this.customer, required this.date, required this.daysAway});
  final Customer customer;

  /// The day it falls on this time (29 February is kept on 28 February in other years).
  final DateTime date;

  /// 0 today, 1 tomorrow…
  final int daysAway;

  /// The age they turn, if the year of birth is known.
  int? get turning => customer.dob == null ? null : date.year - customer.dob!.year;

  bool get today => daysAway == 0;
}

bool _leap(int year) => (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

/// The stored birthday keys ("MM-dd") for [days] days from [today], each with its date.
/// In a year without 29 February, those born on it are wished on 28 February.
Map<String, DateTime> birthdayKeysFrom(DateTime today, {int days = kBirthdayDays}) {
  final start = DateTime(today.year, today.month, today.day);
  final out = <String, DateTime>{};
  for (var i = 0; i < days; i++) {
    final d = DateTime(start.year, start.month, start.day + i);
    out[birthdayKey(d)] = d;
    if (d.month == 2 && d.day == 28 && !_leap(d.year)) out['02-29'] = d;
  }
  return out;
}

/// The [customers] whose birthday falls in the next [days] days from [today], soonest
/// first, then by name.
List<UpcomingBirthday> upcomingBirthdays(List<Customer> customers, DateTime today, {int days = kBirthdayDays}) {
  final start = DateTime(today.year, today.month, today.day);
  final keys = birthdayKeysFrom(start, days: days);
  final out = <UpcomingBirthday>[
    for (final c in customers)
      if (keys[c.dob == null ? '' : birthdayKey(c.dob!)] case final date?)
        UpcomingBirthday(customer: c, date: date, daysAway: (date.difference(start).inHours / 24).round()),
  ];
  out.sort((a, b) {
    final byDay = a.daysAway.compareTo(b.daysAway);
    return byDay != 0 ? byDay : a.customer.name.toLowerCase().compareTo(b.customer.name.toLowerCase());
  });
  return out;
}
