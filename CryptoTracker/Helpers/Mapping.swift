
import CoreData

func makeDTOs(from holdings: [Holding], currentPrice: (String) -> (Double, Date)?) -> [HoldingDTO] {
    holdings.compactMap { h in
        guard let symbol = h.symbol, let buyAt = h.buyAt else { return nil }
        let cur = currentPrice(symbol)
        return HoldingDTO(symbol: symbol,
                          buyPrice: h.buyPrice,
                          buyAtISO: HoldingDTO.iso(buyAt),
                          currentPrice: cur?.0,
                          currentAtISO: cur.map {HoldingDTO.iso($0.1) },
                          note: h.note)
    }
}

func upsertHolding(from dto: HoldingDTO, in ctx: NSManagedObjectContext) {
    let iso = ISO8601DateFormatter()
    guard let buyDate = iso.date(from: dto.buyAtISO) else { return }

    let req: NSFetchRequest<Holding> = Holding.fetchRequest()
    req.predicate = NSPredicate(format: "symbol == %@ AND buyAt == %@", dto.symbol, buyDate as NSDate)
    req.fetchLimit = 1

    let h = (try? ctx.fetch(req))?.first ?? Holding(context: ctx)
    if h.id == nil { h.id = UUID() }
    h.symbol = dto.symbol
    h.buyPrice = dto.buyPrice
    h.buyAt = buyDate
    h.note = dto.note
}

