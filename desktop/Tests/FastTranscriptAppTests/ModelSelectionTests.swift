import FastTranscriptClient
import Foundation
import XCTest
@testable import FastTranscriptApp

@MainActor
final class ModelSelectionTests: XCTestCase {
    private func catalog(_ json: String) throws -> ModelCatalog {
        try JSONDecoder().decode(ModelCatalog.self, from: Data(json.utf8))
    }

    func testCompatibilityAndFileCapabilities() throws {
        let legacy = try catalog(#"{"version":1,"effective_model":"onnx","models":[{"name":"onnx","advice":"CPU"}]}"#)
        XCTAssertEqual(legacy.active?.group, .managed)
        XCTAssertEqual(legacy.active?.label, "onnx")
        let files = try catalog(#"""
        {"version":1,"effective_model":"tinyasr-pt","models":[
          {"name":"tinyasr-pt","title":"TinyASR","language":"pt","availability":"download","download_mb":34,"advice":"CPU"},
          {"name":"whisper-base.en","batch_only":true,"availability":"installed","advice":"Metal"},
          {"name":"future","availability":"unavailable","advice":"Missing"}
        ]}
        """#)
        XCTAssertTrue(try XCTUnwrap(files.active).menuLabel.contains("34 MB"))
        XCTAssertTrue(files.models[1].menuLabel.contains("batch"))
        XCTAssertEqual(files.models.map(\.group), [.download, .installed, .unavailable])
    }

    private func idle(_ workspace: Workspace) async throws {
        for _ in 0..<1500 {
            if !workspace.busy { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Workspace stayed busy")
    }

    func testInstallFailureDoesNotChangeSelectionAndBatchReadsSavedSnapshot() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("fscript")
        let script = #"""
        #!/bin/sh
        set -eu
        cd "$FSCRIPT_APP_DATA_DIR"
        case "$1 $2" in
            "models install")
                if [ ! -e allow ]; then echo "checksum failed" >&2; exit 1; fi
                touch installed ;;
            "models set") test -e installed; touch selected ;;
            "models --json")
                model=onnx; state=download
                if [ -e selected ]; then model=whisper-base.en; state=installed; fi
                echo "{\"version\":1,\"effective_model\":\"$model\",\"models\":[{\"name\":\"whisper-base.en\",\"availability\":\"$state\",\"file_only\":true,\"batch_only\":true,\"advice\":\"Metal\"}]}" ;;
            "--model whisper-base.en")
                test "$3 $4" = "--json --output"
                test "$6 $7 $8 $9" = "--last 5 -- -example.wav"
                mkdir -p "$(dirname "$5")"
                echo '{"text":"Batch result"}' > "$5"
                echo "$5" ;;
            *) exit 2 ;;
        esac
        """#
        try script.write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        var env = CLIProcess.inheritedEnvironment()
        env["FSCRIPT_APP_DATA_DIR"] = root.path
        let workspace = Workspace(installation: CLIInstallation(executable: helper), controlEnvironment: env)
        workspace.models = try catalog(#"{"version":1,"effective_model":"onnx","models":[{"name":"whisper-base.en","availability":"download","file_only":true,"advice":"Metal"}]}"#)
        workspace.chooseModel("whisper-base.en")
        try await idle(workspace)
        XCTAssertEqual(workspace.error, "checksum failed")
        XCTAssertEqual(workspace.models?.effective_model, "onnx")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("selected").path))
        try Data().write(to: root.appendingPathComponent("allow"))
        workspace.chooseModel("whisper-base.en")
        try await idle(workspace)
        XCTAssertNil(workspace.error)
        XCTAssertEqual(workspace.models?.active?.group, .installed)
        workspace.rangeMode = .last
        workspace.rangeLast = "5"
        workspace.start("-example.wav")
        try await idle(workspace)
        XCTAssertNil(workspace.error)
        XCTAssertEqual(workspace.transcript, "Batch result")
        XCTAssertNotNil(workspace.completedURL)
    }

    func testLocalBloodEngines() async throws {
        var env = CLIProcess.inheritedEnvironment()
        guard let binary = env["FSCRIPT_BLOOD_TEST_CLI"], let clip = env["FSCRIPT_BLOOD_TEST_CLIP"],
              env["FSCRIPT_MODELS_HOME"] != nil else { throw XCTSkip("Requires local Blood helpers and weights") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        env["FSCRIPT_CONFIG_FILE"] = root.appendingPathComponent("model.json").path
        env["FSCRIPT_APP_DATA_DIR"] = root.path
        let executable = URL(fileURLWithPath: binary)
        let workspace = Workspace(installation: CLIInstallation(executable: executable), controlEnvironment: env)
        let data = try await CLIProcess().output(executable: executable, arguments: ["models", "--json"], environment: env)
        workspace.models = try JSONDecoder().decode(ModelCatalog.self, from: data)
        for name in ["tinyasr-en", "whisper-base.en"] {
            let choice = try XCTUnwrap(workspace.models?.models.first { $0.name == name })
            guard choice.group == .installed else { return XCTFail("Preinstall \(name) in FSCRIPT_MODELS_HOME") }
            workspace.chooseModel(name)
            try await idle(workspace)
            XCTAssertNil(workspace.error)
            XCTAssertEqual(workspace.models?.effective_model, name)
            workspace.start(clip)
            try await idle(workspace)
            XCTAssertNil(workspace.error)
            XCTAssertTrue(workspace.transcript.lowercased().contains("fellow americans"))
            let url = try XCTUnwrap(workspace.completedURL)
            let doc = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            XCTAssertEqual((doc["model"] as? [String: Any])?["name"] as? String, name)
            XCTAssertEqual(doc["text"] as? String, workspace.transcript)
        }
    }
}
