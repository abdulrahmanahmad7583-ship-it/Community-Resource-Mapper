;; title: availability-tracker
;; version: 1.0.0
;; summary: Track resource availability and wait times in real-time
;; description: A comprehensive availability management system that monitors resource
;;              capacity, manages queues, and provides real-time status updates

;; constants
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-PARAMS (err u400))
(define-constant ERR-CAPACITY-EXCEEDED (err u409))
(define-constant ERR-ALREADY-RESERVED (err u410))
(define-constant ERR-NOT-AVAILABLE (err u411))
(define-constant MAX-CAPACITY u1000)
(define-constant MAX-QUEUE-SIZE u100)

;; data vars
(define-data-var next-reservation-id uint u1)
(define-data-var total-reservations uint u0)
(define-data-var admin principal 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; data maps
(define-map resource-availability
  { resource-id: uint }
  {
    current-capacity: uint,
    max-capacity: uint,
    is-available: bool,
    queue-length: uint,
    average-wait-time: uint,
    last-updated: uint,
    status: (string-ascii 20)
  }
)

(define-map availability-schedule
  { resource-id: uint, day-of-week: uint }
  {
    opening-time: uint,
    closing-time: uint,
    is-open: bool,
    capacity-limit: uint,
    notes: (optional (string-ascii 200))
  }
)

(define-map resource-reservations
  { reservation-id: uint }
  {
    resource-id: uint,
    user: principal,
    reservation-time: uint,
    duration: uint,
    status: (string-ascii 20),
    check-in-time: (optional uint),
    check-out-time: (optional uint),
    notes: (optional (string-ascii 200))
  }
)

(define-map queue-positions
  { resource-id: uint, user: principal }
  {
    position: uint,
    join-time: uint,
    estimated-wait: uint,
    priority: uint,
    status: (string-ascii 20)
  }
)

(define-map usage-history
  { resource-id: uint, timestamp: uint }
  {
    users-served: uint,
    capacity-used: uint,
    average-duration: uint,
    peak-usage-time: uint,
    total-wait-time: uint
  }
)

(define-map real-time-status
  { resource-id: uint }
  {
    current-users: uint,
    available-spots: uint,
    next-available-slot: uint,
    current-wait-estimate: uint,
    status-message: (string-ascii 100),
    last-check-in: uint
  }
)

;; private functions
(define-private (is-admin (user principal))
  (is-eq user (var-get admin))
)

(define-private (calculate-wait-time (queue-length uint) (average-service-time uint))
  (* queue-length average-service-time)
)

(define-private (update-availability-status (resource-id uint))
  (match (map-get? resource-availability { resource-id: resource-id })
    availability
    (let (
      (current-capacity (get current-capacity availability))
      (max-capacity (get max-capacity availability))
      (available-spots (if (> max-capacity current-capacity) (- max-capacity current-capacity) u0))
      (is-full (>= current-capacity max-capacity))
      (status (if is-full "full" (if (> available-spots u5) "available" "limited")))
    )
      (map-set resource-availability { resource-id: resource-id }
        (merge availability {
          status: status,
          last-updated: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))
        })
      )
      true
    )
    false
  )
)

(define-private (calculate-estimated-wait (queue-position uint) (avg-wait uint))
  (* queue-position avg-wait)
)

(define-private (is-within-operating-hours (resource-id uint) (current-time uint) (day-of-week uint))
  (match (map-get? availability-schedule { resource-id: resource-id, day-of-week: day-of-week })
    schedule
    (let (
      (opening (get opening-time schedule))
      (closing (get closing-time schedule))
    )
      (and
        (>= current-time opening)
        (<= current-time closing)
        (get is-open schedule)
      )
    )
    false
  )
)

;; public functions
(define-public (initialize-resource-availability
    (resource-id uint)
    (max-capacity uint)
    (average-wait-time uint))
  (begin
    (asserts! (> max-capacity u0) ERR-INVALID-PARAMS)
    (asserts! (<= max-capacity MAX-CAPACITY) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? resource-availability { resource-id: resource-id })) ERR-ALREADY-RESERVED)
    
    (map-set resource-availability
      { resource-id: resource-id }
      {
        current-capacity: u0,
        max-capacity: max-capacity,
        is-available: true,
        queue-length: u0,
        average-wait-time: average-wait-time,
        last-updated: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))),
        status: "available"
      }
    )
    
    (map-set real-time-status
      { resource-id: resource-id }
      {
        current-users: u0,
        available-spots: max-capacity,
        next-available-slot: u0,
        current-wait-estimate: u0,
        status-message: "Resource is available",
        last-check-in: u0
      }
    )
    (ok true)
  )
)

(define-public (update-capacity
    (resource-id uint)
    (current-capacity uint))
  (let (
    (availability (unwrap! (map-get? resource-availability { resource-id: resource-id }) ERR-NOT-FOUND))
  )
    (asserts! (<= current-capacity (get max-capacity availability)) ERR-CAPACITY-EXCEEDED)
    
    (map-set resource-availability { resource-id: resource-id }
      (merge availability {
        current-capacity: current-capacity,
        last-updated: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))
      })
    )
    
    ;; Update real-time status
    (match (map-get? real-time-status { resource-id: resource-id })
      status
      (let (
        (available-spots (- (get max-capacity availability) current-capacity))
      )
        (map-set real-time-status { resource-id: resource-id }
          (merge status {
            current-users: current-capacity,
            available-spots: available-spots
          })
        )
      )
      true
    )
    
    (update-availability-status resource-id)
    (ok true)
  )
)

(define-public (set-schedule
    (resource-id uint)
    (day-of-week uint)
    (opening-time uint)
    (closing-time uint)
    (capacity-limit uint)
    (notes (optional (string-ascii 200))))
  (begin
    (asserts! (and (>= day-of-week u0) (<= day-of-week u6)) ERR-INVALID-PARAMS)
    (asserts! (< opening-time closing-time) ERR-INVALID-PARAMS)
    (asserts! (> capacity-limit u0) ERR-INVALID-PARAMS)
    
    (map-set availability-schedule
      { resource-id: resource-id, day-of-week: day-of-week }
      {
        opening-time: opening-time,
        closing-time: closing-time,
        is-open: true,
        capacity-limit: capacity-limit,
        notes: notes
      }
    )
    (ok true)
  )
)

(define-public (create-reservation
    (resource-id uint)
    (reservation-time uint)
    (duration uint)
    (notes (optional (string-ascii 200))))
  (let (
    (availability (unwrap! (map-get? resource-availability { resource-id: resource-id }) ERR-NOT-FOUND))
    (reservation-id (var-get next-reservation-id))
  )
    (asserts! (get is-available availability) ERR-NOT-AVAILABLE)
    (asserts! (< (get current-capacity availability) (get max-capacity availability)) ERR-CAPACITY-EXCEEDED)
    (asserts! (> duration u0) ERR-INVALID-PARAMS)
    
    (map-set resource-reservations
      { reservation-id: reservation-id }
      {
        resource-id: resource-id,
        user: tx-sender,
        reservation-time: reservation-time,
        duration: duration,
        status: "confirmed",
        check-in-time: none,
        check-out-time: none,
        notes: notes
      }
    )
    
    (var-set next-reservation-id (+ reservation-id u1))
    (var-set total-reservations (+ (var-get total-reservations) u1))
    (ok reservation-id)
  )
)

(define-public (check-in (reservation-id uint))
  (let (
    (reservation (unwrap! (map-get? resource-reservations { reservation-id: reservation-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get user reservation) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status reservation) "confirmed") ERR-INVALID-PARAMS)
    
    (map-set resource-reservations { reservation-id: reservation-id }
      (merge reservation {
        status: "checked-in",
        check-in-time: (some (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      })
    )
    (ok true)
  )
)

(define-public (check-out (reservation-id uint))
  (let (
    (reservation (unwrap! (map-get? resource-reservations { reservation-id: reservation-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get user reservation) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status reservation) "checked-in") ERR-INVALID-PARAMS)
    
    (map-set resource-reservations { reservation-id: reservation-id }
      (merge reservation {
        status: "completed",
        check-out-time: (some (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      })
    )
    (ok true)
  )
)

(define-public (join-queue
    (resource-id uint)
    (priority uint))
  (let (
    (availability (unwrap! (map-get? resource-availability { resource-id: resource-id }) ERR-NOT-FOUND))
    (current-queue-length (get queue-length availability))
  )
    (asserts! (< current-queue-length MAX-QUEUE-SIZE) ERR-CAPACITY-EXCEEDED)
    (asserts! (and (>= priority u1) (<= priority u5)) ERR-INVALID-PARAMS)
    
    (let (
      (position (+ current-queue-length u1))
      (estimated-wait (calculate-estimated-wait position (get average-wait-time availability)))
    )
      (map-set queue-positions
        { resource-id: resource-id, user: tx-sender }
        {
          position: position,
          join-time: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))),
          estimated-wait: estimated-wait,
          priority: priority,
          status: "waiting"
        }
      )
      
      (map-set resource-availability { resource-id: resource-id }
        (merge availability {
          queue-length: position,
          last-updated: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))
        })
      )
      (ok position)
    )
  )
)

(define-public (record-usage-stats
    (resource-id uint)
    (users-served uint)
    (capacity-used uint)
    (average-duration uint))
  (let (
    (timestamp (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    (map-set usage-history
      { resource-id: resource-id, timestamp: timestamp }
      {
        users-served: users-served,
        capacity-used: capacity-used,
        average-duration: average-duration,
        peak-usage-time: timestamp,
        total-wait-time: u0
      }
    )
    (ok true)
  )
)

;; read only functions
(define-read-only (get-availability (resource-id uint))
  (map-get? resource-availability { resource-id: resource-id })
)

(define-read-only (get-schedule (resource-id uint) (day-of-week uint))
  (map-get? availability-schedule { resource-id: resource-id, day-of-week: day-of-week })
)

(define-read-only (get-reservation (reservation-id uint))
  (map-get? resource-reservations { reservation-id: reservation-id })
)

(define-read-only (get-queue-position (resource-id uint) (user principal))
  (map-get? queue-positions { resource-id: resource-id, user: user })
)

(define-read-only (get-real-time-status (resource-id uint))
  (map-get? real-time-status { resource-id: resource-id })
)

(define-read-only (get-usage-history (resource-id uint) (timestamp uint))
  (map-get? usage-history { resource-id: resource-id, timestamp: timestamp })
)

(define-read-only (check-availability-now (resource-id uint))
  (match (map-get? resource-availability { resource-id: resource-id })
    availability
    (let (
      (current (get current-capacity availability))
      (maximum (get max-capacity availability))
      (available-spots (if (> maximum current) (- maximum current) u0))
      (queue-len (get queue-length availability))
      (wait-time (calculate-wait-time queue-len (get average-wait-time availability)))
    )
      (some {
        is-available: (get is-available availability),
        current-capacity: current,
        max-capacity: maximum,
        available-spots: available-spots,
        queue-length: queue-len,
        estimated-wait-time: wait-time,
        status: (get status availability),
        recommendation: (if (> available-spots u0) "Available now" "Join queue or try later")
      })
    )
    none
  )
)

(define-read-only (get-weekly-schedule (resource-id uint))
  (some {
    resource-id: resource-id,
    monday: (map-get? availability-schedule { resource-id: resource-id, day-of-week: u0 }),
    tuesday: (map-get? availability-schedule { resource-id: resource-id, day-of-week: u1 }),
    wednesday: (map-get? availability-schedule { resource-id: resource-id, day-of-week: u2 }),
    thursday: (map-get? availability-schedule { resource-id: resource-id, day-of-week: u3 }),
    friday: (map-get? availability-schedule { resource-id: resource-id, day-of-week: u4 }),
    saturday: (map-get? availability-schedule { resource-id: resource-id, day-of-week: u5 }),
    sunday: (map-get? availability-schedule { resource-id: resource-id, day-of-week: u6 })
  })
)

(define-read-only (predict-best-time (resource-id uint))
  (match (map-get? resource-availability { resource-id: resource-id })
    availability
    (some {
      resource-id: resource-id,
      current-status: (get status availability),
      best-time-recommendation: "Early morning or late afternoon",
      average-wait: (get average-wait-time availability),
      current-queue: (get queue-length availability),
      tips: "Weekdays typically have shorter wait times than weekends"
    })
    none
  )
)

(define-read-only (get-capacity-utilization (resource-id uint))
  (match (map-get? resource-availability { resource-id: resource-id })
    availability
    (let (
      (current (get current-capacity availability))
      (maximum (get max-capacity availability))
      (utilization (if (> maximum u0) (/ (* current u100) maximum) u0))
      (efficiency-level (if (> utilization u80) "high" (if (> utilization u50) "medium" "low")))
    )
      (some {
        resource-id: resource-id,
        current-capacity: current,
        max-capacity: maximum,
        utilization-percentage: utilization,
        efficiency-level: efficiency-level,
        status: (get status availability)
      })
    )
    none
  )
)

(define-read-only (get-total-reservations)
  (var-get total-reservations)
)
