import AVFoundation
import CoreImage
import Foundation
import ImageIO

// Simple webcam capture: grabs one frame and saves as JPEG
// Usage: webcam_capture <output_path.jpg> [warmup_frames]

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: webcam_capture <output.jpg> [warmup_frames]\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let warmupFrames = CommandLine.arguments.count >= 3 ? (Int(CommandLine.arguments[2]) ?? 15) : 15

class CaptureDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    var frameCount = 0
    let targetFrames: Int
    let outputURL: URL
    var done = false

    init(targetFrames: Int, outputURL: URL) {
        self.targetFrames = targetFrames
        self.outputURL = outputURL
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard !done else { return }
        frameCount += 1

        // Skip warmup frames to let auto-exposure settle
        guard frameCount >= targetFrames else { return }
        done = true

        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            fputs("Failed to get image buffer\n", stderr)
            exit(1)
        }

        let ciImage = CIImage(cvPixelBuffer: imageBuffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            fputs("Failed to create CGImage\n", stderr)
            exit(1)
        }

        // Write JPEG
        guard
            let dest = CGImageDestinationCreateWithURL(
                outputURL as CFURL, "public.jpeg" as CFString, 1, nil)
        else {
            fputs("Failed to create image destination\n", stderr)
            exit(1)
        }

        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)

        if CGImageDestinationFinalize(dest) {
            fputs("OK: \(outputURL.path)\n", stderr)
        } else {
            fputs("Failed to write JPEG\n", stderr)
            exit(1)
        }

        CFRunLoopStop(CFRunLoopGetMain())
    }
}

// Request camera access first
let semaphore = DispatchSemaphore(value: 0)
var accessGranted = false

switch AVCaptureDevice.authorizationStatus(for: .video) {
case .authorized:
    accessGranted = true
case .notDetermined:
    AVCaptureDevice.requestAccess(for: .video) { granted in
        accessGranted = granted
        semaphore.signal()
    }
    semaphore.wait()
case .denied, .restricted:
    fputs("Camera access denied. Grant permission in System Settings > Privacy & Security > Camera.\n", stderr)
    exit(2)
@unknown default:
    fputs("Unknown camera authorization status\n", stderr)
    exit(1)
}

guard accessGranted else {
    fputs("Camera access was not granted\n", stderr)
    exit(2)
}

// Discover camera
guard let device = AVCaptureDevice.default(for: .video) else {
    fputs("No video capture device found\n", stderr)
    exit(1)
}

fputs("Using camera: \(device.localizedName)\n", stderr)

// Set up capture session
let session = AVCaptureSession()
session.sessionPreset = .medium

do {
    let input = try AVCaptureDeviceInput(device: device)
    guard session.canAddInput(input) else {
        fputs("Cannot add video input\n", stderr)
        exit(1)
    }
    session.addInput(input)
} catch {
    fputs("Error creating video input: \(error)\n", stderr)
    exit(1)
}

let output = AVCaptureVideoDataOutput()
output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]

let outputURL = URL(fileURLWithPath: outputPath)
let delegate = CaptureDelegate(targetFrames: warmupFrames, outputURL: outputURL)
let queue = DispatchQueue(label: "webcam.capture")
output.setSampleBufferDelegate(delegate, queue: queue)

guard session.canAddOutput(output) else {
    fputs("Cannot add video output\n", stderr)
    exit(1)
}
session.addOutput(output)

fputs("Starting capture (warming up \(warmupFrames) frames)...\n", stderr)
session.startRunning()

// Timeout after 15 seconds
DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
    if !delegate.done {
        fputs("Timeout waiting for frames after 15s\n", stderr)
        session.stopRunning()
        exit(1)
    }
}

CFRunLoopRun()
session.stopRunning()
exit(delegate.done ? 0 : 1)
