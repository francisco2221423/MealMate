import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var profiles: [UserProfile]
    @Query(sort: \FoodEntry.date, order: .reverse) private var allEntries: [FoodEntry]
    
    @State private var selectedMealForAdd: MealType?
    @State private var entryToEdit: FoodEntry?
    
    private var profile: UserProfile {
        profiles.first ?? UserProfile()
    }
    
    private var todayEntries: [FoodEntry] {
        allEntries.filter { Calendar.current.isDateInToday($0.date) }
    }
    
    private var totals: (calories: Double, protein: Double, fat: Double, carbs: Double) {
        NutritionCalculator.dailyTotals(for: todayEntries)
    }
    
    private var remainingCalories: Double {
        max(0, profile.dailyCalorieGoal - totals.calories)
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Cartão de Progresso Diário
                    VStack(spacing: 16) {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Objetivo Diário")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("\(Int(profile.dailyCalorieGoal)) kcal")
                                    .font(.title2.bold())
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text("Restantes")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("\(Int(remainingCalories)) kcal")
                                    .font(.title2.bold())
                                    .foregroundStyle(.green)
                            }
                        }
                        
                        // 3 Arcos de Progresso (Calorias, Proteínas, Gorduras)
                        HStack(spacing: 20) {
                            MacroGaugeView(
                                title: "Calorias",
                                current: totals.calories,
                                goal: profile.dailyCalorieGoal,
                                unit: "kcal",
                                color: .red
                            )
                            MacroGaugeView(
                                title: "Proteínas",
                                current: totals.protein,
                                goal: profile.dailyProteinGoal,
                                unit: "g",
                                color: .blue
                            )
                            MacroGaugeView(
                                title: "Gorduras",
                                current: totals.fat,
                                goal: profile.dailyFatGoal,
                                unit: "g",
                                color: .green
                            )
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    
                    // Secção "As minhas refeições"
                    VStack(alignment: .leading, spacing: 12) {
                        Text("As minhas refeições")
                            .font(.headline)
                        
                        ForEach(MealType.allCases) { meal in
                            let mealEntries = todayEntries.filter { $0.mealType == meal }
                            let mealCalories = mealEntries.reduce(0) { $0 + $1.calories }
                            
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Label(meal.rawValue, systemImage: meal.icon)
                                        .font(.headline)
                                    Spacer()
                                    Text("\(Int(mealCalories)) kcal")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.secondary)
                                    
                                    Button {
                                        selectedMealForAdd = meal
                                    } label: {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.title3)
                                    }
                                }
                                
                                if mealEntries.isEmpty {
                                    Text("Sem alimentos registados")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    ForEach(mealEntries) { entry in
                                        Button {
                                            entryToEdit = entry
                                        } label: {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(entry.name)
                                                        .font(.subheadline)
                                                        .foregroundStyle(.primary)
                                                    if entry.quantityGrams > 0 {
                                                        Text("\(Int(entry.quantityGrams)) g")
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                Spacer()
                                                Text("\(Int(entry.calories)) kcal")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                Image(systemName: "pencil")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.vertical, 4)
                                        }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            Button {
                                                entryToEdit = entry
                                            } label: {
                                                Label("Editar", systemImage: "pencil")
                                            }
                                            Button(role: .destructive) {
                                                deleteEntry(entry)
                                            } label: {
                                                Label("Apagar", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                            }
                            .padding()
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("MealMate")
            .sheet(item: $selectedMealForAdd) { meal in
                NavigationStack {
                    FoodSearchView(preselectedMeal: meal)
                }
            }
            .sheet(item: $entryToEdit) { entry in
                EditFoodEntrySheet(entry: entry) {
                    deleteEntry(entry)
                }
            }
        }
    }
    
    private func deleteEntry(_ entry: FoodEntry) {
        modelContext.delete(entry)
        try? modelContext.save()
    }
}

struct EditFoodEntrySheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    let entry: FoodEntry
    let onDelete: () -> Void
    
    @State private var gramsText: String
    @State private var selectedMeal: MealType
    
    private let initialGrams: Double
    private let initialCalories: Double
    private let initialProtein: Double?
    private let initialFat: Double?
    private let initialCarbs: Double?
    
    init(entry: FoodEntry, onDelete: @escaping () -> Void) {
        self.entry = entry
        self.onDelete = onDelete
        
        let baseGrams = entry.quantityGrams > 0 ? entry.quantityGrams : 100
        self.initialGrams = baseGrams
        self.initialCalories = entry.calories
        self.initialProtein = entry.protein
        self.initialFat = entry.fat
        self.initialCarbs = entry.carbs
        
        _gramsText = State(initialValue: String(Int(baseGrams)))
        _selectedMeal = State(initialValue: entry.mealType)
    }
    
    private var parsedGrams: Double? {
        let normalized = gramsText.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value > 0 else { return nil }
        return value
    }
    
    private var previewCalories: Double {
        guard let grams = parsedGrams else { return initialCalories }
        return initialCalories * (grams / initialGrams)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Refeição") {
                    Text(entry.name)
                        .font(.headline)
                    Picker("Tipo de refeição", selection: $selectedMeal) {
                        ForEach(MealType.allCases) { meal in
                            Text(meal.rawValue).tag(meal)
                        }
                    }
                }
                
                Section("Quantidade e Estimativa") {
                    HStack {
                        Text("Quantidade (g)")
                        Spacer()
                        TextField("100", text: $gramsText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("Calorias recalculadas")
                        Spacer()
                        Text("\(Int(previewCalories)) kcal")
                            .bold()
                            .foregroundStyle(.blue)
                    }
                }
                
                Section {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Label("Apagar registo", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Editar Registo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        saveChanges()
                    }
                    .disabled(parsedGrams == nil)
                }
            }
        }
    }
    
    private func saveChanges() {
        guard let newGrams = parsedGrams else { return }
        let factor = newGrams / initialGrams
        
        entry.quantityGrams = newGrams
        entry.mealType = selectedMeal
        entry.calories = initialCalories * factor
        if let p = initialProtein { entry.protein = p * factor }
        if let f = initialFat { entry.fat = f * factor }
        if let c = initialCarbs { entry.carbs = c * factor }
        
        try? modelContext.save()
        dismiss()
    }
}

struct MacroGaugeView: View {
    let title: String
    let current: Double
    let goal: Double
    let unit: String
    let color: Color
    
    private var progress: Double {
        guard goal > 0 else { return 0 }
        return min(current / goal, 1.0)
    }
    
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .trim(from: 0.0, to: 0.5)
                    .stroke(color.opacity(0.2), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(180))
                
                Circle()
                    .trim(from: 0.0, to: 0.5 * progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(180))
                
                Text("\(Int(current))\(unit)")
                    .font(.caption.bold())
                    .offset(y: -4)
            }
            .frame(height: 60)
            
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }
}