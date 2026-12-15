import Foundation

/// Calculator and unit converter for the Tools tab.
/// - Math: + − × ÷ ^ %, parentheses, sqrt, sin, cos, tan (degrees), ln, log, abs, round, pi, e.
///   Comma and dot both work as decimal separator.
/// - Units: "12 bar in psi", "100 km/h to m/s", "250 Nm in lbft", "20 °C in F".
enum Calculator {
    enum CalcError: Error { case invalid }

    struct Result {
        let value: Double
        let unit: String?
    }

    static func evaluate(_ input: String) -> Result? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let conversion = convertUnits(text) { return conversion }
        var parser = Parser(text)
        guard let value = try? parser.parse(), value.isFinite else { return nil }
        return Result(value: value, unit: nil)
    }

    static func format(_ result: Result) -> String {
        let formatter = NumberFormatter()
        let magnitude = abs(result.value)
        if magnitude >= 1e15 || (magnitude < 1e-6 && result.value != 0) {
            formatter.numberStyle = .scientific
            formatter.maximumSignificantDigits = 8   // (this also switches significant digits on)
        } else {
            formatter.numberStyle = .decimal
            // Unit conversions don't need more than four decimals
            formatter.maximumFractionDigits = result.unit == nil ? 8 : 4
        }
        let number = formatter.string(from: NSNumber(value: result.value)) ?? "\(result.value)"
        return result.unit.map { "\(number) \($0)" } ?? number
    }

    // MARK: Units

    private static let conversionPattern = try! NSRegularExpression(
        pattern: #"^(.+?)\s*([A-Za-zµ°/²³'"]+[A-Za-zµ°/²³0-9]*)\s+(?:in|to|nach|zu|->|→)\s+([A-Za-zµ°/²³'"]+[A-Za-zµ°/²³0-9]*)$"#,
        options: [.caseInsensitive])

    private static func convertUnits(_ text: String) -> Result? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = conversionPattern.firstMatch(in: text, range: range),
              let valueRange = Range(match.range(at: 1), in: text),
              let fromRange = Range(match.range(at: 2), in: text),
              let toRange = Range(match.range(at: 3), in: text),
              let from = unit(String(text[fromRange])), let to = unit(String(text[toRange])),
              sameDimension(from.unit, to.unit) else { return nil }
        var parser = Parser(String(text[valueRange]))
        guard let value = try? parser.parse() else { return nil }
        let converted = Measurement(value: value, unit: from.unit).converted(to: to.unit).value
        return Result(value: converted, unit: to.symbol)
    }

    /// Foundation's predefined units can be private subclasses, so compare the base units.
    private static func sameDimension(_ a: Dimension, _ b: Dimension) -> Bool {
        type(of: a).baseUnit().symbol == type(of: b).baseUnit().symbol
    }

    private struct NamedUnit { let unit: Dimension; let symbol: String }

    private static func unit(_ raw: String) -> NamedUnit? {
        let key = raw.replacingOccurrences(of: "°", with: "").replacingOccurrences(of: "²", with: "2")
            .replacingOccurrences(of: "³", with: "3")
        if let exact = units[key] { return NamedUnit(unit: exact.0, symbol: exact.1) }
        if let loose = units[key.lowercased()] { return NamedUnit(unit: loose.0, symbol: loose.1) }
        return nil
    }

    private static let units: [String: (Dimension, String)] = {
        var map: [String: (Dimension, String)] = [:]
        func add(_ unit: Dimension, _ symbol: String, _ keys: String...) {
            for key in keys { map[key] = (unit, symbol) }
        }
        // Length
        add(UnitLength.millimeters, "mm", "mm"); add(UnitLength.centimeters, "cm", "cm")
        add(UnitLength.meters, "m", "m"); add(UnitLength.kilometers, "km", "km")
        add(UnitLength.micrometers, "µm", "µm", "um"); add(UnitLength.inches, "in", "inch", "inches", "zoll", "\"")
        add(UnitLength.feet, "ft", "ft", "feet", "foot", "'"); add(UnitLength.yards, "yd", "yd")
        add(UnitLength.miles, "mi", "mi", "mile", "miles"); add(UnitLength.nauticalMiles, "nmi", "nmi", "sm")
        // Mass
        add(UnitMass.milligrams, "mg", "mg"); add(UnitMass.grams, "g", "g"); add(UnitMass.kilograms, "kg", "kg")
        add(UnitMass.metricTons, "t", "t"); add(UnitMass.pounds, "lb", "lb", "lbs"); add(UnitMass.ounces, "oz", "oz")
        // Time
        add(UnitDuration.milliseconds, "ms", "ms"); add(UnitDuration.seconds, "s", "s", "sec")
        add(UnitDuration.minutes, "min", "min"); add(UnitDuration.hours, "h", "h", "std")
        add(UnitDuration(symbol: "d", converter: UnitConverterLinear(coefficient: 86_400)), "d", "d", "day", "days", "tag", "tage")
        // Temperature
        add(UnitTemperature.celsius, "°C", "c", "C"); add(UnitTemperature.fahrenheit, "°F", "f", "F")
        add(UnitTemperature.kelvin, "K", "K")
        // Volume
        add(UnitVolume.milliliters, "ml", "ml"); add(UnitVolume.centiliters, "cl", "cl")
        add(UnitVolume.deciliters, "dl", "dl"); add(UnitVolume.liters, "l", "l", "L")
        add(UnitVolume.cubicMeters, "m³", "m3"); add(UnitVolume.cubicCentimeters, "cm³", "cm3", "ccm")
        add(UnitVolume.gallons, "gal", "gal"); add(UnitVolume.fluidOunces, "fl oz", "floz")
        // Area
        add(UnitArea.squareMillimeters, "mm²", "mm2"); add(UnitArea.squareCentimeters, "cm²", "cm2")
        add(UnitArea.squareMeters, "m²", "m2"); add(UnitArea.squareKilometers, "km²", "km2")
        add(UnitArea.hectares, "ha", "ha"); add(UnitArea.squareInches, "in²", "in2"); add(UnitArea.acres, "ac", "acre")
        // Speed
        add(UnitSpeed.metersPerSecond, "m/s", "m/s", "mps"); add(UnitSpeed.kilometersPerHour, "km/h", "km/h", "kmh")
        add(UnitSpeed.milesPerHour, "mph", "mph"); add(UnitSpeed.knots, "kn", "kn", "knots")
        // Pressure
        add(UnitPressure.newtonsPerMetersSquared, "Pa", "pa", "Pa"); add(UnitPressure.kilopascals, "kPa", "kpa")
        add(UnitPressure.megapascals, "MPa", "mpa", "MPa", "n/mm2"); add(UnitPressure.bars, "bar", "bar")
        add(UnitPressure.millibars, "mbar", "mbar", "hpa"); add(UnitPressure.poundsForcePerSquareInch, "psi", "psi")
        add(UnitPressure.gigapascals, "GPa", "gpa")
        add(UnitPressure(symbol: "atm", converter: UnitConverterLinear(coefficient: 101_325)), "atm", "atm")
        // Power
        add(UnitPower.watts, "W", "w", "W"); add(UnitPower.kilowatts, "kW", "kw"); add(UnitPower.megawatts, "MW", "MW")
        add(UnitPower.horsepower, "hp", "hp")
        add(UnitPower(symbol: "PS", converter: UnitConverterLinear(coefficient: 735.49875)), "PS", "ps", "PS")
        // Energy
        add(UnitEnergy.joules, "J", "j", "J"); add(UnitEnergy.kilojoules, "kJ", "kj"); add(UnitEnergy.kilowattHours, "kWh", "kwh")
        add(UnitEnergy(symbol: "Wh", converter: UnitConverterLinear(coefficient: 3600)), "Wh", "wh")
        add(UnitEnergy.calories, "cal", "cal"); add(UnitEnergy.kilocalories, "kcal", "kcal")
        // Force and torque (not in Foundation)
        add(UnitForce.newtons, "N", "n", "N"); add(UnitForce.kilonewtons, "kN", "kN")
        add(UnitForce.poundsForce, "lbf", "lbf")
        add(UnitTorque.newtonMeters, "Nm", "nm", "Nm"); add(UnitTorque.poundFeet, "lb·ft", "lbft", "ftlb")
        // Angle
        add(UnitAngle.degrees, "°", "deg", "grad"); add(UnitAngle.radians, "rad", "rad")
        // Data
        add(UnitInformationStorage.bytes, "B", "B", "byte", "bytes"); add(UnitInformationStorage.kilobytes, "kB", "kb", "kB")
        add(UnitInformationStorage.megabytes, "MB", "MB", "mb"); add(UnitInformationStorage.gigabytes, "GB", "GB", "gb")
        add(UnitInformationStorage.terabytes, "TB", "TB", "tb"); add(UnitInformationStorage.gibibytes, "GiB", "GiB", "gib")
        add(UnitInformationStorage.mebibytes, "MiB", "MiB", "mib"); add(UnitInformationStorage.bits, "bit", "bit")
        add(UnitInformationStorage.megabits, "Mbit", "Mbit", "mbit")
        return map
    }()
}

final class UnitForce: Dimension, @unchecked Sendable {
    static let newtons = UnitForce(symbol: "N", converter: UnitConverterLinear(coefficient: 1))
    static let kilonewtons = UnitForce(symbol: "kN", converter: UnitConverterLinear(coefficient: 1000))
    static let poundsForce = UnitForce(symbol: "lbf", converter: UnitConverterLinear(coefficient: 4.4482216152605))
    override class func baseUnit() -> Self { newtons as! Self }
}

final class UnitTorque: Dimension, @unchecked Sendable {
    static let newtonMeters = UnitTorque(symbol: "Nm", converter: UnitConverterLinear(coefficient: 1))
    static let poundFeet = UnitTorque(symbol: "lb·ft", converter: UnitConverterLinear(coefficient: 1.3558179483314))
    override class func baseUnit() -> Self { newtonMeters as! Self }
}

/// Recursive-descent parser for arithmetic expressions.
private struct Parser {
    private let chars: [Character]
    private var index = 0

    init(_ text: String) {
        chars = Array(text.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "·", with: "*")
            .replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ":", with: "/"))
    }

    mutating func parse() throws -> Double {
        let value = try expression()
        guard index == chars.count else { throw Calculator.CalcError.invalid }
        return value
    }

    private var current: Character? { index < chars.count ? chars[index] : nil }

    private mutating func expression() throws -> Double {
        var value = try term()
        while let c = current, c == "+" || c == "-" {
            index += 1
            let rhs = try term()
            value = c == "+" ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func term() throws -> Double {
        var value = try power()
        while let c = current, c == "*" || c == "/" {
            index += 1
            let rhs = try power()
            value = c == "*" ? value * rhs : value / rhs
        }
        return value
    }

    /// Sign binds weaker than powers: -2^2 = -4, like on paper.
    private mutating func power() throws -> Double {
        if current == "-" { index += 1; return -(try power()) }
        if current == "+" { index += 1; return try power() }
        let base = try postfix()
        if current == "^" {
            index += 1
            return pow(base, try power())   // right-associative, 2^-1 works
        }
        return base
    }

    private mutating func unary() throws -> Double {
        try power()
    }

    private mutating func postfix() throws -> Double {
        var value = try primary()
        while current == "%" { index += 1; value /= 100 }
        return value
    }

    private mutating func primary() throws -> Double {
        guard let c = current else { throw Calculator.CalcError.invalid }
        if c == "(" {
            index += 1
            let value = try expression()
            guard current == ")" else { throw Calculator.CalcError.invalid }
            index += 1
            return value
        }
        if c.isNumber || c == "." || c == "," {
            var text = ""
            while let d = current, d.isNumber || d == "." || d == "," {
                text.append(d == "," ? "." : d)
                index += 1
            }
            // "1e3"
            if current == "e" || current == "E", index + 1 < chars.count,
               chars[index + 1].isNumber || chars[index + 1] == "-" {
                text.append("e"); index += 1
                if current == "-" { text.append("-"); index += 1 }
                while let d = current, d.isNumber { text.append(d); index += 1 }
            }
            guard let value = Double(text) else { throw Calculator.CalcError.invalid }
            return value
        }
        if c.isLetter || c == "π" || c == "√" {
            var name = ""
            while let d = current, d.isLetter || d == "π" || d == "√" { name.append(d); index += 1 }
            switch name.lowercased() {
            case "pi", "π": return .pi
            case "e": return M_E
            default: break
            }
            let argument: Double
            if current == "(" {
                argument = try primary()
            } else {
                argument = try unary()
            }
            let radians = argument * .pi / 180
            switch name.lowercased() {
            case "sqrt", "wurzel", "√": return argument.squareRoot()
            case "sin": return sin(radians)
            case "cos": return cos(radians)
            case "tan": return tan(radians)
            case "asin": return asin(argument) * 180 / .pi
            case "acos": return acos(argument) * 180 / .pi
            case "atan": return atan(argument) * 180 / .pi
            case "ln": return Foundation.log(argument)
            case "log", "lg": return log10(argument)
            case "abs": return abs(argument)
            case "round": return argument.rounded()
            case "exp": return exp(argument)
            default: throw Calculator.CalcError.invalid
            }
        }
        throw Calculator.CalcError.invalid
    }
}
