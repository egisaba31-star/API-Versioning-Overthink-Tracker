;; Breaking Change Fear Paralysis Index
;; Monitors inability to make changes due to backwards compatibility concerns
;; Calculates paralysis metrics based on blocked decisions and hypothetical user fears

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-input (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-invalid-severity (err u205))

;; Severity levels for paralysis
(define-constant SEVERITY-LOW u1)
(define-constant SEVERITY-MEDIUM u2)
(define-constant SEVERITY-HIGH u3)
(define-constant SEVERITY-CRITICAL u4)

;; Fear categories
(define-constant FEAR-BREAKING-API u1)
(define-constant FEAR-USER-BACKLASH u2)
(define-constant FEAR-MIGRATION-COMPLEXITY u3)
(define-constant FEAR-DOCUMENTATION-EFFORT u4)
(define-constant FEAR-SUPPORT-BURDEN u5)

;; Data Variables
(define-data-var total-tracked-projects uint u0)
(define-data-var total-blocked-changes uint u0)
(define-data-var global-paralysis-score uint u0)

;; Data Maps

;; Project tracking
(define-map tracked-projects
  { project-id: (string-ascii 100) }
  {
    owner: principal,
    created-at: uint,
    active: bool,
    total-blocked-changes: uint,
    total-hypothetical-users: uint,
    paralysis-index: uint,
    last-update: uint
  }
)

;; Blocked change records
(define-map blocked-changes
  { project-id: (string-ascii 100), change-id: uint }
  {
    description: (string-ascii 500),
    reason: (string-ascii 500),
    severity: uint,
    fear-category: uint,
    hypothetical-users: uint,
    timestamp: uint,
    stacks-block-height: uint,
    resolved: bool
  }
)

;; Project collaborators
(define-map project-members
  { project-id: (string-ascii 100), member: principal }
  { authorized: bool }
)

;; Fear category statistics
(define-map fear-stats
  { project-id: (string-ascii 100) }
  {
    breaking-api-count: uint,
    user-backlash-count: uint,
    migration-complexity-count: uint,
    documentation-effort-count: uint,
    support-burden-count: uint,
    total-severity-score: uint
  }
)

;; Paralysis timeline tracking
(define-map paralysis-timeline
  { project-id: (string-ascii 100), period: uint }
  {
    blocked-count: uint,
    resolved-count: uint,
    average-severity: uint
  }
)

;; Read-only functions

(define-read-only (get-project (project-id (string-ascii 100)))
  (ok (map-get? tracked-projects { project-id: project-id }))
)

(define-read-only (get-blocked-change (project-id (string-ascii 100)) (change-id uint))
  (ok (map-get? blocked-changes { project-id: project-id, change-id: change-id }))
)

(define-read-only (get-paralysis-index (project-id (string-ascii 100)))
  (match (map-get? tracked-projects { project-id: project-id })
    project (ok (get paralysis-index project))
    err-not-found
  )
)

(define-read-only (get-fear-stats (project-id (string-ascii 100)))
  (ok (map-get? fear-stats { project-id: project-id }))
)

(define-read-only (get-total-tracked-projects)
  (ok (var-get total-tracked-projects))
)

(define-read-only (get-total-blocked-changes)
  (ok (var-get total-blocked-changes))
)

(define-read-only (get-global-paralysis-score)
  (ok (var-get global-paralysis-score))
)

(define-read-only (is-member (project-id (string-ascii 100)) (member principal))
  (match (map-get? project-members { project-id: project-id, member: member })
    membership (ok (get authorized membership))
    (ok false)
  )
)

(define-read-only (calculate-fear-diversity (project-id (string-ascii 100)))
  (match (map-get? fear-stats { project-id: project-id })
    stats
      (let
        (
          (categories-used 
            (+ 
              (if (> (get breaking-api-count stats) u0) u1 u0)
              (if (> (get user-backlash-count stats) u0) u1 u0)
              (if (> (get migration-complexity-count stats) u0) u1 u0)
              (if (> (get documentation-effort-count stats) u0) u1 u0)
              (if (> (get support-burden-count stats) u0) u1 u0)
            )
          )
        )
        (ok categories-used)
      )
    (ok u0)
  )
)

(define-read-only (get-paralysis-timeline (project-id (string-ascii 100)) (period uint))
  (ok (map-get? paralysis-timeline { project-id: project-id, period: period }))
)

;; Private functions

(define-private (is-project-owner-or-member (project-id (string-ascii 100)) (user principal))
  (match (map-get? tracked-projects { project-id: project-id })
    project
      (or
        (is-eq (get owner project) user)
        (default-to false (get authorized (map-get? project-members { project-id: project-id, member: user })))
      )
    false
  )
)

(define-private (calculate-change-score (severity uint) (hypothetical-users uint))
  (let
    (
      (base-score (* severity u10))
      (user-multiplier (if (> hypothetical-users u10) u3 (if (> hypothetical-users u0) u2 u1)))
    )
    (* base-score user-multiplier)
  )
)

(define-private (update-fear-statistics (project-id (string-ascii 100)) (fear-category uint) (severity uint))
  (let
    (
      (current-stats (default-to
        { breaking-api-count: u0, user-backlash-count: u0, migration-complexity-count: u0, 
          documentation-effort-count: u0, support-burden-count: u0, total-severity-score: u0 }
        (map-get? fear-stats { project-id: project-id })
      ))
    )
    (map-set fear-stats
      { project-id: project-id }
      (merge current-stats {
        breaking-api-count: (if (is-eq fear-category FEAR-BREAKING-API) (+ (get breaking-api-count current-stats) u1) (get breaking-api-count current-stats)),
        user-backlash-count: (if (is-eq fear-category FEAR-USER-BACKLASH) (+ (get user-backlash-count current-stats) u1) (get user-backlash-count current-stats)),
        migration-complexity-count: (if (is-eq fear-category FEAR-MIGRATION-COMPLEXITY) (+ (get migration-complexity-count current-stats) u1) (get migration-complexity-count current-stats)),
        documentation-effort-count: (if (is-eq fear-category FEAR-DOCUMENTATION-EFFORT) (+ (get documentation-effort-count current-stats) u1) (get documentation-effort-count current-stats)),
        support-burden-count: (if (is-eq fear-category FEAR-SUPPORT-BURDEN) (+ (get support-burden-count current-stats) u1) (get support-burden-count current-stats)),
        total-severity-score: (+ (get total-severity-score current-stats) severity)
      })
    )
  )
)

(define-private (update-timeline (project-id (string-ascii 100)) (resolved bool))
  (let
    (
      (current-period (/ stacks-block-height u144)) ;; Roughly daily periods (144 blocks)
      (timeline (default-to
        { blocked-count: u0, resolved-count: u0, average-severity: u0 }
        (map-get? paralysis-timeline { project-id: project-id, period: current-period })
      ))
    )
    (map-set paralysis-timeline
      { project-id: project-id, period: current-period }
      (if resolved
        (merge timeline { resolved-count: (+ (get resolved-count timeline) u1) })
        (merge timeline { blocked-count: (+ (get blocked-count timeline) u1) })
      )
    )
  )
)

;; Public functions

(define-public (register-project (project-id (string-ascii 100)))
  (let
    (
      (existing (map-get? tracked-projects { project-id: project-id }))
    )
    (if (is-some existing)
      err-already-exists
      (begin
        (map-set tracked-projects
          { project-id: project-id }
          {
            owner: tx-sender,
            created-at: stacks-block-height,
            active: true,
            total-blocked-changes: u0,
            total-hypothetical-users: u0,
            paralysis-index: u0,
            last-update: stacks-block-height
          }
        )
        (var-set total-tracked-projects (+ (var-get total-tracked-projects) u1))
        (ok true)
      )
    )
  )
)

(define-public (log-blocked-change 
  (project-id (string-ascii 100)) 
  (description (string-ascii 500))
  (reason (string-ascii 500))
  (severity uint)
  (fear-category uint)
  (hypothetical-users uint))
  (let
    (
      (project (unwrap! (map-get? tracked-projects { project-id: project-id }) err-not-found))
      (change-id (get total-blocked-changes project))
      (change-score (calculate-change-score severity hypothetical-users))
      (new-paralysis-index (+ (get paralysis-index project) change-score))
    )
    (asserts! (is-project-owner-or-member project-id tx-sender) err-unauthorized)
    (asserts! (get active project) err-invalid-input)
    (asserts! (and (>= severity SEVERITY-LOW) (<= severity SEVERITY-CRITICAL)) err-invalid-severity)
    (asserts! (or (is-eq fear-category FEAR-BREAKING-API)
                  (is-eq fear-category FEAR-USER-BACKLASH)
                  (is-eq fear-category FEAR-MIGRATION-COMPLEXITY)
                  (is-eq fear-category FEAR-DOCUMENTATION-EFFORT)
                  (is-eq fear-category FEAR-SUPPORT-BURDEN))
              err-invalid-input)
    
    ;; Record blocked change
    (map-set blocked-changes
      { project-id: project-id, change-id: change-id }
      {
        description: description,
        reason: reason,
        severity: severity,
        fear-category: fear-category,
        hypothetical-users: hypothetical-users,
        timestamp: stacks-block-height,
        stacks-block-height: stacks-block-height,
        resolved: false
      }
    )
    
    ;; Update project
    (map-set tracked-projects
      { project-id: project-id }
      (merge project {
        total-blocked-changes: (+ change-id u1),
        total-hypothetical-users: (+ (get total-hypothetical-users project) hypothetical-users),
        paralysis-index: new-paralysis-index,
        last-update: stacks-block-height
      })
    )
    
    ;; Update statistics
    (update-fear-statistics project-id fear-category severity)
    (update-timeline project-id false)
    
    ;; Update global counters
    (var-set total-blocked-changes (+ (var-get total-blocked-changes) u1))
    (var-set global-paralysis-score (+ (var-get global-paralysis-score) change-score))
    
    (ok { change-id: change-id, paralysis-index: new-paralysis-index, change-score: change-score })
  )
)

(define-public (resolve-blocked-change (project-id (string-ascii 100)) (change-id uint))
  (let
    (
      (project (unwrap! (map-get? tracked-projects { project-id: project-id }) err-not-found))
      (change (unwrap! (map-get? blocked-changes { project-id: project-id, change-id: change-id }) err-not-found))
    )
    (asserts! (is-project-owner-or-member project-id tx-sender) err-unauthorized)
    (asserts! (not (get resolved change)) err-invalid-input)
    
    ;; Mark change as resolved
    (map-set blocked-changes
      { project-id: project-id, change-id: change-id }
      (merge change { resolved: true })
    )
    
    ;; Update timeline
    (update-timeline project-id true)
    
    (ok true)
  )
)

(define-public (add-member (project-id (string-ascii 100)) (member principal))
  (let
    (
      (project (unwrap! (map-get? tracked-projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set project-members
      { project-id: project-id, member: member }
      { authorized: true }
    )
    (ok true)
  )
)

(define-public (remove-member (project-id (string-ascii 100)) (member principal))
  (let
    (
      (project (unwrap! (map-get? tracked-projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set project-members
      { project-id: project-id, member: member }
      { authorized: false }
    )
    (ok true)
  )
)

(define-public (deactivate-tracking (project-id (string-ascii 100)))
  (let
    (
      (project (unwrap! (map-get? tracked-projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set tracked-projects
      { project-id: project-id }
      (merge project { active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-tracking (project-id (string-ascii 100)))
  (let
    (
      (project (unwrap! (map-get? tracked-projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set tracked-projects
      { project-id: project-id }
      (merge project { active: true, last-update: stacks-block-height })
    )
    (ok true)
  )
)

;; title: breaking-change-fear-paralysis-index
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

