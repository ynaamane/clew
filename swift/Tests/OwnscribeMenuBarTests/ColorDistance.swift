import Foundation

enum ColorDistance {
    private static func linear(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    static func lab(_ colour: WCAGContrast.RGB) -> (l: Double, a: Double, b: Double) {
        let red = linear(colour.red)
        let green = linear(colour.green)
        let blue = linear(colour.blue)
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        return (
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    static func oklab(_ first: WCAGContrast.RGB, _ second: WCAGContrast.RGB) -> Double {
        let a = lab(first)
        let b = lab(second)
        return 100 * (pow(a.l - b.l, 2) + pow(a.a - b.a, 2) + pow(a.b - b.b, 2)).squareRoot()
    }

    static func chroma(_ colour: WCAGContrast.RGB) -> Double {
        let value = lab(colour)
        return (value.a * value.a + value.b * value.b).squareRoot()
    }
}
