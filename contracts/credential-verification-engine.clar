;; Educational Credential Verification Engine
;; Verifies educational credentials and academic achievements with fraud prevention
;; Manages institution registration, credential issuance, and verification processes

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_CREDENTIAL_REVOKED (err u410))
(define-constant ERR_INSTITUTION_NOT_VERIFIED (err u411))
(define-constant CREDENTIAL_VALIDITY_PERIOD u525600) ;; ~10 years in blocks
(define-constant MAX_VERIFICATION_ATTEMPTS u5)

;; Data Variables
(define-data-var total-institutions uint u0)
(define-data-var total-credentials uint u0)
(define-data-var total-verifications uint u0)
(define-data-var contract-active bool true)

;; Educational Institution Registry
(define-map institutions
    { institution-id: (string-ascii 30) }
    {
        institution-name: (string-ascii 100),
        country: (string-ascii 50),
        accreditation-body: (string-ascii 80),
        registration-date: uint,
        is-verified: bool,
        credentials-issued: uint,
        verification-key: (string-ascii 64),
        contact-info: (string-ascii 150)
    }
)

;; Credential Records
(define-map credentials
    { credential-id: (string-ascii 40) }
    {
        student-id: (string-ascii 30),
        institution-id: (string-ascii 30),
        degree-type: (string-ascii 50),
        field-of-study: (string-ascii 80),
        graduation-date: uint,
        issue-date: uint,
        expiry-date: uint,
        gpa: uint, ;; Multiplied by 100 for precision (e.g., 375 = 3.75)
        honors: (string-ascii 30),
        is-revoked: bool,
        credential-hash: (string-ascii 64),
        verification-count: uint
    }
)

;; Student Profile Registry
(define-map students
    { student-id: (string-ascii 30) }
    {
        full-name: (string-ascii 80),
        date-of-birth: uint,
        email: (string-ascii 100),
        registration-date: uint,
        total-credentials: uint,
        verification-status: (string-ascii 20)
    }
)

;; Verification Requests
(define-map verification-requests
    { request-id: (string-ascii 35) }
    {
        credential-id: (string-ascii 40),
        requester: principal,
        request-date: uint,
        verification-status: (string-ascii 20),
        verification-result: bool,
        fraud-score: uint,
        completion-date: uint
    }
)

;; Institution Administrators
(define-map institution-admins
    { admin: principal }
    {
        institution-id: (string-ascii 30),
        admin-name: (string-ascii 50),
        authorization-date: uint,
        is-authorized: bool,
        permissions-level: uint
    }
)

;; Fraud Detection Records
(define-map fraud-alerts
    { alert-id: (string-ascii 30) }
    {
        credential-id: (string-ascii 40),
        alert-type: (string-ascii 25),
        severity: (string-ascii 15),
        description: (string-ascii 150),
        detected-date: uint,
        investigated: bool,
        resolution-status: (string-ascii 20)
    }
)

;; Public Functions

;; Register Educational Institution
(define-public (register-institution
    (institution-id (string-ascii 30))
    (institution-name (string-ascii 100))
    (country (string-ascii 50))
    (accreditation-body (string-ascii 80))
    (verification-key (string-ascii 64))
    (contact-info (string-ascii 150))
)
    (let (
        (caller tx-sender)
    )
        (asserts! (var-get contract-active) ERR_UNAUTHORIZED)
        (asserts! (is-none (map-get? institutions {institution-id: institution-id})) ERR_ALREADY_EXISTS)
        
        (map-set institutions
            {institution-id: institution-id}
            {
                institution-name: institution-name,
                country: country,
                accreditation-body: accreditation-body,
                registration-date: stacks-block-height,
                is-verified: false, ;; Requires manual verification
                credentials-issued: u0,
                verification-key: verification-key,
                contact-info: contact-info
            }
        )
        
        (var-set total-institutions (+ (var-get total-institutions) u1))
        (ok institution-id)
    )
)

;; Register Institution Administrator
(define-public (register-admin
    (admin-principal principal)
    (institution-id (string-ascii 30))
    (admin-name (string-ascii 50))
    (permissions-level uint)
)
    (let (
        (caller tx-sender)
        (institution-info (map-get? institutions {institution-id: institution-id}))
    )
        (asserts! (is-eq caller CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-some institution-info) ERR_NOT_FOUND)
        (asserts! (is-none (map-get? institution-admins {admin: admin-principal})) ERR_ALREADY_EXISTS)
        
        (ok (map-set institution-admins
            {admin: admin-principal}
            {
                institution-id: institution-id,
                admin-name: admin-name,
                authorization-date: stacks-block-height,
                is-authorized: true,
                permissions-level: permissions-level
            }
        ))
    )
)

;; Register Student
(define-public (register-student
    (student-id (string-ascii 30))
    (full-name (string-ascii 80))
    (date-of-birth uint)
    (email (string-ascii 100))
)
    (let (
        (caller tx-sender)
    )
        (asserts! (var-get contract-active) ERR_UNAUTHORIZED)
        (asserts! (is-none (map-get? students {student-id: student-id})) ERR_ALREADY_EXISTS)
        
        (ok (map-set students
            {student-id: student-id}
            {
                full-name: full-name,
                date-of-birth: date-of-birth,
                email: email,
                registration-date: stacks-block-height,
                total-credentials: u0,
                verification-status: "PENDING"
            }
        ))
    )
)

;; Issue Credential
(define-public (issue-credential
    (credential-id (string-ascii 40))
    (student-id (string-ascii 30))
    (degree-type (string-ascii 50))
    (field-of-study (string-ascii 80))
    (graduation-date uint)
    (gpa uint)
    (honors (string-ascii 30))
    (credential-hash (string-ascii 64))
)
    (let (
        (caller tx-sender)
        (admin-info (map-get? institution-admins {admin: caller}))
        (institution-info (map-get? institutions {institution-id: (get institution-id (default-to {institution-id: "", admin-name: "", authorization-date: u0, is-authorized: false, permissions-level: u0} admin-info))}))
        (student-info (map-get? students {student-id: student-id}))
    )
        (asserts! (is-some admin-info) ERR_UNAUTHORIZED)
        (asserts! (get is-authorized (unwrap! admin-info ERR_UNAUTHORIZED)) ERR_UNAUTHORIZED)
        (asserts! (is-some institution-info) ERR_INSTITUTION_NOT_VERIFIED)
        (asserts! (get is-verified (unwrap! institution-info ERR_INSTITUTION_NOT_VERIFIED)) ERR_INSTITUTION_NOT_VERIFIED)
        (asserts! (is-some student-info) ERR_NOT_FOUND)
        (asserts! (is-none (map-get? credentials {credential-id: credential-id})) ERR_ALREADY_EXISTS)
        
        ;; Issue the credential
        (map-set credentials
            {credential-id: credential-id}
            {
                student-id: student-id,
                institution-id: (get institution-id (unwrap! admin-info ERR_NOT_FOUND)),
                degree-type: degree-type,
                field-of-study: field-of-study,
                graduation-date: graduation-date,
                issue-date: stacks-block-height,
                expiry-date: (+ stacks-block-height CREDENTIAL_VALIDITY_PERIOD),
                gpa: gpa,
                honors: honors,
                is-revoked: false,
                credential-hash: credential-hash,
                verification-count: u0
            }
        )
        
        ;; Update counters
        (var-set total-credentials (+ (var-get total-credentials) u1))
        
        ;; Update institution credentials issued count
        (map-set institutions
            {institution-id: (get institution-id (unwrap! admin-info ERR_NOT_FOUND))}
            (merge (unwrap! institution-info ERR_NOT_FOUND)
                   {credentials-issued: (+ (get credentials-issued (unwrap! institution-info ERR_NOT_FOUND)) u1)}
            )
        )
        
        ;; Update student credentials count
        (map-set students
            {student-id: student-id}
            (merge (unwrap! student-info ERR_NOT_FOUND)
                   {total-credentials: (+ (get total-credentials (unwrap! student-info ERR_NOT_FOUND)) u1)}
            )
        )
        
        (ok credential-id)
    )
)

;; Verify Credential
(define-public (verify-credential
    (request-id (string-ascii 35))
    (credential-id (string-ascii 40))
)
    (let (
        (caller tx-sender)
        (credential-info (map-get? credentials {credential-id: credential-id}))
        (current-time stacks-block-height)
        (fraud-score (calculate-fraud-score credential-id))
    )
        (asserts! (is-some credential-info) ERR_NOT_FOUND)
        (asserts! (not (get is-revoked (unwrap! credential-info ERR_NOT_FOUND))) ERR_CREDENTIAL_REVOKED)
        (asserts! (> (get expiry-date (unwrap! credential-info ERR_NOT_FOUND)) current-time) ERR_INVALID_INPUT)
        (asserts! (is-none (map-get? verification-requests {request-id: request-id})) ERR_ALREADY_EXISTS)
        
        (let (
            (verification-result (< fraud-score u50)) ;; Fraud score below 50 is considered valid
            (verification-status (if verification-result "VERIFIED" "SUSPICIOUS"))
        )
            ;; Record verification request
            (map-set verification-requests
                {request-id: request-id}
                {
                    credential-id: credential-id,
                    requester: caller,
                    request-date: current-time,
                    verification-status: verification-status,
                    verification-result: verification-result,
                    fraud-score: fraud-score,
                    completion-date: current-time
                }
            )
            
            ;; Update credential verification count
            (map-set credentials
                {credential-id: credential-id}
                (merge (unwrap! credential-info ERR_NOT_FOUND)
                       {verification-count: (+ (get verification-count (unwrap! credential-info ERR_NOT_FOUND)) u1)}
                )
            )
            
            ;; Generate fraud alert if suspicious
            (if (not verification-result)
                (unwrap! (generate-fraud-alert credential-id fraud-score) ERR_INVALID_INPUT)
                true
            )
            
            (var-set total-verifications (+ (var-get total-verifications) u1))
            (ok {verification-result: verification-result, fraud-score: fraud-score})
        )
    )
)

;; Revoke Credential
(define-public (revoke-credential
    (credential-id (string-ascii 40))
    (reason (string-ascii 100))
)
    (let (
        (caller tx-sender)
        (admin-info (map-get? institution-admins {admin: caller}))
        (credential-info (map-get? credentials {credential-id: credential-id}))
    )
        (asserts! (is-some admin-info) ERR_UNAUTHORIZED)
        (asserts! (get is-authorized (unwrap! admin-info ERR_UNAUTHORIZED)) ERR_UNAUTHORIZED)
        (asserts! (is-some credential-info) ERR_NOT_FOUND)
        
        ;; Verify admin has authority over this credential
        (asserts! (is-eq (get institution-id (unwrap! admin-info ERR_NOT_FOUND))
                         (get institution-id (unwrap! credential-info ERR_NOT_FOUND))) ERR_UNAUTHORIZED)
        
        ;; Revoke the credential
        (map-set credentials
            {credential-id: credential-id}
            (merge (unwrap! credential-info ERR_NOT_FOUND)
                   {is-revoked: true}
            )
        )
        
        (ok credential-id)
    )
)

;; Read-Only Functions

;; Get Institution Info
(define-read-only (get-institution-info (institution-id (string-ascii 30)))
    (map-get? institutions {institution-id: institution-id})
)

;; Get Credential Info
(define-read-only (get-credential-info (credential-id (string-ascii 40)))
    (map-get? credentials {credential-id: credential-id})
)

;; Get Student Info
(define-read-only (get-student-info (student-id (string-ascii 30)))
    (map-get? students {student-id: student-id})
)

;; Get Verification Request
(define-read-only (get-verification-request (request-id (string-ascii 35)))
    (map-get? verification-requests {request-id: request-id})
)

;; Get Admin Info
(define-read-only (get-admin-info (admin principal))
    (map-get? institution-admins {admin: admin})
)

;; Get Contract Statistics
(define-read-only (get-contract-stats)
    {
        total-institutions: (var-get total-institutions),
        total-credentials: (var-get total-credentials),
        total-verifications: (var-get total-verifications),
        contract-active: (var-get contract-active)
    }
)

;; Check Credential Validity
(define-read-only (is-credential-valid (credential-id (string-ascii 40)))
    (match (map-get? credentials {credential-id: credential-id})
        credential-info
        (and
            (not (get is-revoked credential-info))
            (> (get expiry-date credential-info) stacks-block-height)
        )
        false
    )
)

;; Private Functions

;; Calculate Fraud Score
(define-private (calculate-fraud-score (credential-id (string-ascii 40)))
    (match (map-get? credentials {credential-id: credential-id})
        credential-info
        (let (
            (verification-count (get verification-count credential-info))
            (age-score (if (> (- stacks-block-height (get issue-date credential-info)) u26280) u10 u0))
            (verification-frequency-score (if (> verification-count u10) u15 u0))
            (base-score u20)
        )
            (+ base-score age-score verification-frequency-score)
        )
        u100 ;; Return max fraud score if credential not found
    )
)

;; Generate Fraud Alert
(define-private (generate-fraud-alert (credential-id (string-ascii 40)) (fraud-score uint))
    (let (
        (alert-id (concat credential-id "-FRAUD"))
        (severity (if (> fraud-score u70) "HIGH" (if (> fraud-score u50) "MEDIUM" "LOW")))
    )
        (ok (map-set fraud-alerts
            {alert-id: (unwrap-panic (as-max-len? alert-id u30))}
            {
                credential-id: credential-id,
                alert-type: "FRAUD_DETECTION",
                severity: severity,
                description: "Suspicious verification pattern detected",
                detected-date: stacks-block-height,
                investigated: false,
                resolution-status: "PENDING"
            }
        ))
    )
)

