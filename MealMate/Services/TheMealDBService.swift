import Foundation

struct TheMealDBService {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func searchRecipes(query: String) async throws -> [FoodItemDetail] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "https://www.themealdb.com/api/json/v1/1/search.php")!
        components.queryItems = [.init(name: "s", value: trimmed)]

        guard let url = components.url else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(MealDBSearchResponse.self, from: data)
        return (decoded.meals ?? []).map { $0.toFoodItemDetail() }
    }
}

// MARK: - DTOs da API TheMealDB

private struct MealDBSearchResponse: Decodable {
    let meals: [MealDBRecipeDTO]?
}

private struct MealDBRecipeDTO: Decodable {
    let idMeal: String
    let strMeal: String
    let strCategory: String?
    let strArea: String?
    let strInstructions: String?
    let strMealThumb: String?

    let strIngredient1: String?; let strIngredient2: String?; let strIngredient3: String?
    let strIngredient4: String?; let strIngredient5: String?; let strIngredient6: String?
    let strIngredient7: String?; let strIngredient8: String?; let strIngredient9: String?
    let strIngredient10: String?; let strIngredient11: String?; let strIngredient12: String?

    let strMeasure1: String?; let strMeasure2: String?; let strMeasure3: String?
    let strMeasure4: String?; let strMeasure5: String?; let strMeasure6: String?
    let strMeasure7: String?; let strMeasure8: String?; let strMeasure9: String?
    let strMeasure10: String?; let strMeasure11: String?; let strMeasure12: String?

    func toFoodItemDetail() -> FoodItemDetail {
        let pairs: [(String?, String?)] = [
            (strMeasure1, strIngredient1), (strMeasure2, strIngredient2),
            (strMeasure3, strIngredient3), (strMeasure4, strIngredient4),
            (strMeasure5, strIngredient5), (strMeasure6, strIngredient6),
            (strMeasure7, strIngredient7), (strMeasure8, strIngredient8),
            (strMeasure9, strIngredient9), (strMeasure10, strIngredient10),
            (strMeasure11, strIngredient11), (strMeasure12, strIngredient12)
        ]

        let ingredients = pairs.compactMap { measure, ingredient -> String? in
            guard let ing = ingredient?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !ing.isEmpty else {
                return nil
            }
            let meas = measure?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return meas.isEmpty ? ing : "\(meas) — \(ing)"
        }

        let subtitleParts = [strCategory, strArea]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let cleanThumb = strMealThumb?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceText: String
        if subtitleParts.isEmpty {
            sourceText = "TheMealDB (Receita sem kcal verificadas)"
        } else {
            sourceText = "TheMealDB • \(subtitleParts.joined(separator: " • ")) (sem kcal)"
        }

        let cleanInstructions = strInstructions?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // O TheMealDB não fornece valores calóricos verificados por defeito
        return FoodItemDetail(
            name: strMeal.trimmingCharacters(in: .whitespacesAndNewlines),
            imageURL: cleanThumb?.isEmpty == false ? cleanThumb : nil,
            caloriesPer100gOrServing: nil,
            protein: nil,
            fat: nil,
            carbs: nil,
            ingredients: ingredients,
            instructions: cleanInstructions?.isEmpty == false ? cleanInstructions : nil,
            isEstimated: true,
            sourceLabel: sourceText
        )
    }
}