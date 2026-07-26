//
//  LegalPolicyText.swift
//  Game Finded
//
//  Counsel-review drafts for the additional player-facing legal document set.
//  Bracketed decisions intentionally keep every draft behind the publication
//  gate; release builds never render an unapproved body.
//

import Foundation

extension LegalDocumentText {

    static let refundPolicy = """
    # kickr Refund Policy

    **\(AppLegal.entityName)**

    **Effective Date:** Not yet effective
    **Last Updated:** July 26, 2026

    ---

    This draft describes the refund behavior implemented by kickr. It is not
    approved for publication.

    ## All-in player price

    The price displayed for a player spot is the total charged by kickr,
    including mandatory player-facing fees. Facility compensation is governed
    by a separate partner agreement and is not a split or payout from the
    player's transaction. The standard host benefit is one complimentary
    playing spot; no cash host payment is promised.

    ## Cancellation outcomes

    | Situation | Current product behavior |
    |---|---|
    | kickr, the host, or the facility cancels before play | Full refund to the original payment method |
    | Game does not reach its minimum by the cutoff | Full refund to the original payment method |
    | Player cancels more than 24 hours before kickoff | Full refund |
    | Player cancels within 24 hours of kickoff | No refund |
    | Game stops early | [EARLY-STOPPAGE REFUND RULE] |

    Exceptional credits, if offered, are discretionary goodwill and are recorded
    separately from a policy refund.

    ## Contact

    [MONITORED REFUND SUPPORT ROUTE AND OWNER]
    """

    static let communityStandards = """
    # kickr Community Standards

    **\(AppLegal.entityName)**

    **Effective Date:** Not yet effective
    **Last Updated:** July 26, 2026

    ---

    This counsel-review draft is not approved for publication.

    kickr games must be welcoming and safe. Violence, credible threats,
    harassment, discrimination, hateful conduct, sexual misconduct, stalking,
    fraud, impersonation, deliberate dangerous play, weapons, illegal drugs,
    sharing another person's private information, retaliation, and serious or
    repeated game abandonment are prohibited.

    Ordinary competitive disagreement and accidental soccer contact are not
    automatically misconduct. Reviews consider context, severity, available
    evidence, and patterns of substantiated behavior.

    [COUNSEL-APPROVED ENFORCEMENT, APPEAL, AND REPORTER-PRIVACY LANGUAGE]

    ## Contact

    [MONITORED COMMUNITY-STANDARDS ROUTE AND OWNER]
    """

    static let safetyGuidelines = """
    # kickr Safety Guidelines

    **\(AppLegal.entityName)**

    **Effective Date:** Not yet effective
    **Last Updated:** July 26, 2026

    ---

    This counsel-review draft is not approved for publication.

    Soccer and real-world venue participation involve physical risk. Players
    should follow venue rules, use appropriate equipment, stop participation
    when conditions appear unsafe, and contact the appropriate local emergency
    service when anyone is in immediate danger or needs urgent medical help.
    Submitting information to kickr does not contact emergency responders.

    kickr does not claim to provide medical care, on-site security, background
    screening, or emergency dispatch unless a real program is implemented and
    separately disclosed.

    [COUNSEL-APPROVED SAFETY, INCIDENT, INSURANCE, AND CONTACT LANGUAGE]

    ## Contact

    [MONITORED SAFETY ROUTE AND OWNER]
    """
}
