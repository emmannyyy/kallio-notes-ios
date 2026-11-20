import Foundation

public func savedAgo(then: Double, now: Double) -> String {
    let sec = max(0, Int(((now - then) / 1000).rounded()))
    if sec < 45 { return "just now" }
    let min = Int((Double(sec) / 60).rounded())
    if min < 60 { return min == 1 ? "1 min ago" : "\(min) min ago" }
    let hr = Int((Double(min) / 60).rounded())
    if hr < 48 { return hr == 1 ? "1 hr ago" : "\(hr) hr ago" }
    let day = Int((Double(hr) / 24).rounded())
    return day == 1 ? "1 day ago" : "\(day) days ago"
}
