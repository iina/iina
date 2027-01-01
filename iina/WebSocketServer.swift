//
//  WebSocketServer.swift
//  iina
//
//  Created by Hechen Li on 8/8/23.
//  Copyright © 2023 lhc. All rights reserved.
//

import Foundation
import Network


protocol WebSocketServerDelegate {
  func stateUpdated(_ server: WebSocketServer, state: NWListener.State)
  func newConnection(_ conn: NWConnection, connID: String)
  func connection(_ conn: String, stateUpdated state: NWConnection.State)
  func connection(_ conn: String, receivedData data: Data, context: NWConnection.ContentContext)
}


class WebSocketServer {
  enum SendResult {
    case success
    case noConnection
    case failure(NWError)
  }

  let label: String
  var delegate: WebSocketServerDelegate?

  var listener: NWListener
  private var connections: [String: NWConnection] = [:]
  var timer: Timer?

  private var isStopped = false

  lazy var serverQueue = DispatchQueue(label: "IINAWebSocketServer.\(self.label)")
  let subsystem: Logger.Subsystem

  init?(port: UInt16, label: String, logger: Logger.Subsystem? = nil) {
    self.label = label
    self.subsystem = logger ?? Logger.makeSubsystem("ws-server")
    // TODO: Support TLS
    let parameters = NWParameters(tls: nil)
    parameters.allowLocalEndpointReuse = true
    parameters.includePeerToPeer = true

    let wsOptions = NWProtocolWebSocket.Options()
    wsOptions.autoReplyPing = true
    parameters.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

    do {
      if let port = NWEndpoint.Port(rawValue: port) {
        listener = try NWListener(using: parameters, on: port)
      } else {
        Logger.log("Cannot start WebSocket server on port \(port)", level: .error, subsystem: subsystem)
        return nil
      }
    } catch {
      Logger.log(error.localizedDescription, level: .error, subsystem: subsystem)
      return nil
    }
  }

  func start() {
    listener.newConnectionHandler = { [weak self] connection in
      guard let self, !self.isStopped else {
        connection.cancel()
        return
      }
      self.handleNewConnection(connection)
    }
    listener.stateUpdateHandler = { [weak self] state in
      guard let self, !self.isStopped else { return }
      self.handleStateUpdate(state)
    }
    // No error will be thrown here. If the port is in use, the server will fail immediately
    listener.start(queue: serverQueue)
  }

  func stop(notify: Bool = true) {
    serverQueue.async { [self] in
      stopOnQueue(state: .cancelled, notify: notify)
    }
  }

  private func stopOnQueue(state: NWListener.State, notify: Bool) {
    guard !isStopped else { return }
    isStopped = true

    let delegate = self.delegate
    self.delegate = nil
    listener.newConnectionHandler = nil
    listener.stateUpdateHandler = nil
    listener.cancel()

    let remaining = connections
    connections.removeAll()
    for connection in remaining.values {
      connection.stateUpdateHandler = nil
      connection.cancel()
    }

    // Notify once at logical removal, rather than retaining the server until
    // Network.framework finishes cancelling. Plugin unload stays silent.
    if notify {
      delegate?.stateUpdated(self, state: state)
      for connID in remaining.keys {
        delegate?.connection(connID, stateUpdated: .cancelled)
      }
    }
  }

  private func handleNewConnection(_ connection: NWConnection) {
    // Create a UUID to identify each connection
    let connID = UUID().uuidString
    Logger.log("New connection: \(connID)", level: .debug, subsystem: subsystem)
    Logger.log(connection.debugDescription, level: .debug, subsystem: subsystem)
    connections[connID] = connection
    delegate?.newConnection(connection, connID: connID)

    connection.stateUpdateHandler = { [weak self] state in
      guard let self, !isStopped else { return }
      Logger.log("Connection \(state) (\(connID))", subsystem: subsystem)
      self.delegate?.connection(connID, stateUpdated: state)
      switch state {
      case .failed(_):
        connection.cancel()  // do we need to cancel here?
        fallthrough
      case .cancelled:
        connections[connID] = nil
      default:
        break
      }
    }

    connection.start(queue: serverQueue)

    func receive() {
      connection.receiveMessage { [weak self] (data, context, isComplete, error) in
        guard let self, !isStopped else { return }

        if let data, let context {
          // handle ping frames
          if let metadata = context.protocolMetadata as? [NWProtocolWebSocket.Metadata],
             metadata[0].opcode == .ping {
            Logger.log("Ping (\(connID))", subsystem: subsystem)
            let pongContext = NWConnection.ContentContext(
              identifier: "pong",
              metadata: [NWProtocolWebSocket.Metadata(opcode: .pong)]
            )
            connection.send(content: data, contentContext: pongContext, completion: .idempotent)
          } else {
            // normal data
            Logger.log("Data (\(connID))", subsystem: subsystem)
            self.delegate?.connection(connID, receivedData: data, context: context)
          }
          receive()
        }
      }
    }

    receive()
  }

  private func handleStateUpdate(_ state: NWListener.State) {
    Logger.log("Server \(state)", subsystem: subsystem)
    switch state {
    case .failed, .cancelled:
      stopOnQueue(state: state, notify: true)
    default:
      delegate?.stateUpdated(self, state: state)
    }
  }

  func send(data: Data, to connectionID: String, callback: @escaping (SendResult) -> Void) {
    serverQueue.async { [self] in
      guard !isStopped, let connection = connections[connectionID] else {
        callback(.noConnection)
        return
      }
      let metadata = NWProtocolWebSocket.Metadata(opcode: .binary)
      let context = NWConnection.ContentContext(identifier: "message", metadata: [metadata])
      connection.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { error in
        if let error {
          callback(.failure(error))
        } else {
          callback(.success)
        }
      })
    }
  }
}

