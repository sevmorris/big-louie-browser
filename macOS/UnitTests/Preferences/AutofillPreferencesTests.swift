//
//  AutofillPreferencesTests.swift
//
//  Copyright © 2022 DuckDuckGo. All rights reserved.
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

import XCTest
@testable import DuckDuckGo_Privacy_Browser

class AutofillPreferencesTests: XCTestCase {

    func testThatAutoLockThresholdDefaultsTo15Minutes() throws {
        let statisticsStore = MockStatisticsStore()
        statisticsStore.autoLockThreshold = nil

        let preferences = AutofillPreferences(statisticsStore: statisticsStore)

        XCTAssertEqual(preferences.autoLockThreshold, .fifteenMinutes)
    }

    func testWhenShouldAutoLockLoginsIsChangedThenNotificationIsSent() throws {
        let preferences = AutofillPreferences(statisticsStore: MockStatisticsStore())

        _ = expectation(forNotification: .autofillAutoLockSettingsDidChange, object: nil)
        preferences.isAutoLockEnabled.toggle()

        waitForExpectations(timeout: 0.1, handler: nil)
    }

    // MARK: - Password Manager Transition

    func testWhenWebExtensionsAreSupported_ThenDuckDuckGoCannotSwitchToBitwarden() {
        XCTAssertEqual(PasswordManager.duckduckgo.transitioned(to: .bitwarden, webExtensionsSupported: true), .duckduckgo)
    }

    func testWhenWebExtensionsAreSupported_ThenBitwardenCanSwitchToDuckDuckGo() {
        XCTAssertEqual(PasswordManager.bitwarden.transitioned(to: .duckduckgo, webExtensionsSupported: true), .duckduckgo)
    }

    func testWhenWebExtensionsAreSupported_ThenBitwardenStaysBitwarden() throws {
        try XCTSkipIf(true, "FORK(seven): Big Louie has no Bitwarden app integration (PasswordManager.scwegOffersNativeBitwarden)")
        XCTAssertEqual(PasswordManager.bitwarden.transitioned(to: .bitwarden, webExtensionsSupported: true), .bitwarden)
    }

    func testWhenWebExtensionsAreNotSupported_ThenDuckDuckGoCanSwitchToBitwarden() throws {
        try XCTSkipIf(true, "FORK(seven): Big Louie has no Bitwarden app integration (PasswordManager.scwegOffersNativeBitwarden)")
        XCTAssertEqual(PasswordManager.duckduckgo.transitioned(to: .bitwarden, webExtensionsSupported: false), .bitwarden)
    }

    func testWhenWebExtensionsAreNotSupported_ThenBitwardenCanSwitchToDuckDuckGo() {
        XCTAssertEqual(PasswordManager.bitwarden.transitioned(to: .duckduckgo, webExtensionsSupported: false), .duckduckgo)
    }

    // FORK(seven): Big Louie has no Bitwarden app integration, whether or not web extensions are supported

    func testScwegNeverSwitchesToBitwarden() {
        for webExtensionsSupported in [true, false] {
            XCTAssertEqual(PasswordManager.duckduckgo.transitioned(to: .bitwarden, webExtensionsSupported: webExtensionsSupported), .duckduckgo)
            XCTAssertEqual(PasswordManager.bitwarden.transitioned(to: .bitwarden, webExtensionsSupported: webExtensionsSupported), .duckduckgo)
        }
    }

    func testScwegReadsASavedBitwardenChoiceAsDuckDuckGo() {
        // The unit-test run's own defaults suite, not the app's real domain (UserDefaultsWrapper.sharedDefaults)
        let defaults = UserDefaultsWrapper<Any>.sharedDefaults
        let key = UserDefaultsWrapper<Any>.DefaultsKey.selectedPasswordManager.rawValue
        let previous = defaults.object(forKey: key)
        defer { defaults.set(previous, forKey: key) }
        defaults.set(PasswordManager.bitwarden.rawValue, forKey: key)

        XCTAssertEqual(AutofillPreferences(statisticsStore: MockStatisticsStore()).passwordManager, .duckduckgo)
    }
}
