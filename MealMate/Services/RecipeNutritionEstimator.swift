import Foundation

actor RecipeNutritionEstimator {
    private let offService: OpenFoodFactsService
    private var ingredientCache: [String: FoodItemDetail?] = [:]

    init(offService: OpenFoodFactsService = OpenFoodFactsService()) {
        self.offService = offService
    }

    func enrich(recipe: FoodItemDetail, maxIngredients: Int = 8) async -> FoodItemDetail {
        guard !recipe.ingredients.isEmpty else { return recipe }

        let targets = Array(recipe.ingredients.prefix(maxIngredients))
        let parsed = targets.map { parseIngredientLine($0) }

        var totalCalories: Double = 0
        var totalProtein: Double = 0
        var totalFat: Double = 0
        var totalCarbs: Double = 0
        var matchedCount = 0

        // Limita concorrência para não sobrecarregar o Open Food Facts
        await withTaskGroup(of: (ParsedIngredient, FoodItemDetail?).self) { group in
            var iterator = parsed.makeIterator()
            let maxConcurrent = 3

            for _ in 0..<maxConcurrent {
                if let next = iterator.next() {
                    group.addTask {
                        let match = await self.lookupIngredient(query: next.query)
                        return (next, match)
                    }
                }
            }

            while let (info, match) = await group.next() {
                if let match, let kcalPer100 = match.caloriesPer100gOrServing {
                    let factor = info.estimatedGrams / 100.0
                    totalCalories += kcalPer100 * factor
                    totalProtein += (match.protein ?? 0) * factor
                    totalFat += (match.fat ?? 0) * factor
                    totalCarbs += (match.carbs ?? 0) * factor
                    matchedCount += 1
                }

                if let next = iterator.next() {
                    group.addTask {
                        let match = await self.lookupIngredient(query: next.query)
                        return (next, match)
                    }
                }
            }
        }

        guard matchedCount > 0 else { return recipe }

        let updatedSource = "\(recipe.sourceLabel) • kcal est. OFF (\(matchedCount)/\(targets.count) ing.)"

        return FoodItemDetail(
            name: recipe.name,
            imageURL: recipe.imageURL,
            caloriesPer100gOrServing: totalCalories,
            protein: totalProtein,
            fat: totalFat,
            carbs: totalCarbs,
            ingredients: recipe.ingredients,
            instructions: recipe.instructions,
            isEstimated: true,
            sourceLabel: updatedSource
        )
    }

    private func lookupIngredient(query: String) async -> FoodItemDetail? {
        let key = query.lowercased()
        if let cached = ingredientCache[key] {
            return cached
        }

        do {
            let results = try await offService.searchProducts(query: query, pageSize: 5)
            // Prefere itens que tenham calorias por 100g preenchidas
            let best = results.first(where: { $0.caloriesPer100gOrServing != nil }) ?? results.first
            ingredientCache[key] = best
            return best
        } catch {
            ingredientCache[key] = nil
            return nil
        }
    }

    private struct ParsedIngredient {
        let query: String
        let estimatedGrams: Double
    }

    private func parseIngredientLine(_ line: String) -> ParsedIngredient {
        // Formato atual do TheMealDB: "2 tbsp — Olive Oil" ou apenas "Garlic"
        let parts = line.components(separatedBy: "—")
        let measurePart = parts.count > 1 ? parts[0].lowercased() : ""
        let rawName = (parts.last ?? line)
            .replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let grams = estimateGrams(from: measurePart)
        return ParsedIngredient(
            query: rawName.isEmpty ? line : rawName,
            estimatedGrams: grams
        )
    }

    private func estimateGrams(from measure: String) -> Double {
        let normalized = measure.replacingOccurrences(of: ",", with: ".")
        let number = extractFirstNumber(from: normalized) ?? 1

        if normalized.contains("kg") { return number * 1000 }
        if normalized.contains("g") && !normalized.contains("mg") { return number }
        if normalized.contains("ml") { return number }
        if normalized.contains("tbsp") || normalized.contains("tablespoon") { return number * 15 }
        if normalized.contains("tsp") || normalized.contains("teaspoon") { return number * 5 }
        if normalized.contains("cup") { return number * 200 }
        return 100
    }

    private func extractFirstNumber(from text: String) -> Double? {
        // Suporta frações simples tipo "1/2" e decimais tipo "150"
        if let range = text.range(of: #"(\d+)\s*/\s*(\d+)"#, options: .regularExpression) {
            let frac = text[range].split(separator: "/")
            if frac.count == 2,
               let num = Double(frac[0].trimmingCharacters(in: .whitespaces)),
               let den = Double(frac[1].trimmingCharacters(in: .whitespaces)),
               den != 0 {
                return num / den
            }
        }
        if let range = text.range(of: #"\d+(\.\d+)?"#, options: .regularExpression) {
            return Double(text[range])
        }
        return nil
    }
}