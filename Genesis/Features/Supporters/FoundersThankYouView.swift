import SwiftUI

/// The Founders' Thank You list: the names Founders chose to show (none
/// unless they did), earliest Founders first.
struct FoundersThankYouView: View {
    @Environment(SupporterService.self) private var supporters
    @Environment(\.palette) private var palette
    @State private var names: [FounderName]?
    @State private var failed = false

    var body: some View {
        List {
            ThemedRows {
                Section {
                    if let names, !names.isEmpty {
                        ForEach(names) { founder in
                            HStack(spacing: 10) {
                                SupporterSeal(level: .founder, size: 22)
                                    .accessibilityHidden(true)
                                Text(verbatim: founder.name)
                                Spacer()
                                if let since = founder.since {
                                    Text(since.formatted(.dateTime.month(.abbreviated).year()))
                                        .font(.footnote)
                                        .foregroundStyle(palette.secondaryText)
                                }
                            }
                        }
                    } else if names != nil {
                        Text("The first names will appear here soon.")
                            .foregroundStyle(palette.secondaryText)
                    } else if failed {
                        Text("The list couldn't be loaded. Please try again later.")
                            .foregroundStyle(palette.secondaryText)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                } footer: {
                    Text("With gratitude to the Founders who helped Versely grow. Founders choose whether their name is shown.")
                }
                .listRowBackground(palette.surface)
            }
        }
        .themedScreen()
        .foregroundStyle(palette.text)
        .navigationTitle("Founders' Thank You")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let list = await supporters.thankYouList() {
                names = list
            } else {
                failed = true
            }
        }
    }
}
