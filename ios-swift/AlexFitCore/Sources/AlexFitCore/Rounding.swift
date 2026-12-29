/// Rundet wie `Math.round` in JavaScript: 0,5 immer nach oben, auch bei negativen Zahlen.
func roundHalfUp(_ value: Double) -> Double {
    let floor = value.rounded(.down)
    return value - floor >= 0.5 ? floor + 1 : floor
}

func round(_ value: Double, digits: Int) -> Double {
    var factor = 1.0
    for _ in 0..<digits { factor *= 10 }
    return roundHalfUp(value * factor) / factor
}
