import SwiftUI
import SwiftData

struct FoodDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    let item: FoodItemDetail
    @State var defaultMeal: MealType
    @State private var displayedItem: FoodItemDetail
    @State private var quantity: Double = 100
    @State private var showAddedAlert = false
    @State private var isEstimatingNutrition = false

    init(item: FoodItemDetail, defaultMeal: MealType) {
        self.item = item
        _defaultMeal = State(initialValue: defaultMeal)
        _displayedItem = State(initialValue: item)
    }
    
    private var scaled: ScaledNutrition {
        NutritionCalculator.scale(detail: displayedItem, grams: max(quantity, 0))
    }
    
    private var hasAnyMacroData: Bool {
        displayedItem.caloriesPer100gOrServing != nil
            || displayedItem.protein != nil
            || displayedItem.fat != nil
            || displayedItem.carbs != nil
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Área de Imagem (URL externa com cache do sistema + fallback)
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(.secondarySystemBackground))
                        .frame(height: 180)
                    
                    if let rawURL = displayedItem.imageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !rawURL.isEmpty,
                       let url = URL(string: rawURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 180)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                            case .failure:
                                placeholderIcon
                            default:
                                ProgressView()
                            }
                        }
                    } else {
                        placeholderIcon
                    }
                }
                
                // Cabeçalho e Aviso de Estimativa / Informação Incompleta
                VStack(alignment: .leading, spacing: 6) {
                    Text(displayedItem.name)
                        .font(.title2.bold())
                    
                    HStack(spacing: 8) {
                        Text("\(Int(scaled.calories)) kcal")
                            .font(.title3.bold())
                            .foregroundStyle(.blue)
                        
                        if isEstimatingNutrition {
                            ProgressView()
                                .scaleEffect(0.85)
                            Text("A estimar...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if scaled.isEstimated {
                            Label(
                                displayedItem.caloriesPer100gOrServing == nil ? "Informação incompleta" : "Valores estimados",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.2))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                        }
                    }
                    
                    Text(displayedItem.sourceLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                // Tabela de Informação Nutricional
                VStack(alignment: .leading, spacing: 10) {
                    Text("Informação Nutricional (por 100g / porção)")
                        .font(.headline)
                    
                    VStack(spacing: 8) {
                        NutritionRow(
                            label: "Calorias",
                            value: displayedItem.caloriesPer100gOrServing != nil ? "\(Int(displayedItem.caloriesPer100gOrServing!)) kcal" : "N/D"
                        )
                        Divider()
                        NutritionRow(
                            label: "Proteínas",
                            value: displayedItem.protein != nil ? "\(String(format: "%.1f", displayedItem.protein!)) g" : "N/D"
                        )
                        Divider()
                        NutritionRow(
                            label: "Gorduras",
                            value: displayedItem.fat != nil ? "\(String(format: "%.1f", displayedItem.fat!)) g" : "N/D"
                        )
                        Divider()
                        NutritionRow(
                            label: "Hidratos de Carbono",
                            value: displayedItem.carbs != nil ? "\(String(format: "%.1f", displayedItem.carbs!)) g" : "N/D"
                        )
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                // Lista de Ingredientes
                if !displayedItem.ingredients.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ingredientes")
                            .font(.headline)
                        ForEach(displayedItem.ingredients, id: \.self) { ingredient in
                            Text("• \(ingredient)")
                                .font(.subheadline)
                        }
                    }
                }
                
                // Instruções de Preparação
                if let instructions = displayedItem.instructions, !instructions.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Instruções de Preparação")
                            .font(.headline)
                        Text(instructions)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                
                // Configuração para Adicionar ao Diário
                VStack(spacing: 12) {
                    Picker("Refeição", selection: $defaultMeal) {
                        ForEach(MealType.allCases) { meal in
                            Text(meal.rawValue).tag(meal)
                        }
                    }
                    .pickerStyle(.menu)
                    
                    HStack {
                        Text("Quantidade (g / % porção):")
                        Spacer()
                        TextField("100", value: $quantity, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .textFieldStyle(.roundedBorder)
                    }
                    
                    if quantity > 0 {
                        Text("Total previsto: \(Int(scaled.calories)) kcal • P: \(String(format: "%.1f", scaled.protein))g • G: \(String(format: "%.1f", scaled.fat))g • HC: \(String(format: "%.1f", scaled.carbs))g")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    
                    Button {
                        addToDiary()
                    } label: {
                        Label("Adicionar ao Diário", systemImage: "plus.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.blue)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(quantity <= 0)
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding()
        }
        .navigationTitle("Detalhes")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Adicionado ao Diário", isPresented: $showAddedAlert) {
            Button("OK") { dismiss() }
        } message: {
            Text("\(displayedItem.name) (\(Int(quantity))g) foi registado em \(defaultMeal.rawValue).")
        }
        .task(id: "\(displayedItem.sourceLabel)|\(displayedItem.name)") {
            await estimateIfNeeded()
        }
    }
    
    private var placeholderIcon: some View {
        Image(systemName: "fork.knife.circle.fill")
            .font(.system(size: 64))
            .foregroundStyle(.secondary)
    }
    
    private func estimateIfNeeded() async {
        let isRecipe = displayedItem.sourceLabel.lowercased().contains("themealdb")
        guard isRecipe,
              displayedItem.caloriesPer100gOrServing == nil,
              !displayedItem.ingredients.isEmpty,
              !isEstimatingNutrition else {
            return
        }

        isEstimatingNutrition = true
        defer { isEstimatingNutrition = false }

        let estimator = RecipeNutritionEstimator()
        let enriched = await estimator.enrich(recipe: displayedItem)
        guard enriched.caloriesPer100gOrServing != nil else { return }

        displayedItem = enriched
        persistEnrichedRecipe(enriched)
    }

    private func persistEnrichedRecipe(_ detail: FoodItemDetail) {
        let normalizedName = detail.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let key = "themealdb|\(normalizedName)"
        let descriptor = FetchDescriptor<CachedFoodItem>(
            predicate: #Predicate { $0.externalID == key }
        )

        if let existing = (try? modelContext.fetch(descriptor))?.first {
            existing.caloriesPer100gOrServing = detail.caloriesPer100gOrServing
            existing.protein = detail.protein
            existing.fat = detail.fat
            existing.carbs = detail.carbs
            existing.sourceLabel = detail.sourceLabel
            existing.isEstimated = true
            existing.nutritionCalculatedAt = .now
            existing.lastAccessedAt = .now
        } else {
            let record = CachedFoodItem.fromDetail(detail)
            record.externalID = key
            record.nutritionCalculatedAt = .now
            modelContext.insert(record)
        }

        try? modelContext.save()
    }
    
    private func addToDiary() {
        let safeQuantity = max(quantity, 0)
        let factor = safeQuantity / 100.0
        let entry = FoodEntry(
            name: displayedItem.name,
            calories: scaled.calories,
            protein: displayedItem.protein != nil ? displayedItem.protein! * factor : nil,
            fat: displayedItem.fat != nil ? displayedItem.fat! * factor : nil,
            carbs: displayedItem.carbs != nil ? displayedItem.carbs! * factor : nil,
            quantityGrams: safeQuantity,
            mealType: defaultMeal,
            isEstimated: scaled.isEstimated || !hasAnyMacroData
        )
        modelContext.insert(entry)
        try? modelContext.save()
        showAddedAlert = true
    }
}

struct NutritionRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.bold())
        }
    }
}