import CoreMotion
import Foundation

/// Live compass heading of the phone's back camera, in degrees clockwise
/// from magnetic North (nil until the first reading, or if the phone has
/// no compass).
///
/// Uses the direction the back camera looks, so it works whether the
/// phone is held upright or tilted; when it's lying nearly flat (camera
/// pointing at the floor) it falls back to where the top of the phone
/// points, which is the way the person holding it is facing. Reads the
/// attitude iOS calibrates against magnetic North (xMagneticNorthZVertical).
final class CameraHeading: ObservableObject {
    @Published private(set) var degrees: Double?
    /// The phone is held up straight (camera looking roughly level, not at
    /// the floor or ceiling), as wanted for photographing a wall.
    @Published private(set) var isUpright = false

    private let motion = CMMotionManager()
    private var east = 0.0
    private var north = 0.0
    private static let smoothing = 0.15
    /// sin of ~20°: how far the camera may tip up or down and still count as level.
    private static let uprightLimit = 0.34
    private static let layoutKey = "compassMatrixRowsAreAxes"
    /// How iOS lays out the attitude matrix, learnt from a tilted reading.
    private static var rowsAreAxes: Bool? = UserDefaults.standard.object(forKey: layoutKey) as? Bool

    func start() {
        guard motion.isDeviceMotionAvailable,
              CMMotionManager.availableAttitudeReferenceFrames().contains(.xMagneticNorthZVertical) else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        // Lets iOS show its "move your phone in a figure 8" prompt when the compass needs calibrating.
        motion.showsDeviceMovementDisplay = true
        motion.startDeviceMotionUpdates(using: .xMagneticNorthZVertical, to: .main) { [weak self] data, _ in
            guard let data = data else { return }
            self?.update(data)
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
    }

    private func update(_ data: CMDeviceMotion) {
        // Use the attitude iOS fuses and calibrates against magnetic North
        // (reference frame: X = North, Y = West, Z = up). The raw
        // magneticField can be zero or carry a large fixed offset until the
        // compass is calibrated, which used to pin every reading to West.
        let r = data.attitude.rotationMatrix
        let g = data.gravity
        // Read the matrix whichever way round matches gravity (gravity in
        // the reference frame is straight down), so the device axes below
        // are expressed in the reference frame either way. Lying flat, both
        // readings fit gravity equally, so the answer from a tilted moment is
        // remembered and reused.
        let byRows = abs(g.x + r.m13) + abs(g.y + r.m23) + abs(g.z + r.m33)
        let byColumns = abs(g.x + r.m31) + abs(g.y + r.m32) + abs(g.z + r.m33)
        if abs(byRows - byColumns) > 0.3 {
            Self.rowsAreAxes = byRows < byColumns
            UserDefaults.standard.set(byRows < byColumns, forKey: Self.layoutKey)
        }
        let rowsAreAxes = Self.rowsAreAxes ?? true
        let zAxis = rowsAreAxes ? (r.m31, r.m32) : (r.m13, r.m23)
        let yAxis = rowsAreAxes ? (r.m21, r.m22) : (r.m12, r.m22)

        // Back camera looks along device -Z: its North part is -z.x, East part z.y.
        var north = -zAxis.0
        var east = zAxis.1
        if hypot(north, east) < 0.35 { // nearly flat: use where the top of the phone points
            north = yAxis.0
            east = -yAxis.1
        }
        let angle = atan2(east, north)
        if degrees == nil {
            self.east = sin(angle)
            self.north = cos(angle)
        } else {
            self.east += (sin(angle) - self.east) * Self.smoothing
            self.north += (cos(angle) - self.north) * Self.smoothing
        }
        let result = atan2(self.east, self.north) * 180 / .pi
        // Gravity along the screen's normal: near 0 when the phone stands upright.
        let upright = abs(g.z) < Self.uprightLimit
        if upright != isUpright { isUpright = upright }
        degrees = (result + 360).truncatingRemainder(dividingBy: 360)
    }

}
