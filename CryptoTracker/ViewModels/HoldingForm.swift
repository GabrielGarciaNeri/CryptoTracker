

import SwiftUI

struct HoldingForm: View {
    @Environment(\.dismiss) private var dismiss
    let onSave: (_ symbol: String, _ buyPrice: Double, _ buyAt: Date, _ note: String?) -> Void

    @State private var symbol = ""
    @State private var priceText = ""
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Crypto") {
                    TextField("Symbol (BTC, ETH…)", text: $symbol)
                        .textInputAutocapitalization(.characters)
                }
                Section("Buy") {
                    TextField("Buy price (USD)", text: $priceText)
                        .keyboardType(.decimalPad)
                    DatePicker("Bought at", selection: $date, displayedComponents: [.date, .hourAndMinute])
                }
                Section("Note") {
                    TextField("Optional note", text: $note)
                }
            }
            .navigationTitle("Add Holding")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let price = Double(priceText) else { return }
                        onSave(symbol.uppercased(), price, date, note.isEmpty ? nil : note)
                        dismiss()
                    }
                    .disabled(symbol.trimmingCharacters(in: .whitespaces).isEmpty || Double(priceText) == nil)
                }
            }
        }
    }
}
