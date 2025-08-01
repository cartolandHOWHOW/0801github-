import SwiftUI
import AVFoundation

// MARK: - 數據管理器 (集中化資料載入)
class DataManager {
    static func loadVocab(from fileName: String) -> [VocabItem] {
        guard let url = Bundle.main.url(forResource: fileName, withExtension: "json") else {
            print("錯誤: 找不到檔案 \(fileName).json。請確認檔案名稱和副檔名是否正確，且檔案已包含在專案中。")
            return []
        }

        do {
            let data = try Data(contentsOf: url)
            let items = try JSONDecoder().decode([VocabItem].self, from: data)
            return items
        } catch let error as DecodingError {
            switch error {
            case .typeMismatch(let type, let context):
                print("解碼錯誤: 類型不匹配。預期類型為 \(type)，但遇到其他類型。路徑: \(context.codingPath.map { $0.stringValue }.joined(separator: ". "))。除錯描述: \(context.debugDescription)")
            case .valueNotFound(let type, let context):
                print("解碼錯誤: 值未找到。預期類型為 \(type) 的值在指定路徑上未找到。路徑: \(context.codingPath.map { $0.stringValue }.joined(separator: ". "))。除錯描述: \(context.debugDescription)")
            case .keyNotFound(let key, let context):
                print("解碼錯誤: 鍵未找到。在路徑 \(context.codingPath.map { $0.stringValue }.joined(separator: ". ")) 中找不到鍵 '\(key.stringValue)'。除錯描述: \(context.debugDescription)")
            case .dataCorrupted(let context):
                print("解碼錯誤: 資料已損壞或格式不正確。路徑: \(context.codingPath.map { $0.stringValue }.joined(separator: ". "))。除錯描述: \(context.debugDescription)")
            @unknown default:
                print("未知的解碼錯誤: \(error.localizedDescription)")
            }
            return []
        } catch {
            print("其他錯誤: 載入或解碼 \(fileName).json 時發生非預期的錯誤: \(error.localizedDescription)")
            return []
        }
    }
}

// MARK: - 語音播放管理器
class SpeechManager: ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    @Published var isSpeaking = false
    
    init() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("音頻會話設置失敗: \(error)")
        }
    }
    
    func speak(text: String, language: String = "en-US") {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = 0.5
        utterance.volume = 1.0
        
        isSpeaking = true
        synthesizer.speak(utterance)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(text.count) * 0.1 + 1.0) {
            if self.isSpeaking {
                self.isSpeaking = false
            }
        }
    }
    
    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }
}

// MARK: - 數據模型
struct QuizQuestion: Codable, Identifiable {
    let id = UUID()
    let vocabId: String
    let question: String
    let options: [String]
    let correctAnswer: Int
    let explanation: String?
    
    enum CodingKeys: String, CodingKey {
        case vocabId, question, options, correctAnswer, explanation
    }
}

struct VocabItem: Codable, Identifiable {
    let id: String
    let english_word: String
    let part_of_speech: String
    let chinese_meaning: String
    let example_sentence: String
}

// MARK: - 難度級別枚舉
enum DifficultyLevel: String, CaseIterable {
    case b1 = "B1Level"
    case b2 = "B2Level"
    case c1 = "C1Level"
    case c2 = "C2Level"
    
    var displayName: String {
        switch self {
        case .b1: return "B1級"
        case .b2: return "B2級"
        case .c1: return "C1級"
        case .c2: return "C2級"
        }
    }
    
    var fileName: String {
        return self.rawValue + ".json"
    }
}

// MARK: - 測驗數據加載器(可能要改的地方)
class QuizDataLoader: ObservableObject {
    @Published var questions: [QuizQuestion] = []
    @Published var currentQuestionIndex = 0
    @Published var selectedAnswers: [Int?] = []
    @Published var score = 0
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    func loadQuestions(for level: DifficultyLevel) {
        isLoading = true
        errorMessage = nil
        
        let vocabItems = DataManager.loadVocab(from: level.rawValue)
        
        guard !vocabItems.isEmpty else {
            DispatchQueue.main.async {
                self.errorMessage = "找不到或無法載入 \(level.fileName) 的資料"
                self.isLoading = false
            }
            return
        }
        
        let allOptions = vocabItems.map { $0.chinese_meaning }
        
        let questions: [QuizQuestion] = vocabItems.shuffled().prefix(10).map { item in
            var options = [item.chinese_meaning]
            let otherOptions = allOptions.filter { $0 != item.chinese_meaning }.shuffled().prefix(3)
            options.append(contentsOf: otherOptions)
            options.shuffle()
            let correctIndex = options.firstIndex(of: item.chinese_meaning) ?? 0
            
            return QuizQuestion(
                vocabId: item.id,
                question: "\(item.english_word)",
                options: options,
                correctAnswer: correctIndex,
                explanation: item.example_sentence
            )
        }
        
        DispatchQueue.main.async {
            self.questions = questions
            self.selectedAnswers = Array(repeating: nil, count: questions.count)
            self.currentQuestionIndex = 0
            self.score = 0
            self.isLoading = false
        }
    }
    
    func selectAnswer(_ answerIndex: Int) {
        guard currentQuestionIndex < selectedAnswers.count else { return }
        selectedAnswers[currentQuestionIndex] = answerIndex
    }
    
    func nextQuestion() {
        if currentQuestionIndex < questions.count - 1 {
            currentQuestionIndex += 1
        }
    }
    
    func calculateScore() {
        score = 0
        for (index, question) in questions.enumerated() {
            if let selectedAnswer = selectedAnswers[index],
               selectedAnswer == question.correctAnswer {
                score += 1
            }
        }
    }
}

// MARK: - 統計管理器
class StatsManager: ObservableObject {
    static let shared = StatsManager()
    
    @Published var totalQuizzes: Int = 0
    @Published var totalScore: Int = 0
    @Published var totalQuestions: Int = 0
    @Published var learningDays: Int = 0
    @Published var masteredWordIds: Set<String> = []
    
    private let totalQuizzesKey = "totalQuizzes"
    private let totalScoreKey = "totalScore"
    private let totalQuestionsKey = "totalQuestions"
    private let learningDaysKey = "learningDays"
    private let masteredWordIdsKey = "masteredWordIds"
    private let lastLearningDateKey = "lastLearningDate"
    
    private init() {
        loadStats()
        updateLearningDaysIfNeeded()
    }
    
    func recordQuiz(score: Int, questionCount: Int) {
        totalQuizzes += 1
        totalScore += score
        totalQuestions += questionCount
        saveStats()
        updateLearningDaysIfNeeded()
    }
    
    func addMasteredWord(id: String) {
        masteredWordIds.insert(id)
        saveStats()
    }
    
    var averageScorePercent: Int {
        guard totalQuestions > 0 else { return 0 }
        return Int(Double(totalScore) / Double(totalQuestions) * 100)
    }
    
    private func updateLearningDaysIfNeeded() {
        let today = Calendar.current.startOfDay(for: Date())
        if let lastDate = UserDefaults.standard.object(forKey: lastLearningDateKey) as? Date {
            if !Calendar.current.isDate(lastDate, inSameDayAs: today) {
                learningDays += 1
                UserDefaults.standard.set(today, forKey: lastLearningDateKey)
            }
        } else {
            learningDays = 1
            UserDefaults.standard.set(today, forKey: lastLearningDateKey)
        }
        saveStats()
    }
    
    private func loadStats() {
        let defaults = UserDefaults.standard
        totalQuizzes = defaults.integer(forKey: totalQuizzesKey)
        totalScore = defaults.integer(forKey: totalScoreKey)
        totalQuestions = defaults.integer(forKey: totalQuestionsKey)
        learningDays = defaults.integer(forKey: learningDaysKey)
        if let ids = defaults.array(forKey: masteredWordIdsKey) as? [String] {
            masteredWordIds = Set(ids)
        }
    }
    
    private func saveStats() {
        let defaults = UserDefaults.standard
        defaults.set(totalQuizzes, forKey: totalQuizzesKey)
        defaults.set(totalScore, forKey: totalScoreKey)
        defaults.set(totalQuestions, forKey: totalQuestionsKey)
        defaults.set(learningDays, forKey: learningDaysKey)
        defaults.set(Array(masteredWordIds), forKey: masteredWordIdsKey)
    }
}

// MARK: - View Modifiers
struct GradientBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: [Color.blue.opacity(0.8), Color.purple.opacity(0.8)]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            content
        }
    }
}

extension View {
    func withGradientBackground() -> some View {
        self.modifier(GradientBackgroundModifier())
    }
}

// MARK: - 主頁面
struct ContentView: View {
    @State private var animateTitle = false
    @State private var animateButtons = false
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 40) {
                VStack(spacing: 15) {
                    Text("Fun單字")
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .scaleEffect(animateTitle ? 1.0 : 0.8)
                        .opacity(animateTitle ? 1.0 : 0.0)
                    
                    Text("讓學習英語變得有趣")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.8))
                        .scaleEffect(animateTitle ? 1.0 : 0.8)
                        .opacity(animateTitle ? 1.0 : 0.0)
                }
                .padding(.top, 50)
                
                Spacer()
                
                VStack(spacing: 25) {
                    NavigationLink(destination: TestSelectionView()) {
                        MenuButton(
                            title: "開始測驗",
                            icon: "play.circle.fill",
                            description: "測試您的英語水平",
                            colors: [Color.orange, Color.red]
                        )
                    }
                    .scaleEffect(animateButtons ? 1.0 : 0.8)
                    .opacity(animateButtons ? 1.0 : 0.0)
                    .animation(.easeOut(duration: 0.6).delay(0.4), value: animateButtons)
                    
                    NavigationLink(destination: VocabStorageView()) {
                        MenuButton(
                            title: "單字書櫃",
                            icon: "book.fill",
                            description: "複習已學習的單字",
                            colors: [Color.green, Color.blue]
                        )
                    }
                    .scaleEffect(animateButtons ? 1.0 : 0.8)
                    .opacity(animateButtons ? 1.0 : 0.0)
                    .animation(.easeOut(duration: 0.6).delay(0.6), value: animateButtons)
                    
                    NavigationLink(destination: LearningStatsView()) {
                        MenuButton(
                            title: "學習統計",
                            icon: "chart.bar.fill",
                            description: "查看您的學習進度",
                            colors: [Color.purple, Color.pink]
                        )
                    }
                    .scaleEffect(animateButtons ? 1.0 : 0.8)
                    .opacity(animateButtons ? 1.0 : 0.0)
                    .animation(.easeOut(duration: 0.6).delay(0.8), value: animateButtons)
                }
                
                Spacer()
                
                VStack(spacing: 8) {
                    HStack(spacing: 20) {
                        Label("CEFR 標準", systemImage: "checkmark.seal.fill")
                        Label("智慧學習", systemImage: "brain.head.profile")
                        Label("進度追蹤", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    
                    Text("版本 1.1.0 (Feature Update)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                }
                .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
            .withGradientBackground()
            .navigationBarHidden(true)
            .onAppear {
                withAnimation(.easeOut(duration: 0.8)) {
                    animateTitle = true
                }
                withAnimation {
                    animateButtons = true
                }
            }
        }
    }
}

// MARK: - 測驗難度選擇視圖
struct TestSelectionView: View {
    @State private var selectedLevel: DifficultyLevel? = nil
    @State private var navigateToQuiz = false

    var body: some View {
        VStack(spacing: 40) {
            Text("選擇難度級別")
                .font(.largeTitle)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .padding(.top, 40)
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 20) {
                ForEach(DifficultyLevel.allCases, id: \.self) { level in
                    Button(action: {
                        selectedLevel = level
                        navigateToQuiz = true
                    }) {
                        VStack(spacing: 12) {
                            Image(systemName: "brain.head.profile")
                                .font(.system(size: 40))
                                .foregroundStyle(.white)
                            
                            Text(level.displayName)
                                .font(.headline)
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .background(
                            RoundedRectangle(cornerRadius: 20)
                                .fill(Color.white.opacity(0.2))
                                .shadow(color: .black.opacity(0.1), radius: 5, x: 0, y: 2)
                        )
                    }
                }
            }
            .padding(.horizontal)
            
            Spacer()
        }
        .padding()
        .withGradientBackground()
        .navigationTitle("選擇難度")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $navigateToQuiz) {
            if let level = selectedLevel {
                QuizView(level: level)
            }
        }
    }
}

// MARK: - 測驗視圖
struct QuizView: View {
    @StateObject private var dataLoader = QuizDataLoader()
    @StateObject private var speechManager = SpeechManager()
    @State private var showingResults = false
    let level: DifficultyLevel
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        Group {
            if dataLoader.isLoading {
                ProgressView("載入中...")
                    .font(.title2)
                    .foregroundStyle(.white)
            } else if let errorMessage = dataLoader.errorMessage {
                VStack(spacing: 20) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 50))
                        .foregroundStyle(.red)
                    
                    Text(errorMessage)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    
                    Button("重試") {
                        dataLoader.loadQuestions(for: level)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            } else if dataLoader.questions.isEmpty {
                Text("沒有找到題目")
                    .font(.headline)
                    .foregroundStyle(.white)
            } else {
                QuizContentView(dataLoader: dataLoader, speechManager: speechManager, showingResults: $showingResults)
            }
        }
        .withGradientBackground()
        .navigationTitle("\(level.displayName) 測驗")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if dataLoader.questions.isEmpty {
                dataLoader.loadQuestions(for: level)
            }
        }
        .sheet(isPresented: $showingResults) {
            QuizResultsView(dataLoader: dataLoader) {
                showingResults = false
                dismiss()
            }
        }
    }
}




// MARK: - 測驗內容視圖
struct QuizContentView: View {
    @ObservedObject var dataLoader: QuizDataLoader
    @ObservedObject var speechManager: SpeechManager
    @Binding var showingResults: Bool

    enum AnswerState {
        case waitingForAnswer
        case answeredCorrectly
        case answeredIncorrectly
    }
    @State private var answerState: AnswerState = .waitingForAnswer

    var currentQuestion: QuizQuestion {
        dataLoader.questions[dataLoader.currentQuestionIndex]
    }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                ProgressView(value: Double(dataLoader.currentQuestionIndex + 1),
                           total: Double(dataLoader.questions.count))
                    .progressViewStyle(LinearProgressViewStyle(tint: .white))
                Text("第 \(dataLoader.currentQuestionIndex + 1) 題 / 共 \(dataLoader.questions.count) 題")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
            }

            HStack(spacing: 15) {
                Text(currentQuestion.question)
                    .font(.title2)
                    .fontWeight(.medium)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                
                Button(action: {
                    speechManager.speak(text: currentQuestion.question)
                }) {
                    Image(systemName: speechManager.isSpeaking ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.2)))
                        .scaleEffect(speechManager.isSpeaking ? 1.1 : 1.0)
                        .animation(.easeInOut(duration: 0.2), value: speechManager.isSpeaking)
                }
                .disabled(speechManager.isSpeaking)
            }
            .padding(.horizontal)

            VStack(spacing: 12) {
                ForEach(Array(currentQuestion.options.enumerated()), id: \.offset) { index, option in
                    Button(action: {
                        handleAnswerSelection(index: index)
                    }) {
                        HStack {
                            Text(option)
                                .font(.body)
                                .foregroundStyle(.primary)
                            Spacer()
                            if answerState != .waitingForAnswer && dataLoader.selectedAnswers[dataLoader.currentQuestionIndex] == index {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.blue)
                            }
                        }
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(buttonColor(for: index))
                        )
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(answerState != .waitingForAnswer)
                }
            }

            Spacer()
        }
        .padding()
        .onChange(of: dataLoader.currentQuestionIndex) { _, _ in
            answerState = .waitingForAnswer
            autoSpeak()
        }
        .onAppear {
            autoSpeak()
        }
    }

    private func handleAnswerSelection(index: Int) {
        guard answerState == .waitingForAnswer else { return }
        
        dataLoader.selectAnswer(index)
        let isCorrect = index == currentQuestion.correctAnswer
        
        if isCorrect {
            answerState = .answeredCorrectly
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                goToNext()
            }
        } else {
            answerState = .answeredIncorrectly
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                goToNext()
            }
        }
    }

    private func goToNext() {
        if dataLoader.currentQuestionIndex == dataLoader.questions.count - 1 {
            dataLoader.calculateScore()
            showingResults = true
        } else {
            dataLoader.nextQuestion()
        }
    }
    
    private func autoSpeak() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            speechManager.speak(text: currentQuestion.question)
        }
    }

    private func buttonColor(for index: Int) -> Color {
        guard let selectedAnswer = dataLoader.selectedAnswers[dataLoader.currentQuestionIndex] else {
            return Color.white.opacity(0.9)
        }

        switch answerState {
        case .waitingForAnswer:
            return Color.white.opacity(0.9)
        case .answeredCorrectly:
            return index == currentQuestion.correctAnswer ? Color.green.opacity(0.7) : Color.white.opacity(0.9)
        case .answeredIncorrectly:
            if index == selectedAnswer {
                return Color.red.opacity(0.7)
            }
            if index == currentQuestion.correctAnswer {
                return Color.green.opacity(0.7)
            }
            return Color.white.opacity(0.9)
        }
    }
}

// MARK: - 結果視圖
struct QuizResultsView: View {
    @ObservedObject var dataLoader: QuizDataLoader
    let onRestart: () -> Void
    
    @State private var didRecordStats = false
    // MARK: NEW STATE - To control the presentation of the details sheet
    @State private var showingAnswerDetails = false
    
    var scorePercentage: Double {
        guard !dataLoader.questions.isEmpty else { return 0 }
        return Double(dataLoader.score) / Double(dataLoader.questions.count) * 100
    }
    
    var body: some View {
        VStack(spacing: 30) {
            VStack(spacing: 10) {
                Text("測驗完成！")
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                
                Text("\(dataLoader.score) / \(dataLoader.questions.count)")
                    .font(.system(size: 48, weight: .bold))
                    .foregroundStyle(scorePercentage >= 70 ? .green : .orange)
                
                Text("正確率: \(Int(scorePercentage))%")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.8))
            }
            
            VStack(spacing: 12) {
                Image(systemName: scorePercentage >= 90 ? "star.fill" : (scorePercentage >= 70 ? "hand.thumbsup.fill" : "hand.wave.fill"))
                    .font(.system(size: 50))
                    .foregroundStyle(scorePercentage >= 90 ? .yellow : (scorePercentage >= 70 ? .green : .white))
                
                Text(scorePercentage >= 90 ? "優秀！" : (scorePercentage >= 70 ? "良好！" : "繼續努力！"))
                    .font(.title2)
                    .fontWeight(.medium)
                    .foregroundStyle(.white)
            }
            
            Spacer()
            
            VStack(spacing: 15) {
                Button("返回選單") {
                    onRestart()
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
                
                // MARK: MODIFIED BUTTON - Enabled and action set
                Button("查看詳細答案") {
                    showingAnswerDetails = true
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }
        }
        .padding()
        .withGradientBackground()
        .navigationTitle("測驗結果")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !didRecordStats {
                StatsManager.shared.recordQuiz(score: dataLoader.score, questionCount: dataLoader.questions.count)
                for (idx, question) in dataLoader.questions.enumerated() {
                    if let selected = dataLoader.selectedAnswers[idx], selected == question.correctAnswer {
                        StatsManager.shared.addMasteredWord(id: question.vocabId)
                    }
                }
                didRecordStats = true
            }
        }
        // MARK: NEW MODIFIER - Presents the detail view as a sheet
        .sheet(isPresented: $showingAnswerDetails) {
            QuizAnswersDetailView(
                questions: dataLoader.questions,
                selectedAnswers: dataLoader.selectedAnswers
            )
        }
    }
}

// MARK: - NEW VIEW - 詳細答案視圖
struct QuizAnswersDetailView: View {
    let questions: [QuizQuestion]
    let selectedAnswers: [Int?]
    @StateObject private var speechManager = SpeechManager()
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List(Array(questions.enumerated()), id: \.offset) { index, question in
                VStack(alignment: .leading, spacing: 12) {
                    // 題目單字 + 發音按鈕
                    HStack {
                        Text(question.question)
                            .font(.title2)
                            .fontWeight(.bold)
                        Button(action: {
                            speechManager.speak(text: question.question)
                        }) {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(.white)

                    // 例句
                    if let explanation = question.explanation {
                        Text(explanation)
                            .font(.subheadline)
                            .italic()
                            .foregroundStyle(.white.opacity(0.9))
                    }

                    Divider().background(Color.white.opacity(0.4))

                    // 正確答案
                    Text("正確答案: \(question.options[question.correctAnswer])")
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.green.opacity(0.4))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    // 使用者的答案
                    if let userAnswerIndex = selectedAnswers[index] {
                        let isCorrect = userAnswerIndex == question.correctAnswer
                        if isCorrect {
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                Text("你的答案: \(question.options[userAnswerIndex])")
                            }
                            .foregroundStyle(.green)
                        } else {
                            Text("你的答案: \(question.options[userAnswerIndex])")
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.4))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    } else {
                        Text("你未作答")
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.gray.opacity(0.4))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .withGradientBackground()
            .navigationTitle("詳細答案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}


// MARK: - 單字書櫃視圖
struct VocabStorageView: View {
    @State private var searchText = ""
    @State private var vocabItems: [VocabItem] = []
    @State private var selectedLevel: DifficultyLevel = .b1
    // MARK: NEW STATE - To handle speech
    @StateObject private var speechManager = SpeechManager()
    
    var filteredItems: [VocabItem] {
        if searchText.isEmpty {
            return vocabItems
        } else {
            return vocabItems.filter {
                $0.english_word.lowercased().contains(searchText.lowercased()) ||
                $0.chinese_meaning.contains(searchText)
            }
        }
    }
    
    var body: some View {
        VStack {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.gray)
                TextField("搜尋單字...", text: $searchText)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
            }
            .padding()
            
            Picker("難度", selection: $selectedLevel) {
                ForEach(DifficultyLevel.allCases, id: \.self) { level in
                    Text(level.displayName).tag(level)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding(.horizontal)
            
            List(filteredItems) { item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(item.english_word)
                            .font(.headline)
                        
                        // MARK: NEW BUTTON - For speech
                        Button(action: {
                            speechManager.speak(text: item.english_word)
                        }) {
                            Image(systemName: "speaker.wave.2.fill")
                                .foregroundStyle(.blue)
                        }
                        .buttonStyle(.plain) // Prevents the whole row from being tappable
                        
                        Spacer()
                        Text(item.part_of_speech)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.blue.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    Text(item.chinese_meaning).font(.subheadline).foregroundStyle(.secondary)
                    Text(item.example_sentence).font(.caption).foregroundStyle(.secondary).italic()
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.clear)
            }
            .listStyle(PlainListStyle())
        }
        .withGradientBackground()
        .navigationTitle("單字書櫃")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadVocabItems)
        .onChange(of: selectedLevel) { _, _ in loadVocabItems() }
    }
    
    private func loadVocabItems() {
        vocabItems = DataManager.loadVocab(from: selectedLevel.rawValue)
    }
}

// MARK: - 學習統計視圖
struct LearningStatsView: View {
    @StateObject private var stats = StatsManager.shared
    
    var body: some View {
        VStack(spacing: 30) {
            VStack(spacing: 20) {
                StatCard(title: "總測驗次數", value: "\(stats.totalQuizzes)", icon: "play.circle.fill")
                StatCard(title: "平均分數", value: "\(stats.averageScorePercent)%", icon: "chart.bar.fill")
                StatCard(title: "學習天數", value: "\(stats.learningDays)", icon: "calendar")
                StatCard(title: "掌握單字", value: "\(stats.masteredWordIds.count)", icon: "book.fill")
            }
            Spacer()
            Text("持續學習，進步更快！")
                .font(.headline)
                .foregroundStyle(.white)
        }
        .padding()
        .withGradientBackground()
        .navigationTitle("學習統計")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - UI 組件
struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    
    var body: some View {
        HStack {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.2)))
            
            VStack(alignment: .leading) {
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.8))
                Text(value).font(.title2).fontWeight(.bold).foregroundStyle(.white)
            }
            
            Spacer()
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 15).fill(Color.white.opacity(0.1)))
    }
}

struct MenuButton: View {
    let title: String
    let icon: String
    let description: String
    let colors: [Color]

    var body: some View {
        HStack(spacing: 15) {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.2)))

            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2).fontWeight(.semibold).foregroundStyle(.white)
                Text(description).font(.caption).foregroundStyle(.white.opacity(0.8))
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(
            LinearGradient(gradient: Gradient(colors: colors), startPoint: .leading, endPoint: .trailing)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .shadow(color: colors.first?.opacity(0.3) ?? .clear, radius: 8, x: 0, y: 4)
        )
    }
}
