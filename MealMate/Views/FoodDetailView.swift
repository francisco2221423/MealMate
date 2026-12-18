import SwiftUI
import SwiftData

struct FoodDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    let item: FoodItemDetail
    @State var defaultMeal: MealType
    @State private var quantity: Double = 100
    @State private var showAddedAlert = false
    
    private var scaled: ScaledNutrition {
        NutritionCalculator.scale(detail: item, grams: max(quantity, 0))
    }
    
    private var hasAnyMacroData: Bool {
        item.caloriesPer100gOrServing != nil || item.protein != nil || item.fat != nil || item.carbs != nil
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Área de Imagem (URL externa com cache do sistema + fallback)
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(.secondarySystemBackground))
                        .frame(height: 180)
                    
                    if let rawURL = item.imageURL?.trimmingCharacters(in: .whitespacesAndNewlines),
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
                    Text(item.name)
                        .font(.title2.bold())
                    
                    HStack(spacing: 8) {
                        Text("\(Int(scaled.calories)) kcal")
                            .font(.title3.bold())
                            .foregroundStyle(.blue)
                        
                        if scaled.isEstimated {
                            Label(
                                item.caloriesPer100gOrServing == nil ? "Informação incompleta" : "Valores estimados",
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
                    
                    Text(item.sourceLabel)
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
                            value: item.caloriesPer100gOrServing != nil ? "\(Int(item.caloriesPer100gOrServing!)) kcal" : "N/D"
                        )
                        Divider()
                        NutritionRow(
                            label: "Proteínas",
                            value: item.protein != nil ? "\(String(format: "%.1f", item.protein!)) g" : "N/D"
                        )
                        Divider()
                        NutritionRow(
                            label: "Gorduras",
                            value: item.fat != nil ? "\(String(format: "%.1f", item.fat!)) g" : "N/D"
                        )
                        Divider()
                        NutritionRow(
                            label: "Hidratos de Carbono",
                            value: item.carbs != nil ? "\(String(format: "%.1f", item.carbs!)) g" : "N/D"
                        )
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                // Lista de Ingredientes
                if !item.ingredients.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ingredientes")
                            .font(.headline)
                        ForEach(item.ingredients, id: \.self) { ingredient in
                            Text("• \(ingredient)")
                                .font(.subheadline)
                        }
                    }
                }
                
                // Instruções de Preparação
                if let instructions = item.instructions, !instructions.isEmpty {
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
            Text("\(item.name) (\(Int(quantity))g) foi registado em \(defaultMeal.rawValue).")
        }
    }
    
    private var placeholderIcon: some View {
        Image(systemName: "fork.knife.circle.fill")
            .font(.system(size: 64))
            .foregroundStyle(.secondary)
    }
    
    private func addToDiary() {
        let safeQuantity = max(quantity, 0)
        let factor = safeQuantity / 100.0
        let entry = FoodEntry(
            name: item.name,
            calories: scaled.calories,
            protein: item.protein != nil ? item.protein! * factor : nil,
            fat: item.fat != nil ? item.fat! * factor : nil,
            carbs: item.carbs != nil ? item.carbs! * factor : nil,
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