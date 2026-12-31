import Foundation

enum DataConverter {
    static func convert(
        inputURL: URL,
        sourceFormat: FileFormat,
        targetFormat: FileFormat,
        outputURL: URL
    ) throws {
        let rawData = try Data(contentsOf: inputURL)
        let intermediate = try parseToFoundationObject(data: rawData, format: sourceFormat)
        let encodedData = try serializeFoundationObject(
            intermediate,
            to: targetFormat,
            title: inputURL.deletingPathExtension().lastPathComponent
        )
        try encodedData.write(to: outputURL, options: .atomic)
    }

    // MARK: - Parsing into Foundation Hierarchy (Array / Dictionary / Primitives)

    private static func parseToFoundationObject(data: Data, format: FileFormat) throws -> Any {
        switch format {
        case .json:
            return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])

        case .plist:
            return try PropertyListSerialization.propertyList(from: data, options: [], format: nil)

        case .csv:
            guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                throw ConversionError.unreadableSource("CSV karakter kodlaması okunamadı.")
            }
            if text.hasPrefix("\u{FEFF}") {
                text.removeFirst()
            }
            return parseCSV(text)

        case .yaml:
            guard let text = String(data: data, encoding: .utf8) else {
                throw ConversionError.unreadableSource("YAML UTF-8 olarak okunamadı.")
            }
            return SimpleYAML.parse(text)

        case .xml:
            let xmlDoc = try XMLDocument(data: data, options: [])
            guard let root = xmlDoc.rootElement() else {
                throw ConversionError.unreadableSource("XML kök elemanı bulunamadı.")
            }
            return [root.name ?? "root": xmlElementToObject(root)]

        default:
            throw ConversionError.unreadableSource("\(format.rawValue) veri biçimi olarak çözümlenemedi.")
        }
    }

    // MARK: - Serializing Foundation Hierarchy to Target Format

    private static func serializeFoundationObject(_ value: Any, to format: FileFormat, title: String) throws -> Data {
        switch format {
        case .json:
            let normalized = normalizeForJSON(value)
            guard JSONSerialization.isValidJSONObject(normalized) else {
                let wrapped = ["value": normalized]
                return try JSONSerialization.data(withJSONObject: wrapped, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            }
            return try JSONSerialization.data(withJSONObject: normalized, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])

        case .plist:
            let sanitized = sanitizeForPlist(value)
            return try PropertyListSerialization.data(fromPropertyList: sanitized, format: .xml, options: 0)

        case .csv:
            let csvText = try serializeToCSV(value)
            return Data(csvText.utf8)

        case .yaml:
            let yamlText = SimpleYAML.emit(value)
            return Data(yamlText.utf8)

        case .xml:
            let root = XMLElement(name: "root")
            if let dict = value as? [String: Any], dict.count == 1, let (k, v) = dict.first {
                let singleRoot = buildXMLElement(name: sanitizeXMLName(k), value: v)
                let doc = XMLDocument(rootElement: singleRoot)
                doc.version = "1.0"
                doc.characterEncoding = "UTF-8"
                return doc.xmlData(options: [.nodePrettyPrint])
            } else {
                populateXMLElement(root, with: value)
                let doc = XMLDocument(rootElement: root)
                doc.version = "1.0"
                doc.characterEncoding = "UTF-8"
                return doc.xmlData(options: [.nodePrettyPrint])
            }

        case .md:
            let mdTable = try serializeToMarkdownTable(value)
            return Data(mdTable.utf8)

        case .html:
            let mdTable = try serializeToMarkdownTable(value)
            let html = MarkdownHTMLBuilder.wrapFullDocument(
                title: title,
                bodyHTML: "<h1>\(MarkdownHTMLBuilder.escapeHTML(title))</h1>\n" + MarkdownHTMLBuilder.toHTML(mdTable)
            )
            return Data(html.utf8)

        default:
            throw ConversionError.encodingFailed("\(format.rawValue) veri çıktısı desteklenmiyor.")
        }
    }

    // MARK: - RFC 4180 CSV Parser & Serializer

    private static func parseCSV(_ text: String) -> [[String: Any]] {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    currentRow.append(currentField)
                    currentField = ""
                } else if c == "\r" {
                    if i + 1 < chars.count && chars[i + 1] == "\n" {
                        i += 1
                    }
                    currentRow.append(currentField)
                    currentField = ""
                    if !currentRow.allSatisfy({ $0.isEmpty }) || currentRow.count > 1 {
                        rows.append(currentRow)
                    }
                    currentRow = []
                } else if c == "\n" {
                    currentRow.append(currentField)
                    currentField = ""
                    if !currentRow.allSatisfy({ $0.isEmpty }) || currentRow.count > 1 {
                        rows.append(currentRow)
                    }
                    currentRow = []
                } else {
                    currentField.append(c)
                }
            }
            i += 1
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }

        guard let headerRow = rows.first else { return [] }
        let headers = headerRow.enumerated().map { idx, raw in
            let cleaned = raw.trimmingCharacters(in: .whitespaces)
            return cleaned.isEmpty ? "kolon_\(idx + 1)" : cleaned
        }

        var objects: [[String: Any]] = []
        for row in rows.dropFirst() {
            var dict: [String: Any] = [:]
            for (colIdx, header) in headers.enumerated() {
                let rawVal = colIdx < row.count ? row[colIdx] : ""
                dict[header] = inferScalar(rawVal)
            }
            objects.append(dict)
        }
        return objects
    }

    private static func extractTabularRows(from value: Any) throws -> (headers: [String], rows: [[String: Any]]) {
        let dictRows: [[String: Any]]
        if let arr = value as? [[String: Any]] {
            dictRows = arr
        } else if let arrAny = value as? [Any] {
            let mapped = arrAny.compactMap { item -> [String: Any]? in
                if let d = item as? [String: Any] { return d }
                return ["deger": stringifyScalar(item)]
            }
            dictRows = mapped
        } else if let singleDict = value as? [String: Any] {
            // Check if singleDict wraps an array value
            if singleDict.count == 1, let innerArr = singleDict.values.first as? [[String: Any]] {
                dictRows = innerArr
            } else {
                dictRows = singleDict.keys.sorted().map { key in
                    ["anahtar": key, "deger": stringifyScalar(singleDict[key] ?? "")]
                }
            }
        } else {
            throw ConversionError.encodingFailed("Veri tablo yapısına dönüştürülemedi.")
        }

        var headerSet = Set<String>()
        for row in dictRows {
            for key in row.keys { headerSet.insert(key) }
        }
        let priority = ["id", "ad", "isim", "name", "title", "anahtar", "deger"]
        let sortedHeaders = headerSet.sorted { a, b in
            let ia = priority.firstIndex(of: a.lowercased()) ?? Int.max
            let ib = priority.firstIndex(of: b.lowercased()) ?? Int.max
            if ia != ib { return ia < ib }
            return a.localizedStandardCompare(b) == .orderedAscending
        }
        return (sortedHeaders, dictRows)
    }

    private static func serializeToCSV(_ value: Any) throws -> String {
        let (headers, rows) = try extractTabularRows(from: value)
        guard !headers.isEmpty else { return "" }

        var lines: [String] = []
        lines.append(headers.map(escapeCSVField).joined(separator: ","))
        for row in rows {
            let fields = headers.map { key -> String in
                escapeCSVField(stringifyScalar(row[key] ?? ""))
            }
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func serializeToMarkdownTable(_ value: Any) throws -> String {
        let (headers, rows) = try extractTabularRows(from: value)
        guard !headers.isEmpty else { return "" }

        var lines: [String] = []
        lines.append("| " + headers.joined(separator: " | ") + " |")
        lines.append("| " + headers.map { _ in "---" }.joined(separator: " | ") + " |")
        for row in rows {
            let cells = headers.map { key in
                stringifyScalar(row[key] ?? "")
                    .replacingOccurrences(of: "|", with: "\\|")
                    .replacingOccurrences(of: "\n", with: " ")
            }
            lines.append("| " + cells.joined(separator: " | ") + " |")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func escapeCSVField(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            let doubled = field.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(doubled)\""
        }
        return field
    }

    // MARK: - XML Helpers

    private static func xmlElementToObject(_ element: XMLElement) -> Any {
        let childElements = (element.children ?? []).compactMap { $0 as? XMLElement }
        let attrs = element.attributes ?? []

        if childElements.isEmpty && attrs.isEmpty {
            return inferScalar(element.stringValue ?? "")
        }

        var dict: [String: Any] = [:]
        for attr in attrs {
            if let name = attr.name {
                dict["@\(name)"] = inferScalar(attr.stringValue ?? "")
            }
        }

        for child in childElements {
            let key = child.name ?? "item"
            let val = xmlElementToObject(child)
            if let existing = dict[key] {
                if var arr = existing as? [Any] {
                    arr.append(val)
                    dict[key] = arr
                } else {
                    dict[key] = [existing, val]
                }
            } else {
                dict[key] = val
            }
        }

        if childElements.isEmpty, let txt = element.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !txt.isEmpty {
            dict["#text"] = inferScalar(txt)
        }
        return dict
    }

    private static func buildXMLElement(name: String, value: Any) -> XMLElement {
        let el = XMLElement(name: sanitizeXMLName(name))
        populateXMLElement(el, with: value)
        return el
    }

    private static func populateXMLElement(_ element: XMLElement, with value: Any) {
        if let dict = value as? [String: Any] {
            for key in dict.keys.sorted() {
                guard let childVal = dict[key] else { continue }
                if key.hasPrefix("@") {
                    let attrName = sanitizeXMLName(String(key.dropFirst()))
                    if let attr = XMLNode.attribute(withName: attrName, stringValue: stringifyScalar(childVal)) as? XMLNode {
                        element.addAttribute(attr)
                    }
                } else if let arr = childVal as? [Any] {
                    for item in arr {
                        element.addChild(buildXMLElement(name: key, value: item))
                    }
                } else {
                    element.addChild(buildXMLElement(name: key, value: childVal))
                }
            }
        } else if let arr = value as? [Any] {
            for item in arr {
                element.addChild(buildXMLElement(name: "item", value: item))
            }
        } else if !(value is NSNull) {
            element.stringValue = stringifyScalar(value)
        }
    }

    private static func sanitizeXMLName(_ raw: String) -> String {
        let allowed = raw.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-" {
                return Character(scalar)
            }
            return "_"
        }
        var str = String(allowed)
        if str.isEmpty || str.first?.isNumber == true {
            str = "n_\(str)"
        }
        return str
    }

    // MARK: - Scalar & Normalization Utilities

    fileprivate static func inferScalar(_ raw: String) -> Any {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "" }
        if trimmed == "true" { return true }
        if trimmed == "false" { return false }
        if trimmed == "null" || trimmed == "~" { return NSNull() }
        if let i = Int(trimmed), String(i) == trimmed { return i }
        if let d = Double(trimmed), trimmed.contains(".") { return d }
        return raw
    }

    fileprivate static func stringifyScalar(_ value: Any) -> String {
        if value is NSNull { return "" }
        if let b = value as? Bool { return b ? "true" : "false" }
        if let n = value as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return n.boolValue ? "true" : "false"
            }
            return n.stringValue
        }
        if let s = value as? String { return s }
        if let d = value as? Date { return ISO8601DateFormatter().string(from: d) }
        if let arr = value as? [Any],
           let data = try? JSONSerialization.data(withJSONObject: normalizeForJSON(arr)),
           let s = String(data: data, encoding: .utf8) {
            return s
        }
        if let dict = value as? [String: Any],
           let data = try? JSONSerialization.data(withJSONObject: normalizeForJSON(dict)),
           let s = String(data: data, encoding: .utf8) {
            return s
        }
        return String(describing: value)
    }

    private static func normalizeForJSON(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict { out[k] = normalizeForJSON(v) }
            return out
        } else if let arr = value as? [Any] {
            return arr.map(normalizeForJSON)
        } else if let d = value as? Date {
            return ISO8601DateFormatter().string(from: d)
        } else if let data = value as? Data {
            return data.base64EncodedString()
        }
        return value
    }

    private static func sanitizeForPlist(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict where !(v is NSNull) {
                out[k] = sanitizeForPlist(v)
            }
            return out
        } else if let arr = value as? [Any] {
            return arr.map { item in
                item is NSNull ? "" : sanitizeForPlist(item)
            }
        } else if value is NSNull {
            return ""
        }
        return value
    }
}

// MARK: - Lightweight Pure-Swift YAML Parser & Emitter

enum SimpleYAML {
    static func emit(_ value: Any, indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent)
        if let dict = value as? [String: Any] {
            if dict.isEmpty { return "{}\n" }
            var lines: [String] = []
            for key in dict.keys.sorted() {
                guard let val = dict[key] else { continue }
                let safeKey = formatYAMLStringIfNeeded(key)
                if let subDict = val as? [String: Any], !subDict.isEmpty {
                    lines.append("\(pad)\(safeKey):\n" + emit(subDict, indent: indent + 1).trimmingCharacters(in: .newlines))
                } else if let subArr = val as? [Any], !subArr.isEmpty {
                    lines.append("\(pad)\(safeKey):\n" + emit(subArr, indent: indent + 1).trimmingCharacters(in: .newlines))
                } else {
                    lines.append("\(pad)\(safeKey): \(formatYAMLScalar(val))")
                }
            }
            return lines.joined(separator: "\n") + "\n"
        } else if let arr = value as? [Any] {
            if arr.isEmpty { return "[]\n" }
            var lines: [String] = []
            for item in arr {
                if let subDict = item as? [String: Any], !subDict.isEmpty {
                    let block = emit(subDict, indent: indent + 1).trimmingCharacters(in: .newlines)
                    let trimmedFirst = block.drop(while: { $0 == " " })
                    lines.append("\(pad)- \(trimmedFirst)")
                } else {
                    lines.append("\(pad)- \(formatYAMLScalar(item))")
                }
            }
            return lines.joined(separator: "\n") + "\n"
        } else {
            return "\(pad)\(formatYAMLScalar(value))\n"
        }
    }

    private static func formatYAMLScalar(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let b = value as? Bool { return b ? "true" : "false" }
        if let n = value as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return n.boolValue ? "true" : "false"
            }
            return n.stringValue
        }
        if let dict = value as? [String: Any], dict.isEmpty { return "{}" }
        if let arr = value as? [Any], arr.isEmpty { return "[]" }
        return formatYAMLStringIfNeeded(DataConverter.stringifyScalar(value))
    }

    private static func formatYAMLStringIfNeeded(_ str: String) -> String {
        if str.isEmpty { return "\"\"" }
        let needsQuotes = str.contains(":") || str.contains("#") || str.contains("\n")
            || str.hasPrefix(" ") || str.hasSuffix(" ") || str.hasPrefix("-")
            || ["true", "false", "null", "~"].contains(str.lowercased())
            || Double(str) != nil
        if needsQuotes {
            let escaped = str
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            return "\"\(escaped)\""
        }
        return str
    }

    static func parse(_ yaml: String) -> Any {
        let rawLines = yaml
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")

        var cleaned: [(indent: Int, content: String)] = []
        for line in rawLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed == "---" { continue }
            let leadingSpaces = line.prefix(while: { $0 == " " }).count
            cleaned.append((leadingSpaces, trimmed))
        }

        var index = 0
        return parseBlock(lines: cleaned, index: &index, minIndent: 0)
    }

    private static func parseBlock(lines: [(indent: Int, content: String)], index: inout Int, minIndent: Int) -> Any {
        guard index < lines.count else { return [:] as [String: Any] }
        let isSequence = lines[index].content.hasPrefix("- ") || lines[index].content == "-"

        if isSequence {
            var arr: [Any] = []
            let baseIndent = lines[index].indent
            while index < lines.count && lines[index].indent == baseIndent && (lines[index].content.hasPrefix("- ") || lines[index].content == "-") {
                let rest = lines[index].content == "-" ? "" : String(lines[index].content.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                index += 1
                if rest.isEmpty {
                    if index < lines.count && lines[index].indent > baseIndent {
                        arr.append(parseBlock(lines: lines, index: &index, minIndent: baseIndent + 1))
                    } else {
                        arr.append(NSNull())
                    }
                } else if let colonRange = findKeyColon(in: rest) {
                    var itemDict: [String: Any] = [:]
                    let k = unquote(String(rest[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespaces))
                    let vStr = String(rest[colonRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if vStr.isEmpty && index < lines.count && lines[index].indent > baseIndent {
                        itemDict[k] = parseBlock(lines: lines, index: &index, minIndent: baseIndent + 1)
                    } else {
                        itemDict[k] = parseScalar(vStr)
                    }
                    if index < lines.count && lines[index].indent > baseIndent {
                        if let extra = parseBlock(lines: lines, index: &index, minIndent: baseIndent + 1) as? [String: Any] {
                            for (ek, ev) in extra { itemDict[ek] = ev }
                        }
                    }
                    arr.append(itemDict)
                } else {
                    arr.append(parseScalar(rest))
                }
            }
            return arr
        } else {
            var dict: [String: Any] = [:]
            let baseIndent = lines[index].indent
            while index < lines.count && lines[index].indent >= max(minIndent, baseIndent) {
                if lines[index].indent > baseIndent {
                    break
                }
                let line = lines[index].content
                if line.hasPrefix("- ") { break }
                guard let colonRange = findKeyColon(in: line) else {
                    index += 1
                    continue
                }
                let key = unquote(String(line[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespaces))
                let valPart = String(line[colonRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                index += 1
                if valPart.isEmpty {
                    if index < lines.count && lines[index].indent > baseIndent {
                        dict[key] = parseBlock(lines: lines, index: &index, minIndent: baseIndent + 1)
                    } else {
                        dict[key] = NSNull()
                    }
                } else {
                    dict[key] = parseScalar(valPart)
                }
            }
            return dict
        }
    }

    private static func findKeyColon(in text: String) -> Range<String.Index>? {
        var inDouble = false
        var inSingle = false
        var idx = text.startIndex
        while idx < text.endIndex {
            let c = text[idx]
            if c == "\"" && !inSingle { inDouble.toggle() }
            else if c == "'" && !inDouble { inSingle.toggle() }
            else if c == ":" && !inDouble && !inSingle {
                let next = text.index(after: idx)
                if next == text.endIndex || text[next] == " " {
                    return idx..<next
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    private static func parseScalar(_ raw: String) -> Any {
        if raw == "[]" { return [] as [Any] }
        if raw == "{}" { return [:] as [String: Any] }
        if (raw.hasPrefix("\"") && raw.hasSuffix("\"")) || (raw.hasPrefix("'") && raw.hasSuffix("'")) {
            return unquote(raw)
        }
        return DataConverter.inferScalar(raw)
    }

    private static func unquote(_ raw: String) -> String {
        guard raw.count >= 2 else { return raw }
        if (raw.hasPrefix("\"") && raw.hasSuffix("\"")) || (raw.hasPrefix("'") && raw.hasSuffix("'")) {
            return String(raw.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\n", with: "\n")
        }
        return raw
    }
}
