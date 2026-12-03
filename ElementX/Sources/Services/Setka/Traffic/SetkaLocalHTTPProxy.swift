//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import Network

final class SetkaLocalHTTPProxy: @unchecked Sendable {
    private let shaper: SetkaTrafficShaper
    private let metricsHandler: @Sendable (Int) -> Void
    private let connectHandler: @Sendable () -> Void

    private let queue = DispatchQueue(label: "io.setka.traffic-proxy")
    private var listener: NWListener?
    private var port: UInt16?

    var proxyURLString: String? {
        guard let port else { return nil }
        return "http://127.0.0.1:\(port)"
    }

    init(shaper: SetkaTrafficShaper,
         metricsHandler: @escaping @Sendable (Int) -> Void,
         connectHandler: @escaping @Sendable () -> Void) {
        self.shaper = shaper
        self.metricsHandler = metricsHandler
        self.connectHandler = connectHandler
    }

    func start() async throws {
        if listener != nil { return }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.acceptLocalOnly = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)

        let listener = try NWListener(using: parameters)
        self.listener = listener

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.port = listener.port?.rawValue
                    continuation.resume()
                case .failed(let error):
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection: connection)
            }

            listener.start(queue: queue)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = nil
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        receiveHeaders(on: connection, buffer: Data())
    }

    private func receiveHeaders(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: SetkaTrafficPolicy.chunkSize) { [weak self] data, _, isComplete, error in
            guard let self else { return }

            if let error {
                MXLog.error("Setka traffic proxy client receive failed: \(error)")
                connection.cancel()
                return
            }

            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }

            guard let headerEndRange = accumulated.range(of: Data([0x0D, 0x0A, 0x0D, 0x0A])) else {
                if isComplete {
                    connection.cancel()
                    return
                }
                receiveHeaders(on: connection, buffer: accumulated)
                return
            }

            let headerData = accumulated.subdata(in: accumulated.startIndex..<headerEndRange.lowerBound)
            let remainder = accumulated.subdata(in: headerEndRange.upperBound..<accumulated.endIndex)

            guard let headers = String(data: headerData, encoding: .utf8) else {
                connection.cancel()
                return
            }

            guard let target = Self.parseConnectTarget(from: headers) else {
                Self.sendResponse("HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n", on: connection)
                connection.cancel()
                return
            }

            connectHandler()
            openRemoteConnection(to: target, clientConnection: connection, initialClientData: remainder)
        }
    }

    private func openRemoteConnection(to target: (host: String, port: UInt16),
                                      clientConnection: NWConnection,
                                      initialClientData: Data) {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(target.host),
                                           port: NWEndpoint.Port(rawValue: target.port)!)
        let remoteConnection = NWConnection(to: endpoint, using: .tcp)

        remoteConnection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                Self.sendResponse("HTTP/1.1 200 Connection Established\r\n\r\n", on: clientConnection)
                Task {
                    await self.startRelay(clientConnection: clientConnection,
                                          remoteConnection: remoteConnection,
                                          initialClientData: initialClientData)
                }
            case .failed(let error):
                MXLog.error("Setka traffic proxy remote connect failed: \(error)")
                clientConnection.cancel()
                remoteConnection.cancel()
            default:
                break
            }
        }

        remoteConnection.start(queue: queue)
    }

    private func startRelay(clientConnection: NWConnection,
                            remoteConnection: NWConnection,
                            initialClientData: Data) async {
        if !initialClientData.isEmpty {
            await shaper.consume(initialClientData.count)
            metricsHandler(initialClientData.count)
            Self.send(data: initialClientData, on: remoteConnection)
        }

        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self] in
                await self?.relay(from: clientConnection, to: remoteConnection)
            }
            group.addTask { [weak self] in
                await self?.relay(from: remoteConnection, to: clientConnection)
            }
        }

        clientConnection.cancel()
        remoteConnection.cancel()
    }

    private func relay(from source: NWConnection, to destination: NWConnection) async {
        while !Task.isCancelled {
            guard let chunk = await Self.receive(from: source, limit: SetkaTrafficPolicy.chunkSize),
                  !chunk.isEmpty else {
                break
            }
            await shaper.consume(chunk.count)
            metricsHandler(chunk.count)
            await Self.sendAsync(data: chunk, on: destination)
        }
    }

    private static func parseConnectTarget(from headers: String) -> (host: String, port: UInt16)? {
        guard let requestLine = headers.split(separator: "\r\n", omittingEmptySubsequences: false).first else {
            return nil
        }

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "CONNECT" else { return nil }

        let hostPort = String(parts[1])
        if let colonIndex = hostPort.lastIndex(of: ":"),
           colonIndex != hostPort.startIndex {
            let host = String(hostPort[..<colonIndex])
            let portString = String(hostPort[hostPort.index(after: colonIndex)...])
            guard let port = UInt16(portString) else { return nil }
            return (host, port)
        }

        return (hostPort, 443)
    }

    private static func sendResponse(_ response: String, on connection: NWConnection) {
        guard let data = response.data(using: .utf8) else { return }
        send(data: data, on: connection)
    }

    private static func send(data: Data, on connection: NWConnection) {
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    private static func sendAsync(data: Data, on connection: NWConnection) async {
        await withCheckedContinuation { continuation in
            connection.send(content: data, completion: .contentProcessed { _ in
                continuation.resume()
            })
        }
    }

    private static func receive(from connection: NWConnection, limit: Int) async -> Data? {
        while !Task.isCancelled {
            let chunk: Data? = await withCheckedContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: limit) { data, _, isComplete, error in
                    if let error {
                        MXLog.error("Setka traffic proxy relay receive failed: \(error)")
                        continuation.resume(returning: nil)
                        return
                    }

                    if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else if isComplete {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(returning: Data())
                    }
                }
            }

            if let chunk, !chunk.isEmpty {
                return chunk
            }
            if chunk == nil {
                return nil
            }
        }

        return nil
    }
}
