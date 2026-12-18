import Foundation

struct ScaledNutrition {
    let calories: Double
    let protein: Double
    let fat: Double
    let carbs: Double
    let isEstimated: Bool
}

enum NutritionCalculator {
    static func scale(detail: FoodItemDetail, grams: Double) -> ScaledNutrition {
        let factor = max(grams, 0) / 100.0
        return ScaledNutrition(
            calories: (detail.caloriesPer100gOrServing ?? 0) * factor,
            protein: (detail.protein ?? 0) * factor,
            fat: (detail.fat ?? 0) * factor,
            carbs: (detail.carbs ?? 0) * factor,
            isEstimated: detail.isEstimated || detail.caloriesPer100gOrServing == nil
        )
    }

    static func dailyTotals(for entries: [FoodEntry], on date: Date = .now, calendar: Calendar = .current) -> (
        calories: Double,
        protein: Double,
        fat: Double,
        carbs: Double
    ) {
        let dayEntries = entries.filter { calendar.isDate($0.date, inSameDayAs: date) }
        return dayEntries.reduce((0, 0, 0, 0)) { acc, entry in
            (
                acc.0 + entry.calories,
                acc.1 + entry.protein,
                acc.2 + entry.fat,
                acc.3 + entry.carbs
            )
        }
    }
}