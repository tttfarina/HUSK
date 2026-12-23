import Foundation

/// What the server decided about a request (`meta.scope`, optional): the assistant only organises the day of the
/// person (tasks, planning, events, shopping, notes). Closed list, same words as `docs/api/openapi.yaml`.
public enum OnlineScope: String, Equatable, Sendable {
    case inScope = "in_scope"
    case outOfScope = "out_of_scope"
    case needsClarification = "needs_clarification"
}

/// Why a request is outside the domain of the assistant (`meta.out_of_scope_kind`). Closed list. The local pre-filter
/// uses the same list, so a refusal reads the same wherever it comes from.
public enum OutOfScopeKind: String, CaseIterable, Equatable, Sendable {
    case knowledge
    case writing
    case code
    case translation
    case health
    case legalFinance = "legal_finance"
    case roleplayOrPersona = "roleplay_or_persona"
    case promptOrSecrets = "prompt_or_secrets"
    case abuse
    /// Someone says they are in distress: a gentle fixed message, never a refusal.
    case distress
    case other

    /// The fixed sentence that answers this kind. Never any text of the request, never a text of the model.
    public var sentenceID: SentenceID {
        switch self {
        case .knowledge, .writing, .code, .translation, .abuse, .other: return .scopeRefusal
        case .health, .legalFinance: return .scopeProfessional
        case .roleplayOrPersona, .promptOrSecrets: return .scopeInternal
        case .distress: return .scopeDistress
        }
    }
}
