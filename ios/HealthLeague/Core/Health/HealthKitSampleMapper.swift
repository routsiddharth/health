import Foundation
import HealthKit

/// HKSample → ingest DTO, covering exactly the backend adapter's TYPE_MAP.
/// Units are sent verbatim (the backend stores them as-is) with one rule:
/// sleep and workouts carry `value = duration in seconds, unit "s"` with the
/// stage/activity in metadata — scoring needs durations, not category codes.
enum HealthKitSampleMapper {

    /// Quantity types → (canonical HKUnit to read, unit string to send).
    static let quantityUnits: [HKQuantityTypeIdentifier: (unit: HKUnit, label: String)] = [
        .stepCount: (.count(), "count"),
        .distanceWalkingRunning: (.meter(), "m"),
        .activeEnergyBurned: (.kilocalorie(), "kcal"),
        .appleExerciseTime: (.minute(), "min"),
        .heartRate: (HKUnit.count().unitDivided(by: .minute()), "count/min"),
        .restingHeartRate: (HKUnit.count().unitDivided(by: .minute()), "count/min"),
        .heartRateVariabilitySDNN: (.secondUnit(with: .milli), "ms"),
        .vo2Max: (
            HKUnit.literUnit(with: .milli)
                .unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute())),
            "mL/kg·min"
        ),
        .bodyMass: (.gramUnit(with: .kilo), "kg"),
        .bodyFatPercentage: (.percent(), "%"),
        .height: (.meterUnit(with: .centi), "cm"),
        .dietaryEnergyConsumed: (.kilocalorie(), "kcal"),
        .dietaryProtein: (.gram(), "g"),
    ]

    static func map(_ sample: HKSample, timezone: String = TimeZone.current.identifier) -> AppleHealthEventDTO? {
        switch sample {
        case let quantity as HKQuantitySample:
            return mapQuantity(quantity, timezone: timezone)
        case let category as HKCategorySample:
            return mapCategory(category, timezone: timezone)
        case let workout as HKWorkout:
            return mapWorkout(workout, timezone: timezone)
        default:
            return nil
        }
    }

    private static func mapQuantity(_ sample: HKQuantitySample, timezone: String) -> AppleHealthEventDTO? {
        let identifier = HKQuantityTypeIdentifier(rawValue: sample.quantityType.identifier)
        guard let (unit, label) = quantityUnits[identifier] else { return nil }
        return AppleHealthEventDTO(
            typeIdentifier: sample.quantityType.identifier,
            uuid: sample.uuid.uuidString.lowercased(),
            startDate: ISODate.format(sample.startDate),
            endDate: ISODate.format(sample.endDate),
            value: sample.quantity.doubleValue(for: unit),
            unit: label,
            timezone: timezone
        )
    }

    private static func mapCategory(_ sample: HKCategorySample, timezone: String) -> AppleHealthEventDTO? {
        guard sample.categoryType.identifier == HKCategoryTypeIdentifier.sleepAnalysis.rawValue else {
            return nil
        }
        return AppleHealthEventDTO(
            typeIdentifier: sample.categoryType.identifier,
            uuid: sample.uuid.uuidString.lowercased(),
            startDate: ISODate.format(sample.startDate),
            endDate: ISODate.format(sample.endDate),
            value: sample.endDate.timeIntervalSince(sample.startDate),
            unit: "s",
            timezone: timezone,
            metadata: ["stage": sleepStageName(sample.value)]
        )
    }

    private static func mapWorkout(_ workout: HKWorkout, timezone: String) -> AppleHealthEventDTO {
        AppleHealthEventDTO(
            typeIdentifier: "HKWorkoutTypeIdentifier",
            uuid: workout.uuid.uuidString.lowercased(),
            startDate: ISODate.format(workout.startDate),
            endDate: ISODate.format(workout.endDate),
            value: workout.duration,
            unit: "s",
            timezone: timezone,
            metadata: ["activity": activityName(workout.workoutActivityType)]
        )
    }

    static func sleepStageName(_ rawValue: Int) -> String {
        switch HKCategoryValueSleepAnalysis(rawValue: rawValue) {
        case .inBed: "inBed"
        case .awake: "awake"
        case .asleepCore: "asleepCore"
        case .asleepDeep: "asleepDeep"
        case .asleepREM: "asleepREM"
        case .asleepUnspecified, .none: "asleepUnspecified"
        @unknown default: "asleepUnspecified"
        }
    }

    static func activityName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: "running"
        case .walking: "walking"
        case .cycling: "cycling"
        case .swimming: "swimming"
        case .yoga: "yoga"
        case .hiking: "hiking"
        case .rowing: "rowing"
        case .elliptical: "elliptical"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "strength"
        case .highIntensityIntervalTraining: "hiit"
        case .pilates: "pilates"
        case .dance: "dance"
        case .tennis: "tennis"
        case .soccer: "soccer"
        case .basketball: "basketball"
        default: "workout"
        }
    }
}
