import Testing
@testable import MarkCore

@Suite struct PaletteTests {
    @Test func everyRoleHasBothModes() {
        for role in Palette.Role.allCases {
            #expect(Palette.standard.light[role] != nil, "hell fehlt: \(role)")
            #expect(Palette.standard.dark[role] != nil, "dunkel fehlt: \(role)")
        }
    }

    @Test func cssContainsVariables() {
        let css = Palette.standard.css()
        #expect(css.contains("--mark-background: #FAF9F5;"))
        #expect(css.contains("--mark-text-strong:"))
        #expect(css.contains("--mark-syn-keyword:"))
        #expect(css.contains(":root.dark"))
    }

    @Test func parsesHex() {
        let c = Palette.components("#FF8000")
        #expect(c.r == 1 && c.b == 0 && c.a == 1)
        #expect(abs(c.g - 128.0 / 255) < 0.0001)
        #expect(Palette.components("#00000080").a > 0.5)
    }
}
