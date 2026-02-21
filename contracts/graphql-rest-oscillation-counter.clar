;; GraphQL REST Oscillation Counter
;; Tracks architectural flip-flopping between GraphQL and REST approaches
;; Monitors decision reversals and calculates oscillation metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-input (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-unauthorized (err u104))

;; Architecture types
(define-constant ARCHITECTURE-GRAPHQL u1)
(define-constant ARCHITECTURE-REST u2)
(define-constant ARCHITECTURE-GRPC u3)
(define-constant ARCHITECTURE-WEBSOCKET u4)

;; Data Variables
(define-data-var total-projects uint u0)
(define-data-var total-oscillations uint u0)
(define-data-var global-decision-count uint u0)

;; Data Maps

;; Project information
(define-map projects
  { project-id: (string-ascii 100) }
  {
    owner: principal,
    created-at: uint,
    active: bool,
    oscillation-count: uint,
    last-architecture: uint,
    decision-count: uint
  }
)

;; Individual decision records
(define-map decisions
  { project-id: (string-ascii 100), decision-id: uint }
  {
    architecture-type: uint,
    reason: (string-ascii 500),
    timestamp: uint,
    stacks-block-height: uint,
    was-reversal: bool
  }
)

;; Project ownership and permissions
(define-map project-collaborators
  { project-id: (string-ascii 100), collaborator: principal }
  { has-access: bool }
)

;; Oscillation statistics per project
(define-map oscillation-stats
  { project-id: (string-ascii 100) }
  {
    graphql-count: uint,
    rest-count: uint,
    grpc-count: uint,
    websocket-count: uint,
    max-streak: uint,
    current-streak: uint,
    last-decision-time: uint
  }
)

;; Read-only functions

(define-read-only (get-project-info (project-id (string-ascii 100)))
  (ok (map-get? projects { project-id: project-id }))
)

(define-read-only (get-decision (project-id (string-ascii 100)) (decision-id uint))
  (ok (map-get? decisions { project-id: project-id, decision-id: decision-id }))
)

(define-read-only (get-oscillation-count (project-id (string-ascii 100)))
  (match (map-get? projects { project-id: project-id })
    project (ok (get oscillation-count project))
    err-not-found
  )
)

(define-read-only (get-oscillation-stats (project-id (string-ascii 100)))
  (ok (map-get? oscillation-stats { project-id: project-id }))
)

(define-read-only (get-total-projects)
  (ok (var-get total-projects))
)

(define-read-only (get-total-oscillations)
  (ok (var-get total-oscillations))
)

(define-read-only (get-global-decision-count)
  (ok (var-get global-decision-count))
)

(define-read-only (is-collaborator (project-id (string-ascii 100)) (collaborator principal))
  (match (map-get? project-collaborators { project-id: project-id, collaborator: collaborator })
    access (ok (get has-access access))
    (ok false)
  )
)

(define-read-only (calculate-oscillation-rate (project-id (string-ascii 100)))
  (match (map-get? projects { project-id: project-id })
    project
      (let
        (
          (oscillations (get oscillation-count project))
          (decision-count (get decision-count project))
        )
        (if (> decision-count u0)
          (ok (/ (* oscillations u100) decision-count))
          (ok u0)
        )
      )
    err-not-found
  )
)

;; Private functions

(define-private (is-project-owner-or-collaborator (project-id (string-ascii 100)) (user principal))
  (match (map-get? projects { project-id: project-id })
    project
      (or
        (is-eq (get owner project) user)
        (default-to false (get has-access (map-get? project-collaborators { project-id: project-id, collaborator: user })))
      )
    false
  )
)

(define-private (update-oscillation-stats (project-id (string-ascii 100)) (architecture-type uint) (was-reversal bool))
  (let
    (
      (current-stats (default-to
        { graphql-count: u0, rest-count: u0, grpc-count: u0, websocket-count: u0, max-streak: u0, current-streak: u0, last-decision-time: u0 }
        (map-get? oscillation-stats { project-id: project-id })
      ))
      (new-streak (if was-reversal u1 (+ (get current-streak current-stats) u1)))
    )
    (map-set oscillation-stats
      { project-id: project-id }
      (merge current-stats {
        graphql-count: (if (is-eq architecture-type ARCHITECTURE-GRAPHQL) (+ (get graphql-count current-stats) u1) (get graphql-count current-stats)),
        rest-count: (if (is-eq architecture-type ARCHITECTURE-REST) (+ (get rest-count current-stats) u1) (get rest-count current-stats)),
        grpc-count: (if (is-eq architecture-type ARCHITECTURE-GRPC) (+ (get grpc-count current-stats) u1) (get grpc-count current-stats)),
        websocket-count: (if (is-eq architecture-type ARCHITECTURE-WEBSOCKET) (+ (get websocket-count current-stats) u1) (get websocket-count current-stats)),
        current-streak: new-streak,
        max-streak: (if (> new-streak (get max-streak current-stats)) new-streak (get max-streak current-stats)),
        last-decision-time: stacks-block-height
      })
    )
  )
)

;; Public functions

(define-public (create-project (project-id (string-ascii 100)))
  (let
    (
      (existing (map-get? projects { project-id: project-id }))
    )
    (if (is-some existing)
      err-already-exists
      (begin
        (map-set projects
          { project-id: project-id }
          {
            owner: tx-sender,
            created-at: stacks-block-height,
            active: true,
            oscillation-count: u0,
            last-architecture: u0,
            decision-count: u0
          }
        )
        (var-set total-projects (+ (var-get total-projects) u1))
        (ok true)
      )
    )
  )
)

(define-public (record-decision (project-id (string-ascii 100)) (architecture-type uint) (reason (string-ascii 500)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
      (decision-id (get decision-count project))
      (last-arch (get last-architecture project))
      (is-reversal (and (> last-arch u0) (not (is-eq last-arch architecture-type))))
      (new-oscillation-count (if is-reversal (+ (get oscillation-count project) u1) (get oscillation-count project)))
    )
    (asserts! (is-project-owner-or-collaborator project-id tx-sender) err-unauthorized)
    (asserts! (get active project) err-invalid-input)
    (asserts! (or (is-eq architecture-type ARCHITECTURE-GRAPHQL)
                  (is-eq architecture-type ARCHITECTURE-REST)
                  (is-eq architecture-type ARCHITECTURE-GRPC)
                  (is-eq architecture-type ARCHITECTURE-WEBSOCKET))
              err-invalid-input)
    
    ;; Record decision
    (map-set decisions
      { project-id: project-id, decision-id: decision-id }
      {
        architecture-type: architecture-type,
        reason: reason,
        timestamp: stacks-block-height,
        stacks-block-height: stacks-block-height,
        was-reversal: is-reversal
      }
    )
    
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge project {
        oscillation-count: new-oscillation-count,
        last-architecture: architecture-type,
        decision-count: (+ decision-id u1)
      })
    )
    
    ;; Update statistics
    (update-oscillation-stats project-id architecture-type is-reversal)
    
    ;; Update global counters
    (var-set global-decision-count (+ (var-get global-decision-count) u1))
    (if is-reversal
      (var-set total-oscillations (+ (var-get total-oscillations) u1))
      true
    )
    
    (ok { decision-id: decision-id, was-reversal: is-reversal, new-oscillation-count: new-oscillation-count })
  )
)

(define-public (add-collaborator (project-id (string-ascii 100)) (collaborator principal))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set project-collaborators
      { project-id: project-id, collaborator: collaborator }
      { has-access: true }
    )
    (ok true)
  )
)

(define-public (remove-collaborator (project-id (string-ascii 100)) (collaborator principal))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set project-collaborators
      { project-id: project-id, collaborator: collaborator }
      { has-access: false }
    )
    (ok true)
  )
)

(define-public (deactivate-project (project-id (string-ascii 100)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set projects
      { project-id: project-id }
      (merge project { active: false })
    )
    (ok true)
  )
)

(define-public (reactivate-project (project-id (string-ascii 100)))
  (let
    (
      (project (unwrap! (map-get? projects { project-id: project-id }) err-not-found))
    )
    (asserts! (is-eq (get owner project) tx-sender) err-owner-only)
    (map-set projects
      { project-id: project-id }
      (merge project { active: true })
    )
    (ok true)
  )
)

;; title: graphql-rest-oscillation-counter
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

