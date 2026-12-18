import Foundation

struct AIAssistantResponse {
    let message: String
    let suggestions: [FoodItemDetail]
    let usedFallback: Bool
}

struct AIAssistantService {
    func reply(
        prompt: String,
        remainingCalories: Double,
        allergies: [String],
        preferences: [String],
        cachedRecipes: [FoodItemDetail]
    ) async -> AIAssistantResponse {
        // Sem backend configurado para o protótipo: usa fallback local determinístico
        // (evita expor chaves e mantém o fluxo funcional sem quota externa).
        let targetKcal = max(remainingCalories, 150)
        let allergyText = allergies.isEmpty ? "nenhuma registada" : allergies.joined(separator: ", ")
        let prefText = preferences.isEmpty ? "sem restrições específicas" : preferences.joined(separator: ", ")

        let safeCached = cachedRecipes.filter { item in
            let blob = ([item.name] + item.ingredients).joined(separator: " ").lowercased()
            return !allergies.contains { allergy in
                let clean = allergy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !clean.isEmpty && blob.contains(clean)
            }
        }

        let suggestions: [FoodItemDetail]
        if !safeCached.isEmpty {
            suggestions = Array(safeCached.prefix(2))
        } else {
            suggestions = [
                FoodItemDetail(
                    id: "fallback-bowl-frango",
                    name: "Tigela de Frango, Arroz e Legumes",
                    brand: "Sugestão local",
                    imageURL: nil,
                    caloriesPer100gOrServing: min(targetKcal, 165),
                    protein: 18,
                    fat: 4,
                    carbs: 15,
                    ingredients: ["Peito de frango", "Arroz cozido", "Brócolos", "Azeite"],
                    instructions: "Grelha o frango, junta o arroz e os legumes cozidos a vapor e tempera com um fio de azeite.",
                    isEstimated: true,
                    sourceLabel: "Estimativa local (sem quota de IA)"
                )
            ]
        }

        let text = """
        Modo local ativo (sem consumo de quota externa). Com cerca de \(Int(targetKcal)) kcal restantes, alergias (\(allergyText)) e preferências (\(prefText)), podes abrir uma das sugestões abaixo para ajustar a quantidade e registar no diário.
        """

        return AIAssistantResponse(
            message: text,
            suggestions: suggestions,
            usedFallback: true
        )
    }
}