import Testing
@testable import QuillCore

@Suite struct RewriteHintsTests {
    @Test(arguments: [
        ("Tu peux regarder ?", RewriteHints.Address.tu), ("je t'ai envoyé le doc", .tu), ("quand t’as 5 min", .tu),
        ("Pourriez-vous me confirmer ?", .vous), ("votre devis", .vous),
        ("Je pense qu'on devrait attendre", nil), ("Le total est tué", nil), ("tu peux dire à votre équipe", nil)
    ])
    func findsHowTheReaderIsAddressed(text: String, expected: RewriteHints.Address?) {
        #expect(RewriteHints.address(in: text) == expected)
    }

    @Test(arguments: [
        ("relire ma MR quand t'as 5 min, MR urgente", ["MR", "5"]),
        ("lancer la v2 le 12/01 à 14:30", ["v2", "12/01", "14:30"]),
        ("I think a fix is due", []),
        ("PLEASE SEND IT NOW", []),
        ("Nothing special here.", [])
    ])
    func findsTermsToKeep(text: String, expected: [String]) {
        #expect(RewriteHints.fixedTerms(in: text) == expected)
    }
}
