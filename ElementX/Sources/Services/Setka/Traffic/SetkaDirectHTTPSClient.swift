//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import Network
import Security
import Synchronization

/// HTTPS client that bypasses CFNetwork DNS when URLSession fails with cannotFindHost (-1003).
///
/// Resolves the hostname via DNS-over-HTTPS to a literal resolver IP, then opens an
/// `NWConnection` with the correct TLS SNI. Used when VPN/`utun` poisons URLSession's NW cache
/// while the Matrix Rust HTTP stack still works.
enum SetkaDirectHTTPSClient {
    private static let dohResolvers = [
        "https://1.1.1.1/dns-query",
        "https://8.8.8.8/resolve"
    ]
    private static let resolveCache = Mutex<[String: CacheEntry]>([:])

    private struct CacheEntry {
        var addresses: [String]
        var expiresAt: Date
    }

    static func send(method: String,
                     url: URL,
                     headers: [String: String],
                     body: Data?,
                     timeout: Duration = .seconds(20)) async throws -> (data: Data, statusCode: Int) {
        guard let host = url.host, !host.isEmpty else {
            throw SetkaDirectHTTPSError.invalidURL
        }

        let port = UInt16(url.port ?? (url.scheme == "http" ? 80 : 443))
        let useTLS = (url.scheme ?? "https").lowercased() != "http"
        let addresses = try await resolveAddresses(for: host)
        var lastError: Error = SetkaDirectHTTPSError.resolutionFailed

        for address in addresses {
            do {
                return try await perform(method: method,
                                         url: url,
                                         host: host,
                                         address: address,
                                         port: port,
                                         useTLS: useTLS,
                                         headers: headers,
                                         body: body,
                                         timeout: timeout)
            } catch {
                lastError = error
                MXLog.error("Setka direct HTTPS failed via \(address): \(error)")
            }
        }

        throw lastError
    }

    // MARK: - DNS-over-HTTPS

    private static func resolveAddresses(for host: String) async throws -> [String] {
        let cached = resolveCache.withLock { state -> [String]? in
            guard let entry = state[host], entry.expiresAt > Date() else { return nil }
            return entry.addresses
        }
        if let cached, !cached.isEmpty {
            return cached
        }

        var addresses: [String] = []
        for resolver in dohResolvers {
            if let resolved = try? await queryDoH(host: host, resolverBase: resolver), !resolved.isEmpty {
                addresses = resolved
                break
            }
        }

        guard !addresses.isEmpty else {
            throw SetkaDirectHTTPSError.resolutionFailed
        }

        resolveCache.withLock { state in
            state[host] = CacheEntry(addresses: addresses, expiresAt: Date().addingTimeInterval(60))
        }
        return addresses
    }

    private static func queryDoH(host: String, resolverBase: String) async throws -> [String] {
        var components = URLComponents(string: resolverBase)
        components?.queryItems = [
            URLQueryItem(name: "name", value: host),
            URLQueryItem(name: "type", value: "A")
        ]
        guard let url = components?.url else { throw SetkaDirectHTTPSError.resolutionFailed }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/dns-json", forHTTPHeaderField: "Accept")

        // Literal-IP DoH endpoints avoid the broken named-host NW cache.
        let session = URLSession(configuration: .ephemeral)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw SetkaDirectHTTPSError.resolutionFailed
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let answers = json?["Answer"] as? [[String: Any]] ?? []
        return answers.compactMap { answer in
            guard let type = answer["type"] as? Int, type == 1,
                  let address = answer["data"] as? String else { return nil }
            return address
        }
    }

    // MARK: - NWConnection

    private static func perform(method: String,
                                url: URL,
                                host: String,
                                address: String,
                                port: UInt16,
                                useTLS: Bool,
                                headers: [String: String],
                                body: Data?,
                                timeout: Duration) async throws -> (Data, Int) {
        let parameters: NWParameters
        if useTLS {
            let tlsOptions = NWProtocolTLS.Options()
            host.withCString { serverName in
                sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, serverName)
            }
            parameters = NWParameters(tls: tlsOptions, tcp: .init())
        } else {
            parameters = .tcp
        }

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw SetkaDirectHTTPSError.invalidURL
        }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(address), port: nwPort)
        let connection = NWConnection(to: endpoint, using: parameters)

        try await withTimeout(timeout) {
            try await connect(connection)
        }

        defer { connection.cancel() }

        let path = url.urlPathAndQuery
        var headerLines = [
            "\(method.uppercased()) \(path) HTTP/1.1",
            "Host: \(host)",
            "Connection: close",
            "Accept: application/json"
        ]
        for (key, value) in headers where key.caseInsensitiveCompare("Host") != .orderedSame
            && key.caseInsensitiveCompare("Accept") != .orderedSame {
            headerLines.append("\(key): \(value)")
        }
        if let body {
            headerLines.append("Content-Length: \(body.count)")
            if headers.keys.contains(where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }) == false {
                headerLines.append("Content-Type: application/json")
            }
        } else {
            headerLines.append("Content-Length: 0")
        }

        var requestData = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if let body {
            requestData.append(body)
        }

        try await send(requestData, on: connection)
        let responseData = try await receiveCompleteHTTPMessage(on: connection)
        return try parseHTTPResponse(responseData)
    }

    private static func connect(_ connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.stateUpdateHandler = nil
                    continuation.resume()
                case .failed(let error):
                    connection.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                case .cancelled:
                    connection.stateUpdateHandler = nil
                    continuation.resume(throwing: SetkaDirectHTTPSError.cancelled)
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        }
    }

    private static func send(_ data: Data, on connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private static func receiveCompleteHTTPMessage(on connection: NWConnection) async throws -> Data {
        var buffer = Data()
        while true {
            let chunk: Data? = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                        return
                    }
                    continuation.resume(returning: isComplete ? nil : Data())
                }
            }

            guard let chunk else {
                break
            }
            if !chunk.isEmpty {
                buffer.append(chunk)
            }
            if isCompleteHTTPMessage(buffer) {
                return buffer
            }
            if chunk.isEmpty {
                break
            }
        }

        guard !buffer.isEmpty else {
            throw SetkaDirectHTTPSError.invalidResponse
        }
        return buffer
    }

    private static func isCompleteHTTPMessage(_ data: Data) -> Bool {
        guard let headerEnd = data.range(of: Data([0x0D, 0x0A, 0x0D, 0x0A])) else { return false }
        let headerData = data.subdata(in: data.startIndex..<headerEnd.lowerBound)
        guard let headerString = String(data: headerData, encoding: .utf8) else { return false }

        let bodyLength = data.count - headerEnd.upperBound
        if let lengthLine = headerString.split(separator: "\r\n").first(where: { $0.lowercased().hasPrefix("content-length:") }) {
            let value = lengthLine.split(separator: ":", maxSplits: 1).last?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let length = value.flatMap(Int.init) {
                return bodyLength >= length
            }
        }
        return false
    }

    private static func parseHTTPResponse(_ data: Data) throws -> (Data, Int) {
        guard let headerEnd = data.range(of: Data([0x0D, 0x0A, 0x0D, 0x0A])) else {
            throw SetkaDirectHTTPSError.invalidResponse
        }

        let headerData = data.subdata(in: data.startIndex..<headerEnd.lowerBound)
        guard let headerString = String(data: headerData, encoding: .utf8),
              let statusLine = headerString.split(separator: "\r\n").first else {
            throw SetkaDirectHTTPSError.invalidResponse
        }

        let statusParts = statusLine.split(separator: " ")
        guard statusParts.count >= 2, let statusCode = Int(statusParts[1]) else {
            throw SetkaDirectHTTPSError.invalidResponse
        }

        var body = data.subdata(in: headerEnd.upperBound..<data.endIndex)
        if let lengthLine = headerString.split(separator: "\r\n").first(where: { $0.lowercased().hasPrefix("content-length:") }) {
            let value = lengthLine.split(separator: ":", maxSplits: 1).last?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let length = value.flatMap(Int.init), body.count > length {
                body = body.prefix(length)
            }
        }

        return (Data(body), statusCode)
    }

    private static func withTimeout<T: Sendable>(_ timeout: Duration,
                                                 operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw SetkaDirectHTTPSError.timeout
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }
}

private enum SetkaDirectHTTPSError: Error {
    case invalidURL
    case resolutionFailed
    case invalidResponse
    case cancelled
    case timeout
}

private extension URL {
    var urlPathAndQuery: String {
        var value = path.isEmpty ? "/" : path
        if let query, !query.isEmpty {
            value += "?\(query)"
        }
        return value
    }
}
