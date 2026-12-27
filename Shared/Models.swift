import SwiftUI

typealias ID = String

func newID() -> ID { UUID().uuidString }

enum Priority: String, CaseIterable, Identifiable, Codable {
    case high, medium, low

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var rank: Int { Self.allCases.firstIndex(of: self)! }

    var color: Color {
        switch self {
        case .high: Palette.red
        case .medium: Palette.amber
        case .low: Palette.blue
        }
    }
}

/// Synced as `labels/<id>.json`. TODOs and Product Dev each have their own set, told apart by `scope`.
struct TaskLabel: Identifiable, Hashable, Codable, SyncRecord {
    static let folder = "labels"

    enum Scope: String, Codable { case todo, product }

    let id: ID
    var name: String
    var hex: UInt32
    var sortOrder = 0
    var updatedAt = Date.distantPast
    /// nil for TODO labels, so files written before Product Dev had its own labels still read as TODO ones.
    var scope: Scope?
    var color: Color { Color(hex: hex) }
    var isProduct: Bool { scope == .product }
}

/// Synced as `todos/<id>.json`.
struct Todo: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "todos"

    var id = newID()
    var title: String
    var desc = ""
    var labelIDs: [ID] = []
    var priority: Priority = .medium
    var due: Date?
    var done = false
    var completedAt: Date?
    var createdAt = Date.now
    var updatedAt = Date.now
}

/// Synced as `office/<id>.json`. Office tasks are always high priority and carry a reference link.
struct OfficeTask: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "office"

    var id = newID()
    var title: String
    var desc = ""
    var refURL: URL?
    var due: Date?
    var done = false
    var completedAt: Date?
    var createdAt = Date.now
    var updatedAt = Date.now
}

// MARK: University

/// Synced as `classes/<id>.json`.
struct UniClass: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "classes"

    var id = newID()
    var subject: String
    var code: String
    var days: [Weekday]
    var time: ClockTime
    var room: String
    var hex: UInt32
    var createdAt = Date.now
    var updatedAt = Date.now
    var color: Color { Color(hex: hex) }
}

struct SyllabusTopic: Identifiable, Equatable, Codable {
    var id = newID()
    var name: String
    var done = false
}

/// Synced as `syllabus/<id>.json`, topics included.
struct SyllabusSubject: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "syllabus"

    var id = newID()
    var subject: String
    var topics: [SyllabusTopic]
    var createdAt = Date.now
    var updatedAt = Date.now

    var percent: Int {
        topics.isEmpty ? 0 : Int((100 * Double(topics.filter(\.done).count) / Double(topics.count)).rounded())
    }
}

/// Synced as `assignments/<id>.json`. Always high priority.
struct Assignment: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "assignments"

    var id = newID()
    var title: String
    var subject: String
    var due: Date?
    var done = false
    var createdAt = Date.now
    var updatedAt = Date.now
}

enum ExamKind: String, CaseIterable, Codable {
    case classTest = "Class Test", midterm = "Midterm", final = "Final"

    var color: Color {
        switch self {
        case .classTest: Palette.blue
        case .midterm: Palette.amber
        case .final: Palette.red
        }
    }
}

/// Synced as `exams/<id>.json`.
struct Exam: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "exams"

    var id = newID()
    var subject: String
    var kind: ExamKind
    var date: Date
    /// Preparation, 0–100.
    var prep: Int
    var updatedAt = Date.now
}

/// The University page's free-text notes, synced as the single file `university/notes.json`.
struct UniversityNotes: Equatable, Codable, SyncRecord {
    static let folder = "university"

    var id = "notes"
    var text = ""
    var updatedAt = Date.distantPast
}

struct University: Equatable {
    var classes: [UniClass] = []
    var syllabus: [SyllabusSubject] = []
    var assignments: [Assignment] = []
    var exams: [Exam] = []

    var syllabusPercent: Int {
        let all = syllabus.flatMap(\.topics)
        return Int((100 * Double(all.filter(\.done).count) / Double(max(1, all.count))).rounded())
    }

    /// Subject names from classes and syllabus, for the subject pickers.
    var subjects: [String] {
        var seen = Set<String>()
        return (classes.map(\.subject) + syllabus.map(\.subject)).filter { seen.insert($0).inserted }
    }
}

// MARK: Product dev (kanban)

/// A board's four fixed columns.
enum KanbanStatus: String, CaseIterable, Identifiable, Codable {
    case backlog, inProgress, review, done

    var id: Self { self }

    var title: String {
        switch self {
        case .backlog: "Backlog"
        case .inProgress: "In Progress"
        case .review: "Review"
        case .done: "Done"
        }
    }
}

/// Synced as `products/<id>.json`. Its cards are records of their own, so two Macs can change different cards on one board.
struct Product: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "products"

    var id = newID()
    var name: String
    var tagline = ""
    var hex: UInt32
    var createdAt = Date.now
    var updatedAt = Date.now
    var color: Color { Color(hex: hex) }
}

/// Synced as `kanban/<id>.json`.
struct KanbanCard: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "kanban"

    var id = newID()
    var productID: ID
    var status: KanbanStatus = .backlog
    var title: String
    var desc = ""
    var labelIDs: [ID] = []
    var priority: Priority = .medium
    var due: Date?
    /// Position in its column, lowest first. Moving a card between two others gives it the midpoint.
    var order: Double = 0
    var createdAt = Date.now
    var updatedAt = Date.now
}

// MARK: Job study

struct StudyTopic: Identifiable, Equatable, Codable {
    nonisolated static let defaultDueDays = 7
    nonisolated static let dueDaysRange = 1...365

    /// A topic counts as due once this many days have passed since its last revision (or if it was never revised).
    /// Set in Settings › Features: the app keeps it current (`AppStore.setStudyDueDays`), and widgets read the App
    /// Group's copy before each timeline.
    nonisolated(unsafe) static var dueDays = SharedStore.studyDueDays

    /// A saved value made usable: the default when nothing is saved (0), otherwise kept within `dueDaysRange`.
    nonisolated static func validDueDays(_ days: Int) -> Int {
        days <= 0 ? defaultDueDays : min(days, dueDaysRange.upperBound)
    }

    var id = newID()
    var name: String
    var revisions = 0
    var lastRevised: Date?
    /// Remembered so un-ticking today's revision can restore the previous date.
    var previousRevised: Date?
    /// Notes linked to the topic; ones that have since been deleted are ignored.
    var noteIDs: [ID] = []

    var revisedToday: Bool { Day.isToday(lastRevised) }

    var isDue: Bool {
        guard let days = Day.fromToday(lastRevised) else { return true }
        return days <= -Self.dueDays
    }

    /// "Today", "Yesterday", "3d ago", a date, or "Not revised".
    var lastRevisedText: String {
        guard let lastRevised, let ago = Day.fromToday(lastRevised).map({ -$0 }) else { return "Not revised" }
        switch ago {
        case ...0: return "Today"
        case 1: return "Yesterday"
        case 2..<7: return "\(ago)d ago"
        default: return lastRevised.monthDay
        }
    }
}

/// Synced as `jobstudy/<id>.json`, topics included.
struct StudySubject: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "jobstudy"

    var id = newID()
    var subject: String
    /// Optional description shown under the subject's name; optional so folders from before it decode.
    var desc: String?
    var hex: UInt32
    var topics: [StudyTopic] = []
    var createdAt = Date.now
    var updatedAt = Date.now
    var color: Color { Color(hex: hex) }

    /// Share of topics revised at least once.
    var percent: Int {
        topics.isEmpty ? 0 : Int((100 * Double(topics.filter { $0.revisions > 0 }.count) / Double(topics.count)).rounded())
    }

    var dueCount: Int { topics.filter(\.isDue).count }
}

// MARK: Workout

struct ProgramDay {
    var label: String
    /// `nil` means a rest day.
    var name: String?
    var sets: [String] = []
    var tip: String?

    static func rest(_ label: String) -> ProgramDay { ProgramDay(label: label) }
}

struct ProgramWeek {
    var title: String
    var sub: String
    var milestone: String?
    var days: [ProgramDay]
}

struct WorkoutProgram: Identifiable {
    var id = newID()
    var name: String
    var kind: String
    var desc: String
    var hex: UInt32
    var daysPerWeek: Int
    var sessionMin: Int
    var completedWeeks: Int
    var weeks: [ProgramWeek] = []
    /// Completed set indices keyed by "week_day".
    var chips: [String: Set<Int>] = [:]
    var color: Color { Color(hex: hex) }

    var totalWeeks: Int { weeks.isEmpty ? 8 : weeks.count }
    var percent: Int { Int((100 * Double(completedWeeks) / Double(totalWeeks)).rounded()) }
}

struct WorkoutData {
    var streak: Int
    /// Last 14 days, oldest first; `true` = trained.
    var history: [Bool]
    var programs: [WorkoutProgram]

    var sessionsThisWeek: Int { history.suffix(7).filter { $0 }.count }
    var trainedToday: Bool { history.last == true }
}
