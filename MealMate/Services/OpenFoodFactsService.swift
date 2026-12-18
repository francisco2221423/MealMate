import Foundation

struct OpenFoodFactsService {
    private let session: URLSession
    // Identificação recomendada pela API do Open Food Facts
    private let userAgent = "MealMate/1.0 (suporte@mealmate.app)"

    init(session: URLSession = .shared) {
        self.session = session
    }

    func searchProducts(query: String, pageSize: Int = 15) async throws -> [FoodItemDetail] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var components = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")!
        components.queryItems = [
            .init(name: "search_terms", value: trimmed),
            .init(name: "search_simple", value: "1"),
            .init(name: "action", value: "process"),
            .init(name: "json", value: "1"),
            .init(name: "page_size", value: String(pageSize)),
            .init(name: "fields", value: "code,product_name,brands,nutriments,image_url")
        ]

        guard let url = components.url else {
            throw URLError(.badURL)
        }

        let data = try await fetchData(from: url)
        let decoded = try JSONDecoder().decode(OFFSearchResponse.self, from: data)
        return decoded.products.compactMap { $0.toFoodItemDetail() }
    }

    func fetchProduct(barcode: String) async throws -> FoodItemDetail? {
        let cleanCode = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCode.isEmpty else { return nil }

        let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(cleanCode).json")!
        let data = try await fetchData(from: url)
        let decoded = try JSONDecoder().decode(OFFProductResponse.self, from: data)
        return decoded.product?.toFoodItemDetail()
    }

    private func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

// MARK: - DTOs da API Open Food Facts

private struct OFFSearchResponse: Decodable {
    let products: [OFFProductDTO]
}

private struct OFFProductResponse: Decodable {
    let product: OFFProductDTO?
}

private struct OFFProductDTO: Decodable {
    let code: String?
    let product_name: String?
    let brands: String?
    let image_url: String?
    let nutriments: [String: FlexibleDouble]?

    func toFoodItemDetail() -> FoodItemDetail? {
        guard let name = product_name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            return nil
        }

        let kcal = nutriments?["energy-kcal_100g"]?.value
        let protein = nutriments?["proteins_100g"]?.value
        let carbs = nutriments?["carbohydrates_100g"]?.value
        let fat = nutriments?["fat_100g"]?.value

        // Se não existirem calorias por 100g, assinalamos informação incompleta
        let isIncomplete = (kcal == nil)

        let cleanBrand = brands?
            .split(separator: ",")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let cleanImageURL = image_url?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let sourceText: String
        if let cleanBrand, !cleanBrand.isEmpty {
            sourceText = isIncomplete
                ? "Open Food Facts • \(cleanBrand) (Nutrição incompleta)"
                : "Open Food Facts • \(cleanBrand)"
        } else {
            sourceText = isIncomplete
                ? "Open Food Facts (Nutrição incompleta)"
                : "Open Food Facts"
        }

        return FoodItemDetail(
            name: name,
            imageURL: cleanImageURL?.isEmpty == false ? cleanImageURL : nil,
            caloriesPer100gOrServing: kcal,
            protein: protein,
            fat: fat,
            carbs: carbs,
            ingredients: [],
            instructions: nil,
            isEstimated: isIncomplete,
            sourceLabel: sourceText
        )
    }
}

private struct FlexibleDouble: Decodable {
    let value: Double?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let doubleValue = try? container.decode(Double.self) {
            value = doubleValue
        } else if let intValue = try? container.decode(Int.self) {
            value = Double(intValue)
        } else if let stringValue = try? container.decode(String.self) {
            value = Double(stringValue.replacingOccurrences(of: ",", with: "."))
        } else {
            value = nil
        }
    }
}