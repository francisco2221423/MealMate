import SwiftUI
import SwiftData

struct FoodSearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    var preselectedMeal: MealType = .lunch
    
    private let repository = FoodSearchRepository()
    
    @State private var searchText = ""
    @State private var searchResults: [FoodItemDetail] = []
    @State private var isLoading = false
    @State private var noticeMessage: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var showCustomEntrySheet = false
    
    // Sugestões locais apresentadas enquanto a barra de pesquisa está vazia
    private let sampleItems: [FoodItemDetail] = [
        FoodItemDetail(
            name: "Omelete com Legumes",
            imageURL: nil,
            caloriesPer100gOrServing: 320,
            protein: 22,
            fat: 21,
            carbs: 8,
            ingredients: ["3 Ovos", "50g Espinafres", "40g Cogumelos", "1 colher de chá de azeite"],
            instructions: "1. Bater os ovos.\n2. Saltear os legumes numa frigideira antiaderente.\n3. Juntar os ovos e cozinhar em lume brando.",
            isEstimated: false,
            sourceLabel: "Receita (TheMealDB)"
        ),
        FoodItemDetail(
            name: "Peito de Frango Grelhado",
            imageURL: nil,
            caloriesPer100gOrServing: 165,
            protein: 31,
            fat: 3.6,
            carbs: 0,
            ingredients: ["100g Peito de Frango"],
            instructions: nil,
            isEstimated: false,
            sourceLabel: "Alimento (Open Food Facts)"
        ),
        FoodItemDetail(
            name: "Iogurte Grego Natural",
            imageURL: nil,
            caloriesPer100gOrServing: 97,
            protein: 9,
            fat: 5,
            carbs: 3.6,
            ingredients: ["100g Iogurte Grego"],
            instructions: nil,
            isEstimated: false,
            sourceLabel: "Alimento (Open Food Facts)"
        )
    ]
    
    private var displayedItems: [FoodItemDetail] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count < 2 ? sampleItems : searchResults
    }
    
    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                List {
                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("A pesquisar alimentos e receitas...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    
                    if let noticeMessage {
                        Text(noticeMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    
                    ForEach(displayedItems) { item in
                        NavigationLink(destination: FoodDetailView(item: item, defaultMeal: preselectedMeal)) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.name)
                                        .font(.headline)
                                    Spacer()
                                    if let kcal = item.caloriesPer100gOrServing {
                                        Text("\(Int(kcal)) kcal")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(.blue)
                                    } else {
                                        Text("Informação incompleta")
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                
                                Text(item.sourceLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                
                                if let p = item.protein, let g = item.fat {
                                    Text("Proteína: \(String(format: "%.1f", p))g • Gordura: \(String(format: "%.1f", g))g")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .searchable(text: $searchText, prompt: "Pesquisar alimento ou receita...")
                .onChange(of: searchText) { _, newValue in
                    scheduleSearch(query: newValue)
                }
                
                // Botão flutuante '+' previsto no mockup
                Button {
                    showCustomEntrySheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Color.blue)
                        .clipShape(Circle())
                        .shadow(radius: 4)
                }
                .padding()
            }
            .navigationTitle("Pesquisa")
            .sheet(isPresented: $showCustomEntrySheet) {
                QuickAddFoodSheet(defaultMeal: preselectedMeal)
            }
        }
    }
    
    private func scheduleSearch(query: String) {
        searchTask?.cancel()
        
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            searchResults = []
            noticeMessage = nil
            isLoading = false
            return
        }
        
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            
            isLoading = true
            let outcome = await repository.search(query: trimmed, in: modelContext)
            guard !Task.isCancelled else { return }
            
            searchResults = outcome.items
            noticeMessage = outcome.notice
            isLoading = false
        }
    }
}

struct QuickAddFoodSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @State private var name = ""
    @State private var calories = ""
    @State private var protein = ""
    @State private var fat = ""
    @State private var selectedMeal: MealType
    
    init(defaultMeal: MealType) {
        _selectedMeal = State(initialValue: defaultMeal)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Informação Básica") {
                    TextField("Nome do alimento", text: $name)
                    Picker("Refeição", selection: $selectedMeal) {
                        ForEach(MealType.allCases) { meal in
                            Text(meal.rawValue).tag(meal)
                        }
                    }
                }
                
                Section("Valores Nutricionais") {
                    TextField("Calorias (kcal)", text: $calories)
                        .keyboardType(.decimalPad)
                    TextField("Proteínas (g) - opcional", text: $protein)
                        .keyboardType(.decimalPad)
                    TextField("Gorduras (g) - opcional", text: $fat)
                        .keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Novo Registo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let entry = FoodEntry(
                            name: name,
                            calories: Double(calories.replacingOccurrences(of: ",", with: ".")) ?? 0,
                            protein: Double(protein.replacingOccurrences(of: ",", with: ".")),
                            fat: Double(fat.replacingOccurrences(of: ",", with: ".")),
                            mealType: selectedMeal
                        )
                        modelContext.insert(entry)
                        try? modelContext.save()
                        dismiss()
                    }
                    .disabled(name.isEmpty || calories.isEmpty)
                }
            }
        }
    }
}