import Foundation

/// What to ask a JSON-RPC server that reads and writes one message per line: an opening request, then the rest once the
/// server has answered it.
struct RPCConversation: Equatable, Sendable {
    /// What to do after a line from the server.
    enum Step: Equatable {
        case wait
        case send([String])
        case finish
    }

    /// A server's answer to one request.
    enum Reply {
        case result([String: Any])
        case failure(code: Int?, message: String)
    }

    /// The first request, whose id is 0.
    let opening: String
    /// The messages to send once the opening request is answered.
    let followUps: [String]
    /// The ids of the requests among them that have no answer yet.
    private(set) var awaited: Set<Int>

    /// Creates a conversation.
    ///
    /// - Parameters:
    ///   - opening: The first request, with id 0.
    ///   - followUps: The messages to send once it is answered.
    ///   - awaited: The ids of the requests among them.
    init(opening: String, followUps: [String], awaited: Set<Int>) {
        self.opening = opening
        self.followUps = followUps
        self.awaited = awaited
    }

    /// Takes the next line from the server.
    ///
    /// - Parameter line: One line of its output.
    /// - Returns: What to do next.
    mutating func receive(_ line: String) -> Step {
        guard let (id, reply) = Self.reply(line) else { return .wait }
        if id == 0 {
            if case .failure = reply { return .finish }
            return .send(followUps)
        }
        awaited.remove(id)
        return awaited.isEmpty ? .finish : .wait
    }

    /// Collects the server's answers, skipping its notifications, its own requests and lines that aren't JSON.
    ///
    /// - Parameter lines: The lines it printed.
    /// - Returns: The answers by request id.
    static func replies(in lines: [String]) -> [Int: Reply] {
        Dictionary(lines.compactMap(reply), uniquingKeysWith: { first, _ in first })
    }

    private static func reply(_ line: String) -> (Int, Reply)? {
        guard let message = JSON.object(line), message["method"] == nil, let id = JSON.integer(message["id"]) else {
            return nil
        }
        if let error = message["error"] as? [String: Any] {
            return (id, .failure(code: JSON.integer(error["code"]), message: error["message"] as? String ?? ""))
        }
        return (id, .result(message["result"] as? [String: Any] ?? [:]))
    }
}
