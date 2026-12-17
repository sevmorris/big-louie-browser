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
// no AI, no crash reports, updates only from this fork. Upstream has no such file, so a rebase
// never conflicts here, and a rebase that adds an AI flag or loses a patch fails this class.

import AIChat
import Combine
import Common
import Crashes
import CrashReportingShared
import FeatureFlags_macOS
@_spi(Testing) import Persistence
import PrivacyConfig
import XCTest
@testable import CrashReporting
@testable import DuckDuckGo_Privacy_Browser

final class ScwegGuaranteesTests: XCTestCase {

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
            .onboardingSearchOrChat
        ]

        for flag in killed {
            XCTAssertTrue(Self.isForcedOff(flag), "\(flag.rawValue) should be forced off (FeatureFlag.scwegForcedOff)")
        }
    }

    /// The AI master switch is off, ignores a stored "on" and can't be turned on.
    func testAIMasterSwitchStaysOff() {
        let suiteName = "scweg-guarantees-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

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

    /// The update-available popover isn't held back by upstream's 48-hour prompt ramp.
    func testUpdatePromptRampIsForcedOff() {
        XCTAssertTrue(Self.isForcedOff(.moreProminentUpdates), "moreProminentUpdates should be forced off (FeatureFlag.scwegForcedOff)")
    }

    // MARK: - Helpers

    private static func isForcedOff(_ flag: FeatureFlag) -> Bool {
        guard case .disabled = flag.source, case .disabled = flag.defaultValue else { return false }
        return !flag.supportsLocalOverriding
    }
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
