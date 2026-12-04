import Synchronization

/// A deterministic generator seeded with a number or a string: ISAAC, ported from Effect's
/// `Random.withSeed`, so a seed draws the same numbers as it does upstream.
///
/// It is not cryptographically secure in this use; it exists for reproducible programs and
/// tests.
public final class SeededRandom: Random {
    private let state: Mutex<Isaac>

    /// A generator seeded with the low 32 bits of `seed`, as Effect seeds with a number.
    public init(seed: UInt64) {
        state = Mutex(Isaac(seed: [UInt32(truncatingIfNeeded: seed)]))
    }

    /// A generator seeded with the UTF-8 bytes of `seed`, read as little-endian 32-bit words.
    public init(seed: String) {
        let bytes = Array(seed.utf8)
        let words = stride(from: 0, to: bytes.count, by: 4).map { start in
            bytes[start..<min(start + 4, bytes.count)].enumerated().reduce(UInt32(0)) {
                $0 | UInt32($1.element) << (8 * $1.offset)
            }
        }
        state = Mutex(Isaac(seed: words))
    }

    /// A random safe integer, uniformly distributed in `-(2^53 - 1)...(2^53 - 1)`, as Effect's.
    public func nextInt() -> Int {
        Self.safeInteger(from: nextDouble())
    }

    /// A random number in `0..<1` built from 53 random bits.
    public func nextDouble() -> Double {
        state.withLock { isaac in
            let high = isaac.nextWord() & 0x1F_FFFF
            let low = isaac.nextWord()
            return (Double(high) * 4_294_967_296 + Double(low)) / 9_007_199_254_740_992
        }
    }

    /// Maps a draw in `0..<1` onto the safe integers, as Effect's `nextIntUnsafe`.
    static func safeInteger(from draw: Double) -> Int {
        let maxSafe = 9_007_199_254_740_991
        return Int((draw * Double(2 * maxSafe + 1)).rounded(.down)) - maxSafe
    }
}

/// The state of the ISAAC generator, mirroring upstream's arithmetic on 32-bit words.
private struct Isaac {
    private var memory = [UInt32](repeating: 0, count: 256)
    private var results = [UInt32](repeating: 0, count: 256)
    private var accumulator: UInt32 = 0
    private var lastResult: UInt32 = 0
    private var counter: UInt32 = 0
    private var generation = 0

    init(seed: [UInt32]) {
        for (index, word) in seed.enumerated() { results[index & 0xFF] &+= word }
        var mixer = [UInt32](repeating: 0x9E37_79B9, count: 8)
        for _ in 0..<4 { Isaac.mix(&mixer) }
        for pass in 0..<2 {
            let source = pass == 0 ? results : memory
            for base in stride(from: 0, to: 256, by: 8) {
                for offset in 0..<8 { mixer[offset] &+= source[base + offset] }
                Isaac.mix(&mixer)
                for offset in 0..<8 { memory[base + offset] = mixer[offset] }
            }
        }
        refill()
        generation = 256
    }

    mutating func nextWord() -> UInt32 {
        if generation == 0 {
            refill()
            generation = 255
        } else {
            generation -= 1
        }
        return results[generation]
    }

    private static func mix(_ m: inout [UInt32]) {
        let shifts: [(left: Bool, amount: UInt32)] = [
            (true, 11), (false, 2), (true, 8), (false, 16),
            (true, 10), (false, 4), (true, 8), (false, 9),
        ]
        for (index, shift) in shifts.enumerated() {
            let next = m[(index + 1) % 8]
            m[index] ^= shift.left ? next << shift.amount : next >> shift.amount
            m[(index + 3) % 8] &+= m[index]
            m[(index + 1) % 8] &+= m[(index + 2) % 8]
        }
    }

    private mutating func refill() {
        counter &+= 1
        lastResult &+= counter
        for index in 0..<256 {
            switch index & 3 {
            case 0: accumulator ^= accumulator << 13
            case 1: accumulator ^= accumulator >> 6
            case 2: accumulator ^= accumulator << 2
            default: accumulator ^= accumulator >> 16
            }
            accumulator = memory[(index + 128) & 0xFF] &+ accumulator
            let x = memory[index]
            memory[index] = memory[Int((x >> 2) & 0xFF)] &+ (accumulator &+ lastResult)
            let y = memory[index]
            results[index] = memory[Int((y >> 10) & 0xFF)] &+ x
            lastResult = results[index]
        }
    }
}
