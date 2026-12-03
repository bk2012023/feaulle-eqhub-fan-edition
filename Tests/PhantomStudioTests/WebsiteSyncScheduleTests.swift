import XCTest
@testable import PhantomStudio

final class WebsiteSyncScheduleTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    @MainActor func testChangingIntervalPersistsTheDeadlineAndOffSurvivesRelaunch() throws {
        let defaults = try isolatedDefaults()
        var now = Date(timeIntervalSinceReferenceDate: 100)
        let schedule = WebsiteSyncSchedule(defaults: defaults, now: { now })
        XCTAssertEqual(schedule.interval, .off)
        XCTAssertNil(schedule.nextAutomaticSync)

        for (interval, seconds): (WebsiteSyncInterval, TimeInterval) in [(.hourly, 3_600), (.sixHourly, 21_600), (.daily, 86_400)] {
            now.addTimeInterval(90)
            schedule.setInterval(interval)
            let deadline = now.addingTimeInterval(seconds)
            XCTAssertEqual(schedule.nextAutomaticSync, deadline)
            now.addTimeInterval(30)
            schedule.setInterval(interval)
            let reopened = WebsiteSyncSchedule(defaults: defaults, now: { now })
            XCTAssertEqual(reopened.interval, interval)
            XCTAssertEqual(reopened.nextAutomaticSync, deadline)
        }
        schedule.setInterval(.off)
        XCTAssertNil(WebsiteSyncSchedule(defaults: defaults, now: { now }).nextAutomaticSync)
    }

    @MainActor func testOverdueAttemptsCoalesceAndManualRefreshRestartsTheInterval() async throws {
        let defaults = try isolatedDefaults()
        var now = Date(timeIntervalSinceReferenceDate: 100)
        let schedule = WebsiteSyncSchedule(defaults: defaults, now: { now })
        var attempts = 0
        schedule.setInterval(.hourly)
        now.addTimeInterval(3_599)
        await schedule.perform(.automatic) { XCTFail("The first hour has not elapsed") }
        now.addTimeInterval(7 * 24 * 3_600)
        let reopened = WebsiteSyncSchedule(defaults: defaults, now: { now })
        // Simulate an offline attempt which reported its error and returned.
        await reopened.perform(.automatic) { attempts += 1 }
        await reopened.perform(.automatic) { XCTFail("Missed intervals should result in a single attempt") }
        XCTAssertEqual(reopened.nextAutomaticSync, now.addingTimeInterval(3_600))

        now.addTimeInterval(20)
        await reopened.perform(.manual) { attempts += 1 }
        now.addTimeInterval(3_599)
        await reopened.perform(.automatic) { XCTFail("Manual sync should reset the timer") }
        now.addTimeInterval(1)
        await reopened.perform(.automatic) { attempts += 1 }
        XCTAssertEqual(attempts, 3)
        reopened.setInterval(.off)
        await reopened.perform(.automatic) { XCTFail("Automatic sync is off") }
        await reopened.perform(.manual) { attempts += 1 }
        XCTAssertEqual(attempts, 4)
    }

    @MainActor func testOverlappingTriggersAndChangedIntervalLeaveOneRunningRefresh() async throws {
        let defaults = try isolatedDefaults()
        var now = Date(timeIntervalSinceReferenceDate: 100)
        let schedule = WebsiteSyncSchedule(defaults: defaults, now: { now })
        schedule.setInterval(.hourly)
        now.addTimeInterval(3_600)
        let started = expectation(description: "Due refresh started")
        var resume: CheckedContinuation<Void, Never>?
        let waitingTask = Task {
            await schedule.perform(.automatic) {
                await withCheckedContinuation { continuation in
                    resume = continuation
                    started.fulfill()
                }
                XCTAssertFalse(Task.isCancelled)
            }
        }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(schedule.isSyncing)
        await schedule.perform(.manual) { XCTFail("Already refreshing") }
        await schedule.perform(.automatic) { XCTFail("Already refreshing") }
        schedule.setInterval(.sixHourly)
        waitingTask.cancel()
        now.addTimeInterval(10)
        resume?.resume()
        await waitingTask.value
        XCTAssertFalse(schedule.isSyncing)
        XCTAssertEqual(schedule.nextAutomaticSync, now.addingTimeInterval(21_600))
    }
}
