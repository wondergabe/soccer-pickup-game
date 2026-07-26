//
//  HostApplicationDraft.swift
//  Game Finded
//
//  Pure, side-effect-free value types backing the "Apply to be a Host" flow: the
//  editable draft the form binds to (with all validation), the hosting-frequency
//  options, and the requirement copy (host code of conduct + liability waiver).
//  Fully unit-tested; the sheet only renders it and the service only serializes it.
//

import Foundation

// MARK: - Hosting frequency

/// How often an applicant intends to host. Stored as its `rawValue` on the
/// application row so the review portal reads a stable string.
enum HostingFrequency: String, CaseIterable, Identifiable, Codable {
    case weekly
    case multipleWeekly = "multiple_weekly"
    case multipleMonthly = "multiple_monthly"
    case occasionally

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weekly: "Weekly"
        case .multipleWeekly: "A few times a week"
        case .multipleMonthly: "A few times a month"
        case .occasionally: "Occasionally"
        }
    }
}

// MARK: - Draft

/// The applicant's in-progress host application. The form mutates this; the draft
/// owns every validation rule so both the UI (submit gating) and the tests read the
/// same source of truth.
struct HostApplicationDraft: Equatable {
    var pitch: String = ""
    var phone: String = ""
    var city: String = ""
    var postalCode: String = ""
    var frequency: HostingFrequency?
    var isAdult: Bool = false
    var agreedConduct: Bool = false
    var agreedLiability: Bool = false

    /// Minimum characters for the experience pitch — enough to be a real answer.
    static let minPitchLength = 20
    /// Minimum digits for a usable contact phone number.
    static let minPhoneDigits = 7

    // MARK: Normalized values

    var trimmedPitch: String { pitch.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedPhone: String { phone.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedCity: String { city.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedPostalCode: String { postalCode.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var phoneDigitCount: Int { phone.filter(\.isNumber).count }

    /// A city or a ZIP/postal code is enough to route regional games; we ask for
    /// either (both is better, only one is required).
    var hasLocation: Bool { !trimmedCity.isEmpty || !trimmedPostalCode.isEmpty }

    // MARK: Validation

    /// The first unmet requirement, or `nil` when the application is ready to submit.
    /// Ordered to match the form top-to-bottom so the hint points at the next fix.
    var validationMessage: String? {
        if trimmedPhone.isEmpty || phoneDigitCount < Self.minPhoneDigits {
            return "Add a contact phone number so we can reach you about games."
        }
        if !hasLocation {
            return "Add your city or ZIP so we can send you games in your area."
        }
        if trimmedPitch.count < Self.minPitchLength {
            return "Tell us a little more about your hosting experience."
        }
        if frequency == nil {
            return "Let us know how often you'd like to host."
        }
        if !isAdult {
            return "You must confirm you're 18 or older to host."
        }
        if !agreedConduct {
            return "Please agree to the Host Code of Conduct."
        }
        if !agreedLiability {
            return "Please accept the Host Liability Waiver."
        }
        return nil
    }

    /// Whether every requirement is met and the application can be submitted.
    var isComplete: Bool { validationMessage == nil }

    // MARK: Progress

    /// One host requirement, for the progress checklist. Grouped to match the form's
    /// cards so "3 of 6" lines up with what the applicant sees.
    struct Requirement: Equatable, Identifiable {
        let title: String
        let isMet: Bool
        var id: String { title }
    }

    var requirements: [Requirement] {
        [
            .init(title: "Contact phone", isMet: !trimmedPhone.isEmpty && phoneDigitCount >= Self.minPhoneDigits),
            .init(title: "Your area", isMet: hasLocation),
            .init(title: "Experience", isMet: trimmedPitch.count >= Self.minPitchLength && frequency != nil),
            .init(title: "18 or older", isMet: isAdult),
            .init(title: "Code of Conduct", isMet: agreedConduct),
            .init(title: "Liability Waiver", isMet: agreedLiability)
        ]
    }

    /// How many requirements are satisfied so far.
    var completedCount: Int { requirements.reduce(0) { $0 + ($1.isMet ? 1 : 0) } }
    /// Fraction complete (0…1) for the progress bar.
    var progress: Double { Double(completedCount) / Double(requirements.count) }
}

// MARK: - Requirement copy

/// Static host-requirement copy shown before and inside the application. Kept here
/// (not in the view) so it's reviewable in one place and the liability text can be
/// swapped for a lawyer-reviewed version without touching UI. Deliberately free of
/// any refund language — refunds are handled in-app, never by the host.
enum HostAgreements {
    /// The current host wording is a counsel-review template, not an approved
    /// publication. Release builds keep the host-application legal gate closed
    /// until authoritative host-addendum records are published.
    static let isPublicationReady = false
    static let publicationBlocker =
        "Host applications are paused until the Host Addendum, standards, compensation statement, insurance terms, and classification are approved and published."

    /// What a host is signing up to do — the expectations gate before applying.
    static let responsibilities: [String] = [
        "Show up on time and run every game you claim — no last-minute no-shows.",
        "Welcome players of all skill levels and keep games fair and inclusive.",
        "Keep the game safe: watch for reckless play and stop it early.",
        "Communicate clearly — post changes or cancellations as soon as you know.",
        "Follow each facility's rules and leave the field as you found it."
    ]

    /// Eligibility bar surfaced up front.
    static let eligibility: [String] = [
        "You're 18 years or older.",
        "You can reliably travel to the facilities you'd host at.",
        "You have a phone number where we can reach you."
    ]

    /// The Host Code of Conduct — the agreement text behind the conduct toggle.
    static let codeOfConduct = """
    As a \(AppLegal.brandName) host I agree to run my games responsibly. I will show up for \
    every game I claim, treat all players with respect regardless of skill or \
    background, and keep the environment safe and welcoming. I will not tolerate \
    harassment, discrimination, or unsafe play. I will follow the rules of each \
    facility I use and represent \(AppLegal.brandName) professionally. I understand that \
    repeated no-shows, unsafe conduct, or player complaints may result in my host \
    privileges being revoked.
    """

    /// Basic liability waiver template. This is a starting template and should be
    /// reviewed by legal counsel before launch — it is not legal advice.
    static let liabilityWaiver = """
    I understand that participating in and organizing soccer games involves inherent \
    risks, including the risk of physical injury. As a host, I voluntarily assume \
    responsibility for organizing my games in a reasonably safe manner.

    To the fullest extent permitted by law, I release and hold harmless \
    \(AppLegal.entityDescription) ("\(AppLegal.brandName)"), its members, officers, and \
    agents, and partner facilities from any claims, liabilities, or damages arising \
    out of injuries or losses sustained during games I organize, except where caused \
    by their own gross negligence or willful misconduct.

    I confirm that the information in this application is accurate, and I agree to \
    these terms as a condition of becoming a host.
    """
}
