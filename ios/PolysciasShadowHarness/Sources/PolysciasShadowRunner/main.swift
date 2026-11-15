import Foundation
import PolysciasShadowHarness

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: polyscias-shadow <web-oracle.json>\n".utf8))
    exit(2)
}

do {
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let fixture = try ShadowComparator.decode(data)
    let report = ShadowComparator.compare(fixture)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(report), as: UTF8.self))
    exit(report.mismatchCount == 0 ? 0 : 1)
} catch {
    FileHandle.standardError.write(Data("shadow harness error: \(error)\n".utf8))
    exit(2)
}
