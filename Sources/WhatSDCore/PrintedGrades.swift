import Foundation

/// The U, V and A grades printed on a card's label. The old speed class
/// (Class 2–10) is not here: macOS reports it. Nil in a family means None.
public struct PrintedGrades: Equatable, Sendable, Codable {
    public var uhs: SpeedClass?
    public var video: SpeedClass?
    public var app: SpeedClass?

    public init(uhs: SpeedClass? = nil, video: SpeedClass? = nil, app: SpeedClass? = nil) {
        self.uhs = uhs
        self.video = video
        self.app = app
    }

    /// Chip order: U, V, A.
    public var inOrder: [SpeedClass] { [uhs, video, app].compactMap { $0 } }

    /// "U3 V30 A2"; empty when all are None.
    public var text: String { inOrder.map(\.rawValue).joined(separator: " ") }

    public var isEmpty: Bool { inOrder.isEmpty }

    public subscript(family: SpeedClassFamily) -> SpeedClass? {
        get {
            switch family {
            case .uhs: return uhs
            case .video: return video
            case .app: return app
            case .speed: return nil
            }
        }
        set {
            switch family {
            case .uhs: uhs = newValue
            case .video: video = newValue
            case .app: app = newValue
            case .speed: break
            }
        }
    }

    /// The editable families, in order.
    public static let families: [SpeedClassFamily] = [.uhs, .video, .app]

    /// The choices for one family, lowest first (None is not included).
    public static func options(_ family: SpeedClassFamily) -> [SpeedClass] {
        SpeedClass.allCases.filter { $0.family == family }
    }

    /// Split on whitespace; "Class" followed by a number joins into one token;
    /// each token goes through `SpeedClass.parse`; unknown tokens are ignored.
    /// Two grades in one family: the higher counts.
    public static func parse(_ text: String) -> (speed: SpeedClass?, grades: PrintedGrades) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var tokens: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            if word.lowercased() == "class", index + 1 < words.count, Int(words[index + 1]) != nil {
                tokens.append(word + " " + words[index + 1])
                index += 2
            } else {
                tokens.append(word)
                index += 1
            }
        }
        var speed: SpeedClass?
        var grades = PrintedGrades()
        for token in tokens {
            guard let grade = SpeedClass.parse(token) else { continue }
            if grade.family == .speed {
                speed = higher(speed, grade)
            } else {
                grades[grade.family] = higher(grades[grade.family], grade)
            }
        }
        return (speed, grades)
    }

    /// Within one family, `allCases` runs lowest to highest.
    static func higher(_ current: SpeedClass?, _ new: SpeedClass) -> SpeedClass {
        guard let current else { return new }
        let order = SpeedClass.allCases
        return order.firstIndex(of: new)! > order.firstIndex(of: current)! ? new : current
    }
}

/// Stored as its printed text ("U3"), so a case rename can't break saved files.
extension SpeedClass: Codable {}

/// The grades accepted reports give for one model: the majority per family
/// (a tie leaves the family out), and how many reports gave any grade.
public struct CatalogueGrades: Equatable, Sendable {
    public var grades: PrintedGrades
    public var reportCount: Int

    public init(grades: PrintedGrades, reportCount: Int) {
        self.grades = grades
        self.reportCount = reportCount
    }

    /// Nil when no text gives a U, V or A grade.
    public static func from(printedClasses: [String?]) -> CatalogueGrades? {
        let parsed = printedClasses.compactMap { $0 }.map { PrintedGrades.parse($0).grades }
            .filter { !$0.isEmpty }
        guard !parsed.isEmpty else { return nil }
        var result = PrintedGrades()
        for family in PrintedGrades.families {
            var counts: [SpeedClass: Int] = [:]
            for grades in parsed { if let grade = grades[family] { counts[grade, default: 0] += 1 } }
            guard let top = counts.values.max() else { continue }
            let leaders = counts.filter { $0.value == top }
            if leaders.count == 1 { result[family] = leaders.first!.key }
        }
        return CatalogueGrades(grades: result, reportCount: parsed.count)
    }

    /// "3 reports of this model say U1 V10." / "1 report of this model says U1."
    var differSentence: String {
        reportCount == 1
            ? "1 report of this model says \(grades.text)."
            : "\(reportCount) reports of this model say \(grades.text)."
    }
}

/// What the card panel's Printed row shows. Decided here, in free code, so
/// both builds share it; Pro only supplies saved grades and the edit control.
public struct PrintedRow: Equatable, Sendable {
    /// Empty reads "Not set".
    public var chips: [SpeedClass]
    public var note: String?

    public init(chips: [SpeedClass], note: String?) {
        self.chips = chips
        self.note = note
    }

    /// `saved`: the user's saved grades, nil when none were saved (always nil
    /// in the public build). `canEdit`: Pro offers Add/Edit for this card.
    /// Nil hides the row.
    public static func make(saved: PrintedGrades?, catalogue: CatalogueGrades?, canEdit: Bool) -> PrintedRow? {
        let catalogue = catalogue.flatMap { $0.grades.isEmpty || $0.reportCount == 0 ? nil : $0 }
        if let saved {
            var parts: [String] = []
            if !saved.isEmpty { parts.append("You entered these.") }
            if let catalogue, differs(saved: saved, catalogue: catalogue.grades) {
                parts.append(catalogue.differSentence)
            }
            return PrintedRow(chips: saved.inOrder, note: parts.isEmpty ? nil : parts.joined(separator: " "))
        }
        if let catalogue {
            let source = catalogue.reportCount == 1
                ? "From 1 report of this model."
                : "From \(catalogue.reportCount) reports of this model."
            return PrintedRow(chips: catalogue.grades.inOrder, note: source)
        }
        return canEdit ? PrintedRow(chips: [], note: nil) : nil
    }

    /// Different in any family where the catalogue has a grade (None counts).
    static func differs(saved: PrintedGrades, catalogue: PrintedGrades) -> Bool {
        PrintedGrades.families.contains { family in
            guard let theirs = catalogue[family] else { return false }
            return saved[family] != theirs
        }
    }
}
