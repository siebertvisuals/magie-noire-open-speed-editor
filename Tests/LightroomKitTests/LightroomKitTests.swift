import Foundation
import Network
import Testing
@testable import LightroomKit

@Test func encodesCommands() {
    #expect(PluginCommand.add("Exposure2012", 0.05).line == "add Exposure2012 0.05")
    #expect(PluginCommand.add("Contrast2012", -3).line == "add Contrast2012 -3")
    #expect(PluginCommand.set("Exposure2012", -0.0).line == "set Exposure2012 0")
    #expect(PluginCommand.reset("Shadows2012").line == "reset Shadows2012")
}

@Test func parsesMessages() {
    #expect(PluginMessage(line: "value Exposure2012 0.35\r") == .value("Exposure2012", 0.35))
    #expect(PluginMessage(line: "module develop") == .module("develop"))
    #expect(PluginMessage(line: "pong") == .pong)
    #expect(PluginMessage(line: "error not-develop") == .error("not-develop"))
    #expect(PluginMessage(line: "value Exposure2012 abc") == .unknown("value Exposure2012 abc"))
}

@Test func splitsLinesAcrossChunks() {
    var s = LineSplitter()
    #expect(s.feed(Data("val".utf8)) == [])
    #expect(s.feed(Data("ue A 1\nmodule dev".utf8)) == ["value A 1"])
    #expect(s.feed(Data("elop\n\n".utf8)) == ["module develop"])
}

/// A fake plugin: two local servers, like LrSocket on the Lightroom side.
final class FakePlugin {
    let commands: NWListener
    let events: NWListener
    var eventConnection: NWConnection?
    var received: [String] = []
    var value = 0.0
    private var splitter = LineSplitter()

    init() throws {
        commands = try NWListener(using: .tcp, on: .any)
        events = try NWListener(using: .tcp, on: .any)
        commands.newConnectionHandler = { [unowned self] c in
            c.start(queue: .main)
            self.read(c)
        }
        events.newConnectionHandler = { [unowned self] c in
            c.start(queue: .main)
            self.eventConnection = c
            // Like the real plugin (onConnected): announces the module as soon as connected.
            self.emit("module develop")
        }
        commands.start(queue: .main)
        events.start(queue: .main)
    }

    private func read(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [unowned self] data, _, done, _ in
            if let data {
                for line in self.splitter.feed(data) {
                    self.received.append(line)
                    if case let parts = line.split(separator: " "), parts.first == "add", let d = Double(parts[2]) {
                        self.value += d
                        self.emit("value \(parts[1]) \(self.value)")
                    } else if line == "hello" {
                        self.emit("pong")
                        self.emit("module develop")
                    }
                }
            }
            if !done { self.read(c) }
        }
    }

    func emit(_ line: String) {
        eventConnection?.send(content: Data((line + "\n").utf8), completion: .contentProcessed { _ in })
    }
}

@MainActor
@Test func talksToAPluginOverLocalSockets() async throws {
    let plugin = try FakePlugin()
    for _ in 0..<200 where (plugin.commands.port?.rawValue ?? 0) == 0 || (plugin.events.port?.rawValue ?? 0) == 0 {
        try await Task.sleep(for: .milliseconds(10))
    }
    let link = LightroomLink(commandPort: plugin.commands.port!.rawValue, eventPort: plugin.events.port!.rawValue)
    var messages: [PluginMessage] = []
    link.onMessage = { messages.append($0) }
    link.start()

    for _ in 0..<200 where !messages.contains(.module("develop")) {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(link.isConnected)
    #expect(messages.contains(.module("develop")))

    link.send(.add("Exposure2012", 0.25))
    link.send(.add("Exposure2012", 0.25))
    for _ in 0..<200 where !messages.contains(.value("Exposure2012", 0.5)) {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(messages.contains(.value("Exposure2012", 0.5)))
    #expect(plugin.received.filter { $0.hasPrefix("add") } == ["add Exposure2012 0.25", "add Exposure2012 0.25"])
    link.stop()
    plugin.commands.cancel()
    plugin.events.cancel()
}
