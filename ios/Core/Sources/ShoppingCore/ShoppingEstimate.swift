import Foundation

public enum ShoppingEstimate {
    /// Estimated minutes for the "Do the shopping" task: 20 min plus 2 min per article,
    /// rounded up to 5, at most 120. Always inside `TaskLimits.validMinutes`.
    public static func minutes(forItemCount count: Int) -> Int {
        let raw = 20 + 2 * max(count, 0)
        let rounded = ((raw + 4) / 5) * 5
        return min(rounded, 120)
    }
}
