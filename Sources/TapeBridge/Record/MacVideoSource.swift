@preconcurrency import AVFoundation

/// Records devices macOS already understands: driver-free capture sticks, webcams and phones.
/// They are never opened unless the person picks one, except sticks made only for capturing.
/// The session is only changed on `queue`, which is what makes this safe to share.
final class MacVideoSource: NSObject, @unchecked Sendable {
    struct Failure: Error { let message: String }

    let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "dev.tapebridge.mac-video")
    private var finished: ((_ problem: String?) -> Void)?

    var recordedSeconds: Double { output.recordedDuration.seconds.isFinite ? output.recordedDuration.seconds : 0 }
    var recordedBytes: Double { Double(output.recordedFileSize) }
    /// Decibels, left then right.
    var levels: [Double] { output.connection(with: .audio)?.audioChannels.map { Double($0.averagePowerLevel) } ?? [] }

    /// Asks for permission if needed, then starts. `completion` arrives on the main thread.
    func start(video: AVCaptureDevice, audio: AVCaptureDevice?, completion: @escaping (Result<Void, Failure>) -> Void) {
        Task {
            let result: Result<Void, Failure>
            do {
                guard await AVCaptureDevice.requestAccess(for: .video) else { throw Self.notAllowed("camera") }
                if audio != nil, await !AVCaptureDevice.requestAccess(for: .audio) { throw Self.notAllowed("microphone") }
                try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                    queue.async { done.resume(with: Result { try self.configure(video: video, audio: audio) }) }
                }
                result = .success(())
            } catch { result = .failure(error as? Failure ?? Failure(message: error.localizedDescription)) }
            await MainActor.run { completion(result) }
        }
    }

    func stop() { queue.async { self.session.stopRunning() } }

    /// `completion` arrives on the main thread with nil if the movie was saved whole.
    func startRecording(to url: URL, limit: TimeInterval?, completion: @escaping (_ problem: String?) -> Void) {
        finished = completion
        queue.async {
            self.output.maxRecordedDuration = limit.map { CMTime(seconds: $0, preferredTimescale: 600) } ?? .invalid
            self.output.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() { queue.async { self.output.stopRecording() } }

    private static func notAllowed(_ device: String) -> Failure {
        Failure(message: "TapeBridge isn't allowed to use the \(device). Turn it on in System Settings, under Privacy & Security.")
    }

    private func configure(video: AVCaptureDevice, audio: AVCaptureDevice?) throws {
        session.beginConfiguration()
        do {
            for device in [video, audio].compactMap({ $0 }) {
                let input = try AVCaptureDeviceInput(device: device)
                guard session.canAddInput(input) else { throw Failure(message: "\(device.localizedName) couldn't be opened.") }
                session.addInput(input)
            }
            guard session.canAddOutput(output) else { throw Failure(message: "\(video.localizedName) can't be recorded.") }
            session.addOutput(output)
        } catch {
            session.commitConfiguration()
            throw error
        }
        session.commitConfiguration()
        session.startRunning()
        guard session.isRunning else { throw Failure(message: "\(video.localizedName) didn't start.") }
    }
}

extension MacVideoSource: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL, from connections: [AVCaptureConnection], error: Error?) {
        // Reaching the time limit arrives as an "error" that says the file is fine.
        let complete = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        DispatchQueue.main.async {
            self.finished?(complete ? nil : error?.localizedDescription ?? "The recording stopped early.")
            self.finished = nil
        }
    }
}

// MARK: - Finding devices

extension MacVideoSource {
    /// Looking doesn't open anything or ask for permission.
    static func cameras() -> [AVCaptureDevice] {
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14, *) { types = [.builtInWideAngleCamera, .external, .continuityCamera] } else { types = [.builtInWideAngleCamera, .externalUnknown] }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
    }

    static func microphones() -> [AVCaptureDevice] {
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14, *) { types = [.microphone, .external] } else { types = [.builtInMicrophone, .externalUnknown] }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified).devices
    }

    /// True for sticks whose only purpose is capturing, which are safe to open without asking.
    static func isCaptureStick(_ device: AVCaptureDevice) -> Bool { [0x534d, 0x345f].contains(usbVendor(device) ?? 0) }

    /// The sound input on the same USB stick, if it has one.
    static func matchingMicrophone(for video: AVCaptureDevice) -> AVCaptureDevice? {
        guard usbVendor(video) != nil, video.uniqueID.hasPrefix("0x") else { return nil }
        let location = video.uniqueID.dropFirst(2).dropLast(8).lowercased() // the ID ends in vendor and product
        return location.count < 5 ? nil : microphones().first { $0.uniqueID.lowercased().contains(location) }
    }

    /// Reads the vendor from a model ID such as "UVC Camera VendorID_21325 ProductID_8457".
    private static func usbVendor(_ device: AVCaptureDevice) -> Int? {
        device.modelID.range(of: "VendorID_").flatMap { Int(device.modelID[$0.upperBound...].prefix(while: \.isNumber)) }
    }
}
