import Foundation
import SwiftData

@Model
final class CachedFoodItem {
    @Attribute(.unique) var externalID: String
    var name: String
    var brandOrCategory: String?
    var imageURLString: String?
    var caloriesPer100gOrServing: Double?
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    var ingredients: [String]
    var instructions: String?
    var sourceLabel: String
    var isEstimated: Bool
    var lastAccessedAt: Date
    var nutritionCalculatedAt: Date?

    init(
        externalID: String,
        name: String,
        brandOrCategory: String? = nil,
        imageURLString: String? = nil,
        caloriesPer100gOrServing: Double? = nil,
        protein: Double? = nil,
        fat: Double? = nil,
        carbs: Double? = nil,
        ingredients: [String] = [],
        instructions: String? = nil,
        sourceLabel: String,
        isEstimated: Bool = false,
        lastAccessedAt: Date = .now,
        nutritionCalculatedAt: Date? = nil
    ) {
        self.externalID = externalID
        self.name = name
        self.brandOrCategory = brandOrCategory
        self.imageURLString = imageURLString
        self.caloriesPer100gOrServing = caloriesPer100gOrServing
        self.protein = protein
        self.fat = fat
        self.carbs = carbs
        self.ingredients = ingredients
        self.instructions = instructions
        self.sourceLabel = sourceLabel
        self.isEstimated = isEstimated
        self.lastAccessedAt = lastAccessedAt
        self.nutritionCalculatedAt = nutritionCalculatedAt
    }

    var hasIncompleteNutrition: Bool {
        caloriesPer100gOrServing == nil
    }

    func toDetail() -> FoodItemDetail {
        FoodItemDetail(
            name: name,
            imageURL: imageURLString,
            caloriesPer100gOrServing: caloriesPer100gOrServing,
            protein: protein,
            fat: fat,
            carbs: carbs,
            ingredients: ingredients,
            instructions: instructions,
            isEstimated: isEstimated,
            sourceLabel: sourceLabel
        )
    }

    static func fromDetail(_ detail: FoodItemDetail, now: Date = .now) -> CachedFoodItem {
        let name = detail.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let source = detail.sourceLabel.lowercased()
        let normalizedKey = source.contains("themealdb")
            ? "themealdb|\(name)"
            : "\(source)|\(name)"

        return CachedFoodItem(
            externalID: normalizedKey,
            name: detail.name,
            brandOrCategory: nil,
            imageURLString: detail.imageURL,
            caloriesPer100gOrServing: detail.caloriesPer100gOrServing,
            protein: detail.protein,
            fat: detail.fat,
            carbs: detail.carbs,
            ingredients: detail.ingredients,
            instructions: detail.instructions,
            sourceLabel: detail.sourceLabel,
            isEstimated: detail.isEstimated,
            lastAccessedAt: now,
            nutritionCalculatedAt: detail.caloriesPer100gOrServing != nil ? now : nil
        )
    }
}