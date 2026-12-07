import ForumIndexCore
import SwiftUI

private extension View {
    func brandActionButton() -> some View {
        buttonStyle(.borderedProminent)
            .foregroundStyle(Color("BrandOnAccent"))
            .controlSize(.large)
            .buttonBorderShape(.capsule)
    }
}

struct SignalEnrollmentView: View {
    let colorScheme: ColorScheme
    let statsCache: DailyIndexStatsCache
    @State private var stats: IndexStats?
    @AppStorage(AppAppearance.defaultsKey) private var appearance: AppAppearance = .auto
    @AppStorage(ReaderTypography.defaultsKey) private var typography: ReaderTypography = .compact
    @Bindable var signals: SignalStore
    @State private var confirmingOptOut = false
    @State private var forumURL = ""
    @State private var isSubmittingForum = false
    @State private var forumSubmissionMessage: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("[The Forum Index](https://www.theforumindex.com) is an app that lets you quickly scan forum topics across 1000+ Discourse forums. It lets you read, bookmark and flag topics. It uses the Markdown output of topics (where supported) for a fast read-only interface.")
                        .accessibilityIdentifier("settings-app-description")
                } header: {
                    Text("What is this app?")
                }

                Section {
                    SettingsSegmentedPicker(title: "Color scheme", selection: $appearance, accessibilityID: "appearance-picker") {
                        ForEach(AppAppearance.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    SettingsSegmentedPicker(title: "Typography", selection: $typography, accessibilityID: "typography-picker") {
                        ForEach(ReaderTypography.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("Auto follows the system.")
                }

                if let stats {
                    Section("Index stats") {
                        Text("We follow \(stats.forumsIndexed, format: .number) forums. Over the past week, we checked \(stats.topicsCrawled7d, format: .number) topics and added \(stats.newTopics7d, format: .number) to the index. The app was active on \(stats.activeUsers7d, format: .number) devices.")
                            .accessibilityIdentifier("index-stats")
                    }
                }

                Section {
                    if let installation = signals.installation {
                        Label(
                            installation.trusted ? "Trusted contributor" : "Public contributor",
                            systemImage: installation.trusted ? "checkmark.seal.fill" : "person.crop.circle"
                        )
                        Label(
                            installation.deviceVerified ? "Apple verified" : "Apple unverified",
                            systemImage: installation.deviceVerified ? "checkmark.icloud.fill" : "icloud.slash"
                        )
                    } else if signals.isEnrolled {
                        Label("Contributions enabled", systemImage: "checkmark.circle.fill")
                        Button("Refresh contributor status") {
                            Task { await signals.refreshInstallation() }
                        }
                        .disabled(signals.isEnrolling)
                    } else {
                        Button(action: enroll) {
                            Text(signals.isEnrolling ? "Enabling…" : "Enable contributions")
                                .frame(maxWidth: .infinity)
                        }
                        .brandActionButton()
                        .disabled(signals.isEnrolling)
                        .accessibilityIdentifier("enable-contributions")
                        .accessibilityHint("Enrolls this device as a public contributor")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Device name")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(signals.installation?.displayName ?? signals.defaultDisplayName)
                            .accessibilityIdentifier("contribution-device-name")
                    }
                    .accessibilityElement(children: .contain)
                    Button("Generate new name", systemImage: "shuffle") {
                        Task { await signals.regenerateNickname() }
                    }
                    .disabled(signals.isEnrolling)
                    .accessibilityIdentifier("regenerate-device-name")
                    .accessibilityHint("Randomly chooses and saves a new nickname for this device")
                } header: {
                    Text("Contributions")
                } footer: {
                    Text("Reads, bookmark changes, and reports are linked to this nickname while contributions are enabled. Opening a topic counts as a read. Bookmarks stay on this device.")
                }

                if signals.installation?.trusted == true {
                    Section("Recommend a forum") {
                        TextField("Forum URL", text: $forumURL)
                            .textContentType(.URL)
                            .disabled(isSubmittingForum)
                            .accessibilityIdentifier("forum-submission-url")
                        Button(action: submitForum) {
                            Text(isSubmittingForum ? "Submitting…" : "Submit forum")
                                .frame(maxWidth: .infinity)
                        }
                        .brandActionButton()
                        .background(.quaternary, in: Capsule())
                        .disabled(forumURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmittingForum)
                        .accessibilityIdentifier("submit-forum")
                        if let forumSubmissionMessage {
                            Text(forumSubmissionMessage)
                                .foregroundStyle(forumSubmissionMessage == "Forum submitted for review." ? Color.secondary : Color.red)
                        }
                    }
                }

                Section {
                    NavigationLink {
                        FeedbackView(signals: signals)
                    } label: {
                        Label("Send feedback", systemImage: "bubble.left.and.bubble.right")
                    }
                    .accessibilityIdentifier("open-feedback")
                    .disabled(!signals.isEnrolled)
                } footer: {
                    if !signals.isEnrolled {
                        Text("Enable contributions to send feedback.")
                    }
                }

                if signals.isEnrolled {
                    Section {
                        Button("Opt out of contributions", role: .destructive) {
                            confirmingOptOut = true
                        }
                        .disabled(signals.isEnrolling)
                        .accessibilityIdentifier("opt-out-contributions")
                    } footer: {
                        Text("Stops reporting and revokes access.")
                    }
                }

                if let error = signals.contributionError ?? signals.enrollmentError {
                    Text(error)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("contribution-error")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
#if os(iOS)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 16, for: .scrollContent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
#endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .overlay {
                if signals.isEnrolling && !signals.isEnrolled {
                    ProgressView().accessibilityLabel("Enabling contributions")
                }
            }
            .task {
                if signals.isEnrolled { await signals.refreshInstallation() }
            }
            .task {
                stats = await statsCache.load()
            }
            .confirmationDialog(
                "Opt out of contributions?",
                isPresented: $confirmingOptOut,
                titleVisibility: .visible
            ) {
                Button("Opt out", role: .destructive, action: optOut)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Reporting will stop and this device’s access will be revoked. Local bookmarks remain.")
            }
        }
        .preferredColorScheme(appearance.colorScheme ?? colorScheme)
#if os(macOS)
        .frame(minWidth: 420, minHeight: 580)
#endif
    }

    private func optOut() {
        Task { await signals.optOut() }
    }

    private func enroll() {
        Task {
            await signals.enroll(displayName: signals.defaultDisplayName, deviceName: DeviceIdentity.enrollmentName)
        }
    }

    private func submitForum() {
        guard !isSubmittingForum else { return }
        isSubmittingForum = true
        forumSubmissionMessage = nil
        Task {
            let error = await signals.submitForum(url: forumURL)
            forumSubmissionMessage = error ?? "Forum submitted for review."
            if error == nil { forumURL = "" }
            isSubmittingForum = false
        }
    }
}
