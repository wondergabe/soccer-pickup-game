//
//  LegalPrivacyText.swift
//  Game Finded
//
//  The Privacy Policy body, as Markdown. Same editing rules as
//  `LegalTermsText` — commentary is not part of the published policy, and any
//  material edit bumps `LegalDocument.version`.
//
//  This document describes what the app *actually does*, verified against the
//  code rather than assumed. The load-bearing facts, so a future change catches
//  the mismatch:
//
//  • Location is `NSLocationWhenInUseUsageDescription` only, and `LocationService`
//    is a one-shot read used to sort the feed by distance. Coordinates are never
//    sent to or stored on the backend. If that changes, Sections 3.2 and 5 are
//    no longer true.
//  • `HealthManager` reads HealthKit and makes no network calls. Health data
//    never leaves the device. If it ever does, Section 3.2 must change first.
//  • There is no analytics, attribution, or advertising SDK in the project — the
//    only third-party packages are supabase-swift and stripe-ios. That is what
//    makes the "no sale, no sharing, no ATT prompt" statements in Sections 7 and
//    8 true. Adding an ad or analytics SDK invalidates them.
//  • The app has no in-app messaging, and profiles carry no phone number, date of
//    birth, or gender — so none of those are claimed here.
//  • Sections 4.1 and 13 of the source template (GDPR legal bases, international
//    transfers) are intentionally omitted: kickr is US-only, and claiming GDPR
//    compliance we haven't implemented is a liability, not a courtesy.
//

import Foundation

extension LegalDocumentText {

    static let privacyPolicy = """
    # kickr Privacy Policy

    **\(AppLegal.entityName)** ("kickr," "we," "us," or "our")

    **Effective Date:** July 26, 2026
    **Last Updated:** July 26, 2026

    ---

    ## 1. Introduction and Scope

    \(AppLegal.entityName) is a \(AppLegal.formationState) limited liability company. We operate the kickr website at getkickr.com, the kickr mobile application, and the related booking, roster, and payment services (collectively, the **"Services"**).

    kickr operates the Platform and administers game listings, bookings,
    rosters, player payments, and refunds. kickr may procure or contract for
    field time, allocate that inventory to games, schedule sessions, and set the
    all-in player price. Facilities independently control their premises and
    Hosts perform the game-day responsibilities shown in the Platform or in a
    separate written agreement.

    - **Players**, who find and reserve spots in pickup soccer games;
    - **Hosts**, who organize and run those games; and
    - **Facilities**, which own or operate the fields and venues where games are played.

    This Privacy Policy explains what personal information we collect about each of these groups, why we collect it, who we share it with, how long we keep it, and what rights you have over it.

    **This Policy does not cover:**

    - The independent privacy practices of Facilities, Hosts, or other Players. When you join a game, certain information about you becomes visible to other participants. That information is then outside our control. See Section 6.
    - Third-party services we link to but do not operate, including the Apple App Store, Apple Pay, and any mapping or navigation app you open from within kickr.

    By using the Services, you acknowledge that you have read this Policy. Where a law requires your consent for a specific processing activity — for example, use of your precise location — we will ask for it separately and specifically, and this Policy is not a substitute for that consent.

    ## 2. Quick Summary

    This summary is provided for readability. It does not replace the full Policy below.

    | Question | Short answer |
    |---|---|
    | What do you collect? | Account details, precise location (only with your permission, and only on your device), game and booking history, payment confirmations, and anything you write in notes or reviews. |
    | Do you sell my personal information? | No. |
    | Do you share it for targeted advertising? | No. kickr contains no advertising or analytics SDKs. |
    | Do you collect precise location? | Only while the app is open and only if you allow it, to sort games by distance. Your coordinates stay on your device. |
    | Who can see my name and photo? | Hosts and other confirmed Players in games you join. |
    | Do you store my card number? | No. Payments run through Stripe and Apple Pay. kickr receives transaction status and identifiers, not the full card number. |
    | Do you read my Apple Health data? | Only with your permission, only to show you your own stats, and only on your device. It is never uploaded. |
    | Can children use kickr? | No. The Services are for users 18 and older. |
    | How do I request deletion? | In the app, open Profile → Account & Privacy → Delete Account. See Section 12. |

    ## 3. Personal Information We Collect

    ### 3.1 Information you give us directly

    | Category | Examples | Why we need it |
    |---|---|---|
    | **Account and identity** | Name, display name, email address, password or — if you use Sign in with Apple — an Apple authentication token and the email or private relay address you chose, profile photo | To create and secure your account, verify eligibility, and identify you to other Players |
    | **Profile and preferences** | Preferred position, short bio, preferred playing days and times, favorited facilities, self-reported skill level | To surface relevant games and to fill in your join requests |
    | **Booking information** | Games you view, join, waitlist, or cancel; attendance history; games played and hosted | To operate rosters, minimums, waitlists, and the reliability features described in our Terms |
    | **Payment information** | Transaction identifiers, amounts, currency, payment status, refund records, and dispute status supplied by Stripe | To charge you for a spot, issue refunds, and resolve disputes and chargebacks |
    | **Host and Facility information** | Contact phone number, city or postal code, hosting experience and intended frequency, venue name and address, field details and availability | To validate host eligibility, list games and venues, and reach you about a game |
    | **Communications** | Notes attached to a join request, support emails, ratings and reviews of Hosts | To operate bookings, provide support, and enforce our conduct rules |
    | **Safety reports** | Incident reports, conduct complaints, and any evidence you submit | To investigate reports, enforce our Terms, and protect participants |

    We do **not** ask for and do not want government identification numbers, financial account numbers, date of birth, gender, or medical records. Games may be labeled co-ed or single-gender by the Host, but eligibility is not determined from any gender information we hold about you, because we do not collect any.

    ### 3.2 Information collected automatically or on your device

    | Category | Examples |
    |---|---|
    | **Precise geolocation** | GPS-level coordinates from your device, read **only while the app is in use and only if you grant permission**. Coordinates are used on your device to sort and filter games by distance. They are **not transmitted to or stored on our servers.** |
    | **Apple Health data** | If you grant permission, we read Soccer workouts, workout time, active energy, distance, heart rate, resting heart rate, and step count from HealthKit to display your own stats. This data is read **on your device only** and is **never transmitted to our servers or to any third party**. To remember which workout belongs to a kickr game, the app stores only that workout's identifier in its private on-device storage. You can revoke Health access at any time in the Health app. |
    | **Device and technical data** | Device model, operating system version, app version, and crash information reported to Apple, plus IP address and request metadata recorded by our backend provider for security and abuse prevention |
    | **Service activity** | Authenticated requests needed to load games, bookings, account settings, and support records. The mobile app does not send a separate analytics event stream. |
    | **Cookies and similar technologies** | On getkickr.com only. See Section 7. |

    **A note on location.** Precise geolocation is classified as **sensitive personal information** under the California Consumer Privacy Act and as **sensitive data** under the Colorado Privacy Act and comparable state laws. Processing sensitive data requires your **affirmative opt-in consent**, which we request through your device's operating system permission prompt. If you decline, kickr remains fully usable — you simply browse games without a distance sort. We do **not** collect background location, and we do not access your location when the app is closed.

    ### 3.3 Information from third parties

    - **Stripe**, our player-payment processor: transaction identifiers and outcomes, fraud signals, refund status, and chargeback notices. We do not receive your full card number.
    - **Apple**: if you use Sign in with Apple, we receive your name and either your email address or an Apple private relay address, based on the choice you make at sign-in. If you use Apple Pay, we receive a device-specific token and transaction confirmation.
    - **Facilities and Hosts**: attendance confirmations, incident reports, and venue-level details relevant to a game you joined.
    - **Other Players**: if someone shares a game link with you, we receive the fact that you arrived from that link.

    ## 4. How We Use Personal Information

    We use personal information for the following purposes:

    1. **To provide the Services** — create your account, show you nearby games, reserve your spot, run rosters and waitlists, apply the minimum-to-play threshold, cancel games that do not fill, and issue refunds.
    2. **To process player payments** — charge the disclosed all-in price, handle refunds, reversals, and chargebacks, and reconcile the consumer ledger. Facility invoices are handled under separate partner agreements; the standard Host benefit is a complimentary playing spot rather than a cash payout.
    3. **To send you booking messages** — confirmations, reminders, roster changes, and cancellation notices.
    4. **To keep games reliable and safe** — apply our no-show, late-cancellation, and conduct policies; investigate reports; and suspend or remove accounts that violate our Terms.
    5. **To provide support** — respond to your questions, troubleshoot, and resolve disputes.
    6. **To improve and develop the Services** — understand which features are used and whether games fill. We use aggregated or de-identified data for this wherever technically possible.
    7. **To communicate with you** — send transactional messages about your bookings (these are not optional while you have an account) and, where permitted, marketing messages about new cities, features, or games (you may opt out at any time).
    8. **To protect kickr and others** — detect and prevent fraud, abuse, payment disputes, security incidents, and unlawful activity.
    9. **To comply with law** — meet tax, accounting, and recordkeeping obligations, respond to lawful requests, and establish, exercise, or defend legal claims.

    **What we do not do:** We do not sell your personal information. We do not build advertising profiles. We do not use your personal information to train machine-learning models. Your Apple Health data and your precise location are never used for any purpose other than showing you your own stats and sorting games by distance on your device.

    ## 5. How Long We Keep Information

    We keep personal information only as long as we need it for the purposes described above, unless a longer period is required by law.

    | Data | Retention |
    |---|---|
    | Account profile | Removed or de-identified immediately when in-app deletion completes; encrypted backups may take up to 30 days to expire |
    | Booking and game history | Direct account identifiers are removed on deletion; de-identified operational records may be retained for up to 7 years for accounting, dispute, fraud, and service-integrity purposes |
    | Payment records | Up to 7 years after the transaction for tax, accounting, refund, chargeback, fraud-prevention, and legal-claim purposes; account identifiers are pseudonymized after deletion |
    | Precise location data | Not retained. Coordinates are used in memory on your device and discarded; they are never stored on our servers |
    | Apple Health data | Health metrics are not copied to or retained by kickr. Apple Health remains the source of record. A workout identifier may be retained in private on-device app storage solely to remember which workout belongs to a game; it is removed when the app's local data is deleted |
    | Notes, ratings, and reviews | Deleted or de-identified when the account is deleted, except material retained in an active support, safety, fraud, or legal record |
    | Safety, conduct, and incident reports | Ordinarily 2 years after creation; longer while a restriction, appeal, insurance matter, investigation, dispute, or legal hold remains active |
    | Server and security logs | Ordinarily up to 90 days; longer only when needed to investigate fraud, abuse, a security incident, or comply with law |

    ## 6. How We Share Personal Information

    We disclose personal information in the following circumstances.

    ### 6.1 With other users of the Services

    - **When you join a game**, your display name, profile photo, chosen position, and games-played count become visible to the Host and to other confirmed Players on that roster.
    - **The Host** additionally sees any note you attach to your join request.
    - **The Facility** may receive roster counts and game logistics needed to provide the reserved field time.
    - **Ratings you leave for a Host** are shown to other users only as an aggregate star rating, never attributed to you individually.

    We do not share your email address, phone number, precise location, Apple Health data, or payment details with other Players.

    ### 6.2 With service providers

    We share information with vendors who process it on our behalf, under contract, and only for the purposes we specify. Our full list:

    | Category | Purpose | Vendor |
    |---|---|---|
    | Backend, database, authentication, file storage | Storing account and booking data, signing you in, hosting profile and venue photos | Supabase |
    | Player payment processing | Charges, refunds, disputes, fraud screening | Stripe |
    | Payments and sign-in on Apple devices | Apple Pay transactions, Sign in with Apple | Apple |
    | Push notifications | Game reminders and roster updates | Apple Push Notification service |
    | Maps and directions | Showing venue locations and distances | Apple Maps |

    We do not use any analytics, attribution, crash-reporting, or advertising vendor.

    ### 6.3 For legal and safety reasons

    We may disclose personal information if we believe in good faith that disclosure is necessary to: comply with law, regulation, legal process, or a governmental request; enforce our Terms; detect or address fraud or security issues; or protect the rights, property, or safety of kickr, our users, or the public — including responding to an injury or emergency at a game.

    ### 6.4 Business transfers

    If kickr is involved in a merger, acquisition, financing, reorganization, bankruptcy, or sale of all or part of its assets, personal information may be transferred as part of that transaction. We will notify you via email and in-app notice before your information becomes subject to a materially different privacy policy.

    ### 6.5 With your direction

    We share information as you direct, for example when you share a game link with a friend.

    ## 7. Cookies, SDKs, and Tracking Technologies

    **On getkickr.com**, we use cookies and similar technologies only for strictly necessary functions — session management, security, and load balancing — and for your saved preferences.

    **In the mobile app**, we do not use browser cookies, and we do not use any third-party analytics or advertising SDK.

    **App Tracking Transparency.** kickr does not track you across other companies' apps and websites, does not read your device's advertising identifier, and does not request permission to do so.

    **Global Privacy Control.** We treat a Global Privacy Control (GPC) signal received through getkickr.com as a valid request to opt out of the sale or sharing of personal information for the browser that sends it.

    **Do Not Track.** Browser "Do Not Track" signals lack a common standard, and we do not currently respond to them separately from GPC.

    ## 8. Sale and Sharing of Personal Information

    kickr does not sell personal information and does not share it for cross-context behavioral advertising. We have not done so in the preceding 12 months. We do not sell or share the personal information of any consumer we know to be under 16 years of age.

    **Sensitive personal information.** kickr does not use or disclose sensitive personal information — including precise geolocation — for purposes other than those permitted under Cal. Civ. Code § 1798.121 and its implementing regulations. Accordingly, we are not required to post a "Limit the Use of My Sensitive Personal Information" link.

    ## 9. Categories Collected, Disclosed, and Sold (California Notice at Collection)

    In the preceding 12 months, we have collected the following categories of personal information as defined by the CCPA:

    | CCPA category | Collected | Disclosed for a business purpose to | Sold or shared |
    |---|---|---|---|
    | Identifiers (name, email, device identifiers, IP) | Yes | Service providers; Hosts and Players as described in 6.1 | No |
    | Customer records (billing name, payment card last four) | Yes | Payment processor | No |
    | Commercial information (bookings, transactions, refunds) | Yes | Service providers; Hosts; Facilities | No |
    | Internet or network activity (usage, app interactions) | Yes | Backend provider | No |
    | **Geolocation data (precise)** | Yes, with consent, on your device only | Not disclosed | No |
    | Health and fitness information (Apple Health) | Yes, with consent, on your device only | Not disclosed | No |
    | Audio, electronic, visual information (profile photo, notes, reviews) | Yes | Service providers; Players on your roster | No |
    | Inferences (preferred formats, times, likely-relevant games) | Yes | Service providers | No |
    | **Sensitive personal information** (precise geolocation; health data; account credentials) | Yes | Service providers (credentials only) | No |
    | Biometric information | No | — | — |
    | Protected classification characteristics | No | — | — |
    | Professional or education information | No | — | — |

    ## 10. Security

    We maintain administrative, technical, and physical safeguards designed to protect personal information, including encryption in transit via TLS, encryption at rest, row-level security on every database table, role-based access controls, least-privilege access to production data, and storage of your session credentials in the iOS Keychain.

    No system is perfectly secure. We cannot guarantee the security of information transmitted to or from the Services, and you are responsible for keeping your account credentials confidential.

    If a breach affecting your personal information occurs, we will notify you and any required regulators in accordance with applicable breach-notification law, including Colorado's requirement to notify affected residents in the most expedient time possible and without unreasonable delay.

    ## 11. Children and Minors

    The Services are intended solely for users 18 years of age and older. We do not knowingly collect personal information from anyone under 18. If we learn that we have collected personal information from a person under 18, we will delete it promptly. If you believe a minor has provided us with personal information, contact privacy@getkickr.com.

    ## 12. Your Privacy Rights

    ### 12.1 Rights available to residents of US states with comprehensive privacy laws

    Depending on where you live, you may have the right to:

    - **Know / access** the personal information we have collected about you, including categories, sources, purposes, and recipients;
    - **Obtain a portable copy** of that information;
    - **Correct** inaccurate personal information;
    - **Delete** personal information we have collected from you;
    - **Opt out** of the sale or sharing of personal information, of targeted advertising, and of profiling that produces legal or similarly significant effects;
    - **Limit** the use and disclosure of sensitive personal information, where applicable;
    - **Not be discriminated against** for exercising any of these rights;
    - **Appeal** a decision we make about your request.

    These rights apply to residents of US states with comprehensive consumer privacy laws, as and when those laws take effect.

    **Deletion has limits.** Some information cannot be deleted on request — including transaction records we must retain for tax and accounting purposes, and safety or conduct records we need to enforce our Terms and protect other users. We will tell you when an exception applies and why.

    ### 12.2 How to exercise your rights

    - **In the app:** Profile → Account & Privacy → Delete Account. After confirmation, the app resolves future bookings, removes or de-identifies the account data described above, disables the authentication identity, and signs the user out.
    - **By email:** privacy@getkickr.com

    An authenticated in-app deletion is verified by the active account session
    and completes immediately after the automated booking and refund steps
    finish. Refunds may take 5–10 business days to appear at the user's bank.
    Residual encrypted backups may take up to 30 days to expire. For requests
    submitted by email, we may ask for information reasonably necessary to
    verify identity and will respond within 45 days, subject to any extension
    permitted by applicable law.

    **Authorized agents.** You may designate an authorized agent to make a request on your behalf. We may require written authorization signed by you and may still verify your identity directly.

    **Appeals.** If we deny a privacy request, you may appeal by emailing
    privacy@getkickr.com within 45 days of the decision and identifying the
    request. We will respond to the appeal within 45 days and provide any
    regulator-contact information required by applicable law.

    ## 13. Marketing Communications and Notifications

    - **Transactional messages** — booking confirmations, roster changes, game cancellations, refunds, and account or security notices — are part of the Services and cannot be turned off while you have an account.
    - **Push notifications** can be disabled in your device settings.
    - **Marketing email** can be unsubscribed via the link in every message or at privacy@getkickr.com.
    - **SMS.** We do not send marketing text messages.

    ## 14. Changes to This Policy

    We may update this Policy from time to time. If we make material changes, we will notify you by email and an in-app notice at least 10 days before the changes take effect, and we will update the "Last Updated" date above. Where a change requires your consent under applicable law, we will obtain it.

    California law requires that this Policy be reviewed and updated at least once every 12 months.

    ## 15. Contact Us

    **\(AppLegal.entityName)**

    Privacy inquiries: privacy@getkickr.com
    General support: hello@getkickr.com
    """
}
