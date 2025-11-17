;; Ephemeris Quotation Registry Contract
;; This contract provides a decentralized ephemeris quotation registry for various market assets

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-DATA (err u101))
(define-constant ERR-UNKNOWN-SYMBOL (err u102))
(define-constant ERR-OUTDATED-DATA (err u103))
(define-constant ERR-DATA-VARIANCE (err u104))
(define-constant ERR-INVALID-PARAMETER (err u105))

;; Data variables
(define-data-var registry-custodian principal tx-sender)
(define-data-var latest-ephemeris-calibration uint u0)
(define-data-var maximum-quotation-obsolescence uint u3600) ;; Maximum age of data in seconds (1 hour)
(define-data-var divergence-boundary uint u1000) ;; 10% expressed as basis points (100 = 1%)

;; Validate function parameters
(define-private (validate-new-custodian (new-custodian principal))
  (is-eq tx-sender (var-get registry-custodian)))

;; Allow registry custodian to be changed
(define-public (set-registry-custodian (new-custodian principal))
  (begin
    (asserts! (validate-new-custodian new-custodian) ERR-NOT-AUTHORIZED)
    (ok (var-set registry-custodian new-custodian))))

;; Validate max quotation obsolescence
(define-private (validate-maximum-obsolescence (new-maximum-obsolescence uint))
  (and 
    (is-eq tx-sender (var-get registry-custodian))
    (> new-maximum-obsolescence u0)))

;; Allow setting max quotation obsolescence
(define-public (set-maximum-quotation-obsolescence (new-maximum-obsolescence uint))
  (begin
    (asserts! (validate-maximum-obsolescence new-maximum-obsolescence) ERR-INVALID-PARAMETER)
    (ok (var-set maximum-quotation-obsolescence new-maximum-obsolescence))))

;; Validate divergence boundary
(define-private (validate-divergence-boundary (new-boundary uint))
  (and 
    (is-eq tx-sender (var-get registry-custodian))
    (>= new-boundary u100)  ;; At least 1%
    (<= new-boundary u5000))) ;; At most 50%

;; Allow setting divergence boundary
(define-public (set-divergence-boundary (new-boundary uint))
  (begin
    (asserts! (validate-divergence-boundary new-boundary) ERR-INVALID-PARAMETER)
    (ok (var-set divergence-boundary new-boundary))))

;; Map to track authorized quotation contributors
(define-map sanctioned-contributors principal bool)

;; Validate contributor address
(define-private (validate-contributor (contributor principal))
  (and 
    (is-eq tx-sender (var-get registry-custodian))
    (not (is-eq contributor tx-sender)))) ;; Registry custodian is already a contributor

;; Add a quotation contributor
(define-public (add-contributor (contributor principal))
  (begin
    (asserts! (validate-contributor contributor) ERR-INVALID-PARAMETER)
    (ok (map-set sanctioned-contributors contributor true))))

;; Remove a quotation contributor
(define-public (remove-contributor (contributor principal))
  (begin
    (asserts! (and 
      (is-eq tx-sender (var-get registry-custodian))
      (not (is-eq contributor (var-get registry-custodian)))) ;; Can't remove registry custodian
      ERR-INVALID-PARAMETER)
    (ok (map-delete sanctioned-contributors contributor))))

;; Check if a principal is a sanctioned contributor
(define-read-only (is-sanctioned-contributor (contributor principal))
  (default-to false (map-get? sanctioned-contributors contributor)))

;; Ticker quotation structure
(define-map ticker-quotations
  { ticker: (string-ascii 24) }
  { 
    valuation: uint,          ;; Valuation in USD with 8 decimal places (e.g., 1 USD = 100000000)
    granularity: uint,        ;; Number of decimal places for the valuation
    latest-revision: uint,    ;; Block height of the latest revision
    latest-chronos: uint,     ;; UNIX timestamp of the latest revision
    contributor: principal    ;; Principal who provided the latest quotation revision
  }
)

;; Ticker quotation chronicle
(define-map quotation-chronicle
  { ticker: (string-ascii 24), revision-id: uint }
  {
    valuation: uint,
    chronos: uint,
    contributor: principal
  }
)

;; Current revision ID accumulator for each ticker
(define-map revision-accumulators { ticker: (string-ascii 24) } { accumulator: uint })

;; Validate ticker string
(define-private (validate-ticker (ticker (string-ascii 24)))
  (> (len ticker) u0))

;; Get current revision accumulator for a ticker
(define-read-only (get-revision-accumulator (ticker (string-ascii 24)))
  (default-to { accumulator: u0 } (map-get? revision-accumulators { ticker: ticker })))

;; Increment revision accumulator for a ticker
(define-private (increment-revision-accumulator (ticker (string-ascii 24)))
  (let ((current-accumulator (get accumulator (get-revision-accumulator ticker))))
    (map-set revision-accumulators 
      { ticker: ticker } 
      { accumulator: (+ u1 current-accumulator) })))

;; Validate quotation revision parameters
(define-private (validate-quotation-revision (ticker (string-ascii 24)) (valuation uint) (granularity uint))
  (and 
    (is-sanctioned-contributor tx-sender)
    (validate-ticker ticker)
    (> valuation u0)
    (<= granularity u18)))

;; Revise quotation for a ticker
(define-public (revise-quotation (ticker (string-ascii 24)) (valuation uint) (granularity uint))
  (let (
    (current-altitude block-height)
    (current-chronos (unwrap! (get-block-info? time current-altitude) ERR-INVALID-DATA))
    (current-quotation-record (map-get? ticker-quotations { ticker: ticker }))
    (revision-accumulator (get-revision-accumulator ticker))
  )
    ;; Check that parameters are valid
    (asserts! (validate-quotation-revision ticker valuation granularity) ERR-INVALID-PARAMETER)
    
    ;; Check for excessive quotation divergence if there's existing quotation
    (if (is-some current-quotation-record)
      (let (
        (existing-valuation (get valuation (unwrap-panic current-quotation-record)))
        (valuation-fluctuation-pct (calculate-valuation-fluctuation-percentage existing-valuation valuation))
      )
        ;; Only check divergence if both valuations have the same granularity representation
        (if (is-eq granularity (get granularity (unwrap-panic current-quotation-record)))
          (asserts! (< valuation-fluctuation-pct (var-get divergence-boundary)) ERR-DATA-VARIANCE)
          true) ;; Different granularity representations, skip the check
      )
      true) ;; No previous quotation, skip the check
    
    ;; Store the new quotation
    (map-set ticker-quotations
      { ticker: ticker }
      {
        valuation: valuation,
        granularity: granularity,
        latest-revision: current-altitude,
        latest-chronos: current-chronos,
        contributor: tx-sender
      }
    )
    
    ;; Record in quotation chronicle - accumulator has been validated
    (map-set quotation-chronicle
      { ticker: ticker, revision-id: (get accumulator revision-accumulator) }
      {
        valuation: valuation,
        chronos: current-chronos,
        contributor: tx-sender
      }
    )
    
    ;; Increment accumulator - ticker has been validated
    (increment-revision-accumulator ticker)
    
    ;; Update ephemeris chronos
    (var-set latest-ephemeris-calibration current-chronos)
    
    (ok valuation)
  )
)

;; Calculate the percentage fluctuation between two valuations (in basis points, 1% = 100)
(define-private (calculate-valuation-fluctuation-percentage (old-valuation uint) (new-valuation uint))
  (let (
    (valuation-differential (if (> new-valuation old-valuation) 
                   (- new-valuation old-valuation) 
                   (- old-valuation new-valuation)))
    (valuation-fluctuation-pct (/ (* valuation-differential u10000) old-valuation))
  )
    valuation-fluctuation-pct
  )
)

;; Get the latest quotation for a ticker
(define-read-only (get-quotation (ticker (string-ascii 24)))
  (let ((quotation-record (map-get? ticker-quotations { ticker: ticker })))
    (if (is-some quotation-record)
      (let (
        (quotation-metadata (unwrap-panic quotation-record))
        (current-chronos (unwrap! (get-block-info? time block-height) ERR-INVALID-DATA))
        (chronos-since-revision (- current-chronos (get latest-chronos quotation-metadata)))
      )
        ;; Check if quotation is obsolete
        (if (> chronos-since-revision (var-get maximum-quotation-obsolescence))
          ERR-OUTDATED-DATA
          (ok {
            valuation: (get valuation quotation-metadata),
            granularity: (get granularity quotation-metadata),
            latest-revision: (get latest-revision quotation-metadata),
            latest-chronos: (get latest-chronos quotation-metadata),
            contributor: (get contributor quotation-metadata)
          })
        )
      )
      ERR-UNKNOWN-SYMBOL
    )
  )
)

;; Get chronicle quotation for a ticker at a specific revision ID
(define-read-only (get-chronicle-quotation (ticker (string-ascii 24)) (revision-id uint))
  (let ((chronicle-record (map-get? quotation-chronicle { ticker: ticker, revision-id: revision-id })))
    (if (is-some chronicle-record)
      (ok (unwrap-panic chronicle-record))
      ERR-UNKNOWN-SYMBOL
    )
  )
)

;; Check if quotation is obsolete
(define-read-only (is-quotation-obsolete (ticker (string-ascii 24)))
  (let ((quotation-record (map-get? ticker-quotations { ticker: ticker })))
    (if (is-some quotation-record)
      (let (
        (quotation-metadata (unwrap-panic quotation-record))
        (current-altitude (get-block-info? time block-height))
      )
        (if (is-some current-altitude)
          (let (
            (current-chronos (unwrap-panic current-altitude))
            (chronos-since-revision (- current-chronos (get latest-chronos quotation-metadata)))
          )
            (> chronos-since-revision (var-get maximum-quotation-obsolescence))
          )
          true  ;; If we can't get the current chronos, consider the quotation obsolete
        )
      )
      true  ;; If no quotation exists, consider it obsolete
    )
  )
)

;; Get the latest ephemeris calibration chronos
(define-read-only (get-latest-ephemeris-calibration)
  (var-get latest-ephemeris-calibration))

;; Get count of chronicle quotations for a ticker
(define-read-only (get-quotation-chronicle-count (ticker (string-ascii 24)))
  (get accumulator (get-revision-accumulator ticker)))

;; Initialize contract
(define-private (initialize)
  (begin
    (var-set registry-custodian tx-sender)
    (map-set sanctioned-contributors tx-sender true)
    true))

;; Call initialize on contract deployment
(initialize)