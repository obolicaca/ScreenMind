import Foundation

public struct SSEEvent: Equatable, Sendable {
    public let event: String?
    public let data: String
    public let id: String?

    public var isDone: Bool {
        data.trimmingCharacters(in: .whitespacesAndNewlines) == "[DONE]"
    }

    public init(event: String? = nil, data: String, id: String? = nil) {
        self.event = event
        self.data = data
        self.id = id
    }
}

/// Zero-dependency incremental Server-Sent Events (SSE) parser.
/// Handles arbitrary network chunk splits (including mid-UTF-8 sequences and split CRLF pairs),
/// comment lines starting with `:`, multi-line `data:` concatenation, `event:`/`id:` fields, and `[DONE]`.
public struct SSEParser: Sendable {
    private var byteBuffer: [UInt8] = []
    private var skipLeadingLF = false
    private var isFirstLine = true

    private var currentEvent: String?
    private var currentID: String?
    private var dataLines: [String] = []
    private var hasData = false

    public init() {}

    public mutating func feed(_ chunk: Data) -> [SSEEvent] {
        var emitted: [SSEEvent] = []
        byteBuffer.reserveCapacity(byteBuffer.count + chunk.count)

        for byte in chunk {
            if skipLeadingLF {
                skipLeadingLF = false
                if byte == 0x0A {
                    continue
                }
            }

            if byte == 0x0A {
                if let event = consumeLineBytes() {
                    emitted.append(event)
                }
            } else if byte == 0x0D {
                skipLeadingLF = true
                if let event = consumeLineBytes() {
                    emitted.append(event)
                }
            } else {
                byteBuffer.append(byte)
            }
        }

        return emitted
    }

    public mutating func feed(_ text: String) -> [SSEEvent] {
        feed(Data(text.utf8))
    }

    public mutating func finish() -> [SSEEvent] {
        var emitted: [SSEEvent] = []
        if !byteBuffer.isEmpty {
            if let event = consumeLineBytes() {
                emitted.append(event)
            }
        }
        if let trailing = flushPendingEvent() {
            emitted.append(trailing)
        }
        return emitted
    }

    private mutating func consumeLineBytes() -> SSEEvent? {
        var line = String(decoding: byteBuffer, as: UTF8.self)
        byteBuffer.removeAll(keepingCapacity: true)

        if isFirstLine {
            isFirstLine = false
            if line.hasPrefix("\u{FEFF}") {
                line.removeFirst()
            }
        }

        return processLine(line)
    }

    private mutating func processLine(_ line: String) -> SSEEvent? {
        if line.isEmpty {
            return flushPendingEvent()
        }

        // Comment line per WHATWG EventSource specification.
        if line.hasPrefix(":") {
            return nil
        }

        let field: String
        var value: String
        if let colonIndex = line.firstIndex(of: ":") {
            field = String(line[..<colonIndex])
            let afterColon = line.index(after: colonIndex)
            value = String(line[afterColon...])
            if value.hasPrefix(" ") {
                value.removeFirst()
            }
        } else {
            field = line
            value = ""
        }

        switch field {
        case "event":
            currentEvent = value
        case "data":
            dataLines.append(value)
            hasData = true
        case "id":
            if !value.contains("\u{0000}") {
                currentID = value
            }
        default:
            break
        }

        return nil
    }

    private mutating func flushPendingEvent() -> SSEEvent? {
        defer {
            currentEvent = nil
            currentID = nil
            dataLines.removeAll(keepingCapacity: true)
            hasData = false
        }

        guard hasData else { return nil }
        let payload = dataLines.joined(separator: "\n")
        return SSEEvent(event: currentEvent, data: payload, id: currentID)
    }
}
