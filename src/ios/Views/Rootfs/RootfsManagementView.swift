//
//  RootfsManagementView.swift
//  MinisApp
//
//  UI for managing rootfs (reset, backup, restore)
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

struct RootfsManagementView: View {
    @StateObject private var viewModel = RootfsManagementViewModel()
    @State private var showFileBrowser = false

    var body: some View {
        SettingsList {
            Section("Roots-style overview") {
                NavigationLink {
                    RootsReadOnlyDashboardView()
                } label: {
                    Label("Open read-only Roots dashboard", systemImage: "square.grid.2x2")
                }
                Text("Live status only. Files are not opened here; install, DNS, AOJIT and reset controls stay disabled.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Status") {
                HStack {
                    // The label used to be a hardcoded Text("Installed"), which
                    // read as a claim rather than a field name: with no rootfs
                    // present the row said "Installed ❌", contradicting both the
                    // icon and the "Install Rootfs" action right below it. Use a
                    // neutral field name and put the state in the value.
                    Text("Status")
                    Spacer()
                    Text(viewModel.isInstalled ? "Installed" : "Not Installed")
                        .foregroundStyle(.secondary)
                    Image(systemName: viewModel.isInstalled ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundColor(viewModel.isInstalled ? .green : .red)
                }

                if viewModel.isInstalled {
                    HStack {
                        Text("Size")
                        Spacer()
                        if viewModel.rootfsSize > 0 {
                            Text(viewModel.formattedSize)
                                .foregroundColor(.secondary)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }

                    HStack {
                        Text("Path")
                        Spacer()
                        Text(viewModel.rootfsPath)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }

            if viewModel.isInstalled {
                Section("Browse") {
                    Button(action: browse) {
                        Label {
                            Text("Browse Files")
                        } icon: {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.blue, in: Circle())
                        }
                    }
                    #if os(macOS)
                    // The same folder in Finder, where it is a plain directory.
                    Button {
                        NSWorkspace.shared.open(RootfsManager.shared.dataPath)
                    } label: {
                        Label {
                            Text("Show in Finder")
                        } icon: {
                            Image(systemName: "macwindow")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.gray, in: Circle())
                        }
                    }
                    #endif
                }

                MirrorsSectionView()
            }

            // [T-ios-aojit] AOT-compiled JIT images for the Shell Container.
            if viewModel.isInstalled {
                AOJITSettingsSection()
            }

            // [T-container-network-dns GH#396]
            ContainerNetworkSection()

            Section("Actions") {
                if !viewModel.isInstalled {
                    Button(action: { viewModel.install() }) {
                        Label {
                            Text("Install Rootfs")
                        } icon: {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.green, in: Circle())
                        }
                    }
                    .disabled(viewModel.isProcessing)
                } else {
                    Button(action: { viewModel.showResetConfirmation = true }) {
                        Label {
                            Text("Reset Rootfs")
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.orange, in: Circle())
                        }
                    }
                    .disabled(viewModel.isProcessing)

                    Button(action: { viewModel.showResetWithBackupConfirmation = true }) {
                        Label {
                            Text("Reset & Backup User Data")
                        } icon: {
                            Image(systemName: "archivebox.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.indigo, in: Circle())
                        }
                    }
                    .disabled(viewModel.isProcessing)
                }

                if viewModel.hasBackup {
                    Button(action: { viewModel.restoreBackup() }) {
                        Label {
                            Text("Restore User Data")
                        } icon: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.teal, in: Circle())
                        }
                    }
                    .disabled(viewModel.isProcessing || !viewModel.isInstalled)
                }
            }

            if viewModel.isProcessing {
                Section {
                    HStack {
                        ProgressView()
                        Text(viewModel.statusMessage)
                            .foregroundColor(.secondary)
                    }
                }
            }

            if let message = viewModel.resultMessage {
                Section {
                    Text(message)
                        .font(.callout)
                        .foregroundColor(viewModel.lastOperationSuccess ? .green : .red)
                }
            }

            Section("Info") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("About Rootfs")
                        .font(.headline)

                    Text("The rootfs contains the Alpine Linux filesystem. Resetting will delete all data and restore to factory state.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Text("• Reset: Delete everything\n• Backup: Save /root directory\n• Restore: Recover saved data")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("Rootfs Management")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            viewModel.refresh()
        }
        .alert("Reset Rootfs?", isPresented: $viewModel.showResetConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                viewModel.resetRootfs(keepUserData: false)
            }
        } message: {
            Text("This will delete the entire rootfs. All data will be lost. The app will need to restart to reinstall.")
        }
        .alert("Reset with Backup?", isPresented: $viewModel.showResetWithBackupConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Reset & Backup", role: .destructive) {
                viewModel.resetRootfs(keepUserData: true)
            }
        } message: {
            Text("This will backup your /root directory, then reset the rootfs. You can restore the backup later.")
        }
        #if os(iOS)
        .sheet(isPresented: $showFileBrowser) {
            NavigationStack {
                FileBrowserView(rootPath: RootfsManager.shared.dataPath, rootLabel: "/")
            }
        }
        #endif
    }

    /// iOS browses the rootfs in a sheet; the Mac in its own window
    /// (src/macos/FileBrowser, task Y2).
    private func browse() {
        #if os(macOS)
        FileBrowserWindow.show()
        #else
        showFileBrowser = true
        #endif
    }
}


/// A Roots-style capability row backed by a host-side file-presence check.
private struct RootsCapability: Identifiable {
    let name: String.LocalizationValue
    let relativePath: String
    var id: String { relativePath }
}

/// A Roots-inspired native overview that reports live state without exposing
/// file edits, package installs, DNS writes, AOJIT toggles, SSH startup or reset.
struct RootsReadOnlyDashboardView: View {
    @StateObject private var rootfs = RootfsManagementViewModel()
    @StateObject private var aojit = AOJITSettingsModel()
    @State private var dnsMode = ContainerDnsSettings.mode()
    @State private var savedDnsServers: [String] = []
    @State private var activeDnsServers: [String] = []

    private static let capabilities: [RootsCapability] = [
        RootsCapability(name: "Alpine APK", relativePath: "sbin/apk"),
        RootsCapability(name: "Python 3", relativePath: "usr/bin/python3"),
        RootsCapability(name: "Node.js", relativePath: "usr/bin/node"),
        RootsCapability(name: "OpenSSH client", relativePath: "usr/bin/ssh"),
        RootsCapability(name: "SQLite", relativePath: "usr/bin/sqlite3")
    ]

    private var capabilitySection: some View {
        Section(AppLocalized("Installed capabilities")) {
            if !rootfs.isInstalled {
                Text(AppLocalized("RootFS is not installed."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Self.capabilities) { capability in
                    let pathPresent = capabilityPathPresent(capability)
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: pathPresent ? "checkmark.circle.fill" : "questionmark.circle")
                            .foregroundStyle(pathPresent ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AppLocalized(capability.name))
                            Text("/" + capability.relativePath)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(AppLocalized(pathPresent ? "Present" : "Not found"))
                            .font(.caption)
                            .foregroundStyle(pathPresent ? .green : .secondary)
                            .accessibilityIdentifier("roots-dashboard-capability-\(capability.id.replacingOccurrences(of: "/", with: "-"))")
                    }
                }
                Text(AppLocalized("Read-only file-presence snapshot; no package manager or process is started."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func capabilityPathPresent(_ capability: RootsCapability) -> Bool {
        guard rootfs.isInstalled else { return false }
        let url = RootfsManager.shared.dataPath.appendingPathComponent(capability.relativePath)
        return FileManager.default.fileExists(atPath: url.path)
    }

    private func pathIsDirectory(_ url: URL) -> Bool {
        guard rootfs.isInstalled,
              let values = try? url.resourceValues(forKeys: [.isDirectoryKey]) else { return false }
        return values.isDirectory == true
    }

    private func pathIsRegularFile(_ url: URL) -> Bool {
        guard rootfs.isInstalled,
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey]) else { return false }
        return values.isRegularFile == true
    }

    private var hasRootfsDataDirectory: Bool {
        pathIsDirectory(RootfsManager.shared.dataPath)
    }

    private var hasFakefsMetadata: Bool {
        pathIsRegularFile(RootfsManager.shared.rootfsPath.appendingPathComponent("meta.db"))
    }

    var body: some View {
        SettingsList {
            Section("Status") {
                HStack {
                    Text("RootFS")
                    Spacer()
                    Text(rootfs.isInstalled ? "Installed" : "Not Installed")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("roots-dashboard-rootfs-status")
                    Image(systemName: rootfs.isInstalled ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(rootfs.isInstalled ? .green : .red)
                }
                if rootfs.isInstalled {
                    HStack {
                        Text("Size")
                        Spacer()
                        if rootfs.rootfsSize > 0 {
                            Text(rootfs.formattedSize).foregroundStyle(.secondary)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    HStack(alignment: .top) {
                        Text("Path")
                        Spacer()
                        Text(rootfs.rootfsPath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Architecture", value: "aarch64")
                }
            }

            Section(AppLocalized("RootFS integrity")) {
                LabeledContent(
                    AppLocalized("Data directory"),
                    value: AppLocalized(hasRootfsDataDirectory ? "Present" : "Missing")
                )
                .accessibilityIdentifier("roots-dashboard-data-directory-status")
                LabeledContent(
                    AppLocalized("Fakefs metadata"),
                    value: AppLocalized(hasFakefsMetadata ? "Present" : "Missing")
                )
                .accessibilityIdentifier("roots-dashboard-fakefs-metadata-status")
                Text(AppLocalized("Read-only structural check; it does not repair or rewrite files."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            capabilitySection

            Section("Browse") {
                Button {} label: {
                    Label("Browse RootFS files", systemImage: "folder.fill")
                }
                .disabled(true)
                Text("The existing file browser can modify files, so it is not opened from this read-only overview.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Mirror checks") {
                LabeledContent("Network test", value: "Not run")
                Text("This dashboard does not contact mirrors or install packages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("AOJIT") {
                LabeledContent("AOJIT optimization", value: aojit.enabled ? "Enabled" : "Disabled")
                if rootfs.isInstalled && aojit.enabled {
                    if let abi = aojit.runtime.abi, !abi.isEmpty {
                        LabeledContent(AppLocalized("Runtime ABI"), value: abi)
                    }
                    ForEach(AOJITImage.catalog) { image in
                        VStack(alignment: .leading, spacing: 3) {
                            LabeledContent(image.name, value: Self.aojitStateText(aojit.states[image.id] ?? .checking))
                            if let coverage = aojit.runtime.coverage(for: image) {
                                Text(String(format: AppLocalized("AOT coverage: %@"), Self.aojitCoverageText(coverage)))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    Text("Package probes are not run while AOJIT is disabled.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("This page reports AOJIT state only; it does not toggle optimization or install/restore packages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Container Network") {
                LabeledContent("DNS Mode", value: dnsMode == .auto ? "Auto" : "Custom")
                if dnsMode == .custom {
                    LabeledContent("Saved resolvers", value: savedDnsServers.isEmpty ? "None" : savedDnsServers.joined(separator: "\n"))
                        .font(.system(.footnote, design: .monospaced))
                }
                LabeledContent("Currently in use", value: activeDnsServers.isEmpty ? "Unavailable" : activeDnsServers.joined(separator: "\n"))
                    .font(.system(.footnote, design: .monospaced))
                Text("DNS settings are displayed only. This screen never changes resolv.conf or network settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Actions") {
                Button("Install RootFS") {}
                    .disabled(true)
                Button("Reset RootFS", role: .destructive) {}
                    .disabled(true)
                Button("Reset & Backup User Data", role: .destructive) {}
                    .disabled(true)
                Button("Restore User Data") {}
                    .disabled(true)
                Text("All environment-changing actions are intentionally disabled in this dashboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Info") {
                Text("Read-only Roots-style view for the Minis Alpine Shell Container. Values are read from Minis' existing local RootFS and settings; this is not the Roots app and does not claim jailbreak-system status.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Roots Overview")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            rootfs.refresh()
            refreshDNSSnapshot()
            if RootfsManager.shared.isInstalled && aojit.enabled {
                aojit.refresh() // Reads module metadata only; no package command is run.
            }
        }
    }

    private func refreshDNSSnapshot() {
        dnsMode = ContainerDnsSettings.mode()
        savedDnsServers = ContainerDnsSettings.storedServers()
        guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else {
            activeDnsServers = []
            return
        }
        let url = library.appendingPathComponent("MinisChat/dns/resolv.conf")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        activeDnsServers = text.split(separator: "\n")
            .filter { $0.hasPrefix("nameserver ") }
            .map { String($0.dropFirst("nameserver ".count)) }
    }

    private static func aojitCoverageText(_ coverage: AOJITRuntimeStatus.Coverage) -> String {
        if coverage.moved > 0 {
            return "\(coverage.hits)/\(coverage.blocks) blocks · \(coverage.moved) reused"
        }
        return "\(coverage.hits)/\(coverage.blocks) blocks"
    }

    private static func aojitStateText(_ state: AOJITModuleState) -> String {
        switch state {
        case .checking: return AppLocalized("Checking…")
        case .matched(let build): return String(format: AppLocalized("Matched · %@"), build.package)
        case .family(let file): return String(format: AppLocalized("Compatible · %@"), file)
        case .notInstalled: return AppLocalized("Not installed")
        case .mismatch(let found):
            guard let found else { return AppLocalized("No matching build") }
            return String(format: AppLocalized("Different build · %@"), found)
        }
    }
}

class RootfsManagementViewModel: ObservableObject {
    @Published var isInstalled = false
    @Published var isProcessing = false
    @Published var statusMessage = ""
    @Published var resultMessage: String?
    @Published var lastOperationSuccess = false
    @Published var rootfsSize: Int64 = 0
    @Published var hasBackup = false
    @Published var showResetConfirmation = false
    @Published var showResetWithBackupConfirmation = false

    private var backupURL: URL?

    var rootfsPath: String {
        RootfsManager.shared.rootfsPath.path
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: rootfsSize, countStyle: .file)
    }

    func refresh() {
        isInstalled = RootfsManager.shared.isInstalled

        if isInstalled {
            DispatchQueue.global(qos: .utility).async {
                do {
                    let size = try RootfsManager.shared.getRootfsSize()
                    DispatchQueue.main.async {
                        self.rootfsSize = size
                    }
                } catch {
                    print("Failed to get rootfs size: \(error)")
                }
            }
        }
    }

    func install() {
        isProcessing = true
        statusMessage = "Installing rootfs..."
        resultMessage = nil

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try RootfsManager.shared.installIfNeeded()

                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.lastOperationSuccess = true
                    self.resultMessage = "✅ Rootfs installed successfully"
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.lastOperationSuccess = false
                    self.resultMessage = "❌ Installation failed: \(error.localizedDescription)"
                }
            }
        }
    }

    func resetRootfs(keepUserData: Bool) {
        isProcessing = true
        statusMessage = keepUserData ? "Backing up and resetting..." : "Resetting rootfs..."
        resultMessage = nil

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let backup = try RootfsManager.shared.reset(keepUserData: keepUserData)

                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.lastOperationSuccess = true
                    self.backupURL = backup
                    self.hasBackup = backup != nil

                    if keepUserData {
                        self.resultMessage = "✅ Rootfs reset with backup created"
                    } else {
                        self.resultMessage = "✅ Rootfs reset complete. Restart app to reinstall."
                    }

                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.lastOperationSuccess = false
                    self.resultMessage = "❌ Reset failed: \(error.localizedDescription)"
                }
            }
        }
    }

    func restoreBackup() {
        guard let backupURL = backupURL else {
            resultMessage = "❌ No backup available"
            return
        }

        isProcessing = true
        statusMessage = "Restoring user data..."
        resultMessage = nil

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try RootfsManager.shared.restoreUserData(from: backupURL)

                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.lastOperationSuccess = true
                    self.resultMessage = "✅ User data restored successfully"
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.lastOperationSuccess = false
                    self.resultMessage = "❌ Restore failed: \(error.localizedDescription)"
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        RootfsManagementView()
    }
}
