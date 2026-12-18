import Flutter
import Photos
import Vision
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Bildirim temsilcisi bu sınıf: FlutterAppDelegate çağrıları eklentilere
    // (firebase_messaging) iletir; katılım düğmeleri burada yakalanır.
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    AttendActions.registerCategory(center)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if AttendActions.handle(response, completion: completionHandler) { return }
    super.userNotificationCenter(
      center, didReceive: response, withCompletionHandler: completionHandler)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LigMasasiInstagram") {
      InstagramShare.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LigMasasiCutout") {
      PersonMask.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "LigMasasiCapture") {
      CaptureGuard.register(messenger: registrar.messenger())
    }
  }
}

/// Turnuva fotoğrafının anlık dekupesi: kişinin ön plan maskesi (Apple
/// Vision, cihazda; fotoğraf telefondan çıkmaz). Maske 0–255 gri tonlu,
/// satır satır yukarıdan aşağı; kırpma ve saydam PNG Dart tarafında yapılır.
/// iOS 17+: Mac betiğiyle aynı istek (VNGenerateForegroundInstanceMaskRequest);
/// daha eski sürümde kişi maskesi (VNGeneratePersonSegmentationRequest).
enum PersonMask {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "ligmasasi/cutout", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "personMask" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
            let bytes = args["bytes"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "args", message: "Görsel yok", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let out = mask(bytes.data)
        DispatchQueue.main.async { result(out) }
      }
    }
  }

  private static func mask(_ data: Data) -> Any {
    guard let ci = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
      return FlutterError(code: "image", message: "Görsel açılamadı", details: nil)
    }
    let handler = VNImageRequestHandler(ciImage: ci)
    do {
      if #available(iOS 17.0, *) {
        let fg = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([fg])
        guard let obs = fg.results?.first else { return ["w": 0, "h": 0] }
        let buf = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
        var out = bytes(of: buf)
        out["instances"] = obs.allInstances.count
        return out
      }
      let req = VNGeneratePersonSegmentationRequest()
      req.qualityLevel = .accurate
      req.outputPixelFormat = kCVPixelFormatType_OneComponent8
      try handler.perform([req])
      guard let obs = req.results?.first else { return ["w": 0, "h": 0] }
      return bytes(of: obs.pixelBuffer)
    } catch {
      return FlutterError(code: "vision", message: error.localizedDescription, details: nil)
    }
  }

  /// Tek kanallı maske (8 bit ya da 32 bit float) → 0–255 baytlar.
  private static func bytes(of buf: CVPixelBuffer) -> [String: Any] {
    CVPixelBufferLockBaseAddress(buf, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
    let w = CVPixelBufferGetWidth(buf), h = CVPixelBufferGetHeight(buf)
    let row = CVPixelBufferGetBytesPerRow(buf)
    guard let base = CVPixelBufferGetBaseAddress(buf) else { return ["w": 0, "h": 0] }
    let isFloat = CVPixelBufferGetPixelFormatType(buf) == kCVPixelFormatType_OneComponent32Float
    var out = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h {
      let line = base.advanced(by: y * row)
      if isFloat {
        let p = line.assumingMemoryBound(to: Float32.self)
        for x in 0..<w {
          out[y * w + x] = UInt8(max(0, min(255, (p[x] * 255).rounded())))
        }
      } else {
        let p = line.assumingMemoryBound(to: UInt8.self)
        for x in 0..<w { out[y * w + x] = p[x] }
      }
    }
    return ["mask": FlutterStandardTypedData(bytes: Data(out)), "w": w, "h": h]
  }
}

/// Görseli Instagram uygulamasında açar (Android'deki MainActivity ile aynı
/// kanal): hikâye düzenleyicisi ya da gönderi ekranı. Paylaşım Instagram'da o
/// an açık olan hesaptan yapılır.
enum InstagramShare {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "ligmasasi/instagram", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "isInstalled":
        result(canOpen("instagram://app"))
      case "shareMany":
        guard let args = call.arguments as? [String: Any],
              let list = args["images"] as? [FlutterStandardTypedData], !list.isEmpty else {
          result(FlutterError(code: "args", message: "Görsel yok", details: nil))
          return
        }
        shareMany(list.map { $0.data }, result: result)
      case "share":
        guard let args = call.arguments as? [String: Any],
              let bytes = args["bytes"] as? FlutterStandardTypedData else {
          result(FlutterError(code: "args", message: "Görsel yok", details: nil))
          return
        }
        let story = args["story"] as? Bool ?? false
        let appId = (args["appId"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        if args["video"] as? Bool ?? false {
          if story && !appId.isEmpty && shareStory(bytes.data, appId: appId, video: true) {
            result(true)
          } else if !story {
            sharePostVideo(bytes.data, result: result)
          } else {
            result(shareVideoSheet(bytes.data))
          }
          return
        }
        if story && !appId.isEmpty && shareStory(bytes.data, appId: appId) {
          result(true)
        } else {
          sharePost(bytes.data, result: result)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Çoklu gönderi (afiş + maç fotoğrafları): iOS'ta Instagram'a doğrudan
  /// çoklu görsel verilemiyor. Hepsi Fotoğraflar'a kaydedilir, Instagram ilk
  /// görselle (afiş) açılır; kalanlar en son kaydedilenler olarak çoklu
  /// seçimde hazır. İzin yoksa paylaşım menüsü.
  private static func shareMany(_ items: [Data], result: @escaping FlutterResult) {
    let images = items.prefix(10).compactMap { UIImage(data: $0) }
    guard !images.isEmpty else {
      result("none")
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async { result(shareSheet(images) ? "sheet" : "none") }
        return
      }
      var ids: [String] = []
      PHPhotoLibrary.shared().performChanges({
        // Sondan başa kaydedilir: galeride en yeni (en üstte) afiş olur.
        for image in images.reversed() {
          if let id = PHAssetChangeRequest.creationRequestForAsset(from: image)
            .placeholderForCreatedAsset?.localIdentifier {
            ids.append(id)
          }
        }
      }) { ok, _ in
        DispatchQueue.main.async {
          if ok, let first = ids.last,
             let url = URL(string: "instagram://library?LocalIdentifier=\(first)"),
             UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            result("gallery")
          } else {
            result(shareSheet(images) ? "sheet" : "none")
          }
        }
      }
    }
  }

  private static func shareSheet(_ images: [UIImage]) -> Bool {
    let root = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
      .first
    guard var top = root else { return false }
    while let presented = top.presentedViewController { top = presented }
    let sheet = UIActivityViewController(activityItems: images, applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
    top.present(sheet, animated: true)
    return true
  }

  private static func canOpen(_ s: String) -> Bool {
    guard let url = URL(string: s) else { return false }
    return UIApplication.shared.canOpenURL(url)
  }

  /// Hikâye: görsel panoya konur, Instagram'ın hikâye düzenleyicisi açılır.
  private static func shareStory(_ data: Data, appId: String, video: Bool = false) -> Bool {
    guard let url = URL(string: "instagram-stories://share?source_application=\(appId)"),
          UIApplication.shared.canOpenURL(url) else { return false }
    let key = video
      ? "com.instagram.sharedSticker.backgroundVideo"
      : "com.instagram.sharedSticker.backgroundImage"
    UIPasteboard.general.setItems(
      [[key: data]],
      options: [.expirationDate: Date().addingTimeInterval(300)]
    )
    UIApplication.shared.open(url)
    return true
  }

  /// Gönderi: görsel fotoğraflara kaydedilir, Instagram o fotoğrafla açılır
  /// (gönderi / hikâye seçimi Instagram'da). Olmazsa paylaşım menüsü.
  private static func sharePost(_ data: Data, result: @escaping FlutterResult) {
    guard let image = UIImage(data: data) else {
      result(false)
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async { result(shareSheet(image)) }
        return
      }
      var localId: String?
      PHPhotoLibrary.shared().performChanges({
        localId = PHAssetChangeRequest.creationRequestForAsset(from: image)
          .placeholderForCreatedAsset?.localIdentifier
      }) { ok, _ in
        DispatchQueue.main.async {
          if ok, let id = localId,
             let url = URL(string: "instagram://library?LocalIdentifier=\(id)"),
             UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            result(true)
          } else {
            result(shareSheet(image))
          }
        }
      }
    }
  }

  /// Yatay kesit Instagram gönderisi: video Fotoğraflar'a kaydedilir,
  /// Instagram o videoyla açılır. İzin yoksa / açılamazsa paylaşım menüsü.
  private static func sharePostVideo(_ data: Data, result: @escaping FlutterResult) {
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("lig-masasi_\(Int(Date().timeIntervalSince1970)).mp4")
    guard (try? data.write(to: file)) != nil else {
      result(false)
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async { result(shareVideoSheet(data)) }
        return
      }
      var localId: String?
      PHPhotoLibrary.shared().performChanges({
        localId = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)?
          .placeholderForCreatedAsset?.localIdentifier
      }) { ok, _ in
        DispatchQueue.main.async {
          if ok, let id = localId,
             let url = URL(string: "instagram://library?LocalIdentifier=\(id)"),
             UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            result(true)
          } else {
            result(shareVideoSheet(data))
          }
        }
      }
    }
  }

  /// Gol kesiti: Instagram hikâyesi açılamazsa paylaşım menüsü (dosya).
  private static func shareVideoSheet(_ data: Data) -> Bool {
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("gol_\(Int(Date().timeIntervalSince1970)).mp4")
    guard (try? data.write(to: file)) != nil else { return false }
    let root = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
      .first
    guard var top = root else { return false }
    while let presented = top.presentedViewController { top = presented }
    let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
    top.present(sheet, animated: true)
    return true
  }

  private static func shareSheet(_ image: UIImage) -> Bool {
    let root = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
      .first
    guard var top = root else { return false }
    while let presented = top.presentedViewController { top = presented }
    let sheet = UIActivityViewController(activityItems: [image], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
    top.present(sheet, animated: true)
    return true
  }
}

/// Katılım Durum Sorgulama bildirimindeki Geliyorum / Gelemiyorum düğmeleri.
/// send-push bildirime "attend" kategorisini ve oyuncunun kişisel anahtarını
/// koyar; düğme uygulamayı açmadan attendance_link_answer çağırır (oturum
/// gerekmez), sonucu kısa bir bildirimle söyler.
enum AttendActions {
  static let category = "attend"
  static let yes = "attend_yes"
  static let no = "attend_no"

  static func registerCategory(_ center: UNUserNotificationCenter) {
    let cat = UNNotificationCategory(
      identifier: category,
      actions: [
        UNNotificationAction(identifier: yes, title: "Geliyorum", options: []),
        UNNotificationAction(identifier: no, title: "Gelemiyorum", options: []),
      ],
      intentIdentifiers: [],
      options: []
    )
    center.getNotificationCategories { existing in
      var all = existing.filter { $0.identifier != category }
      all.insert(cat)
      center.setNotificationCategories(all)
    }
  }

  /// Düğmeyse cevabı gönderir ve true döner; değilse false (normal akış).
  static func handle(
    _ response: UNNotificationResponse, completion: @escaping () -> Void
  ) -> Bool {
    let action = response.actionIdentifier
    guard action == yes || action == no else { return false }
    let info = response.notification.request.content.userInfo
    let token = info["k"] as? String ?? ""
    let poll = info["poll"] as? String ?? ""
    let api = info["api"] as? String ?? ""
    let key = info["key"] as? String ?? ""
    let body = response.notification.request.content.body
    let status = action == yes ? "yes" : "no"
    guard !token.isEmpty, !poll.isEmpty, !api.isEmpty, !key.isEmpty,
          let url = URL(string: "\(api)/rest/v1/rpc/attendance_link_answer") else {
      notify(ok: false, status: status, body: body, completion: completion)
      return true
    }
    var req = URLRequest(url: url, timeoutInterval: 20)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(key, forHTTPHeaderField: "apikey")
    req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    req.httpBody = try? JSONSerialization.data(withJSONObject: [
      "p_token": token, "p_poll_id": poll, "p_status": status,
    ])
    // Uygulama arka planda kısa süre uyanık kalır; istek bitene dek.
    var bg = UIBackgroundTaskIdentifier.invalid
    bg = UIApplication.shared.beginBackgroundTask {
      UIApplication.shared.endBackgroundTask(bg)
    }
    URLSession.shared.dataTask(with: req) { _, res, err in
      let code = (res as? HTTPURLResponse)?.statusCode ?? 0
      let ok = err == nil && code >= 200 && code < 300
      notify(ok: ok, status: status, body: body) {
        completion()
        UIApplication.shared.endBackgroundTask(bg)
      }
    }.resume()
    return true
  }

  private static func notify(
    ok: Bool, status: String, body: String, completion: @escaping () -> Void
  ) {
    let c = UNMutableNotificationContent()
    c.title = ok
      ? (status == "yes" ? "Kaydedildi: Geliyorsun" : "Kaydedildi: Gelemiyorsun")
      : "Cevap kaydedilemedi"
    c.body = ok ? body : "Uygulamayı açıp tekrar dene."
    let req = UNNotificationRequest(
      identifier: "attend-result-\(UUID().uuidString)", content: c, trigger: nil)
    UNUserNotificationCenter.current().add(req) { _ in
      DispatchQueue.main.async { completion() }
    }
  }
}

/// Video ekranlarında ekran kaydı engeli (Dart: CaptureGuard). iOS kaydı
/// engellemeye izin vermez; kayıt (ya da yansıtma) başlayınca Dart'a
/// bildirilir, video durdurulup örtülür. Ekran görüntüsü serbest.
enum CaptureGuard {
  private static var channel: FlutterMethodChannel?
  private static var observer: NSObjectProtocol?

  static func register(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "ligmasasi/capture", binaryMessenger: messenger)
    channel = ch
    ch.setMethodCallHandler { call, result in
      guard call.method == "guard" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let on = (call.arguments as? Bool) ?? false
      if let o = observer {
        NotificationCenter.default.removeObserver(o)
        observer = nil
      }
      if on {
        observer = NotificationCenter.default.addObserver(
          forName: UIScreen.capturedDidChangeNotification,
          object: nil,
          queue: .main
        ) { _ in
          channel?.invokeMethod("captured", arguments: UIScreen.main.isCaptured)
        }
        result(UIScreen.main.isCaptured)
      } else {
        result(false)
      }
    }
  }
}
