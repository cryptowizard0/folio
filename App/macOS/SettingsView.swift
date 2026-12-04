import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Form {
            LabeledContent("Vault") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.vaultURL?.path(percentEncoded: false) ?? "未选择")
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Button("更换 Vault…") { store.chooseVault() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize()
    }
}
