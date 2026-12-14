@testable import SystemMonitorCore
@testable import SystemMonitorUI
import AppCore
import Combine
import XCTest

final class DashboardStateTests: XCTestCase {
    @MainActor
    func testFollowsModelOnlyWhileActive() {
        let model = SystemMonitorModel(settings: SettingsModel(initial: .defaultValue) { _ in })
        let isActive = CurrentValueSubject<Bool, Never>(false)
        let state = DashboardState(model: model, isActive: isActive.eraseToAnyPublisher())
        var changeCount = 0
        let subscription = state.objectWillChange.sink { changeCount += 1 }
        defer { subscription.cancel() }

        model.apply(snapshot: snapshot(cpuPercent: 10), sampledMetrics: [.cpu])
        XCTAssertNil(state.snapshot)
        XCTAssertEqual(changeCount, 0)

        isActive.send(true)
        XCTAssertEqual(state.snapshot?.cpu.usagePercent, 10)

        model.apply(snapshot: snapshot(cpuPercent: 20), sampledMetrics: [.cpu])
        XCTAssertEqual(state.snapshot?.cpu.usagePercent, 20)
        XCTAssertEqual(changeCount, 2)

        isActive.send(false)
        model.apply(snapshot: snapshot(cpuPercent: 30), sampledMetrics: [.cpu])
        XCTAssertEqual(state.snapshot?.cpu.usagePercent, 20)
        XCTAssertEqual(changeCount, 2)

        isActive.send(true)
        XCTAssertEqual(state.snapshot?.cpu.usagePercent, 30)
    }

    private func snapshot(cpuPercent: Double) -> Snapshot {
        Snapshot(
            cpu: CpuSample(usagePercent: cpuPercent, coreCount: 8, temperatureC: nil),
            memory: MemorySample(usedBytes: 1, totalBytes: 2, usedPercent: 50),
            disks: [],
            network: NetworkSample(
                rxBytesPerSec: 0,
                txBytesPerSec: 0,
                totalRxBytes: 0,
                totalTxBytes: 0,
                connectionType: nil
            ),
            battery: nil,
            temperatures: [],
            fans: []
        )
    }
}
