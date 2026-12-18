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
    private let recipeEstimator = RecipeNutritionEstimator()
    private let maxCachedItems: Int

    init(
        offService: OpenFoodFactsService = OpenFoodFactsService(),
        mealDBService: TheMealDBService = TheMealDBService(),
        maxCachedItems: Int = 150
    ) {
        self.offService = offService
        self.mealDBService = mealDBService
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
        async let mealTask = fetchMealDB(query: trimmed)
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
            print("OFF \(query): \(items.count) itens")
            return (items, nil)
        } catch {
            print("OFF ERRO \(query):", error)
            return ([], "Open Food Facts indisponível")
        }
    }

    private func fetchMealDB(query: String) async -> (items: [FoodItemDetail], error: String?) {
        do {
            let rawItems = try await mealDBService.searchRecipes(query: query)
            var enriched: [FoodItemDetail] = []
            enriched.reserveCapacity(rawItems.count)

            for (index, item) in rawItems.enumerated() {
                if index < 3 {
                    enriched.append(await recipeEstimator.enrich(recipe: item))
                } else {
                    enriched.append(item)
                }
            }
            return (enriched, nil)
        } catch {
            print("MealDB ERRO \(query):", error)
            return ([], "TheMealDB indisponível")
        }
    }

    private func cacheKey(for item: FoodItemDetail) -> String {
        let source = item.sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(source)|\(name)"
    }

    private func storeInCache(_ items: [FoodItemDetail], in context: ModelContext) {
        let existingDescriptor = FetchDescriptor<CachedFoodItem>()
        let existing = (try? context.fetch(existingDescriptor)) ?? []
        var byKey = Dictionary(uniqueKeysWithValues: existing.map { ($0.externalID, $0) })

        for item in items {
            let key = cacheKey(for: item)
            if let current = byKey[key] {
                current.name = item.name
                current.imageURLString = item.imageURL
                current.caloriesPer100gOrServing = item.caloriesPer100gOrServing
                current.protein = item.protein
                current.fat = item.fat
                current.carbs = item.carbs
                current.ingredients = item.ingredients
                current.instructions = item.instructions
                current.sourceLabel = item.sourceLabel
                current.isEstimated = item.isEstimated
                current.lastAccessedAt = .now
            } else {
                let record = CachedFoodItem.fromDetail(item)
                record.externalID = key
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
        for stale in items.dropFirst(maxCachedItems) {
            context.delete(stale)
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