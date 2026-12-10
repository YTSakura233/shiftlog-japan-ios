import SwiftUI

/// Shown instead of the app when the local SwiftData store can't be opened (for example the
/// device is out of storage). The store file is left untouched; the person can retry or write to us.
struct DataStoreErrorView: View {
    let details: String
    let retry: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 52))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text("store.error.title")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("store.error.body")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button(action: retry) {
                    Text("store.error.retry").frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true)
                .controlSize(.large)
                .accessibilityIdentifier("store.error.retry")

                Link(destination: AppConfiguration.supportMailURL) {
                    Label("store.error.contact", systemImage: "envelope")
                }
                .accessibilityIdentifier("store.error.contact")

                VStack(alignment: .leading, spacing: 6) {
                    Text("store.error.details")
                        .font(.footnote.bold())
                        .foregroundStyle(.secondary)
                    Text(details)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard()
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .appBackdrop()
        .accessibilityIdentifier("store.error")
    }
}
