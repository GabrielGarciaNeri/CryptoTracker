

import Foundation
import Combine
import CoreData

@MainActor
final class HoldingsViewModel: ObservableObject {
    enum State: Equatable {
        case idle, loading
        case loaded([Holding])                 // for convenience
        case error(String)
    }

    @Published var state: State = .idle
    @Published var quotes: [String: PriceQuote] = [:]

    private let ctx: NSManagedObjectContext
    private let pricing: PriceServing

    init(ctx: NSManagedObjectContext, pricing: PriceServing) {
        self.ctx = ctx
        self.pricing = pricing
    }

    func refreshPrices(for symbols: [String]) async {
        guard !symbols.isEmpty else { quotes = [:]; return }
        state = .loading
        do {
            quotes = try await pricing.fetchPrices(for: symbols)
            try? await Task.sleep(nanoseconds: 50_000_000)
            state = .loaded(try ctx.fetch(Holding.fetchRequest()))
        } catch {
            state = .error("Couldn’t load prices. Please try again.")
        }
    }

    // CRUD
    func add(symbol: String, buyPrice: Double, buyAt: Date, note: String?) {
        let h = Holding(context: ctx)
        h.id = h.id ?? UUID()
        h.symbol = symbol.uppercased()
        h.buyPrice = buyPrice
        h.buyAt = buyAt
        h.note = note
        save()
    }

    func update(_ h: Holding, buyPrice: Double, buyAt: Date, note: String?) {
        h.buyPrice = buyPrice
        h.buyAt = buyAt
        h.note = note
        save()
    }

    func delete(_ offsets: IndexSet, from list: [Holding]) {
        for i in offsets { ctx.delete(list[i]) }
        save()
    }

    private func save() { try? ctx.save() }

    // Export / Import
    func exportJSON(_ holdings: [Holding]) -> Data {
        let dict: [String: (Double, Date)] = quotes.mapValues { ($0.price, $0.at) }
        let dtos = makeDTOs(from: holdings) { sym in dict[sym] }
        return (try? JSONEncoder().encode(dtos)) ?? Data()
    }

    func `import`(from data: Data) throws {
        let dtos = try JSONDecoder().decode([HoldingDTO].self, from: data)
        for dto in dtos { upsertHolding(from: dto, in: ctx) }    
        try ctx.save()
    }
}
