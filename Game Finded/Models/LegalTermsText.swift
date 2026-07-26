//
//  LegalTermsText.swift
//  Game Finded
//
//  The Terms of Service body, as Markdown.
//
//  Editing rules — read before touching this string:
//
//  • The drafter's commentary ("DRAFTING NOTES", "CONFIRM this…") is **not**
//    part of the agreement and has been removed. Don't paste it back in.
//  • Anything still wrapped in `[brackets]` is an unresolved business decision.
//    `LegalDocument.unresolvedDecisions` finds them and `LegalDocumentTests`
//    pins the exact set, so adding or resolving one is a deliberate, visible act.
//  • Section 7's refund windows mirror `MatchGuidance.RefundPolicy` exactly
//    (full > 24h, none inside 24h). If one changes, change
//    both — a published policy the app doesn't enforce is worse than neither.
//  • Any material change to this text means bumping `LegalDocument.version`,
//    otherwise recorded acceptances point at wording that no longer exists.
//
//  None of this is legal advice, and none of it substitutes for review by
//  counsel — Sections 3, 12, and 19 especially.
//

import Foundation

enum LegalDocumentText {

    static let termsOfService = """
    # kickr Terms of Service

    **\(AppLegal.entityName)**

    **Effective Date:** July 26, 2026
    **Last Updated:** July 26, 2026

    ---

    **PLEASE READ THESE TERMS CAREFULLY.**

    **SECTION 12 CONTAINS A RELEASE OF LIABILITY AND AN ASSUMPTION OF RISK RELATING TO PHYSICAL ATHLETIC ACTIVITY. SECTION 19 CONTAINS A BINDING ARBITRATION AGREEMENT AND A CLASS ACTION WAIVER THAT AFFECT HOW DISPUTES BETWEEN YOU AND KICKR ARE RESOLVED. THESE PROVISIONS LIMIT YOUR LEGAL RIGHTS. YOU MAY OPT OUT OF ARBITRATION AS DESCRIBED IN SECTION 19.7.**

    ---

    ## 1. Agreement to Terms

    These Terms of Service (the **"Terms"**) form a binding agreement between you and **\(AppLegal.entityName)**, a \(AppLegal.formationState) limited liability company ("kickr," "we," "us," or "our"), governing your access to and use of the kickr website at getkickr.com, the kickr mobile application, and all related services (the **"Platform"**).

    By creating an account, joining a game, listing a facility, or otherwise using the Platform, you agree to these Terms and to our [Privacy Policy](https://getkickr.com/privacy), which is incorporated by reference. **If you do not agree, do not use the Platform.**

    ## 2. Definitions

    - **"Player"** — a user who reserves a spot in a Game.
    - **"Host"** — a user who creates, organizes, and runs a Game.
    - **"Facility"** — a venue owner or operator that lists field availability on the Platform.
    - **"Game"** — a pickup soccer session listed on the Platform.
    - **"Spot"** — a single reserved participant place in a Game.
    - **"Minimum to Play"** — the participant threshold a Game must reach in order to run.
    - **"Content"** — text, photos, messages, ratings, reviews, and other material submitted to the Platform.
    - **"User"** — any Player, Host, or Facility.

    ## 3. What kickr Is — and What It Is Not

    kickr is a technology platform that connects Players, Hosts, and Facilities. kickr is a marketplace and booking engine. kickr is **not**:

    - an organizer, operator, promoter, or sponsor of any Game;
    - an owner, lessee, operator, or inspector of any field, pitch, venue, or facility;
    - a sports league, club, team, association, or sanctioning body;
    - an employer, agent, partner, or joint venturer of any Host, Player, or Facility;
    - a provider of coaching, refereeing, training, supervision, medical care, first aid, or athletic instruction;
    - an insurer of any User or activity.

    Hosts and Facilities are **independent third parties**. They control their own Games, venues, rules of play, supervision, and safety practices. kickr does not direct or control the manner in which any Game is conducted.

    **Screening.** kickr does not conduct background checks, identity verification, or criminal-record screening on Players, Hosts, or Facilities. Reliability indicators and ratings shown on the Platform reflect Platform activity only — whether games ran, whether people showed up — and are **not** a representation about any person's character, fitness, skill, or safety. Where the Platform describes a Game as reliable, that refers to roster mechanics and refunds, not to supervision or participant safety.

    ## 4. Eligibility and Accounts

    ### 4.1 Eligibility

    You must be at least **18 years old** and legally able to enter into contracts.

    You may not use the Platform if you have previously been suspended or removed, or if doing so would violate applicable law or sanctions.

    ### 4.2 Account responsibility

    You must provide accurate information and keep it current. You are responsible for all activity under your account and for maintaining the confidentiality of your credentials. Notify us immediately at hello@getkickr.com of any unauthorized use. Accounts are personal and may not be transferred, sold, or shared.

    ## 5. Booking a Game

    ### 5.1 Reserving a Spot

    When you claim a Spot, you make a binding request to participate. Your Spot is confirmed when payment is authorized and the Platform displays confirmation. Spots are allocated on a first-come basis and are limited by the Game's capacity.

    ### 5.2 Minimum to Play and automatic cancellation

    Each Game displays a Minimum to Play. If the Game reaches its Minimum by the cutoff time stated on the Game listing, it is locked in and will proceed. If it does not, the Game **automatically cancels** and all Players receive a full refund under Section 7.

    ### 5.3 Waitlists

    If a Game is full you may join a waitlist at no charge. If a Spot opens, we offer it to waitlisted Players in order. For a paid Game, you have 10 minutes to complete payment after the offer; the Spot is confirmed only after payment succeeds. If the offer expires, it passes to the next Player.

    ### 5.4 Changes and cancellations by Hosts or Facilities

    Hosts and Facilities may cancel or reschedule a Game — because of weather, field conditions, venue conflicts, or other circumstances. We will notify you as promptly as we can and refund you in full under Section 7. **Beyond that refund, kickr is not responsible for costs you incur in reliance on a Game taking place**, including travel, parking, childcare, equipment, or time.

    ### 5.5 What we do not guarantee

    We do not guarantee that any particular Game will run, that a Game will have any particular number or mix of participants, that a venue will be in any particular condition, or that any Game will be free of risk. Skill level is not screened. Participant counts, distances, and times shown on the Platform are estimates.

    ## 6. Pricing, Payment, and Fees

    ### 6.1 Prices

    The price of a Spot is displayed before you confirm, and it is the total you pay. It is the Facility's field cost for that Game divided across the Game's player capacity. **No additional booking fee, service fee, or processing fee is added at checkout.** If we introduce a separate service fee in future, it will be shown in the displayed price before you confirm.

    ### 6.2 Payment authorization

    You authorize kickr and its payment processor, Stripe, to charge your selected payment method for the total amount shown, including applicable taxes. Payments may be made by Apple Pay or by credit or debit card. We do not store full payment card numbers.

    ### 6.3 Taxes

    Displayed prices include any sales, admissions, or amusement tax we are required to collect on the Spot fee. Where a Facility or Host is responsible for collecting a tax directly, that is stated on the Game listing.

    ### 6.4 Host and Facility payouts

    Payouts are made to Hosts and Facilities through [PAYOUT PROCESSOR] on a [PAYOUT SCHEDULE] schedule, net of any refunds, chargebacks, or adjustments. Hosts and Facilities are independent contractors, are responsible for their own taxes, and must provide a valid W-9 or W-8. kickr will issue Forms 1099-K or 1099-NEC as required by law.

    ### 6.5 Chargebacks

    If you dispute a charge with your card issuer rather than contacting us first, we may suspend your account pending resolution. We ask that you contact hello@getkickr.com first — most issues are resolved faster that way.

    ## 7. Cancellations and Refunds

    | Situation | Outcome |
    |---|---|
    | Game auto-cancels for not meeting Minimum to Play | **Full refund**, automatic, to the original payment method |
    | Host or Facility cancels the Game | **Full refund**, automatic |
    | Player cancels **more than 24 hours** before kickoff | **Full refund** |
    | Player cancels **within 24 hours** of kickoff | **No refund** |
    | Player does not show up | No refund; repeated no-shows may result in restrictions under Section 10 |
    | Game is stopped early for weather or safety | [EARLY-STOPPAGE REFUND RULE] |

    These windows are the ones the Platform enforces automatically; the refund tier shown to you in the app before you join is the tier that applies.

    Refunds are issued to the original payment method and typically appear within 5–10 business days, depending on your bank.

    ## 8. Host Terms

    If you create Games, you additionally agree that you:

    1. are an independent contractor, not an employee or agent of kickr;
    2. will secure the right to use the venue for the Game and comply with all Facility rules;
    3. will run Games as described in your listing and communicate promptly with Players;
    4. will comply with all applicable laws, including any local permit, license, or insurance requirements;
    5. will not discriminate against any Player on the basis of race, color, religion, national origin, sex, gender identity, sexual orientation, disability, age, or any other characteristic protected by federal, state, or local law — including the Colorado Anti-Discrimination Act, which applies to places of public accommodation;
    6. will report injuries, incidents, and safety concerns to kickr promptly at safety@getkickr.com;
    7. will maintain general liability insurance of at least [HOST INSURANCE MINIMUM].

    kickr may remove any Game or Host from the Platform at its discretion.

    ## 9. Facility Terms

    If you list a venue, you additionally represent that you:

    1. own or have the right to license the venue and to accept bookings for the times you list;
    2. will keep the field in a condition reasonably safe for the advertised activity, and will inspect and maintain it consistent with industry practice;
    3. maintain commercial general liability insurance of at least [FACILITY INSURANCE MINIMUM] and will provide a certificate of insurance on request;
    4. will honor confirmed bookings and give as much notice as possible of any conflict;
    5. hold all permits, licenses, and approvals required to operate;
    6. will comply with the Americans with Disabilities Act and applicable state accessibility law.

    ## 10. Code of Conduct

    You agree that you will not:

    - engage in violent, threatening, harassing, discriminatory, or abusive behavior toward any User;
    - participate while impaired by alcohol or drugs;
    - participate in violation of a medical restriction;
    - repeatedly reserve Spots and fail to appear;
    - misrepresent your identity or use another person's account;
    - circumvent the Platform to arrange or pay for Games booked through kickr outside of it;
    - scrape, reverse engineer, interfere with, or overload the Platform;
    - upload unlawful, infringing, or sexually explicit Content;
    - use the Platform for any unlawful purpose, or in violation of any Facility's rules.

    **Enforcement.** We may warn, restrict, suspend, or terminate any account, remove any Content, cancel any Game, and withhold payouts where we reasonably believe these Terms have been violated.

    ## 11. Content and Licenses

    ### 11.1 Your Content

    You retain ownership of Content you submit. You grant kickr a worldwide, non-exclusive, royalty-free, sublicensable, transferable license to host, store, reproduce, modify, display, and distribute your Content **in connection with operating, promoting, and improving the Platform**. This license ends when you delete the Content or your account, except for Content already shared with others, retained in backups, or needed for legal or safety purposes.

    You represent that you have the rights to the Content you submit and that it does not infringe anyone's rights.

    ### 11.2 Ratings and reviews

    Ratings and reviews must reflect a genuine experience. We do not remove reviews merely because they are negative. **Under the federal Consumer Review Fairness Act, we do not prohibit or penalize honest reviews, and any contractual term purporting to do so would be void.** We may remove Content that is unlawful, harassing, or fraudulent.

    ### 11.3 kickr's intellectual property

    The Platform, including its software, design, and the kickr name and logo, is owned by kickr and protected by intellectual property law. Subject to these Terms, we grant you a limited, revocable, non-exclusive, non-transferable license to use the Platform for its intended purpose. All rights not granted are reserved.

    ### 11.4 Feedback

    If you send us suggestions, we may use them without restriction or compensation.

    ### 11.5 Copyright complaints (DMCA)

    Send notices of claimed infringement to copyright@getkickr.com, attention [DMCA AGENT NAME AND ADDRESS].

    ## 12. ASSUMPTION OF RISK, RELEASE, AND WAIVER

    ### 12.1 Assumption of risk

    **YOU UNDERSTAND THAT SOCCER AND OTHER ATHLETIC ACTIVITIES INVOLVE INHERENT RISKS OF PHYSICAL INJURY, INCLUDING SPRAINS, FRACTURES, CONCUSSION AND OTHER HEAD INJURIES, HEAT ILLNESS, CARDIAC EVENTS, PERMANENT DISABILITY, PARALYSIS, AND DEATH.** These risks arise from, among other things: contact and collisions with other participants; falls; the condition of playing surfaces, turf, goals, walls, and equipment; weather; the actions or inactions of other participants, Hosts, Facilities, spectators, and third parties; and your own physical condition and level of fitness.

    **YOU KNOWINGLY AND VOLUNTARILY ASSUME ALL SUCH RISKS**, whether known or unknown, and whether arising from the negligence of kickr, a Host, a Facility, another participant, or otherwise, and you accept personal responsibility for any injury, loss, or damage you suffer.

    ### 12.2 Fitness to participate

    You represent that you are physically fit and have no medical condition that would make participation unsafe. **kickr does not screen participants for medical fitness and provides no medical personnel, first aid, or emergency care.** You are responsible for consulting a physician before participating and for carrying your own health insurance.

    ### 12.3 Release

    **TO THE FULLEST EXTENT PERMITTED BY LAW, YOU RELEASE, WAIVE, AND DISCHARGE KICKR AND ITS MEMBERS, MANAGERS, OFFICERS, EMPLOYEES, AND AGENTS FROM ANY AND ALL CLAIMS, DEMANDS, LIABILITIES, AND CAUSES OF ACTION ARISING OUT OF OR RELATING TO YOUR PARTICIPATION IN ANY GAME OR YOUR PRESENCE AT ANY VENUE, INCLUDING CLAIMS BASED ON THE ORDINARY NEGLIGENCE OF THE RELEASED PARTIES.**

    **THIS RELEASE DOES NOT APPLY TO CLAIMS ARISING FROM GROSS NEGLIGENCE, WILLFUL AND WANTON CONDUCT, OR ANY OTHER LIABILITY THAT MAY NOT BE RELEASED UNDER APPLICABLE LAW.**

    ### 12.4 Disputes between Users

    Games happen between real people at real venues, and kickr is not present. **kickr is not a party to any dispute between Players, Hosts, or Facilities, and disclaims all liability arising from them.** We may, but are not obligated to, assist in resolving disputes.

    ## 13. Third-Party Services and Venues

    The Platform integrates third-party services, including Apple Pay, Stripe, and Apple Maps, and links to third-party venues and websites. We do not control them and are not responsible for them. Your use of a third-party service is governed by that party's terms.

    ## 14. Apple App Store Terms

    The following applies to the kickr iOS application:

    1. These Terms are between you and kickr only, not Apple. kickr, not Apple, is solely responsible for the app and its content.
    2. Your license to use the app is limited to use on Apple-branded products you own or control, as permitted by the App Store Terms of Service.
    3. Apple has no obligation to furnish maintenance or support for the app.
    4. If the app fails to conform to any applicable warranty, you may notify Apple, and Apple will refund the purchase price (if any). Apple has no other warranty obligation.
    5. Apple is not responsible for addressing any claim by you or a third party relating to the app, including product liability, legal or regulatory non-compliance, or consumer protection claims.
    6. Apple is not responsible for the investigation, defense, settlement, or discharge of any third-party intellectual property infringement claim relating to the app.
    7. You represent that you are not located in a country subject to a U.S. Government embargo or designated as terrorist-supporting, and that you are not on any U.S. Government restricted-parties list.
    8. **Apple and its subsidiaries are third-party beneficiaries of these Terms and may enforce them against you.**

    ## 15. Disclaimer of Warranties

    **THE PLATFORM IS PROVIDED "AS IS" AND "AS AVAILABLE," WITHOUT WARRANTIES OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING IMPLIED WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, TITLE, AND NON-INFRINGEMENT.**

    **WE DO NOT WARRANT THAT THE PLATFORM WILL BE UNINTERRUPTED, SECURE, OR ERROR-FREE; THAT ANY GAME WILL OCCUR; THAT ANY VENUE WILL BE SAFE OR SUITABLE; OR THAT ANY USER IS WHO THEY CLAIM TO BE.**

    Some jurisdictions do not allow the exclusion of implied warranties, so some of the above may not apply to you.

    ## 16. Limitation of Liability

    **TO THE FULLEST EXTENT PERMITTED BY LAW, KICKR AND ITS MEMBERS, MANAGERS, OFFICERS, EMPLOYEES, AND AGENTS WILL NOT BE LIABLE FOR ANY INDIRECT, INCIDENTAL, SPECIAL, CONSEQUENTIAL, EXEMPLARY, OR PUNITIVE DAMAGES, OR FOR ANY LOSS OF PROFITS, REVENUE, DATA, OR GOODWILL, ARISING OUT OF OR RELATING TO THESE TERMS OR THE PLATFORM, WHETHER BASED IN CONTRACT, TORT, STRICT LIABILITY, OR ANY OTHER THEORY, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGES.**

    **KICKR'S TOTAL AGGREGATE LIABILITY FOR ALL CLAIMS RELATING TO THE PLATFORM WILL NOT EXCEED THE GREATER OF (A) THE TOTAL AMOUNTS YOU PAID TO KICKR IN THE SIX (6) MONTHS PRECEDING THE EVENT GIVING RISE TO THE CLAIM, OR (B) ONE HUNDRED U.S. DOLLARS ($100).**

    These limitations do not apply to liability that cannot be limited under applicable law, including gross negligence, willful misconduct, or fraud. Some jurisdictions do not allow certain limitations, so parts of this section may not apply to you.

    ## 17. Indemnification

    You agree to indemnify, defend, and hold harmless kickr and its members, managers, officers, employees, and agents from any claims, damages, losses, liabilities, and expenses (including reasonable attorneys' fees) arising out of or relating to: your use of the Platform; your participation in or hosting of any Game; your Content; your violation of these Terms or applicable law; or your infringement of any third party's rights.

    We reserve the right to assume the exclusive defense of any matter subject to indemnification, at your expense, and you agree to cooperate.

    ## 18. Term, Suspension, and Termination

    These Terms apply while you use the Platform. You may stop using the Platform and delete your account at any time. We may suspend or terminate your access at any time, with or without notice, including for violation of these Terms or where necessary to protect the Platform or its users.

    On termination: confirmed Spots will be honored or refunded; outstanding payouts will be paid, less any amounts owed; and Sections 3, 11.1, 11.3, 12, 15, 16, 17, 19, and 20 survive.

    ## 19. Dispute Resolution and Arbitration

    **PLEASE READ THIS SECTION CAREFULLY. IT AFFECTS YOUR LEGAL RIGHTS, INCLUDING YOUR RIGHT TO FILE A LAWSUIT IN COURT AND TO HAVE A JURY TRIAL.**

    ### 19.1 Informal resolution first

    Before starting arbitration, you agree to send a written **Notice of Dispute** to legal@getkickr.com and [NOTICE MAILING ADDRESS], describing the dispute and the relief sought. We will do the same for any dispute we have with you. The parties will attempt in good faith to resolve the dispute for **60 days**. This step is a precondition to arbitration.

    ### 19.2 Binding arbitration

    If the dispute is not resolved, it will be resolved by **binding individual arbitration** administered by the American Arbitration Association (AAA) under its Consumer Arbitration Rules, rather than in court. The Federal Arbitration Act governs the interpretation and enforcement of this section.

    Arbitration will take place in Denver, Colorado, or, at your election, in the county where you reside, or by telephone or videoconference. The arbitrator's award may be entered in any court of competent jurisdiction.

    ### 19.3 Exceptions

    Either party may bring an individual claim in **small claims court**. Either party may seek **injunctive relief in court** to protect intellectual property rights. **Nothing in this section prevents you from reporting a matter to a government agency.**

    ### 19.4 Class action waiver

    **YOU AND KICKR AGREE THAT EACH MAY BRING CLAIMS AGAINST THE OTHER ONLY IN AN INDIVIDUAL CAPACITY, AND NOT AS A PLAINTIFF OR CLASS MEMBER IN ANY PURPORTED CLASS, COLLECTIVE, OR REPRESENTATIVE PROCEEDING.** The arbitrator may not consolidate claims or preside over any representative proceeding. If this waiver is found unenforceable as to a particular claim, that claim will be severed and heard in court, and the remainder will proceed in arbitration.

    ### 19.5 Jury trial waiver

    **IF FOR ANY REASON A CLAIM PROCEEDS IN COURT RATHER THAN ARBITRATION, YOU AND KICKR EACH WAIVE ANY RIGHT TO A JURY TRIAL.**

    ### 19.6 Arbitration fees

    For claims under $10,000, kickr will pay all AAA filing and arbitrator fees.

    ### 19.7 Your right to opt out

    **You may opt out of this arbitration agreement within 30 days of first accepting these Terms** by sending written notice to legal@getkickr.com with your name, the email on your account, and a clear statement that you are opting out of arbitration. Opting out does not affect any other part of these Terms and will not affect your use of the Platform.

    ### 19.8 Batch arbitration

    If 25 or more similar claims are filed by or with the assistance of the same counsel, they will be arbitrated in batches of 25, with fees assessed per batch.

    ### 19.9 Changes to this section

    If we materially amend this Section 19, the amendment will not apply to any dispute for which we had actual notice before the amendment date, and you may reject the amendment as described in Section 20.1.

    ## 20. General Provisions

    ### 20.1 Changes to these Terms

    We may modify these Terms. We will post the updated version with a new "Last Updated" date and, for material changes, notify you by email and in-app notice at least 10 days before they take effect. Continued use after the effective date constitutes acceptance. If you do not agree, stop using the Platform and delete your account.

    ### 20.2 Governing law

    These Terms are governed by the laws of the **State of \(AppLegal.formationState)**, without regard to its conflict-of-laws rules. Subject to Section 19, the state and federal courts located in Denver County, Colorado have exclusive jurisdiction, and you consent to personal jurisdiction there.

    ### 20.3 Force majeure

    Neither party is liable for delay or failure to perform due to causes beyond its reasonable control, including weather, natural disaster, facility closure, labor dispute, epidemic, government action, or utility or network failure.

    ### 20.4 Assignment

    You may not assign these Terms. We may assign them to an affiliate or in connection with a merger, acquisition, or sale of assets.

    ### 20.5 Severability

    If any provision is held unenforceable, it will be modified to the minimum extent necessary or severed, and the remaining provisions will remain in effect. **Exception:** if Section 19.4 (class action waiver) is held unenforceable, Section 19.4's own severability rule controls.

    ### 20.6 No waiver

    Our failure to enforce any provision is not a waiver of it.

    ### 20.7 Entire agreement

    These Terms, the Privacy Policy, and any policies referenced in them constitute the entire agreement between you and kickr regarding the Platform, superseding prior agreements on the subject.

    ### 20.8 Third-party beneficiaries

    Except for Apple as described in Section 14 and the released parties in Section 12, there are no third-party beneficiaries to these Terms.

    ### 20.9 Notices

    We may provide notices to you by email, in-app message, or posting on the Platform. Notices to us go to legal@getkickr.com.

    ### 20.10 Electronic communications

    You consent to receive communications from us electronically, and you agree that electronic communications and records satisfy any legal requirement that a communication be in writing.

    ## 21. Contact

    **\(AppLegal.entityName)**

    General: hello@getkickr.com
    Legal: legal@getkickr.com
    Safety and incidents: safety@getkickr.com
    """
}
