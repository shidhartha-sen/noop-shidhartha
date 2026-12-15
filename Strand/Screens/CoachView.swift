import SwiftUI
import MarkdownUI
import PhotosUI
import UniformTypeIdentifiers
import StrandDesign
import StrandAnalytics
import WhoopStore

/// Coach, the one feature in NOOP that talks to the network.
///
/// It is strictly opt-in and bring-your-own-key: the user pastes their own OpenAI
/// or Anthropic API key (stored in the macOS Keychain by `AICoachEngine`), and only
/// a compact text summary of their metrics plus their question ever leaves the Mac.
/// Nothing is sent until a key is saved and a question asked.
///
/// This screen compiles against `AICoachEngine`'s public API (the macos-core agent's
/// contract): `hasKey`, `provider` / `provider.modelOptions`, `model`, `messages`,
/// `sending`, `errorText`, `setKey(_:)`, `clearKey()`, and `send(_:)`.
struct CoachView: View {
    @EnvironmentObject var coach: AICoachEngine
    /// K8: used by "Save to Journal" — saves the coach advice as a journal entry with the text
    /// in the notes field, so it appears alongside other journal entries in Insights.
    @EnvironmentObject var repo: Repository

    /// Set when Coach is presented as a full-screen takeover (iOS, from the Coach tab item): draws the
    /// X that closes it and drops the room the floating tab bar would otherwise need. Nil wherever
    /// Coach is embedded (the macOS sidebar, a pillar sheet), which keeps those exactly as they were.
    var onClose: (() -> Void)? = nil

    init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    /// Draft text in the composer (the question being typed).
    /// K15: the composer draft is persisted to UserDefaults so it survives an app relaunch.
    /// Restored on first appear, saved on every change. Keyed identically to the Android twin.
    private static let draftKey = "coach.composerDraft"
    @State private var draft: String = UserDefaults.standard.string(forKey: "coach.composerDraft") ?? ""
    /// Pending key text in the setup card (never persisted here, handed to `setKey`).
    @State private var keyDraft: String = ""
    /// The replacement key, typed into the editor a rejection or Update key opens. Separate from
    /// `keyDraft` so the
    /// setup card's own field is untouched, and cleared on save so a secret does not sit in view state
    /// after it has been stored. Twin of the Kotlin `keyFix`.
    @State private var keyFix: String = ""
    @State private var showKeyEditor = false
    /// Whether the model selector is in free-text "Custom…" mode.
    @State private var customModel: Bool = false
    /// The id typed in the "Custom…" field.
    @State private var customModelDraft: String = ""
    @FocusState private var composerFocused: Bool

    /// K2: confirmation gate for the destructive "Clear conversation" toolbar action.
    @State private var showClearConfirm = false
    /// #2243: the coach settings, presented as a sheet. See `CoachSettingsView` for why a sheet
    /// rather than a push.
    @State private var showSettings = false
    /// Whether the end of the conversation is on screen (the ↓ jump button shows when it is not).
    @State private var atBottom = true
    /// The chat list's position, the ONE source of truth for it: 0 shut, 1 fully open. A drag moves it
    /// directly (no animation); only settling springs it to 0 or 1.
    @State private var drawerPosition: CGFloat = 0
    /// The position when the current drag began; nil while no drag is in progress.
    @State private var dragStartPosition: CGFloat?
    /// The chat list's search text.
    @State private var drawerSearch = ""
    /// When the last streaming tick fired, and how much text had arrived by then (see `streamTick`).
    @State private var lastStreamTick = Date.distantPast
    @State private var lastStreamCount = 0
    /// The dock's height, so the ↓ can float just above it from outside the scroll view.
    @State private var dockHeight: CGFloat = 0
    /// The + menu's pickers (Camera, Photos, Files).
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false

    /// Sentinel tag for the "Custom…" entry in the model Picker.
    private let customModelTag = "__custom__"

    /// Contextual suggestion chips, derived from today's bands by `AICoachEngine.suggestions`
    /// (→ `CoachSuggestions`). Falls back to a stable generic set when there is no data. Recomputed
    /// on each body evaluation so a fresh sync immediately updates the chips.
    private var suggestions: [String] { coach.suggestions }

    var body: some View {
        Group {
            if coach.isConfigured {
                chatScreen
            } else {
                ScreenScaffold(title: "Coach",
                               subtitle: "Ask about your charge, effort, rest and workouts, grounded in your own numbers.",
                               // Liquid finish: the same full-bleed day-of-sky backdrop Today + the other liquid
                               // tabs carry, so the setup card sits in one atmosphere with them.
                               topBackground: liquidScaffoldSky()) {
                    setupCard
                }
                .overlay(alignment: .topTrailing) {
                    if let onClose {
                        Button {
                            StrandHaptic.light.play()
                            onClose()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(StrandPalette.textPrimary)
                                .frame(width: 44, height: 44)
                        }
                        .tapButtonStyle(.plain)
                        .contentShape(Circle())
                        .nativeLiquidGlassPanel(Circle())
                        .padding(.trailing, NoopMetrics.space4)
                        .padding(.top, NoopMetrics.space2)
                        .accessibilityLabel("Close")
                    }
                }
            }
        }
        // macOS only. On iOS these actions live in Coach settings (and Clear conversation in the top bar)
        // instead, because the navigation bar is hidden for the full-screen chat and VISIBLE in the pillar
        // sheet, so leaving them here would render nothing in one and duplicates in the other. The `#if` sits on the CHAIN rather than inside the builder:
        // `ToolbarContentBuilder` is not relied on to accept an empty body, and the one other
        // conditional toolbar here (CoupledView) always yields an item on both platforms. (#2206)
        #if os(macOS)
        .toolbar {
            if coach.isConfigured {
                if coach.provider != .chatGPT {
                    ToolbarItem {
                        Button {
                            toggleKeyEditor()
                        } label: {
                            Label("Update key", systemImage: "key.fill")
                        }
                    }
                }
                // K2: wipe the persisted + in-memory conversation. Confirmed, since it's destructive.
                ToolbarItem {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Label("Clear conversation", systemImage: "trash")
                    }
                    .help("Clear the saved conversation")
                    .accessibilityLabel("Clear conversation")
                    .disabled(coach.messages.isEmpty)
                }
                ToolbarItem {
                    Button(role: .destructive) {
                        coach.disconnect()
                        keyDraft = ""
                    } label: {
                        Label("Disconnect", systemImage: "gearshape")
                    }
                    .help("Forget the saved key and disconnect")
                    .accessibilityLabel("Disconnect provider")
                }
            }
        }
        #endif
        // #2243: coach settings. `repo` rides along because the scaffold's environment is not
        // inherited by a sheet's own view tree.
        .sheet(isPresented: $showSettings) {
            CoachSettingsView()
                .environmentObject(coach)
                .environmentObject(repo)
        }
        .confirmationDialog(
            "Clear conversation?",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) { coach.clearConversation() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the saved conversation from this device. Coach history is your own notes, not medical advice.")
        }
        // Opening Coach shows the chat that was open last time, or a new empty one, never a brief. The one
        // exception is a tap on the morning-brief notification: that open shows the brief, in a chat of
        // its own, so it never lands inside the chat that was open. (The brief is otherwise generated on
        // request in Coach settings; nothing is sent over the network just because Coach opened.)
        // One sequential `.task`, so the restore finishes before the brief check reads the transcript.
        .task {
            await coach.loadPersistedMessagesIfNeeded()
            if CoachBriefScheduler.briefTapPending, let stored = CoachBriefScheduler.consumeStoredBrief() {
                if !coach.messages.isEmpty { coach.newConversation() }
                coach.surfaceScheduledBrief(stored)
            }
            CoachBriefScheduler.briefTapPending = false
            CoachBriefScheduler.activateIfEnabled { await coach.generateBrief() }
        }
        // #1862: a question handed over by the Today launcher sheet. Cleared BEFORE sending so a view
        // rebuild mid-flight cannot send it twice, and gated on `isConfigured` so an unconfigured handoff
        // (which the launcher does not produce, but a future caller might) degrades to showing setup
        // rather than a failed request.
        .task(id: coach.pendingPrompt) {
            guard let prompt = coach.pendingPrompt, !prompt.isEmpty else { return }
            coach.pendingPrompt = nil
            guard coach.isConfigured else { return }
            // Its own task (not this view's), so closing Coach does not cancel the reply.
            coach.ask(prompt)
        }
        // K15: persist the composer draft so it survives an app relaunch.
        .onChangeCompat(of: draft) { newValue in
            UserDefaults.standard.set(newValue, forKey: Self.draftKey)
        }
        // K14: haptic feedback when a reply lands in the chat on screen. Keyed on the reply itself, not
        // on `sending`, which also goes false when the wearer simply moves to another chat.
        .onChangeCompat(of: coach.replyingConversationId) { [previous = coach.replyingConversationId] id in
            if id == nil, previous == coach.conversationId, !coach.messages.isEmpty {
                triggerReplyHaptic()
            }
        }
    }

    // MARK: - Setup (no key yet)

    private var setupCard: some View {
        StrandCard(padding: NoopMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                HStack(spacing: NoopMetrics.space2_5) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(StrandPalette.accent)
                        .accessibilityHidden(true)
                    Text("Connect a provider")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                }

                Text("Coach uses your own API key. Pick a provider, paste a key, and choose a model. Your key is stored securely in the Keychain and never leaves \(Platform.deviceNounPhrase) except as the request you make.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                // Provider
                VStack(alignment: .leading, spacing: NoopMetrics.space1_5) {
                    Text("Provider").settingsLabel()
                    Picker("Provider", selection: $coach.provider) {
                        ForEach(AIProvider.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Provider")
                }

                if coach.provider == .chatGPT {
                    chatGPTSignIn
                }

                // Server URL (Custom / local LLM only)
                if coach.provider == .custom {
                    VStack(alignment: .leading, spacing: NoopMetrics.space1_5) {
                        Text("Server URL").settingsLabel()
                        TextField("http://localhost:11434/v1", text: $coach.customBaseURL)
                            .textFieldStyle(.plain)
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .padding(.horizontal, NoopMetrics.space3)
                            .padding(.vertical, NoopMetrics.space2)
                            .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous)
                                .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                            .disableAutocorrection(true)
                            .accessibilityLabel("Server URL")
                        Text("Any OpenAI-compatible server: Ollama, LM Studio, llama.cpp, or your own gateway. Stays on your network; nothing leaves \(Platform.deviceNounPhrase).")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: NoopMetrics.space1_5) {
                        Text("Key header").settingsLabel()
                        Picker("Key header", selection: $coach.customAuthHeader) {
                            ForEach(CustomAIAuthHeader.allCases) { header in
                                Text(header.displayName).tag(header)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .accessibilityLabel("Key header")
                        Text("Use Bearer for most local servers; use x-api-key for gateways that require the key in that header.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Model + key: not for ChatGPT, whose models come from the signed-in account and whose
                // credential is the sign-in itself.
                if coach.provider != .chatGPT {
                    // Model
                    modelSelector

                    // Key
                    VStack(alignment: .leading, spacing: NoopMetrics.space1_5) {
                        Text(coach.provider == .custom ? "API key (optional)" : "API key").settingsLabel()
                        SecureField(coach.provider == .custom
                                    ? "Only if your server requires one"
                                    : "Paste your \(coach.provider.displayName) API key", text: $keyDraft)
                            .textFieldStyle(.plain)
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .padding(.horizontal, NoopMetrics.space3)
                            .padding(.vertical, NoopMetrics.space2)
                            .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous)
                                .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                            .onSubmit { coach.provider == .custom ? connectCustom() : saveKey() }
                            .accessibilityLabel("API key")
                    }

                    HStack {
                        if coach.provider == .custom {
                            NoopButton("Connect", systemImage: "link", kind: .primary, action: connectCustom)
                                .disabled(coach.customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        } else {
                            NoopButton("Save key", systemImage: "key.fill", kind: .primary, action: saveKey)
                                .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        Spacer()
                    }
                }

                // Whatever the last attempt from THIS card ran into. The setup card had no error line
                // at all, so every way it can fail before a key is committed failed silently: a Refresh
                // the provider turned away, a Connect to a server that wants auth. The wearer saw a
                // button do nothing. No repair affordance beside it, unlike the chat: the key field is
                // already on screen, which is the whole point of the card.
                if let error = coach.errorText, !error.isEmpty {
                    errorBanner(error)
                }

                Divider().overlay(StrandPalette.hairline)
                privacyFootnote
            }
        }
    }

    /// Model selector: a Picker over `coach.availableModels` with a free-text "Custom…" path and a
    /// "Refresh models" button that fetches the provider's live list.
    private var modelSelector: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1_5) {
            HStack {
                Text("Model").settingsLabel()
                Spacer()
                Button {
                    Task { await coach.refreshModels() }
                } label: {
                    Label("Refresh models", systemImage: "arrow.clockwise")
                        .font(StrandFont.footnote)
                        .labelStyle(.titleAndIcon)
                }
                .tapButtonStyle(.plain)
                .foregroundStyle(StrandPalette.accent)
                .disabled(!coach.hasKey)
                .help("Fetch the available models from \(coach.provider.displayName) using your saved key")
                .accessibilityLabel("Refresh models from provider")
            }

            Picker("Model", selection: modelPickerSelection) {
                ForEach(coach.availableModels, id: \.self) { m in
                    Text(m).tag(m)
                }
                Divider()
                Text("Custom…").tag(customModelTag)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel("Model")

            if customModel {
                HStack(spacing: NoopMetrics.space2) {
                    TextField("Enter a model id", text: $customModelDraft)
                        .textFieldStyle(.plain)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .padding(.horizontal, NoopMetrics.space3)
                        .padding(.vertical, NoopMetrics.space2)
                        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous)
                            .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                        .onSubmit(applyCustomModel)
                        .accessibilityLabel("Custom model id")

                    Button("Use", action: applyCustomModel)
                        .tapButtonStyle(NoopButtonStyle(.secondary))
                        .disabled(customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Use custom model")
                }
            }
        }
    }

    /// Bridges the model Picker to `coach.model`, with a "Custom…" sentinel that opens the free-text
    /// field instead of selecting a real id.
    private var modelPickerSelection: Binding<String> {
        Binding(
            get: { customModel ? customModelTag : coach.model },
            set: { newValue in
                if newValue == customModelTag {
                    customModel = true
                    if customModelDraft.isEmpty { customModelDraft = coach.model }
                } else {
                    customModel = false
                    coach.model = newValue
                }
            }
        )
    }

    private func applyCustomModel() {
        let trimmed = customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coach.setCustomModel(trimmed)
        customModel = false
    }

    // MARK: - Connected state


    /// One turn. The wearer's question is a flat raised bubble on the right; the coach's reply is plain,
    /// full-width Markdown with a row of actions (Copy, Share, Save to Journal) and its time under it.
    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack(alignment: .bottom) {
                Spacer(minLength: 56)
                // A file sent with the question shows as a label above its bubble.
                VStack(alignment: .trailing, spacing: NoopMetrics.space1) {
                    if let name = message.attachmentName {
                        Label { Text(verbatim: name).lineLimit(1).truncationMode(.middle) } icon: {
                            Image(systemName: "paperclip")
                        }
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                    }
                    Text(message.text)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, NoopMetrics.space4)
                        .padding(.vertical, 11)
                        // A flat raised bubble: no gradient, no accent fill (2026-12 revamp).
                        .background(StrandPalette.surfaceRaised,
                                    in: RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
                        .frame(maxWidth: 520, alignment: .trailing)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("You said: \(message.text)")
        case .assistant:
            // LLM replies arrive as Markdown (bold, lists, headings, tables), rendered with the Strand
            // theme straight on the canvas, like a document rather than a chat bubble. User bubbles stay
            // verbatim `Text` so typed `*`/`#` never turn into surprise formatting.
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Markdown(message.text)
                    .markdownTheme(.strand)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Coach said: \(message.text)")
                    // K8: the same actions on long-press / right-click.
                    .contextMenu { replyActions(message) }
                // The action row only under a finished reply, never under one still streaming in.
                if !(coach.sending && message.id == coach.messages.last?.id) {
                    replyActionRow(message)
                }
            }
        }
    }

    /// K8: Copy / Share / Save to Journal, for the context menu.
    @ViewBuilder
    private func replyActions(_ message: ChatMessage) -> some View {
        Button { copyText(message.text) } label: { Label("Copy", systemImage: "doc.on.doc") }
        ShareLink(item: message.text) { Label("Share", systemImage: "square.and.arrow.up") }
        Button { saveAdvice(message.text) } label: { Label("Save to Journal", systemImage: "square.and.pencil") }
    }

    /// The same three actions as icons under a reply, with the reply's time on the right.
    private func replyActionRow(_ message: ChatMessage) -> some View {
        // Each icon gets a 36 pt square to hit, not just its 16 pt glyph. No extra tap gestures on these
        // controls: a simultaneous TapGesture on a Button, ShareLink or Menu can take the first tap from
        // it on iOS 18 and later. The app-wide tap haptic already covers the tick.
        HStack(spacing: NoopMetrics.space2) {
            Button { copyText(message.text) } label: { replyActionIcon("doc.on.doc") }
                .accessibilityLabel("Copy")
            ShareLink(item: message.text) { replyActionIcon("square.and.arrow.up") }
                .accessibilityLabel("Share")
            Button { saveAdvice(message.text) } label: { replyActionIcon("square.and.pencil") }
                .accessibilityLabel("Save to Journal")
            Spacer(minLength: 0)
            Text(message.date.formatted(date: .omitted, time: .shortened))
                .font(StrandFont.captionNumber)
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .font(.system(size: 16, weight: .regular))
        .foregroundStyle(StrandPalette.textSecondary)
        .tapButtonStyle(.plain)
        .padding(.leading, -NoopMetrics.space2)   // keeps the first glyph roughly under the reply text
    }

    private func replyActionIcon(_ name: String) -> some View {
        Image(systemName: name)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
    }

    private func copyText(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }

    private var typingIndicator: some View {
        HStack(spacing: NoopMetrics.space2) {
            ProgressView().controlSize(.small).tint(StrandPalette.accent)
            Text("Coach is thinking…")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: 0)
        }
        .accessibilityLabel("Coach is thinking")
    }

    /// The day the conversation is on, as a small glass chip above the first message ("Today", or the
    /// date once the conversation is from an earlier day).
    private var conversationDayChip: some View {
        let first = coach.messages.first?.date ?? Date()
        let label = Calendar.current.isDateInToday(first)
            ? String(localized: "Today")
            : first.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return Text(label)
            .font(StrandFont.footnote.weight(.semibold))
            .foregroundStyle(StrandPalette.textSecondary)
            .padding(.horizontal, NoopMetrics.space3)
            .padding(.vertical, NoopMetrics.space1_5)
            .nativeLiquidGlassPanel(Capsule())
            .frame(maxWidth: .infinity)
    }

    private func errorBanner(_ message: String) -> some View {
        StrandCard(padding: NoopMetrics.cardPadding) {
            HStack(alignment: .top, spacing: NoopMetrics.space2_5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(StrandPalette.statusCritical)
                    .accessibilityHidden(true)
                Text(message)
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.statusCritical)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Error: \(message)")
    }

    /// The inline replacement-key editor, shown after a rejection or an Update key action.
    ///
    /// Saving goes through `setKey`, which replaces the stored key and leaves the transcript alone. The
    /// existing route was the Disconnect button, which also wipes the conversation and un-commits a
    /// custom provider: far more than correcting a typo asks for, and named for an outcome the wearer
    /// is trying to avoid. Twin of the Kotlin editor in `CoachChat`.
    private var keyRepairPanel: some View {
        StrandCard(padding: NoopMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                if coach.keyRejected {
                    Text("Paste the corrected key. Your conversation is kept.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SecureField("Paste your \(coach.provider.displayName) API key", text: $keyFix)
                    .textFieldStyle(.plain)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .padding(.horizontal, NoopMetrics.space3)
                    .padding(.vertical, NoopMetrics.space2)
                    .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous)
                        .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                    .onSubmit(saveRepairedKey)
                    .accessibilityLabel(coach.keyRejected ? Text("Corrected API key") : Text("API key"))
                HStack {
                    NoopButton("Update key", systemImage: "key.fill", kind: .primary, action: saveRepairedKey)
                        .disabled(keyFix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    if showKeyEditor && !coach.keyRejected {
                        Button("Cancel") { toggleKeyEditor() }
                    }
                }
            }
        }
    }

    /// Store the corrected key and drop it from view state. `setKey` clears the error and the rejection
    /// flag, which is what closes this panel.
    private func saveRepairedKey() {
        let trimmed = keyFix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coach.setKey(trimmed)
        guard coach.errorText == nil else { return }
        keyFix = ""
        showKeyEditor = false
    }

    private func toggleKeyEditor() {
        showKeyEditor.toggle()
        if !showKeyEditor { keyFix = "" }
    }

    /// K7: True when follow-up chips should show instead of the initial contextual chips —
    /// i.e. the transcript is non-empty, the last message is from the assistant, and a reply
    /// is not currently in flight.
    private var showFollowUpChips: Bool {
        guard let last = coach.messages.last, !coach.sending else { return false }
        return last.role == .assistant
    }

    /// K7: Follow-up suggestion chips shown after each assistant reply, so the user can dig
    /// deeper without typing. Uses the static `AICoachEngine.followUpSuggestions` list.
    private var followUpChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoopMetrics.space2) {
                ForEach(AICoachEngine.followUpSuggestions, id: \.self) { prompt in
                    Button {
                        send(prompt)
                    } label: {
                        Text(prompt)
                            .font(StrandFont.captionNumber)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .padding(.horizontal, NoopMetrics.space3)
                            .padding(.vertical, NoopMetrics.space2)
                    }
                    .tapButtonStyle(.plain)
                    .contentShape(Capsule())
                    .nativeLiquidGlassPanel(Capsule())
                    .disabled(coach.replyInFlight)
                    .accessibilityLabel("Follow-up prompt: \(prompt)")
                }
            }
            // The row runs edge to edge (a carousel), so the first chip is inset to line up with the
            // composer and the replies, the same as the starter cards.
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.vertical, NoopMetrics.spaceHalf)
        }
    }

    // MARK: - Chat screen
    //
    // A full-height chat on the app's own sky: a slim top bar, then either the welcome hero (today's
    // date and a heading) or the conversation, then a row of action cards above a rounded pill
    // composer docked at the bottom. Replaces the earlier stacked-cards layout (header pill, boxed
    // transcript, chips, square composer) on both Apple platforms; the setup card above is unchanged.

    /// The chat, with the chat list as a drawer on its left (the ChatGPT layout). Deliberately minimal:
    /// - both layers stay mounted; the list takes touches only when fully open;
    /// - one position (`drawerPosition`, 0 to 1) drives everything: the conversation's offset, the
    ///   list's fade and the dim over the conversation;
    /// - a plain pan moves that position directly while the finger is down, and one spring settles
    ///   it open or shut on release (past halfway, counting the flick's momentum);
    /// - ☰, a tap on the dimmed conversation and the list's own actions settle it the same way.
    /// On iOS 18 the pan is a standard UIKit `UIPanGestureRecognizer` attached through SwiftUI's own
    /// `UIGestureRecognizerRepresentable`, which only starts on a mostly horizontal move, so vertical
    /// scrolling is left alone. Earlier systems and the Mac use a SwiftUI `DragGesture`.
    private var chatScreen: some View {
        GeometryReader { geo in
            let drawerWidth = min(geo.size.width * 0.82, 360)
            ZStack(alignment: .leading) {
                chatDrawer
                    .frame(width: drawerWidth)
                    .frame(maxHeight: .infinity)
                    .opacity(drawerPosition)
                    .allowsHitTesting(drawerPosition == 1)
                    .accessibilityHidden(drawerPosition < 1)
                chatColumn
                    .overlay {
                        if drawerPosition > 0 {
                            // The dimmed conversation: a tap closes the list.
                            StrandPalette.surfaceBase.opacity(0.35 * drawerPosition)
                                .contentShape(Rectangle())
                                .onTapGesture { setDrawer(open: false) }
                        }
                    }
                    .offset(x: drawerWidth * drawerPosition)
            }
            .drawerPan(
                onChanged: { dx in dragDrawer(by: dx, width: drawerWidth) },
                onEnded: { velocity in endDrawerDrag(velocity: velocity, width: drawerWidth) }
            )
        }
        .background(chatBackdrop.ignoresSafeArea())
        .task(id: showDrawer) {
            if showDrawer { await coach.refreshConversations() }
        }
    }

    /// The list counts as open past halfway.
    private var showDrawer: Bool { drawerPosition > 0.5 }

    private func closeDrawer() {
        setDrawer(open: false)
    }

    /// Open or close the chat list from ☰, the dimmed conversation or a list action.
    private func setDrawer(open: Bool) {
        settleDrawer(open: open, wasOpen: showDrawer)
    }

    /// Follow the finger: the drag's horizontal travel moves the position directly, with no animation.
    private func dragDrawer(by dx: CGFloat, width: CGFloat) {
        let start = dragStartPosition ?? drawerPosition
        dragStartPosition = start
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            drawerPosition = min(max(start + dx / max(width, 1), 0), 1)
        }
    }

    /// Release: settle to whichever side the position, carried a little further by the flick's
    /// velocity, is nearer.
    private func endDrawerDrag(velocity: CGFloat, width: CGFloat) {
        let wasOpen = (dragStartPosition ?? drawerPosition) > 0.5
        dragStartPosition = nil
        let projected = drawerPosition + velocity / max(width, 1) * 0.25
        settleDrawer(open: projected > 0.5, wasOpen: wasOpen)
    }

    /// The one animation: a spring to fully open or fully shut. The tap plays only on a change.
    private func settleDrawer(open: Bool, wasOpen: Bool) {
        if open != wasOpen { StrandHaptic.light.play() }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
            drawerPosition = open ? 1 : 0
        }
        if !open { drawerSearch = "" }
    }

    /// The chat list: search and New chat on top, every saved chat (newest first, the one on screen
    /// highlighted), and Settings at the bottom. Long-press a chat to delete it.
    private var chatDrawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NoopMetrics.space3) {
                HStack(spacing: NoopMetrics.space2) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(StrandPalette.textSecondary)
                    TextField("Search", text: $drawerSearch)
                        .textFieldStyle(.plain)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                .padding(.horizontal, NoopMetrics.space4)
                .frame(height: 48)
                .nativeLiquidGlassPanel(Capsule())
                Button {
                    coach.newConversation()
                    closeDrawer()   // plays the tap
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .frame(width: 48, height: 48)
                }
                .tapButtonStyle(.plain)
                .background(StrandPalette.surfaceInset, in: Circle())
                .contentShape(Circle())
                .accessibilityLabel("New chat")
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.top, NoopMetrics.space2)

            Text("Chats")
                .font(StrandFont.subhead.weight(.semibold))
                .foregroundStyle(StrandPalette.textSecondary)
                .padding(.horizontal, NoopMetrics.space5)
                .padding(.top, NoopMetrics.space6)
                .padding(.bottom, NoopMetrics.space2)

            // Delete is on a long-press only (the row's context menu), never a swipe: a swipe left here
            // is the drawer closing, and must not take a chat with it.
            List {
                ForEach(filteredConversations) { chat in
                    conversationRow(chat)
                        // No row insets: a long-press lifts the whole List cell, so the cell must
                        // BE the card, or the lifted preview shows a card inside a bigger slab.
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                if filteredConversations.isEmpty {
                    Text("No chats yet")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Rows dissolve under the header and above Settings instead of being cut off.
            .scrollEdgeFade(top: 20, bottom: 24, ignoresSafeArea: false)
            .padding(.horizontal, NoopMetrics.space2)

            Button {
                StrandHaptic.light.play()
                showSettings = true
            } label: {
                HStack(spacing: NoopMetrics.space3) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 20, weight: .regular))
                    Text("Settings")
                        .font(StrandFont.rounded(18, weight: .semibold))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(.horizontal, NoopMetrics.space5)
                .padding(.vertical, NoopMetrics.space4)
                .contentShape(Rectangle())
            }
            .tapButtonStyle(.plain)
        }
    }

    /// Saved chats, filtered by the drawer's search (title match, case- and diacritic-insensitive).
    private var filteredConversations: [CoachConversationSummary] {
        let q = drawerSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return coach.conversations }
        return coach.conversations.filter { conversationTitle($0).localizedStandardContains(q) }
    }

    /// A chat's title is its first question; a chat that holds only a brief is titled as one.
    private func conversationTitle(_ chat: CoachConversationSummary) -> String {
        chat.title.isEmpty ? String(localized: "Today's brief") : chat.title
    }

    private func conversationRow(_ chat: CoachConversationSummary) -> some View {
        let updated = Date(timeIntervalSince1970: TimeInterval(chat.updatedAt))
        let isCurrent = chat.id == coach.conversationId
        return Button {
            Task { await coach.openConversation(chat.id) }
            closeDrawer()   // plays the tap
        } label: {
            // A little smaller than body type so more chats fit, without crowding them.
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                Text(verbatim: conversationTitle(chat))
                    .font(StrandFont.rounded(16, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                // A chat whose reply is still streaming (the wearer moved away from it) says so.
                Text(chat.id == coach.replyingConversationId
                     ? String(localized: "Replying…")
                     : Date().timeIntervalSince(updated) < 60
                     ? String(localized: "Now")
                     : updated.formatted(.relative(presentation: .named)))
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, NoopMetrics.space3)
            .padding(.vertical, NoopMetrics.space3 - 2)
            // The open chat stays highlighted (a raised card with a hairline edge), not only while
            // pressed. The inset tone used before was too close to the drawer's backdrop to read.
            .background {
                if isCurrent {
                    RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous)
                        .fill(StrandPalette.cardFlat)
                        .overlay(RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous)
                            .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                }
            }
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        // The long-press preview takes the card's rounded shape instead of a square-cornered slab.
        // iOS only: macOS has no context-menu preview (a right-click menu lifts nothing).
        #if os(iOS)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous))
        #endif
        .contextMenu {
            Button(role: .destructive) {
                StrandHaptic.light.play()
                Task { await coach.deleteConversation(chat.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var chatColumn: some View {
        ScrollViewReader { proxy in
            Group {
                if coach.messages.isEmpty {
                    welcomeHero
                } else {
                    conversation(proxy)
                }
            }
            // The top bar and the dock FLOAT over the conversation (safe-area insets, not stacked rows),
            // so messages scroll underneath the glass instead of being cut off by solid bands.
            .fadingBar(edge: .top) {
                chatTopBar
                    .padding(.horizontal, NoopMetrics.space4)
                    .padding(.vertical, NoopMetrics.space2)
            }
            .fadingBar(edge: .bottom) {
                bottomDock
                    .background {
                        GeometryReader { g in
                            Color.clear.preference(key: CoachDockHeightKey.self, value: g.size.height)
                        }
                    }
            }
            // Scrolled up: a glass ↓ just above the dock. It lives OUTSIDE the scroll view, on the column,
            // so a tap on it goes straight to the button even while the conversation is still gliding
            // from a flick. (Hung off the scroll view, the first tap during that glide only stopped the
            // scroll, and the button needed a second tap once it had come to rest.)
            .overlay(alignment: .bottom) {
                ZStack {
                    if !atBottom && !coach.messages.isEmpty {
                        jumpToLatestButton(proxy)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
                .padding(.bottom, dockHeight + NoopMetrics.space2)
                .animation(.easeOut(duration: 0.2), value: atBottom)
            }
            .onPreferenceChange(CoachDockHeightKey.self) { dockHeight = $0 }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(chatBackdrop.ignoresSafeArea())
    }

    /// Errors, the chips or starter cards, and the composer, docked at the bottom over the conversation.
    private var bottomDock: some View {
        VStack(spacing: NoopMetrics.space3) {
            if let error = coach.errorText, !error.isEmpty {
                errorBanner(error)
                if coach.provider == .chatGPT && coach.chatGPTLimitHit {
                    Link(destination: URL(string: ChatGPTPlan.usageSettingsURL)!) {
                        Label("Open ChatGPT usage settings", systemImage: "arrow.up.right.square")
                            .font(StrandFont.subhead)
                    }
                    .foregroundStyle(StrandPalette.accent)
                }
            }
            if coach.provider != .chatGPT && (coach.keyRejected || showKeyEditor) { keyRepairPanel }
            // K7: follow-up chips after a reply; the action cards on a fresh conversation.
            if showFollowUpChips {
                followUpChips
                    .padding(.horizontal, -NoopMetrics.space4)
            } else if coach.messages.isEmpty {
                actionCards
                    // Let the card row run to the screen edges, like a carousel.
                    .padding(.horizontal, -NoopMetrics.space4)
            }
            composer
        }
        .padding(.horizontal, NoopMetrics.space4)
        .padding(.top, NoopMetrics.space2)
        #if os(iOS)
        // The tab bar floats over the bottom of the screen when Coach is a tab root; with the keyboard up
        // (or as the full-screen takeover) there is no bar to clear.
        .padding(.bottom, composerFocused || onClose != nil ? NoopMetrics.space2 : NoopMetrics.tabBarClearance)
        #else
        .padding(.bottom, NoopMetrics.space4)
        #endif
    }

    private func jumpToLatestButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            StrandHaptic.light.play()
            withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo("bottom", anchor: .bottom) }
        } label: {
            Image(systemName: "arrow.down")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: 44, height: 44)
        }
        .tapButtonStyle(.plain)
        .contentShape(Circle())
        .nativeLiquidGlassPanel(Circle())
        .accessibilityLabel("Jump to latest")
    }

    /// The same backdrop every liquid tab uses: the day-cycle sky (or the wearer's own background image)
    /// over the canvas, exactly as ScreenScaffold draws it behind the setup card.
    private var chatBackdrop: some View {
        ZStack(alignment: .top) {
            StrandPalette.surfaceBase
            liquidScaffoldSky()
        }
    }

    /// The chat list on the left (☰); on iOS a capsule on the right with New chat and, in the full-screen
    /// takeover, the X that closes it.
    private var chatTopBar: some View {
        HStack(spacing: NoopMetrics.space3) {
            Button {
                setDrawer(open: !showDrawer)
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .tapButtonStyle(.plain)
            .contentShape(Circle())
            .nativeLiquidGlassPanel(Circle())
            .accessibilityLabel("Chats")
            // No "Thinking" pill here: the conversation's own typing indicator already says so.
            Spacer(minLength: 0)
            // iOS only: macOS carries Clear conversation and Disconnect in the window toolbar (#2206).
            #if os(iOS)
            // Each button's tap area is the full 44 pt half of the capsule, not just its glyph: with the
            // glyph alone, a tap anywhere else on the glass (most of it) did nothing.
            HStack(spacing: 0) {
                Button {
                    // Straight to a new chat, no confirmation: the current one stays in the chat list.
                    StrandHaptic.light.play()
                    coach.newConversation()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .tapButtonStyle(.plain)
                .disabled(coach.messages.isEmpty)
                .accessibilityLabel("New chat")
                if let onClose {
                    Button {
                        StrandHaptic.light.play()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .tapButtonStyle(.plain)
                    .accessibilityLabel("Close")
                }
            }
            .foregroundStyle(StrandPalette.textPrimary)
            .padding(.horizontal, NoopMetrics.space1)
            .frame(height: 44)
            .nativeLiquidGlassPanel(Capsule())
            #endif
        }
    }

    /// The empty-conversation hero: today's date and one heading, centred on the app's own sky. The date
    /// is re-evaluated every minute so it rolls over at midnight on screen.
    private var welcomeHero: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: NoopMetrics.space2) {
                Spacer(minLength: NoopMetrics.space6)
                Text(context.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                Text("What's on your mind?")
                    .font(StrandFont.rounded(30, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .multilineTextAlignment(.center)
                Spacer(minLength: NoopMetrics.space6)
                privacyFootnote
                    .multilineTextAlignment(.center)
                    .padding(.bottom, NoopMetrics.space2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, NoopMetrics.space6)
        }
    }

    /// The conversation, full height; the top bar and dock float over it. A plain VStack rather than a
    /// lazy one: the transcript is capped (`maxStoredMessages`), and an eager stack lets the ↓ button
    /// animate all the way to the end instead of jumping to rows that have not been laid out yet.
    private func conversation(_ proxy: ScrollViewProxy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopMetrics.space6) {
                conversationDayChip
                ForEach(coach.messages) { message in
                    bubble(message).id(message.id)
                }
                if coach.sending {
                    typingIndicator.id("typing")
                }
                Color.clear.frame(height: 1).id("bottom")
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.vertical, NoopMetrics.space3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        #if os(iOS)
        // #697 parity: no sideways rubber-band on a vertical scroll (see ScreenScaffold).
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .trackScrolledToBottom($atBottom)
        .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        .onChangeCompat(of: coach.messages.count) { _ in
            withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
        // While a reply streams in: follow it if the wearer is at the end (never yank them back down if
        // they scrolled up to reread), and give one soft tick per burst of text.
        .onChangeCompat(of: coach.messages.last?.text.count ?? 0) { count in
            guard coach.sending else { return }
            if atBottom { proxy.scrollTo("bottom", anchor: .bottom) }
            streamTick(count: count)
        }
    }

    /// A tick for each burst of text as the reply actually arrives, never on a timer of its own: text is
    /// shown the moment it lands, and the haptic follows it (nothing ever waits on a haptic). Strength
    /// follows how much text the burst brought, so a fast stream thrums and a slow one taps; bursts closer
    /// than ~40 ms fold into the next tick, which then carries their text too.
    private func streamTick(count: Int) {
        if count < lastStreamCount { lastStreamCount = 0 }   // a new reply started
        let now = Date()
        guard now.timeIntervalSince(lastStreamTick) > 0.04 else { return }
        let added = count - lastStreamCount
        guard added > 0 else { return }
        lastStreamTick = now
        lastStreamCount = count
        #if os(iOS)
        StreamHaptics.tick(intensity: min(0.85, 0.3 + Double(added) / 60))
        #endif
    }

    // MARK: - Action cards

    /// One tappable card in the row above the composer: an icon tile, a title, a subtitle, and the
    /// question it sends.
    private struct CoachAction: Identifiable {
        let id: String
        let icon: String
        let tint: Color
        let title: Text
        let subtitle: Text
        let prompt: String
    }

    /// Four fixed starters, then today's contextual suggestions (`AICoachEngine.suggestions`) as cards.
    /// The prompts are English, like the rest of what the coach sends.
    private var actions: [CoachAction] {
        let fixed = [
            CoachAction(id: "readiness", icon: "bolt.heart.fill", tint: StrandPalette.chargeColor,
                        title: Text("Readiness check"), subtitle: Text("How ready you are today"),
                        prompt: "How ready am I to train today, and why?"),
            CoachAction(id: "sleep", icon: "moon.zzz.fill", tint: StrandPalette.restColor,
                        title: Text("Sleep review"), subtitle: Text("What last night tells you"),
                        prompt: "Review my last night's sleep and tell me one thing to change tonight."),
            CoachAction(id: "plan", icon: "figure.run", tint: StrandPalette.effortColor,
                        title: Text("Plan a workout"), subtitle: Text("Sized to today's charge"),
                        prompt: "Plan today's workout based on my charge and recent training load."),
            CoachAction(id: "drivers", icon: "chart.xyaxis.line", tint: StrandPalette.accent,
                        title: Text("What moves my charge"), subtitle: Text("Patterns in your own data"),
                        prompt: "Looking at my recent data, what seems to move my charge and rest the most?"),
        ]
        let contextual = suggestions.map {
            CoachAction(id: "s:" + $0, icon: "sparkles", tint: StrandPalette.accent,
                        title: Text(verbatim: $0), subtitle: Text("Suggested for today"), prompt: $0)
        }
        return fixed + contextual
    }

    private var actionCards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NoopMetrics.space3) {
                ForEach(actions) { action in
                    actionCard(action)
                }
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.vertical, NoopMetrics.spaceHalf)
        }
    }

    private func actionCard(_ action: CoachAction) -> some View {
        Button {
            send(action.prompt)
        } label: {
            HStack(spacing: NoopMetrics.space3) {
                // The symbol on its own, larger, with no tile behind it.
                Image(systemName: action.icon)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(action.tint)
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                    action.title
                        .font(StrandFont.rounded(16, weight: .semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(1)
                    action.subtitle
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.vertical, NoopMetrics.space3)
        }
        .tapButtonStyle(.plain)
        // Liquid Glass on iOS 26 (interactive, so it reacts to the touch); the panel surface elsewhere.
        .contentShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
        .nativeLiquidGlassPanel(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
        .disabled(coach.replyInFlight)
    }

    // MARK: - Composer

    /// A rounded pill: the question on top, then + (starters and settings) and a round send button. The
    /// model is chosen in Coach settings.
    private var composer: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            if let attachment = coach.pendingAttachment { attachmentChip(attachment) }
            TextField("Ask Coach anything", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1...6)
                .focused($composerFocused)
                .onSubmit { send(draft) }
                .padding(.horizontal, NoopMetrics.space1)
                .padding(.top, NoopMetrics.space1)
                .accessibilityLabel("Question")
            HStack(spacing: NoopMetrics.space2) {
                composerPlusMenu
                Spacer(minLength: 0)
                sendButton
            }
        }
        .padding(NoopMetrics.space3)
        // The input bar: one flat raised surface with a hairline edge, no glass.
        .background(StrandPalette.surfaceRaised,
                    in: RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous)
            .strokeBorder(StrandPalette.hairline, lineWidth: 1))
    }

    /// The starters again (once the cards have gone with the first message) and Coach settings.
    private var composerPlusMenu: some View {
        Menu {
            // Attach a file to the next question. Camera only where the device has one.
            #if os(iOS)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { showCamera = true } label: { Label("Camera", systemImage: "camera") }
            }
            #endif
            Button { showPhotoPicker = true } label: { Label("Photos", systemImage: "photo") }
            Button { showFileImporter = true } label: { Label("Files", systemImage: "paperclip") }
            Divider()
            Menu {
                ForEach(actions) { action in
                    Button {
                        send(action.prompt)
                    } label: {
                        Label { action.title } icon: { Image(systemName: action.icon) }
                    }
                }
            } label: {
                Label("Suggestions", systemImage: "sparkles")
            }
            Button {
                showSettings = true
            } label: {
                Label("Coach settings", systemImage: "slider.horizontal.3")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: 40, height: 40)
                .background(StrandPalette.surfaceInset, in: Circle())
                .contentShape(Circle())
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        #endif
        .accessibilityLabel("Attach or suggest")
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChangeCompat(of: photoItem) { item in
            guard let item else { return }
            photoItem = nil
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                attach(data.flatMap { CoachAttachment.image(from: $0, name: String(localized: "Photo")) })
            }
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.image, .pdf, .plainText, .commaSeparatedText, .json]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            attach((try? Data(contentsOf: url)).flatMap { CoachAttachment.file(from: $0, url: url) })
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showCamera) {
            CoachCameraPicker { data in
                attach(data.flatMap { CoachAttachment.image(from: $0, name: String(localized: "Photo")) })
            }
            .ignoresSafeArea()
        }
        #endif
    }

    /// Hold a picked file for the next question, or say why it cannot go.
    private func attach(_ attachment: CoachAttachment?) {
        guard let attachment else {
            coach.errorText = String(localized: "That file can't be attached. Coach takes images, PDFs and text files.")
            return
        }
        if let reason = coach.attachmentUnsupportedReason(attachment) {
            coach.errorText = reason
            return
        }
        coach.errorText = nil
        coach.pendingAttachment = attachment
        composerFocused = true
    }

    /// The file waiting to go with the next question, above the field: a thumbnail or a file icon, its
    /// name, and an X to remove it.
    private func attachmentChip(_ attachment: CoachAttachment) -> some View {
        HStack(spacing: NoopMetrics.space2) {
            attachmentThumbnail(attachment)
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.chipRadius, style: .continuous))
            Text(verbatim: attachment.name)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Button {
                StrandHaptic.light.play()
                coach.pendingAttachment = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .tapButtonStyle(.plain)
            .accessibilityLabel("Remove attachment")
        }
        .padding(NoopMetrics.space1)
        .padding(.trailing, NoopMetrics.space1)
        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: NoopMetrics.tileRadius, style: .continuous))
    }

    @ViewBuilder
    private func attachmentThumbnail(_ attachment: CoachAttachment) -> some View {
        if attachment.kind == .image, let data = Data(base64Encoded: attachment.payload),
           let image = PlatformImage(data: data) {
            Image(platformImage: image).resizable().scaledToFill()
        } else {
            Image(systemName: attachment.kind == .pdf ? "doc.richtext" : "doc.text")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(StrandPalette.surfaceRaised)
        }
    }

    /// Send. There is no Stop: a reply always runs to the end, in its own chat, wherever the wearer
    /// goes meanwhile. While a reply is on its way (here or in another chat) the next question waits
    /// for it, so Send shows a spinner here, or stays dimmed in another chat.
    private var sendButton: some View {
        let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let busy = coach.replyInFlight
        return Button {
            send(draft)
        } label: {
            Group {
                if coach.sending {
                    ProgressView().controlSize(.small).tint(StrandPalette.surfaceBase)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                }
            }
            .foregroundStyle(StrandPalette.surfaceBase)
            .frame(width: 44, height: 44)
            .background(StrandPalette.textPrimary, in: Circle())
            .contentShape(Circle())
        }
        .tapButtonStyle(.plain)
        .disabled(empty || busy)
        .opacity((empty || busy) && !coach.sending ? 0.45 : 1)
        .accessibilityLabel("Send")
    }

    private var privacyFootnote: some View {
        Group {
            switch coach.provider {
            case .custom:
                Text("Coach talks only to the server URL you set. Point it at a local model (Ollama, LM Studio, llama.cpp) to keep everything on your own machine. Nothing is sent until you ask.")
            case .chatGPT:
                Text("This is the only feature that leaves \(Platform.deviceNounPhrase). It sends a summary of your metrics to OpenAI on your ChatGPT plan, with store set to off. Nothing is sent until you ask.")
            default:
                Text("This is the only feature that leaves \(Platform.deviceNounPhrase). It sends a summary of your metrics to \(coach.provider.displayName) using your own key. Nothing is sent until you ask.")
            }
        }
        .font(StrandFont.footnote)
        .foregroundStyle(StrandPalette.textTertiary)
        .fixedSize(horizontal: false, vertical: true)
    }


    // MARK: - Sign in with ChatGPT

    /// The ChatGPT provider's half of the setup card: what it is, and the one button. No key field and
    /// no model picker here: the credential is the sign-in, and the models are whatever the signed-in
    /// account lists, which sign-in loads.
    private var chatGPTSignIn: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Text("Uses your ChatGPT Plus or Pro plan instead of an API key. You sign in on OpenAI's page; NOOP never sees your password. Coach requests count toward your plan's limits, and you can set NOOP's own limit in ChatGPT settings.")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NoopMetrics.space2_5) {
                NoopButton("Sign in with ChatGPT", systemImage: "person.crop.circle.badge.checkmark",
                           kind: .primary) {
                    Task { await coach.signInWithChatGPT() }
                }
                .disabled(coach.chatGPTSigningIn)
                if coach.chatGPTSigningIn {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            }
        }
    }

    // MARK: - Actions

    private func saveKey() {
        let trimmed = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coach.setKey(trimmed)
        keyDraft = ""
    }

    /// Commit the Custom (local) provider: save an optional key, then connect on the entered URL.
    private func connectCustom() {
        let trimmed = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            coach.setKey(trimmed)
            keyDraft = ""
        }
        coach.connectCustom()
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !coach.replyInFlight else { return }
        draft = ""
        composerFocused = false
        coach.ask(trimmed)
    }

    /// K14: a firmer landing when a reply finishes (the stream itself ticks softly, see `streamTick`).
    /// No-op on macOS.
    private func triggerReplyHaptic() {
        StrandHaptic.commit.play()
    }

    /// K8: Save a coach reply to the journal as a note, so it appears alongside other journal
    /// entries in Insights and can be reviewed later. Uses the existing journal API with a
    /// fixed question ("Coach advice") and the reply text in the notes field.
    private func saveAdvice(_ text: String) {
        let day = Repository.localDayKey(Date())
        Task {
            await repo.saveJournalAnswer(
                day: day,
                question: "Coach advice",
                answeredYes: true,
                notes: text
            )
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(StrandMotion.fade) {
            if coach.sending {
                proxy.scrollTo("typing", anchor: .bottom)
            } else if let last = coach.messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }
}

#if os(iOS)
/// One prepared generator for the streaming ticks, kept warm so a tick lands with the text rather than
/// after a fresh generator spins up.
private enum StreamHaptics {
    private static let generator: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .medium)
        g.prepare()
        return g
    }()

    static func tick(intensity: Double) {
        generator.impactOccurred(intensity: CGFloat(intensity))
        generator.prepare()
    }
}
#endif

private extension View {
    /// A bar floating over the conversation (the top bar, the dock), with the messages blurring and
    /// fading out as they scroll beneath it instead of running sharp under the buttons. iOS 26: a
    /// safe-area BAR, which gives the scroll view the system's own soft edge effect. Elsewhere: a plain
    /// inset over a material that fades from the screen edge to just past the bar.
    @ViewBuilder
    func fadingBar<Bar: View>(edge: VerticalEdge, @ViewBuilder _ bar: () -> Bar) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            // The system's soft edge alone is too faint to read as a fade on the sky backdrop, so the
            // same explicit fade as everywhere else sits behind the bar as well.
            self.safeAreaBar(edge: edge, spacing: 0) { bar().background { EdgeFade(edge: edge) } }
                .scrollEdgeEffectStyle(.soft, for: edge == .top ? .top : .bottom)
        } else {
            self.safeAreaInset(edge: edge, spacing: 0) { bar().background { EdgeFade(edge: edge) } }
        }
        #else
        self.safeAreaInset(edge: edge, spacing: 0) { bar().background { EdgeFade(edge: edge) } }
        #endif
    }

    /// Keeps `atBottom` true while the end of the scroll content is on screen, from the scroll view's own
    /// geometry. iOS 18
    /// and macOS 15 only; on older systems the flag stays true and the ↓ button simply never shows.
    @ViewBuilder
    func trackScrolledToBottom(_ atBottom: Binding<Bool>) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            // The visible rect (which reaches under the floating dock) against the content's end: a
            // little lenient by the dock's height, but it holds whatever the insets report, where the
            // offset-and-insets sum left the ↓ showing at the very bottom.
            self.onScrollGeometryChange(for: Bool.self) { g in
                g.visibleRect.maxY >= g.contentSize.height - 24
            } action: { _, isAtBottom in
                atBottom.wrappedValue = isAtBottom
            }
        } else {
            self
        }
    }
}

#if os(iOS)
/// The system camera for the + menu's Camera: hands back the photo as JPEG data, or nil if cancelled.
private struct CoachCameraPicker: UIViewControllerRepresentable {
    let onFinish: (Data?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CoachCameraPicker
        init(_ parent: CoachCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            parent.onFinish(image?.jpegData(compressionQuality: 0.9))
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif

/// The fade behind a floating bar: messages scrolling under it blur and darken towards the screen
/// edge, so text never runs sharp under the buttons (the look of a progressive blur). A material that
/// is solid at the edge and fades out a little past the bar, plus a wash of the canvas colour over it.
private struct EdgeFade: View {
    let edge: VerticalEdge

    var body: some View {
        let top = edge == .top
        let fade = LinearGradient(stops: [.init(color: .black, location: 0),
                                          .init(color: .black, location: 0.45),
                                          .init(color: .clear, location: 1)],
                                  startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
        ZStack {
            Rectangle().fill(.regularMaterial)
            Rectangle().fill(StrandPalette.surfaceBase.opacity(0.55))
        }
            .mask(fade)
            .padding(top ? .bottom : .top, -NoopMetrics.space6 * 2)
            .ignoresSafeArea(edges: top ? .top : .bottom)
            .allowsHitTesting(false)
    }
}

/// Reports the Coach dock's height up to the chat column (see the ↓ button).
private struct CoachDockHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private extension View {
    /// The chat list's pan: horizontal travel while dragging, horizontal velocity on release.
    @ViewBuilder
    func drawerPan(onChanged: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat) -> Void) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            self.gesture(CoachDrawerPanGesture(onChanged: onChanged, onEnded: onEnded))
        } else {
            self.gesture(CoachDrawerDrag.gesture(onChanged: onChanged, onEnded: onEnded))
        }
        #else
        self.gesture(CoachDrawerDrag.gesture(onChanged: onChanged, onEnded: onEnded))
        #endif
    }
}

/// The SwiftUI drag used before iOS 18 and on the Mac: horizontal moves only.
private enum CoachDrawerDrag {
    static func gesture(onChanged: @escaping (CGFloat) -> Void,
                        onEnded: @escaping (CGFloat) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                onChanged(v.translation.width)
            }
            .onEnded { v in
                onEnded((v.predictedEndTranslation.width - v.translation.width) * 4)
            }
    }
}

#if os(iOS)
/// A standard `UIPanGestureRecognizer`, attached through SwiftUI's own bridge for UIKit recognizers.
/// Its one rule: it begins only when the move is more horizontal than vertical, so a vertical scroll
/// is never taken from the conversation. Once it begins, UIKit cancels the touch underneath, so a
/// swipe never also presses a button; a tap never begins it.
@available(iOS 18.0, *)
private struct CoachDrawerPanGesture: UIGestureRecognizerRepresentable {
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed:
            onChanged(pan.translation(in: pan.view).x)
        case .ended:
            onEnded(pan.velocity(in: pan.view).x)
        case .cancelled, .failed:
            onEnded(0)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
    }
}
#endif
