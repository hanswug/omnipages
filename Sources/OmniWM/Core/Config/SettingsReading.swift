// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

// What the settings reader gives back, and what it refuses.

import Foundation

struct SettingsField: Sendable, Equatable {
    let bytes: Range<Int> // of the expression, without its parentheses
    let line: Int
    let literal: Bool // a plain constant, which the writer may simply replace
    let record: Bool // a table of named values
}

struct SettingsReading: Sendable {
    let value: SettingsLuauValue // the returned table
    var fields: [[String]: SettingsField] // by path; [] is the root expression
    var tables: [[String]: SettingsSourceTable] // by path, only for record and list tables that were walked
    var formulas: [[String]: [
        SettingsCodeSite
    ]] // by NORMALIZED path (see normalize): non-literal, non-walkable expressions
    let comments: [Range<Int>] // byte ranges of every comment, in order
}

enum SettingsRefusal: String, Sendable {
    case syntax // not Luau at all
    case function // function definitions or calls (includes math.floor, setmetatable)
    case require
    case controlFlow // if / for / while / repeat / do, if-expressions
    case interpolation
    case unsupportedExpression // comparisons, and/or/not, #, a.b, a[1], ::casts, string<->number arithmetic
    case unsupportedStatement // assignments, `type` declarations, local without value, several names/values
    case unknownName
    case badValue // inf/nan, mixed or sparse table, odd key, bad UTF-8, nil key, not one table returned
    case limit // size, depth
}

struct SettingsReadError: Error, Equatable {
    let refusal: SettingsRefusal
    let line: Int
    let message: String
}

enum SettingsReaderLimits {
    static let sourceBytes = 1 << 20 // source larger than this: .limit, line 1
    static let outputBytes = 1 << 20 // size of the value as compact JSON: .limit
    static let valueDepth = 64 // tables nested deeper: .limit (root table is depth 0; depth > 64 refused)
    static let parseDepth = 200 // nesting while parsing: .limit
    static let stringBytes = 8 << 20 // total bytes of strings built by `..`: .limit
    static let locals = 200 // more locals than this: .limit
}
