import Combine
import SystemMonitorCore

/// Holds the sample that the dashboard shows. It follows the model only while the dashboard is
/// open, because SwiftUI keeps updating the views of a hidden popover.
@MainActor
public final class DashboardState: ObservableObject {
    @Published public private(set) var snapshot: Snapshot?
    @Published public private(set) var networkTotals: NetworkTotals?

    private var subscription: AnyCancellable?

    init(model: SystemMonitorModel, isActive: AnyPublisher<Bool, Never>) {
        subscription = Publishers.CombineLatest3(isActive, model.$snapshot, model.$networkTotals)
            .filter { isActive, _, _ in isActive }
            .sink { [weak self] _, snapshot, networkTotals in
                self?.update(snapshot: snapshot, networkTotals: networkTotals)
            }
    }

    private func update(snapshot: Snapshot?, networkTotals: NetworkTotals?) {
        if self.snapshot != snapshot {
            self.snapshot = snapshot
        }
        if self.networkTotals != networkTotals {
            self.networkTotals = networkTotals
        }
    }
}
