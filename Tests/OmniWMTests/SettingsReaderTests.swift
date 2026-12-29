// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

final class SettingsReaderTests: XCTestCase {
    private func read(_ source: String) throws -> SettingsReading {
        try SettingsReader.read(Data(source.utf8))
    }

    private func assertRefusal(
        _ source: String,
        _ expected: SettingsRefusal,
        line expectedLine: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        do {
            _ = try read(source)
            XCTFail("Expected \(expected), got success", file: file, line: line)
        } catch let error as SettingsReadError {
            XCTAssertEqual(error.refusal, expected, error.message, file: file, line: line)
            XCTAssertEqual(error.line, expectedLine, error.message, file: file, line: line)
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }

    func testComments() throws {
        let src = "-- header\n--[[ block\ncomment ]] return --[=[ inner ]=] { a = 1 } -- tail"
        let r = try read(src)
        XCTAssertEqual(r.value, .record(["a": .integer(1)]))
        XCTAssertEqual(r.comments.count, 4)
        XCTAssertEqual(String(decoding: Array(src.utf8)[r.comments[0]], as: UTF8.self), "-- header")
        XCTAssertEqual(String(decoding: Array(src.utf8)[r.comments[1]], as: UTF8.self), "--[[ block\ncomment ]]")
        assertRefusal("--[[ unterminated", .syntax, line: 1)
    }

    func testLocalsAndTypes() throws {
        let src = """
        local a: number = 10
        local b: Shape? = { x = a }
        local a = a + 5
        local c: Module.Box = { v = a }
        return { first = a, second = b, third = c, alias = c }
        """
        let r = try read(src)
        XCTAssertEqual(r.value, .record([
            "first": .integer(15),
            "second": .record(["x": .integer(10)]),
            "third": .record(["v": .integer(15)]),
            "alias": .record(["v": .integer(15)])
        ]))
        assertRefusal("local x: typeof(1) = 1\nreturn {}", .unsupportedStatement, line: 1)
        assertRefusal("local x: number | string = 1\nreturn {}", .unsupportedStatement, line: 1)
        assertRefusal("local x = x\nreturn {}", .unknownName, line: 1)
        assertRefusal("local x: { number } = {}\nreturn {}", .unsupportedStatement, line: 1)
        assertRefusal("local x: a | b = 1\nreturn {}", .unsupportedStatement, line: 1)
    }

    func testNumbers() throws {
        let src = "return { d = 1_000.5, lead = .5, trail = 5., hex = 0x1_A, bin = 0b1010_0101, exp = 1.5e2, neg = -0.25 }"
        let r = try read(src)
        XCTAssertEqual(r.value, .record([
            "d": .number(1000.5),
            "lead": .number(0.5),
            "trail": .integer(5),
            "hex": .integer(26),
            "bin": .integer(165),
            "exp": .integer(150),
            "neg": .number(-0.25)
        ]))
        assertRefusal("return { x = 0x }", .syntax, line: 1)
        assertRefusal("return { x = 1 / 0 }", .badValue, line: 1)
        let okInf = try read("local inf = 1 / 0\nreturn { z = 1 / inf }")
        XCTAssertEqual(okInf.value, .record(["z": .integer(0)]))
    }

    func testStrings() throws {
        let src = """
        local bad = "\\xff"
        return {
            esc = "a\\nb\\x41\\u{42}\\67\\z   end",
            long = [[
        line1
        line2]],
            tick = `plain\\u{21}`,
            cat = "n=" .. 1 .. "," .. 0.5 .. "," .. -0.0,
        }
        """
        let r = try read(src)
        XCTAssertEqual(r.value, .record([
            "esc": .string("a\nbABCend"),
            "long": .string("line1\nline2"),
            "tick": .string("plain!"),
            "cat": .string("n=1,0.5,-0")
        ]))
        assertRefusal("return { s = `hi {1}` }", .interpolation, line: 1)
        assertRefusal("return { s = \"\\xff\" }", .badValue, line: 1)
    }

    func testOperatorsAndPrecedence() throws {
        let src = "return { a = -2^2, b = 2^-2, c = 2^3^2, d = 7 // 2, e = -7 % 4, f = 1 .. 2 + 3 }"
        let r = try read(src)
        XCTAssertEqual(r.value, .record([
            "a": .integer(-4),
            "b": .number(0.25),
            "c": .integer(512),
            "d": .integer(3),
            "e": .integer(1),
            "f": .string("15")
        ]))
    }

    func testTablesAndListRecordRules() throws {
        let r =
            try read(
                "return { rec = { a = 1; b = 2, }, list = { 'a', [1] = 'z' }, other = { [1] = 'z', 'a' }, trim = { 1, 2, nil }, empty = {} }"
            )
        XCTAssertEqual(r.value, .record([
            "rec": .record(["a": .integer(1), "b": .integer(2)]),
            "list": .list([.string("z")]),
            "other": .list([.string("a")]),
            "trim": .list([.integer(1), .integer(2)]),
            "empty": .record([:])
        ]))
        assertRefusal("return { 1, nil, 3 }", .badValue, line: 1)
        assertRefusal("return { a = 1, 2 }", .badValue, line: 1)
        assertRefusal("return { [nil] = 1 }", .badValue, line: 1)
    }

    func testStructureFlagsAndNormalization() throws {
        let src = """
        local root = {
            lit = (-42),
            notLit = -(42),
            empty = {},
            list = { [2] = "b", [(1)] = "a" },
            scratchpads = { labels = { [" 07 "] = 1 + 2 } },
            workspaceBar = { iconOverrides = { [" Safari "] = 1 + 2 } },
        }
        return root
        """
        let r = try read(src)
        XCTAssertEqual(r.fields[[]]?.record, true)
        XCTAssertEqual(r.fields[["lit"]]?.literal, true)
        XCTAssertEqual(r.fields[["notLit"]]?.literal, false)
        XCTAssertEqual(r.fields[["empty"]]?.record, true)
        XCTAssertEqual(r.tables[["list"]]?.items.map(\.listIndex), [1, 0])
        XCTAssertNotNil(r.formulas[["scratchpads", "labels", "7"]])
        XCTAssertNotNil(r.formulas[["workspaceBar", "iconOverrides", "safari"]])
        XCTAssertNotNil(r.formulas[["notLit"]])
    }

    func testByteRanges() throws {
        let src = "return {\n  a = (1),\n  b = 2\n}"
        let r = try read(src)
        let bytes = Array(src.utf8)
        let slice: (Range<Int>) -> String = { String(decoding: bytes[$0], as: UTF8.self) }
        let table = try XCTUnwrap(r.tables[[]])
        XCTAssertEqual(slice(table.bytes), "{\n  a = (1),\n  b = 2\n}")
        XCTAssertEqual(slice(table.items[0].bytes), "a = (1)")
        XCTAssertEqual(slice(table.items[0].value), "(1)")
        XCTAssertEqual(slice(try XCTUnwrap(table.items[0].separator)), ",")
        XCTAssertEqual(slice(try XCTUnwrap(r.fields[["a"]]).bytes), "1")
        XCTAssertEqual(r.fields[["a"]]?.line, 2)
        XCTAssertNil(table.items[1].separator)
    }

    func testRefusalsAndLines() {
        assertRefusal("return { f = math.floor(1) }", .function, line: 1)
        assertRefusal("local m = require('x')\nreturn {}", .require, line: 1)
        assertRefusal("if true then\nend\nreturn {}", .controlFlow, line: 1)
        assertRefusal("return { a = 1 == 2 }", .unsupportedExpression, line: 1)
        assertRefusal("return { a = '3' + 1 }", .unsupportedExpression, line: 1)
        assertRefusal("local a, b = 1, 2\nreturn {}", .unsupportedStatement, line: 1)
        assertRefusal("type Foo = number\nreturn {}", .unsupportedStatement, line: 1)
        assertRefusal("return { x = unknownVar }", .unknownName, line: 1)
        assertRefusal("return 123", .badValue, line: 1)
        assertRefusal("\u{FEFF}return {}", .syntax, line: 1)
    }

    // The app reads on a queue whose thread has a small stack; running off it would crash the run.
    func testDeepNestingIsRefusedOnASmallStack() {
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            for opening in ["(", "{", "- ", "2^", "1 .. ", "{ a = ", "{ [", "- (", "{ ("] {
                let text = "return " + String(repeating: opening, count: 100_000) + "1"
                var refusal: SettingsRefusal?
                do throws(SettingsReadError) { _ = try SettingsReader.read(Data(text.utf8)) } catch {
                    refusal = error.refusal
                }
                XCTAssertEqual(refusal, .limit, opening)
            }
            for (opening, closing) in [("(", ")"), ("{", "}"), ("{ a = ", "}")] {
                let depth = SettingsReaderLimits.parseDepth - 3
                let text = "return { x = " + String(repeating: opening, count: depth) + "1"
                    + String(repeating: closing, count: depth) + " }"
                _ = try? SettingsReader.read(Data(text.utf8))
            }
            done.signal()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        XCTAssertEqual(done.wait(timeout: .now() + 60), .success)
    }

    func testLimits() throws {
        assertRefusal(
            "return " + String(repeating: "(", count: 250) + "1" + String(repeating: ")", count: 250),
            .limit,
            line: 1
        )
        assertRefusal("return { x = " + String(repeating: "2^", count: 250) + "2 }", .limit, line: 1)
        assertRefusal(
            "return " + String(repeating: "{", count: 70) + String(repeating: "}", count: 70),
            .limit,
            line: 1
        )
        let manyLocals = (0 ... SettingsReaderLimits.locals).map { "local x\($0) = 1" }.joined(separator: "\n") + "\nreturn {}"
        assertRefusal(manyLocals, .limit, line: SettingsReaderLimits.locals + 1)
        let bigChain = "return { s = " + Array(repeating: "1", count: 20_000).joined(separator: "+") + " }"
        let r = try read(bigChain)
        XCTAssertEqual(r.value, .record(["s": .integer(20_000)]))
    }
}
