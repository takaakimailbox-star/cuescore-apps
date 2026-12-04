import Foundation

/// Gate2 (2026-11-25): the time text the Web engine writes into events (`new Date().toISOString()`: UTC, milliseconds, "Z").
public enum PolysciasClock {
    public static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}
