// Installation state for the app bundle: find the P1100 USB printer, run the bundled
// installer through the standard macOS authorization prompt, and offer removal. The marker
// records the installed version; the filter's presence lets a package install that could not
// create the queue yet (no printer attached) be finished when the app is opened.
import AppKit
import Foundation
import SwiftUI

private let packagedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
private let installRoot = "/Library/Printers/p1100"
private let markerPath = installRoot + "/.p1100-installed"
private let fallbackQueue = "HP-LaserJet-Professional-P1100"

private func runTool(_ path: String, _ arguments: [String]) throws -> (Int32, String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

private func shellQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
}

private func appleScriptString(_ value: String) -> String {
    value.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
}

private func runAsAdministrator(_ command: String) throws -> String {
    let script = "do shell script \"\(appleScriptString(command)) 2>&1\" with administrator privileges"
    let (status, output) = try runTool("/usr/bin/osascript", ["-e", script])
    guard status == 0 else {
        let message = output.trimmingCharacters(in: .whitespacesAndNewlines)
        throw NSError(domain: "P1100Utility", code: Int(status), userInfo: [
            NSLocalizedDescriptionKey: message.isEmpty ? "Operation canceled." : message
        ])
    }
    return output
}

private func driverIsInstalled() -> Bool {
    FileManager.default.fileExists(atPath: markerPath)
        || FileManager.default.fileExists(atPath: installRoot + "/p1100-filter")
}

private func driverVersion() -> String? {
    guard let contents = try? String(contentsOfFile: markerPath, encoding: .utf8) else { return nil }
    for line in contents.split(separator: "\n") where line.hasPrefix("version=") {
        let value = String(line.dropFirst("version=".count)).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
    return nil
}

func driverQueue() -> String? {
    guard let contents = try? String(contentsOfFile: markerPath, encoding: .utf8) else { return nil }
    for line in contents.split(separator: "\n") where line.hasPrefix("queue=") {
        let value = String(line.dropFirst("queue=".count)).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
    return nil
}

private func queueIsConfigured(_ queue: String) -> Bool {
    guard let (status, _) = try? runTool("/usr/bin/lpstat", ["-p", queue]) else {
        return false
    }
    return status == 0
}

private func compareVersions(_ lhs: String, _ rhs: String) -> Int {
    let a = lhs.split(separator: ".").map { Int($0) ?? 0 }
    let b = rhs.split(separator: ".").map { Int($0) ?? 0 }
    for index in 0..<max(a.count, b.count) {
        let l = index < a.count ? a[index] : 0
        let r = index < b.count ? b[index] : 0
        if l != r { return l < r ? -1 : 1 }
    }
    return 0
}

private func printerScore(_ uri: String) -> Int {
    let lower = uri.lowercased()
    var score = 0
    if lower.contains("p1102") { score += 100 }
    for model in ["p1100", "p1104", "p1106", "p1107", "p1108", "p1109"] where lower.contains(model) {
        score += 90
    }
    if lower.contains("laserjet") { score += 20 }
    if lower.contains("hewlett") || lower.contains("hp/") { score += 15 }
    if lower.hasPrefix("usb://") { score += 10 }
    return score
}

private func findPrinter() -> String? {
    var candidates: [(String, Int)] = []

    if let (_, output) = try? runTool("/usr/bin/lpstat", ["-v"]), !output.isEmpty {
        for line in output.split(separator: "\n") {
            guard let range = line.range(of: ": ") else { continue }
            let uri = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if uri.contains("://") { candidates.append((uri, printerScore(uri) + 5)) }
        }
    }

    if let (_, output) = try? runTool("/usr/sbin/lpinfo", ["-v"]), !output.isEmpty {
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard fields.count == 2, fields[1].contains("://") else { continue }
            candidates.append((fields[1], printerScore(fields[1])))
        }
    }

    return candidates.filter { $0.1 >= 90 }.max { $0.1 < $1.1 }?.0
}

@MainActor
final class DriverInstallation: ObservableObject {
    enum Phase: Equatable {
        case checking
        case installing(String)
        case ready
        case needsPrinter
        case needsApplications
        case failed(String)
        case removed
    }

    @Published var phase: Phase = .checking
    private var busy = false

    init() { start() }

    func start() {
        guard !busy else { return }
        if !driverIsInstalled() && Bundle.main.bundleURL.path.hasPrefix("/Volumes/") {
            phase = .needsApplications
            return
        }
        if driverIsInstalled() {
            let installed = driverVersion() ?? "0.0.0"
            if compareVersions(packagedVersion, installed) > 0 {
                install()
            } else {
                PrinterAssociation.shared.refresh()
                let queue = driverQueue() ?? PrinterAssociation.shared.currentQueue
                if let queue, queueIsConfigured(queue) {
                    phase = .ready
                } else {
                    // The driver files survived but the queue was deleted; recreate it rather
                    // than showing a utility that cannot read the selected queue.
                    install()
                }
            }
        } else {
            install()
        }
    }

    func install() {
        guard !busy else { return }
        busy = true
        phase = .installing("Looking for the printer…")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let printer = findPrinter()
            DispatchQueue.main.async {
                guard let self else { return }
                guard let printer else {
                    self.busy = false
                    self.phase = .needsPrinter
                    return
                }
                guard let script = Bundle.main.url(forResource: "install-driver", withExtension: "sh") else {
                    self.busy = false
                    self.phase = .failed("The installer is missing from this app.")
                    return
                }
                self.phase = .installing("Requesting administrator authorization…")
                let appPath = Bundle.main.bundleURL.path
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let command = [
                            shellQuote(script.path), "--device", shellQuote(printer),
                            "--version", shellQuote(packagedVersion), "--app", shellQuote(appPath),
                        ].joined(separator: " ")
                        _ = try runAsAdministrator(command)
                        DispatchQueue.main.async {
                            self.busy = false
                            let queue = driverQueue() ?? fallbackQueue
                            PrinterAssociation.shared.refresh(queue: queue)
                            self.phase = .ready
                            let alert = NSAlert()
                            alert.messageText = "Driver installed"
                            alert.informativeText = "The P1100 print queue is ready as \(queue)."
                            alert.addButton(withTitle: "OK")
                            alert.runModal()
                        }
                    } catch {
                        DispatchQueue.main.async {
                            self.busy = false
                            self.phase = .failed(error.localizedDescription)
                        }
                    }
                }
            }
        }
    }

    func uninstall() {
        guard !busy, driverIsInstalled() else { return }
        let queue = driverQueue() ?? PrinterAssociation.shared.currentQueue ?? fallbackQueue
        let alert = NSAlert()
        alert.messageText = "Remove the P1100 driver?"
        alert.informativeText = "This removes the queue \(queue), the filter and the PPD. The app stays in Applications."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Remove")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        guard let script = Bundle.main.url(forResource: "uninstall-driver", withExtension: "sh") else {
            phase = .failed("The uninstaller is missing from this app.")
            return
        }
        busy = true
        phase = .installing("Removing the driver…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                _ = try runAsAdministrator("\(shellQuote(script.path)) --yes")
                DispatchQueue.main.async {
                    self?.busy = false
                    self?.phase = .removed
                }
            } catch {
                DispatchQueue.main.async {
                    self?.busy = false
                    self?.phase = .failed(error.localizedDescription)
                }
            }
        }
    }
}

struct DriverInstallView: View {
    @ObservedObject var model: DriverInstallation

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                Image(systemName: "printer.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("P1100 Utility Driver")
                        .font(.system(size: 26, weight: .semibold))
                    Text("Print driver for HP LaserJet Professional P1100")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            status
            Spacer(minLength: 0)
            Text("Drag the app to Applications and open it: the printer is configured automatically.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .checking:
            progress("Preparing…")
        case .installing(let message):
            progress(message)
        case .ready:
            EmptyView()
        case .needsPrinter:
            VStack(alignment: .leading, spacing: 12) {
                Text("No P1100 printer found.")
                    .font(.title3)
                Text("Connect the printer over USB, then click Retry.")
                    .foregroundStyle(.secondary)
                Button("Retry") { model.start() }
                    .keyboardShortcut(.defaultAction)
            }
        case .needsApplications:
            VStack(alignment: .leading, spacing: 12) {
                Text("Drag P1100 Utility Driver to Applications")
                    .font(.title3)
                Text("Then open it from Applications: it installs the driver and print queue.")
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 12) {
                Text("Installation failed.")
                    .font(.title3)
                Text(message)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Button("Retry") { model.start() }
                    .keyboardShortcut(.defaultAction)
            }
        case .removed:
            VStack(alignment: .leading, spacing: 12) {
                Text("Driver removed.")
                    .font(.title3)
                Button("Install again") { model.install() }
            }
        }
    }

    private func progress(_ message: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(message)
        }
    }
}
