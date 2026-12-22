//
//  WeightFormatTests.swift
//  AdaptiveRIRTests
//
//  Weights are shown with only the decimals they need, and a 1.25 kg plate
//  is never shown as 1.2.
//

import Foundation
import Testing
@testable import AdaptiveRIR

struct WeightFormatTests {

    @Test func wholeAndHalfWeightsKeepTheirUsualShape() {
        #expect(WeightFormat.string(100) == "100")
        #expect(WeightFormat.string(0) == "0")
        #expect(WeightFormat.string(62.5) == "62.5")
        #expect(WeightFormat.string(2.5) == "2.5")
    }

    @Test func aQuarterIsNotRoundedAway() {
        #expect(WeightFormat.string(1.25) == "1.25")
        #expect(WeightFormat.string(150.75) == "150.75")
        #expect(WeightFormat.string(0.25) == "0.25")
    }

    @Test func computedMaxesStillShowOneDecimal() {
        #expect(WeightFormat.string(147.8374) == "147.8")
        #expect(WeightFormat.string(105.0225) == "105.0")
    }

    @Test func theOneAndAQuarterKiloPlateReadsCorrectly() {
        // 82.5 kg on a 20 kg bar: 31.25 a side = 20 + 10 + 1.25.
        let sides = Plates.perSide(total: 82.5, bar: 20, plates: Plates.available(for: .kg))!
        #expect(sides == [20, 10, 1.25])
        #expect(Plates.text(sides) == "20 · 10 · 1.25")
    }
}
