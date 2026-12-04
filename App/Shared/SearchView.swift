import SwiftUI
import FolioCore

/// ⌘K: search Note Titles and bodies. Results are grouped (ticket #6 adds a "书" group below "笔记");
/// Note results show a snippet with the match highlighted. Clicking one (or Return on the first) opens it.
struct SearchView: View {
    @Environment(AppStore.self) private var store
    @FocusState private var fieldFocused: Bool

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索笔记", text: $store.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($fieldFocused)
                    .onSubmit {
                        if let first = store.searchResults?.notes.first { store.open(first) }
                    }
            }
            .padding(12)
            Divider()
            results
                .frame(minHeight: 120, maxHeight: 420)
        }
        .frame(width: 560)
        .onAppear { fieldFocused = true }
        .onExitCommand { store.isSearchPresented = false }
    }

    @ViewBuilder
    private var results: some View {
        if let results = store.searchResults {
            if results.isEmpty {
                ContentUnavailableView.search(text: results.query)
            } else {
                List {
                    Section("笔记") {
                        ForEach(results.notes) { hit in
                            Button { store.open(hit) } label: { NoteSearchRow(hit: hit) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .listStyle(.inset)
            }
        } else {
            Text("输入关键词搜索笔记的标题和正文")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct NoteSearchRow: View {
    let hit: NoteSearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(hit.note.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if let notebook = hit.note.notebook {
                    Text(notebook)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            if !hit.snippet.text.isEmpty {
                Text(highlighted(hit.snippet))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func highlighted(_ snippet: SearchSnippet) -> AttributedString {
        var result = AttributedString()
        var cursor = snippet.text.startIndex
        for range in snippet.highlights {
            result += AttributedString(String(snippet.text[cursor..<range.lowerBound]))
            var match = AttributedString(String(snippet.text[range]))
            match.foregroundColor = .primary
            match.backgroundColor = .yellow.opacity(0.35)
            match.inlinePresentationIntent = .stronglyEmphasized
            result += match
            cursor = range.upperBound
        }
        result += AttributedString(String(snippet.text[cursor...]))
        return result
    }
}
