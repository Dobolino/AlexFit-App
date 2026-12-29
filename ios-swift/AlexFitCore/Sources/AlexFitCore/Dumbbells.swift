/// Die vorhandenen Hantelstufen in Kilogramm, aufsteigend und ohne Doppelte.
public struct DumbbellSteps: Hashable, Sendable {
    public static let standard = DumbbellSteps([2.5, 3.5, 4.5, 5.5, 6.5, 8, 9, 10, 11.5, 13.5, 16, 18, 20.5, 22.5, 24])
    public let weights: [Double]

    public init(_ weights: [Double]) {
        self.weights = Set(weights.filter { $0.isFinite && $0 > 0 && $0 <= 100 }).sorted()
    }

    public func next(after weight: Double) -> Double? { weights.first { $0 > weight } }
    public func previous(before weight: Double) -> Double? { weights.last { $0 < weight } }

    /// Auswahl für einen Satz. Ein bisheriges Gewicht ausserhalb der Stufen bleibt wählbar.
    public func choices(including current: Double?) -> [Double] {
        guard let current, current > 0, !weights.contains(current) else { return weights }
        return (weights + [current]).sorted()
    }
}
