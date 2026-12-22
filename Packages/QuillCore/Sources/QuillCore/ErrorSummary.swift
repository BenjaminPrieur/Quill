import Foundation

/// Describes an error without its message, which can quote the text being checked.
public enum ErrorSummary {
    public static func describe(_ error: any Error) -> String {
        let bridged = error as NSError
        var summary = "\(bridged.domain) \(bridged.code)"
        // The case name of an enum with a payload. The payload itself is never read.
        let mirror = Mirror(reflecting: error)
        if mirror.displayStyle == .enum, let name = mirror.children.first?.label { summary += " (\(name))" }
        if let cause = bridged.userInfo[NSUnderlyingErrorKey] as? NSError {
            summary += ", caused by \(cause.domain) \(cause.code)"
        }
        return summary
    }
}
