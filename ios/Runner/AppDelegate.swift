import UIKit
import Flutter
import Firebase
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    let controller : FlutterViewController = window?.rootViewController as! FlutterViewController
    let shareChannel = FlutterMethodChannel(name: "statements/share",
                                              binaryMessenger: controller.binaryMessenger)
    shareChannel.setMethodCallHandler({
      (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in

        if (call.method == "share-file") {
            let argsMap = call.arguments as! NSDictionary
            let filepath = argsMap.value(forKey: "filePath") as? String
            let shareWithLink = argsMap.value(forKey: "shareWithLink") as? Bool
            let shareWithText = argsMap.value(forKey: "shareWithText") as? Bool

            if (filepath != nil && !filepath!.isEmpty) {
                self.shareAudioFile(url: URL(fileURLWithPath: filepath!), shareWithLink: shareWithLink ?? false, shareWithText: shareWithText ?? false);
            }
        }
    })

    let trimChannel = FlutterMethodChannel(name: "bolola/trim",
                                           binaryMessenger: controller.binaryMessenger)
    trimChannel.setMethodCallHandler({
      (call: FlutterMethodCall, result: @escaping FlutterResult) -> Void in
        guard call.method == "trim" else {
            result(FlutterMethodNotImplemented)
            return
        }
        guard let args = call.arguments as? [String: Any],
              let input = args["input"] as? String,
              let output = args["output"] as? String,
              let startMs = (args["startMs"] as? NSNumber)?.int64Value,
              let endMs = (args["endMs"] as? NSNumber)?.int64Value,
              endMs > startMs else {
            result(FlutterError(code: "bad_args", message: "input, output, startMs < endMs required", details: nil))
            return
        }
        self.trimVideo(input: input, output: output, startMs: startMs, endMs: endMs, result: result)
    })

    FirebaseApp.configure()
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

    private func trimVideo(input: String, output: String, startMs: Int64, endMs: Int64, result: @escaping FlutterResult) {
        let asset = AVURLAsset(url: URL(fileURLWithPath: input))
        let outputUrl = URL(fileURLWithPath: output)
        try? FileManager.default.removeItem(at: outputUrl)
        // Re-encode (not passthrough) so the cut is frame-accurate.
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            result(FlutterError(code: "trim_failed", message: "Cannot create export session", details: nil))
            return
        }
        export.outputURL = outputUrl
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true
        export.timeRange = CMTimeRange(start: CMTime(value: startMs, timescale: 1000),
                                       end: CMTime(value: endMs, timescale: 1000))
        export.exportAsynchronously {
            let status = export.status
            let message = export.error?.localizedDescription
            DispatchQueue.main.async {
                if status == .completed {
                    result(output)
                } else {
                    try? FileManager.default.removeItem(at: outputUrl)
                    result(FlutterError(code: "trim_failed", message: message ?? "Export status \(status.rawValue)", details: nil))
                }
            }
        }
    }

    private func shareAudioFile(url:URL, shareWithLink: Bool, shareWithText: Bool) {


        let controller = UIApplication.shared.keyWindow!.rootViewController as! FlutterViewController
        let activityController : UIActivityViewController
        if (shareWithLink) {
            let appStoreUrl = URL(string: "https://apps.apple.com/us/app/id1523054038")
            activityController = UIActivityViewController(activityItems: [url, appStoreUrl!], applicationActivities: nil)
        } else if (shareWithText) {
            let text = URL(string: "Shared from app Bolola")
            activityController = UIActivityViewController(activityItems: [url, text!], applicationActivities: nil)
        } else {
            activityController =
            UIActivityViewController(activityItems: [url], applicationActivities: nil)
        }
         if let popoverController = activityController.popoverPresentationController {
                                popoverController.sourceRect = CGRect(x: UIScreen.main.bounds.width / 2, y: UIScreen.main.bounds.height / 2, width: 0, height: 0)
                            popoverController.sourceView = controller.view
                                popoverController.permittedArrowDirections = UIPopoverArrowDirection(rawValue: 0)
                            }
        controller.present(activityController, animated: true, completion: nil)

    }
}

