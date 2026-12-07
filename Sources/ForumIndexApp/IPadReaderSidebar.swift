#if os(iOS)
import ForumIndexCore
import SwiftUI

struct IPadReaderSidebar<SubjectPickerContent: View>: View {
    let destinations: [ReaderDestination]
    let selectedID: String?
    let showingStarred: Bool
    let hasUnreadBookmarks: Bool
    let safeAreaInsets: EdgeInsets
    let displayName: (ReaderDestination) -> String
    let select: (ReaderDestination) -> Void
    let hideSidebar: () -> Void
    @Binding var showingSubjectPicker: Bool
    let showStarred: () -> Void
    let showSettings: () -> Void
    @ViewBuilder let subjectPicker: () -> SubjectPickerContent

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ForumIndexLogo()
                    .accessibilityIdentifier("ipad-sidebar-logo")
                Spacer(minLength: 8)
                Button("Hide Sidebar", systemImage: "sidebar.left", action: hideSidebar)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("ipad-sidebar-toggle")
            }
            .frame(height: 44)
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.top, safeAreaInsets.top)

            HStack {
                Text("Subjects")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Customize subjects and feeds", systemImage: "slider.horizontal.3") {
                    showingSubjectPicker = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("ipad-customize-subjects")
                .popover(isPresented: $showingSubjectPicker, arrowEdge: .leading) {
                    subjectPicker()
                        .frame(width: 380, height: 620)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(destinations) { destination in
                            let selected = selectedID == destination.id
                            let title = displayName(destination)
                            let icon = destination.id == ReaderDestination.forYou.id ? "sparkles" : "text.bubble"
                            sidebarButton(title, icon: icon, selected: selected) {
                                select(destination)
                            }
                            .id(destination.id)
                            .accessibilityValue(selected ? "Selected" : "Not selected")
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("ipad-sidebar-subjects")
                .onChange(of: selectedID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }

            Divider()

            VStack(spacing: 3) {
                sidebarButton("Bookmarks", icon: "bookmark", selected: showingStarred, action: showStarred)
                    .accessibilityIdentifier("ipad-sidebar-bookmarks")
                    .accessibilityValue(hasUnreadBookmarks ? "New replies" : "No new replies")
                sidebarButton("Settings", icon: "gearshape", selected: false, action: showSettings)
                    .accessibilityIdentifier("settings-button")
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, max(12, safeAreaInsets.bottom))
        }
        .background(Color("SidebarBackground"))
    }

    private func sidebarButton(
        _ title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if icon == "bookmark" {
                        BookmarkIcon(hasUnreadReplies: hasUnreadBookmarks)
                    } else {
                        Image(systemName: icon)
                    }
                }
                .frame(width: 20)
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)

                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            selected ? Color.accentColor.opacity(0.14) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
