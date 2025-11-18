
import SwiftUI
import CoreData
import Combine
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(\.managedObjectContext) private var ctx

    @StateObject private var watchlist = WatchlistStore()
    @StateObject private var vm: HoldingsViewModel

    @Environment(\.scenePhase) private var scenePhase
    @State private var refreshInterval: TimeInterval = 60
    @State private var timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \Holding.buyAt, ascending: false)],
        animation: .default
    ) private var holdings: FetchedResults<Holding>

    @State private var newSymbol = ""
    @State private var showAddHolding = false
    @State private var exportFile: JSONFile?
    @State private var showImporter = false
    @State private var importError: String?

    init() {
        let apiKey = Bundle.main.infoDictionary?["FREECRYPTO_API_KEY"] as? String
        print("FREECRYPTO_API_KEY present:", apiKey?.isEmpty == false)
        let pricing = PriceService(apiKey: apiKey)
        _vm = StateObject(
            wrappedValue: HoldingsViewModel(
                ctx: PersistenceController.shared.container.viewContext,
                pricing: pricing
            )
        )
    }


    var body: some View {
        NavigationStack {
            List {
                Section("Watchlist (max 4)") {
                    HStack {
                        TextField("Add symbol(s): BTC,ETH…", text: $newSymbol)
                            .textInputAutocapitalization(.characters)
                        Button("Add") {
                            watchlist.add(newSymbol)
                            newSymbol = ""
                            Task { await vm.refreshPrices(for: watchlist.symbols) }
                        }.disabled(newSymbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if watchlist.symbols.isEmpty {
                        Text("Empty — add comma-separated symbols.").foregroundStyle(.secondary)
                    } else {
                        ForEach(watchlist.symbols, id: \.self) { s in
                            HStack {
                                Text(s)
                                Spacer()
                                if let q = vm.quotes[s] {
                                    PricePill(quote: q)
                                } else {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                        }
                        .onDelete { idx in
                            watchlist.remove(at: idx)
                            Task { await vm.refreshPrices(for: watchlist.symbols) }
                        }
                    }
                }

                Section("Holdings") {
                    if holdings.isEmpty {
                        Text("No holdings yet. Tap **Add Holding**.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(holdings), id: \.objectID) { h in
                            HoldingRow(h: h, quote: vm.quotes[h.symbol ?? ""])
                                .swipeActions {
                                    Button(role: .destructive) {
                                        let list = Array(holdings)
                                        if let i = list.firstIndex(of: h) {
                                            vm.delete(IndexSet(integer: i), from: list)
                                        }
                                    } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                }
                
            }
            .navigationTitle("CryptoTracker")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        exportFile = JSONFile(data: vm.exportJSON(Array(holdings)))
                    } label: { Image(systemName: "square.and.arrow.up") }

                    Button { showImporter = true } label: { Image(systemName: "square.and.arrow.down") }

                    Button { showAddHolding = true } label: { Image(systemName: "plus") }
                }
            }
            .fileExporter(isPresented: Binding(get: { exportFile != nil },
                                              set: { if !$0 { exportFile = nil } }),
                          document: exportFile,
                          contentType: .json,
                          defaultFilename: "holdings.json") { result in
                if case .failure(let err) = result { importError = err.localizedDescription }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let data = try Data(contentsOf: url)
                    try vm.import(from: data)
                } catch {
                    importError = error.localizedDescription
                }
            }
            .alert("Import/Export", isPresented: .constant(importError != nil), actions: {
                Button("OK") { importError = nil }
            }, message: {
                Text(importError ?? "")
            })
            .task(id: watchlist.symbols) {
                await vm.refreshPrices(for: watchlist.symbols)  // cancel/refresh on changes
            }
            .sheet(isPresented: $showAddHolding) {
                HoldingForm { sym, buy, when, note in
                    vm.add(symbol: sym, buyPrice: buy, buyAt: when, note: note)
                    Task { await vm.refreshPrices(for: watchlist.symbols) }
                }
            }
            .refreshable {
                await vm.refreshPrices(for: watchlist.symbols)
            }
            .onReceive(timer) { _ in
                guard !watchlist.symbols.isEmpty else { return }
                Task { await vm.refreshPrices(for: watchlist.symbols) }
            }
            .onChange(of: scenePhase) { phase in
                // Pause timer in background; resume when active
                switch phase {
                case .active:
                    // re-autoconnect to resume ticking
                    timer = Timer.publish(every: refreshInterval, on: .main, in: .common).autoconnect()
                    Task { await vm.refreshPrices(for: watchlist.symbols) } // refresh once on return
                default:
                    // Disconnect to avoid background work
                    timer.upstream.connect().cancel()
                }
            }

        }
    }
}

// MARK: - Rows & UI bits

private struct HoldingRow: View {
    let h: Holding
    let quote: PriceQuote?

    var body: some View {
        let sym = h.symbol ?? "—"
        let buy = h.buyPrice
        let cur = quote?.price
        let delta = (cur ?? 0) - buy
        let pct = (cur.map { ($0 - buy) / buy * 100 }) ?? 0

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(sym).font(.headline)
                Spacer()
                if let quote { PricePill(quote: quote) }
            }
            HStack(spacing: 12) {
                Text("Buy: \(buy, format: .currency(code: "USD"))")
                if let cur {
                    let up = delta >= 0
                    Label("\(delta, format: .currency(code: "USD"))  (\(pct, format: .number.precision(.fractionLength(2)))%)",
                          systemImage: up ? "arrow.up.right" : "arrow.down.right")
                    .foregroundStyle(up ? .green : .red)
                    .font(.subheadline)
                }
            }
            if let note = h.note, !note.isEmpty {
                Text(note).foregroundStyle(.secondary).font(.footnote)
            }
        }
    }
}

private struct PricePill: View {
    let quote: PriceQuote
    var body: some View {
        Text(quote.price, format: .currency(code: "USD"))
            .font(.subheadline).padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(Color.gray.opacity(0.15)))
    }
}
