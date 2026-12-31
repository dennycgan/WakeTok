/// Order, position, rounds and repeat rules of Listen mode. Pure logic.
struct ListenPlaylist {
  struct Entry: Equatable {
    let assetId: String
    let round: Int
    let position: Int
  }

  /// Actual order of the current round.
  private(set) var roundIds: [String]
  private(set) var repeatOne: Bool

  private var round = 0
  private var position = 0
  private let order: ListenOrderDto
  private var generator: any RandomNumberGenerator
  /// Kept once decided: the first video of the next round may already be
  /// queued, so stepping back and forward again must not reshuffle.
  private var nextRoundIds: [String]?

  /// [firstRoundIds] must not be empty.
  init(
    firstRoundIds: [String],
    order: ListenOrderDto,
    repeatOne: Bool,
    generator: any RandomNumberGenerator = SystemRandomNumberGenerator()
  ) {
    roundIds = firstRoundIds
    self.order = order
    self.repeatOne = repeatOne
    self.generator = generator
  }

  var current: Entry {
    Entry(assetId: roundIds[position], round: round, position: position)
  }

  /// Mutating because looking past the last video decides the next round.
  mutating func peekAfterNaturalEnd() -> Entry {
    if repeatOne { return current }
    if position + 1 < roundIds.count {
      return Entry(
        assetId: roundIds[position + 1],
        round: round,
        position: position + 1
      )
    }
    return Entry(assetId: decideNextRound()[0], round: round + 1, position: 0)
  }

  mutating func advanceNaturally() {
    if !repeatOne { moveForward() }
  }

  mutating func stepNext() {
    if repeatOne, roundIds.count == 1 { return }
    moveForward()
  }

  /// The first video of a round stays current; the previous round is not
  /// reopened.
  mutating func stepPrevious() {
    if position > 0 { position -= 1 }
  }

  mutating func setRepeatOne(_ value: Bool) {
    repeatOne = value
  }

  /// Cap 40: move to [assetId] in this round. False when it is not here.
  @discardableResult
  mutating func jumpToInCurrentRound(_ assetId: String) -> Bool {
    guard let index = roundIds.firstIndex(of: assetId) else { return false }
    position = index
    return true
  }

  private mutating func moveForward() {
    if position + 1 < roundIds.count {
      position += 1
      return
    }
    roundIds = decideNextRound()
    nextRoundIds = nil
    round += 1
    position = 0
  }

  private mutating func decideNextRound() -> [String] {
    if let nextRoundIds { return nextRoundIds }
    var ids = roundIds
    if order == .shuffle, ids.count > 1 {
      let last = ids[ids.count - 1]
      ids.shuffle(using: &generator)
      // One swap keeps every allowed order equally likely, without retries.
      if ids[0] == last {
        ids.swapAt(0, Int.random(in: 1..<ids.count, using: &generator))
      }
    }
    nextRoundIds = ids
    return ids
  }
}
