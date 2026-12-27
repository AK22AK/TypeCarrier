import Foundation

public struct CarrierRecord: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case draft
        case outgoing
        case incoming
    }

    public enum Status: String, Codable, Sendable {
        case draft
        case queued
        case sent
        case received
        case pastePosted
        case pasteUnverified
        case pasteFailed
        case failed
    }

    public let id: UUID
    public let payloadID: UUID?
    public let kind: Kind
    public var status: Status
    public var text: String
    public let createdAt: Date
    public var updatedAt: Date
    public var detail: String?
    public var sourceDeviceID: String?
    public var sourceDeviceName: String?
    /// The device this record was sent to (sender only).
    public var targetDeviceName: String?
    /// The app that was in front on the receiver: when it pasted this record, or, on the sender, as
    /// last reported when it was sent.
    public var targetAppName: String?
    public var targetBundleIdentifier: String?

    public init(
        id: UUID = UUID(),
        payloadID: UUID? = nil,
        kind: Kind,
        status: Status,
        text: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        detail: String? = nil,
        sourceDeviceName: String? = nil,
        sourceDeviceID: String? = nil,
        targetDeviceName: String? = nil,
        targetAppName: String? = nil,
        targetBundleIdentifier: String? = nil
    ) {
        self.id = id
        self.payloadID = payloadID
        self.kind = kind
        self.status = status
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.detail = detail
        self.sourceDeviceName = sourceDeviceName
        self.sourceDeviceID = sourceDeviceID
        self.targetDeviceName = targetDeviceName
        self.targetAppName = targetAppName
        self.targetBundleIdentifier = targetBundleIdentifier
    }
}
