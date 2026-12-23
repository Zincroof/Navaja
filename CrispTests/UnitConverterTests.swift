import XCTest

final class UnitConverterTests: XCTestCase {
    private func result(_ text: String) -> String? { AutoCalculatorService.evaluate(text)?.formatted }

    func testConverts() {
        for (text, expected) in [
            ("5 miles in km", "8.04672 km"), ("5miles to km", "8.04672 km"), ("convert 5 mi to km", "8.04672 km"), ("5 km -> mi", "3.10686 mi"),
            ("12 in in cm", "30.48 cm"), ("12 in to cm", "30.48 cm"), ("30.48 cm in in", "12 in"), ("1,000 m to km", "1 km"),
            ("100 C to F", "212 °F"), ("-40 °f in °c", "-40 °C"), ("20 degrees celsius to fahrenheit", "68 °F"), ("0 K to C", "-273.15 °C"),
            ("5'10\" to cm", "177.8 cm"), ("5’10 in cm", "177.8 cm"), ("5 ft 10 in to cm", "177.8 cm"), ("1 h 30 min in min", "90 min"),
            ("1/2 cup to ml", "118.294 mL"), ("1 1/2 cups in tbsp", "24 tbsp"), ("8 oz to ml", "236.588 mL"), ("8 oz to g", "226.796 g"),
            ("(2 + 3) * 2 kg to lbs", "22.0462 lb"), ("1000 square feet to m2", "92.903 m²"), ("100 sq. ft in m²", "9.2903 m²"),
            ("60 miles per hour to km/h", "96.5606 km/h"), ("30 mpg to l/100km", "7.84049 L/100 km"), ("7.84049 L/100km in mpg", "30 mpg"),
            ("100 Mb to MB", "12.5 MB"), ("1 GiB in MB", "1,073.74 MB"), ("100 mbps in MB/s", "12.5 MB/s"), ("1 year in days", "365 days"),
            ("how many feet in a mile", "5,280 ft"), ("how many cm in 5 feet?", "152.4 cm"), ("1 mile in inches", "63,360 in")
        ] { XCTAssertEqual(result(text), expected, text) }
    }

    func testPicksTheUsualUnit() {
        XCTAssertEqual(result("70 f"), "21.1111 °C")
        XCTAssertEqual(result("10 kg"), "22.0462 lb")
        XCTAssertEqual(result("5'10"), "1.778 m")
        XCTAssertNil(result("10 min"))
    }

    func testDetail() {
        XCTAssertEqual(UnitConverter.convert("180 cm to ft")?.detail, "180 cm = 5.90551 ft (5 ft 10.9 in)")
        XCTAssertEqual(UnitConverter.convert("5'10 to cm")?.detail, "5 ft 10 in = 177.8 cm")
        XCTAssertEqual(UnitConverter.feetAndInches(5.9999), nil)
        XCTAssertEqual(UnitConverter.convert("8 oz to ml")?.detail, "8 US fl oz = 236.588 mL")
    }

    func testLeavesOtherTextAlone() {
        for text in ["5 km to kg", "miles", "hello in km", "5 to 6", "$5 m", "-500 c to f", "0 mpg to l/100km", "in in in", "'", "\"", "5 bananas to km",
                     "clipboard", "how many", "how many km", String(repeating: "5 km ", count: 40)] { XCTAssertNil(result(text), text) }
        // Math stays math.
        XCTAssertEqual(AutoCalculatorService.evaluate("2 + 3")?.kind, .expression)
    }

    func testEveryUnitGoesThereAndBack() {
        for unit in UnitConverter.all {
            XCTAssertEqual(unit.fromBase(unit.toBase(3)), 3, accuracy: 1e-9, unit.symbol)
            XCTAssertEqual(UnitConverter.unit(unit.symbol), unit, unit.symbol)
        }
    }

    /// Against Apple's own numbers, which are rounded in places.
    func testAgreesWithFoundation() {
        func check(_ from: String, _ to: String, _ apple: Double) {
            let mine = UnitConverter.convert("7 \(from) to \(to)")?.value ?? .nan
            XCTAssertEqual(mine / apple, 1, accuracy: 0.0005, "\(from) to \(to)")
        }
        func one<U: Dimension>(_ from: U, _ to: U) -> Double { Measurement(value: 7, unit: from).converted(to: to).value }
        for (name, unit) in [("mi", UnitLength.miles), ("yd", .yards), ("ft", .feet), ("in", .inches), ("nmi", .nauticalMiles), ("mm", .millimeters), ("ly", .lightyears)] { check(name, "m", one(unit, .meters)) }
        for (name, unit) in [("lb", UnitMass.pounds), ("oz", .ounces), ("stone", .stones), ("ton", .shortTons), ("tonne", .metricTons)] { check(name, "kg", one(unit, .kilograms)) }
        for (name, unit) in [("gal", UnitVolume.gallons), ("qt", .quarts), ("pt", .pints), ("fl oz", .fluidOunces), ("tbsp", .tablespoons), ("tsp", .teaspoons), ("uk gal", .imperialGallons), ("uk pint", .imperialPints), ("cubic feet", .cubicFeet), ("cu in", .cubicInches)] { check(name, "l", one(unit, .liters)) }
        for (name, unit) in [("sq ft", UnitArea.squareFeet), ("sq in", .squareInches), ("sq yd", .squareYards), ("sq mi", .squareMiles), ("acres", .acres), ("ha", .hectares)] { check(name, "m2", one(unit, .squareMeters)) }
        for (name, unit) in [("mph", UnitSpeed.milesPerHour), ("km/h", .kilometersPerHour), ("knots", .knots)] { check(name, "m/s", one(unit, .metersPerSecond)) }
        for (name, unit) in [("psi", UnitPressure.poundsForcePerSquareInch), ("bar", .bars), ("mmhg", .millimetersOfMercury)] { check(name, "kpa", one(unit, .kilopascals)) }
        for (name, unit) in [("kcal", UnitEnergy.kilocalories), ("kwh", .kilowattHours)] { check(name, "kj", one(unit, .kilojoules)) }
        for (name, unit) in [("GiB", UnitInformationStorage.gibibytes), ("TB", .terabytes), ("Mb", .megabits)] { check(name, "bytes", one(unit, .bytes)) }
        check("f", "c", one(UnitTemperature.fahrenheit, .celsius))
        check("hp", "w", one(UnitPower.horsepower, .watts))
        check("mpg", "l/100km", one(UnitFuelEfficiency.milesPerGallon, .litersPer100Kilometers))
    }
}
