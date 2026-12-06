import Foundation
import Network

/// La connexion au plugin Lightroom : deux sockets TCP locaux, reconnectés seuls.
///
/// Tous les rappels arrivent sur la file principale.
public final class LightroomLink {
    public var onMessage: ((PluginMessage) -> Void)?
    /// Appelé quand l'état change : vrai quand les deux sens sont ouverts.
    public var onConnectionChange: ((Bool) -> Void)?

    public private(set) var isConnected = false

    private let host: NWEndpoint.Host
    private let commandPort: NWEndpoint.Port
    private let eventPort: NWEndpoint.Port
    private var commands: NWConnection?
    private var events: NWConnection?
    private var commandsReady = false
    private var eventsReady = false
    private var splitter = LineSplitter()
    private var running = false
    private let queue = DispatchQueue.main

    public init(host: String = "127.0.0.1",
                commandPort: UInt16 = PluginPorts.commands,
                eventPort: UInt16 = PluginPorts.events) {
        self.host = NWEndpoint.Host(host)
        self.commandPort = NWEndpoint.Port(rawValue: commandPort)!
        self.eventPort = NWEndpoint.Port(rawValue: eventPort)!
    }

    public func start() {
        running = true
        connect()
    }

    public func stop() {
        running = false
        commands?.cancel()
        events?.cancel()
        commands = nil
        events = nil
        update()
    }

    /// Envoie une commande ; ignorée tant que la connexion n'est pas prête.
    @discardableResult
    public func send(_ command: PluginCommand) -> Bool {
        guard isConnected, let commands else { return false }
        commands.send(content: Data((command.line + "\n").utf8), completion: .contentProcessed { _ in })
        return true
    }

    // MARK: - Connexion

    private func connect() {
        guard running else { return }
        splitter = LineSplitter()
        commandsReady = false
        eventsReady = false

        let c = NWConnection(host: host, port: commandPort, using: .tcp)
        let e = NWConnection(host: host, port: eventPort, using: .tcp)
        commands = c
        events = e

        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, c === self.commands else { return }
            self.handle(state, isCommands: true)
        }
        e.stateUpdateHandler = { [weak self, weak e] state in
            guard let self, let e, e === self.events else { return }
            self.handle(state, isCommands: false)
            if case .ready = state { self.receive(on: e) }
        }
        c.start(queue: queue)
        e.start(queue: queue)
    }

    private func handle(_ state: NWConnection.State, isCommands: Bool) {
        switch state {
        case .ready:
            if isCommands { commandsReady = true } else { eventsReady = true }
            update()
            if isConnected { send(.hello) }
        case .failed, .cancelled, .waiting:
            dropAndRetry()
        default:
            break
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, connection === self.events else { return }
            if let data, !data.isEmpty {
                for line in self.splitter.feed(data) { self.onMessage?(PluginMessage(line: line)) }
            }
            if isComplete || error != nil {
                self.dropAndRetry()
            } else {
                self.receive(on: connection)
            }
        }
    }

    private func dropAndRetry() {
        guard commands != nil || events != nil else { return }
        commands?.cancel()
        events?.cancel()
        commands = nil
        events = nil
        commandsReady = false
        eventsReady = false
        update()
        guard running else { return }
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.connect() }
    }

    private func update() {
        let now = commandsReady && eventsReady
        guard now != isConnected else { return }
        isConnected = now
        onConnectionChange?(now)
    }
}
