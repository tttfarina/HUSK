// swift-tools-version: 5.9
import PackageDescription

// Logic and data model of the app, free of any UI so it can be tested alone.
// macOS 14 is declared only so `swift test` can run on a Mac without a simulator.
let package = Package(
    name: "CaptureCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CaptureCore", targets: ["CaptureCore"]),
        .library(name: "ProfileCore", targets: ["ProfileCore"]),
        .library(name: "TaskCore", targets: ["TaskCore"]),
        .library(name: "PlannerCore", targets: ["PlannerCore"]),
        .library(name: "PrioritizationCore", targets: ["PrioritizationCore"]),
        .library(name: "ShoppingCore", targets: ["ShoppingCore"]),
        .library(name: "TriageCore", targets: ["TriageCore"]),
        .library(name: "OnboardingCore", targets: ["OnboardingCore"]),
        .library(name: "PlanCore", targets: ["PlanCore"]),
        .library(name: "CompletionCore", targets: ["CompletionCore"]),
        .library(name: "IntentCore", targets: ["IntentCore"]),
        .library(name: "AdaptationCore", targets: ["AdaptationCore"]),
        .library(name: "ProgressCore", targets: ["ProgressCore"]),
        .library(name: "ConversationCore", targets: ["ConversationCore"]),
        .library(name: "VoiceCore", targets: ["VoiceCore"])
    ],
    targets: [
        .target(name: "CaptureCore"),
        .testTarget(name: "CaptureCoreTests", dependencies: ["CaptureCore"]),
        .target(name: "ProfileCore"),
        .testTarget(name: "ProfileCoreTests", dependencies: ["ProfileCore"]),
        // TaskCore depends on CaptureCore only for the TaskCreating protocol.
        .target(name: "TaskCore", dependencies: ["CaptureCore"]),
        .testTarget(name: "TaskCoreTests", dependencies: ["TaskCore", "CaptureCore"]),
        // PlannerCore: day planner rules. Uses TaskItem from TaskCore (no duplicate task model).
        .target(name: "PlannerCore", dependencies: ["TaskCore"]),
        .testTarget(name: "PlannerCoreTests", dependencies: ["PlannerCore", "TaskCore"]),
        // PrioritizationCore: priority square (Eisenhower) rules on TaskItem. No second task model.
        .target(name: "PrioritizationCore", dependencies: ["TaskCore"]),
        .testTarget(name: "PrioritizationCoreTests", dependencies: ["PrioritizationCore", "TaskCore"]),
        // ShoppingCore: shopping list. Depends on TaskCore only for "Add to my day".
        .target(name: "ShoppingCore", dependencies: ["TaskCore"]),
        .testTarget(name: "ShoppingCoreTests", dependencies: ["ShoppingCore", "TaskCore"]),
        // TriageCore: brain dump and one-at-a-time sorting of notes (notes -> tasks / articles, archived).
        .target(name: "TriageCore", dependencies: ["CaptureCore", "TaskCore", "ShoppingCore"]),
        .testTarget(name: "TriageCoreTests", dependencies: ["TriageCore", "CaptureCore", "TaskCore", "ShoppingCore"]),
        // OnboardingCore: short welcome (goal suggestions, first action). Uses ProfileCore (name, birth date, resume) and TaskCore (first task).
        .target(name: "OnboardingCore", dependencies: ["ProfileCore", "TaskCore"]),
        .testTarget(name: "OnboardingCoreTests", dependencies: ["OnboardingCore", "ProfileCore", "TaskCore"]),
        // PlanCore: from a goal to a planned program (proposals, questions, deterministic generation, safety rules).
        // The question and proposal banks are embedded as the "Banks" resource folder: a copy of backend/banks made by
        // ios/scripts/sync-banks.py (never edited by hand). Reuses PlannerCore (blocks, free slots) and TaskCore (tasks).
        .target(
            name: "PlanCore",
            dependencies: ["TaskCore", "PlannerCore", "ProfileCore", "OnboardingCore"],
            resources: [.copy("Banks")]),
        .testTarget(
            name: "PlanCoreTests",
            dependencies: ["PlanCore", "TaskCore", "PlannerCore", "ProfileCore", "OnboardingCore"]),
        // CompletionCore: as-you-type completion of a sentence and closed refinement questions, from banks written
        // in advance (no network, no AI). The banks are the "Banks" resource folder: a copy of backend/banks made by
        // ios/scripts/sync-banks.py. Only OnboardingCore is used (language, Localized). The tests also use PlanCore
        // to check that the links to plan proposals exist, and replay the shared cases of backend/test/fixtures
        // (copied into "Fixtures" by the same script).
        .target(
            name: "CompletionCore",
            dependencies: ["OnboardingCore"],
            resources: [.copy("Banks")]),
        .testTarget(
            name: "CompletionCoreTests",
            dependencies: ["CompletionCore", "OnboardingCore", "PlanCore"],
            resources: [.copy("Fixtures")]),
        // IntentCore: what the person types in the command bar -> an intention (closed bank, deterministic), closed
        // questions, inert action cards to approve, and the application / undo of approved cards through the existing
        // stores. The bank is "Banks/intents.json", edited here for now (not copied by sync-banks.py); it is meant to move
        // to backend/banks later. Reuses the text folding of CompletionCore and the completion engine (goal detection).
        .target(
            name: "IntentCore",
            dependencies: [
                "CompletionCore", "OnboardingCore", "CaptureCore", "TaskCore", "ShoppingCore", "PrioritizationCore",
                "ProfileCore"
            ],
            resources: [.copy("Banks")]),
        .testTarget(
            name: "IntentCoreTests",
            dependencies: [
                "IntentCore", "CompletionCore", "OnboardingCore", "CaptureCore", "TaskCore", "ShoppingCore",
                "PrioritizationCore", "ProfileCore"
            ]),
        // AdaptationCore: adapting the day to the person (learned durations, tired / short on time / something came up,
        // day load gauge, end of day). Local and deterministic: no network, no AI, no health data. It only builds inert
        // proposals (IntentCore cards) that the person approves; the writes go through the existing stores. The fixed
        // messages are the "Banks/adaptation.json" resource (edited here for now, like the intent bank).
        .target(
            name: "AdaptationCore",
            dependencies: ["IntentCore", "TaskCore", "PlannerCore", "OnboardingCore"],
            resources: [.copy("Banks")]),
        .testTarget(
            name: "AdaptationCoreTests",
            dependencies: ["AdaptationCore", "IntentCore", "TaskCore", "PlannerCore", "OnboardingCore", "CaptureCore", "ShoppingCore"]),
        // ProgressCore: the plant that grows with active days (energy, 8 stages, thresholds, forgiveness days, fixed
        // encouragement messages). No UI API. Growth only goes up: nothing here lowers a stage or counts a missed day.
        // Uses ProfileCore (assistant tone) and OnboardingCore (language, Localized).
        .target(name: "ProgressCore", dependencies: ["ProfileCore", "OnboardingCore"]),
        .testTarget(name: "ProgressCoreTests", dependencies: ["ProgressCore", "ProfileCore", "OnboardingCore"]),
        // ConversationCore: the assistant as a conversation (messages, thread, replies, local responder, router,
        // fixed sentence banks by tone). No UI API. The local side needs no network. The "Online" folder holds the
        // online assistant: the contract of POST /v1/assistant/turn (strict decoding), the filter of personal data, the
        // minimal context, the conversion of actions into cards to approve, the anonymous session (Keychain), the
        // consent and the gate. Network access is a small `OnlineTransport` (URLSession, no third-party library), so
        // every test uses a fake one. The router asks it only after consent and falls back to the local responder.
        // The sentences are the "Banks/conversation.json" resource (edited here for now, like the intent bank).
        .target(
            name: "ConversationCore",
            dependencies: [
                "IntentCore", "AdaptationCore", "ProfileCore", "OnboardingCore", "CaptureCore", "TaskCore", "ShoppingCore"
            ],
            resources: [.copy("Banks")]),
        .testTarget(
            name: "ConversationCoreTests",
            dependencies: [
                "ConversationCore", "IntentCore", "AdaptationCore", "ProfileCore", "OnboardingCore", "CompletionCore",
                "CaptureCore", "TaskCore", "ShoppingCore"
            ]),
        // VoiceCore: dictation state machine, spoken-text clean-up and spoken-reply rules. No Apple speech API, no
        // dependency: the Speech / AVFoundation layer lives in the app (AppSources/Voice). Audio never reaches this module.
        .target(name: "VoiceCore"),
        .testTarget(name: "VoiceCoreTests", dependencies: ["VoiceCore"])
    ]
)
