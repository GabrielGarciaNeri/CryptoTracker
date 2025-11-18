

import Foundation
import SwiftUI
import Combine

/// Stores up to 4 symbols 
@MainActor
final class WatchlistStore: ObservableObject {
    @Published var symbols: [String] = [] {
        didSet { persist() }
    }

    private let key = "watchlistSymbols"
    private let maxCount = 4
    private let defaults = UserDefaults.standard

    init() {
        if let saved = defaults.array(forKey: key) as? [String] {
            symbols = Array(saved.prefix(maxCount)).map { $0.uppercased() }
        }
    }

    func add(_ raw: String) {
        let parts = raw
            .uppercased()
            .split(whereSeparator: { ", ;\n\t".contains($0) })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let merged = Array((symbols + parts).map{$0}.uniqued().prefix(maxCount))
        if merged != symbols { symbols = merged }
    }

    func remove(at offsets: IndexSet) { symbols.remove(atOffsets: offsets) }
    func clear() { symbols.removeAll() }

    private func persist() { defaults.set(symbols, forKey: key) }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var s = Set<Element>(), out: [Element] = []
        for x in self where s.insert(x).inserted { out.append(x) }
        return out
    }
}
