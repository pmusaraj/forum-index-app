import ForumIndexCore
import SwiftUI

struct SubjectPickerView: View {
    let destinations: [ReaderDestination]
    @Binding var selectedIDs: [String]
    let displayName: (ReaderDestination) -> String
    @Environment(\.dismiss) private var dismiss

    private var selectedDestinations: [ReaderDestination] {
        let byID = Dictionary(uniqueKeysWithValues: destinations.map { ($0.id, $0) })
        return selectedIDs.compactMap { byID[$0] }
    }

    private var otherDestinations: [ReaderDestination] {
        let selected = Set(selectedIDs)
        return destinations.filter { !selected.contains($0.id) }
    }

    var body: some View {
#if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Subjects and feeds").font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()
            subjectList
        }
        .accessibilityIdentifier("subject-picker")
#else
        NavigationStack {
            subjectList
                .navigationTitle("Subjects and feeds")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .accessibilityIdentifier("subject-picker")
#endif
    }

    private var subjectList: some View {
        List {
            Section {
                ForEach(selectedDestinations) { destination in
                    subjectRow(destination, isSelected: true)
                }
                .onMove(perform: moveItems)
            } footer: {
                Text("Checked items appear in the navigation list. Drag to choose their order.")
            }

            if !otherDestinations.isEmpty {
                Section("More subjects and feeds") {
                    ForEach(otherDestinations) { destination in
                        subjectRow(destination, isSelected: false)
                    }
                }
            }
        }
        .listStyle(.inset)
#if os(iOS)
        .environment(\.editMode, .constant(.active))
#endif
    }

    private func subjectRow(_ destination: ReaderDestination, isSelected: Bool) -> some View {
        let name = displayName(destination)
        return Button {
            toggle(destination)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .foregroundStyle(Color.primary)
                    if case let .discovered(feed) = destination {
                        Text(feed.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
#if os(macOS)
                if isSelected {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(Color.secondary)
                        .accessibilityHidden(true)
                }
#endif
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSelected && selectedIDs.count == 1)
        .accessibilityIdentifier("subject-toggle-\(destination.id)")
        .accessibilityLabel("\(isSelected ? "Hide" : "Show") \(name)")
        .accessibilityValue(isSelected ? "Checked" : "Unchecked")
        .accessibilityHint(isSelected && selectedIDs.count == 1
            ? "At least one item must remain visible"
            : "Toggles this item in the navigation list")
    }

    private func toggle(_ destination: ReaderDestination) {
        if let index = selectedIDs.firstIndex(of: destination.id) {
            guard selectedIDs.count > 1 else { return }
            selectedIDs.remove(at: index)
        } else {
            selectedIDs.append(destination.id)
        }
    }

    private func moveItems(from source: IndexSet, to destination: Int) {
        selectedIDs.move(fromOffsets: source, toOffset: destination)
    }
}
