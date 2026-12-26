import XCTest
@testable import SoundCanvas

final class TranscriptTests: XCTestCase {
    func testAlternatingLanguagesDoNotReplaceConfirmedText() {
        var transcript = Transcript()
        let english = Hypothesis(text: "Hello, how are you?", language: "en")
        let chinese = Hypothesis(text: "你好，你怎么样？", language: "zh")
        XCTAssertEqual(transcript.accept(english, final: false), "")
        XCTAssertEqual(transcript.language, "en")
        XCTAssertEqual(transcript.accept(chinese, final: false), "")
        XCTAssertEqual(transcript.accept(english, final: false), "")
        XCTAssertEqual(transcript.accept(english, final: false), english.text)
        XCTAssertEqual(transcript.accept(chinese, final: false), english.text)
        XCTAssertEqual(transcript.accept(english, final: true), english.text)
        XCTAssertEqual(transcript.language, "auto")
        XCTAssertEqual(transcript.accept(chinese, final: true), english.text + "\n" + chinese.text)
    }

    func testOnlyAgreedPrefixIsPublished() {
        var transcript = Transcript()
        XCTAssertEqual(transcript.accept(Hypothesis(text: "今天下午", language: "zh"), final: false), "")
        XCTAssertEqual(transcript.accept(Hypothesis(text: "今天上午", language: "zh"), final: false), "今天")
        XCTAssertEqual(transcript.accept(Hypothesis(text: "今天上午去散步", language: "zh"), final: false), "今天上午")
        XCTAssertEqual(transcript.accept(Hypothesis(text: "今天上午去散步。", language: "zh"), final: true), "今天上午去散步。")
    }

    func testQuietRoomDoesNotProduceSpeechWindows() throws {
        let windows = try SpeechWindows()
        for i in 0..<100 {
            let samples = (0..<997).map { Float(sin(Double($0 + i * 997) * 0.127)) * 0.0004 }
            XCTAssertTrue(try windows.append(samples).isEmpty)
        }
        XCTAssertNil(windows.flush())
    }
}
