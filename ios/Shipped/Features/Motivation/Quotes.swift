// Quotes.swift

/// A real quote, with who said it and where, so anyone can check it.
///
/// Quotes are never machine-translated, so they stay out of the String
/// Catalog: a quote shows in a published translation when one is listed
/// for the user's language, and otherwise in its original words.
struct Quote: Identifiable, Equatable {
    /// A translation someone published, with where it was published.
    struct Translation: Equatable {
        var text: String
        var source: String
        var link: String
    }

    /// Stable, for the approved list.
    let id: String
    /// The words, exactly as the source gives them.
    let text: String
    /// The language `text` is in, as a BCP 47 code ("en").
    let language: String
    let person: String
    /// Where it was said or published, with the year.
    let source: String
    /// A page that shows the quote at its source, or an investigation of it.
    let link: String
    /// Published translations, by language code ("de").
    var translations: [String: Translation] = [:]

    /// The words to show to someone reading in `languageCode`: a published
    /// translation into it if there is one, otherwise the original.
    func text(for languageCode: String?) -> String {
        guard let languageCode, languageCode != language, let translation = translations[languageCode] else {
            return text
        }
        return translation.text
    }
}

/// Every quote the lines can show, in the order they take turns. Each is a
/// draft until Isaac approves it on #125: only those in
/// `MotivationApproval.shipping` ever show.
enum Quotes {
    static let all: [Quote] = [
        Quote(
            id: "torvalds.showMeTheCode",
            text: "Talk is cheap. Show me the code.",
            language: "en",
            person: "Linus Torvalds",
            source: "Linux kernel mailing list, August 25, 2000",
            link: "https://lkml.iu.edu/hypermail/linux/kernel/0008.3/0272.html"
        ),
        Quote(
            id: "jobs.realArtistsShip",
            text: "Real artists ship.",
            language: "en",
            person: "Steve Jobs",
            source: "Macintosh team retreat, January 1983, as Andy Hertzfeld recorded it",
            link: "https://quoteinvestigator.com/2018/10/13/ship/"
        ),
        Quote(
            id: "spolsky.shippingIsAFeature",
            text: "Shipping is a feature. A really important feature.",
            language: "en",
            person: "Joel Spolsky",
            source: "“The Duct Tape Programmer”, Joel on Software, September 23, 2009",
            link: "https://www.joelonsoftware.com/2009/09/23/the-duct-tape-programmer/"
        ),
        Quote(
            id: "close.showUp",
            text: "Inspiration is for amateurs—the rest of us just show up and get to work.",
            language: "en",
            person: "Chuck Close",
            source: "Interview with Joe Fig, 2006, in Inside the Painter’s Studio (2009), p. 42",
            link: "https://quoteinvestigator.com/2022/08/28/inspiration/"
        ),
        Quote(
            id: "butler.habit",
            text: "First forget inspiration. Habit is more dependable.",
            language: "en",
            person: "Octavia E. Butler",
            source: "“Furor Scribendi”, in Bloodchild and Other Stories (1995), p. 141",
            link: "https://quoteinvestigator.com/2016/06/08/habit-sustain/"
        ),
        Quote(
            id: "dillard.days",
            text: "How we spend our days is, of course, how we spend our lives.",
            language: "en",
            person: "Annie Dillard",
            source: "The Writing Life (1989)",
            link: "https://www.themarginalian.org/2013/06/07/annie-dillard-the-writing-life-1/"
        ),
        Quote(
            id: "lamott.birdByBird",
            text: "Bird by bird, buddy. Just take it bird by bird.",
            language: "en",
            person: "Anne Lamott",
            source: "Bird by Bird (1994), her father’s advice to her brother",
            link: "https://www.themarginalian.org/2013/11/22/bird-by-bird-anne-lamott/"
        ),
        Quote(
            id: "raymond.releaseEarly",
            text: "Release early. Release often. And listen to your customers.",
            language: "en",
            person: "Eric S. Raymond",
            source: "The Cathedral and the Bazaar (1997)",
            link: "https://www.catb.org/~esr/writings/cathedral-bazaar/cathedral-bazaar/ar01s04.html"
        ),
        Quote(
            id: "hoffman.embarrassed",
            text: "If you’re not embarrassed by the first version of your product, you’ve launched too late.",
            language: "en",
            person: "Reid Hoffman",
            source: "His own words, as he quoted them on Twitter, March 29, 2017",
            link: "https://rowansimpson.com/quotes/embarassed/"
        ),
        Quote(
            id: "agile.workingSoftware",
            text: "Working software is the primary measure of progress.",
            language: "en",
            person: "The Agile Manifesto",
            source: "Principles behind the Agile Manifesto (2001)",
            link: "https://agilemanifesto.org/principles.html"
        ),
        Quote(
            id: "agile.sustainablePace",
            text: "Agile processes promote sustainable development.",
            language: "en",
            person: "The Agile Manifesto",
            source: "Principles behind the Agile Manifesto (2001)",
            link: "https://agilemanifesto.org/principles.html"
        ),
        Quote(
            id: "lubbock.rest",
            text: "Rest is not idleness…",
            language: "en",
            person: "John Lubbock",
            source: "The Use of Life (1894), chapter IV, “Recreation”; the opening words of a longer sentence",
            link: "https://archive.org/details/useoflife00lubbrich"
        ),
    ]

    static func quote(_ id: Quote.ID) -> Quote? {
        all.first { $0.id == id }
    }
}
