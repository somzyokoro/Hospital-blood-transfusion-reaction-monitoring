;; Hospital Blood Transfusion Reaction Monitoring System
;; Monitors patient responses, identifies reactions, coordinates interventions, and ensures transfusion safety

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-session-completed (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-session-active (err u106))

;; Severity levels
(define-constant severity-mild u1)
(define-constant severity-moderate u2)
(define-constant severity-severe u3)
(define-constant severity-life-threatening u4)

;; Data Variables
(define-data-var transfusion-id-nonce uint u0)
(define-data-var vitals-id-nonce uint u0)
(define-data-var reaction-id-nonce uint u0)
(define-data-var intervention-id-nonce uint u0)
(define-data-var total-transfusions uint u0)
(define-data-var total-reactions uint u0)
(define-data-var total-severe-reactions uint u0)

;; Data Maps

;; Transfusion Sessions
(define-map transfusion-sessions
  { transfusion-id: uint }
  {
    patient-id: uint,
    product-type: (string-ascii 50),
    blood-type: (string-ascii 20),
    start-time: uint,
    end-time: uint,
    monitoring-staff: principal,
    completed: bool,
    has-reaction: bool,
    created-at: uint
  }
)

;; Vital Signs Records
(define-map vital-signs
  { vitals-id: uint }
  {
    transfusion-id: uint,
    temperature: uint,
    blood-pressure: (string-ascii 20),
    heart-rate: uint,
    respiratory-rate: uint,
    oxygen-saturation: uint,
    timestamp: uint,
    recorded-by: principal,
    alert-triggered: bool
  }
)

;; Vital Signs by Transfusion Tracking
(define-map transfusion-vitals-count
  { transfusion-id: uint }
  { count: uint }
)

;; Reaction Events
(define-map reactions
  { reaction-id: uint }
  {
    transfusion-id: uint,
    reaction-type: (string-ascii 50),
    severity: uint,
    symptoms: (string-ascii 200),
    onset-time: uint,
    reported-by: principal,
    treatment-started: bool,
    resolved: bool,
    resolution-time: uint,
    investigation-complete: bool
  }
)

;; Intervention Records
(define-map interventions
  { intervention-id: uint }
  {
    reaction-id: uint,
    intervention-type: (string-ascii 50),
    medication: (string-ascii 100),
    dosage: (string-ascii 50),
    administered-by: principal,
    timestamp: uint,
    response: (string-ascii 100),
    effective: bool
  }
)

;; Staff Authorization
(define-map authorized-staff
  { staff-address: principal }
  {
    name: (string-ascii 50),
    role: (string-ascii 30),
    authorized: bool,
    authorization-date: uint
  }
)

;; Reaction Types Registry
(define-map reaction-type-stats
  { reaction-type: (string-ascii 50) }
  { occurrence-count: uint }
)

;; Public Functions

;; Authorize staff member
(define-public (authorize-staff (staff-address principal) (name (string-ascii 50)) (role (string-ascii 30)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> (len name) u0) err-invalid-input)
    (map-set authorized-staff
      { staff-address: staff-address }
      {
        name: name,
        role: role,
        authorized: true,
        authorization-date: block-height
      }
    )
    (ok true)
  )
)

;; Start a transfusion session
(define-public (start-transfusion (patient-id uint) (product-type (string-ascii 50)) (blood-type (string-ascii 20)) (start-time uint) (monitoring-staff principal))
  (let
    (
      (new-transfusion-id (+ (var-get transfusion-id-nonce) u1))
      (staff-auth (map-get? authorized-staff { staff-address: tx-sender }))
    )
    (asserts! (is-some staff-auth) err-unauthorized)
    (asserts! (get authorized (unwrap! staff-auth err-unauthorized)) err-unauthorized)
    (asserts! (> patient-id u0) err-invalid-input)
    (asserts! (> (len product-type) u0) err-invalid-input)
    (map-set transfusion-sessions
      { transfusion-id: new-transfusion-id }
      {
        patient-id: patient-id,
        product-type: product-type,
        blood-type: blood-type,
        start-time: start-time,
        end-time: u0,
        monitoring-staff: monitoring-staff,
        completed: false,
        has-reaction: false,
        created-at: block-height
      }
    )
    (map-set transfusion-vitals-count
      { transfusion-id: new-transfusion-id }
      { count: u0 }
    )
    (var-set transfusion-id-nonce new-transfusion-id)
    (var-set total-transfusions (+ (var-get total-transfusions) u1))
    (ok new-transfusion-id)
  )
)

;; Record vital signs during transfusion
(define-public (record-vitals (transfusion-id uint) (temperature uint) (blood-pressure (string-ascii 20)) (heart-rate uint) (respiratory-rate uint) (oxygen-saturation uint) (timestamp uint))
  (let
    (
      (new-vitals-id (+ (var-get vitals-id-nonce) u1))
      (session (unwrap! (map-get? transfusion-sessions { transfusion-id: transfusion-id }) err-not-found))
      (staff-auth (map-get? authorized-staff { staff-address: tx-sender }))
      (vitals-count (default-to { count: u0 } (map-get? transfusion-vitals-count { transfusion-id: transfusion-id })))
      (alert (or (> temperature u1004) (< oxygen-saturation u90) (> heart-rate u120)))
    )
    (asserts! (is-some staff-auth) err-unauthorized)
    (asserts! (not (get completed session)) err-session-completed)
    (map-set vital-signs
      { vitals-id: new-vitals-id }
      {
        transfusion-id: transfusion-id,
        temperature: temperature,
        blood-pressure: blood-pressure,
        heart-rate: heart-rate,
        respiratory-rate: respiratory-rate,
        oxygen-saturation: oxygen-saturation,
        timestamp: timestamp,
        recorded-by: tx-sender,
        alert-triggered: alert
      }
    )
    (map-set transfusion-vitals-count
      { transfusion-id: transfusion-id }
      { count: (+ (get count vitals-count) u1) }
    )
    (var-set vitals-id-nonce new-vitals-id)
    (ok new-vitals-id)
  )
)

;; Report a transfusion reaction
(define-public (report-reaction (transfusion-id uint) (reaction-type (string-ascii 50)) (severity uint) (symptoms (string-ascii 200)) (onset-time uint))
  (let
    (
      (new-reaction-id (+ (var-get reaction-id-nonce) u1))
      (session (unwrap! (map-get? transfusion-sessions { transfusion-id: transfusion-id }) err-not-found))
      (staff-auth (map-get? authorized-staff { staff-address: tx-sender }))
      (reaction-stats (default-to { occurrence-count: u0 } (map-get? reaction-type-stats { reaction-type: reaction-type })))
    )
    (asserts! (is-some staff-auth) err-unauthorized)
    (asserts! (not (get completed session)) err-session-completed)
    (asserts! (<= severity severity-life-threatening) err-invalid-input)
    (asserts! (> (len reaction-type) u0) err-invalid-input)
    (map-set reactions
      { reaction-id: new-reaction-id }
      {
        transfusion-id: transfusion-id,
        reaction-type: reaction-type,
        severity: severity,
        symptoms: symptoms,
        onset-time: onset-time,
        reported-by: tx-sender,
        treatment-started: false,
        resolved: false,
        resolution-time: u0,
        investigation-complete: false
      }
    )
    (map-set transfusion-sessions
      { transfusion-id: transfusion-id }
      (merge session { has-reaction: true })
    )
    (map-set reaction-type-stats
      { reaction-type: reaction-type }
      { occurrence-count: (+ (get occurrence-count reaction-stats) u1) }
    )
    (var-set reaction-id-nonce new-reaction-id)
    (var-set total-reactions (+ (var-get total-reactions) u1))
    (if (>= severity severity-severe)
      (var-set total-severe-reactions (+ (var-get total-severe-reactions) u1))
      true
    )
    (ok new-reaction-id)
  )
)

;; Log intervention for reaction
(define-public (log-intervention (reaction-id uint) (intervention-type (string-ascii 50)) (medication (string-ascii 100)) (dosage (string-ascii 50)) (timestamp uint) (response (string-ascii 100)) (effective bool))
  (let
    (
      (new-intervention-id (+ (var-get intervention-id-nonce) u1))
      (reaction (unwrap! (map-get? reactions { reaction-id: reaction-id }) err-not-found))
      (staff-auth (map-get? authorized-staff { staff-address: tx-sender }))
    )
    (asserts! (is-some staff-auth) err-unauthorized)
    (asserts! (> (len intervention-type) u0) err-invalid-input)
    (map-set interventions
      { intervention-id: new-intervention-id }
      {
        reaction-id: reaction-id,
        intervention-type: intervention-type,
        medication: medication,
        dosage: dosage,
        administered-by: tx-sender,
        timestamp: timestamp,
        response: response,
        effective: effective
      }
    )
    (map-set reactions
      { reaction-id: reaction-id }
      (merge reaction { treatment-started: true })
    )
    (var-set intervention-id-nonce new-intervention-id)
    (ok new-intervention-id)
  )
)

;; Mark reaction as resolved
(define-public (resolve-reaction (reaction-id uint) (resolution-time uint))
  (let
    (
      (reaction (unwrap! (map-get? reactions { reaction-id: reaction-id }) err-not-found))
      (staff-auth (map-get? authorized-staff { staff-address: tx-sender }))
    )
    (asserts! (is-some staff-auth) err-unauthorized)
    (map-set reactions
      { reaction-id: reaction-id }
      (merge reaction {
        resolved: true,
        resolution-time: resolution-time
      })
    )
    (ok true)
  )
)

;; Complete transfusion session
(define-public (complete-transfusion (transfusion-id uint) (end-time uint))
  (let
    (
      (session (unwrap! (map-get? transfusion-sessions { transfusion-id: transfusion-id }) err-not-found))
      (staff-auth (map-get? authorized-staff { staff-address: tx-sender }))
    )
    (asserts! (is-some staff-auth) err-unauthorized)
    (asserts! (not (get completed session)) err-session-completed)
    (map-set transfusion-sessions
      { transfusion-id: transfusion-id }
      (merge session {
        completed: true,
        end-time: end-time
      })
    )
    (ok true)
  )
)

;; Complete reaction investigation
(define-public (complete-investigation (reaction-id uint))
  (let
    (
      (reaction (unwrap! (map-get? reactions { reaction-id: reaction-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set reactions
      { reaction-id: reaction-id }
      (merge reaction { investigation-complete: true })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get transfusion session details
(define-read-only (get-transfusion (transfusion-id uint))
  (map-get? transfusion-sessions { transfusion-id: transfusion-id })
)

;; Get vital signs record
(define-read-only (get-vitals (vitals-id uint))
  (map-get? vital-signs { vitals-id: vitals-id })
)

;; Get reaction details
(define-read-only (get-reaction (reaction-id uint))
  (map-get? reactions { reaction-id: reaction-id })
)

;; Get intervention details
(define-read-only (get-intervention (intervention-id uint))
  (map-get? interventions { intervention-id: intervention-id })
)

;; Get staff authorization
(define-read-only (get-staff-auth (staff-address principal))
  (map-get? authorized-staff { staff-address: staff-address })
)

;; Get vitals count for transfusion
(define-read-only (get-vitals-count (transfusion-id uint))
  (ok (get count (default-to { count: u0 } (map-get? transfusion-vitals-count { transfusion-id: transfusion-id }))))
)

;; Get reaction type statistics
(define-read-only (get-reaction-type-stats (reaction-type (string-ascii 50)))
  (map-get? reaction-type-stats { reaction-type: reaction-type })
)

;; Get total transfusions
(define-read-only (get-total-transfusions)
  (ok (var-get total-transfusions))
)

;; Get total reactions
(define-read-only (get-total-reactions)
  (ok (var-get total-reactions))
)

;; Get total severe reactions
(define-read-only (get-total-severe-reactions)
  (ok (var-get total-severe-reactions))
)

;; Get current transfusion ID
(define-read-only (get-transfusion-count)
  (ok (var-get transfusion-id-nonce))
)

;; Get reaction rate (returns percentage * 100)
(define-read-only (get-reaction-rate)
  (let
    (
      (total-trans (var-get total-transfusions))
      (total-react (var-get total-reactions))
    )
    (if (is-eq total-trans u0)
      (ok u0)
      (ok (/ (* total-react u10000) total-trans))
    )
  )
)

