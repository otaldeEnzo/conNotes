import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var nativeInkChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "connotes/native_ink",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "recognizeStrokes":
        Self.handleRecognizeStrokes(call: call, result: result)
      case "ensureModelDownloaded":
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    nativeInkChannel = channel
  }

  private static func handleRecognizeStrokes(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let rawStrokes = args["strokes"] as? [[[NSNumber]]],
      !rawStrokes.isEmpty
    else {
      result(nil)
      return
    }
    let languageTag = (args["languageTag"] as? String) ?? "pt-BR"

    DispatchQueue.global(qos: .userInitiated).async {
      guard let cgImage = Self.rasterizeStrokes(rawStrokes) else {
        DispatchQueue.main.async { result(nil) }
        return
      }

      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = true
      if #available(iOS 13.0, *) {
        request.recognitionLanguages = [languageTag, "pt-BR", "en-US"]
      }

      let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
      do {
        try handler.perform([request])
        let observations = request.results ?? []
        var candidates: [String] = []
        for obs in observations {
          for top in obs.topCandidates(3) {
            let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !candidates.contains(trimmed) {
              candidates.append(trimmed)
            }
          }
        }
        DispatchQueue.main.async {
          result([
            "candidates": candidates,
            "engine": "ios_vision_ink"
          ])
        }
      } catch {
        DispatchQueue.main.async { result(nil) }
      }
    }
  }

  private static func rasterizeStrokes(_ rawStrokes: [[[NSNumber]]]) -> CGImage? {
    var minX = CGFloat.greatestFiniteMagnitude
    var minY = CGFloat.greatestFiniteMagnitude
    var maxX = -CGFloat.greatestFiniteMagnitude
    var maxY = -CGFloat.greatestFiniteMagnitude
    var strokes: [[CGPoint]] = []

    for rawStroke in rawStrokes {
      var pts: [CGPoint] = []
      for pt in rawStroke where pt.count >= 2 {
        let x = CGFloat(pt[0].doubleValue)
        let y = CGFloat(pt[1].doubleValue)
        minX = min(minX, x)
        minY = min(minY, y)
        maxX = max(maxX, x)
        maxY = max(maxY, y)
        pts.append(CGPoint(x: x, y: y))
      }
      if !pts.isEmpty {
        strokes.append(pts)
      }
    }

    guard !strokes.isEmpty, minX.isFinite, minY.isFinite else { return nil }

    let contentW = max(maxX - minX, 8.0)
    let contentH = max(maxY - minY, 8.0)
    let targetHeight: CGFloat = 128.0
    let scale = min(max(targetHeight / contentH, 1.0), 4.0)
    let pad: CGFloat = 24.0
    let width = max(Int(ceil(contentW * scale + pad * 2.0)), 64)
    let height = max(Int(ceil(contentH * scale + pad * 2.0)), 64)

    let colorSpace = CGColorSpaceCreateDeviceGray()
    guard let ctx = CGContext(
      data: nil,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: width,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.none.rawValue
    ) else { return nil }

    ctx.setFillColor(gray: 1.0, alpha: 1.0)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    // Flip Y so top-left origin from Flutter maps upright for Vision
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1.0, y: -1.0)

    ctx.setStrokeColor(gray: 0.0, alpha: 1.0)
    ctx.setFillColor(gray: 0.0, alpha: 1.0)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let strokeWidth = max(3.5, min(7.0, CGFloat(height) * 0.038))
    ctx.setLineWidth(strokeWidth)

    for stroke in strokes {
      if stroke.count == 1 {
        let p = stroke[0]
        let cx = (p.x - minX) * scale + pad
        let cy = (p.y - minY) * scale + pad
        let r = strokeWidth * 0.55
        ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
      } else {
        ctx.beginPath()
        for (idx, p) in stroke.enumerated() {
          let x = (p.x - minX) * scale + pad
          let y = (p.y - minY) * scale + pad
          if idx == 0 {
            ctx.move(to: CGPoint(x: x, y: y))
          } else {
            ctx.addLine(to: CGPoint(x: x, y: y))
          }
        }
        ctx.strokePath()
      }
    }

    return ctx.makeImage()
  }
}
