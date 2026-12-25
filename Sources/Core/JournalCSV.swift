import Foundation

/// При экспорте текст события и имя датчика могут прийти из внешних источников.
/// Одних кавычек недостаточно, чтобы табличный редактор считал поле текстом.
enum JournalCSV {
    static func row(date: String, category: String, detail: String, value: Double? = nil) -> String {
        let start = detail.drop(while: { $0.isWhitespace }).first
        let text = start.map { "=+-@".contains($0) } == true ? "'" + detail : detail
        return [date, category, text, value.map { String($0) } ?? ""].map { field in
            "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",") + "\n"
    }
}
