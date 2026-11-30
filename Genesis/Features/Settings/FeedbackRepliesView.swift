import SwiftUI

/// Settings › Your Feedback (and Home's card, and the push): everything the
/// person sent, one ticket each with the conversation folded inside, Open or
/// Resolved (VRS-25 tickets).
struct FeedbackRepliesView: View {
    @Environment(FeedbackReplies.self) private var feedbackReplies
    @Environment(\.palette) private var palette
    @State private var filter: FeedbackTicketFilter = .open
    @State private var deleting: FeedbackTicket?
    @State private var problem: String?

    var body: some View {
        List {
            ThemedRows {
                Section {
                    FeedbackFilterPicker(filter: $filter)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                ticketsSection
            }
        }
        .themedScreen()
        .navigationTitle("Your Feedback")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await feedbackReplies.refresh(force: true) }
        .task {
            showWhereNew()
            await feedbackReplies.refresh(force: true)
        }
        .confirmationDialog("Delete this feedback?", isPresented: deletingBinding, titleVisibility: .visible, presenting: deleting) { ticket in
            Button("Delete", role: .destructive) { delete(ticket) }
        } message: { _ in
            Text("Your message and every reply in it are deleted for good, for you and the Versely team.")
        }
        .alert("Something went wrong", isPresented: problemBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    @ViewBuilder
    private var ticketsSection: some View {
        let shown = feedbackReplies.shown(in: filter)
        if shown.isEmpty {
            Section {
                FeedbackEmptyState(filter: filter)
            }
            .listRowBackground(palette.surface)
        } else {
            Section {
                ForEach(shown) { ticket in
                    ticketLink(ticket)
                }
            }
            .listRowBackground(palette.surface)
        }
    }

    private func ticketLink(_ ticket: FeedbackTicket) -> some View {
        NavigationLink {
            FeedbackTicketView(ticketID: ticket.id)
        } label: {
            FeedbackTicketRow(ticket: ticket, unseen: feedbackReplies.unseen(in: ticket))
        }
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = ticket }
        }
        .swipeActions(edge: .leading) {
            resolveButton(ticket)
        }
        .accessibilityIdentifier("feedbackReplies.ticket")
    }

    @ViewBuilder
    private func resolveButton(_ ticket: FeedbackTicket) -> some View {
        if ticket.status.isResolved {
            Button("Reopen", systemImage: "arrow.uturn.backward") {
                Task { await perform { try await feedbackReplies.setResolved(ticket, false) } }
            }
            .tint(palette.accent)
        } else {
            Button("Mark Resolved", systemImage: "checkmark") {
                Task { await perform { try await feedbackReplies.setResolved(ticket, true) } }
            }
            .tint(palette.accent)
        }
    }

    /// Opened for a new reply on a resolved ticket (the team can answer and
    /// resolve at once): start on Resolved, where it is.
    private func showWhereNew() {
        let newInOpen = feedbackReplies.shown(in: .open).contains { feedbackReplies.unseen(in: $0) > 0 }
        let newInResolved = feedbackReplies.shown(in: .resolved).contains { feedbackReplies.unseen(in: $0) > 0 }
        if !newInOpen && newInResolved { filter = .resolved }
    }

    private func delete(_ ticket: FeedbackTicket) {
        Task { await perform { try await feedbackReplies.delete(ticket) } }
    }

    private func perform(_ change: () async throws -> Void) async {
        do {
            try await change()
        } catch {
            problem = error.localizedDescription
        }
    }

    private var deletingBinding: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }

    private var problemBinding: Binding<Bool> {
        Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    }
}

/// Open | Resolved, with how many are in each.
private struct FeedbackFilterPicker: View {
    @Binding var filter: FeedbackTicketFilter
    @Environment(FeedbackReplies.self) private var feedbackReplies

    var body: some View {
        Picker("Show", selection: $filter) {
            Text("Open (\(feedbackReplies.shown(in: .open).count))").tag(FeedbackTicketFilter.open)
            Text("Resolved (\(feedbackReplies.shown(in: .resolved).count))").tag(FeedbackTicketFilter.resolved)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("feedbackReplies.filter")
    }
}

private struct FeedbackEmptyState: View {
    let filter: FeedbackTicketFilter

    var body: some View {
        Group {
            switch filter {
            case .open:
                QuietEmptyState(
                    systemImage: "envelope.open",
                    title: String(localized: "Nothing open"),
                    message: String(localized: "Feedback you send from Send Feedback shows here, with the Versely team's replies.")
                )
            case .resolved:
                QuietEmptyState(
                    systemImage: "checkmark.circle",
                    title: String(localized: "Nothing resolved yet"),
                    message: String(localized: "Feedback you or the Versely team mark resolved moves here. You can reopen it any time.")
                )
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// One ticket in the list: what it's about, where it stands, what's new.
private struct FeedbackTicketRow: View {
    let ticket: FeedbackTicket
    let unseen: Int
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ticket.kind.systemImage)
                .font(.body)
                .foregroundStyle(palette.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 5) {
                header
                Text(ticket.message)
                    .font(.subheadline)
                    .foregroundStyle(palette.text)
                    .lineLimit(2)
                footer
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack(spacing: 6) {
            FeedbackStatusChip(status: ticket.status)
            if unseen > 0 {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(Text("New reply"))
            }
            Spacer(minLength: 0)
            Text(ticket.lastActivity.formatted(date: .abbreviated, time: .omitted))
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
        }
    }

    @ViewBuilder
    private var footer: some View {
        let count = ticket.messages.count
        if count > 0 {
            Text("Replies: \(count)")
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
        }
    }
}

/// Where a ticket stands, as a small capsule.
struct FeedbackStatusChip: View {
    let status: FeedbackTicketStatus
    @Environment(\.palette) private var palette

    var body: some View {
        Label(status.title, systemImage: status.systemImage)
            .font(.caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
            .foregroundStyle(tint)
    }

    private var tint: Color {
        switch status {
        case .waiting: palette.accent
        case .resolved: palette.secondaryText
        case .open, .inProgress: palette.text
        }
    }
}

/// Home: "The Versely team replied to you", while a reply is unread.
struct FeedbackReplyCard: View {
    @Environment(FeedbackReplies.self) private var feedbackReplies
    @Environment(AppRouter.self) private var router
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            router.open(.feedbackReplies)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "envelope.badge")
                    .font(.title2)
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("The Versely team replied")
                        .font(.headline)
                        .foregroundStyle(palette.text)
                    Text("Thank you for your feedback. Tap to read our reply.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Text(feedbackReplies.unseenCount, format: .number)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(palette.background)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(palette.accent, in: Capsule())
                    .accessibilityHidden(true)
                Image(systemName: "chevron.right")
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(18)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.feedbackReplies")
    }
}
