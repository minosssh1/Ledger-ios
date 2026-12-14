import CoreMotion
import QuartzCore
import SwiftUI

@MainActor
final class MotionTiltManager: ObservableObject {
    @Published var tiltX: Double = 0
    @Published var tiltY: Double = 0

    private let motionManager = CMMotionManager()
    private let sensorQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.ledger.personal.motion"
        q.qualityOfService = .userInteractive
        q.maxConcurrentOperationCount = 1
        return q
    }()

    private let lock = NSLock()
    private var sensorTargetX: Double = 0
    private var sensorTargetY: Double = 0
    private var manualOffsetX: Double = 0
    private var manualOffsetY: Double = 0

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var isRunning = false

    // Natural holding pitch (~42 deg) with gentler sensitivity for subtle, calm motion
    private let neutralPitch: Double = 0.72

    deinit {
        displayLink?.invalidate()
        motionManager.stopDeviceMotionUpdates()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lastTimestamp = 0

        if motionManager.isDeviceMotionAvailable {
            motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
            motionManager.startDeviceMotionUpdates(to: sensorQueue) { [weak self] data, _ in
                guard let self, let data else { return }
                let rawX = max(-1.0, min(1.0, data.attitude.roll / 0.85))
                let rawY = max(-1.0, min(1.0, (data.attitude.pitch - self.neutralPitch) / 0.70))
                self.lock.lock()
                self.sensorTargetX = rawX
                self.sensorTargetY = rawY
                self.lock.unlock()
            }
        }

        let link = CADisplayLink(target: DisplayLinkProxy { [weak self] link in
            self?.step(link)
        }, selector: #selector(DisplayLinkProxy.tick(_:)))

        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        self.displayLink = link
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        displayLink?.invalidate()
        displayLink = nil
        motionManager.stopDeviceMotionUpdates()
        lastTimestamp = 0
    }

    func applyManualDrag(dx: CGFloat, dy: CGFloat) {
        let normX = max(-1.0, min(1.0, Double(dx / 180.0)))
        let normY = max(-1.0, min(1.0, Double(dy / 180.0)))
        lock.lock()
        manualOffsetX = normX
        manualOffsetY = normY
        lock.unlock()
    }

    func resetManualDrag() {
        lock.lock()
        manualOffsetX = 0
        manualOffsetY = 0
        lock.unlock()
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastTimestamp > 0 ? min(1.0 / 30.0, max(1.0 / 120.0, now - lastTimestamp)) : (1.0 / 120.0)
        lastTimestamp = now

        lock.lock()
        let tx = max(-1.0, min(1.0, sensorTargetX + manualOffsetX))
        let ty = max(-1.0, min(1.0, sensorTargetY + manualOffsetY))
        lock.unlock()

        // Frame-rate-independent exponential smoothing tuned for 120Hz ProMotion
        let alpha = 1.0 - exp(-dt * 11.0)
        let nextX = tiltX + (tx - tiltX) * alpha
        let nextY = tiltY + (ty - tiltY) * alpha

        if abs(nextX - tiltX) > 0.0004 || abs(nextY - tiltY) > 0.0004 {
            tiltX = nextX
            tiltY = nextY
        }
    }
}

private final class DisplayLinkProxy: NSObject {
    private let handler: (CADisplayLink) -> Void

    init(_ handler: @escaping (CADisplayLink) -> Void) {
        self.handler = handler
    }

    @objc func tick(_ link: CADisplayLink) {
        handler(link)
    }
}
