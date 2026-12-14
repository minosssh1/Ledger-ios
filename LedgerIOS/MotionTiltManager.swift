import CoreMotion
import SwiftUI

@MainActor
final class MotionTiltManager: ObservableObject {
    @Published var tiltX: Double = 0
    @Published var tiltY: Double = 0

    private let motionManager = CMMotionManager()
    private var isRunning = false
    private var manualOffset: CGSize = .zero

    // Natural holding pitch (~42 deg) so sheen stays balanced when held comfortably
    private let neutralPitch: Double = 0.72
    private let smoothing: Double = 0.14

    func start() {
        guard !isRunning, motionManager.isDeviceMotionAvailable else { return }
        isRunning = true
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            let rawX = max(-1.0, min(1.0, data.attitude.roll / 0.55))
            let rawY = max(-1.0, min(1.0, (data.attitude.pitch - self.neutralPitch) / 0.45))

            let combinedX = max(-1.0, min(1.0, rawX + Double(self.manualOffset.width)))
            let combinedY = max(-1.0, min(1.0, rawY + Double(self.manualOffset.height)))

            self.tiltX += (combinedX - self.tiltX) * self.smoothing
            self.tiltY += (combinedY - self.tiltY) * self.smoothing
        }
    }

    func stop() {
        guard isRunning else { return }
        motionManager.stopDeviceMotionUpdates()
        isRunning = false
    }

    func applyManualDrag(dx: CGFloat, dy: CGFloat) {
        let normX = max(-1.0, min(1.0, Double(dx / 120.0)))
        let normY = max(-1.0, min(1.0, Double(dy / 120.0)))
        manualOffset = CGSize(width: normX, height: normY)
        if !motionManager.isDeviceMotionAvailable {
            tiltX = normX
            tiltY = normY
        }
    }

    func resetManualDrag() {
        manualOffset = .zero
        if !motionManager.isDeviceMotionAvailable {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                tiltX = 0
                tiltY = 0
            }
        }
    }
}
