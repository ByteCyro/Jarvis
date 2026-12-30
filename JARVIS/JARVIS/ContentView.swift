

import SwiftUI



// MARK: - JARVIS MODES



enum JarvisMode: String, CaseIterable, Identifiable {

    case assistant = "Assistant"

    case computer = "Computer"

    case developer = "Developer"

    case research = "Research"

    case creative = "Creative"



    var id: String { rawValue }



    var icon: String {

        switch self {

        case .assistant: return "sparkles"

        case .computer: return "display"

        case .developer: return "chevron.left.forwardslash.chevron.right"

        case .research: return "atom"

        case .creative: return "paintpalette"

        }

    }



    var tint: Color {

        switch self {

        case .assistant:

            return Color(red: 0.12, green: 0.58, blue: 1.0)

        case .computer:

            return Color(red: 0.58, green: 0.25, blue: 1.0)

        case .developer:

            return Color(red: 1.0, green: 0.12, blue: 0.22)

        case .research:

            return Color(red: 0.05, green: 0.85, blue: 0.48)

        case .creative:

            return Color(red: 1.0, green: 0.20, blue: 0.72)

        }

    }

}



// MARK: - MAIN INTERFACE



struct ContentView: View {



    @State private var selectedMode: JarvisMode = .assistant

    @StateObject private var whisperManager = WhisperTranscriptionManager()
    @StateObject private var audioRecorder = AudioRecordingManager()
    @StateObject private var chatManager = AIChatManager()
    @StateObject private var speechManager = JarvisSpeechManager()
    @State private var userMessage = ""
    @State private var showChatPage = false
    @State private var showPermissions = false
    @State private var orbActivity: OrbActivity = .idle



    var body: some View {

        ZStack {

            Color.black

                .ignoresSafeArea()



            // Background ambient glow

            RadialGradient(

                colors: [

                    selectedMode.tint.opacity(0.12),

                    selectedMode.tint.opacity(0.035),

                    .clear

                ],

                center: .center,

                startRadius: 30,

                endRadius: 520

            )

            .ignoresSafeArea()

            .animation(.easeInOut(duration: 1.2), value: selectedMode)



            VStack(spacing: 0) {



                // TOP BAR

                HStack {

                    HStack(spacing: 9) {

                        Image(systemName: "sparkles")

                            .foregroundStyle(selectedMode.tint)



                        Text("J.A.R.V.I.S.")

                            .tracking(3)

                            .font(.system(size: 13, weight: .bold))

                            .foregroundStyle(.white)
                            .accessibilityIdentifier("jarvis-brand")

                    }



                    Spacer()



                    HStack(spacing: 7) {

                        Circle()

                            .fill(.green)

                            .frame(width: 6, height: 6)



                        Text("SYSTEM ONLINE")

                            .font(.system(size: 9, weight: .medium))

                            .tracking(1.5)

                            .foregroundStyle(.white.opacity(0.55))

                    }

                    Button {
                        showPermissions = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(selectedMode.tint)
                            .padding(10)
                            .background(selectedMode.tint.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                }

                .padding(.horizontal, 35)

                .padding(.top, 24)



                Spacer(minLength: 20)



                // MAIN STAGE

                HStack(alignment: .center, spacing: 140) {

                    MissionPanel(
                        tint: selectedMode.tint,
                        onOpenChat: {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                showChatPage = true
                            }
                        }
                    )

                        .frame(width: 315)



                    OrbCoreView(tint: selectedMode.tint, activity: $orbActivity)

                        .frame(width: 330, height: 330)

                        .animation(.easeInOut(duration: 0.9), value: selectedMode)



                    SystemPanel(tint: selectedMode.tint)

                        .frame(width: 315)

                }

                .frame(maxWidth: .infinity)

                .padding(.horizontal, 35)

                // MODE IDENTITY

                VStack(spacing: 10) {

                    Text("\(selectedMode.rawValue.uppercased()) MODE")

                        .font(.system(size: 19, weight: .semibold))

                        .tracking(5)

                        .foregroundStyle(.white)

                        .contentTransition(.opacity)



                    Text("JARVIS IS STANDING BY")

                        .font(.system(size: 9, weight: .medium))

                        .tracking(3)

                        .foregroundStyle(selectedMode.tint)

                }

                VStack(spacing: 12) {

                    if !whisperManager.isReady {
                        Button {
                            Task {
                                await whisperManager.loadModel()
                            }
                        } label: {
                            Label(
                                whisperManager.isLoading
                                    ? "LOADING MODEL..."
                                    : "LOAD WHISPER MODEL",
                                systemImage: "waveform"
                            )
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.5)
                            .foregroundStyle(selectedMode.tint)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(selectedMode.tint.opacity(0.10))
                            .clipShape(Capsule())
                            .overlay {
                                Capsule()
                                    .stroke(selectedMode.tint.opacity(0.5), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(whisperManager.isLoading)

                    } else {
                        Button {
                            if audioRecorder.isRecording {
                                let audioURL = audioRecorder.stopRecording()
                                orbActivity = .thinking

                                if let audioURL {
                                    Task {
                                        whisperManager.transcript = ""

                                        // 1. Convert recorded speech into text
                                        await whisperManager.transcribe(audioURL: audioURL)

                                        let transcript = whisperManager.transcript.trimmingCharacters(
                                            in: .whitespacesAndNewlines
                                        )

                                        if !transcript.isEmpty {
                                            userMessage = transcript
                                            showChatPage = true

                                            let model = selectedMode == .developer
                                                ? "jarvis-developer"
                                                : "jarvis-assistant"

                                            await chatManager.send(
                                                message: transcript,
                                                model: model
                                            )
                                        }

                                        orbActivity = .idle
                                    }
                                } else {
                                    orbActivity = .idle
                                }

                            } else {
                                Task {
                                    await audioRecorder.startRecording()

                                    if audioRecorder.isRecording {
                                        orbActivity = .listening
                                    }
                                }
                            }

                        } label: {
                            Label(
                                audioRecorder.isRecording
                                    ? "STOP & TRANSCRIBE"
                                    : "PUSH TO TALK",
                                systemImage: audioRecorder.isRecording
                                    ? "stop.fill"
                                    : "mic.fill"
                            )
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.5)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 13)
                            .background(
                                audioRecorder.isRecording
                                    ? Color.red.opacity(0.75)
                                    : selectedMode.tint.opacity(0.2)
                            )
                            .clipShape(Capsule())
                            .overlay {
                                Capsule()
                                    .stroke(selectedMode.tint.opacity(0.6), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(whisperManager.isTranscribing)
                    }

                    Text(
                        audioRecorder.isRecording
                            ? audioRecorder.status
                            : whisperManager.status
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))

                    if !whisperManager.transcript.isEmpty {
                        Text(whisperManager.transcript)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .lineLimit(4)
                            .frame(maxWidth: 420)
                            .padding(.horizontal, 12)
                    }

                    if let error = audioRecorder.errorMessage
                        ?? whisperManager.errorMessage {
                        Text(error)
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                    }
                }
                .padding(.vertical, 12)
                .padding(.top, 18)
                .animation(.easeInOut(duration: 0.5), value: selectedMode)



                Spacer(minLength: 30)



                // MODE SELECTOR

                VStack(spacing: 16) {

                    Text("SELECT OPERATING MODE")

                        .font(.system(size: 8, weight: .semibold))

                        .tracking(2.5)

                        .foregroundStyle(.white.opacity(0.35))



                    HStack(spacing: 12) {

                        ForEach(JarvisMode.allCases) { mode in

                            Button {

                                withAnimation(.easeInOut(duration: 0.8)) {

                                    selectedMode = mode

                                }

                            } label: {

                                VStack(spacing: 8) {

                                    Image(systemName: mode.icon)

                                        .font(.system(size: 17))



                                    Text(mode.rawValue.uppercased())

                                        .font(.system(size: 7, weight: .bold))

                                        .tracking(0.8)

                                }

                                .foregroundStyle(

                                    selectedMode == mode

                                    ? mode.tint

                                    : .white.opacity(0.35)

                                )

                                .frame(width: 86, height: 62)

                                .background {

                                    RoundedRectangle(cornerRadius: 12)

                                        .fill(

                                            selectedMode == mode

                                            ? mode.tint.opacity(0.11)

                                            : Color.white.opacity(0.025)

                                        )

                                }

                                .overlay {

                                    RoundedRectangle(cornerRadius: 12)

                                        .stroke(

                                            selectedMode == mode

                                            ? mode.tint.opacity(0.5)

                                            : Color.white.opacity(0.07),

                                            lineWidth: 1

                                        )

                                }

                            }

                            .buttonStyle(.plain)
                            .accessibilityIdentifier("mode-\(mode.rawValue.lowercased())")

                        }

                    }

                }



                Spacer(minLength: 28)



                // FOOTER

                HStack {

                    Text("PERSONAL INTELLIGENCE SYSTEM")

                    Spacer()

                    Text("CORE INTERFACE // 01")

                }

                .font(.system(size: 8, weight: .medium))

                .tracking(1.3)

                .foregroundStyle(.white.opacity(0.22))

                .padding(.horizontal, 35)

                .padding(.bottom, 20)

            }

        }
        .overlay {
            if showChatPage {
                JarvisChatPage(
                    chatManager: chatManager,
                    speechManager: speechManager,
                    whisperManager: whisperManager,
                    audioRecorder: audioRecorder,
                    userMessage: $userMessage,
                    tint: selectedMode.tint,
                    model: selectedMode == .developer
                        ? "jarvis-developer"
                        : "jarvis-assistant",
                    onBack: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            showChatPage = false
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .onAppear {
            chatManager.speechManager = speechManager
        }
        .sheet(isPresented: $showPermissions) {
            PermissionsView()
                .frame(minWidth: 700, minHeight: 650)
                .preferredColorScheme(.dark)
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 1350, minHeight: 850)


    }

}

struct JarvisChatPage: View {

    @ObservedObject var chatManager: AIChatManager
    @ObservedObject var speechManager: JarvisSpeechManager
    @ObservedObject var whisperManager: WhisperTranscriptionManager
    @ObservedObject var audioRecorder: AudioRecordingManager

    @Binding var userMessage: String
    @FocusState private var isMessageFieldFocused: Bool
    @State private var isCapturingScreen = false
    private let screenCapture = ScreenCaptureManager()

    let tint: Color
    let model: String
    let onBack: () -> Void

    private func sendMessage(_ overrideMessage: String? = nil) {
        guard chatManager.pendingApproval == nil, !isCapturingScreen else {
            return
        }

        let message = (overrideMessage ?? userMessage).trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !message.isEmpty else {
            return
        }

        userMessage = ""

        // Explicit screen inspection requests include a fresh one-shot capture.
        Task {
            var screenImage: Data?
            if ScreenCaptureManager.requestNeedsScreenshot(message) {
                isCapturingScreen = true
                do {
                    screenImage = try await screenCapture.captureJPEG()
                } catch {
                    isCapturingScreen = false
                    chatManager.errorMessage = error.localizedDescription
                    return
                }
                isCapturingScreen = false
            }
            await chatManager.send(
                message: message,
                model: model,
                screenImage: screenImage
            )
        }
    }

    private func toggleMicrophone() {
        if !whisperManager.isReady {
            Task {
                await whisperManager.loadModel()
            }
            return
        }

        if audioRecorder.isRecording {
            let audioURL = audioRecorder.stopRecording()

            guard let audioURL else {
                return
            }

            Task {
                whisperManager.transcript = ""

                await whisperManager.transcribe(audioURL: audioURL)

                let transcript = whisperManager.transcript.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

                if !transcript.isEmpty {
                    sendMessage(transcript)
                }
            }
        } else {
            Task {
                await audioRecorder.startRecording()
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {

            // HEADER
            HStack {
                Button(action: onBack) {
                    Label("DASHBOARD", systemImage: "arrow.left")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(tint)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("J.A.R.V.I.S. // CHAT")
                    .font(.system(size: 14, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(.white)

                Button {
                    speechManager.setEnabled(!speechManager.isEnabled)
                } label: {
                    Image(
                        systemName: speechManager.isEnabled
                            ? "speaker.wave.2.fill"
                            : "speaker.slash.fill"
                    )
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(tint)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("\(chatManager.messages.count) MESSAGES")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(22)

            Divider()
                .overlay(tint.opacity(0.4))

            // CONVERSATION
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 16) {
                        ForEach(chatManager.messages) { message in
                            HStack {
                                if message.role == "assistant" {
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text("J.A.R.V.I.S.")
                                            .font(.system(size: 9, weight: .bold))
                                            .tracking(1)
                                            .foregroundStyle(tint)

                                        Text(
                                            message.content.isEmpty
                                                ? "Thinking..."
                                                : message.content
                                        )
                                        .font(.system(size: 14))
                                        .foregroundStyle(.white)
                                        .textSelection(.enabled)
                                        .frame(
                                            maxWidth: .infinity,
                                            alignment: .leading
                                        )
                                    }
                                    .padding(16)
                                    .background(tint.opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 13))

                                    Spacer(minLength: 100)
                                } else {
                                    Spacer(minLength: 100)

                                    Text(message.content)
                                        .font(.system(size: 14))
                                        .foregroundStyle(.white)
                                        .textSelection(.enabled)
                                        .padding(16)
                                        .background(Color.white.opacity(0.10))
                                        .clipShape(RoundedRectangle(cornerRadius: 13))
                                }
                            }
                            .id(message.id)
                        }

                        if let approval = chatManager.pendingApproval {
                            ApprovalCard(
                                approval: approval,
                                tint: tint,
                                isProcessing: chatManager.isLoading,
                                errorMessage: chatManager.errorMessage,
                                onDecision: { approved in
                                    Task {
                                        await chatManager.decideApproval(
                                            approved: approved,
                                            model: model
                                        )
                                    }
                                }
                            )
                            .id("approval-\(approval.id)")
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 950)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: chatManager.messages.last?.content) { _, _ in
                    if let last = chatManager.messages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: chatManager.messages.count) { _, _ in
                    if let last = chatManager.messages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            Divider()
                .overlay(tint.opacity(0.3))

            // VOICE STATUS
            if audioRecorder.isRecording {
                Text(audioRecorder.status)
                    .font(.system(size: 10))
                    .foregroundStyle(tint)
                    .padding(.top, 8)
            } else if whisperManager.isTranscribing {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(tint)
                    Text("TRANSCRIBING...")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(tint)
                }
                .padding(.top, 8)
            }

            // MESSAGE COMPOSER
            HStack(spacing: 12) {
                Button {
                    guard chatManager.pendingApproval == nil,
                          !chatManager.isLoading,
                          !isCapturingScreen else { return }
                    isCapturingScreen = true
                    Task {
                        do {
                            let image = try await screenCapture.captureJPEG()
                            let prompt = userMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                            await chatManager.send(
                                message: prompt.isEmpty
                                    ? "Describe the current screen and help me with what I should do next."
                                    : prompt,
                                model: model,
                                screenImage: image
                            )
                            userMessage = ""
                        } catch {
                            chatManager.errorMessage = error.localizedDescription
                        }
                        isCapturingScreen = false
                    }
                } label: {
                    Group {
                        if isCapturingScreen {
                            ProgressView().tint(tint)
                        } else {
                            Image(systemName: "rectangle.dashed.and.paperclip")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(tint)
                        }
                    }
                    .frame(width: 42, height: 46)
                    .background(tint.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(tint.opacity(0.4), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .help("Attach one screenshot to a chat request")
                .accessibilityLabel("Attach screen to chat")
                .accessibilityIdentifier("share-screen")
                .disabled(chatManager.isLoading || chatManager.pendingApproval != nil)

                Button(action: toggleMicrophone) {
                    Image(systemName:
                        audioRecorder.isRecording
                            ? "stop.fill"
                            : "mic.fill"
                    )
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(
                        audioRecorder.isRecording ? .red : tint
                    )
                    .frame(width: 46, height: 46)
                    .background(tint.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(tint.opacity(0.4), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .disabled(whisperManager.isTranscribing)

                TextField("Ask JARVIS anything...", text: $userMessage)
                    .textFieldStyle(.plain)
                    .focused($isMessageFieldFocused)
                    .font(.system(size: 14))
                    .padding(14)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(tint.opacity(0.45), lineWidth: 1)
                    }
                    .onSubmit {
                        sendMessage()
                    }

                Button {
                    sendMessage()
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 46)
                        .background(tint.opacity(0.8))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(
                    userMessage.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty
                )
            }
            .padding(20)
            .frame(maxWidth: 1000)

            if chatManager.pendingApproval != nil && !chatManager.isLoading {
                Text("JARVIS IS WAITING FOR YOUR APPROVAL")
                    .font(.system(size: 9, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(tint.opacity(0.8))
                    .padding(.bottom, 10)
            } else if chatManager.isLoading {
                Text((chatManager.operationStatus
                    ?? (chatManager.pendingApproval == nil
                        ? "JARVIS IS GENERATING"
                        : "JARVIS IS PROCESSING YOUR DECISION"))
                    .uppercased())
                    .font(.system(size: 9, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(tint.opacity(0.8))
                    .padding(.bottom, 10)
            }

            if let error = chatManager.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.bottom, 10)
            }

            if let error = audioRecorder.errorMessage
                ?? whisperManager.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.bottom, 10)
            }
        }
        .background(Color.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            isMessageFieldFocused = true
        }
        .task {
            guard !ProcessInfo.processInfo.arguments.contains("-ui-testing") else {
                return
            }
            await chatManager.restoreConversation()
            await chatManager.pollComputerActions()
        }
    }
}

private struct ApprovalCard: View {
    let approval: ApprovalPayload
    let tint: Color
    let isProcessing: Bool
    let errorMessage: String?
    let onDecision: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(tint)
                Text("ACTION APPROVAL REQUIRED")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(tint)
                Spacer()
                if isProcessing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(tint)
                }
            }

            approvalDetail("TOOL", value: approval.tool_name)
            approvalDetail("PERMISSION", value: approval.permission)
            approvalDetail("EXPIRES", value: formattedExpiry)

            VStack(alignment: .leading, spacing: 7) {
                Text("ARGUMENTS")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.45))
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(argumentsText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(11)
                .background(Color.black.opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                decisionButton("REJECT", icon: "xmark", approved: false)
                decisionButton("APPROVE", icon: "checkmark", approved: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .stroke(tint.opacity(0.42), lineWidth: 1)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 950)
    }

    private var argumentsText: String {
        let value = approval.arguments.mapValues(\.foundationValue)
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(
                withJSONObject: value,
                options: [.prettyPrinted, .sortedKeys]
              ),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private var formattedExpiry: String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        guard let date = formatter.date(from: approval.expires_at)
                ?? ISO8601DateFormatter().date(from: approval.expires_at) else {
            return approval.expires_at
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func approvalDetail(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 82, alignment: .leading)
            Text(value.replacingOccurrences(of: "_", with: " ").uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .textSelection(.enabled)
        }
    }

    private func decisionButton(
        _ title: String,
        icon: String,
        approved: Bool
    ) -> some View {
        Button {
            onDecision(approved)
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(approved ? .black : .white.opacity(0.85))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(approved ? tint : Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(isProcessing)
        .opacity(isProcessing ? 0.55 : 1)
    }
}

// MARK: - ANIMATED ORB CORE





enum OrbActivity {

    case idle

    case listening

    case thinking

    case executing



    var label: String {

        switch self {

        case .idle: return "STANDING BY"

        case .listening: return "LISTENING"

        case .thinking: return "PROCESSING"

        case .executing: return "EXECUTING"

        }

    }

}



struct OrbCoreView: View {



    let tint: Color



    @Binding var activity: OrbActivity

    @State private var ringRotation = false

    @State private var innerRotation = false

    @State private var pulse = false



    private var pulseDuration: Double {

        switch activity {

        case .idle: return 2.8

        case .listening: return 0.8

        case .thinking: return 1.3

        case .executing: return 0.45

        }

    }



    private var coreScale: CGFloat {

        switch activity {

        case .idle: return 1.0

        case .listening: return 1.18

        case .thinking: return 1.08

        case .executing: return 1.22

        }

    }



    var body: some View {

        VStack(spacing: 12) {

            ZStack {



                // Atmospheric glow

                Circle()

                    .fill(tint.opacity(activity == .idle ? 0.16 : 0.3))

                    .frame(width: 250, height: 250)

                    .blur(radius: 75)

                    .scaleEffect(pulse ? coreScale : 0.85)



                // Outer orbital ring

                Circle()

                    .stroke(

                        AngularGradient(

                            colors: [

                                .clear,

                                tint.opacity(0.9),

                                .white.opacity(0.8),

                                tint.opacity(0.15),

                                .clear

                            ],

                            center: .center

                        ),

                        style: StrokeStyle(

                            lineWidth: activity == .executing ? 2.5 : 1.5,

                            dash: activity == .listening ? [2, 5] : [3, 9]

                        )

                    )

                    .frame(width: 300, height: 300)

                    .rotationEffect(.degrees(ringRotation ? 360 : 0))



                // Inner orbital ring

                Circle()

                    .stroke(

                        AngularGradient(

                            colors: [

                                tint.opacity(0.05),

                                tint.opacity(0.9),

                                .clear,

                                tint.opacity(0.5),

                                .clear

                            ],

                            center: .center

                        ),

                        lineWidth: 2

                    )

                    .frame(width: 255, height: 255)

                    .rotationEffect(.degrees(innerRotation ? -360 : 0))



                // Fine inner ring

                Circle()

                    .stroke(

                        tint.opacity(0.35),

                        style: StrokeStyle(

                            lineWidth: 0.7,

                            dash: [2, 6]

                        )

                    )

                    .frame(width: 220, height: 220)



                // Energy core

                Circle()

                    .fill(

                        RadialGradient(

                            colors: [

                                .white.opacity(0.95),

                                tint.opacity(0.95),

                                tint.opacity(0.48),

                                tint.opacity(0.08),

                                .clear

                            ],

                            center: .center,

                            startRadius: 2,

                            endRadius: 115

                        )

                    )

                    .frame(width: 205, height: 205)

                    .blur(radius: 2)

                    .scaleEffect(pulse ? coreScale : 0.9)



                // Inner highlight

                Circle()

                    .fill(

                        RadialGradient(

                            colors: [

                                .white.opacity(0.9),

                                tint.opacity(0.35),

                                .clear

                            ],

                            center: .center,

                            startRadius: 1,

                            endRadius: 65

                        )

                    )

                    .frame(width: 120, height: 120)

                    .blur(radius: 9)



                // Core point

                Circle()

                    .fill(.white)

                    .frame(width: 7, height: 7)

                    .shadow(color: tint, radius: 15)

                    .shadow(color: tint, radius: 30)



                // Listening waveform

                if activity == .listening {

                    HStack(spacing: 5) {

                        ForEach(0..<9, id: \.self) { index in

                            Capsule()

                                .fill(tint.opacity(0.85))

                                .frame(width: 2, height: pulse ? 12 + CGFloat(index % 4) * 9 : 7)

                        }

                    }

                    .offset(y: 170)

                    .transition(.opacity)

                }

            }

            .contentShape(Circle())

            Text(activity.label)

                .font(.system(size: 9, weight: .semibold))

                .tracking(3)

                .foregroundStyle(tint.opacity(0.85))

                .animation(.easeInOut(duration: 0.3), value: activity)

        }

        .onAppear {

            startAnimations()

        }

        .onChange(of: activity) { _, _ in

            pulse = false



            withAnimation(

                .easeInOut(duration: pulseDuration)

                    .repeatForever(autoreverses: true)

            ) {

                pulse = true

            }

        }

    }



    private func cycleActivity() {

        withAnimation(.easeInOut(duration: 0.5)) {

            switch activity {

            case .idle:

                activity = .listening

            case .listening:

                activity = .thinking

            case .thinking:

                activity = .executing

            case .executing:

                activity = .idle

            }

        }

    }



    private func startAnimations() {

        withAnimation(

            .linear(duration: activity == .executing ? 5 : 20)

                .repeatForever(autoreverses: false)

        ) {

            ringRotation = true

        }



        withAnimation(

            .linear(duration: 12)

                .repeatForever(autoreverses: false)

        ) {

            innerRotation = true

        }



        withAnimation(

            .easeInOut(duration: pulseDuration)

                .repeatForever(autoreverses: true)

        ) {

            pulse = true

        }

    }

}



// MARK: - MISSION INTELLIGENCE PANEL



struct MissionPanel: View {



    let tint: Color
    let onOpenChat: () -> Void



    @State private var hovering = false



    var body: some View {

        VStack(alignment: .leading, spacing: 14) {



            HStack {

                Text("MISSION INTELLIGENCE")

                    .font(.system(size: 11, weight: .bold))

                    .tracking(1.2)



                Spacer()



                Circle()

                    .fill(tint)

                    .frame(width: 5, height: 5)

            }



            Divider()

                .overlay(tint.opacity(0.25))



            VStack(alignment: .leading, spacing: 7) {

                Text("CURRENT MISSION")

                    .font(.system(size: 9, weight: .bold))

                    .tracking(1)

                    .foregroundStyle(.white.opacity(0.35))



                Text("No active mission")

                    .font(.system(size: 13, weight: .medium))

                    .foregroundStyle(.white.opacity(0.8))



                Text("Your tasks will appear here when JARVIS is activated.")

                    .font(.system(size: 11))

                    .foregroundStyle(.white.opacity(0.38))

                    .fixedSize(horizontal: false, vertical: true)

            }



            Divider()

                .overlay(.white.opacity(0.08))



            Text("ACTIVITY")

                .font(.system(size: 9, weight: .bold))

                .tracking(1)

                .foregroundStyle(.white.opacity(0.4))



            activityRow(

                "Waiting for command",

                icon: "circle",

                color: tint

            )



            activityRow(

                "No tasks running",

                icon: "minus.circle",

                color: .gray

            )



            activityRow(

                "Workspace ready",

                icon: "checkmark.circle",

                color: .green

            )

            Button(action: onOpenChat) {
                HStack(spacing: 9) {
                    Image(systemName: "message.fill")
                        .foregroundStyle(tint)

                    Text("OPEN JARVIS CHAT")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1)

                    Spacer()

                    Image(systemName: "arrow.right")
                        .font(.system(size: 10))
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(11)
                .background(tint.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay {
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(tint.opacity(0.4), lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("open-jarvis-chat")



            Spacer(minLength: 0)



            Text("LIVE TASK MONITOR")

                .font(.system(size: 9, weight: .medium))

                .tracking(1)

                .foregroundStyle(tint.opacity(0.7))

        }

        .padding(16)

        .frame(height: 410)

        .background(

            .white.opacity(hovering ? 0.13 : 0.085)



        )

        .clipShape(RoundedRectangle(cornerRadius: 15))

        .overlay {

            RoundedRectangle(cornerRadius: 15)

                .stroke(

                    tint.opacity(hovering ? 0.95 : 0.65),

                    lineWidth: hovering ? 1.8 : 1.4

                )

        }

        .opacity(1)

        .onHover { hovering = $0 }

        .animation(.easeInOut(duration: 0.3), value: hovering)

    }



    private func activityRow(

        _ title: String,

        icon: String,

        color: Color

    ) -> some View {

        HStack(spacing: 9) {

            Image(systemName: icon)

                .font(.system(size: 10))

                .foregroundStyle(color)



            Text(title)

                .font(.system(size: 11))

                .foregroundStyle(.white.opacity(0.65))

                .lineLimit(1)



            Spacer(minLength: 0)

        }

    }

}



// MARK: - SYSTEM INTELLIGENCE PANEL



struct SystemPanel: View {



    let tint: Color



    @State private var hovering = false



    var body: some View {

        VStack(alignment: .leading, spacing: 14) {



            HStack {

                Text("SYSTEM INTELLIGENCE")

                    .font(.system(size: 11, weight: .bold))

                    .tracking(1.2)



                Spacer()



                Image(systemName: "cpu")

                    .foregroundStyle(tint)

                    .font(.system(size: 12))

            }



            Divider()

                .overlay(tint.opacity(0.25))



            VStack(alignment: .leading, spacing: 13) {

                systemRow("AI ENGINE", value: "Not connected")

                systemRow("VOICE", value: "Standby")

                systemRow("LOCAL MODEL", value: "Not loaded")

                systemRow("SCREEN ACCESS", value: "Disabled")

                systemRow("COMPUTER CONTROL", value: "Inactive")

            }



            Divider()

                .overlay(.white.opacity(0.08))



            Text("SYSTEM STATUS")

                .font(.system(size: 9, weight: .bold))

                .tracking(1)

                .foregroundStyle(.white.opacity(0.4))



            HStack(spacing: 7) {

                Circle()

                    .fill(.green)

                    .frame(width: 6, height: 6)



                Text("CORE INTERFACE ONLINE")

                    .font(.system(size: 9, weight: .medium))

                    .tracking(0.5)

                    .foregroundStyle(.green.opacity(0.8))

            }



            Spacer(minLength: 0)



            Text("TELEMETRY")

                .font(.system(size: 9, weight: .medium))

                .tracking(1)

                .foregroundStyle(tint.opacity(0.7))

        }

        .padding(16)

        .frame(height: 370)

        .background(

            .white.opacity(hovering ? 0.13 : 0.085)

        )

        .clipShape(RoundedRectangle(cornerRadius: 15))

        .overlay {

            RoundedRectangle(cornerRadius: 15)

                .stroke(

                    tint.opacity(hovering ? 0.95 : 0.65),

                    lineWidth: hovering ? 1.8 : 1.4

                )

        }

        .opacity(1)

        .onHover { hovering = $0 }

        .animation(.easeInOut(duration: 0.3), value: hovering)

    }



    private func systemRow(

        _ title: String,

        value: String

    ) -> some View {

        VStack(alignment: .leading, spacing: 4) {

            Text(title)

                .font(.system(size: 9, weight: .bold))

                .tracking(0.7)

                .foregroundStyle(.white.opacity(0.35))



            Text(value)

                .font(.system(size: 11, weight: .medium))

                .foregroundStyle(.white.opacity(0.75))

        }

    }

}

