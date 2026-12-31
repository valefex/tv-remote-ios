import AVFoundation
import MediaPlayer
import SwiftUI

/// Forwards the iPhone's volume buttons to the TV.
///
/// How it works: the app observes the system volume. When it changes, the direction is sent
/// to the TV and the iPhone volume is reset to the middle right away, so it never hits a limit.
/// The original volume is restored when stopping. A hidden `MPVolumeView` suppresses
/// the iOS volume indicator in the meantime.
@MainActor
final class VolumeButtons {
    static let shared = VolumeButtons()

    var onPress: ((_ up: Bool) -> Void)?
    fileprivate weak var volumeView: MPVolumeView?

    private var observation: NSKeyValueObservation?
    private var originalVolume: Float?
    private var isRunning = false
    private let neutral: Float = 0.5

    func start() {
        guard !isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            // "mixWithOthers": music that's playing isn't interrupted.
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            return
        }
        isRunning = true
        originalVolume = session.outputVolume
        setSystemVolume(neutral)
        observation = session.observe(\.outputVolume, options: [.old, .new]) { [weak self] _, change in
            guard let old = change.oldValue, let new = change.newValue else { return }
            Task { @MainActor in self?.volumeChanged(from: old, to: new) }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        observation?.invalidate()
        observation = nil
        if let originalVolume { setSystemVolume(originalVolume) }
        originalVolume = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard self?.isRunning == false else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func volumeChanged(from old: Float, to new: Float) {
        // Ignore our own reset to the middle.
        guard isRunning, abs(new - neutral) > 0.001, new != old else { return }
        onPress?(new > old)
        setSystemVolume(neutral)
    }

    private func setSystemVolume(_ value: Float) {
        guard let view = volumeView, let slider = Self.findSlider(in: view) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            slider.value = value
        }
    }

    private static func findSlider(in view: UIView) -> UISlider? {
        for subview in view.subviews {
            if let slider = subview as? UISlider { return slider }
            if let slider = findSlider(in: subview) { return slider }
        }
        return nil
    }
}

/// Hidden system volume slider. It has to be in the window so iOS doesn't show its indicator.
struct HiddenVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.alpha = 0.01
        view.isUserInteractionEnabled = false
        VolumeButtons.shared.volumeView = view
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
