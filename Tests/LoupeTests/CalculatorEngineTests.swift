import LoupeCore
import Testing

struct CalculatorEngineTests {
    @Test func arithmeticPrecedenceAndParentheses() {
        #expect(CalculatorEngine.evaluate("1 + 2 * 3 - 4 / 2") == "5")
        #expect(CalculatorEngine.evaluate("(1 + 2) * 3") == "9")
        #expect(CalculatorEngine.evaluate("(42)") == "42")
        #expect(CalculatorEngine.evaluate("3-2-1") == "0")
        #expect(CalculatorEngine.evaluate("16/4/2") == "2")
    }

    @Test func multiplicationAndDashVariants() {
        #expect(CalculatorEngine.evaluate("1-1x3") == "-2")
        #expect(CalculatorEngine.evaluate("2x3") == "6")
        #expect(CalculatorEngine.evaluate("10X5") == "50")
        #expect(CalculatorEngine.evaluate("(2+3)x4") == "20")
        #expect(CalculatorEngine.evaluate("2X(3+4)") == "14")
        #expect(CalculatorEngine.evaluate("3·4") == "12")
        #expect(CalculatorEngine.evaluate("3•4") == "12")
        #expect(CalculatorEngine.evaluate("10–3") == "7")
        #expect(CalculatorEngine.evaluate("10—3") == "7")
    }

    @Test func signsAndDecimalFormatting() {
        #expect(CalculatorEngine.evaluate("-(2 + 3) * +4") == "-20")
        #expect(CalculatorEngine.evaluate("0.1 + 0.2") == "0.3")
        #expect(CalculatorEngine.evaluate("100.2 - 100") == "0.2")
        #expect(CalculatorEngine.evaluate("1000.1 - 1000") == "0.1")
        #expect(CalculatorEngine.evaluate("1e20 + 1 - 1e20") == "1")
        #expect(CalculatorEngine.evaluate("(1e20 + 1 - 1e20) / 1e5") == "1e-05")
        #expect(CalculatorEngine.evaluate("1.1^2 - 1.21") == "0")
        #expect(CalculatorEngine.evaluate(".5 + 1.50") == "2")
        #expect(CalculatorEngine.evaluate("2.50 / 2") == "1.25")
        #expect(CalculatorEngine.evaluate("-0") == "0")
    }

    @Test func scientificNotationAndHexRejection() {
        #expect(CalculatorEngine.evaluate("1e5") == "100000")
        #expect(CalculatorEngine.evaluate("1e+5") == "100000")
        #expect(CalculatorEngine.evaluate("1e-3") == "0.001")
        #expect(CalculatorEngine.evaluate("1.5e-2 + 0.005") == "0.02")
        #expect(CalculatorEngine.evaluate("1e-05") == "1e-05")
        #expect(CalculatorEngine.evaluate("2e") == "5.43656365691809")
        #expect(CalculatorEngine.evaluate("0x10") == nil)
        #expect(CalculatorEngine.evaluate("0XFF") == nil)
        #expect(CalculatorEngine.evaluate("0x0") == nil)
    }

    @Test func powersAndExponentiation() {
        #expect(CalculatorEngine.evaluate("2^3^2") == "512")
        #expect(CalculatorEngine.evaluate("2**3**2") == "512")
        #expect(CalculatorEngine.evaluate("-2^2") == "-4")
        #expect(CalculatorEngine.evaluate("-2**2") == "-4")
        #expect(CalculatorEngine.evaluate("(-2)^2") == "4")
        #expect(CalculatorEngine.evaluate("2^-2") == "0.25")
        #expect(CalculatorEngine.evaluate("2**-2") == "0.25")
        #expect(CalculatorEngine.evaluate("1**2") == "1")
    }

    @Test func moduloAndPercentageDisambiguation() {
        #expect(CalculatorEngine.evaluate("10 mod 3") == "1")
        #expect(CalculatorEngine.evaluate("10 MOD 3") == "1")
        #expect(CalculatorEngine.evaluate("10 % 3") == "1")
        #expect(CalculatorEngine.evaluate("10%3") == "1")
        #expect(CalculatorEngine.evaluate("10 % (2 + 1)") == "1")
        #expect(CalculatorEngine.evaluate("10 % sqrt(9)") == "1")
        #expect(CalculatorEngine.evaluate("10 % -3") == "1")
        #expect(CalculatorEngine.evaluate("200 * 15%") == "30")
        #expect(CalculatorEngine.evaluate("50%") == "0.5")
        #expect(CalculatorEngine.evaluate("(25 + 25)%") == "0.5")
        #expect(CalculatorEngine.evaluate("50% + 50%") == "1")
        #expect(CalculatorEngine.evaluate("50% - 10%") == "0.4")
        #expect(CalculatorEngine.evaluate("50%^2") == "0.25")
        #expect(CalculatorEngine.evaluate("10 % 0") == nil)
        #expect(CalculatorEngine.evaluate("10 mod 0") == nil)
    }

    @Test func bracketsAndFullWidthOperators() {
        #expect(CalculatorEngine.evaluate("（６＋２）×３÷４－１") == "5")
        #expect(CalculatorEngine.evaluate("２００＊１５％") == "30")
        #expect(CalculatorEngine.evaluate("４−３") == "1")
        #expect(CalculatorEngine.evaluate("[1 + 2] * 3") == "9")
        #expect(CalculatorEngine.evaluate("{1 + [2 * (3 + 4)]}") == "15")
        #expect(CalculatorEngine.evaluate("［２＋３］×４") == "20")
        #expect(CalculatorEngine.evaluate("(1 + 2]") == nil)
        #expect(CalculatorEngine.evaluate("[1 + 2)") == nil)
        #expect(CalculatorEngine.evaluate("{1 + 2]") == nil)
    }

    @Test func rootsAndFactorials() {
        #expect(CalculatorEngine.evaluate("√9") == "3")
        #expect(CalculatorEngine.evaluate("√(16+9)") == "5")
        #expect(CalculatorEngine.evaluate("√√16") == "2")
        #expect(CalculatorEngine.evaluate("-√9") == "-3")
        #expect(CalculatorEngine.evaluate("√(-9)") == nil)
        #expect(CalculatorEngine.evaluate("0!") == "1")
        #expect(CalculatorEngine.evaluate("1!") == "1")
        #expect(CalculatorEngine.evaluate("5!") == "120")
        #expect(CalculatorEngine.evaluate("-5!") == "-120")
        #expect(CalculatorEngine.evaluate("3!!") == "720")
        #expect(CalculatorEngine.evaluate("2^3!") == "64")
        #expect(CalculatorEngine.evaluate("170!") != nil)
        #expect(CalculatorEngine.evaluate("171!") == nil)
        #expect(CalculatorEngine.evaluate("(-5)!") == nil)
        #expect(CalculatorEngine.evaluate("2.5!") == nil)
    }

    @Test func mathFunctionsAndConstants() {
        #expect(CalculatorEngine.evaluate("sqrt(9)") == "3")
        #expect(CalculatorEngine.evaluate("SQRT(16)") == "4")
        #expect(CalculatorEngine.evaluate("cbrt(27)") == "3")
        #expect(CalculatorEngine.evaluate("cbrt(-27)") == "-3")
        #expect(CalculatorEngine.evaluate("abs(-42.5)") == "42.5")
        #expect(CalculatorEngine.evaluate("sin(0)") == "0")
        #expect(CalculatorEngine.evaluate("sin(pi)") == "0")
        #expect(CalculatorEngine.evaluate("sin(pi/2)") == "1")
        #expect(CalculatorEngine.evaluate("cos(0)") == "1")
        #expect(CalculatorEngine.evaluate("cos(pi)") == "-1")
        #expect(CalculatorEngine.evaluate("tan(0)") == "0")
        #expect(CalculatorEngine.evaluate("tan(pi/2)") == nil)
        #expect(CalculatorEngine.evaluate("ln(e)") == "1")
        #expect(CalculatorEngine.evaluate("ln(e^3)") == "3")
        #expect(CalculatorEngine.evaluate("log(1000)") == "3")
        #expect(CalculatorEngine.evaluate("log10(100)") == "2")
        #expect(CalculatorEngine.evaluate("log2(1024)") == "10")
        #expect(CalculatorEngine.evaluate("exp(0)") == "1")
        #expect(CalculatorEngine.evaluate("floor(3.7)") == "3")
        #expect(CalculatorEngine.evaluate("ceil(3.2)") == "4")
        #expect(CalculatorEngine.evaluate("round(3.5)") == "4")
        #expect(CalculatorEngine.evaluate("pow(2, 10)") == "1024")
        #expect(CalculatorEngine.evaluate("max(3, 9)") == "9")
        #expect(CalculatorEngine.evaluate("min(3, 9)") == "3")
        #expect(CalculatorEngine.evaluate("MAX(1 + 2, 2 * 3)") == "6")
        #expect(CalculatorEngine.evaluate("pow（2，8）") == "256")
        #expect(CalculatorEngine.evaluate("sqrt(-1)") == nil)
        #expect(CalculatorEngine.evaluate("ln(0)") == nil)
        #expect(CalculatorEngine.evaluate("log(-1)") == nil)
        #expect(CalculatorEngine.evaluate("log2(0)") == nil)
        #expect(CalculatorEngine.evaluate("sqrt()") == nil)
        #expect(CalculatorEngine.evaluate("sqrt(4, 9)") == nil)
        #expect(CalculatorEngine.evaluate("max(3)") == nil)
        #expect(CalculatorEngine.evaluate("max(1, 2, 3)") == nil)
    }

    @Test func implicitMultiplication() {
        #expect(CalculatorEngine.evaluate("2(3+4)") == "14")
        #expect(CalculatorEngine.evaluate("(2+3)(4+5)") == "45")
        #expect(CalculatorEngine.evaluate("(2+3)4") == "20")
        #expect(CalculatorEngine.evaluate("2sqrt(9)") == "6")
        #expect(CalculatorEngine.evaluate("3√4") == "6")
        #expect(CalculatorEngine.evaluate("2(3+4)^2") == "98")
        #expect(CalculatorEngine.evaluate("2π") == "6.28318530717959")
        #expect(CalculatorEngine.evaluate("2pi") == "6.28318530717959")
        #expect(CalculatorEngine.evaluate("2e") == "5.43656365691809")
    }

    @Test func invalidAndNonfiniteExpressions() {
        for expression in [
            "1/0", "1/(-0)", "10^500", "exp(1000)", "(-1)^0.5", "1+", "(2+3", "()",
            "1.2.3+4", "1 2+3", "50%%", "50%%2", "1***2", "x2", "0\u{0301}+1"
        ] {
            #expect(CalculatorEngine.evaluate(expression) == nil)
        }
        let deepExpression = String(repeating: "(", count: 80) + "1" + String(repeating: ")", count: 80)
        #expect(CalculatorEngine.evaluate(deepExpression) == nil)
        let tooLong = String(repeating: "1+", count: 1_025) + "1"
        #expect(tooLong.utf8.count > 2_048)
        #expect(CalculatorEngine.evaluate(tooLong) == nil)
    }

    @Test func plainSearchQueriesDoNotTrigger() {
        for query in [
            "", " ", "1", "123", "0.25", "１",
            "pi", "π", "PI", "e", "E",
            "1Password", "Visual Studio Code", "C++", "1Password+2",
            "xcode", "firefox", "logitech", "sin", "cos", "sqrt", "max", "mod",
            "1x", "2x3xcode"
        ] {
            #expect(CalculatorEngine.evaluate(query) == nil)
        }
    }
}
