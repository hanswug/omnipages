// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

// Reads settings.luau: data written in Luau's syntax. `local name = value` lines and one
// `return`, tables, constants and arithmetic. Nothing runs; anything else is refused.
// The values are the ones Luau gave, down to the last digit.

import Foundation

enum SettingsReader {
    static func read(_ source: Data) throws(SettingsReadError) -> SettingsReading {
        guard source.count <= SettingsReaderLimits.sourceBytes else {
            throw SettingsReadError(refusal: .limit, line: 1, message: "The settings file is larger than 1 MiB.")
        }
        return try onLargeStack { () throws(SettingsReadError) in
            var lexer = SettingsLexer(Array(source))
            var parser = try Parser(tokens: lexer.tokens())
            return try parser.file(comments: lexer.comments)
        }.get()
    }

    // Two ways of writing the same setting's path: a scratchpad slot and an app's bundle id.
    static func normalize(_ path: [String]) -> [String] {
        guard path.count == 3 else { return path }
        let trimmed = path[2].trimmingCharacters(in: .whitespacesAndNewlines)
        if path.starts(with: ["scratchpads", "labels"]), let slot = Int(trimmed) {
            return [path[0], path[1], String(slot)]
        }
        if path.starts(with: ["workspaceBar", "iconOverrides"]) { return [path[0], path[1], trimmed.lowercased()] }
        return path
    }

    // Nested tables are read by recursion, a level takes several KB in a debug build, and the
    // queues that read settings have 512 KB of stack. So reading gets a thread of its own.
    private static func onLargeStack(
        _ work: @escaping @Sendable () throws(SettingsReadError) -> SettingsReading
    ) -> Result<SettingsReading, SettingsReadError> {
        final class Box: @unchecked Sendable {
            var result: Result<SettingsReading, SettingsReadError>!
        }
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.result = Result { () throws(SettingsReadError) in try work() }
            done.signal()
        }
        thread.stackSize = 8 << 20
        thread.qualityOfService = .userInteractive
        thread.start()
        done.wait()
        return box.result
    }
}

private enum Key: Hashable {
    case number(Double), string([UInt8]), bool(Bool), table(Int)
}

private indirect enum Value {
    case `nil`, bool(Bool), number(Double), string([UInt8])
    case table([Key: Value], id: Int)

    var key: Key? {
        switch self {
        case .nil: nil
        case let .bool(value): .bool(value)
        case let .number(value): value.isNaN ? nil : .number(value == 0 ? 0 : value)
        case let .string(value): .string(value)
        case let .table(_, id): .table(id)
        }
    }
}

// An expression: what it is worth, and where and how it was written.
private struct Expression {
    enum Form {
        case number // a number as written, which alone may be negated or number a list item
        case constant // any other plain value: the writer may simply replace it
        case local(Int)
        case table([Item])
        case computed
    }

    let value: Value
    let form: Form
    var outer: Range<Int> // with its parentheses
    let inner: Range<Int> // without them
    let line: Int

    var isConstant: Bool {
        switch form {
        case .number,
             .constant: true
        default: false
        }
    }
}

private struct Item {
    let start: Int
    let key: Expression?
    let value: Expression
    let separator: Range<Int>?
}

private struct Local {
    let name: String
    let expression: Expression
    var uses = 0
}

private struct Parser {
    let tokens: [SettingsToken]
    var index = 0
    var depth = 0
    var tables = 0
    var joinedBytes = 0
    var locals: [Local] = []

    // Luau's priorities: how strongly an operator holds on to its left and to its right.
    private static let operators: [String: (left: Int, right: Int)] = [
        "+": (6, 6), "-": (6, 6), "*": (7, 7), "/": (7, 7), "//": (7, 7), "%": (7, 7), "^": (10, 9), "..": (5, 4)
    ]
    private static let unaryPriority = 8
    private static let keywords: Set<String> = [
        "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in", "local", "nil", "not",
        "or", "repeat", "return", "then", "true", "until", "while"
    ]

    var token: SettingsToken {
        tokens[index]
    }

    var following: SettingsToken {
        tokens[min(index + 1, tokens.count - 1)]
    }

    @discardableResult
    mutating func take() -> SettingsToken {
        let taken = token
        index = min(index + 1, tokens.count - 1)
        return taken
    }

    mutating func take(_ sign: String) -> Bool {
        guard token.kind == .sign, token.text == sign else { return false }
        take()
        return true
    }

    mutating func expect(_ sign: String) throws(SettingsReadError) -> SettingsToken {
        let found = token
        guard take(sign) else { throw refused(.syntax, "'\(sign)' is missing here.") }
        return found
    }

    mutating func name() throws(SettingsReadError) -> String {
        guard token.kind == .word, !Self.keywords.contains(token.text) else {
            throw refused(.syntax, "A name is missing here.")
        }
        return take().text
    }

    func refused(_ refusal: SettingsRefusal, _ message: String, line: Int? = nil) -> SettingsReadError {
        SettingsReadError(refusal: refusal, line: line ?? token.line, message: message)
    }

    func notAnyMore(_ refusal: SettingsRefusal, _ what: String) -> SettingsReadError {
        refused(refusal, "\(what) isn't possible in a settings file any more.")
    }

    // MARK: Statements

    mutating func file(comments: [Range<Int>]) throws(SettingsReadError) -> SettingsReading {
        while token.text == "local" {
            try local()
            _ = take(";")
        }
        guard token.text == "return" else { throw statementRefusal() }
        let line = take().line
        if token.kind == .end || token.text == ";" {
            throw refused(.badValue, "A settings file returns one table.", line: line)
        }
        let returned = try expression()
        if token.text == "," { throw notAnyMore(.unsupportedStatement, "Returning several values") }
        _ = take(";")
        guard token.kind == .end else { throw refused(.syntax, "Nothing can follow `return`.") }
        guard case .table = returned.value else {
            throw refused(.badValue, "A settings file returns one table.", line: line)
        }
        var size = 0
        var reading = try SettingsReading(
            value: settingsValue(returned.value, line: line, depth: 0, size: &size),
            fields: [:],
            tables: [:],
            formulas: [:],
            comments: comments
        )
        // `local settings = { … } return settings`: the table is where the settings are written.
        var root = returned
        if case let .local(slot) = returned.form, locals[slot].uses == 1,
           case .table = locals[slot].expression.form
        {
            root = locals[slot].expression
        }
        map(root, at: [], into: &reading)
        return reading
    }

    private mutating func local() throws(SettingsReadError) {
        take()
        if locals.count >= SettingsReaderLimits.locals { throw refused(.limit, "Too many local names.") }
        if token.text == "function" { throw notAnyMore(.function, "Defining a function") }
        let name = try name()
        if token.text == "<" { throw notAnyMore(.unsupportedStatement, "A variable attribute") }
        if take(":") { try type() }
        if token.text == "," { throw notAnyMore(.unsupportedStatement, "Declaring several locals at once") }
        guard take("=") else { throw notAnyMore(.unsupportedStatement, "A local without a value") }
        let value = try expression()
        if token.text == "," { throw notAnyMore(.unsupportedStatement, "Assigning several values at once") }
        locals.append(Local(name: name, expression: value))
    }

    // Only a type's name, maybe dotted, maybe optional: `OmniWMSettings`, `types.Size?`.
    private mutating func type() throws(SettingsReadError) {
        let written = "Writing a type out (use the type's name)"
        var names = 0
        repeat {
            guard token.kind == .word, !Self.keywords.contains(token.text), token.text != "typeof" else {
                throw notAnyMore(.unsupportedStatement, written)
            }
            take()
            names += 1
        } while names < 2 && take(".")
        _ = take("?")
        if ["<", "|", "&"].contains(token.text) { throw notAnyMore(.unsupportedStatement, written) }
    }

    // Says why something that is neither `local` nor `return` is not data.
    private func statementRefusal() -> SettingsReadError {
        if token.kind == .end { return refused(.badValue, "A settings file returns one table.") }
        if ["if", "for", "while", "repeat", "do", "break", "continue"].contains(token.text) {
            return notAnyMore(.controlFlow, "`\(token.text)`")
        }
        if token.text == "function" { return notAnyMore(.function, "Defining a function") }
        if token.text == "@" { return notAnyMore(.unsupportedStatement, "An attribute") }
        if ["type", "export"].contains(token.text), following.kind == .word {
            return notAnyMore(.unsupportedStatement, "A type declaration")
        }
        if token.kind == .word || token.text == "(" {
            var look = self
            look.take()
            while look.take(".") {
                look.take()
            }
            if look.startsCall {
                return token.text == "require" ? notAnyMore(.require, "`require`")
                    : notAnyMore(.function, "Calling a function")
            }
            if token.kind == .word { return notAnyMore(.unsupportedStatement, "Changing a value after it is set") }
        }
        return refused(.syntax, "This is not a `local` or `return` line.")
    }

    // MARK: Expressions

    var startsCall: Bool {
        ["(", "{", ":"].contains(token.text) && token.kind == .sign || token.isString
    }

    mutating func expression(above limit: Int = 0) throws(SettingsReadError) -> Expression {
        depth += 1
        defer { depth -= 1 }
        if depth > SettingsReaderLimits.parseDepth { throw refused(.limit, "This is nested too deeply.") }
        var left = try token.text == "-" && token.kind == .sign ? negation() : operand()
        while true {
            if ["==", "~=", "<", "<=", ">", ">="].contains(token.text), token.kind == .sign {
                throw notAnyMore(.unsupportedExpression, "A comparison")
            }
            if token.text == "and" || token.text == "or" { throw notAnyMore(.unsupportedExpression, "`and` or `or`") }
            guard token.kind == .sign, let priority = Self.operators[token.text], priority.left > limit else {
                return left
            }
            let sign = take()
            let right = try expression(above: priority.right)
            let range = left.outer.lowerBound ..< right.outer.upperBound
            left = try Expression(
                value: apply(sign.text, left.value, right.value, line: sign.line),
                form: .computed,
                outer: range,
                inner: range,
                line: left.line
            )
        }
    }

    private mutating func negation() throws(SettingsReadError) -> Expression {
        let minus = take()
        let operand = try expression(above: Self.unaryPriority)
        guard case let .number(number) = operand.value else {
            if case .string = operand.value { throw notAnyMore(.unsupportedExpression, "Arithmetic on a string") }
            throw refused(.badValue, "Only a number can be negative.", line: minus.line)
        }
        var form = Expression.Form.computed
        if case .number = operand.form, operand.outer == operand.inner { form = .constant }
        let range = minus.bytes.lowerBound ..< operand.outer.upperBound
        return Expression(value: .number(-number), form: form, outer: range, inner: range, line: minus.line)
    }

    private mutating func operand() throws(SettingsReadError) -> Expression {
        let first = token
        func made(_ value: Value, _ form: Expression.Form) -> Expression {
            Expression(value: value, form: form, outer: first.bytes, inner: first.bytes, line: first.line)
        }
        let result: Expression
        switch (first.kind, first.text) {
        case let (.number(number), _):
            take()
            result = made(.number(number), .number)
        case let (.string(text), _):
            take()
            result = made(.string(text), .constant)
        case (.word, "nil"):
            take()
            result = made(.nil, .constant)
        case (.word, "true"),
             (.word, "false"):
            take()
            result = made(.bool(first.text == "true"), .constant)
        case (.sign, "{"):
            result = try table()
        case (.sign, "("):
            take()
            var inside = try expression()
            let close = try expect(")")
            inside.outer = first.bytes.lowerBound ..< close.bytes.upperBound
            try refuseSuffix()
            result = inside
        case (.word, "function"):
            throw notAnyMore(.function, "A function")
        case (.word, "if"):
            throw notAnyMore(.controlFlow, "`if`")
        case (.word, "not"),
             (.sign, "#"):
            throw notAnyMore(.unsupportedExpression, "`\(first.text)`")
        case (.sign, "..."):
            throw notAnyMore(.unsupportedExpression, "`...`")
        case (.word, _) where !Self.keywords.contains(first.text):
            take()
            let slot = locals.lastIndex { $0.name == first.text }
            if first.text == "require", slot == nil { throw notAnyMore(.require, "`require`") }
            try refuseSuffix()
            guard let slot else {
                throw refused(.unknownName, "'\(first.text)' is not a name set above.", line: first.line)
            }
            locals[slot].uses += 1
            result = made(locals[slot].expression.value, .local(slot))
        default:
            throw refused(.syntax, "A value is missing here.")
        }
        if token.text == "::" { throw notAnyMore(.unsupportedExpression, "A type cast `::`") }
        return result
    }

    // After a name or a parenthesis Luau would go on to read a call or a field.
    private mutating func refuseSuffix() throws(SettingsReadError) {
        var field = false
        while take(".") {
            _ = try name()
            field = true
        }
        if startsCall { throw notAnyMore(.function, "Calling a function") }
        if field || token.text == "[" { throw notAnyMore(.unsupportedExpression, "Reading a field of a value") }
    }

    private mutating func table() throws(SettingsReadError) -> Expression {
        let open = take()
        var entries: [Key: Value] = [:]
        var items: [Item] = []
        var position = 0
        // Luau assigns in the order written, and nil takes a key away again.
        func set(_ key: Key, _ value: Value) {
            if case .nil = value { entries[key] = nil } else { entries[key] = value }
        }
        while token.text != "}" || token.kind != .sign {
            let start = token.bytes.lowerBound
            var key: Expression?
            var value: Expression
            if take("[") {
                let written = try expression()
                _ = try expect("]")
                _ = try expect("=")
                value = try expression()
                guard let found = written.value.key else { throw refused(.badValue, "A key can't be nil or nan.") }
                key = written
                set(found, value.value)
            } else if token.kind == .word, following.text == "=", !Self.keywords.contains(token.text) {
                let name = take()
                take()
                value = try expression()
                let text = Array(name.text.utf8)
                key = Expression(
                    value: .string(text),
                    form: .constant,
                    outer: name.bytes,
                    inner: name.bytes,
                    line: name.line
                )
                set(.string(text), value.value)
            } else {
                value = try expression()
                position += 1
                set(.number(Double(position)), value.value)
            }
            let separator = token.text == "," || token.text == ";" ? take().bytes : nil
            items.append(Item(start: start, key: key, value: value, separator: separator))
            if separator == nil, token.text != "}" { throw refused(.syntax, "',' or '}' is missing here.") }
        }
        let range = open.bytes.lowerBound ..< take().bytes.upperBound
        tables += 1
        return Expression(
            value: .table(entries, id: tables),
            form: .table(items),
            outer: range,
            inner: range,
            line: open.line
        )
    }

    // MARK: Values

    private mutating func apply(
        _ sign: String, _ left: Value, _ right: Value, line: Int
    ) throws(SettingsReadError) -> Value {
        if sign == ".." {
            let joined = try text(left, line: line) + text(right, line: line)
            joinedBytes += joined.count
            guard joinedBytes <= SettingsReaderLimits.stringBytes else {
                throw refused(.limit, "The joined strings are too long.", line: line)
            }
            return .string(joined)
        }
        guard case let .number(lhs) = left, case let .number(rhs) = right else {
            switch (left, right) {
            case (.number, .string),
                 (.string, .number),
                 (.string, .string):
                throw notAnyMore(.unsupportedExpression, "Arithmetic on a string")
            default:
                throw refused(.badValue, "Arithmetic needs two numbers.", line: line)
            }
        }
        switch sign {
        case "+": return .number(lhs + rhs)
        case "-": return .number(lhs - rhs)
        case "*": return .number(lhs * rhs)
        case "/": return .number(lhs / rhs)
        case "//": return .number(floor(lhs / rhs))
        // Fused, because clang fused it in Luau on this processor: the last digits differ otherwise.
        case "%": return .number(fma(-floor(lhs / rhs), rhs, lhs))
        default: return .number(pow(lhs, rhs))
        }
    }

    private func text(_ value: Value, line: Int) throws(SettingsReadError) -> [UInt8] {
        switch value {
        case let .string(text): text
        case let .number(number): Array(Self.written(number).utf8)
        default: throw refused(.badValue, "`..` joins strings and numbers.", line: line)
        }
    }

    // A number as Luau prints it: the shortest digits, plain from 1e-6 up to 1e21.
    private static func written(_ number: Double) -> String {
        if number.isNaN { return "nan" }
        if number.isInfinite { return number < 0 ? "-inf" : "inf" }
        let sign = number.sign == .minus ? "-" : ""
        if number == 0 { return sign + "0" }
        // Swift has the same shortest digits; only the layout differs.
        let parts = abs(number).description.split(separator: "e")
        let mantissa = parts[0].split(separator: ".")
        var digits = String(mantissa.joined())
        var point = mantissa[0].count + (parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
        while digits.hasPrefix("0") {
            digits.removeFirst()
            point -= 1
        }
        while digits.hasSuffix("0") {
            digits.removeLast()
        }
        let count = digits.count
        if point < -5 || point > 21 {
            let rest = count > 1 ? "." + digits.dropFirst() : ""
            let exponent = String(abs(point - 1))
            let padded = exponent.count < 2 ? "0" + exponent : exponent
            return sign + digits.prefix(1) + rest + (point < 1 ? "e-" : "e+") + padded
        }
        if point <= 0 { return sign + "0." + String(repeating: "0", count: -point) + digits }
        if point >= count { return sign + digits + String(repeating: "0", count: point - count) }
        return sign + digits.prefix(point) + "." + digits.dropFirst(point)
    }

    // What the returned table is to the app: records and lists. `size` is its length as JSON,
    // counted while going, because shared locals can multiply it.
    private func settingsValue(
        _ value: Value, line: Int, depth: Int, size: inout Int
    ) throws(SettingsReadError) -> SettingsLuauValue {
        func bad(_ message: String) -> SettingsReadError {
            refused(.badValue, message, line: line)
        }
        func count(_ bytes: Int) throws(SettingsReadError) {
            size += bytes
            if size > SettingsReaderLimits.outputBytes {
                throw refused(.limit, "The settings add up to more than 1 MiB.", line: line)
            }
        }
        func string(_ bytes: [UInt8]) throws(SettingsReadError) -> String {
            try count(bytes.reduce(2) { $0 + ($1 < 32 ? 6 : $1 == 34 || $1 == 92 ? 2 : 1) })
            guard let text = String(bytes: bytes, encoding: .utf8) else { throw bad("A string is not valid UTF-8.") }
            return text
        }
        if depth > SettingsReaderLimits.valueDepth {
            throw refused(.limit, "Tables are nested too deeply.", line: line)
        }
        switch value {
        case .nil:
            throw bad("A setting can't be nil.")
        case let .bool(flag):
            try count(flag ? 4 : 5)
            return .boolean(flag)
        case let .number(number):
            guard number.isFinite else { throw bad("A setting can't be inf or nan.") }
            let whole = Int64(exactly: number)
            try count(whole.map { String($0).count } ?? String(number).count)
            return whole.map { .integer($0) } ?? .number(number)
        case let .string(bytes):
            return try .string(string(bytes))
        case let .table(entries, _):
            try count(2 + max(0, entries.count - 1))
            var record: [String: SettingsLuauValue] = [:]
            for (key, entry) in entries {
                guard case let .string(bytes) = key else { break }
                let field = try string(bytes)
                try count(1)
                record[field] = try settingsValue(entry, line: line, depth: depth + 1, size: &size)
            }
            if record.count == entries.count { return .record(record) }
            var list: [SettingsLuauValue] = []
            for position in 1 ... entries.count {
                guard let entry = entries[.number(Double(position))] else {
                    throw bad("A table is either a list without gaps or a set of named values.")
                }
                try list.append(settingsValue(entry, line: line, depth: depth + 1, size: &size))
            }
            return .list(list)
        }
    }

    // MARK: Where everything is written, for the writer

    private func map(_ expression: Expression, at path: [String], into reading: inout SettingsReading) {
        guard case let .table(items) = expression.form else {
            reading.fields[path] = SettingsField(
                bytes: expression.inner,
                line: expression.line,
                literal: expression.isConstant,
                record: false
            )
            if !expression.isConstant {
                let site = SettingsCodeSite(line: expression.line, bytes: expression.inner)
                reading.formulas[SettingsReader.normalize(path), default: []].append(site)
            }
            return
        }
        let names = Self.recordNames(items)
        reading.fields[path] = SettingsField(
            bytes: expression.inner,
            line: expression.line,
            literal: false,
            record: names != nil
        )
        let positions = names == nil ? Self.listPositions(items) : nil
        if names == nil, positions == nil {
            let site = SettingsCodeSite(line: expression.line, bytes: expression.inner)
            reading.formulas[SettingsReader.normalize(path), default: []].append(site)
            return
        }
        var written: [SettingsSourceTable.Item] = []
        for (offset, item) in items.enumerated() {
            written.append(SettingsSourceTable.Item(
                key: names?[offset], listIndex: positions?[offset],
                indexToken: names == nil ? item.key?.inner : nil,
                bytes: item.start ..< item.value.outer.upperBound, value: item.value.outer, separator: item.separator
            ))
            let step = names?[offset] ?? String(positions?[offset] ?? 0)
            map(item.value, at: path + [step], into: &reading)
        }
        reading.tables[path] = SettingsSourceTable(bytes: expression.inner, items: written)
    }

    // The names, if every item is `name = …` or `["name"] = …` and no name comes twice.
    private static func recordNames(_ items: [Item]) -> [String]? {
        var seen: Set<[UInt8]> = []
        var names: [String] = []
        for item in items {
            guard let key = item.key, key.isConstant, key.outer == key.inner, case let .string(name) = key.value,
                  seen.insert(name).inserted
            else { return nil }
            names.append(String(decoding: name, as: UTF8.self))
        }
        return names
    }

    // Each item's place from 0, if the plain and `[n] = …` items fill 1…count exactly once.
    private static func listPositions(_ items: [Item]) -> [Int]? {
        var taken: Set<Int> = []
        var positions: [Int] = []
        var plain = 0
        for item in items {
            var position: Int?
            if let key = item.key {
                if case .number = key.form, case let .number(number) = key.value { position = Int(exactly: number) }
            } else {
                plain += 1
                position = plain
            }
            guard let position, (1 ... items.count).contains(position), taken.insert(position).inserted else {
                return nil
            }
            positions.append(position - 1)
        }
        return positions
    }
}
