import Foundation
import Testing
@testable import QuillCore

private func apply(_ edits: [TextDiff.Edit], to text: String) -> String {
    let result = NSMutableString(string: text)
    for edit in edits.reversed() { result.replaceCharacters(in: edit.range, with: edit.replacement) }
    return result as String
}

@Suite struct TextDiffTests {
    @Test(arguments: [
        ("I has went to the stor yesterday.", "I went to the store yesterday."),
        ("discussing about the the plan", "discussing the plan"),
        ("I go store now", "I go to the store now"),
        ("the the cat", "the cat"),
        ("go store", "to go store"),
        ("Je suis aller au magasin", "Je suis allé au magasin"),
        ("wow 👩‍👩‍👧 he dont know 🎉 ok", "wow 👩‍👩‍👧 he doesn't know 🎉 ok"),
        ("a report was sent and everyone agreed", "a report was sent, and everyone agreed."),
        ("remove last word word", "remove last word"),
        ("same", "same")
    ])
    func editsRebuildTheCorrectedText(original: String, corrected: String) {
        #expect(apply(TextDiff.edits(from: original, to: corrected), to: original) == corrected)
    }

    @Test func everyEditHasSomethingToUnderline() {
        for (a, b) in [("I go store", "I go to store"), ("go store", "to go store"), ("the the cat", "the cat")] {
            let edits = TextDiff.edits(from: a, to: b)
            #expect(edits.count == 1)
            #expect(edits.allSatisfy { !$0.original.trimmingCharacters(in: .whitespaces).isEmpty })
        }
    }

    @Test func distantChangesStaySeparate() {
        let edits = TextDiff.edits(from: "He dont like the wether", to: "He doesn't like the weather")
        #expect(edits.map(\.original) == ["dont", "wether"])
    }
}

@Suite struct SuggestionBuilderTests {
    private func build(_ a: String, _ b: String, _ options: CheckOptions = .init(), bad: Set<String> = []) -> [Suggestion] {
        SuggestionBuilder.fromModel(sentence: a, corrected: b, options: options) { bad.contains($0) } ?? []
    }

    @Test func dropsStyleNitpicks() {
        #expect(build("hey can we ship it", "Hey, can we ship it?").isEmpty)
        #expect(build("sent on Monday and agreed", "sent on Monday, and agreed.").isEmpty)
    }

    @Test func neverDropsTheAuthorsPunctuation() {
        let found = build("going to the meeting tomorow.", "going to the meeting tomorrow", bad: ["tomorow"])
        #expect(found.map(\.original) == ["tomorow"])
        #expect(found.map(\.replacements) == [["tomorrow"]])
        #expect(found.first?.category == .spelling)
        #expect(build("wait, he dont (really) care.", "wait he doesn't really care").map(\.original) == ["dont"])
    }

    @Test func punctuationIsOptIn() {
        let found = build("sent on Monday and agreed", "sent on Monday, and agreed", .init(flagsPunctuation: true))
        #expect(found.map(\.category) == [.punctuation])
    }

    @Test func rejectsAnswersAndRewrites() {
        let answer = SuggestionBuilder.fromModel(
            sentence: "Can you write a poem about the sea?",
            corrected: "The waves roll in, the tide goes out, forever blue.", options: .init()
        ) { _ in false }
        #expect(answer == nil)
        #expect(TextDiff.isTransposition("knwo", "know") && !TextDiff.isTransposition("repo", "report"))
    }

    @Test func classifies() {
        #expect(build("the stor is open", "the store is open", bad: ["stor"]).first?.category == .spelling)
        #expect(build("they was here again", "they were here again").first?.category == .grammar)
        #expect(build("see the the plan", "see the plan").first?.title == "Remove the repeated word")
        #expect(build("when i go there", "when I go there").first?.title == "Fix the capitalization")
    }

    @Test func leavesProtectedTextAlone() {
        #expect(build("ping @benn about user_nme now", "ping @ben about user_name now").isEmpty)
        #expect(build("see https://exmaple.com/a now", "see https://example.com/a now").isEmpty)
    }

    @Test func respectsTheDictionary() {
        #expect(build("open the Quil app", "open the Quill app", .init(dictionary: ["quil"])).isEmpty)
    }

    @Test func ignoresTypographyChanges() {
        #expect(build("it's a \"test\" here", "it’s a “test” here").isEmpty)
    }

    @Test func mergePrefersTheModelAndKeepsConfidentSpelling() {
        func spell(_ word: String, at location: Int) -> Suggestion {
            Suggestion(range: NSRange(location: location, length: word.count), original: word, replacements: ["stir"],
                       category: .spelling, title: "", source: .speller)
        }
        let model = build("stor", "store")
        let hits = [spell("stor", at: 0), spell("Sorare", at: 10), spell("teh", at: 20)]
        let merged = SuggestionBuilder.merge(speller: hits, model: model, confident: ["teh"])
        #expect(merged.map(\.original) == ["stor", "teh"])
        #expect(merged[0].replacements == ["store", "stir"])
        #expect(SuggestionBuilder.merge(speller: hits, model: nil, confident: []).count == 3)
    }

    @Test func clarityKeepsFactsAndMeaning() {
        let long = "In order to make sure that the process is completed by Friday we need to verify it"
        #expect(SuggestionBuilder.clarity(sentence: long, rewritten: "To ensure the process is completed by Friday we must verify it") != nil)
        #expect(SuggestionBuilder.clarity(sentence: long, rewritten: "We need to verify the process") == nil)
        #expect(SuggestionBuilder.clarity(sentence: "We do not really think that this is something we should do at all", rewritten: "We think we should do this") == nil)
    }
}

@Suite struct DocumentTests {
    private func suggestion(_ original: String, _ replacement: String, at location: Int) -> Suggestion {
        Suggestion(range: NSRange(location: location, length: original.utf16.count), original: original,
                   replacements: [replacement], category: .spelling, title: "", source: .model)
    }

    @Test func splitsAndLocatesSentences() {
        let text = "First one. Second one!\n\nThird 🎉 line\nfourth"
        let sentences = SentenceSplitter.split(text)
        #expect(sentences.map(\.text) == ["First one.", "Second one!", "Third 🎉 line", "fourth"])
        for s in sentences { #expect((text as NSString).substring(with: s.range) == s.text) }
    }

    @Test func onlyTheEditedSentenceIsRechecked() {
        var doc = Document()
        doc.update(text: "I am here. The stor is open.")
        for s in doc.sentences { doc.setModel([], for: s.text) }
        doc.update(text: "I am here now. The stor is open.")
        #expect(doc.needingModel(near: 0).map(\.text) == ["I am here now."])
    }

    @Test func suggestionsFollowTextInsertedBefore() {
        var doc = Document()
        doc.update(text: "The stor is open.")
        doc.setModel([suggestion("stor", "store", at: 4)], for: "The stor is open.")
        let id = doc.suggestions(dismissed: [])[0].id
        doc.update(text: "Hello there. The stor is open.")
        let moved = doc.suggestions(dismissed: [])
        #expect(moved.map(\.range.location) == [17])
        #expect(moved[0].id == id)
    }

    @Test func suggestionsSurviveTypingInTheSameSentence() {
        var doc = Document()
        doc.update(text: "The stor is")
        doc.setModel([suggestion("stor", "store", at: 4)], for: "The stor is")
        doc.update(text: "The stor is open")
        #expect(doc.suggestions(dismissed: []).map(\.original) == ["stor"])
        doc.update(text: "The store is open")
        #expect(doc.suggestions(dismissed: []).isEmpty)
    }

    @Test func carriedModelAnswerBeatsTheSpeller() {
        var doc = Document()
        doc.update(text: "he dont knw")
        doc.setModel([suggestion("dont", "doesn't", at: 3), suggestion("knw", "know", at: 8)], for: "he dont knw")
        doc.update(text: "he dont know")
        doc.setSpeller(.init(suggestions: [suggestion("dont", "don't", at: 3)], confident: ["dont"]), for: "he dont know")
        #expect(doc.suggestions(dismissed: []).map(\.replacements) == [["doesn't"]])
    }

    @Test func repeatedMistakesGetDistinctIdsAndRanges() {
        var doc = Document()
        doc.update(text: "The stor.\nThe stor.")
        doc.setModel([suggestion("stor", "store", at: 4)], for: "The stor.")
        let found = doc.suggestions(dismissed: [])
        #expect(Set(found.map(\.id)).count == 2)
        #expect(found.map(\.range.location) == [4, 14])
    }

    @Test func hidesDismissedAndTheWordBeingTyped() {
        var doc = Document()
        doc.update(text: "The stor")
        doc.setModel([suggestion("stor", "store", at: 4)], for: "The stor")
        #expect(doc.suggestions(dismissed: [], typingCaret: 8).isEmpty)
        #expect(doc.suggestions(dismissed: [], typingCaret: 3).count == 1)
        #expect(doc.suggestions(dismissed: [suggestion("stor", "store", at: 0).key]).isEmpty)
    }

    @Test func nearestSentenceComesFirst() {
        var doc = Document()
        doc.update(text: "One here. Two here. Three here.")
        #expect(doc.needingModel(near: 30).first?.text == "Three here.")
    }
}

@Suite struct AlignmentTests {
    @Test func alignsRichTextNodes() {
        // Shape taken from a real Chrome contenteditable.
        let text = "I has went to the stor yesterday, and there dog was happy.\nSecond have a eror too."
        let leaves = ["I has went to the stor yesterday, and ", "there dog", " was happy.", "Second have a eror too."]
        let segments = LeafAligner.align(leaves: leaves, in: text)
        #expect(segments.count == 4)
        let eror = (text as NSString).range(of: "eror")
        let slices = LeafAligner.slices(of: eror, in: segments)
        #expect(slices.count == 1 && slices[0].leaf == 3 && slices[0].range == NSRange(location: 14, length: 4))
        #expect(LeafAligner.slices(of: (text as NSString).range(of: "and there"), in: segments).count == 2)
    }

    @Test func toleratesUnknownNodesAndNonBreakingSpaces() {
        let segments = LeafAligner.align(leaves: ["ghost node", "a\u{00A0}b text", "end"], in: "a b text\nend")
        #expect(segments.map(\.leaf) == [1, 2])
    }

    @Test func chunksNeverSplitCharacters() {
        let text = String(repeating: "👩‍👩‍👧é", count: 9)
        #expect(TextChunks.split(text).joined() == text)
        #expect(TextChunks.split("").isEmpty)
        #expect(TextChunks.words(in: NSRange(location: 1, length: 9), of: "ab cd\nefgh").map(\.length) == [1, 2, 4])
    }

    @Test func codeIsNotProse() {
        #expect(ProtectedText.looksLikeCode("let x = foo();"))
        #expect(!ProtectedText.looksLikeCode("This is a normal sentence, right?"))
    }
}
