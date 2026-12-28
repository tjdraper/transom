import Testing

struct ExchangeTests {
    @Test func findsExchangesToPlay() throws {
        #expect(try !SharedFixtures.clientExchangeNames().isEmpty)
    }

    @Test(arguments: try SharedFixtures.clientExchangeNames())
    func playsTheExchange(_ name: String) throws {
        // Arrange
        let exchange = try SharedFixtures.exchange(name)
        let names = ExchangeNames()
        let devices = Dictionary(uniqueKeysWithValues: exchange.connections.map { device, connection in
            (device, ExchangeDevice(name: device, connection: connection, names: names))
        })

        // Act and assert
        for (index, step) in exchange.steps.enumerated() where step.disk == nil && step.losesData != true {
            let device = try #require(step.device.flatMap { devices[$0] }, "step \(index) is on no connection")
            try device.take(step, at: index)
        }
        for device in devices.values {
            try device.expectNothing(at: exchange.steps.count)
        }
    }
}
