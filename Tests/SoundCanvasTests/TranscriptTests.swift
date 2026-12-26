import XCTest
@testable import SoundCanvas

final class TranscriptTests: XCTestCase {
    private func stable(_ transcript: inout Transcript, _ result: Hypothesis, final: Bool) -> String {
        transcript.accept(result, final: final)
        var captions = transcript.captions
        captions.draft = ""
        return captions.visible
    }

    func testAlternatingLanguagesDoNotReplaceConfirmedText() {
        var transcript = Transcript()
        let english = Hypothesis(text: "Hello, how are you?", language: "en")
        let chinese = Hypothesis(text: "你好，你怎么样？", language: "zh")
        XCTAssertEqual(stable(&transcript, english, final: false), "")
        XCTAssertEqual(transcript.language, "en")
        XCTAssertEqual(stable(&transcript, chinese, final: false), "")
        XCTAssertEqual(stable(&transcript, english, final: false), "")
        XCTAssertEqual(stable(&transcript, english, final: false), english.text)
        XCTAssertEqual(stable(&transcript, chinese, final: false), english.text)
        XCTAssertEqual(stable(&transcript, english, final: true), english.text)
        XCTAssertEqual(transcript.language, "auto")
        XCTAssertEqual(stable(&transcript, chinese, final: true), english.text + "\n" + chinese.text)
    }

    func testOnlyAgreedPrefixIsPublished() {
        var transcript = Transcript()
        XCTAssertEqual(stable(&transcript, Hypothesis(text: "今天下午", language: "zh"), final: false), "")
        XCTAssertEqual(stable(&transcript, Hypothesis(text: "今天上午", language: "zh"), final: false), "今天")
        XCTAssertEqual(stable(&transcript, Hypothesis(text: "今天上午去散步", language: "zh"), final: false), "今天上午")
        XCTAssertEqual(stable(&transcript, Hypothesis(text: "今天上午去散步。", language: "zh"), final: true), "今天上午去散步。")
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
extension TranscriptTests {
    func testOnlyCompletedSpeechCanBeSaved() {
        var transcript = Transcript()
        let draft = Hypothesis(text: "Hello", language: "en")
        transcript.accept(draft, final: false)
        XCTAssertEqual(transcript.captions.draft, "Hello")
        XCTAssertNil(transcript.captions.manuscript)
        transcript.accept(Hypothesis(text: "你好", language: "zh"), final: false)
        XCTAssertEqual(transcript.captions.visible, "Hello")
        transcript.accept(draft, final: true)
        XCTAssertEqual(transcript.captions.manuscript, "Hello")
        transcript.accept(Hypothesis(text: "今天", language: "zh"), final: false)
        XCTAssertNil(transcript.captions.manuscript)
        XCTAssertEqual(transcript.captions.paragraphs, ["Hello"])
        transcript.accept(Hypothesis(text: "，。", language: "zh"), final: true)
        XCTAssertTrue(transcript.missing)
    }

    func testReviewAndResume() {
        var reading = ReadingPosition()
        reading.scrollBegan()
        reading.moved(toBottom: false)
        reading.scrollEnded(atBottom: false)
        reading.moved(toBottom: false)
        XCTAssertFalse(reading.following)
        reading.scrollBegan()
        reading.moved(toBottom: true)
        XCTAssertTrue(reading.following, "Follow even when a new line arrives before the gesture ends")
        reading.scrollEnded(atBottom: true)
        XCTAssertTrue(reading.following)
    }

    func testPunctuationCannotCoverMissingSpeech() {
        var coverage = VoiceCoverage()
        XCTAssertFalse(coverage.complete)
        coverage.expect(0..<16000)
        coverage.expect(64000..<80000)
        coverage.mark("Hello", start: 0, end: 1)
        coverage.mark(", , ,", start: 4, end: 5)
        XCTAssertFalse(coverage.complete)
        coverage.mark("散步", start: 4, end: 5)
        XCTAssertTrue(coverage.complete)
    }

    func testQuietWarningResetsWithSound() {
        var meter = InputMeter()
        XCTAssertFalse(meter.observe(peak: 0, frames: 159999))
        XCTAssertTrue(meter.observe(peak: 0, frames: 1))
        XCTAssertFalse(meter.observe(peak: 0.05, frames: 1))
    }
}
