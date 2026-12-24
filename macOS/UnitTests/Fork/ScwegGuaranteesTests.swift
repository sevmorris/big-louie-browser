//
//  ScwegGuaranteesTests.swift
//
//  Copyright © 2026 Big Louie Browser contributors.
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//  http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

// FORK(seven): the promises Big Louie makes, checked from outside the patches that keep them:
// no AI, no telemetry, no feedback or crash reports, updates only from this fork. Upstream has no such file, so a rebase
// never conflicts here, and a rebase that adds an AI flag or loses a patch fails this class.

import AIChat
import Combine
import Common
import Crashes
import CrashReportingShared
import FeatureFlags_macOS
import OHHTTPStubs
import OHHTTPStubsSwift
@_spi(Testing) import Persistence
import PrivacyConfig
import PrivacyConfigTestsUtils
import WebKit
import XCTest
@testable import BrowserServicesKit
@testable import CrashReporting
@testable import DDGSync
@testable import DuckDuckGo_Privacy_Browser
@testable import PixelKit
@testable import Subscription
@testable import WideEvent

final class ScwegGuaranteesTests: XCTestCase {

    /// Holds this test's scratch defaults: a suite named by a path in here leaves nothing in
    /// ~/Library/Preferences.
    private var scratchFolder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        scratchFolder = FileManager.default.temporaryDirectory.appendingPathComponent("scweg-guarantees-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratchFolder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        HTTPStubs.removeAllStubs()
        try FileManager.default.removeItem(at: scratchFolder)
        scratchFolder = nil
        try super.tearDownWithError()
    }

    // MARK: - No AI

    /// Every Duck.ai flag, including ones a rebase adds, resolves as disabled and can't be
    /// turned on from remote config or the debug menu. A failure names a flag that belongs in
    /// `FeatureFlag.scwegForcedOff`.
    func testEveryAIFlagIsForcedOff() {
        let aiFlags = FeatureFlag.allCases.filter { $0.category == .duckAI || $0.rawValue.hasPrefix("aiChat") }
        XCTAssertFalse(aiFlags.isEmpty)

        for flag in aiFlags {
            XCTAssertTrue(Self.isForcedOff(flag), "\(flag.rawValue) is an AI flag that isn't forced off: add it to FeatureFlag.scwegForcedOff")
        }
    }

    /// The nudge and service flags on the approved kill list stay forced off after a rebase.
    func testKilledNudgeFlagsAreForcedOff() {
        let killed: [FeatureFlag] = [
            .firstTimeQuitSurvey,
            .contextualOnboarding,
            .winBackOffer,
            .blackFridayCampaign,
            .defaultBrowserWinBackPromo,
            .declaredAgeRange,
            .freemiumDBP,
            .cookiePopupOptInDialog,
            .passwordManagerExtensionPromos,
            .newSyncEntryPoints,
            .offlineGames,
            .onboardingSearchOrChat
        ]

        for flag in killed {
            XCTAssertTrue(Self.isForcedOff(flag), "\(flag.rawValue) should be forced off (FeatureFlag.scwegForcedOff)")
        }
    }

    /// The AI master switch is off, ignores a stored "on" and can't be turned on.
    func testAIMasterSwitchStaysOff() {
        let defaults = scratchDefaults()

        defaults.set(true, forKey: "aichat.enabled")
        var storage = DefaultAIChatPreferencesStorage(userDefaults: defaults, notificationCenter: NotificationCenter())
        XCTAssertFalse(storage.isAIFeaturesEnabled)

        storage.isAIFeaturesEnabled = true
        XCTAssertFalse(storage.isAIFeaturesEnabled)

        var published: [Bool] = []
        let cancellable = storage.isAIFeaturesEnabledPublisher.sink { published.append($0) }
        cancellable.cancel()
        XCTAssertEqual(published, [false])
    }

    /// Nothing asks duck.ai which models it has. Upstream does whenever a New Tab Page opens, AI off or not.
    @MainActor
    func testDuckAiModelsAreNeverRequested() {
        XCTAssertTrue(AIChatModelsService.scwegRequestsNoModels)

        let failed = expectation(description: "The request was refused")
        assertNoRequests {
            Task {
                do {
                    _ = try await AIChatModelsService().fetchModels()
                    XCTFail("The models were fetched")
                } catch {
                    failed.fulfill()
                }
            }
        }
        wait(for: [failed], timeout: 1)
    }

    // MARK: - No telemetry

    /// Even with PixelKit out of dry run, the app's request handler sends nothing. Dry run itself,
    /// the first lock, is `sendsNoPixels`.
    @MainActor
    func testPixelsAreNeverSent() {
        XCTAssertTrue(AppDelegate.sendsNoPixels)

        let original = PixelKit.shared
        defer {
            if let original { PixelKit.setSharedForTesting(pixelKit: original) } else { PixelKit.tearDown() }
        }
        AppDelegate.setUpPixelKit(dryRun: false, isInternalUser: false, defaults: scratchDefaults())

        let completed = expectation(description: "The pixel completed")
        assertNoRequests {
            PixelKit.fire(GeneralPixel.duckPlayerContingencySettingsDisplayed, frequency: .standard) { _, _ in completed.fulfill() }
        }
        wait(for: [completed], timeout: 5)
    }

    /// A wide event made the way the app makes them completes without a request.
    func testWideEventsAreNeverSent() {
        let wideEvent = WideEvent(storage: WideEventUserDefaultsStorage(userDefaults: scratchDefaults()),
                                  failureEventMapping: nil,
                                  featureFlagProvider: NoWideEventFlags())
        let data = GuaranteeWideEventData()

        assertNoRequests {
            wideEvent.startFlow(data)
            wideEvent.completeFlow(data, status: .success)
        }
    }

    /// Loading statistics and searching ask for no install or retention ATB, and none is stored.
    @MainActor
    func testATBIsNeverRequested() {
        let store = MockStatisticsStore()
        let loader = StatisticsLoader(statisticsStore: store,
                                      attributionPixelHandler: MockAttributionsPixelHandler(),
                                      dockCustomization: DockCustomizerMock())

        assertNoRequests {
            loader.load()
            loader.refreshRetentionAtbOnNavigation(isSearch: true, isDuckAI: false)
            loader.refreshRetentionAtbOnNavigation(isSearch: false, isDuckAI: false)
        }
        XCTAssertNil(store.atb)

        // A profile that has an ATB from somewhere sends no retention request with it.
        store.atb = "v1-1"
        XCTAssertTrue(store.hasInstallStatistics)
        assertNoRequests {
            loader.load()
            loader.refreshRetentionAtbOnNavigation(isSearch: true, isDuckAI: false)
            loader.refreshRetentionAtbOnNavigation(isSearch: false, isDuckAI: false)
            loader.refreshRetentionAtbOnDuckAiPromptSubmition()
        }
    }

    /// The button on the Chrome Web Store says "Add to Big Louie", without DuckDuckGo's logo (scripts/scweg_patch_web_pages.py).
    func testChromeWebStoreButtonNamesBigLouie() throws {
        let bundle = try XCTUnwrap(Bundle.main.url(forResource: "ContentScopeScripts_ContentScopeScripts", withExtension: "bundle"))
        let source = try String(contentsOf: bundle.appendingPathComponent("Contents/Resources/contentScopeIsolated.js"), encoding: .utf8)
        XCTAssertTrue(source.contains("\"install\":\"Add to Big Louie\""))
        XCTAssertFalse(source.contains("\"install\":\"Add to DuckDuckGo\""))
        // The logos' own orange circles, there and on YouTube's skip button.
        XCTAssertFalse(source.contains("d=\"M12 22c5.523 0 10-4.477 10-10S17.523 2 12 2 2 6.477 2 12s4.477 10 10 10\""))
        XCTAssertFalse(source.contains("id=\"Icon Left\""))
    }

    /// Nothing the app counts goes into a file DuckDuckGo's own app reads: installed side by side,
    /// that app would send it.
    func testTelemetryStoresAreNotSharedWithDuckDuckGo() {
        for name in [WideEventUserDefaultsStorage.suiteName, AdClickAttributionCounterStore.suiteName, FailedCompilationsStore.suiteName] {
            XCTAssertFalse(name.hasPrefix("com.duckduckgo."), "\(name) is shared with DuckDuckGo's app")
        }
    }

    /// Remote messages (cards and surveys) are never fetched.
    func testRemoteMessagesAreNeverFetched() {
        XCTAssertTrue(RemoteMessagingClient.showsNoRemoteMessages)
    }

    // MARK: - No feedback or reports

    /// Feedback isn't sent, but the caller still hears that it finished. Upstream sends none from a
    /// DEBUG build, which this is, so the switch is checked too.
    func testFeedbackIsNeverSent() {
        XCTAssertTrue(FeedbackSender.sendsNoFeedback)

        let completed = expectation(description: "Feedback completed")
        assertNoRequests {
            FeedbackSender().sendFeedback(Feedback(category: .other, comment: "test", appVersion: "1", osVersion: "1")) { completed.fulfill() }
        }
        wait(for: [completed], timeout: 1)
    }

    /// A failed import offers Done alone, not Submit Report.
    @MainActor
    func testFailedImportOffersNoReport() {
        let error = DataImportViewModel.TestImportError(action: .bookmarks, errorType: .dataCorrupted)
        let model = DataImportViewModel(importSource: .chrome, screen: .summary([.bookmarks: .failure(error)]), syncFeatureVisibility: .hide)

        XCTAssertEqual(model.buttons, [.done])
    }

    /// The tab-crash page has no link to a report that would never be sent.
    func testTabCrashPageOffersNoReport() {
        let html = ErrorPageHTMLFactory.html(for: WKError(.webContentProcessTerminated), themeName: .default)

        XCTAssertFalse(html.contains("window.configureErrorPageLink({"))
        XCTAssertFalse(html.contains(URL.errorPageReportBrokenSite.absoluteString))
    }

    /// Help > Report a Problem opens this fork's form on GitHub, not DuckDuckGo's, and the names it fills in
    /// are the form's own.
    @MainActor
    func testReportAProblemOpensThisForksForm() throws {
        let url = URL.scwegReportProblem()
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "github.com")
        XCTAssertEqual(components.path, "/sevmorris/big-louie-browser/issues/new")

        var query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let template = try XCTUnwrap(query.removeValue(forKey: "template"))
        XCTAssertEqual(Set(query.keys), ["version", "macos"])
        XCTAssertFalse(query.values.contains(""))

        var repository = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { repository.deleteLastPathComponent() }
        let form = try String(contentsOf: repository.appendingPathComponent(".github/ISSUE_TEMPLATE/\(template)"))
        for id in query.keys {
            XCTAssertTrue(form.contains("    id: \(id)\n"), "The form has no field with the id \(id)")
        }

        let item = try XCTUnwrap(NSApp.mainMenuTyped.sendFeedbackMenuItem)
        XCTAssertEqual(item.action, #selector(AppDelegate.openScwegProblemReport))
        XCTAssertFalse(item.isHidden)
    }

    /// duck.ai asks for the microphone like any other site, and the answer can be changed in the site's
    /// permissions. Upstream grants it without asking and hides it there.
    func testDuckAiIsNotGrantedTheMicrophone() throws {
        let host = try XCTUnwrap(URL.duckAi.host)

        XCTAssertNil(DuckAiVoiceChatPermissionOverride().decision(forDomain: host, permissionType: .microphone))
        XCTAssertTrue(PermissionType.microphone.isUserEditable(forDomain: host))
    }

    /// The page for a crashed tab or a site that can't be loaded has no DuckDuckGo logo. The build
    /// takes it out of the bundled page (scripts/scweg_patch_web_pages.py).
    func testErrorPagesShowNoDuckDuckGoLogo() {
        for code in [WKError.Code.webContentProcessTerminated, .unknown] {
            let html = ErrorPageHTMLFactory.html(for: WKError(code), themeName: .default)

            XCTAssertTrue(html.contains("error-container"), "The error page didn't load")
            XCTAssertFalse(html.contains("<img"), "The error page shows an image: is the logo back?")
            XCTAssertFalse(html.contains("alt=\"DuckDuckGo\""))
        }
    }

    /// Nor does the YouTube ad blocking popover, and no setting says that errors are reported.
    func testYouTubeAdBlockingOffersNoReport() {
        XCTAssertFalse(YouTubeAdBlockViewModel.scwegOffersBreakageReport)
        XCTAssertFalse(YouTubeAdBlockingPreferences.scwegShowsReportingDisclosures)
    }

    // MARK: - No DuckDuckGo account services

    /// Sync stays unavailable, and Email Protection off, with every feature on in the config.
    func testSyncAndEmailProtectionStayOff() {
        let config = MockPrivacyConfiguration()
        config.isFeatureEnabledCheck = { _, _ in true }
        config.isSubfeatureEnabledCheck = { _, _ in true }

        XCTAssertEqual(SyncFeatureFlags(privacyConfig: config), .unavailable)

        let toggles = ContentScopeFeatureToggles.supportedFeaturesOnMacOS(config)
        XCTAssertFalse(toggles.emailProtection)
        XCTAssertFalse(toggles.emailProtectionIncontextSignup)
    }

    /// Nothing asks Apple's App Store for DuckDuckGo's subscriptions. Upstream does at every launch.
    @MainActor
    func testSubscriptionProductsAreNeverRequested() async {
        final class CountingProductFetcher: ProductFetching {
            private(set) var requests = 0
            func products(for identifiers: [String]) async throws -> [StoreProduct] {
                requests += 1
                return []
            }
        }
        struct NoFeatures: SubscriptionFeatureMappingCache {
            func subscriptionTierFeatures(for subscriptionIdentifiers: [String]) async throws -> [String: [TierFeature]] { [:] }
        }

        let fetcher = CountingProductFetcher()
        let manager = DefaultStorePurchaseManager(subscriptionFeatureMappingCache: NoFeatures(), productFetcher: fetcher)
        await manager.updateAvailableProducts()

        XCTAssertTrue(DefaultStorePurchaseManager.scwegSellsNothing)
        XCTAssertEqual(fetcher.requests, 0)
    }

    // MARK: - No crash reports

    /// Starting the crash reporter reads nothing, records nothing, asks nothing and sends nothing.
    /// Upstream's reporter stores its first check date on the first start, so an empty store
    /// afterwards shows it returned at once.
    func testCrashReporterDoesNothing() async {
        let store = MockThrowingKeyValueStore()
        var pixels = 0
        var prompts = 0

        let reporter = CrashReportingFactory.instantiate(
            internalUserDecider: MockInternalUserDecider(),
            keyValueStore: store,
            crashReportSender: RecordingCrashReportSender(platform: .macOS, pixelEvents: nil),
            crashSenderPixelEvents: nil,
            fireCrashPixel: { _, _, _ in pixels += 1 },
            fireFailedToReadContentsPixel: { pixels += 1 },
            promptForConsent: { _ in prompts += 1; return true }
        )
        await reporter.start()

        XCTAssertTrue(store.underlyingDict.isEmpty, "The crash reporter stored \(store.underlyingDict.keys.sorted())")
        XCTAssertEqual(pixels, 0)
        XCTAssertEqual(prompts, 0)
        XCTAssertEqual(RecordingCrashReportSender.sends, 0)
    }

    // MARK: - Updates only from this fork

    /// The app reads its update feed from this repository's latest release and trusts only the
    /// scweg key, never DuckDuckGo's feed or keys.
    func testUpdatesComeOnlyFromThisFork() {
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertEqual(info["SUFeedURL"] as? String, "https://github.com/sevmorris/big-louie-browser/releases/latest/download/appcast.xml")
        XCTAssertEqual(info["SUPublicEDKey"] as? String, "EQHf+RYCqhNecNUA5hTKg07L8BrV3MqqPFaeGec4kO8=")
    }

    /// The update feed has to be signed. Both keys or neither: Sparkle's updater doesn't start with only
    /// the first, and then no installed copy could ever update.
    func testUpdateFeedMustBeSigned() {
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertEqual(info["SURequireSignedFeed"] as? Bool, true)
        XCTAssertEqual(info["SUVerifyUpdateBeforeExtraction"] as? Bool, true)
    }

    /// The update-available popover isn't held back by upstream's 48-hour prompt ramp.
    func testUpdatePromptRampIsForcedOff() {
        XCTAssertTrue(Self.isForcedOff(.moreProminentUpdates), "moreProminentUpdates should be forced off (FeatureFlag.scwegForcedOff)")
    }

    // MARK: - Helpers

    private func scratchDefaults() -> UserDefaults {
        UserDefaults(suiteName: scratchFolder.appendingPathComponent(UUID().uuidString).path)!
    }

    /// Runs `action` and fails if any request to a DuckDuckGo host starts within a second. The stub
    /// answers such a request itself, so a failing test sends nothing either.
    private func assertNoRequests(file: StaticString = #filePath, line: UInt = #line, _ action: () -> Void) {
        let requested = expectation(description: "No request to DuckDuckGo")
        requested.isInverted = true
        requested.assertForOverFulfill = false
        var urls: [URL] = []
        let lock = NSLock()
        stub(condition: { request in
            guard let url = request.url, let host = url.host, host == "duckduckgo.com" || host.hasSuffix(".duckduckgo.com") || host == "duck.ai" else { return false }
            lock.withLock { urls.append(url) }
            requested.fulfill()
            return true
        }, response: { _ in
            HTTPStubsResponse(data: Data(), statusCode: 200, headers: nil)
        })

        action()
        wait(for: [requested], timeout: 1)
        lock.withLock {
            XCTAssertTrue(urls.isEmpty, "Requested \(urls)", file: file, line: line)
        }
    }

    private static func isForcedOff(_ flag: FeatureFlag) -> Bool {
        guard case .disabled = flag.source, case .disabled = flag.defaultValue else { return false }
        return !flag.supportsLocalOverriding
    }
}

private struct NoWideEventFlags: WideEventFeatureFlagProviding {
    func isEnabled(_ flag: WideEventFeatureFlag) -> Bool { false }
}

private final class GuaranteeWideEventData: WideEventData {
    static let metadata = WideEventMetadata(pixelName: "scweg-guarantee",
                                            featureName: "scweg-guarantee",
                                            mobileMetaType: "ios-scweg-guarantee",
                                            desktopMetaType: "macos-scweg-guarantee",
                                            version: "1.0.0")

    var errorData: WideEventErrorData?
    var contextData = WideEventContextData()
    var appData = WideEventAppData()
    var globalData = WideEventGlobalData(platform: "macOS", sampleRate: 1)

    func jsonParameters() -> [String: Encodable] { [:] }
}

private final class RecordingCrashReportSender: CrashReportSending {
    static var sends = 0

    let pixelEvents: EventMapping<CrashReportSenderEvent>?

    init(platform: CrashCollectionPlatform, pixelEvents: EventMapping<CrashReportSenderEvent>?) {
        self.pixelEvents = pixelEvents
    }

    func send(_ crashReportData: Data, crcid: String?) async -> (result: Result<Data?, Error>, response: HTTPURLResponse?) {
        Self.sends += 1
        return (.success(nil), nil)
    }

    func send(_ crashReportData: Data, crcid: String?, completion: @escaping (_ result: Result<Data?, Error>, _ response: HTTPURLResponse?) -> Void) {
        Self.sends += 1
        completion(.success(nil), nil)
    }
}
