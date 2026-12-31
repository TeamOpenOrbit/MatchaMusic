import Foundation

/// When the digits next change. Every time zone in use is whole minutes away from UTC.
public func nextMinute(after date: Date) -> Date {
	Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
}

/// Hours and minutes, 12 or 24 as the locale is set, without the word for morning or evening. Written
/// out here, because macOS 15 and later versions leave that word out in different ways.
public func clockTime(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
	var calendar = Calendar(identifier: .gregorian)
	calendar.timeZone = timeZone
	let (hour, minute) = (calendar.component(.hour, from: date), calendar.component(.minute, from: date))
	let minutes = (minute < 10 ? ":0" : ":") + String(minute)
	switch locale.hourCycle {
	case .zeroToEleven, .oneToTwelve: return String(hour % 12 == 0 ? 12 : hour % 12) + minutes
	default: return (hour < 10 ? "0" : "") + String(hour) + minutes
	}
}

/// The day, in Korean like the rest of the app.
public func clockDay(_ date: Date, timeZone: TimeZone) -> String {
	date.formatted(Date.FormatStyle(locale: Locale(identifier: "ko_KR"), timeZone: timeZone).month().day().weekday(.wide))
}
