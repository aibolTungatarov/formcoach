/// One event of a `text/event-stream` response.
struct ServerSentEvent: Equatable {
    var name: String
    var data: String
}

/// Parses an event stream byte by byte. `AsyncBytes.lines` can't be used for this:
/// it skips empty lines, and those are what separates events.
struct ServerSentEventParser {
    private var line: [UInt8] = []
    private var name = ""
    private var data: [String] = []

    /// Returns an event when `byte` completes one.
    mutating func consume(_ byte: UInt8) -> ServerSentEvent? {
        guard byte == UInt8(ascii: "\n") else {
            line.append(byte)
            return nil
        }
        if line.last == UInt8(ascii: "\r") { line.removeLast() }
        let text = String(decoding: line, as: UTF8.self)
        line.removeAll(keepingCapacity: true)
        return consume(line: text)
    }

    private mutating func consume(line: String) -> ServerSentEvent? {
        if line.isEmpty {
            defer { (name, data) = ("", []) }
            guard !data.isEmpty else { return nil }
            return ServerSentEvent(name: name.isEmpty ? "message" : name, data: data.joined(separator: "\n"))
        }
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        var value = parts.count > 1 ? parts[1] : ""
        if value.hasPrefix(" ") { value.removeFirst() }
        switch parts[0] {
        case "event": name = String(value)
        case "data": data.append(String(value))
        default: break // Comments (empty field name), `id` and `retry` mean nothing here.
        }
        return nil
    }
}
