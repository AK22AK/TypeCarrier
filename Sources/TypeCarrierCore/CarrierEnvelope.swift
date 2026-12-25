import Foundation

public struct CarrierDeviceIdentity: Codable, Equatable, Sendable {
    public let displayName: String
    public let deviceID: String?

    public init(displayName: String, deviceID: String? = nil) {
        self.displayName = Self.normalizedDisplayName(displayName)
        self.deviceID = deviceID
    }

    /// A device name is at most 63 UTF-8 bytes: the limit DNS-SD (Bonjour) puts on a service instance
    /// name, so the name a person sets is the name every platform can advertise and discover.
    public static let maxDisplayNameBytes = 63

    public static func preferredDisplayName(customName: String?, systemName: String, fallbackName: String = "iPhone") -> String {
        let customDisplayName = limitedDisplayName(customName ?? "")
        if !customDisplayName.isEmpty {
            return customDisplayName
        }

        let systemDisplayName = limitedDisplayName(systemName)
        return systemDisplayName.isEmpty ? fallbackName : systemDisplayName
    }

    /// The trimmed name cut to whole characters within `maxDisplayNameBytes`.
    public static func limitedDisplayName(_ name: String) -> String {
        clippedToByteLimit(normalizedDisplayName(name)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether a name, as the system gives it, is longer than a device name may be.
    public static func exceedsDisplayNameLimit(_ name: String) -> Bool {
        normalizedDisplayName(name).utf8.count > maxDisplayNameBytes
    }

    /// Cuts text to whole characters within `maxDisplayNameBytes`, without trimming: for a field
    /// being typed in.
    public static func clippedToByteLimit(_ text: String) -> String {
        guard text.utf8.count > maxDisplayNameBytes else { return text }
        var clipped = ""
        for character in text {
            guard clipped.utf8.count + String(character).utf8.count <= maxDisplayNameBytes else { break }
            clipped.append(character)
        }
        return clipped
    }

    /// A DNS-SD (Bonjour) instance name must be nonempty and at most 63 UTF-8 bytes.
    /// This transport alias never replaces the stored or envelope display name.
    public static func serviceInstanceName(_ name: String) -> String {
        let alias = limitedDisplayName(name)
        return alias.isEmpty ? "TypeCarrier" : alias
    }

    /// Fits a name into two lines that keep both its start and its end: the text as it is when it
    /// wraps into two lines, otherwise as much of the start as fits on line one and `nameEllipsis` plus as much
    /// of the end as fits on line two. `fitsTwoLines` and `fitsOneLine` measure with the real font.
    public static func twoLineHeadAndTail(
        _ text: String,
        fitsTwoLines: (String) -> Bool,
        fitsOneLine: (String) -> Bool
    ) -> String {
        guard !fitsTwoLines(text) else { return text }
        let characters = Array(text)
        var headCount = longestFitting(upTo: characters.count) { fitsOneLine(String(characters.prefix($0))) }
        // End the start part at a whole word too, when the cut falls inside one.
        if headCount > 0, headCount < characters.count, !characters[headCount - 1].isWhitespace,
           !characters[headCount].isWhitespace,
           let space = characters[..<headCount].lastIndex(where: \.isWhitespace) {
            headCount = space
        }
        let remaining = characters.count - headCount
        var tailCount = longestFitting(upTo: remaining) { fitsOneLine(nameEllipsis + String(characters.suffix($0))) }
        // Start the end part at a whole word when the cut falls inside one and a later space allows it.
        let tailStart = characters.count - tailCount
        if tailStart > 0, !characters[tailStart - 1].isWhitespace, !characters[tailStart].isWhitespace,
           let space = characters[tailStart...].firstIndex(where: \.isWhitespace) {
            tailCount = characters.count - space - 1
        }
        let head = String(characters.prefix(headCount)).trimmingCharacters(in: .whitespaces)
        let tail = String(characters.suffix(tailCount)).trimmingCharacters(in: .whitespaces)
        return head + "\n" + nameEllipsis + tail
    }

    /// Marks what was left out of a long name; the space keeps it apart from the text so it is seen.
    public static let nameEllipsis = "… "

    /// The largest count in 0...limit for which `fits` holds, given that it holds for every smaller count.
    private static func longestFitting(upTo limit: Int, _ fits: (Int) -> Bool) -> Int {
        var low = 0, high = limit
        while low < high {
            let middle = (low + high + 1) / 2
            if fits(middle) { low = middle } else { high = middle - 1 }
        }
        return low
    }

    private static func normalizedDisplayName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct CarrierEnvelope: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case text
        case ack
        case receipt
        case error
        /// Receiver -> phone: the app a paste would land in now. Sent when a session is set up and
        /// whenever it changes, only to peers offering `CarrierHello.capabilityTargetWatch`.
        case target
        /// Phone -> receiver: whether the phone wants `target` envelopes to say if the focus takes
        /// text (`watchesFocus`). Sent when a session is set up and whenever it changes, only to
        /// receivers offering `CarrierHello.capabilityTargetFocus`. Reading the focus turns on the
        /// accessibility tree in Chromium and Electron apps, so receivers do it only while asked.
        case watch
    }

    public let version: Int
    public let kind: Kind
    public let payload: CarrierPayload?
    public let ackID: UUID?
    public let receipt: CarrierDeliveryReceipt?
    public let message: String?
    public let sender: CarrierDeviceIdentity?
    public let target: DeliveryTarget?
    public let watchesFocus: Bool?

    public init(
        version: Int = 1,
        kind: Kind,
        payload: CarrierPayload? = nil,
        ackID: UUID? = nil,
        receipt: CarrierDeliveryReceipt? = nil,
        message: String? = nil,
        sender: CarrierDeviceIdentity? = nil,
        target: DeliveryTarget? = nil,
        watchesFocus: Bool? = nil
    ) {
        self.version = version
        self.kind = kind
        self.payload = payload
        self.ackID = ackID
        self.receipt = receipt
        self.message = message
        self.sender = sender
        self.target = target
        self.watchesFocus = watchesFocus
    }

    public static func text(_ payload: CarrierPayload, sender: CarrierDeviceIdentity? = nil) -> CarrierEnvelope {
        CarrierEnvelope(kind: .text, payload: payload, sender: sender)
    }

    public static func ack(_ id: UUID) -> CarrierEnvelope {
        CarrierEnvelope(kind: .ack, ackID: id)
    }

    public static func receipt(_ receipt: CarrierDeliveryReceipt) -> CarrierEnvelope {
        CarrierEnvelope(kind: .receipt, receipt: receipt)
    }

    public static func error(_ message: String) -> CarrierEnvelope {
        CarrierEnvelope(kind: .error, message: message)
    }

    public static func target(_ target: DeliveryTarget) -> CarrierEnvelope {
        CarrierEnvelope(kind: .target, target: target)
    }

    public static func watch(focus: Bool) -> CarrierEnvelope {
        CarrierEnvelope(kind: .watch, watchesFocus: focus)
    }
}

public enum CarrierCodec {
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public static func encode(_ envelope: CarrierEnvelope) throws -> Data {
        try encoder.encode(envelope)
    }

    public static func decode(_ data: Data) throws -> CarrierEnvelope {
        try decoder.decode(CarrierEnvelope.self, from: data)
    }
}
