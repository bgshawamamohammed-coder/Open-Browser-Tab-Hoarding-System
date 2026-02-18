;; Learning Intention Preservation Layer
;; Maintains the integrity of learning aspirations through browser tab preservation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-priority (err u105))
(define-constant err-invalid-status (err u106))

;; Tab status constants
(define-constant status-active u1)
(define-constant status-in-progress u2)
(define-constant status-read u3)
(define-constant status-archived u4)
(define-constant status-suspended u5)

;; Priority levels
(define-constant priority-critical u5)
(define-constant priority-high u4)
(define-constant priority-medium u3)
(define-constant priority-low u2)
(define-constant priority-minimal u1)

;; Category constants
(define-constant category-tutorial u1)
(define-constant category-documentation u2)
(define-constant category-article u3)
(define-constant category-reference u4)
(define-constant category-inspiration u5)
(define-constant category-stackoverflow u6)

;; Data Variables
(define-data-var tab-counter uint u0)
(define-data-var total-active-tabs uint u0)
(define-data-var total-archived-tabs uint u0)

;; Data Maps
(define-map tabs
    { tab-id: uint }
    {
        owner: principal,
        url: (string-ascii 256),
        title: (string-utf8 128),
        category: uint,
        intention: (string-utf8 256),
        priority: uint,
        status: uint,
        created-at: uint,
        last-updated: uint,
        times-accessed: uint,
        window-id: uint
    }
)

(define-map user-tabs
    { owner: principal, tab-id: uint }
    { active: bool }
)

(define-map user-tab-count
    { owner: principal }
    { count: uint }
)

(define-map category-stats
    { owner: principal, category: uint }
    { count: uint }
)

(define-map priority-queue
    { priority: uint, owner: principal }
    { tab-ids: (list 100 uint) }
)

;; Private Functions
(define-private (is-valid-priority (priority uint))
    (and (>= priority priority-minimal) (<= priority priority-critical))
)

(define-private (is-valid-status (status uint))
    (and (>= status status-active) (<= status status-suspended))
)

(define-private (is-valid-category (category uint))
    (and (>= category category-tutorial) (<= category category-stackoverflow))
)

(define-private (increment-category-count (owner principal) (category uint))
    (let
        (
            (current-stats (default-to { count: u0 } (map-get? category-stats { owner: owner, category: category })))
        )
        (map-set category-stats
            { owner: owner, category: category }
            { count: (+ (get count current-stats) u1) }
        )
    )
)

(define-private (decrement-category-count (owner principal) (category uint))
    (let
        (
            (current-stats (default-to { count: u0 } (map-get? category-stats { owner: owner, category: category })))
        )
        (if (> (get count current-stats) u0)
            (map-set category-stats
                { owner: owner, category: category }
                { count: (- (get count current-stats) u1) }
            )
            true
        )
    )
)

;; Public Functions

;; Register a new tab with full metadata
(define-public (register-tab
    (url (string-ascii 256))
    (title (string-utf8 128))
    (category uint)
    (intention (string-utf8 256))
    (priority uint)
    (window-id uint)
    )
    (let
        (
            (tab-id (+ (var-get tab-counter) u1))
            (owner tx-sender)
            (current-count (default-to { count: u0 } (map-get? user-tab-count { owner: owner })))
        )
        (asserts! (is-valid-category category) err-invalid-input)
        (asserts! (is-valid-priority priority) err-invalid-priority)
        
        (map-set tabs
            { tab-id: tab-id }
            {
                owner: owner,
                url: url,
                title: title,
                category: category,
                intention: intention,
                priority: priority,
                status: status-active,
                created-at: burn-block-height,
                last-updated: burn-block-height,
                times-accessed: u0,
                window-id: window-id
            }
        )
        
        (map-set user-tabs
            { owner: owner, tab-id: tab-id }
            { active: true }
        )
        
        (map-set user-tab-count
            { owner: owner }
            { count: (+ (get count current-count) u1) }
        )
        
        (increment-category-count owner category)
        (var-set tab-counter tab-id)
        (var-set total-active-tabs (+ (var-get total-active-tabs) u1))
        
        (ok tab-id)
    )
)

;; Update tab priority
(define-public (update-priority (tab-id uint) (new-priority uint))
    (let
        (
            (tab (unwrap! (map-get? tabs { tab-id: tab-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner tab)) err-unauthorized)
        (asserts! (is-valid-priority new-priority) err-invalid-priority)
        
        (map-set tabs
            { tab-id: tab-id }
            (merge tab { priority: new-priority, last-updated: burn-block-height })
        )
        (ok true)
    )
)

;; Update tab status
(define-public (update-status (tab-id uint) (new-status uint))
    (let
        (
            (tab (unwrap! (map-get? tabs { tab-id: tab-id }) err-not-found))
            (old-status (get status tab))
        )
        (asserts! (is-eq tx-sender (get owner tab)) err-unauthorized)
        (asserts! (is-valid-status new-status) err-invalid-status)
        
        ;; Update active/archived counts
        (if (and (is-eq old-status status-active) (is-eq new-status status-archived))
            (begin
                (var-set total-active-tabs (- (var-get total-active-tabs) u1))
                (var-set total-archived-tabs (+ (var-get total-archived-tabs) u1))
            )
            (if (and (is-eq old-status status-archived) (is-eq new-status status-active))
                (begin
                    (var-set total-active-tabs (+ (var-get total-active-tabs) u1))
                    (var-set total-archived-tabs (- (var-get total-archived-tabs) u1))
                )
                true
            )
        )
        
        (map-set tabs
            { tab-id: tab-id }
            (merge tab { status: new-status, last-updated: burn-block-height })
        )
        (ok true)
    )
)

;; Increment access counter for a tab
(define-public (record-access (tab-id uint))
    (let
        (
            (tab (unwrap! (map-get? tabs { tab-id: tab-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner tab)) err-unauthorized)
        
        (map-set tabs
            { tab-id: tab-id }
            (merge tab {
                times-accessed: (+ (get times-accessed tab) u1),
                last-updated: burn-block-height
            })
        )
        (ok true)
    )
)

;; Update tab intention
(define-public (update-intention (tab-id uint) (new-intention (string-utf8 256)))
    (let
        (
            (tab (unwrap! (map-get? tabs { tab-id: tab-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner tab)) err-unauthorized)
        
        (map-set tabs
            { tab-id: tab-id }
            (merge tab { intention: new-intention, last-updated: burn-block-height })
        )
        (ok true)
    )
)

;; Archive a tab
(define-public (archive-tab (tab-id uint))
    (update-status tab-id status-archived)
)

;; Suspend a tab
(define-public (suspend-tab (tab-id uint))
    (update-status tab-id status-suspended)
)

;; Reactivate a tab
(define-public (reactivate-tab (tab-id uint))
    (update-status tab-id status-active)
)

;; Read-only Functions

;; Get tab details
(define-read-only (get-tab (tab-id uint))
    (ok (map-get? tabs { tab-id: tab-id }))
)

;; Get tab age in blocks
(define-read-only (get-tab-age (tab-id uint))
    (match (map-get? tabs { tab-id: tab-id })
        tab (ok (- burn-block-height (get created-at tab)))
        err-not-found
    )
)

;; Check if user owns tab
(define-read-only (is-tab-owner (tab-id uint) (user principal))
    (match (map-get? tabs { tab-id: tab-id })
        tab (ok (is-eq user (get owner tab)))
        (ok false)
    )
)

;; Get user's total tab count
(define-read-only (get-user-tab-count (user principal))
    (ok (default-to { count: u0 } (map-get? user-tab-count { owner: user })))
)

;; Get category statistics for user
(define-read-only (get-category-stats (user principal) (category uint))
    (ok (default-to { count: u0 } (map-get? category-stats { owner: user, category: category })))
)

;; Get total active tabs across all users
(define-read-only (get-total-active-tabs)
    (ok (var-get total-active-tabs))
)

;; Get total archived tabs
(define-read-only (get-total-archived-tabs)
    (ok (var-get total-archived-tabs))
)

;; Get current tab counter
(define-read-only (get-tab-counter)
    (ok (var-get tab-counter))
)

;; title: learning-intention-preservation-layer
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

