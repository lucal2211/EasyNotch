import SwiftUI

// MARK: - Agents

struct AgentsView: View {
    @EnvironmentObject var agents: AgentService
    @EnvironmentObject var usage: UsageService
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var actions: NotchActions

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            sessions
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            usagePanel
                .frame(width: 200)
                .frame(maxHeight: .infinity)
        }
        .onAppear { usage.refresh() }
    }

    private var sessions: some View {
        VStack(alignment: .leading, spacing: 6) {
            if agents.sessions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 24))
                    Text(L("No active agent sessions")).font(.system(size: 12, weight: .medium))
                    if agents.installed.values.contains(true) {
                        Text(L("Start Claude Code or Codex and they show up here."))
                            .font(.system(size: 11)).foregroundStyle(Color.notchTertiary)
                    } else {
                        Button(L("Connect Claude Code / Codex…")) { actions.openSettings() }
                            .controlSize(.small)
                    }
                }
                .foregroundStyle(Color.notchSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(agents.sessions) { session in
                            SessionRow(session: session)
                        }
                    }
                    .padding(6)
                }
            }
        }
        .notchCard(settings.panelStyle)
    }

    private var usagePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Usage")).font(.system(size: 13, weight: .semibold))

            VStack(alignment: .leading, spacing: 4) {
                agentLabel(.claude)
                if let claude = usage.claude {
                    usageLine(L("5h window"), tokens(claude.tokens5h))
                    usageLine(L("7 days"), tokens(claude.tokens7d))
                } else {
                    Text(L("No data")).font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                agentLabel(.codex)
                if let codex = usage.codex {
                    if let primary = codex.primary { limitLine(L("5h limit"), primary) }
                    if let secondary = codex.secondary { limitLine(L("Weekly limit"), secondary) }
                } else {
                    Text(L("No data")).font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .notchCard(settings.panelStyle)
    }

    private func agentLabel(_ kind: AgentKind) -> some View {
        HStack(spacing: 5) {
            Circle().fill(Color(nsColor: kind.color)).frame(width: 7, height: 7)
            Text(kind.title).font(.system(size: 11, weight: .semibold))
        }
    }

    private func usageLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.system(size: 11))
        .foregroundStyle(Color.notchSecondary)
    }

    private func limitLine(_ title: String, _ limit: UsageService.Limit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(limit.usedPercent.rounded())) %").monospacedDigit()
            }
            .font(.system(size: 11))
            .foregroundStyle(Color.notchSecondary)
            LevelBar(value: limit.usedPercent / 100,
                     tint: limit.usedPercent > 85 ? .red : limit.usedPercent > 60 ? .orange : .green)
            if let reset = limit.resetsAt, reset > Date() {
                Text(LF("Resets %@", reset.formatted(.relative(presentation: .named))))
                    .font(.system(size: 9)).foregroundStyle(Color.notchTertiary)
            }
        }
    }

    private func tokens(_ value: Int) -> String {
        value >= 1_000_000 ? String(format: "%.1fM", Double(value) / 1_000_000)
            : value >= 1_000 ? String(format: "%.0fk", Double(value) / 1_000) : "\(value)"
    }
}

struct SessionRow: View {
    let session: AgentSession
    @EnvironmentObject var agents: AgentService

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color(nsColor: session.kind.color).opacity(0.25))
                if session.status == .working {
                    ProgressView().controlSize(.mini).tint(.white)
                } else {
                    Image(systemName: icon).font(.system(size: 11, weight: .bold))
                        .foregroundStyle(session.status.color)
                }
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(session.project.isEmpty ? session.kind.title : session.project)
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(session.status.shortTitle)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(session.status.color.opacity(0.25)))
                        .foregroundStyle(session.status.color)
                }
                Text(session.detail).font(.system(size: 10)).foregroundStyle(Color.notchSecondary).lineLimit(1)
            }
            Spacer()
            if session.approval != nil {
                HStack(spacing: 4) {
                    Button { agents.decide(session, "allow") } label: { Image(systemName: "checkmark") }
                        .buttonStyle(.glassProminent).tint(.green).help(L("Allow"))
                    Button { agents.decide(session, "deny") } label: { Image(systemName: "xmark") }
                        .buttonStyle(.glass).help(L("Deny"))
                }
                .controlSize(.small)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(elapsed(at: context.date)).font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Color.notchTertiary)
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
        .contentShape(Rectangle())
        .onTapGesture { agents.focus(session) }
        .contextMenu {
            Button(L("Open Terminal")) { agents.focus(session) }
            Button(L("Dismiss")) { agents.dismiss(session) }
        }
    }

    private var icon: String {
        switch session.status {
        case .waiting: return "hand.raised.fill"
        case .done: return "checkmark"
        case .failed: return "exclamationmark"
        default: return "sparkles"
        }
    }

    private func elapsed(at date: Date) -> String {
        let end = session.status == .working ? date : session.updated
        let seconds = Int(end.timeIntervalSince(session.started))
        return seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

// MARK: - Chat

struct ChatView: View {
    @EnvironmentObject var chat: ChatService
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var actions: NotchActions
    @State private var input = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        if chat.messages.isEmpty {
                            Text(chat.hasAPIKey ? L("Ask Claude anything.") : L("Add your Anthropic API key in Settings → AI."))
                                .font(.system(size: 12)).foregroundStyle(Color.notchSecondary)
                                .frame(maxWidth: .infinity, minHeight: 80)
                        }
                        ForEach(chat.messages) { message in
                            bubble(message).id(message.id)
                        }
                        if let error = chat.errorMessage {
                            Text(error).font(.system(size: 11)).foregroundStyle(.red)
                        }
                    }
                    .padding(10)
                }
                .onChange(of: chat.messages.last?.text) {
                    if let last = chat.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .frame(maxHeight: .infinity)
            .notchCard(settings.panelStyle)

            HStack(spacing: 8) {
                TextField(L("Message Claude…"), text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($focused)
                    .onSubmit(send)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .notchCard(settings.panelStyle, radius: 18)
                    .onTapGesture { activateInput() }

                if chat.isStreaming {
                    Button { chat.stop() } label: { Image(systemName: "stop.fill") }
                        .notchIconButton(settings.panelStyle)
                } else {
                    Button(action: send) { Image(systemName: "arrow.up") .fontWeight(.bold) }
                        .notchIconButton(settings.panelStyle)
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !chat.messages.isEmpty {
                    Button { chat.clear() } label: { Image(systemName: "trash") }
                        .notchIconButton(settings.panelStyle)
                        .help(L("New chat"))
                }
            }
        }
        .onAppear { activateInput() }
    }

    private func activateInput() {
        viewModel.isPinned = true
        actions.makeKey()
        focused = true
    }

    private func send() {
        chat.send(input)
        input = ""
    }

    private func bubble(_ message: ChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 60) }
            Text(message.text.isEmpty ? "…" : message.text)
                .font(.system(size: 12))
                .textSelection(.enabled)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(message.role == .user ? Color.accentColor.opacity(0.7) : Color.white.opacity(0.1)))
            if message.role == .assistant { Spacer(minLength: 60) }
        }
    }
}

// MARK: - Notification card (live activity)

struct NotificationCardView: View {
    let notification: BannerNotification
    @EnvironmentObject var notifications: NotificationMirror
    @EnvironmentObject var viewModel: NotchViewModel
    @EnvironmentObject var actions: NotchActions
    @State private var replying = false
    @State private var reply = ""
    @State private var result: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if let icon = notification.appIcon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "bell.badge.fill").font(.system(size: 18))
                }
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(notification.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer()
                    if !notification.appName.isEmpty {
                        Text(notification.appName).font(.system(size: 10)).foregroundStyle(Color.notchTertiary)
                    }
                }
                if replying {
                    HStack(spacing: 6) {
                        TextField(L("Reply…"), text: $reply)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .focused($focused)
                            .onSubmit(sendReply)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                        Button(action: sendReply) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)) }
                            .buttonStyle(.plain)
                    }
                } else if let result {
                    Text(result).font(.system(size: 11)).foregroundStyle(Color.notchSecondary)
                } else {
                    Text(notification.body).font(.system(size: 12)).foregroundStyle(Color.notchSecondary).lineLimit(2)
                }
            }

            if result == nil && !replying {
                VStack(spacing: 4) {
                    if notification.isCall {
                        HStack(spacing: 6) {
                            ForEach(notification.actions, id: \.self) { action in
                                let title = BannerNotification.title(of: action)
                                let accept = ["accept", "annehmen", "answer"].contains { title.lowercased().contains($0) }
                                Button { run(action) } label: {
                                    Image(systemName: accept ? "phone.fill" : "phone.down.fill")
                                        .frame(width: 26, height: 26)
                                }
                                .buttonStyle(.glassProminent)
                                .buttonBorderShape(.circle)
                                .tint(accept ? .green : .red)
                                .help(title)
                            }
                        }
                    } else {
                        if notification.canReply {
                            Button(L("Reply")) { startReply() }
                                .controlSize(.small)
                                .buttonStyle(.glass)
                        }
                        ForEach(notification.actions, id: \.self) { action in
                            Button(BannerNotification.title(of: action)) { run(action) }
                                .controlSize(.small)
                                .buttonStyle(.glass)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            if !replying {
                notifications.open(notification)
                viewModel.clearActivity()
            }
        }
        .onHover { hovering in viewModel.holdActivity(hovering || replying) }
    }

    private func run(_ action: String) {
        if notifications.perform(action, on: notification) {
            viewModel.clearActivity()
        } else {
            result = L("Couldn't reply here – the banner is gone. Click to open the app.")
        }
    }

    private func startReply() {
        replying = true
        viewModel.holdActivity(true)
        viewModel.isPinned = true
        actions.makeKey()
        focused = true
    }

    private func sendReply() {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        replying = false
        notifications.reply(to: notification, text: text) { ok in
            result = ok ? LF("Handed to %@", notification.appName.isEmpty ? L("the app") : notification.appName)
                        : L("Couldn't reply here – the banner is gone. Click to open the app.")
            viewModel.isPinned = false
            viewModel.holdActivity(false)
        }
    }
}
