import AppKit
@preconcurrency import ScreenCaptureKit

// One visible, system-mediated selection, one image. No stream, background capture,
// application enumeration, screen recording service or sharing between processes.
@MainActor
final class WindowPicture:NSObject, SCContentSharingPickerObserver {
    enum Result {case success(CGImage),failure,cancel}
    private var completion:((Result)->Void)?
    private var timeout:Task<Void,Never>?
    private var taking=false
    func start(completion:@escaping (Result)->Void) {
        guard self.completion == nil else {return}
        self.completion=completion
        let picker=SCContentSharingPicker.shared
        var policy=SCContentSharingPickerConfiguration()
        policy.allowedPickerModes=[.singleWindow]
        policy.allowsChangingSelectedContent=false
        if let identifier=Bundle.main.bundleIdentifier {policy.excludedBundleIDs=[identifier]}
        picker.defaultConfiguration=policy
        picker.add(self)
        picker.isActive=true
        picker.present()
        timeout=Task{ [weak self] in
            try? await Task.sleep(for:.seconds(120))
            if !Task.isCancelled { self?.finish(.cancel) }
        }
    }
    func cancel(){finish(.cancel)}
    private func finish(_ result:Result) {
        guard let completion else {return}
        self.completion=nil
        timeout?.cancel();timeout=nil
        let picker=SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive=false
        self.taking=false
        completion(result)
    }
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?) {
        Task { @MainActor [weak self] in self?.finish(.cancel) }
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error:any Error) {
        Task { @MainActor [weak self] in self?.finish(.failure) }
    }
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,
                                         for stream:SCStream?) {
        guard stream == nil else {return}
        Task { @MainActor [weak self] in
            guard let self, self.completion != nil, !self.taking else {return}
            self.taking=true
            let rect=filter.contentRect
            let w=rect.width*CGFloat(filter.pointPixelScale),h=rect.height*CGFloat(filter.pointPixelScale)
            guard w.isFinite,h.isFinite,w>=1,h>=1 else {self.finish(.failure);return}
            let scale=min(1,4096/max(w,h))
            let config=SCStreamConfiguration()
            config.width=max(1,Int((w*scale).rounded()))
            config.height=max(1,Int((h*scale).rounded()))
            config.showsCursor=false
            config.capturesAudio=false
            if #available(macOS 15,*) {config.captureMicrophone=false}
            do {
                let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
                self.finish(.success(image))
            } catch { self.finish(.failure) }
        }
    }
}
