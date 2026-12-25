import Testing

@testable import InventarioApp

struct FieldTests {
    @Test(arguments: [("", "\t"), ("person", "person\t"), ("person", "per\tson")])
    func theTabKeyOnTheScreenWritesATab(old: String, new: String) {
        #expect(new.hasNewTab(after: old))
    }

    @Test(arguments: [("", ""), ("a", "ab"), ("ab", "a"), ("", "pasted\ttext"), ("a\t", "a")])
    func anotherChangeIsNoTab(old: String, new: String) {
        #expect(!new.hasNewTab(after: old))
    }
}
