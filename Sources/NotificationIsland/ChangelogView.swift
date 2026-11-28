import SwiftUI

struct ChangelogView: View {
    let text: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.title)
                                .font(.system(size: 13, weight: .bold))
                            Spacer()
                            if !entry.date.isEmpty {
                                Text(entry.date)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        ForEach(entry.lines, id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if line.hasPrefix("- ") {
                                    Text("•").foregroundStyle(.secondary)
                                    Text(String(line.dropFirst(2)))
                                } else if line.hasPrefix("### ") {
                                    Text(String(line.dropFirst(4)))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.blue)
                                } else {
                                    Text(line)
                                }
                                Spacer()
                            }
                            .font(.caption)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(10)
                }
            }
            .padding(16)
        }
    }

    private var entries: [Entry] {
        var result: [Entry] = []
        var current: Entry?
        for raw in text.split(separator: "\n") {
            let line = String(raw)
            if line.hasPrefix("## ") {
                if let c = current { result.append(c) }
                let rest = String(line.dropFirst(3))
                let parts = rest.split(separator: "—").map { String($0).trimmingCharacters(in: .whitespaces) }
                current = Entry(title: parts.first ?? rest, date: parts.count > 1 ? parts[1] : "", lines: [])
            } else if !line.isEmpty && line != "# 更新日志" {
                current?.lines.append(line)
            }
        }
        if let c = current { result.append(c) }
        return result
    }

    struct Entry: Identifiable {
        let title: String
        let date: String
        var lines: [String]
        var id: String { title }
    }
}
