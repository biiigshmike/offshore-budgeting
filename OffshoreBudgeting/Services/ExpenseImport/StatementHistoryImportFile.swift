import Foundation

nonisolated struct StatementHistoryImportFile: Identifiable, Sendable {
    enum Result: Sendable {
        case ready([HistoryImportRow])
        case needsDateOrder
        case failed(String)
    }

    enum PurchaseConvention: Hashable, Sendable {
        case reviewEach
        case negative
        case positive
    }

    let id: Int
    let url: URL
    let result: Result

    var name: String { url.lastPathComponent }

    var rows: [HistoryImportRow]? {
        guard case .ready(let rows) = result else { return nil }
        return rows
    }

    func rows(for convention: PurchaseConvention) -> [HistoryImportRow] {
        (rows ?? []).map { row in
            guard row.statementMayUseAmountConvention, let amount = row.amount,
                  (convention == .negative && amount < 0) || (convention == .positive && amount > 0)
            else { return row }
            var purchase = row
            purchase.amount = -abs(amount)
            purchase.disposition = .ready(.purchase)
            return purchase
        }
    }

    static func read(
        _ url: URL,
        id: Int,
        dateOrder: YNABRegisterImportParser.DateOrder? = nil
    ) -> Self {
        let result: Result
        do {
            result = .ready(try StatementHistoryImportParser.parse(url: url, fileID: id, dateOrder: dateOrder))
        } catch YNABRegisterImportParser.ParseError.ambiguousDateOrder {
            result = .needsDateOrder
        } catch {
            result = .failed(error.localizedDescription)
        }
        return Self(id: id, url: url, result: result)
    }
}
