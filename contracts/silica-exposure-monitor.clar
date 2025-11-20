;; Silica Exposure Monitor Smart Contract
;; Conduct air sampling, monitor dust levels, track worker exposure, implement controls, and prevent occupational lung disease

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-exposure-limit-exceeded (err u105))

;; OSHA PEL for silica (micrograms per cubic meter, 8-hour TWA)
(define-constant osha-pel-limit u50)
(define-constant action-level u25)

;; Data Variables
(define-data-var sample-id-nonce uint u0)
(define-data-var worker-id-nonce uint u0)
(define-data-var control-id-nonce uint u0)
(define-data-var screening-id-nonce uint u0)

;; Data Maps

;; Air sampling data
(define-map air-samples
    uint
    {
        location: (string-ascii 100),
        timestamp: uint,
        particulate-concentration: uint, ;; micrograms per cubic meter
        silica-percentage: uint, ;; percentage * 100 (e.g., 3500 = 35%)
        sampling-duration: uint, ;; minutes
        sampler-id: (string-ascii 50),
        equipment-calibration-date: uint,
        analyzed-by: principal,
        notes: (string-ascii 200)
    }
)

;; Worker profiles and exposure tracking
(define-map workers
    uint
    {
        worker-address: principal,
        name: (string-ascii 100),
        employee-id: (string-ascii 50),
        job-title: (string-ascii 100),
        hire-date: uint,
        total-exposure-dose: uint, ;; cumulative exposure in ug/m3-hours
        last-exposure-date: uint,
        respirator-fit-test-date: uint,
        respirator-type: (string-ascii 50),
        medical-clearance: bool,
        active: bool
    }
)

;; Worker exposure records
(define-map exposure-records
    {worker-id: uint, record-id: uint}
    {
        exposure-date: uint,
        shift-duration: uint, ;; hours
        area-concentration: uint, ;; ug/m3
        calculated-dose: uint, ;; ug/m3-hours
        ppe-worn: bool,
        work-area: (string-ascii 100),
        activities: (string-ascii 200),
        recorded-by: principal
    }
)

;; Engineering and administrative controls
(define-map safety-controls
    uint
    {
        control-type: (string-ascii 50), ;; "engineering", "administrative", "ppe"
        description: (string-ascii 200),
        implementation-date: uint,
        effectiveness-rating: uint, ;; 1-10 scale
        maintenance-schedule: uint, ;; days between maintenance
        last-maintenance: uint,
        responsible-party: principal,
        status: (string-ascii 20) ;; "active", "inactive", "maintenance"
    }
)

;; Health screening records
(define-map health-screenings
    uint
    {
        worker-id: uint,
        screening-date: uint,
        screening-type: (string-ascii 50), ;; "baseline", "annual", "termination"
        chest-xray-result: (string-ascii 100),
        spirometry-result: (string-ascii 100),
        physician-notes: (string-ascii 200),
        follow-up-required: bool,
        next-screening-date: uint,
        examined-by: (string-ascii 100)
    }
)

;; Tracking maps
(define-map worker-record-count uint uint)
(define-map sample-location-index {location: (string-ascii 100)} (list 100 uint))
(define-map authorized-personnel principal bool)

;; Authorization Functions

(define-public (add-authorized-personnel (person principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-personnel person true))
    )
)

(define-public (remove-authorized-personnel (person principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-delete authorized-personnel person))
    )
)

(define-read-only (is-authorized (person principal))
    (or 
        (is-eq person contract-owner)
        (default-to false (map-get? authorized-personnel person))
    )
)

;; Air Sampling Functions

(define-public (record-air-sample 
    (location (string-ascii 100))
    (particulate-concentration uint)
    (silica-percentage uint)
    (sampling-duration uint)
    (sampler-id (string-ascii 50))
    (equipment-calibration-date uint)
    (notes (string-ascii 200)))
    (let
        (
            (sample-id (+ (var-get sample-id-nonce) u1))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (> sampling-duration u0) err-invalid-input)
        (asserts! (<= silica-percentage u10000) err-invalid-input)
        
        (map-set air-samples sample-id
            {
                location: location,
                timestamp: block-height,
                particulate-concentration: particulate-concentration,
                silica-percentage: silica-percentage,
                sampling-duration: sampling-duration,
                sampler-id: sampler-id,
                equipment-calibration-date: equipment-calibration-date,
                analyzed-by: tx-sender,
                notes: notes
            }
        )
        (var-set sample-id-nonce sample-id)
        (ok sample-id)
    )
)

(define-read-only (get-air-sample (sample-id uint))
    (ok (map-get? air-samples sample-id))
)

;; Worker Management Functions

(define-public (register-worker
    (worker-address principal)
    (name (string-ascii 100))
    (employee-id (string-ascii 50))
    (job-title (string-ascii 100))
    (hire-date uint)
    (respirator-type (string-ascii 50)))
    (let
        (
            (worker-id (+ (var-get worker-id-nonce) u1))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        
        (map-set workers worker-id
            {
                worker-address: worker-address,
                name: name,
                employee-id: employee-id,
                job-title: job-title,
                hire-date: hire-date,
                total-exposure-dose: u0,
                last-exposure-date: u0,
                respirator-fit-test-date: u0,
                respirator-type: respirator-type,
                medical-clearance: false,
                active: true
            }
        )
        (map-set worker-record-count worker-id u0)
        (var-set worker-id-nonce worker-id)
        (ok worker-id)
    )
)

(define-public (update-worker-medical-status
    (worker-id uint)
    (medical-clearance bool)
    (fit-test-date uint))
    (let
        (
            (worker-data (unwrap! (map-get? workers worker-id) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        
        (map-set workers worker-id
            (merge worker-data {
                medical-clearance: medical-clearance,
                respirator-fit-test-date: fit-test-date
            })
        )
        (ok true)
    )
)

(define-read-only (get-worker (worker-id uint))
    (ok (map-get? workers worker-id))
)

;; Exposure Tracking Functions

(define-public (record-worker-exposure
    (worker-id uint)
    (shift-duration uint)
    (area-concentration uint)
    (ppe-worn bool)
    (work-area (string-ascii 100))
    (activities (string-ascii 200)))
    (let
        (
            (worker-data (unwrap! (map-get? workers worker-id) err-not-found))
            (record-count (default-to u0 (map-get? worker-record-count worker-id)))
            (calculated-dose (* area-concentration shift-duration))
            (new-total-dose (+ (get total-exposure-dose worker-data) calculated-dose))
            (new-record-id (+ record-count u1))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (get active worker-data) err-invalid-input)
        
        ;; Check if exposure exceeds action level
        (if (> area-concentration action-level)
            (begin
                (print {event: "action-level-exceeded", worker-id: worker-id, concentration: area-concentration})
                true
            )
            true
        )
        
        ;; Check if exposure exceeds PEL
        (if (> area-concentration osha-pel-limit)
            (begin
                (print {event: "pel-exceeded", worker-id: worker-id, concentration: area-concentration})
                true
            )
            true
        )
        
        (map-set exposure-records {worker-id: worker-id, record-id: new-record-id}
            {
                exposure-date: block-height,
                shift-duration: shift-duration,
                area-concentration: area-concentration,
                calculated-dose: calculated-dose,
                ppe-worn: ppe-worn,
                work-area: work-area,
                activities: activities,
                recorded-by: tx-sender
            }
        )
        
        (map-set workers worker-id
            (merge worker-data {
                total-exposure-dose: new-total-dose,
                last-exposure-date: block-height
            })
        )
        
        (map-set worker-record-count worker-id new-record-id)
        (ok new-record-id)
    )
)

(define-read-only (get-worker-exposure-record (worker-id uint) (record-id uint))
    (ok (map-get? exposure-records {worker-id: worker-id, record-id: record-id}))
)

(define-read-only (get-worker-record-count (worker-id uint))
    (ok (default-to u0 (map-get? worker-record-count worker-id)))
)

;; Safety Controls Functions

(define-public (implement-safety-control
    (control-type (string-ascii 50))
    (description (string-ascii 200))
    (effectiveness-rating uint)
    (maintenance-schedule uint))
    (let
        (
            (control-id (+ (var-get control-id-nonce) u1))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (<= effectiveness-rating u10) err-invalid-input)
        
        (map-set safety-controls control-id
            {
                control-type: control-type,
                description: description,
                implementation-date: block-height,
                effectiveness-rating: effectiveness-rating,
                maintenance-schedule: maintenance-schedule,
                last-maintenance: block-height,
                responsible-party: tx-sender,
                status: "active"
            }
        )
        (var-set control-id-nonce control-id)
        (ok control-id)
    )
)

(define-public (update-control-maintenance (control-id uint))
    (let
        (
            (control-data (unwrap! (map-get? safety-controls control-id) err-not-found))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        
        (map-set safety-controls control-id
            (merge control-data {
                last-maintenance: block-height
            })
        )
        (ok true)
    )
)

(define-read-only (get-safety-control (control-id uint))
    (ok (map-get? safety-controls control-id))
)

;; Health Screening Functions

(define-public (record-health-screening
    (worker-id uint)
    (screening-type (string-ascii 50))
    (chest-xray-result (string-ascii 100))
    (spirometry-result (string-ascii 100))
    (physician-notes (string-ascii 200))
    (follow-up-required bool)
    (next-screening-date uint)
    (examined-by (string-ascii 100)))
    (let
        (
            (screening-id (+ (var-get screening-id-nonce) u1))
        )
        (asserts! (is-authorized tx-sender) err-unauthorized)
        (asserts! (is-some (map-get? workers worker-id)) err-not-found)
        
        (map-set health-screenings screening-id
            {
                worker-id: worker-id,
                screening-date: block-height,
                screening-type: screening-type,
                chest-xray-result: chest-xray-result,
                spirometry-result: spirometry-result,
                physician-notes: physician-notes,
                follow-up-required: follow-up-required,
                next-screening-date: next-screening-date,
                examined-by: examined-by
            }
        )
        (var-set screening-id-nonce screening-id)
        (ok screening-id)
    )
)

(define-read-only (get-health-screening (screening-id uint))
    (ok (map-get? health-screenings screening-id))
)

;; Utility and Query Functions

(define-read-only (calculate-time-weighted-average (concentration uint) (duration uint) (total-shift-hours uint))
    (if (is-eq total-shift-hours u0)
        (ok u0)
        (ok (/ (* concentration duration) total-shift-hours))
    )
)

(define-read-only (is-exposure-compliant (concentration uint))
    (ok (<= concentration osha-pel-limit))
)

(define-read-only (get-contract-owner)
    (ok contract-owner)
)

(define-read-only (get-total-samples)
    (ok (var-get sample-id-nonce))
)

(define-read-only (get-total-workers)
    (ok (var-get worker-id-nonce))
)

(define-read-only (get-total-controls)
    (ok (var-get control-id-nonce))
)

(define-read-only (get-total-screenings)
    (ok (var-get screening-id-nonce))
)

