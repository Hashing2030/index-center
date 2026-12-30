import Foundation

struct OhMyGPTEmbeddingClient {
    static let defaultBaseURL = URL(string: "https://api.ohmygpt.com/v1")!
    static let defaultModel = "cohere/embed-v5.0-fast"

    enum ClientError: LocalizedError {
        case invalidResponse
        case http(Int, String)
        case malformed

        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "云端返回了无效响应。"
            case .http(let status, let message): return "云端请求失败（HTTP \(status)）：\(message)"
            case .malformed: return "云端返回的向量格式不正确。"
            }
        }
    }

    private struct RequestBody: Encodable {
        let model: String
        let input: [String]
    }

    private struct ResponseBody: Decodable {
        struct Item: Decodable {
            let embedding: [Float]
            let index: Int?
        }
        let data: [Item]
    }

    func embed(
        texts: [String],
        apiKey: String,
        model: String = OhMyGPTEmbeddingClient.defaultModel,
        baseURL: URL = OhMyGPTEmbeddingClient.defaultBaseURL
    ) async throws -> [[Float]] {
        guard !texts.isEmpty else { return [] }
        var request = URLRequest(url: baseURL.appendingPathComponent("embeddings"))
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RequestBody(model: model, input: texts))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? ""
            throw ClientError.http(http.statusCode, String(message.prefix(500)))
        }

        let decoded = try JSONDecoder().decode(ResponseBody.self, from: data)
        guard decoded.data.count == texts.count else { throw ClientError.malformed }
        let ordered = decoded.data.sorted { ($0.index ?? 0) < ($1.index ?? 0) }
        let dimension = ordered.first?.embedding.count ?? 0
        guard dimension > 0, ordered.allSatisfy({ $0.embedding.count == dimension }) else {
            throw ClientError.malformed
        }
        return ordered.map(\.embedding)
    }
}
