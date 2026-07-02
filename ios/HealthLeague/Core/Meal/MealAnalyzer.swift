import SwiftUI

/// Photo → nutrition estimation boundary.
/// V1 ships only the stub (frontend-plan §9); the capture & correction UI
/// is built against the placeholder shape below.
protocol MealAnalyzer: Sendable {
    func analyze(_ image: UIImage?) async throws -> MealAnalysis
}

// TODO: real meal analysis (Claude vision) — swapping the real analyzer in
// should touch exactly this file plus DI wiring.
struct StubMealAnalyzer: MealAnalyzer {
    func analyze(_ image: UIImage?) async throws -> MealAnalysis {
        // Mimic a fast on-device-feeling detection pass.
        try await Task.sleep(for: .milliseconds(400))
        return MealAnalysis(
            items: ["Grilled salmon", "Quinoa", "Avocado"],
            kcal: 540,
            protein: 38,
            carbs: 42,
            fat: 22,
            detectionLine: "✨ Detected in 0.4s",
            isStubbed: true
        )
    }
}
