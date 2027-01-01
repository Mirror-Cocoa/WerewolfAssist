import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class DiscussionMemoTests: XCTestCase {
    /// 狩人日記の既存表示規則と定型句のスナップショットを維持する。
    func testCommonPreviewAndTemplateHistory() {
        let report = GuardReport(from: UUID(), nightDay: 1, claim: nil,
                                 note: " 👨‍👩‍👧‍👦怪しいかな ", chips: ["正しそう"])
        XCTAssertEqual(report.memoPreview, "👨‍👩‍👧‍👦怪しい…")
        XCTAssertEqual(report.memoPreview, report.memo.preview)
        let memo = DiscussionMemo(note: "", chips: ["怪しい"])
        let updated = DiscussionMemoTemplates.normalized("正しそう\n 正しそう\n要確認")
        XCTAssertEqual(updated, ["正しそう", "要確認"])
        XCTAssertEqual(DiscussionMemoTemplates.historical(memo.chips, templates: updated), ["怪しい"])
        XCTAssertEqual(memo.preview, "怪しい")
        XCTAssertEqual(DiscussionMemoTemplates.storageKey, "hunterDiary.noteTemplates")
    }

    /// 占い・霊能の報告者、対象、日、個人のメモを互いに区別する。
    func testIndependentResultAndParticipantKeys() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map(\.id)
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .spirit))
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .fortune))
        XCTAssertTrue(session.advanceDay(hanged: ids[2], killed: []))
        XCTAssertTrue(session.recordFortune(from: ids[0], to: ids[2], result: .white))
        XCTAssertTrue(session.recordFortune(from: ids[1], to: ids[2], result: .black))
        XCTAssertTrue(session.recordSpirit(from: ids[0], result: .white))

        let keys: [DiscussionMemoKey] = [
            .participant(playerID: ids[2], day: 2),
            .participant(playerID: ids[2], day: 1),
            .participant(playerID: ids[3], day: 2),
            .result(kind: .fortune, reporterID: ids[0], targetID: ids[2], day: 2),
            .result(kind: .spirit, reporterID: ids[0], targetID: ids[2], day: 2),
            .result(kind: .fortune, reporterID: ids[1], targetID: ids[2], day: 2)
        ]
        for (i, key) in keys.enumerated() {
            XCTAssertTrue(session.recordMemo(DiscussionMemo(note: "\(i)", chips: ["怪しい"]), for: key))
        }
        XCTAssertTrue(session.selectDay(1))
        for (i, key) in keys.enumerated() {
            XCTAssertEqual(session.memo(for: key)?.note, "\(i)")
        }
        XCTAssertTrue(session.recordMemo(DiscussionMemo(note: "訂正", chips: []), for: keys[0]))
        XCTAssertEqual(session.memo(for: keys[0])?.note, "訂正")
        XCTAssertTrue(session.recordMemo(nil, for: keys[3]))
        XCTAssertNil(session.memo(for: keys[3]))
        XCTAssertEqual(session.memo(for: keys[4])?.note, "4")
        XCTAssertEqual(session.state.fortuneResults.count, 2)
        XCTAssertEqual(session.state.spiritResults.count, 1)
    }

    /// 結果訂正やCO撤回を通じてもメモは別人へ移らず、誤登録削除時のみ対象のメモを消す。
    func testResultCorrectionWithdrawalAndClaimDeletion() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map(\.id)
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .fortune))
        XCTAssertTrue(session.recordFortune(from: ids[0], to: ids[2], result: .white))
        XCTAssertTrue(session.recordFortune(from: ids[1], to: ids[2], result: .white))
        let first = DiscussionMemoKey.result(kind: .fortune, reporterID: ids[0], targetID: ids[2], day: 1)
        let other = DiscussionMemoKey.result(kind: .fortune, reporterID: ids[1], targetID: ids[2], day: 1)
        let changed = DiscussionMemoKey.result(kind: .fortune, reporterID: ids[0], targetID: ids[3], day: 1)
        let personal = DiscussionMemoKey.participant(playerID: ids[0], day: 1)
        let memo = DiscussionMemo(note: "発言と投票が不一致", chips: ["矛盾"])
        for key in [first, other, personal] { XCTAssertTrue(session.recordMemo(memo, for: key)) }

        XCTAssertTrue(session.recordFortune(from: ids[0], to: ids[2], result: .black))
        XCTAssertEqual(session.memo(for: first), memo)
        XCTAssertTrue(session.recordFortune(from: ids[0], to: ids[3], result: .white))
        XCTAssertNil(session.memo(for: changed))
        XCTAssertEqual(session.memo(for: first), memo)
        XCTAssertTrue(session.recordMemo(memo, for: changed))
        XCTAssertTrue(session.withdrawCO(playerID: ids[0], role: .fortune))
        XCTAssertEqual(session.memo(for: changed), memo)
        XCTAssertTrue(session.recordMemo(DiscussionMemo(note: "撤回後の発言", chips: []), for: changed))
        XCTAssertTrue(session.deleteCO(playerID: ids[0], role: .fortune))
        XCTAssertNil(session.memo(for: first))
        XCTAssertNil(session.memo(for: changed))
        XCTAssertEqual(session.memo(for: other), memo)
        XCTAssertEqual(session.memo(for: personal), memo)
    }

    /// 実在しない対象・未記録の結果・未来日・文字数超過の保存は拒否する。
    func testInvalidMemoDoesNotReplaceExistingRecord() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map(\.id)
        let key = DiscussionMemoKey.participant(playerID: ids[1], day: 1)
        let memo = DiscussionMemo(note: "", chips: ["発言が怪しい"])
        XCTAssertTrue(session.recordMemo(memo, for: key))
        XCTAssertFalse(session.recordMemo(memo, for: .participant(playerID: UUID(), day: 1)))
        XCTAssertFalse(session.recordMemo(memo, for: .participant(playerID: ids[1], day: 2)))
        XCTAssertFalse(session.recordMemo(memo, for: .participant(playerID: ids[1], day: 0)))
        XCTAssertFalse(session.recordMemo(memo, for: .result(kind: .fortune, reporterID: ids[0],
                                                            targetID: ids[1], day: 1)))
        XCTAssertFalse(session.recordMemo(DiscussionMemo(note: String(repeating: "あ", count: 501), chips: []), for: key))
        XCTAssertEqual(session.memo(for: key), memo)
        XCTAssertTrue(session.recordMemo(DiscussionMemo(note: "", chips: []), for: key))
        XCTAssertNil(session.state.discussionMemos)
    }

    /// 旧GameStateをデコードでき、追加したメモの文言・キーも保存形式で保持する。
    func testGameStateCodingAndNextSessionIsolation() throws {
        let registry = try TestFixtures.registry()
        let ids = registry.players.map(\.id)
        let session = try XCTUnwrap(GameSession(registry: registry, seatIDs: ids, seatCount: ids.count))
        let oldBytes = try JSONEncoder().encode(session.state)
        let oldState = try JSONDecoder().decode(GameState.self, from: oldBytes)
        XCTAssertNil(oldState.discussionMemos)
        let key = DiscussionMemoKey.participant(playerID: ids[1], day: 1)
        let memo = DiscussionMemo(note: "正しそう", chips: ["村寄り"])
        XCTAssertTrue(session.recordMemo(memo, for: key))
        let data = try JSONEncoder().encode(session.state)
        let decoded = try JSONDecoder().decode(GameState.self, from: data)
        XCTAssertEqual(decoded.discussionMemos?.memo(for: key), memo)
        let next = try XCTUnwrap(GameSession(registry: registry, seatIDs: ids, seatCount: ids.count))
        XCTAssertNil(next.memo(for: key))
    }
}
