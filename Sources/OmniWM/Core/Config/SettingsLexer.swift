// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

// Cuts a settings file into words, numbers, strings and signs, the way Luau reads them.

import Darwin

struct SettingsToken {
    enum Kind: Equatable {
        case word, sign, end
        case number(Double)
        case string([UInt8])
    }

    let kind: Kind
    let text: String // the word or the sign, else empty
    let bytes: Range<Int>
    let line: Int

    var isString: Bool {
        if case .string = kind { true } else { false }
    }
}

struct SettingsLexer {
    private let bytes: [UInt8]
    private var offset = 0
    private var line = 1
    private(set) var comments: [Range<Int>] = []

    // Longest first. Most are only here to be named when they are refused.
    private static let signs = [
        "...", "..=", "//=", "..", "//", "->", "::", "==", "~=", "<=", ">=", "+=", "-=", "*=", "/=", "%=", "^=",
        "+", "-", "*", "/", "%", "^", "#", "(", ")", "[", "]", "{", "}", "<", ">", "=", ";", ":", ",", ".", "?",
        "&", "|", "@"
    ].map { ($0, Array($0.utf8)) }

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    // The last token is always `.end`. A zero byte ends the file, as it does for Luau.
    mutating func tokens() throws(SettingsReadError) -> [SettingsToken] {
        var result: [SettingsToken] = []
        repeat {
            try skipSpaceAndComments()
            try result.append(token())
        } while result.last?.kind != .end
        return result
    }

    private var current: UInt8 {
        byte(0)
    }

    private func byte(_ ahead: Int) -> UInt8 {
        offset + ahead < bytes.count ? bytes[offset + ahead] : 0
    }

    private mutating func advance() {
        guard offset < bytes.count else { return }
        if bytes[offset] == UInt8(ascii: "\n") { line += 1 }
        offset += 1
    }

    private func failure(_ message: String, _ refusal: SettingsRefusal = .syntax) -> SettingsReadError {
        SettingsReadError(refusal: refusal, line: line, message: message)
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 32 || (9 ... 13).contains(byte)
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte | 32) || byte == UInt8(ascii: "_")
    }

    private mutating func skipSpaceAndComments() throws(SettingsReadError) {
        while true {
            while Self.isSpace(current) {
                advance()
            }
            guard current == UInt8(ascii: "-"), byte(1) == UInt8(ascii: "-") else { return }
            let start = offset
            offset += 2
            if let level = longBracketLevel(), level >= 0 {
                _ = try longText(level)
            } else {
                while current != 0, current != UInt8(ascii: "\n"), current != UInt8(ascii: "\r") {
                    advance()
                }
            }
            comments.append(start ..< offset)
        }
    }

    // At `[`: the number of `=` in `[==[`, -1 for a plain `[`, -2 for `[=` that opens nothing.
    private func longBracketLevel() -> Int? {
        guard current == UInt8(ascii: "[") else { return nil }
        var level = 0
        while byte(level + 1) == UInt8(ascii: "=") {
            level += 1
        }
        if byte(level + 1) == UInt8(ascii: "[") { return level }
        return level == 0 ? -1 : -2
    }

    private mutating func longText(_ level: Int) throws(SettingsReadError) -> [UInt8] {
        offset += level + 2
        let start = offset
        let closing = [UInt8(ascii: "]")] + Array(repeating: UInt8(ascii: "="), count: level) + [UInt8(ascii: "]")]
        while current != 0 {
            guard bytes[offset...].starts(with: closing) else {
                advance()
                continue
            }
            var text = bytes[start ..< offset]
            offset += closing.count
            // Luau drops a first line break and reads \r\n as \n.
            if text.starts(with: [13, 10]) { text = text.dropFirst(2) } else if text.first == 10 { text.removeFirst() }
            return text.indices.compactMap { index in
                text[index] == 13 && index + 1 < text.endIndex && text[index + 1] == 10 ? nil : text[index]
            }
        }
        throw failure("A long bracket is never closed.")
    }

    private mutating func token() throws(SettingsReadError) -> SettingsToken {
        let start = offset
        let startLine = line
        func made(_ kind: SettingsToken.Kind, _ text: String = "") -> SettingsToken {
            SettingsToken(kind: kind, text: text, bytes: start ..< offset, line: startLine)
        }
        let first = current
        if first == 0 { return made(.end) }
        if let level = longBracketLevel() {
            if level >= 0 { return try made(.string(longText(level))) }
            if level == -2 { throw failure("This long bracket is not written right.") }
        }
        if first == UInt8(ascii: "\"") || first == UInt8(ascii: "'") || first == UInt8(ascii: "`") {
            return try made(.string(quoted(first)))
        }
        if Self.isDigit(first) || (first == UInt8(ascii: ".") && Self.isDigit(byte(1))) {
            return try made(.number(number()))
        }
        if Self.isLetter(first) {
            while Self.isLetter(current) || Self.isDigit(current) {
                offset += 1
            }
            return made(.word, String(decoding: bytes[start ..< offset], as: UTF8.self))
        }
        for (sign, characters) in Self.signs where characters[0] == first && bytes[offset...].starts(with: characters) {
            offset += characters.count
            return made(.sign, sign)
        }
        throw failure("This character can't be in a settings file.")
    }

    private mutating func number() throws(SettingsReadError) -> Double {
        let start = offset
        repeat {
            offset += 1
        } while Self.isDigit(current) || current == UInt8(ascii: ".") || current == UInt8(ascii: "_")
        if current | 32 == UInt8(ascii: "e") {
            offset += 1
            if current == UInt8(ascii: "+") || current == UInt8(ascii: "-") { offset += 1 }
        }
        while Self.isLetter(current) || Self.isDigit(current) {
            offset += 1
        }
        let digits = bytes[start ..< offset].filter { $0 != UInt8(ascii: "_") }
        guard let value = Self.value(of: String(decoding: digits, as: UTF8.self)) else {
            throw failure("This number is not written right.")
        }
        return value
    }

    // As Luau: 0x and 0b are whole numbers, everything else is what strtod reads.
    private static func value(of text: String) -> Double? {
        let prefix = text.prefix(2).lowercased()
        let base: Int32? = text.utf8.count > 2 ? (prefix == "0x" ? 16 : prefix == "0b" ? 2 : nil) : nil
        let digits = base == 2 ? String(text.dropFirst(2)) : text
        if base == 2, digits.lowercased().hasPrefix("0b") { return nil }
        return digits.withCString { start in
            var end: UnsafeMutablePointer<CChar>?
            let value = base.map { Double(strtoull(start, &end, $0)) } ?? strtod(start, &end)
            return end?.pointee == 0 ? value : nil
        }
    }

    private mutating func quoted(_ quote: UInt8) throws(SettingsReadError) -> [UInt8] {
        var text: [UInt8] = []
        offset += 1
        while current != quote {
            switch current {
            case 0,
                 10,
                 13:
                throw failure("A string is never closed.")
            case UInt8(ascii: "{") where quote == UInt8(ascii: "`"):
                throw failure("String interpolation isn't possible in a settings file any more.", .interpolation)
            case UInt8(ascii: "\\"):
                offset += 1
                try escape(into: &text)
            default:
                text.append(current)
                offset += 1
            }
        }
        offset += 1
        return text
    }

    private mutating func escape(into text: inout [UInt8]) throws(SettingsReadError) {
        let letter = current
        switch letter {
        case 0:
            throw failure("A string is never closed.")
        case 13:
            advance()
            if current == 10 { advance() }
            text.append(10)
            return
        case UInt8(ascii: "z"):
            advance()
            while Self.isSpace(current) {
                advance()
            }
            return
        case UInt8(ascii: "x"):
            offset += 1
            guard let value = hex(count: 2), value.digits == 2 else { throw failure("\\x needs two hex digits.") }
            text.append(UInt8(value.number))
        case UInt8(ascii: "u"):
            try unicodeEscape(into: &text)
        case _ where Self.isDigit(letter):
            var code = 0
            var digits = 0
            while digits < 3, Self.isDigit(current) {
                code = code * 10 + Int(current - UInt8(ascii: "0"))
                offset += 1
                digits += 1
            }
            guard code <= 255 else { throw failure("A decimal escape can be at most 255.") }
            text.append(UInt8(code))
        default:
            let named: [UInt8: UInt8] = [
                UInt8(ascii: "a"): 7, UInt8(ascii: "b"): 8, UInt8(ascii: "f"): 12, UInt8(ascii: "n"): 10,
                UInt8(ascii: "r"): 13, UInt8(ascii: "t"): 9, UInt8(ascii: "v"): 11
            ]
            text.append(named[letter] ?? letter)
            advance()
        }
    }

    private mutating func hex(count: Int) -> (number: UInt64, digits: Int)? {
        var number: UInt64 = 0
        var digits = 0
        while digits < count, let digit = Character(UnicodeScalar(current)).hexDigitValue {
            number = number << 4 | UInt64(digit)
            offset += 1
            digits += 1
        }
        return digits > 0 ? (number, digits) : nil
    }

    private mutating func unicodeEscape(into text: inout [UInt8]) throws(SettingsReadError) {
        let broken = failure("\\u needs a code point in braces.")
        offset += 1
        guard current == UInt8(ascii: "{") else { throw broken }
        offset += 1
        guard let value = hex(count: 16), current == UInt8(ascii: "}") else { throw broken }
        offset += 1
        // Luau keeps the low 32 bits and also writes surrogates, which Swift's scalars don't take.
        let code = UInt32(truncatingIfNeeded: value.number)
        switch code {
        case ..<0x80:
            text.append(UInt8(code))
        case ..<0x800:
            text += [UInt8(0xC0 | code >> 6), UInt8(0x80 | code & 0x3F)]
        case ..<0x10000:
            text += [UInt8(0xE0 | code >> 12), UInt8(0x80 | code >> 6 & 0x3F), UInt8(0x80 | code & 0x3F)]
        case ..<0x110000:
            text += [
                UInt8(0xF0 | code >> 18), UInt8(0x80 | code >> 12 & 0x3F), UInt8(0x80 | code >> 6 & 0x3F),
                UInt8(0x80 | code & 0x3F)
            ]
        default:
            throw broken
        }
    }
}
