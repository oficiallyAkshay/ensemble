/// Whether the camera has anything to do. Gestures act only on Claude, so with Claude closed only calibration and the
/// tour read it; while nobody can be at the Mac, nothing does.
public enum CameraNeed {
    public static func wanted(away: Bool, claudeRunning: Bool, calibrating: Bool, tourOpen: Bool) -> Bool {
        !away && (claudeRunning || calibrating || tourOpen)
    }
}
