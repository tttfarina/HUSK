import Foundation

/// Chooses the first action. A pure function of what the person chose or wrote.
public enum FirstActionSelector {
    /// 1. A suggestion that was tapped (and not edited) decides.
    /// 2. Else free text decides when it clearly matches a suggestion.
    /// 3. Else "Empty my head".
    public static func action(selectedSuggestionId: String?, text: String, matcher: GoalMatcher) -> FirstAction {
        if let id = selectedSuggestionId, let suggestion = GoalCatalog.suggestion(withId: id) {
            return FirstActions.action(suggestion.firstAction)
        }
        if let match = matcher.confidentMatch(for: text) {
            return FirstActions.action(match.suggestion.firstAction)
        }
        return FirstAction.fallback
    }
}
