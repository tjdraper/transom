// A sample of Swift, for the tests.
import SwiftUI
import struct Foundation.Date

/// An order's state, *documented*.
enum OrderState: String, CaseIterable, Sendable {
    case open = "open", paid
    case shipped(Date, carrier: String? = nil)
    indirect case split(OrderState, OrderState)
}

/* A block comment /* with another inside */ */
protocol Priced: AnyObject {
    associatedtype Unit: Numeric = Double
    var total: Double { get }
    func price<T>(of item: T) async throws(PriceError) -> Unit where T: Hashable
}

struct PriceError: Error { let code: Int }

typealias Handler = @Sendable (Result<Int, any Error>) -> Void

@propertyWrapper
struct Clamped {
    private var value = 0
    var wrappedValue: Int {
        get { value }
        set { value = min(max(newValue, 0), 100) }
    }
}

@resultBuilder
enum ListBuilder {
    static func buildBlock(_ parts: String...) -> [String] { parts }
}

actor OrderStore: Priced {
    static let shared = OrderStore()
    private(set) var orders: [Int: OrderState] = [:]
    nonisolated let id = 0xFF_00
    @Clamped var discount: Int
    weak var delegate: (any AnyObject)?
    var total: Double = 2.5e3 { didSet { print("was \(oldValue)") } }

    init() {}
    deinit { orders.removeAll() }

    subscript(index: Int) -> OrderState? { orders[index] }

    func price<T: Hashable>(of item: T) async throws(PriceError) -> Double {
        guard item.hashValue != 0, let first = orders.values.first else {
            throw PriceError(code: -1)
        }
        _ = first
        return Double(orders.count) * 9.5 + Double(0b1010 | 0o17)
    }

    func load(from url: URL) async -> some Sequence<Int> {
        do {
            let data = try await fetch(url)
            if let count = data?.count, count > 0 { return [count] }
        } catch PriceError.self {
            return []
        } catch let error as PriceError where error.code == 1 {
            fatalError("\(error)")
        } catch {
            print(error.localizedDescription)
        }
        return (1..<10).lazy.map { $0 * 2 }.filter { value in value.isMultiple(of: 4) }
    }
}

prefix operator √
prefix func √ (value: Double) -> Double { value.squareRoot() }

final class Receipt: Document, @unchecked Sendable {
    lazy var lines: [String] = []
    static func == (lhs: Receipt, rhs: Receipt) -> Bool { lhs === rhs }
    override convenience init() { self.init(title: nil) }

    mutating func total(of amounts: sending [Double]) async -> Double {
        defer { lines.removeAll() }
        async let first = fee(for: \Order.total)
        for await amount in stream where amount is Double { await log(amount) }
        outer: for amount in amounts {
            if amount < 1_000.5e-3 || amount >= 0x1p4 { break outer }
        }
        let kind = try? decode(consume amounts) as! [Double]
        return super.total + √16 + (await first)
    }
}

extension OrderStore where Unit == Double {
    @MainActor
    func describe(_ state: OrderState, verbose: inout Bool) -> String {
        switch state {
        case .open, .paid where verbose:
            return #"raw "quoted" \n and \#(state.rawValue)"#
        case let .shipped(date, carrier: name?):
            return """
                Shipped \(date.formatted()) by \(name.uppercased())\t\u{2014}
                """
        case .split(let left, _) where left != .open:
            fallthrough
        default:
            verbose.toggle()
        }
        for case let (key, value) in orders where key is Int {
            print(key, value as? String ?? "?", separator: ", ")
        }
        var tries = 3
        repeat { tries -= 1 } while tries > 0 && !verbose
        return verbose ? "yes" : "no"
    }
}

struct OrderList: View {
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    let orders: [Order]

    var body: some View {
        List(orders.sorted(by: \.total)) { order in
            Text(order.name).font(.headline)
        }
        .task { [weak self] in await self?.reload() }
    }

    func matches() -> Predicate<Order> {
        let pattern = /ORD-(\d+)[a-z]*/
        #if os(macOS) && DEBUG
        print(#file, #line, pattern)
        #elseif canImport(UIKit)
        print("iOS")
        #else
        #warning("unsupported")
        #endif
        if #available(iOS 17, *) {}
        return #Predicate<Order> { $0.total > 100 }
    }
}

#Preview { OrderList(orders: []) }
