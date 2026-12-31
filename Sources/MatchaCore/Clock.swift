import Foundation

/// When the digits next change. Every time zone in use is whole minutes away from UTC.
public func nextMinute(after date: Date) -> Date {
	Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
}

/// Hours and minutes, 12 or 24 as the locale is set, without the word for morning or evening.
public func clockTime(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
	date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).hour(.defaultDigits(amPM: .omitted)).minute())
}

/// The day, in Korean like the rest of the app.
public func clockDay(_ date: Date, timeZone: TimeZone) -> String {
	date.formatted(Date.FormatStyle(locale: Locale(identifier: "ko_KR"), timeZone: timeZone).month().day().weekday(.wide))
}
