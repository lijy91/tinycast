import SwiftUI

struct SectionHeader: View, Equatable {
    @Environment(\.metrics) private var metrics
    let title: String
    /// The first header hugs the top; later ones get spacing above, reading as below.
    let isFirst: Bool
    let configure: (() -> Void)?
    let configureHelp: String
    private let hasConfigure: Bool

    init(
        title: String, isFirst: Bool = false, configure: (() -> Void)? = nil,
        configureHelp: String = String(localized: "Configure…")
    ) {
        self.title = title
        self.isFirst = isFirst
        self.configure = configure
        self.configureHelp = configureHelp
        self.hasConfigure = configure != nil
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        !lhs.hasConfigure && !rhs.hasConfigure
            && lhs.title == rhs.title && lhs.isFirst == rhs.isFirst
            && lhs.configureHelp == rhs.configureHelp
    }

    var body: some View {
        HStack(spacing: metrics.spacing.sm) {
            Text(title)
                .lineLimit(1)
            if let configure {
                Button(action: configure) {
                    Image(systemName: "gearshape")
                        .imageScale(.small)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(configureHelp)
            }
            Spacer(minLength: 0)
        }
        .font(metrics.typography.sectionHeader)
        .foregroundStyle(.secondary)
        .padding(.horizontal, metrics.spacing.md)
        .padding(.top, isFirst ? metrics.spacing.xs : metrics.spacing.sectionSpacing)
        .padding(.bottom, metrics.spacing.sectionHeaderBottom)
    }
}
