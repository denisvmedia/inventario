import Foundation
import Testing

@testable import InventarioCore

struct JSONValueTests {
    private func value(_ text: String) throws -> JSONValue { try JSONValue(json: Data(text.utf8)) }

    @Test(arguments: [
        #"{"b":1,"a":[true,false,null],"c":{"z":{},"y":[]}}"#,
        #"[0,-0,10.50,1e3,1E-7,-12.0e+10,123456789012345678901234567890,0.1000000000000000055]"#,
        #"["","ž 🚲 e\u0301","\"\\/\b\f\n\r\t","\u0000\u001f\u003c\u003e\u0026\u2028\u2029"]"#
    ])
    func aValueComesBackByteForByte(text: String) throws {
        let text = text.replacingOccurrences(of: #"e\u0301"#, with: "e\u{301}")

        #expect(String(bytes: try value(text).json, encoding: .utf8) == text)
    }

    @Test
    func escapesAreRead() throws {
        #expect(try value(#""\u017e \ud83d\udeb2 \ud83d x \/""#) == .text("ž 🚲 \u{FFFD} x /"))
        #expect(try value(#""\ud83d\u0041""#) == .text("\u{FFFD}A"))
        #expect(try value(" [ 1 , 2 ] \n") == [1, 2])
    }

    @Test(arguments: [
        "", " ", "{", "}", "[1", "[1,]", "[,1]", "{\"a\"}", "{\"a\":}", "{\"a\":1,}", "{a:1}", "'a'", "\"a", "\"\\x\"",
        "\"\\u12\"", "\"\\u+123\"", "\"\n\"", "01", "1.", ".5", "+1", "1e", "-", "tru", "nul", "NaN", "1 2", "[1] x",
        "<html>"
    ])
    func anythingElseIsNoJSON(text: String) {
        #expect(throws: Failure.unexpected) { try value(text) }
    }

    @Test
    func textThatIsNotUTF8IsRefused() {
        #expect(throws: Failure.unexpected) { try JSONValue(json: Data([0x22, 0xFF, 0x22])) }
    }

    @Test
    func aDeepAnswerDoesNotExhaustTheStack() {
        #expect(throws: Failure.unexpected) { try value(String(repeating: "[", count: 1_000_000)) }
        #expect(throws: Failure.unexpected) { try value(String(repeating: #"{"a":"#, count: 1_000_000)) }
    }

    @Test
    func aFieldKeepsItsPlaceWhenItChanges() throws {
        var object = try value(#"{"a":1,"b":2,"c":3}"#).object
        object["b"] = "x"
        object["a"] = nil
        object["d"] = .null

        #expect(object.names == ["b", "c", "d"])
        #expect(object["a"] == nil)
        #expect(object["d"] == .null)
    }

    /// Swift takes "é" and "e" with an accent for the same text. The server does not.
    @Test
    func namesAreComparedByTheirScalars() throws {
        let object = try value("{\"\u{E9}\":1,\"e\u{301}\":2}").object

        #expect(object.count == 2)
        #expect(object["e\u{301}"] == 2)
        #expect(JSONValue.text("\u{E9}") != .text("e\u{301}"))
    }

    @Test
    func readingIsLenient() throws {
        let row = try value(#"{"text": "a", "number": 10.50, "null": null, "flag": true, "list": ["a", null, 1]}"#)

        #expect(row["text"].text == "a")
        #expect(row["number"].text == "10.50")
        #expect(row["null"].text.isEmpty)
        #expect(row["missing"]["deeper"].text.isEmpty)
        #expect(row["missing"].list.isEmpty)
        #expect(row["list"].texts == ["a", "", "1"])
        #expect(row["flag"].flag == true)
        #expect(row["text"].flag == nil)
        #expect(row["number"].int == nil)
        #expect(try value("12").int == 12)
        #expect(try value(#""12""#).int == 12)
        #expect(try value("10.50").text == "10.50")
    }

    @Test
    func aNullListIsEmptyAndAMissingOneIsAMistake() throws {
        #expect(try value(#"{"data": null}"#).rows().isEmpty)
        #expect(throws: Failure.unexpected) { try value("{}").rows() }
        #expect(throws: Failure.unexpected) { try value(#"{"data": {}}"#).rows() }
    }
}
