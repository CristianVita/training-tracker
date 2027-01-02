import EventKit
import Flutter
import UIKit

/// Calendar reading through EventKit. The backup file methods are Android only.
public class PhonePlugin: NSObject, FlutterPlugin {
  private let store = EKEventStore()

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "phone", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(PhonePlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "hasCalendarPermission":
      result(hasPermission())
    case "requestCalendarPermission":
      requestPermission(result)
    case "calendarEvents":
      guard let args = call.arguments as? [String: Any],
        let from = args["from"] as? NSNumber,
        let to = args["to"] as? NSNumber
      else {
        result(FlutterError(code: "failed", message: "Missing dates", details: nil))
        return
      }
      result(events(from: date(from), to: date(to)))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func date(_ millis: NSNumber) -> Date {
    return Date(timeIntervalSince1970: millis.doubleValue / 1000)
  }

  private func hasPermission() -> Bool {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(iOS 17.0, *) {
      return status == .fullAccess
    }
    return status == .authorized
  }

  private func requestPermission(_ result: @escaping FlutterResult) {
    let done: (Bool, Error?) -> Void = { granted, _ in
      DispatchQueue.main.async { result(granted) }
    }
    if #available(iOS 17.0, *) {
      store.requestFullAccessToEvents(completion: done)
    } else {
      store.requestAccess(to: .event, completion: done)
    }
  }

  private func events(from: Date, to: Date) -> [[String: Any]] {
    if !hasPermission() { return [] }
    let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
    return store.events(matching: predicate)
      .filter { event in
        let declined = event.attendees?.contains {
          $0.isCurrentUser && $0.participantStatus == .declined
        } ?? false
        return !event.isAllDay && event.status != .canceled && !declined
      }
      .map { event in
        [
          "title": event.title ?? "",
          "start": Int64(event.startDate.timeIntervalSince1970 * 1000),
          "end": Int64(event.endDate.timeIntervalSince1970 * 1000),
        ]
      }
  }
}
