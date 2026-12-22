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
        .library(name: "OnboardingCore", targets: ["OnboardingCore"])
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
        .testTarget(name: "OnboardingCoreTests", dependencies: ["OnboardingCore", "ProfileCore", "TaskCore"])
    ]
)
