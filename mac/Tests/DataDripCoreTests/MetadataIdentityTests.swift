import Testing
import DataDripCore

@Test func catalogIdentityDoesNotDependOnTheDisplayDelimiter() {
    let schemaWithDot = DatabaseObject(schema: "a.b", name: "c", kind: .table, columns: [])
    let tableWithDot = DatabaseObject(schema: "a", name: "b.c", kind: .table, columns: [])

    #expect(schemaWithDot.displayName == tableWithDot.displayName)
    #expect(Set([schemaWithDot.id, tableWithDot.id]).count == 2)
    #expect(schemaWithDot.qualifiedName == "\"a.b\".\"c\"")
    #expect(tableWithDot.qualifiedName == "\"a\".\"b.c\"")
}
