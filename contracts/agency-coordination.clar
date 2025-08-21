;; Agency Coordination Contract
;; Facilitates secure data sharing with environmental agencies

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-AGENCY-NOT-FOUND (err u501))
(define-constant ERR-INVALID-INPUT (err u502))
(define-constant ERR-ACCESS-DENIED (err u503))
(define-constant ERR-REQUEST-NOT-FOUND (err u504))

;; Data variables
(define-data-var next-agency-id uint u1)
(define-data-var next-request-id uint u1)

;; Agency status constants
(define-constant STATUS-PENDING u1)
(define-constant STATUS-ACTIVE u2)
(define-constant STATUS-SUSPENDED u3)

;; Registered agencies
(define-map agencies
  { agency-id: uint }
  {
    name: (string-ascii 100),
    jurisdiction: (string-ascii 100),
    contact-principal: principal,
    status: uint,
    registration-date: uint,
    access-level: uint,
    specializations: (list 10 (string-ascii 50))
  }
)

;; Data access requests
(define-map access-requests
  { request-id: uint }
  {
    agency-id: uint,
    requester: principal,
    data-type: (string-ascii 50),
    sample-ids: (list 20 uint),
    report-ids: (list 20 uint),
    justification: (string-ascii 500),
    status: uint,
    requested-at: uint,
    approved-by: (optional principal),
    approved-at: (optional uint)
  }
)

;; Data sharing permissions
(define-map sharing-permissions
  { agency-id: uint, data-id: uint, data-type: (string-ascii 50) }
  {
    granted: bool,
    granted-by: principal,
    granted-at: uint,
    expiry-date: uint,
    access-count: uint,
    last-accessed: uint
  }
)

;; Agency notifications
(define-map notifications
  { agency-id: uint, notification-id: uint }
  {
    message: (string-ascii 300),
    priority: uint,
    created-at: uint,
    read: bool,
    action-required: bool
  }
)

;; Authorized coordinators
(define-map authorized-coordinators
  { coordinator: principal }
  { authorized: bool, organization: (string-ascii 100) }
)

;; Contract owner
(define-data-var contract-owner principal tx-sender)

;; Authorization check
(define-private (is-authorized (user principal))
  (or
    (is-eq user (var-get contract-owner))
    (default-to false (get authorized (map-get? authorized-coordinators { coordinator: user })))
  )
)

;; Authorize coordinator
(define-public (authorize-coordinator (coordinator principal) (organization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-coordinators
      { coordinator: coordinator }
      { authorized: true, organization: organization }
    ))
  )
)

;; Register agency
(define-public (register-agency
  (name (string-ascii 100))
  (jurisdiction (string-ascii 100))
  (contact-principal principal)
  (access-level uint)
  (specializations (list 10 (string-ascii 50)))
)
  (let
    (
      (agency-id (var-get next-agency-id))
    )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len jurisdiction) u0) ERR-INVALID-INPUT)
    (asserts! (<= access-level u5) ERR-INVALID-INPUT)

    (map-set agencies
      { agency-id: agency-id }
      {
        name: name,
        jurisdiction: jurisdiction,
        contact-principal: contact-principal,
        status: STATUS-PENDING,
        registration-date: block-height,
        access-level: access-level,
        specializations: specializations
      }
    )

    (var-set next-agency-id (+ agency-id u1))
    (ok agency-id)
  )
)

;; Update agency status
(define-public (update-agency-status (agency-id uint) (new-status uint))
  (let
    (
      (agency (unwrap! (map-get? agencies { agency-id: agency-id }) ERR-AGENCY-NOT-FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= new-status u1) (<= new-status u3)) ERR-INVALID-INPUT)

    (map-set agencies
      { agency-id: agency-id }
      (merge agency { status: new-status })
    )

    (ok true)
  )
)

;; Request data access
(define-public (request-data-access
  (agency-id uint)
  (data-type (string-ascii 50))
  (sample-ids (list 20 uint))
  (report-ids (list 20 uint))
  (justification (string-ascii 500))
)
  (let
    (
      (request-id (var-get next-request-id))
      (agency (unwrap! (map-get? agencies { agency-id: agency-id }) ERR-AGENCY-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get contact-principal agency)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status agency) STATUS-ACTIVE) ERR-ACCESS-DENIED)
    (asserts! (> (len justification) u0) ERR-INVALID-INPUT)

    (map-set access-requests
      { request-id: request-id }
      {
        agency-id: agency-id,
        requester: tx-sender,
        data-type: data-type,
        sample-ids: sample-ids,
        report-ids: report-ids,
        justification: justification,
        status: STATUS-PENDING,
        requested-at: block-height,
        approved-by: none,
        approved-at: none
      }
    )

    (var-set next-request-id (+ request-id u1))
    (ok request-id)
  )
)

;; Approve data access
(define-public (approve-data-access (request-id uint) (expiry-date uint))
  (let
    (
      (request (unwrap! (map-get? access-requests { request-id: request-id }) ERR-REQUEST-NOT-FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status request) STATUS-PENDING) ERR-INVALID-INPUT)
    (asserts! (> expiry-date block-height) ERR-INVALID-INPUT)

    (map-set access-requests
      { request-id: request-id }
      (merge request {
        status: STATUS-ACTIVE,
        approved-by: (some tx-sender),
        approved-at: (some block-height)
      })
    )

    (ok true)
  )
)

;; Grant data sharing permission
(define-public (grant-sharing-permission
  (agency-id uint)
  (data-id uint)
  (data-type (string-ascii 50))
  (expiry-date uint)
)
  (let
    (
      (agency (unwrap! (map-get? agencies { agency-id: agency-id }) ERR-AGENCY-NOT-FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status agency) STATUS-ACTIVE) ERR-ACCESS-DENIED)
    (asserts! (> expiry-date block-height) ERR-INVALID-INPUT)

    (map-set sharing-permissions
      { agency-id: agency-id, data-id: data-id, data-type: data-type }
      {
        granted: true,
        granted-by: tx-sender,
        granted-at: block-height,
        expiry-date: expiry-date,
        access-count: u0,
        last-accessed: u0
      }
    )

    (ok true)
  )
)

;; Record data access
(define-public (record-data-access
  (agency-id uint)
  (data-id uint)
  (data-type (string-ascii 50))
)
  (let
    (
      (permission (unwrap! (map-get? sharing-permissions { agency-id: agency-id, data-id: data-id, data-type: data-type }) ERR-ACCESS-DENIED))
      (agency (unwrap! (map-get? agencies { agency-id: agency-id }) ERR-AGENCY-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get contact-principal agency)) ERR-NOT-AUTHORIZED)
    (asserts! (get granted permission) ERR-ACCESS-DENIED)
    (asserts! (> (get expiry-date permission) block-height) ERR-ACCESS-DENIED)

    (map-set sharing-permissions
      { agency-id: agency-id, data-id: data-id, data-type: data-type }
      (merge permission {
        access-count: (+ (get access-count permission) u1),
        last-accessed: block-height
      })
    )

    (ok true)
  )
)

;; Get agency details
(define-read-only (get-agency (agency-id uint))
  (map-get? agencies { agency-id: agency-id })
)

;; Get access request
(define-read-only (get-access-request (request-id uint))
  (map-get? access-requests { request-id: request-id })
)

;; Get sharing permission
(define-read-only (get-sharing-permission (agency-id uint) (data-id uint) (data-type (string-ascii 50)))
  (map-get? sharing-permissions { agency-id: agency-id, data-id: data-id, data-type: data-type })
)

;; Check if coordinator is authorized
(define-read-only (is-coordinator-authorized (coordinator principal))
  (default-to false (get authorized (map-get? authorized-coordinators { coordinator: coordinator })))
)
