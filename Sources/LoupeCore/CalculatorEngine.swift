import Foundation

public enum CalculatorEngine {
    private static let maxInputUTF8Bytes = 2_048
    private static let maxRecursionDepth = 32
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let trigZeroEpsilon = 1e-15

    public static func evaluate(_ query: String) -> String? {
        guard !query.isEmpty, query.utf8.count <= maxInputUTF8Bytes else { return nil }
        guard mightBeExpression(query) else { return nil }
        guard let tokens = tokenize(query), !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens)
        guard let value = parser.expression(depth: 0),
              parser.isAtEnd,
              parser.hasComputation,
              value.double.isFinite else { return nil }
        return format(value)
    }

    /// Fast pre-check to reject plain CJK/non-math application queries before folding/allocating.
    private static func mightBeExpression(_ query: String) -> Bool {
        for scalar in query.unicodeScalars {
            let v = scalar.value
            if (v >= 0x30 && v <= 0x39) // 0-9
                || (v >= 0x41 && v <= 0x5A) // A-Z
                || (v >= 0x61 && v <= 0x7A) // a-z
                || (v >= 0xFF10 && v <= 0xFF19) // full-width 0-9
                || (v >= 0xFF21 && v <= 0xFF3A) // full-width A-Z
                || (v >= 0xFF41 && v <= 0xFF5A) // full-width a-z
                || v == 0x2E || v == 0xFF0E // .
                || v == 0x28 || v == 0x5B || v == 0x7B // ( [ {
                || v == 0xFF08 || v == 0xFF3B || v == 0xFF5B // full-width ( [ {
                || v == 0x2B || v == 0x2D || v == 0x2212 || v == 0x2013 || v == 0x2014 // + - − – —
                || v == 0xFF0B || v == 0xFF0D // full-width + -
                || v == 0x03C0 || v == 0x221A // π √
            {
                return true
            }
        }
        return false
    }

    private static func format(_ value: Value) -> String {
        if let decimal = value.decimal {
            if decimal.isZero { return "0" }
            if let formatted = formatExactDecimal(decimal) {
                return formatted
            }
            let decimalDouble = NSDecimalNumber(decimal: decimal).doubleValue
            if decimalDouble.isFinite {
                if decimalDouble == 0 { return "0" }
                return String(format: "%.15g", locale: posixLocale, decimalDouble)
                    .replacingOccurrences(of: "E", with: "e")
            }
        }
        if value.double == 0 { return "0" }
        return String(format: "%.15g", locale: posixLocale, value.double)
            .replacingOccurrences(of: "E", with: "e")
    }

    private static func formatExactDecimal(_ decimal: Decimal) -> String? {
        guard !decimal.isNaN else { return nil }
        let magnitude = abs(NSDecimalNumber(decimal: decimal).doubleValue)
        guard magnitude.isFinite, magnitude >= 1e-4, magnitude < 1e15 else { return nil }

        var copy = decimal
        let raw = NSDecimalString(&copy, posixLocale)
        guard !raw.contains("e"), !raw.contains("E") else { return nil }

        var text = raw
        if text.contains(".") {
            while text.last == "0" { text.removeLast() }
            if text.last == "." { text.removeLast() }
        }
        if text == "-0" || text.isEmpty { return "0" }

        let significantDigits = text.filter { $0.isASCII && $0.isNumber }.drop(while: { $0 == "0" }).count
        guard significantDigits > 0, significantDigits <= 15 else { return nil }
        return text
    }

    private struct Value {
        let double: Double
        let decimal: Decimal?

        init(_ double: Double, decimal: Decimal? = nil) {
            self.double = double
            self.decimal = decimal
        }

        static func add(_ lhs: Value, _ rhs: Value) -> Value? {
            let d = lhs.double + rhs.double
            guard d.isFinite else { return nil }
            return Value(d, decimal: combineDecimal(lhs.decimal, rhs.decimal, NSDecimalAdd))
        }

        static func subtract(_ lhs: Value, _ rhs: Value) -> Value? {
            let d = lhs.double - rhs.double
            guard d.isFinite else { return nil }
            return Value(d, decimal: combineDecimal(lhs.decimal, rhs.decimal, NSDecimalSubtract))
        }

        static func multiply(_ lhs: Value, _ rhs: Value) -> Value? {
            let d = lhs.double * rhs.double
            guard d.isFinite else { return nil }
            return Value(d, decimal: combineDecimal(lhs.decimal, rhs.decimal, NSDecimalMultiply))
        }

        static func divide(_ lhs: Value, _ rhs: Value) -> Value? {
            guard rhs.double != 0 else { return nil }
            let d = lhs.double / rhs.double
            guard d.isFinite else { return nil }
            let dec: Decimal?
            if let a = lhs.decimal, let b = rhs.decimal, !b.isZero {
                dec = combineDecimal(a, b, NSDecimalDivide)
            } else {
                dec = nil
            }
            return Value(d, decimal: dec)
        }

        static func negate(_ value: Value) -> Value {
            Value(-value.double, decimal: value.decimal.map { -$0 })
        }

        private static func combineDecimal(
            _ lhs: Decimal?,
            _ rhs: Decimal?,
            _ operation: (UnsafeMutablePointer<Decimal>, UnsafePointer<Decimal>, UnsafePointer<Decimal>, NSDecimalNumber.RoundingMode) -> NSDecimalNumber.CalculationError
        ) -> Decimal? {
            guard var a = lhs, var b = rhs else { return nil }
            var result = Decimal()
            let error = operation(&result, &a, &b, .plain)
            guard error == .noError, !result.isNaN else { return nil }
            return result
        }
    }

    private enum BracketKind: Equatable {
        case paren
        case square
        case curly
    }

    private enum Constant: Equatable {
        case pi
        case e

        var value: Double {
            switch self {
            case .pi: Double.pi
            case .e: Foundation.exp(1.0)
            }
        }
    }

    private enum Function: Equatable {
        case sqrt, cbrt, abs
        case sin, cos, tan
        case ln, log10, log2, exp
        case floor, ceil, round
        case pow, max, min

        var arity: Int {
            switch self {
            case .pow, .max, .min: 2
            default: 1
            }
        }

        func applyUnary(_ x: Value) -> Value? {
            let v = x.double
            let result: Double
            var decimal: Decimal?
            switch self {
            case .sqrt:
                guard v >= 0 else { return nil }
                result = Foundation.sqrt(v)
            case .cbrt:
                result = Foundation.cbrt(v)
            case .abs:
                result = Swift.abs(v)
                decimal = x.decimal.map { $0 < 0 ? -$0 : $0 }
            case .sin:
                let raw = Foundation.sin(v)
                result = Swift.abs(raw) < CalculatorEngine.trigZeroEpsilon ? 0 : raw
            case .cos:
                let raw = Foundation.cos(v)
                result = Swift.abs(raw) < CalculatorEngine.trigZeroEpsilon ? 0 : raw
            case .tan:
                let c = Foundation.cos(v)
                guard Swift.abs(c) >= CalculatorEngine.trigZeroEpsilon else { return nil }
                let raw = Foundation.sin(v) / c
                result = Swift.abs(raw) < CalculatorEngine.trigZeroEpsilon ? 0 : raw
            case .ln:
                guard v > 0 else { return nil }
                result = Foundation.log(v)
            case .log10:
                guard v > 0 else { return nil }
                result = Foundation.log10(v)
            case .log2:
                guard v > 0 else { return nil }
                result = Foundation.log2(v)
            case .exp:
                result = Foundation.exp(v)
            case .floor:
                result = Foundation.floor(v)
            case .ceil:
                result = Foundation.ceil(v)
            case .round:
                result = Foundation.round(v)
            case .pow, .max, .min:
                return nil
            }
            return result.isFinite ? Value(result, decimal: decimal) : nil
        }

        func applyBinary(_ a: Value, _ b: Value) -> Value? {
            let result: Double
            var decimal: Decimal?
            switch self {
            case .pow:
                result = Foundation.pow(a.double, b.double)
            case .max:
                if a.double >= b.double {
                    result = a.double
                    decimal = a.decimal
                } else {
                    result = b.double
                    decimal = b.decimal
                }
            case .min:
                if a.double <= b.double {
                    result = a.double
                    decimal = a.decimal
                } else {
                    result = b.double
                    decimal = b.decimal
                }
            default:
                return nil
            }
            return result.isFinite ? Value(result, decimal: decimal) : nil
        }
    }

    private enum TokenKind: Equatable {
        case number(double: Double, decimal: Decimal?, isScientific: Bool)
        case plus
        case minus
        case multiply
        case divide
        case power
        case mod
        case percent
        case factorial
        case sqrtSymbol
        case comma
        case openBracket(BracketKind)
        case closeBracket(BracketKind)
        case constant(Constant)
        case function(Function)
    }

    private struct Token {
        let kind: TokenKind
        let hasLeadingWhitespace: Bool
    }

    private static func isASCIIDigit(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        return scalar.value >= 0x30 && scalar.value <= 0x39
    }

    private static func isASCIIHexDigit(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        let v = scalar.value
        return (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x46) || (v >= 0x61 && v <= 0x66)
    }

    private static func isASCIILetter(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        let v = scalar.value
        return (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
    }

    private static func tokenize(_ query: String) -> [Token]? {
        let characters = Array(query.folding(options: .widthInsensitive, locale: nil))
        var tokens: [Token] = []
        var index = 0

        while index < characters.count {
            var hasLeadingWhitespace = false
            while index < characters.count, characters[index].isWhitespace {
                hasLeadingWhitespace = true
                index += 1
            }
            guard index < characters.count else { break }

            let character = characters[index]
            switch character {
            case "+":
                tokens.append(Token(kind: .plus, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "-", "−", "–", "—":
                tokens.append(Token(kind: .minus, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "*":
                if index + 1 < characters.count, characters[index + 1] == "*" {
                    tokens.append(Token(kind: .power, hasLeadingWhitespace: hasLeadingWhitespace))
                    index += 2
                } else {
                    tokens.append(Token(kind: .multiply, hasLeadingWhitespace: hasLeadingWhitespace))
                    index += 1
                }
            case "×", "·", "•":
                tokens.append(Token(kind: .multiply, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "/", "÷":
                tokens.append(Token(kind: .divide, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "^":
                tokens.append(Token(kind: .power, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "%":
                tokens.append(Token(kind: .percent, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "!":
                tokens.append(Token(kind: .factorial, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "√":
                tokens.append(Token(kind: .sqrtSymbol, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case ",":
                tokens.append(Token(kind: .comma, hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "(":
                tokens.append(Token(kind: .openBracket(.paren), hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case ")":
                tokens.append(Token(kind: .closeBracket(.paren), hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "[":
                tokens.append(Token(kind: .openBracket(.square), hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "]":
                tokens.append(Token(kind: .closeBracket(.square), hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "{":
                tokens.append(Token(kind: .openBracket(.curly), hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "}":
                tokens.append(Token(kind: .closeBracket(.curly), hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            case "π":
                tokens.append(Token(kind: .constant(.pi), hasLeadingWhitespace: hasLeadingWhitespace))
                index += 1
            default:
                if isASCIIDigit(character) || character == "." {
                    let start = index
                    var digitCount = 0
                    var dotCount = 0
                    while index < characters.count {
                        let c = characters[index]
                        if isASCIIDigit(c) {
                            digitCount += 1
                            index += 1
                        } else if c == "." {
                            dotCount += 1
                            index += 1
                        } else {
                            break
                        }
                    }
                    guard digitCount > 0, dotCount <= 1 else { return nil }

                    // Reject hexadecimal literals such as 0x10 / 0XFF instead of treating 'x' as multiply.
                    if index - start == 1, characters[start] == "0",
                       index < characters.count, (characters[index] == "x" || characters[index] == "X"),
                       index + 1 < characters.count, isASCIIHexDigit(characters[index + 1]) {
                        return nil
                    }

                    // Parse scientific notation [eE][+-]?[0-9]+ when followed immediately by exponent digits.
                    var isScientific = false
                    if index < characters.count, (characters[index] == "e" || characters[index] == "E") {
                        var expCursor = index + 1
                        if expCursor < characters.count,
                           characters[expCursor] == "+" || characters[expCursor] == "-" {
                            expCursor += 1
                        }
                        if expCursor < characters.count, isASCIIDigit(characters[expCursor]) {
                            while expCursor < characters.count, isASCIIDigit(characters[expCursor]) {
                                expCursor += 1
                            }
                            index = expCursor
                            isScientific = true
                        }
                    }

                    let raw = String(characters[start..<index])
                    guard let doubleValue = Double(raw), doubleValue.isFinite else { return nil }
                    let decimalValue = Decimal(string: raw, locale: posixLocale)
                    tokens.append(Token(
                        kind: .number(double: doubleValue, decimal: decimalValue, isScientific: isScientific),
                        hasLeadingWhitespace: hasLeadingWhitespace
                    ))
                    continue
                }

                guard isASCIILetter(character) else { return nil }
                if (character == "x" || character == "X"),
                   !tokens.isEmpty,
                   index + 1 == characters.count || !isASCIILetter(characters[index + 1]) {
                    tokens.append(Token(kind: .multiply, hasLeadingWhitespace: hasLeadingWhitespace))
                    index += 1
                    continue
                }
                let start = index
                while index < characters.count,
                      isASCIILetter(characters[index]) || isASCIIDigit(characters[index]) {
                    index += 1
                }
                let identifier = String(characters[start..<index]).lowercased()
                guard let kind = identifierTokenKind(identifier) else { return nil }
                tokens.append(Token(kind: kind, hasLeadingWhitespace: hasLeadingWhitespace))
            }
        }

        return tokens
    }

    private static func identifierTokenKind(_ identifier: String) -> TokenKind? {
        switch identifier {
        case "mod": .mod
        case "pi": .constant(.pi)
        case "e": .constant(.e)
        case "sqrt": .function(.sqrt)
        case "cbrt": .function(.cbrt)
        case "abs": .function(.abs)
        case "sin": .function(.sin)
        case "cos": .function(.cos)
        case "tan": .function(.tan)
        case "ln": .function(.ln)
        case "log", "log10": .function(.log10)
        case "log2": .function(.log2)
        case "exp": .function(.exp)
        case "floor": .function(.floor)
        case "ceil": .function(.ceil)
        case "round": .function(.round)
        case "pow": .function(.pow)
        case "max": .function(.max)
        case "min": .function(.min)
        default: nil
        }
    }

    private static func factorial(_ value: Double) -> Double? {
        guard value >= 0, value <= 170, value.rounded(.towardZero) == value else { return nil }
        let n = Int(value)
        var result = 1.0
        if n > 1 {
            for factor in 2...n {
                result *= Double(factor)
            }
        }
        return result.isFinite ? result : nil
    }

    private struct Parser {
        private let tokens: [Token]
        private var index = 0
        private(set) var hasComputation = false

        var isAtEnd: Bool { index == tokens.count }

        init(tokens: [Token]) {
            self.tokens = tokens
        }

        mutating func expression(depth: Int) -> Value? {
            guard depth < CalculatorEngine.maxRecursionDepth else { return nil }
            guard var result = product(depth: depth) else { return nil }
            while let kind = peekKind(), kind == .plus || kind == .minus {
                index += 1
                hasComputation = true
                guard let operand = product(depth: depth) else { return nil }
                guard let next = kind == .plus
                    ? Value.add(result, operand)
                    : Value.subtract(result, operand) else { return nil }
                result = next
            }
            return result
        }

        private mutating func product(depth: Int) -> Value? {
            guard var result = signedPower(depth: depth) else { return nil }
            while let kind = peekKind() {
                switch kind {
                case .multiply:
                    index += 1
                    hasComputation = true
                    guard let operand = signedPower(depth: depth),
                          let next = Value.multiply(result, operand) else { return nil }
                    result = next
                case .divide:
                    index += 1
                    hasComputation = true
                    guard let operand = signedPower(depth: depth),
                          let next = Value.divide(result, operand) else { return nil }
                    result = next
                case .mod, .percent:
                    // Disallow consecutive '%' such as "50%%2" from degrading into percent + modulo.
                    if kind == .percent, index > 0, tokens[index - 1].kind == .percent {
                        return nil
                    }
                    index += 1
                    hasComputation = true
                    guard let operand = signedPower(depth: depth), operand.double != 0 else { return nil }
                    let remainder = result.double.truncatingRemainder(dividingBy: operand.double)
                    guard remainder.isFinite else { return nil }
                    result = Value(remainder)
                default:
                    guard shouldImplicitMultiply() else { return result }
                    hasComputation = true
                    guard let operand = power(depth: depth),
                          let next = Value.multiply(result, operand) else { return nil }
                    result = next
                }
            }
            return result
        }

        private mutating func signedPower(depth: Int) -> Value? {
            guard depth < CalculatorEngine.maxRecursionDepth else { return nil }
            if let kind = peekKind(), kind == .plus || kind == .minus {
                index += 1
                hasComputation = true
                guard let value = signedPower(depth: depth + 1) else { return nil }
                return kind == .minus ? Value.negate(value) : value
            }
            return power(depth: depth)
        }

        private mutating func power(depth: Int) -> Value? {
            guard depth < CalculatorEngine.maxRecursionDepth else { return nil }
            guard let base = postfix(depth: depth) else { return nil }
            if peekKind() == .power {
                index += 1
                hasComputation = true
                guard let exponent = signedPower(depth: depth + 1) else { return nil }
                let result = Foundation.pow(base.double, exponent.double)
                guard result.isFinite else { return nil }
                var exactDecimal: Decimal?
                if let baseDecimal = base.decimal,
                   exponent.double >= 0,
                   exponent.double <= 32,
                   exponent.double.rounded() == exponent.double {
                    var baseCopy = baseDecimal
                    var powered = Decimal()
                    if NSDecimalPower(&powered, &baseCopy, Int(exponent.double), .plain) == .noError,
                       !powered.isNaN {
                        exactDecimal = powered
                    }
                }
                return Value(result, decimal: exactDecimal)
            }
            return base
        }

        private mutating func postfix(depth: Int) -> Value? {
            guard var value = primary(depth: depth) else { return nil }
            var consumedPercent = false
            while let kind = peekKind() {
                if kind == .factorial {
                    index += 1
                    hasComputation = true
                    guard let result = CalculatorEngine.factorial(value.double) else { return nil }
                    value = Value(result)
                } else if !consumedPercent, isPostfixPercent() {
                    index += 1
                    hasComputation = true
                    consumedPercent = true
                    guard let next = Value.divide(value, Value(100, decimal: Decimal(100))) else { return nil }
                    value = next
                } else {
                    break
                }
            }
            return value
        }

        private mutating func primary(depth: Int) -> Value? {
            guard depth < CalculatorEngine.maxRecursionDepth, let kind = peekKind() else { return nil }
            switch kind {
            case .sqrtSymbol:
                index += 1
                hasComputation = true
                guard let operand = primary(depth: depth + 1), operand.double >= 0 else { return nil }
                let result = Foundation.sqrt(operand.double)
                return result.isFinite ? Value(result) : nil
            case let .openBracket(bracket):
                index += 1
                hasComputation = true
                guard let value = expression(depth: depth + 1),
                      peekKind() == .closeBracket(bracket) else { return nil }
                index += 1
                return value
            case let .function(function):
                index += 1
                hasComputation = true
                guard peekKind() == .openBracket(.paren) else { return nil }
                index += 1
                if function.arity == 1 {
                    guard let argument = expression(depth: depth + 1),
                          peekKind() == .closeBracket(.paren) else { return nil }
                    index += 1
                    return function.applyUnary(argument)
                } else {
                    guard let first = expression(depth: depth + 1),
                          peekKind() == .comma else { return nil }
                    index += 1
                    guard let second = expression(depth: depth + 1),
                          peekKind() == .closeBracket(.paren) else { return nil }
                    index += 1
                    return function.applyBinary(first, second)
                }
            case let .constant(constant):
                index += 1
                return Value(constant.value)
            case let .number(doubleValue, decimalValue, isScientific):
                index += 1
                if isScientific { hasComputation = true }
                return Value(doubleValue, decimal: decimalValue)
            default:
                return nil
            }
        }

        private func isPostfixPercent() -> Bool {
            guard index < tokens.count, tokens[index].kind == .percent else { return false }
            guard index + 1 < tokens.count else { return true }
            switch tokens[index + 1].kind {
            case .number, .openBracket, .sqrtSymbol, .constant, .function, .percent:
                return false
            case .plus, .minus:
                return !tokens[index].hasLeadingWhitespace
            case .closeBracket, .comma, .multiply, .divide, .power, .mod, .factorial:
                return true
            }
        }

        private func shouldImplicitMultiply() -> Bool {
            guard let next = peekKind() else { return false }
            switch next {
            case .openBracket, .sqrtSymbol, .constant, .function:
                return true
            case .number:
                guard index > 0 else { return false }
                if case .closeBracket = tokens[index - 1].kind { return true }
                return false
            default:
                return false
            }
        }

        private func peekKind() -> TokenKind? {
            index < tokens.count ? tokens[index].kind : nil
        }
    }
}
