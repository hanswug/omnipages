// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class TraceMetricsCaptureTests: XCTestCase {
    func testFailedStartReturnsIdleAndReleasesTheRecorders() async throws {
        let directory = makeDirectoryURL()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let blocked = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocked)
        let recorder = SessionTraceRecorder<String>(sectionTitle: "Trace Metrics", capacity: 8) { $0 }
        let coordinator = makeCoordinator(directory: blocked, recorder: recorder)
        guard case .writeFailed = await coordinator.toggle(desiredState: .active, reportProvider: { "report" })
        else { return XCTFail("Expected the original write failure") }
        XCTAssertEqual(coordinator.status.phase, .idle)
        XCTAssertFalse(recorder.isActive)
        XCTAssertFalse(recorder.isStoragePrepared)
        XCTAssertNil(coordinator.lastArtifact)
    }

    func testAutomaticFinalizationPublishesTheArtifact() async throws {
        let directory = makeDirectoryURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = SessionTraceRecorder<String>(sectionTitle: "Trace Metrics", capacity: 8) { $0 }
        let coordinator = RuntimeTraceCaptureCoordinator(
            diagnosticsDirectory: directory,
            recorders: [recorder],
            diagnosticsEventRecorder: DiagnosticsEventRecorder(),
            captureSleeper: { _ in }
        )
        let finalized = expectation(description: "automatic final artifact published")
        coordinator.onStateChange = { [weak coordinator] in
            if coordinator?.status.phase == .idle, coordinator?.lastArtifact != nil { finalized.fulfill() }
        }
        defer { coordinator.onStateChange = nil }
        guard case .started = await coordinator.toggle(desiredState: .active, reportProvider: { "report" })
        else { return XCTFail("Expected start") }
        await fulfillment(of: [finalized], timeout: failureBound)
        XCTAssertNotNil(coordinator.lastArtifact)
        XCTAssertFalse(recorder.isStoragePrepared)
    }

    func testPerformanceCaptureLeavesTheDetailedRecordersOff() async throws {
        let directory = makeDirectoryURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = SessionTraceRecorder<String>(sectionTitle: "Trace Metrics", capacity: 8) { $0 }
        let coordinator = makeCoordinator(directory: directory, recorder: recorder)
        var began = 0
        var ended = 0
        guard case .started = await coordinator.toggle(
            desiredState: .active,
            profile: .performance,
            reportProvider: { "report" },
            performanceMetricsBegin: { began += 1 },
            performanceMetricsEnd: { ended += 1 }
        ) else { return XCTFail("Expected performance start") }
        XCTAssertFalse(recorder.isActive)
        guard case .stopped = await coordinator.toggle(desiredState: .inactive, reportProvider: { "unused" }) else {
            return XCTFail("Expected performance stop")
        }
        XCTAssertEqual(began, 1)
        XCTAssertEqual(ended, 1)
    }

    private func makeDirectoryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("TraceMetrics-\(UUID().uuidString)")
    }

    private func makeCoordinator(
        directory: URL,
        recorder: SessionTraceRecorder<String>
    ) -> RuntimeTraceCaptureCoordinator {
        RuntimeTraceCaptureCoordinator(
            diagnosticsDirectory: directory,
            recorders: [recorder],
            diagnosticsEventRecorder: DiagnosticsEventRecorder()
        )
    }
}
