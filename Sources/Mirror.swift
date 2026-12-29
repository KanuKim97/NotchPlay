import AppKit
@preconcurrency import ScreenCaptureKit
@preconcurrency import AVFoundation

@MainActor final class Mirror: NSObject, SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {
    let layer = AVSampleBufferDisplayLayer()
    private var stream: SCStream?
    private var pickerActive = false
    var selected: (SCContentFilter) -> Void = { _ in }
    var failed: (String) -> Void = { _ in }
    var frames = 0
    var frozen = false
    func pick() {
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.add(self)
        pickerActive = true
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleWindow]
        config.excludedBundleIDs = [Bundle.main.bundleIdentifier!]
        picker.defaultConfiguration = config
        picker.isActive = true
        if let stream { picker.present(for:stream) } else { picker.present() }
    }
    func dismissPicker() {
        guard pickerActive else { return }
        pickerActive = false
        SCContentSharingPicker.shared.remove(self)
        SCContentSharingPicker.shared.isActive = false
    }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in if self.stream == nil { self.dismissPicker() } }
    }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        let id = stream.map(ObjectIdentifier.init)
        Task { @MainActor in
            // A selection can already be queued when the player is hidden.
            guard self.pickerActive else { return }
            if id == nil || id == self.stream.map(ObjectIdentifier.init) { self.selected(filter) }
        }
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in
            guard self.pickerActive else { return }
            self.dismissPicker()
            self.failed(error.localizedDescription)
        }
    }
    func start(_ filter: SCContentFilter) {
        let c = SCStreamConfiguration()
        c.width = 960
        c.height = 540
        c.preservesAspectRatio = true
        c.scalesToFit = true
        c.showsCursor = false
        c.capturesAudio = false
        c.queueDepth = 3
        c.minimumFrameInterval = CMTime(value:1,timescale:30)
        let next = SCStream(filter:filter,configuration:c,delegate:self)
        frames = 0
        frozen = false
        stream = next
        do {
            try next.addStreamOutput(self,type:.screen,sampleHandlerQueue:.main)
            Task {
                do { try await next.startCapture() }
                catch { if stream === next { failed(error.localizedDescription) } }
            }
        } catch { failed(error.localizedDescription) }
    }
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in if self.stream === stream { self.failed(error.localizedDescription) } }
    }
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        nonisolated(unsafe) let frame = sample // Synchronous access on the registered main queue.
        MainActor.assumeIsolated {
            guard stream === self.stream, !frozen, frame.imageBuffer != nil,
                  let info = (CMSampleBufferGetSampleAttachmentsArray(frame, createIfNecessary:false) as? [[SCStreamFrameInfo:Any]])?.first,
                  info[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
            let renderer = layer.sampleBufferRenderer
            if renderer.requiresFlushToResumeDecoding { renderer.flush() }
            if renderer.isReadyForMoreMediaData { renderer.enqueue(frame); frames += 1 }
        }
    }
    func stop(keepPicker: Bool = false) {
        if !keepPicker { dismissPicker() }
        let old = stream
        stream = nil
        old?.stopCapture(completionHandler:nil)
        layer.sampleBufferRenderer.flush(removingDisplayedImage:true,completionHandler:nil)
        layer.removeFromSuperlayer()
    }
}
