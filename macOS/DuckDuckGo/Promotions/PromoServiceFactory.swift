//
//  PromoServiceFactory.swift
//
//  Copyright © 2026 DuckDuckGo. All rights reserved.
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

import AppKitExtensions

import AppKit
import Combine
import Persistence

struct PromoServiceFactory {
    static var includeTestPromos: Bool {
        let buildType = StandardApplicationBuildType()
        return buildType.isDebugBuild || buildType.isReviewBuild
    }

    @MainActor
    static func makePromoService(dependencies: PromoDependencies) -> PromoService {
        let promos = makeAllPromos(dependencies: dependencies)
        let stateQueue = DispatchQueue(label: "com.duckduckgo.promoService.state")
        let historyStore = PromoHistoryStore(store: dependencies.keyValueStore, queue: stateQueue)

        let dateProvider: () -> Date
        let resetDebugDate: (() -> Void)?
        let buildType = StandardApplicationBuildType()
        if buildType.isDebugBuild || buildType.isReviewBuild {
            let debugSimulatedDateStore = DebugSimulatedDateStore(keyValueStore: dependencies.keyValueStore)
            dateProvider = { debugSimulatedDateStore.simulatedDate ?? Date() }
            resetDebugDate = { debugSimulatedDateStore.reset() }
        } else {
            dateProvider = Date.init
            resetDebugDate = nil
        }

        return PromoService(
            promos: promos,
            historyStore: historyStore,
            triggerPublisher: PromoTrigger.triggerPublisher,
            initialExternalActivation: dependencies.isExternallyActivated,
            isOnboardingCompletedProvider: dependencies.isOnboardingCompletedProvider,
            stateQueue: stateQueue,
            dateProvider: dateProvider,
            resetDebugDate: resetDebugDate
        )
    }

    // FORK(seven): Big Louie's approved kill list (FORK.md). Promos the queue shows itself are
    // dropped here; external promos (remote messages, Next Steps, Site not working?, the quit
    // survey, the Fire-window subscription promo) show themselves and are switched off at source.
    // Kept: session restore, update available, browser updated, cookie pop-ups blocked, sync
    // favicons, Duck Player overlay, autofill import and the empty states.
    static let scwegKilledPromoIDs: Set<String> = [
        "declared-age",
        "freemium-dbp-ntp-banner",
        "autofill-toolbar-pinning",
        "default-browser-and-dock-win-back-modal",
        "default-browser-and-dock-popover",
        "default-browser-and-dock-banner",
        "default-browser-and-dock-inactive-modal",
        "cookie-popup-protection-opt-in",
        "bookmark-toolbar",
        "autoplay-discoverability",
        "vpn-upsell-toolbar-button",
        "vpn-upsell-dot-badge",
        "sync-setup-bookmarks",
        "sync-setup-autofill",
        "bookmarks-bar-sync",
        "bookmark-added-sync",
        "extensions-password-settings",
        "extensions-import-flow",
        "extensions-passwords-empty-state",
        "extensions-address-bar",
        "extensions-autofill-dropdown"
    ]

    @MainActor
    static func makeAllPromos(dependencies: PromoDependencies) -> [Promo] {
        let orderedPromos: [Promo?] = [
            declaredAge(dependencies: dependencies),
            sessionRestore(coordinator: dependencies.sessionRestoreCoordinator),
            updateAvailable(dependencies: dependencies),
            browserUpdated(dependencies: dependencies),
            remoteMessageNewTabPage(model: dependencies.activeRemoteMessageModel),
            freemiumDBP,
            remoteMessageTabBar(model: dependencies.activeRemoteMessageModel),
            nextSteps,
            cookiePopupsBlocked(delegate: dependencies.cookiePopupsBlockedPromoDelegate),
            autofillToolbarPinning(dependencies: dependencies),
            brokenSite(coordinator: dependencies.brokenSitePromptPresentationCoordinator),
            subscriptionPromo(delegate: dependencies.subscriptionPromoDelegate),
            defaultBrowserAndDockWinBackModal(dependencies: dependencies),
            defaultBrowserAndDockPopover(service: dependencies.defaultBrowserAndDockPromptService),
            defaultBrowserAndDockBanner(service: dependencies.defaultBrowserAndDockPromptService),
            defaultBrowserAndDockInactiveModal(service: dependencies.defaultBrowserAndDockPromptService),
            cookiePopupProtectionOptIn(dependencies: dependencies),
            syncFavicons(dependencies: dependencies),
            bookmarkToolbar(dependencies: dependencies),
            autoplayDiscoverability(dependencies: dependencies),
            quitSurvey(observer: dependencies.quitSurveyPromoObserver),
            vpnUpsellToolbarButton(delegate: dependencies.vpnUpsellToolbarButtonPromoDelegate),
            vpnUpsellDotBadge(delegate: dependencies.vpnUpsellDotBadgePromoDelegate),
            duckPlayerOverlay(delegate: dependencies.duckPlayerOverlayObserver),
            autofillImport(observer: dependencies.autofillImportPromoObserver),
            syncSetupBookmarks(dependencies: dependencies),
            syncSetupAutofill(dependencies: dependencies),
            extensionsPasswordSettings(dependencies: dependencies),
            extensionsImportFlow(dependencies: dependencies),
            extensionsPasswordsEmptyState(dependencies: dependencies),
            extensionsAddressBar(dependencies: dependencies),
            extensionsAutofillDropdown(dependencies: dependencies),
            bookmarksBarSync(dependencies: dependencies),
            bookmarkAddedSync(dependencies: dependencies),
            bookmarksEmptyStateImportSync(dependencies: dependencies),
            autofillEmptyStateImportSync(dependencies: dependencies)
        ]
        var promos = orderedPromos.compactMap { $0 }
            .filter { !scwegKilledPromoIDs.contains($0.id) } // FORK(seven)

        if includeTestPromos {
            promos.append(contentsOf: testPromos)
        }

        return promos
    }
}
