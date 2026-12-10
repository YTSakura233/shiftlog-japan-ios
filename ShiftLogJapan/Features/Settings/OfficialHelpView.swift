import SwiftUI

struct OfficialHelpView: View {
    @Environment(\.locale) private var locale
    @Environment(\.appRegion) private var region

    private struct Resource {
        let title: String
        let summary: String
        let language: String
        let symbol: String
        let checkedAt: String
    }

    private var resources: [Resource] {
        switch region {
        case .japan:
            [
                Resource(title: "help.immigration", summary: "help.immigration.summary", language: "help.language.japanese", symbol: "person.text.rectangle", checkedAt: "2026-07-14"),
                Resource(title: "help.foreignLabor", summary: "help.foreignLabor.summary", language: "help.language.multilingual", symbol: "doc.text", checkedAt: "2026-07-14"),
                Resource(title: "help.foreignConsultation", summary: "help.foreignConsultation.summary", language: "help.language.multilingual", symbol: "person.2.wave.2", checkedAt: "2026-07-14"),
                Resource(title: "help.generalConsultation", summary: "help.generalConsultation.summary", language: "help.language.japanese", symbol: "bubble.left.and.text.bubble.right", checkedAt: "2026-07-14"),
                Resource(title: "help.minimumWage", summary: "help.minimumWage.summary", language: "help.language.japanese", symbol: "yensign.circle", checkedAt: "2026-07-14"),
                Resource(title: "help.tax", summary: "help.tax.summary", language: "help.language.japanese", symbol: "building.columns", checkedAt: "2026-07-14")
            ]
        case .chinaMainland:
            [
                Resource(title: "help.cn.labour", summary: "help.cn.labour.summary", language: "help.language.chinese", symbol: "phone.bubble", checkedAt: "2026-12-04"),
                Resource(title: "help.cn.arbitration", summary: "help.cn.arbitration.summary", language: "help.language.chinese", symbol: "scale.3d", checkedAt: "2026-12-04"),
                Resource(title: "help.cn.partTime", summary: "help.cn.partTime.summary", language: "help.language.chinese", symbol: "clock.badge.checkmark", checkedAt: "2026-12-04"),
                Resource(title: "help.cn.minimumWage", summary: "help.cn.minimumWage.summary", language: "help.language.chinese", symbol: "yensign.circle", checkedAt: "2026-12-04"),
                Resource(title: "help.cn.tax", summary: "help.cn.tax.summary", language: "help.language.chinese", symbol: "building.columns", checkedAt: "2026-12-04"),
                Resource(title: "help.cn.international", summary: "help.cn.international.summary", language: "help.language.multilingual", symbol: "person.text.rectangle", checkedAt: "2026-12-04")
            ]
        case .korea:
            [
                Resource(title: "help.kr.labour", summary: "help.kr.labour.summary", language: "help.language.multilingual", symbol: "phone.bubble", checkedAt: "2026-12-06"),
                Resource(title: "help.kr.wageClaim", summary: "help.kr.wageClaim.summary", language: "help.language.korean", symbol: "scale.3d", checkedAt: "2026-12-06"),
                Resource(title: "help.kr.minimumWage", summary: "help.kr.minimumWage.summary", language: "help.language.korean", symbol: "wonsign.circle", checkedAt: "2026-12-06"),
                Resource(title: "help.kr.contract", summary: "help.kr.contract.summary", language: "help.language.korean", symbol: "doc.text", checkedAt: "2026-12-06"),
                Resource(title: "help.kr.tax", summary: "help.kr.tax.summary", language: "help.language.korean", symbol: "building.columns", checkedAt: "2026-12-06"),
                Resource(title: "help.kr.international", summary: "help.kr.international.summary", language: "help.language.multilingual", symbol: "person.text.rectangle", checkedAt: "2026-12-06")
            ]
        }
    }

    /// Payslip words as they are printed in the region; each has an explanation in the app language.
    private var glossary: [String] {
        switch region {
        case .japan:
            ["支給額", "基本給", "深夜手当", "時間外手当", "通勤手当", "控除", "源泉所得税", "住民税", "雇用保険", "健康保険", "厚生年金", "差引支給額"]
        case .chinaMainland:
            ["应发工资", "基本工资", "加班费", "交通补贴", "代扣代缴", "个人所得税", "养老保险", "医疗保险", "失业保险", "住房公积金", "实发工资"]
        case .korea:
            ["지급합계", "기본급", "주휴수당", "연장근로수당", "야간근로수당", "공제", "소득세", "지방소득세", "국민연금", "건강보험", "고용보험", "실지급액"]
        }
    }

    var body: some View {
        GlassList {
            Section("help.official") {
                ForEach(resources, id: \.title) { resource in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(LocalizedStringKey(resource.summary))
                            Text(String(
                                format: AppLocalization.string("help.sourceMeta", defaultValue: "Language: %@ · Last checked: %@", locale: locale),
                                AppLocalization.string(resource.language, defaultValue: resource.language, locale: locale),
                                resource.checkedAt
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
