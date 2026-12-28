// Compile with the actual presentation decoder from FastTranscriptClient.
import Foundation

@main
struct VerifyDesktop {
    static func main() throws {
        var decoder = TranscriptStreamDecoder()
        let input = FileHandle.standardInput
        var text = ""
        var updates = 0
        while let bytes = try input.read(upToCount: 257), !bytes.isEmpty {
            for event in try decoder.append(bytes) {
                if event.type == "update" { updates += 1 }
                if event.type == "completed" {
                    text = event.data.result?.readingText ?? ""
                }
            }
        }
        try decoder.finish(exitStatus: 0)
        let saved = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let file = try JSONDecoder().decode(TranscriptSnapshot.self, from: saved)
        guard updates >= 2, text == file.readingText, text.contains("fellow Americans"),
              text.hasSuffix("for your country.") else {
            throw ClientError("The stream and saved transcript disagree or are incomplete.")
        }
        print("Swift decoded \(updates) updates. \(text)")
    }
}
