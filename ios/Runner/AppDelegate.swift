import Flutter
import UIKit
import UserNotifications
import Vision
import Photos

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(name: "sift/device", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { call, result in
          if call.method == "freeBytes" {
            DispatchQueue.global(qos: .utility).async {
              let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
              let bytes = attributes?[.systemFreeSize] as? NSNumber
              DispatchQueue.main.async { result(bytes) }
            }
          } else if call.method == "zone" {
            result(TimeZone.current.identifier)
          } else if call.method == "inventory" {
            DispatchQueue.global(qos: .utility).async {
              let options = PHFetchOptions()
              options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
              options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
              let assets = PHAsset.fetchAssets(with: options)
              var rows: [[Any]] = []
              rows.reserveCapacity(assets.count)
              assets.enumerateObjects { asset, _, _ in
                let time = asset.modificationDate?.timeIntervalSince1970 ?? 0
                rows.append([asset.localIdentifier, Int64(time), Int64(time * 1000)])
              }
              let output = rows
              DispatchQueue.main.async { result(output) }
            }
          } else if call.method == "storage" {
            do {
              var folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("Sift", isDirectory: true)
              try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
              var values = URLResourceValues()
              values.isExcludedFromBackup = true
              try folder.setResourceValues(values)
              result(folder.path)
            } catch {
              result(FlutterError(code: "storage", message: "Cannot open local storage", details: nil))
            }
          } else if call.method == "read", let bytes = call.arguments as? FlutterStandardTypedData {
            DispatchQueue.global(qos: .userInitiated).async {
              let request = VNRecognizeTextRequest()
              request.recognitionLevel = .fast
              do {
                try VNImageRequestHandler(data: bytes.data, options: [:]).perform([request])
                let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                DispatchQueue.main.async { result(text) }
              } catch {
                DispatchQueue.main.async { result(FlutterError(code: "ocr", message: "Cannot read screenshot", details: nil)) }
              }
            }
          } else {
            result(FlutterMethodNotImplemented)
          }
        }
    }
    UNUserNotificationCenter.current().delegate = self
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
