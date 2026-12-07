import Foundation

enum ISO8601DateParsing {
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let standard = Date.ISO8601FormatStyle(includingFractionalSeconds: false)

    static func parse(_ value: String) -> Date? {
        (try? fractional.parse(value)) ?? (try? standard.parse(value))
    }

    static func format(_ date: Date) -> String {
        fractional.format(date)
    }
}
