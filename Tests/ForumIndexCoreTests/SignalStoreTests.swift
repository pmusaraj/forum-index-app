import XCTest
@testable import ForumIndexCore

@MainActor
final class SignalStoreTests: XCTestCase {
    private let defaultsSuiteName = "SignalStoreTests-\(UUID().uuidString)"
    private lazy var testDefaults = UserDefaults(suiteName: defaultsSuiteName)!

    override func tearDown() async throws {
        testDefaults.removePersistentDomain(forName: defaultsSuiteName)
    }

    private func makeStore(
        apiClient: any SignalAPIClientProtocol,
        tokenStore: any SignalTokenStore,
        defaults: UserDefaults? = nil,
        deviceCheckToken: @escaping @Sendable () async throws -> String? = { nil }
    ) -> SignalStore {
        SignalStore(apiClient: apiClient, tokenStore: tokenStore,
                    defaults: defaults ?? testDefaults, deviceCheckToken: deviceCheckToken)
    }

    func testFeedbackRequiresContributionEnrollment() async {
        let api = SignalAPISpy()
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore())
        let submission = FeedbackSubmission(requestID: UUID(), message: "Please add search.",
            appVersion: "1", appBuild: "18", platform: "ios", osVersion: "26")
        let error = await store.submitFeedback(submission)
        XCTAssertEqual(error, "Enable contributions in Settings to send feedback. Your draft is saved.")
        let tokens = await api.feedbackTokens
        XCTAssertTrue(tokens.isEmpty)
        XCTAssertFalse(store.isEnrolled)
        let enrollments = await api.enrollments
        XCTAssertTrue(enrollments.isEmpty)
    }

    func testPublicContributorCanSendFeedback() async {
        let api = SignalAPISpy()
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "reader-token"))
        let submission = FeedbackSubmission(requestID: UUID(), message: "Please add search.",
            appVersion: "1", appBuild: "18", platform: "ios", osVersion: "26")
        let error = await store.submitFeedback(submission)
        XCTAssertNil(error)
        let tokens = await api.feedbackTokens
        XCTAssertEqual(tokens, ["reader-token"])
    }

    func testUnavailableFeedbackExplainsThatDraftIsSaved() async {
        let api = SignalAPISpy(actionError: ForumIndexAPIError.httpStatus(404))
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "reader-token"))
        let submission = FeedbackSubmission(requestID: UUID(), message: "Feedback",
            appVersion: "1", appBuild: "18", platform: "macos", osVersion: "26")
        let error = await store.submitFeedback(submission)
        XCTAssertEqual(error, "Feedback isn’t available yet. Your draft is saved; please try again later.")
    }

    func testStartupAutomaticallyEnrollsOnceWithGeneratedName() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore()
        let store = makeStore(apiClient: api, tokenStore: tokens)
        let name = store.defaultDisplayName
        await store.enrollAutomaticallyIfNeeded(deviceName: "iPhone")
        await store.enrollAutomaticallyIfNeeded(deviceName: "iPhone")
        let requests = await api.enrollments
        XCTAssertEqual(requests.count, 1)
        XCTAssertNotNil(name.range(of: #"^[A-Z][a-z]+[A-Z][a-z]+[0-9]{2}$"#, options: .regularExpression))
        let words = String(name.dropLast(2))
        XCTAssertTrue(DeviceNickname.verbs.contains { verb in
            DeviceNickname.nouns.contains { noun in words == verb + noun }
        })
        XCTAssertEqual(requests.first?.displayName, name)
        XCTAssertEqual(requests.first?.deviceName, "iPhone")
        let restored = makeStore(apiClient: api, tokenStore: tokens)
        await restored.enrollAutomaticallyIfNeeded(deviceName: "iPhone")
        XCTAssertTrue(restored.isEnrolled)
        XCTAssertEqual(restored.defaultDisplayName, name)
        let restoredRequests = await api.enrollments
        XCTAssertEqual(restoredRequests.count, 1)
    }

    func testNicknameDictionaryHasExpectedCapacity() {
        XCTAssertEqual(Set(DeviceNickname.verbs).count, 64)
        XCTAssertEqual(Set(DeviceNickname.nouns).count, 64)
        for word in DeviceNickname.verbs + DeviceNickname.nouns {
            XCTAssertTrue(word.allSatisfy { $0.isASCII && $0.isLetter })
        }
    }

    func testExistingContributorNamesArePreserved() {
        for name in ["Reader-12345678", "Dancing-Otter-a1b2c3d4", "My chosen name"] {
            testDefaults.set(name, forKey: "contributor-display-name-v1")
            let store = makeStore(apiClient: SignalAPISpy(), tokenStore: MemorySignalTokenStore())
            XCTAssertEqual(store.defaultDisplayName, name)
        }
    }

    func testOptOutSurvivesRelaunchAndExplicitEnrollmentReenables() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore()
        let store = makeStore(apiClient: api, tokenStore: tokens)
        await store.enrollAutomaticallyIfNeeded(deviceName: "iPhone")
        await store.optOut()
        let restored = makeStore(apiClient: api, tokenStore: tokens)
        await restored.enrollAutomaticallyIfNeeded(deviceName: "iPhone")
        await restored.toggleSignal(topicID: 7, value: 1, deviceName: "iPhone")
        XCTAssertFalse(restored.isEnrolled)
        let requests = await api.enrollments
        XCTAssertEqual(requests.count, 1)
        await restored.enroll(displayName: restored.defaultDisplayName, deviceName: "iPhone")
        XCTAssertTrue(makeStore(apiClient: api, tokenStore: tokens).isEnrolled)
    }

    func testAutomaticEnrollmentFailureDoesNotLoopAndCanBeRetriedManually() async {
        let api = SignalAPISpy(enrollmentError: TestError.failed)
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore())
        await store.enrollAutomaticallyIfNeeded(deviceName: "iPhone")
        await store.enrollAutomaticallyIfNeeded(deviceName: "iPhone")
        XCTAssertFalse(store.isEnrolled)
        XCTAssertNotNil(store.enrollmentError)
        let requests = await api.enrollments
        XCTAssertEqual(requests.count, 1)
        await store.enroll(displayName: store.defaultDisplayName, deviceName: "iPhone")
        let retried = await api.enrollments
        XCTAssertEqual(retried.count, 2)
        XCTAssertEqual(retried[0].displayName, retried[1].displayName)
    }

    func testPublicEnrollmentTrimsNameStoresRawTokenAndExposesStatus() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore()
        let store = makeStore(
            apiClient: api,
            tokenStore: tokens,
            deviceCheckToken: { "AQID" }
        )

        await store.enroll(displayName: "  Penar  ", deviceName: "iPhone")

        XCTAssertTrue(store.isEnrolled)
        XCTAssertEqual(tokens.token, "raw-token")
        let enrollments = await api.enrollments
        XCTAssertEqual(enrollments, [.init(displayName: "Penar", deviceName: "iPhone", deviceCheckToken: "AQID")])
        XCTAssertEqual(store.installation?.publicID, "A7K-29Q")
        XCTAssertFalse(store.installation?.trusted ?? true)
        XCTAssertNil(store.enrollmentError)
    }

    func testDeviceCheckFailureDoesNotBlockPublicEnrollment() async {
        let api = SignalAPISpy()
        let store = makeStore(
            apiClient: api,
            tokenStore: MemorySignalTokenStore(),
            deviceCheckToken: { throw TestError.failed }
        )

        await store.enroll(displayName: "Penar", deviceName: "Mac")

        XCTAssertTrue(store.isEnrolled)
        let enrollments = await api.enrollments
        XCTAssertEqual(enrollments, [.init(displayName: "Penar", deviceName: "Mac", deviceCheckToken: nil)])
    }

    func testEnrollmentValidatesTrimmedRequiredNameAndHundredCharacterLimit() async {
        let api = SignalAPISpy()
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore())

        await store.enroll(displayName: "   ", deviceName: "Mac")
        XCTAssertEqual(store.enrollmentError, "Enter a display name.")
        await store.enroll(displayName: String(repeating: "a", count: 101), deviceName: "Mac")
        XCTAssertEqual(store.enrollmentError, "Display name must be 100 characters or fewer.")
        let overLimitUnicode = String(repeating: "👨‍👩‍👧‍👦", count: 15)
        await store.enroll(displayName: "Penar", deviceName: overLimitUnicode)
        XCTAssertEqual(store.enrollmentError, "Device name must be 100 characters or fewer.")
        let enrollments = await api.enrollments
        XCTAssertTrue(enrollments.isEmpty)
    }

    func testRefreshInstallationUpdatesTrustStatus() async {
        let api = SignalAPISpy(status: .init(
            publicID: "A7K-29Q", displayName: "Penar", deviceName: "Mac", deviceVerified: false, trusted: true
        ))
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        await store.refreshInstallation()

        XCTAssertTrue(store.installation?.trusted ?? false)
        let statusTokens = await api.statusTokens
        XCTAssertEqual(statusTokens, ["raw-token"])
    }

    func testTrustedContributorCanSubmitAForum() async {
        let trusted = SignalInstallation(
            publicID: "trusted", displayName: "Trusted", deviceName: "Phone", deviceVerified: true, trusted: true
        )
        let api = SignalAPISpy(status: trusted)
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))
        await store.refreshInstallation()

        let error = await store.submitForum(url: "  https://community.example.com/path  ")

        XCTAssertNil(error)
        let submissions = await api.submittedForums
        XCTAssertEqual(submissions.map(\.url), ["https://community.example.com/path"])
        XCTAssertEqual(submissions.map(\.token), ["raw-token"])
    }

    func testForumSubmissionRequiresTrustedAccessAndValidHTTPSURL() async {
        let publicAPI = SignalAPISpy()
        let publicStore = makeStore(apiClient: publicAPI, tokenStore: MemorySignalTokenStore(token: "raw-token"))
        await publicStore.refreshInstallation()
        let publicError = await publicStore.submitForum(url: "https://community.example.com")
        let publicSubmissions = await publicAPI.submittedForums
        XCTAssertEqual(publicError, "Trusted contributor access is required.")
        XCTAssertTrue(publicSubmissions.isEmpty)

        let trusted = SignalInstallation(
            publicID: "trusted", displayName: "Trusted", deviceName: "Phone", deviceVerified: true, trusted: true
        )
        let trustedAPI = SignalAPISpy(status: trusted)
        let trustedStore = makeStore(apiClient: trustedAPI, tokenStore: MemorySignalTokenStore(token: "raw-token"))
        await trustedStore.refreshInstallation()
        let trustedError = await trustedStore.submitForum(url: "http://community.example.com")
        let trustedSubmissions = await trustedAPI.submittedForums
        XCTAssertEqual(trustedError, "Enter a valid HTTPS forum URL.")
        XCTAssertTrue(trustedSubmissions.isEmpty)
    }

    func testNicknameRegenerationPersistsAndKeepsDeviceMetadata() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)
        await store.refreshInstallation()
        let oldName = store.defaultDisplayName
        let success = await store.regenerateNickname()
        XCTAssertTrue(success)
        XCTAssertNotEqual(store.defaultDisplayName, oldName)
        XCTAssertEqual(store.installation?.displayName, store.defaultDisplayName)
        XCTAssertEqual(store.installation?.deviceName, "iPhone")
        XCTAssertEqual(store.installation?.publicID, "A7K-29Q")
        XCTAssertEqual(makeStore(apiClient: api, tokenStore: tokens).defaultDisplayName, store.defaultDisplayName)
    }

    func testNicknameRegenerationFailureKeepsSavedName() async {
        let store = makeStore(apiClient: SignalAPISpy(updateError: .transport("failed")),
                              tokenStore: MemorySignalTokenStore(token: "raw-token"))
        await store.refreshInstallation()
        let oldName = store.defaultDisplayName
        let success = await store.regenerateNickname()
        XCTAssertFalse(success)
        XCTAssertEqual(store.defaultDisplayName, oldName)
        XCTAssertEqual(store.installation?.displayName, oldName)
        XCTAssertEqual(store.enrollmentError, "Couldn’t update nickname. Try again.")
    }

    func testNicknameCanBeRegeneratedWhileOptedOut() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore()
        let store = makeStore(apiClient: api, tokenStore: tokens)
        let oldName = store.defaultDisplayName
        let success = await store.regenerateNickname()
        XCTAssertTrue(success)
        XCTAssertNotEqual(store.defaultDisplayName, oldName)
        XCTAssertFalse(store.isEnrolled)
        XCTAssertEqual(makeStore(apiClient: api, tokenStore: tokens).defaultDisplayName, store.defaultDisplayName)
    }

    func testDeviceNameUpdateTrimsAndReplacesInstallation() async {
        let api = SignalAPISpy()
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        let updated = await store.updateDeviceName("  Penar’s iPhone  ")

        XCTAssertTrue(updated)
        XCTAssertEqual(store.installation?.deviceName, "Penar’s iPhone")
        let updates = await api.deviceNameUpdates
        XCTAssertEqual(updates, [.init(deviceName: "Penar’s iPhone", token: "raw-token")])
        XCTAssertNil(store.enrollmentError)
    }

    func testDeviceNameUpdateRejectsMoreThanHundredUnicodeCodepoints() async {
        let api = SignalAPISpy()
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        let updated = await store.updateDeviceName(String(repeating: "👨‍👩‍👧‍👦", count: 15))

        XCTAssertFalse(updated)
        XCTAssertEqual(store.enrollmentError, "Device name must be 100 characters or fewer.")
        let updates = await api.deviceNameUpdates
        XCTAssertTrue(updates.isEmpty)
    }

    func testDeviceNameUpdateFailureReturnsFalseAndKeepsInstallation() async {
        let api = SignalAPISpy(updateError: ForumIndexAPIError.transport("failed"))
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))
        await store.refreshInstallation()

        let updated = await store.updateDeviceName("New name")

        XCTAssertFalse(updated)
        XCTAssertEqual(store.installation?.deviceName, "iPhone")
        XCTAssertEqual(store.enrollmentError, "Couldn’t update device name.")
    }

    func testInvalidCredentialDuringRefreshClearsEnrollment() async {
        let api = SignalAPISpy(statusError: .invalidBearerToken)
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)

        await store.refreshInstallation()

        XCTAssertFalse(store.isEnrolled)
        XCTAssertNil(tokens.token)
        XCTAssertNil(store.installation)
    }

    func testStaleWindowCannotDeleteANewerSharedCredential() async throws {
        let api = SignalAPISpy(statusError: .invalidBearerToken)
        let tokens = MemorySignalTokenStore(token: "old-token")
        let staleStore = makeStore(apiClient: api, tokenStore: tokens)
        try tokens.saveToken("new-token")

        await staleStore.refreshInstallation()

        XCTAssertEqual(tokens.token, "new-token")
        XCTAssertFalse(staleStore.isEnrolled)
    }

    func testRemovingEnrollmentDuringRefreshDoesNotRestoreInstallation() async {
        let api = SignalAPISpy(pausesStatus: true)
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        let refresh = Task { await store.refreshInstallation() }
        await api.waitForStatusRequest()
        store.removeEnrollment()
        await api.completeStatusRequest()
        await refresh.value

        XCTAssertFalse(store.isEnrolled)
        XCTAssertNil(store.installation)
    }

    func testSignalIsOptimisticAndTapAgainClears() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = makeStore(apiClient: api, tokenStore: tokens, defaults: defaults)

        let up = Task { await store.toggleSignal(topicID: 42, value: 1) }
        await api.waitForSignalCount(1)
        XCTAssertEqual(store.signalValue(for: 42), 1)
        XCTAssertTrue(store.isUpdating(topicID: 42))
        await api.completeSignal(1)
        await up.value

        let clear = Task { await store.toggleSignal(topicID: 42, value: 1) }
        await api.waitForSignalCount(2)
        XCTAssertEqual(store.signalValue(for: 42), 0)
        await api.completeSignal(2)
        await clear.value

        let signals = await api.signals
        XCTAssertEqual(signals, [
            .init(topicID: 42, value: 1, token: "raw-token"),
            .init(topicID: 42, value: 0, token: "raw-token")
        ])
        XCTAssertFalse(store.isUpdating(topicID: 42))

        let restored = makeStore(apiClient: api, tokenStore: tokens, defaults: defaults)
        XCTAssertEqual(restored.signalValue(for: 42), 0)
    }

    func testSuccessfulSignalIsRestoredFromLocalCache() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = makeStore(apiClient: api, tokenStore: tokens, defaults: defaults)

        let task = Task { await store.toggleSignal(topicID: 42, value: 1) }
        await api.waitForSignalCount(1)
        await api.completeSignal(1)
        await task.value

        let restored = makeStore(apiClient: api, tokenStore: tokens, defaults: defaults)
        XCTAssertEqual(restored.signalValue(for: 42), 1)
    }

    func testFailedSignalRollsBackAndExposesError() async {
        let api = SignalAPISpy()
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        let task = Task { await store.toggleSignal(topicID: 7, value: -1) }
        await api.waitForSignalCount(1)
        XCTAssertEqual(store.signalValue(for: 7), -1)
        await api.failSignal(1)
        await task.value

        XCTAssertEqual(store.signalValue(for: 7), 0)
        XCTAssertEqual(store.signalError(for: 7), "Couldn’t save your signal. Try again.")
    }

    func testInvalidCredentialDuringSignalClearsEnrollment() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)

        let task = Task { await store.toggleSignal(topicID: 7, value: 1) }
        await api.waitForSignalCount(1)
        await api.failSignal(1, error: ForumIndexAPIError.invalidBearerToken)
        await task.value

        XCTAssertFalse(store.isEnrolled)
        XCTAssertNil(tokens.token)
        XCTAssertEqual(store.signalValue(for: 7), 0)
    }

    func testStaleSignalRejectionDoesNotDeleteReplacementEnrollment() async {
        let api = SignalAPISpy(enrollmentToken: "new-token")
        let tokens = MemorySignalTokenStore(token: "old-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)

        let oldSignal = Task { await store.toggleSignal(topicID: 7, value: 1) }
        await api.waitForSignalCount(1)
        store.removeEnrollment()
        await store.enroll(displayName: "Penar", deviceName: "iPhone")
        await api.failSignal(1, error: ForumIndexAPIError.invalidBearerToken)
        await oldSignal.value

        XCTAssertTrue(store.isEnrolled)
        XCTAssertEqual(tokens.token, "new-token")
    }

    func testAutomaticEnrollmentFailureAppearsOnTopic() async {
        let api = SignalAPISpy(enrollmentError: TestError.failed)
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore())

        await store.toggleSignal(topicID: 7, value: 1, deviceName: "iPhone")

        XCTAssertEqual(store.signalError(for: 7), "Couldn’t enable contributions. Try again.")
    }

    func testNoTokenMeansNoSignalRequest() async {
        let api = SignalAPISpy()
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore())

        await store.toggleSignal(topicID: 7, value: 1)

        XCTAssertFalse(store.isEnrolled)
        let signals = await api.signals
        XCTAssertTrue(signals.isEmpty)
    }

    func testFirstSignalAutomaticallyEnrollsDeviceAndSubmitsSignal() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore()
        let store = makeStore(
            apiClient: api,
            tokenStore: tokens,
            deviceCheckToken: { "AQID" }
        )

        let task = Task { await store.toggleSignal(topicID: 7, value: 1, deviceName: "iPhone") }
        await api.waitForSignalCount(1)
        await api.completeSignal(1)
        await task.value

        XCTAssertTrue(store.isEnrolled)
        XCTAssertEqual(tokens.token, "raw-token")
        let enrollments = await api.enrollments
        XCTAssertEqual(enrollments, [.init(displayName: store.defaultDisplayName, deviceName: "iPhone", deviceCheckToken: "AQID")])
        let signals = await api.signals
        XCTAssertEqual(signals, [.init(topicID: 7, value: 1, token: "raw-token")])
    }

    func testSuccessfulReadRefreshesEligibilityAndOptOutRemovesIt() async {
        let api = SignalAPISpy(status: .init(
            publicID: "abc", displayName: "Reader", deviceName: "Mac",
            deviceVerified: false, trusted: false, readCount: 21, forYouEligible: true
        ))
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))
        XCTAssertFalse(store.forYouEligible)
        await store.reportAction(topicID: 7, action: "read", active: true)
        XCTAssertTrue(store.forYouEligible)
        XCTAssertEqual(store.installation?.readCount, 21)
        let requests = await api.statusTokens
        XCTAssertEqual(requests, ["raw-token"])
        await store.optOut()
        XCTAssertFalse(store.forYouEligible)
    }

    func testActionsReportOnlyWhileAlreadyEnrolled() async {
        let api = SignalAPISpy()
        let unenrolled = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore())
        await unenrolled.reportAction(topicID: 7, action: "starred", active: true)
        await unenrolled.reportAction(topicID: 7, action: "not_interesting", active: true)
        let initialActions = await api.actions
        let initialEnrollments = await api.enrollments
        XCTAssertTrue(initialActions.isEmpty)
        XCTAssertTrue(initialEnrollments.isEmpty)

        let enrolled = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))
        await enrolled.reportAction(topicID: 7, action: "starred", active: false)
        await enrolled.reportAction(topicID: 7, action: "read", active: true)
        await enrolled.reportAction(topicID: 7, action: "low_quality", active: true)
        await enrolled.reportAction(topicID: 7, action: "inappropriate", active: true)
        await enrolled.reportAction(topicID: 7, action: "not_interesting", active: true)

        let actions = await api.actions
        XCTAssertEqual(actions, [
            .init(topicID: 7, action: "starred", active: false, token: "raw-token"),
            .init(topicID: 7, action: "read", active: true, token: "raw-token"),
            .init(topicID: 7, action: "low_quality", active: true, token: "raw-token"),
            .init(topicID: 7, action: "inappropriate", active: true, token: "raw-token"),
            .init(topicID: 7, action: "not_interesting", active: true, token: "raw-token")
        ])
    }

    func testActionFailureIsBestEffortAndExposedInSettings() async {
        let api = SignalAPISpy(actionError: TestError.failed)
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        let error = await store.reportAction(topicID: 7, action: "starred", active: true)

        XCTAssertTrue(store.isEnrolled)
        XCTAssertEqual(error, "Couldn’t report this contribution.")
        XCTAssertEqual(store.contributionError, "Couldn’t report this contribution.")
    }

    func testActionsForOneTopicAreSentInLocalChangeOrder() async {
        let api = SignalAPISpy(pausesAction: true)
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        let add = Task { await store.reportAction(topicID: 7, action: "starred", active: true) }
        await api.waitForActionCount(1)
        let remove = Task { await store.reportAction(topicID: 7, action: "starred", active: false) }
        try? await Task.sleep(for: .milliseconds(50))
        let beforeFirstCompletion = await api.actions
        XCTAssertEqual(beforeFirstCompletion.map(\.active), [true])

        await api.completeActionRequest(1)
        await api.waitForActionCount(2)
        await api.completeActionRequest(2)
        await add.value
        await remove.value

        let actions = await api.actions
        XCTAssertEqual(actions.map(\.active), [true, false])
    }

    func testInvalidActionCredentialClearsMatchingEnrollment() async {
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(
            apiClient: SignalAPISpy(actionError: ForumIndexAPIError.invalidBearerToken),
            tokenStore: tokens
        )

        await store.reportAction(topicID: 7, action: "read", active: true)

        XCTAssertFalse(store.isEnrolled)
        XCTAssertNil(tokens.token)
    }

    func testStaleActionRejectionDoesNotClearReplacementEnrollment() async {
        let api = SignalAPISpy(
            enrollmentToken: "new-token",
            actionError: ForumIndexAPIError.invalidBearerToken,
            pausesAction: true
        )
        let tokens = MemorySignalTokenStore(token: "old-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)

        let oldAction = Task { await store.reportAction(topicID: 7, action: "read", active: true) }
        await api.waitForActionRequest()
        store.removeEnrollment()
        await store.enroll(displayName: "Penar", deviceName: "iPhone")
        await api.completeActionRequest()
        await oldAction.value

        XCTAssertTrue(store.isEnrolled)
        XCTAssertEqual(tokens.token, "new-token")
    }

    func testOptOutRevokesBeforeClearingLocalEnrollment() async {
        let api = SignalAPISpy()
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)

        await store.optOut()

        let revokedTokens = await api.revokedTokens
        XCTAssertEqual(revokedTokens, ["raw-token"])
        XCTAssertFalse(store.isEnrolled)
        XCTAssertNil(tokens.token)
        XCTAssertNil(store.contributionError)
    }

    func testFailedOptOutKeepsEnrollmentAndShowsError() async {
        let api = SignalAPISpy(revokeError: TestError.failed)
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)

        await store.optOut()

        XCTAssertTrue(store.isEnrolled)
        XCTAssertEqual(tokens.token, "raw-token")
        XCTAssertEqual(store.contributionError, "Couldn’t opt out. Try again.")
    }

    func testInvalidCredentialDuringOptOutStillClearsEnrollment() async {
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(
            apiClient: SignalAPISpy(revokeError: ForumIndexAPIError.invalidBearerToken),
            tokenStore: tokens
        )

        await store.optOut()

        XCTAssertFalse(store.isEnrolled)
        XCTAssertNil(tokens.token)
    }

    func testBusyStatePreventsDuplicateOptOut() async {
        let api = SignalAPISpy(pausesRevoke: true)
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        let first = Task { await store.optOut() }
        await api.waitForRevokeRequest()
        XCTAssertTrue(store.isEnrolling)
        await store.optOut()
        let revokedBeforeCompletion = await api.revokedTokens
        XCTAssertEqual(revokedBeforeCompletion, ["raw-token"])
        await api.completeRevokeRequest()
        await first.value

        XCTAssertFalse(store.isEnrolling)
        XCTAssertFalse(store.isEnrolled)
    }

    func testReadSkipsEligibilityRefreshOnceForYouIsEligible() async {
        let api = SignalAPISpy(status: .init(
            publicID: "abc", displayName: "Reader", deviceName: "Mac",
            deviceVerified: false, trusted: false, readCount: 21, forYouEligible: true
        ))
        let store = makeStore(apiClient: api, tokenStore: MemorySignalTokenStore(token: "raw-token"))

        await store.reportAction(topicID: 1, action: "read", active: true)
        await store.reportAction(topicID: 2, action: "read", active: true)
        await store.reportAction(topicID: 3, action: "read", active: true)

        XCTAssertTrue(store.forYouEligible)
        let statusTokens = await api.statusTokens
        XCTAssertEqual(statusTokens.count, 1)
    }

    func testCachedForYouEligibilityPersistsAcrossLaunchesAndClearsOnOptOut() async {
        let api = SignalAPISpy(status: .init(
            publicID: "abc", displayName: "Reader", deviceName: "Mac",
            deviceVerified: false, trusted: false, readCount: 25, forYouEligible: true
        ))
        let tokens = MemorySignalTokenStore(token: "raw-token")
        let store = makeStore(apiClient: api, tokenStore: tokens)
        XCTAssertFalse(store.hasCachedForYouEligibility)

        await store.refreshInstallation()
        XCTAssertTrue(store.hasCachedForYouEligibility)
        XCTAssertTrue(store.forYouEligible)

        let relaunched = makeStore(apiClient: api, tokenStore: tokens)
        XCTAssertTrue(relaunched.hasCachedForYouEligibility)
        XCTAssertTrue(relaunched.forYouEligible)

        await relaunched.optOut()
        XCTAssertFalse(relaunched.hasCachedForYouEligibility)
        XCTAssertFalse(relaunched.forYouEligible)
    }
}

private final class MemorySignalTokenStore: SignalTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storedToken: String?

    init(token: String? = nil) { storedToken = token }

    var token: String? { lock.withLock { storedToken } }
    func readToken() throws -> String? { token }
    func saveToken(_ token: String) throws { lock.withLock { storedToken = token } }
    func deleteToken() throws { lock.withLock { storedToken = nil } }
    func deleteToken(matching token: String) throws -> Bool {
        lock.withLock {
            guard storedToken == token else { return false }
            storedToken = nil
            return true
        }
    }
}

private actor SignalAPISpy: SignalAPIClientProtocol {
    struct Enrollment: Equatable {
        let displayName: String
        let deviceName: String
        let deviceCheckToken: String?
    }
    struct Request: Equatable {
        let topicID: Int
        let value: Int
        let token: String
    }
    struct ActionRequest: Equatable {
        let topicID: Int
        let action: String
        let active: Bool
        let token: String
    }
    struct DeviceNameUpdate: Equatable {
        let deviceName: String
        let token: String
    }

    private let status: SignalInstallation
    private let statusError: ForumIndexAPIError?
    private let updateError: ForumIndexAPIError?
    private let pausesStatus: Bool
    private let enrollmentToken: String
    private let enrollmentError: (any Error)?
    private let actionError: (any Error)?
    private let revokeError: (any Error)?
    private let pausesAction: Bool
    private let pausesRevoke: Bool
    private(set) var feedbackTokens: [String?] = []
    private(set) var inviteCodes: [String] = []
    private(set) var enrollments: [Enrollment] = []
    private(set) var statusTokens: [String] = []
    private(set) var deviceNameUpdates: [DeviceNameUpdate] = []
    private(set) var signals: [Request] = []
    private(set) var actions: [ActionRequest] = []
    private(set) var submittedForums: [(url: String, token: String)] = []
    private(set) var revokedTokens: [String] = []
    private var signalContinuations: [Int: CheckedContinuation<Void, any Error>] = [:]
    private var signalWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
    private var statusContinuation: CheckedContinuation<Void, Never>?
    private var statusWaiters: [CheckedContinuation<Void, Never>] = []
    private var actionContinuations: [Int: CheckedContinuation<Void, Never>] = [:]
    private var actionWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
    private var revokeContinuation: CheckedContinuation<Void, Never>?
    private var revokeWaiters: [CheckedContinuation<Void, Never>] = []

    init(status: SignalInstallation = .init(
        publicID: "A7K-29Q", displayName: "Penar", deviceName: "iPhone", deviceVerified: true, trusted: false
    ), statusError: ForumIndexAPIError? = nil, updateError: ForumIndexAPIError? = nil, pausesStatus: Bool = false,
       enrollmentToken: String = "raw-token", enrollmentError: (any Error)? = nil,
       actionError: (any Error)? = nil, revokeError: (any Error)? = nil,
       pausesAction: Bool = false, pausesRevoke: Bool = false) {
        self.status = status
        self.statusError = statusError
        self.updateError = updateError
        self.pausesStatus = pausesStatus
        self.enrollmentToken = enrollmentToken
        self.enrollmentError = enrollmentError
        self.actionError = actionError
        self.revokeError = revokeError
        self.pausesAction = pausesAction
        self.pausesRevoke = pausesRevoke
    }

    func enrollForSignals(inviteCode: String) async throws -> String {
        inviteCodes.append(inviteCode)
        return "raw-token"
    }

    func createInstallation(displayName: String, deviceName: String, deviceCheckToken: String?) async throws -> SignalEnrollment {
        enrollments.append(.init(displayName: displayName, deviceName: deviceName, deviceCheckToken: deviceCheckToken))
        if let enrollmentError { throw enrollmentError }
        return SignalEnrollment(token: enrollmentToken, installation: status)
    }

    func fetchInstallation(bearerToken: String) async throws -> SignalInstallation {
        statusTokens.append(bearerToken)
        statusWaiters.forEach { $0.resume() }
        statusWaiters.removeAll()
        if pausesStatus {
            await withCheckedContinuation { statusContinuation = $0 }
        }
        if let statusError { throw statusError }
        return status
    }

    func updateInstallation(deviceName: String, bearerToken: String) async throws -> SignalInstallation {
        if let updateError { throw updateError }
        deviceNameUpdates.append(.init(deviceName: deviceName, token: bearerToken))
        return SignalInstallation(
            publicID: status.publicID,
            displayName: status.displayName,
            deviceName: deviceName,
            deviceVerified: status.deviceVerified,
            trusted: status.trusted
        )
    }

    func updateDisplayName(_ displayName: String, bearerToken: String) async throws -> SignalInstallation {
        if let updateError { throw updateError }
        return SignalInstallation(
            publicID: status.publicID, displayName: displayName, deviceName: status.deviceName,
            deviceVerified: status.deviceVerified, trusted: status.trusted,
            readCount: status.readCount, forYouEligible: status.forYouEligible
        )
    }

    func waitForStatusRequest() async {
        guard statusTokens.isEmpty else { return }
        await withCheckedContinuation { statusWaiters.append($0) }
    }

    func completeStatusRequest() {
        statusContinuation?.resume()
        statusContinuation = nil
    }

    func setSignal(topicID: Int, value: Int, bearerToken: String) async throws {
        signals.append(.init(topicID: topicID, value: value, token: bearerToken))
        let number = signals.count
        let ready = signalWaiters.filter { $0.0 <= number }
        signalWaiters.removeAll { $0.0 <= number }
        ready.forEach { $0.1.resume() }
        try await withCheckedThrowingContinuation { signalContinuations[number] = $0 }
    }

    func reportAction(topicID: Int, action: String, active: Bool, bearerToken: String) async throws {
        actions.append(.init(topicID: topicID, action: action, active: active, token: bearerToken))
        let number = actions.count
        let ready = actionWaiters.filter { $0.0 <= number }
        actionWaiters.removeAll { $0.0 <= number }
        ready.forEach { $0.1.resume() }
        if pausesAction { await withCheckedContinuation { actionContinuations[number] = $0 } }
        if let actionError { throw actionError }
    }

    func submitFeedback(_ submission: FeedbackSubmission, bearerToken: String) async throws {
        feedbackTokens.append(bearerToken)
        if let actionError { throw actionError }
    }

    func submitForum(url: String, bearerToken: String) async throws {
        submittedForums.append((url, bearerToken))
    }

    func revokeInstallation(bearerToken: String) async throws {
        revokedTokens.append(bearerToken)
        revokeWaiters.forEach { $0.resume() }
        revokeWaiters.removeAll()
        if pausesRevoke { await withCheckedContinuation { revokeContinuation = $0 } }
        if let revokeError { throw revokeError }
    }

    func waitForActionRequest() async {
        await waitForActionCount(1)
    }

    func waitForActionCount(_ count: Int) async {
        guard actions.count < count else { return }
        await withCheckedContinuation { actionWaiters.append((count, $0)) }
    }

    func completeActionRequest(_ number: Int = 1) {
        actionContinuations.removeValue(forKey: number)?.resume()
    }

    func waitForRevokeRequest() async {
        guard revokedTokens.isEmpty else { return }
        await withCheckedContinuation { revokeWaiters.append($0) }
    }

    func completeRevokeRequest() {
        revokeContinuation?.resume()
        revokeContinuation = nil
    }

    func waitForSignalCount(_ count: Int) async {
        guard signals.count < count else { return }
        await withCheckedContinuation { signalWaiters.append((count, $0)) }
    }

    func completeSignal(_ number: Int) {
        signalContinuations.removeValue(forKey: number)?.resume()
    }

    func failSignal(_ number: Int, error: any Error = TestError.failed) {
        signalContinuations.removeValue(forKey: number)?.resume(throwing: error)
    }

}

private enum TestError: Error { case failed }
