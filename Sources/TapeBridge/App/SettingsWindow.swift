import SwiftUI

/// Settings about the app itself. Everything about a recording is beside the picture, where it can be seen.
struct SettingsWindow: View {
    @ObservedObject var appearance: AppearanceSetting
    @ObservedObject var updates: UpdateChecker

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance.choice) { ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            Text("Automatic follows your Mac.").font(.callout).foregroundStyle(.secondary)
            if updates.isPossible {
                Divider().padding(.vertical, 6)
                Toggle("Look for a new version once a day", isOn: $updates.isAutomatic)
                Text("Asks GitHub for the newest version number. Nothing about you or your tapes is sent, and nothing is installed by itself.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Check Now") { updates.check() }.disabled(updates.state == .checking)
                    status
                }
            }
        }
        .padding(24).frame(width: 440).tint(.tape)
    }

    @ViewBuilder private var status: some View {
        switch updates.state {
        case .unknown: Text("You have \(updates.current).").foregroundStyle(.secondary)
        case .checking: ProgressView().controlSize(.small)
        case .upToDate: Text("\(updates.current) is the newest version.").foregroundStyle(.secondary)
        case .available(let release): Link("TapeBridge \(release.version.description) is available", destination: release.page)
        case .failed: Text("GitHub didn't answer. Try again later.").foregroundStyle(.secondary)
        }
    }
}
