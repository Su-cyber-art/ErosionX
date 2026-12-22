// SPDX-License-Identifier: GPL-3.0-only
//
//  FacetLog.swift
//  Thread-safe session log integrated with ErosionX's main terminal output.
//

import SwiftUI
import Combine
import UIKit

final class FacetLog: ObservableObject, @unchecked Sendable {
    nonisolated static let shared = FacetLog()

    @Published private(set) var lines: [String] = []
    private let capacity = 1200

    nonisolated private init() {
        NotificationCenter.default.addObserver(
            forName: Notification.Name("CardFace.access.log"),
            object: nil,
            queue: nil
        ) { note in
            guard let message = note.userInfo?["message"] as? String else { return }
            FacetLog.shared.append("[hotd0g] \(message)")
        }
    }

    nonisolated private static func timestamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    nonisolated func append(_ text: String) {
        let line = "[\(Self.timestamp())] \(text)"
        print(text)
        Task { @MainActor in
            self.lines.append(line)
            if self.lines.count > self.capacity {
                self.lines.removeFirst(self.lines.count - self.capacity)
            }
        }
    }

    func clear() { lines.removeAll() }

    var text: String { lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n") }
}

struct ShareSheet: UIViewControllerRepresentable {
    let export: TemporaryExport
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [export.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in export.cleanUp() }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct FacetSessionLogView: View {
    @ObservedObject private var log = FacetLog.shared
    @State private var export: TemporaryExport?

    private func shareLog() {
        guard !log.lines.isEmpty else { return }
        let name = "ErosionX-session-\(Int(Date.now.timeIntervalSince1970)).log"
        export = try? TemporaryExport(data: Data(log.text.utf8), name: name)
    }

    var body: some View {
        ScrollView {
            Text(log.lines.isEmpty ? FL("No activity yet.") : log.text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .environment(\.layoutDirection, .leftToRight)
        }
        .navigationTitle(FL("Session Log"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { shareLog() } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(log.lines.isEmpty)
                    .accessibilityLabel(FL("Share Log"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(FL("Clear")) { log.clear() }
                    .disabled(log.lines.isEmpty)
            }
        }
        .sheet(item: $export) { ShareSheet(export: $0) }
    }
}
