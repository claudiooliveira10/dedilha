import AVFoundation
import SwiftUI

/// Pré-visualização da câmara que devolve o primeiro código QR lido. Nenhuma imagem é guardada.
struct QRScanner: UIViewRepresentable {
    let found: (String) -> Void
    let failed: () -> Void

    func makeCoordinator() -> Camera { Camera() }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.videoGravity = .resizeAspectFill
        context.coordinator.found = found
        if !context.coordinator.start(showingIn: view.preview) { Task { failed() } }
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) { context.coordinator.found = found }

    static func dismantleUIView(_ view: PreviewView, coordinator: Camera) { coordinator.stop() }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

@MainActor final class Camera: NSObject {
    var found: (String) -> Void = { _ in }
    /// Arrancar e parar bloqueiam, por isso correm em `queue`; a configuração acaba antes de lá entrar.
    private nonisolated(unsafe) let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "painel.camera")
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var observer: NSKeyValueObservation?
    private weak var layer: AVCaptureVideoPreviewLayer?
    private var isDone = false

    func start(showingIn layer: AVCaptureVideoPreviewLayer) -> Bool {
        let output = AVCaptureMetadataOutput()
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.beginConfiguration()
        session.addInput(input)
        session.addOutput(output)
        guard output.availableMetadataObjectTypes.contains(.qr) else { session.commitConfiguration(); return false }
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        // Sem isto, a câmara para quando a app partilha o ecrã com outra.
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        session.commitConfiguration()

        layer.session = session
        self.layer = layer
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        observer = rotation?.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.level() }
        }
        queue.async { self.session.startRunning() }
        return true
    }

    func stop() {
        observer = nil
        queue.async { self.session.stopRunning() }
    }

    private func level() {
        guard let angle = rotation?.videoRotationAngleForHorizonLevelPreview, let connection = layer?.connection,
              connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }
}

extension Camera: @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !isDone, let text = objects.lazy.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first else { return }
        isDone = true
        found(text)
    }
}
