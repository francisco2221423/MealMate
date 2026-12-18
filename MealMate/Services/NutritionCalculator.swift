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
        let safeGrams = max(grams, 0)
        let factor = safeGrams / 100.0

        let baseCalories = detail.caloriesPer100gOrServing ?? 0
        let calories: Double = baseCalories * factor
        let protein: Double = (detail.protein ?? 0) * factor
        let fat: Double = (detail.fat ?? 0) * factor
        let carbs: Double = (detail.carbs ?? 0) * factor

        let isEstimated = detail.isEstimated || detail.caloriesPer100gOrServing == nil

        return ScaledNutrition(
            calories: calories,
            protein: protein,
            fat: fat,
            carbs: carbs,
            isEstimated: isEstimated
        )
    }

    static func dailyTotals(for entries: [FoodEntry]) -> (calories: Double, protein: Double, fat: Double, carbs: Double) {
        var totalCalories: Double = 0
        var totalProtein: Double = 0
        var totalFat: Double = 0
        var totalCarbs: Double = 0

        for entry in entries {
            totalCalories += entry.calories
            totalProtein += entry.protein ?? 0
            totalFat += entry.fat ?? 0
            totalCarbs += entry.carbs ?? 0
        }

        return (
            calories: totalCalories,
            protein: totalProtein,
            fat: totalFat,
            carbs: totalCarbs
        )
    }
}