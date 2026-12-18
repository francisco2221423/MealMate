import SwiftUI
import SwiftData

struct ChatMessage: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool
    let suggestions: [FoodItemDetail]
    let usedFallback: Bool
    
    init(text: String, isUser: Bool, suggestions: [FoodItemDetail], usedFallback: Bool = false) {
        self.text = text
        self.isUser = isUser
        self.suggestions = suggestions
        self.usedFallback = usedFallback
    }
}

struct AIChatView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var profiles: [UserProfile]
    @Query private var allEntries: [FoodEntry]
    @Query(sort: \CachedFoodItem.lastAccessedAt, order: .reverse) private var cachedItems: [CachedFoodItem]
    
    private let aiService = AIAssistantService()
    
    @State private var inputText = ""
    @State private var isSending = false
    @State private var messages: [ChatMessage] = [
        ChatMessage(
            text: "Olá! Sou o MealMate AI. Pergunta-me o que podes comer hoje com base nas tuas calorias restantes.",
            isUser: false,
            suggestions: []
        )
    ]
    
    private var remainingCalories: Int {
        let goal = profiles.first?.dailyCalorieGoal ?? 2200
        let consumed = allEntries
            .filter { Calendar.current.isDateInToday($0.date) }
            .reduce(0) { $0 + $1.calories }
        return max(0, Int(goal - consumed))
    }
    
    private var allergies: [String] {
        profiles.first?.allergies ?? []
    }
    
    private var preferences: [String] {
        profiles.first?.preferences ?? []
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(messages) { message in
                            ChatBubbleView(message: message)
                        }
                        
                        if isSending {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("A preparar sugestões...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 4)
                        }
                    }
                    .padding()
                }
                
                Divider()
                
                // Atalhos rápidos para reduzir digitação e pedidos repetidos
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        QuickPromptButton(title: "Sugestão para o jantar") {
                            sendMessage(customPrompt: "Sugestão para o jantar")
                        }
                        QuickPromptButton(title: "Opção rápida proteica") {
                            sendMessage(customPrompt: "Opção rápida proteica")
                        }
                        QuickPromptButton(title: "Snack leve") {
                            sendMessage(customPrompt: "Snack leve")
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                }
                
                // Barra de introdução de mensagem
                HStack(spacing: 12) {
                    TextField("Ex: Ainda tenho \(remainingCalories) kcal...", text: $inputText)
                        .padding(10)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Capsule())
                        .onSubmit {
                            sendMessage()
                        }
                    
                    Button {
                        sendMessage()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(.blue)
                    }
                    .disabled(isSending || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
            }
            .navigationTitle("MealMate AI")
        }
    }
    
    private func sendMessage(customPrompt: String? = nil) {
        let query = (customPrompt ?? inputText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isSending else { return }
        
        messages.append(ChatMessage(text: query, isUser: true, suggestions: []))
        if customPrompt == nil {
            inputText = ""
        }
        
        isSending = true
        let cachedDetails = cachedItems.prefix(25).map { $0.toDetail() }
        let currentRemaining = Double(remainingCalories)
        let currentAllergies = allergies
        let currentPreferences = preferences
        
        Task {
            let response = await aiService.reply(
                prompt: query,
                remainingCalories: currentRemaining,
                allergies: currentAllergies,
                preferences: currentPreferences,
                cachedRecipes: cachedDetails
            )
            
            await MainActor.run {
                messages.append(
                    ChatMessage(
                        text: response.message,
                        isUser: false,
                        suggestions: response.suggestions,
                        usedFallback: response.usedFallback
                    )
                )
                isSending = false
            }
        }
    }
}

private struct QuickPromptButton: View {
    let title: String
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground))
                .foregroundStyle(.primary)
                .clipShape(Capsule())
        }
    }
}

struct ChatBubbleView: View {
    let message: ChatMessage
    
    var body: some View {
        HStack {
            if message.isUser { Spacer() }
            
            VStack(alignment: .leading, spacing: 10) {
                Text(message.text)
                    .foregroundStyle(message.isUser ? .white : .primary)
                
                if !message.isUser && message.usedFallback {
                    Label("Modo local (estimativa)", systemImage: "cpu")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                
                ForEach(message.suggestions) { suggestion in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("- \(suggestion.name)")
                            .font(.subheadline.bold())
                        if let kcal = suggestion.caloriesPer100gOrServing {
                            Text("Calorias estimadas: \(Int(kcal)) kcal")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        NavigationLink(destination: FoodDetailView(item: suggestion, defaultMeal: .dinner)) {
                            Text("[Ver detalhes]")
                                .font(.caption.bold())
                                .foregroundStyle(.blue)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(12)
            .background(message.isUser ? Color.blue : Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            
            if !message.isUser { Spacer() }
        }
    }
}