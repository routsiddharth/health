import XCTest

/// End-to-end Stage 1 verification against the LOCAL Supabase stack:
/// welcome → dev login (email/password against local GoTrue) → connect →
/// HealthKit permission sheet → Today rendering live /me + /connections +
/// /timeline data.
///
/// Prerequisite: `cd backend && npx supabase start` (the test fails fast on
/// the sign-in step if the stack is down).
final class SpineFlowUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testWelcomeToTodayAgainstLocalStack() throws {
        let app = XCUIApplication()
        // Unique per-run dev user: keeps the flow deterministic (fresh
        // signup) without needing backend cleanup between runs. (For live
        // visual checks as a specific user, launch the app with
        // `-auto-signin -dev-email <email>` instead — see AppStore.)
        let stamp = Int(Date.now.timeIntervalSince1970)
        app.launchArguments = [
            "-reset-state",
            "-dev-email", "uitest-\(stamp)@healthleague.local",
            "-dev-password", "devpass123!",
        ]
        app.launch()

        // -- Welcome → sign in (signup path on first run).
        let getStarted = app.buttons["Get started"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 10), "Welcome screen should appear")
        getStarted.tap()

        // -- Connect screen appears once the session is stored.
        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(
            continueButton.waitForExistence(timeout: 15),
            "Connect screen should appear after dev login — is the local Supabase stack running?"
        )
        continueButton.tap()

        // -- HealthKit authorization sheet (system UI, in-process remote view).
        allowHealthAccess(app: app)

        // -- Today: greeting comes from /me ("Dev User" → "…, Dev.").
        let greeting = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Dev")
        ).firstMatch
        XCTAssertTrue(greeting.waitForExistence(timeout: 20), "Today greeting should show the live display name")

        // -- Sources line comes from /connections.
        let sources = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Apple Health")
        ).firstMatch
        XCTAssertTrue(sources.waitForExistence(timeout: 10), "Sources line should show the live connection")

        // -- Timeline: with no HK data seeded the meal CTA row must be there
        //    (proves /timeline returned and mapped).
        let mealCTA = app.staticTexts["Log a meal"]
        XCTAssertTrue(mealCTA.waitForExistence(timeout: 10), "Timeline should render (meal CTA present)")

        // -- Arena tab (Duels segment default): the ChallengeHero always
        //    renders, unconditionally. (Deliberately NOT asserting an empty
        //    suggested-rivals list here: suggested_rivals() matches ANY
        //    same-source user by design — "Also on Apple Health" is a real
        //    discovery mechanism, not a bug — so a from-scratch account can
        //    legitimately see a suggestion if another apple_health-connected
        //    account exists in the stack, e.g. from a sibling UI test. Route
        //    through People·Find instead, which always offers "Invite from
        //    contacts" regardless of whether suggestions are present.)
        app.buttons["Arena"].firstMatch.tap()
        let challengeHero = app.staticTexts["Challenge a friend"]
        XCTAssertTrue(challengeHero.waitForExistence(timeout: 15), "Arena·Duels should always show the ChallengeHero")
        challengeHero.tap()

        let inviteFromContacts = app.buttons["Invite from contacts"]
        XCTAssertTrue(inviteFromContacts.waitForExistence(timeout: 15), "People·Find should always offer Invite from contacts")
        inviteFromContacts.tap()
        let realCode = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "healthleague.app/i/")
        ).firstMatch
        XCTAssertTrue(realCode.waitForExistence(timeout: 15), "Invite screen should show a minted invite link")
    }

    /// Same flow with `-seed-health`: the app writes HK samples on connect,
    /// so Today's timeline must show real ingested rows (sleep + steps) —
    /// the full HK → anchored query → POST /ingest/events → GET /timeline
    /// round trip.
    @MainActor
    func testSeededHealthDataReachesTimeline() throws {
        let app = XCUIApplication()
        let stamp = Int(Date.now.timeIntervalSince1970)
        app.launchArguments = [
            "-reset-state", "-seed-health",
            "-dev-email", "uitest-seed-\(stamp)@healthleague.local",
            "-dev-password", "devpass123!",
        ]
        app.launch()

        app.buttons["Get started"].firstMatch.tap()
        let continueButton = app.buttons["Continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 15))
        continueButton.tap()

        allowHealthAccess(app: app)

        let slept = app.staticTexts["Slept"]
        XCTAssertTrue(slept.waitForExistence(timeout: 25), "Seeded sleep should ingest and render on the timeline")
        let steps = app.staticTexts["Steps"]
        XCTAssertTrue(steps.waitForExistence(timeout: 10), "Seeded steps should ingest and render on the timeline")

        // -- Sleep drill-down: live B3 scores + stage splits, not the mock.
        slept.tap()
        let durationLine = app.staticTexts["SLEEP SCORE · 7H 30M"]
        XCTAssertTrue(
            durationLine.waitForExistence(timeout: 15),
            "Sleep detail should compose the live 7h30m from ingested stages"
        )
        // Seed stages: 90m deep, 125m REM.
        XCTAssertTrue(app.staticTexts["1h 30m"].waitForExistence(timeout: 5), "Deep sleep from stage metadata")
        XCTAssertTrue(app.staticTexts["2h 5m"].exists, "REM from stage metadata")
    }

    /// Walks whatever variant of the Health access sheet iOS presents:
    /// "Turn On All" + "Allow"/"Done", with per-row toggles as fallback.
    @MainActor
    private func allowHealthAccess(app: XCUIApplication) {
        let sheetMarkers = [
            app.navigationBars["Health Access"],
            app.staticTexts["Health Access"],
            app.buttons["Turn On All"],
            app.staticTexts["Turn On All"],
        ]
        let deadline = Date.now.addingTimeInterval(15)
        while Date.now < deadline {
            if sheetMarkers.contains(where: { $0.exists }) { break }
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.5))
        }

        if app.buttons["Turn On All"].exists {
            app.buttons["Turn On All"].tap()
        } else if app.staticTexts["Turn On All"].exists {
            app.staticTexts["Turn On All"].tap()
        }

        for label in ["Allow", "Done", "Turn On All"] {
            let button = app.buttons[label]
            if button.exists, button.isHittable {
                button.tap()
                break
            }
        }
    }
}
