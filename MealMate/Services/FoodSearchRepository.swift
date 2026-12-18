import Foundation
import SwiftData

struct SearchOutcome {
    let items: [FoodItemDetail]
    let fromCacheOnly: Bool
    let notice: String?
}

@MainActor
final class FoodSearchRepository {
    private let offService: OpenFoodFactsService
    private let mealDBService: TheMealDBService
    private let recipeEstimator: RecipeNutritionEstimator
    private let maxCachedItems: Int

    init(
        offService: OpenFoodFactsService = OpenFoodFactsService(),
        mealDBService: TheMealDBService = TheMealDBService(),
        recipeEstimator: RecipeNutritionEstimator = RecipeNutritionEstimator(),
        maxCachedItems: Int = 150
    ) {
        self.offService = offService
        self.mealDBService = mealDBService
        self.recipeEstimator = recipeEstimator
        self.maxCachedItems = maxCachedItems
    }

    func search(query: String, in context: ModelContext) async -> SearchOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            return SearchOutcome(items: [], fromCacheOnly: true, notice: nil)
        }

        let cachedMatches = fetchCachedMatches(query: trimmed, in: context)
        if cachedMatches.count >= 5 {
            cachedMatches.forEach { $0.lastAccessedAt = .now }
            try? context.save()
            return SearchOutcome(
                items: cachedMatches.map { $0.toDetail() },
                fromCacheOnly: true,
                notice: "Resultados carregados da cache local."
            )
        }

        async let offTask = fetchOFF(query: trimmed)
        async let mealTask = fetchMealDB(query: trimmed, in: context)
        let (offResult, mealResult) = await (offTask, mealTask)

        let remoteItems = offResult.items + mealResult.items
        if !remoteItems.isEmpty {
            storeInCache(remoteItems, in: context)
            pruneCacheIfNeeded(in: context)
            try? context.save()
        }

        let merged = mergeUnique(local: cachedMatches.map { $0.toDetail() }, remote: remoteItems)
        let errors = [offResult.error, mealResult.error].compactMap { $0 }

        if merged.isEmpty {
            let msg = errors.isEmpty
                ? "Sem resultados para \"\(trimmed)\"."
                : "Sem ligação ou falha nas APIs externas. Tenta novamente ou regista manualmente."
            return SearchOutcome(items: [], fromCacheOnly: false, notice: msg)
        }

        let notice: String?
        if !errors.isEmpty && !cachedMatches.isEmpty {
            notice = "A mostrar cache local; algumas fontes externas falharam."
        } else if !errors.isEmpty {
            notice = errors.joined(separator: " • ")
        } else {
            notice = nil
        }

        return SearchOutcome(items: merged, fromCacheOnly: false, notice: notice)
    }

    private func fetchCachedMatches(query: String, in context: ModelContext) -> [CachedFoodItem] {
        let descriptor = FetchDescriptor<CachedFoodItem>(
            sortBy: [SortDescriptor(\.lastAccessedAt, order: .reverse)]
        )
        let all = (try? context.fetch(descriptor)) ?? []
        let needle = query.lowercased()
        return all.filter {
            $0.name.lowercased().contains(needle) ||
            ($0.brandOrCategory?.lowercased().contains(needle) ?? false)
        }
    }

    private func fetchOFF(query: String) async -> (items: [FoodItemDetail], error: String?) {
        do {
            let items = try await offService.searchProducts(query: query, pageSize: 10)
            return (items, nil)
        } catch {
            return ([], "Open Food Facts indisponível")
        }
    }

    private func fetchMealDB(
        query: String,
        in context: ModelContext
    ) async -> (items: [FoodItemDetail], error: String?) {
        do {
            let rawItems = try await mealDBService.searchRecipes(query: query)
            let enriched = await enrichMissingRecipes(rawItems, in: context, maxNewCalculations: 3)
            return (enriched, nil)
        } catch {
            return ([], "TheMealDB indisponível")
        }
    }

    private func enrichMissingRecipes(
        _ recipes: [FoodItemDetail],
        in context: ModelContext,
        maxNewCalculations: Int
    ) async -> [FoodItemDetail] {
        let existingDescriptor = FetchDescriptor<CachedFoodItem>()
        let existing = (try? context.fetch(existingDescriptor)) ?? []
        let cachedByKey = Dictionary(
            existing.map { ($0.externalID, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var output: [FoodItemDetail] = []
        output.reserveCapacity(recipes.count)
        var newCalculations = 0

        for recipe in recipes {
            let key = cacheKey(for: recipe)

            if let cached = cachedByKey[key],
               cached.nutritionCalculatedAt != nil || cached.caloriesPer100gOrServing != nil {
                output.append(cached.toDetail())
                continue
            }

            if recipe.caloriesPer100gOrServing != nil {
                output.append(recipe)
                continue
            }

            if newCalculations < maxNewCalculations && !recipe.ingredients.isEmpty {
                newCalculations += 1
                let enriched = await recipeEstimator.enrich(recipe: recipe)
                output.append(enriched)
            } else {
                output.append(recipe)
            }
        }

        return output
    }

    private func cacheKey(for item: FoodItemDetail) -> String {
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let source = item.sourceLabel.lowercased()
        if source.contains("themealdb") {
            return "themealdb|\(name)"
        }
        return "\(source)|\(name)"
    }

    private func storeInCache(_ items: [FoodItemDetail], in context: ModelContext) {
        let existingDescriptor = FetchDescriptor<CachedFoodItem>()
        let existing = (try? context.fetch(existingDescriptor)) ?? []
        var byKey = Dictionary(
            existing.map { ($0.externalID, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for item in items {
            let key = cacheKey(for: item)
            let hasCalories = item.caloriesPer100gOrServing != nil

            if let current = byKey[key] {
                current.name = item.name
                current.imageURLString = item.imageURL
                current.ingredients = item.ingredients
                current.instructions = item.instructions
                current.lastAccessedAt = .now

                // Não sobrescreve calorias já calculadas com um item vazio
                if hasCalories {
                    current.caloriesPer100gOrServing = item.caloriesPer100gOrServing
                    current.protein = item.protein
                    current.fat = item.fat
                    current.carbs = item.carbs
                    current.sourceLabel = item.sourceLabel
                    current.isEstimated = item.isEstimated
                    current.nutritionCalculatedAt = current.nutritionCalculatedAt ?? .now
                } else if current.caloriesPer100gOrServing == nil {
                    current.sourceLabel = item.sourceLabel
                    current.isEstimated = item.isEstimated
                }
            } else {
                let record = CachedFoodItem.fromDetail(item)
                record.externalID = key
                record.nutritionCalculatedAt = hasCalories ? .now : nil
                context.insert(record)
                byKey[key] = record
            }
        }
    }

    private func pruneCacheIfNeeded(in context: ModelContext) {
        let descriptor = FetchDescriptor<CachedFoodItem>(
            sortBy: [SortDescriptor(\.lastAccessedAt, order: .reverse)]
        )
        let items = (try? context.fetch(descriptor)) ?? []
        guard items.count > maxCachedItems else { return }

        // Apaga primeiro os itens sem calorias; só depois corta os calculados mais antigos
        let uncalculated = items.filter { $0.caloriesPer100gOrServing == nil }
        let calculated = items.filter { $0.caloriesPer100gOrServing != nil }

        let overflow = items.count - maxCachedItems
        let toDeleteFromUncalculated = uncalculated.suffix(overflow)
        for stale in toDeleteFromUncalculated {
            context.delete(stale)
        }

        let remainingOverflow = max(0, overflow - toDeleteFromUncalculated.count)
        if remainingOverflow > 0 {
            for stale in calculated.suffix(remainingOverflow) {
                context.delete(stale)
            }
        }
    }

    private func mergeUnique(local: [FoodItemDetail], remote: [FoodItemDetail]) -> [FoodItemDetail] {
        var seen = Set<String>()
        var output: [FoodItemDetail] = []
        for item in local + remote where seen.insert(cacheKey(for: item)).inserted {
            output.append(item)
        }
        return output
    }
}