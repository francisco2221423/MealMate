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
            return (items, nil)
        } catch {
            return ([], "Open Food Facts indisponível")
        }
    }

    private func fetchMealDB(query: String) async -> (items: [FoodItemDetail], error: String?) {
        do {
            let items = try await mealDBService.searchRecipes(query: query)
            return (items, nil)
        } catch {
            return ([], "TheMealDB indisponível")
        }
    }

    private func storeInCache(_ items: [FoodItemDetail], in context: ModelContext) {
        let existingDescriptor = FetchDescriptor<CachedFoodItem>()
        let existing = (try? context.fetch(existingDescriptor)) ?? []
        var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.externalID, $0) })

        for item in items {
            if let current = byID[item.id] {
                current.name = item.name
                current.brandOrCategory = item.brand
                current.imageURLString = item.imageURL?.absoluteString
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
                context.insert(record)
                byID[item.id] = record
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
        for item in local + remote where seen.insert(item.id).inserted {
            output.append(item)
        }
        return output
    }
}