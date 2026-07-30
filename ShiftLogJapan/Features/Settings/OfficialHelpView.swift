import SwiftUI

struct OfficialHelpView: View {
    @Environment(\.locale) private var locale
    private let resources: [(title: String, summary: String, language: String, symbol: String)] = [
        ("help.immigration", "help.immigration.summary", "help.language.japanese", "person.text.rectangle"),
        ("help.foreignLabor", "help.foreignLabor.summary", "help.language.multilingual", "doc.text"),
        ("help.foreignConsultation", "help.foreignConsultation.summary", "help.language.multilingual", "person.2.wave.2"),
        ("help.generalConsultation", "help.generalConsultation.summary", "help.language.japanese", "bubble.left.and.text.bubble.right"),
        ("help.minimumWage", "help.minimumWage.summary", "help.language.japanese", "yensign.circle"),
        ("help.tax", "help.tax.summary", "help.language.japanese", "building.columns")
    ]
    private let glossary = ["支給額", "基本給", "深夜手当", "時間外手当", "通勤手当", "控除", "源泉所得税", "住民税", "雇用保険", "健康保険", "厚生年金", "差引支給額"]

    var body: some View {
        List {
            Section("help.official") {
                ForEach(resources, id: \.title) { resource in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(LocalizedStringKey(resource.summary))
                            Text(String(
                                format: AppLocalization.string("help.sourceMeta", defaultValue: "Language: %@ · Last checked: %@", locale: locale),
                                AppLocalization.string(resource.language, defaultValue: resource.language, locale: locale),
                                "2026-07-14"
                            ))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } label: {
                        Label(LocalizedStringKey(resource.title), systemImage: resource.symbol)
                    }
                }
                Text("help.offlineDisclaimer").font(.caption).foregroundStyle(.secondary)
            }
            Section("help.glossary") {
                ForEach(glossary, id: \.self) { term in
                    DisclosureGroup(term) {
                        Text(AppLocalization.string("glossary.\(term)", defaultValue: term, locale: locale))
                    }
                }
            }
        }
        .navigationTitle("help.title")
    }
}
