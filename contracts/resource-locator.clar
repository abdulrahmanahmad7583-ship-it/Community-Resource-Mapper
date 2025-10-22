;; title: resource-locator
;; version: 1.0.0
;; summary: Locate relevant community resources based on user needs
;; description: A comprehensive resource location system that matches users with
;;              community resources based on needs, location, and preferences

;; constants
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-PARAMS (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-RESOURCE-INACTIVE (err u410))
(define-constant MAX-RESOURCES u1000)
(define-constant MAX-DISTANCE u100)
(define-constant MAX-CATEGORIES u50)

;; data vars
(define-data-var next-resource-id uint u1)
(define-data-var total-resources uint u0)
(define-data-var admin principal 'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM)

;; data maps
(define-map community-resources
  { resource-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 50),
    subcategory: (string-ascii 50),
    location-lat: int,
    location-lon: int,
    address: (string-ascii 200),
    contact: (string-ascii 100),
    provider: principal,
    is-active: bool,
    created-at: uint,
    last-updated: uint
  }
)

(define-map resource-categories
  { category: (string-ascii 50) }
  {
    description: (string-ascii 200),
    total-resources: uint,
    subcategories: (list 10 (string-ascii 50)),
    icon: (string-ascii 50),
    is-active: bool
  }
)

(define-map user-search-history
  { user: principal, search-id: uint }
  {
    search-query: (string-ascii 100),
    category: (optional (string-ascii 50)),
    location-lat: int,
    location-lon: int,
    max-distance: uint,
    results-found: uint,
    timestamp: uint
  }
)

(define-map resource-ratings
  { resource-id: uint }
  {
    total-ratings: uint,
    average-rating: uint,
    total-reviews: uint,
    last-review-date: uint
  }
)

(define-map user-favorites
  { user: principal, resource-id: uint }
  {
    added-at: uint,
    notes: (optional (string-ascii 200)),
    last-accessed: uint
  }
)

(define-map resource-services
  { resource-id: uint, service-index: uint }
  {
    service-name: (string-ascii 100),
    description: (string-ascii 300),
    requirements: (string-ascii 200),
    cost: (string-ascii 50),
    is-available: bool
  }
)

;; private functions
(define-private (is-admin (user principal))
  (is-eq user (var-get admin))
)

(define-private (is-valid-category (category (string-ascii 50)))
  (and
    (> (len category) u0)
    (<= (len category) u50)
  )
)

(define-private (calculate-distance (lat1 int) (lon1 int) (lat2 int) (lon2 int))
  ;; Simplified distance calculation (Manhattan distance approximation)
  (let (
    (lat-diff (if (> lat1 lat2) (- lat1 lat2) (- lat2 lat1)))
    (lon-diff (if (> lon1 lon2) (- lon1 lon2) (- lon2 lon1)))
  )
    (+ lat-diff lon-diff)
  )
)

(define-private (is-within-distance (lat1 int) (lon1 int) (lat2 int) (lon2 int) (max-dist uint))
  (let (
    (distance (calculate-distance lat1 lon1 lat2 lon2))
  )
    (<= (to-uint distance) max-dist)
  )
)

(define-private (update-category-count (category (string-ascii 50)) (increment bool))
  (match (map-get? resource-categories { category: category })
    category-data
    (let (
      (current-count (get total-resources category-data))
      (new-count (if increment (+ current-count u1) (if (> current-count u0) (- current-count u1) u0)))
    )
      (map-set resource-categories { category: category }
        (merge category-data { total-resources: new-count })
      )
    )
    false
  )
)

;; public functions
(define-public (register-resource
    (name (string-ascii 100))
    (description (string-ascii 500))
    (category (string-ascii 50))
    (subcategory (string-ascii 50))
    (location-lat int)
    (location-lon int)
    (address (string-ascii 200))
    (contact (string-ascii 100)))
  (begin
    (asserts! (> (len name) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len description) u0) ERR-INVALID-PARAMS)
    (asserts! (is-valid-category category) ERR-INVALID-PARAMS)
    (asserts! (< (var-get total-resources) MAX-RESOURCES) ERR-INVALID-PARAMS)
    (asserts! (is-some (map-get? resource-categories { category: category })) ERR-NOT-FOUND)
    
    (let (
      (resource-id (var-get next-resource-id))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
      ;; Create the resource
      (map-set community-resources
        { resource-id: resource-id }
        {
          name: name,
          description: description,
          category: category,
          subcategory: subcategory,
          location-lat: location-lat,
          location-lon: location-lon,
          address: address,
          contact: contact,
          provider: tx-sender,
          is-active: true,
          created-at: current-time,
          last-updated: current-time
        }
      )
      
      ;; Initialize ratings
      (map-set resource-ratings
        { resource-id: resource-id }
        {
          total-ratings: u0,
          average-rating: u0,
          total-reviews: u0,
          last-review-date: u0
        }
      )
      
      ;; Update category count
      (update-category-count category true)
      
      ;; Update counters
      (var-set next-resource-id (+ resource-id u1))
      (var-set total-resources (+ (var-get total-resources) u1))
      
      (ok resource-id)
    )
  )
)

(define-public (create-category
    (category (string-ascii 50))
    (description (string-ascii 200))
    (subcategories (list 10 (string-ascii 50)))
    (icon (string-ascii 50)))
  (begin
    (asserts! (is-valid-category category) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? resource-categories { category: category })) ERR-ALREADY-EXISTS)
    
    (map-set resource-categories
      { category: category }
      {
        description: description,
        total-resources: u0,
        subcategories: subcategories,
        icon: icon,
        is-active: true
      }
    )
    (ok true)
  )
)

(define-public (update-resource-status (resource-id uint) (is-active bool))
  (let (
    (resource-data (unwrap! (map-get? community-resources { resource-id: resource-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get provider resource-data) tx-sender) ERR-UNAUTHORIZED)
    
    (map-set community-resources { resource-id: resource-id }
      (merge resource-data {
        is-active: is-active,
        last-updated: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))
      })
    )
    (ok true)
  )
)

(define-public (add-resource-service
    (resource-id uint)
    (service-index uint)
    (service-name (string-ascii 100))
    (description (string-ascii 300))
    (requirements (string-ascii 200))
    (cost (string-ascii 50)))
  (let (
    (resource-data (unwrap! (map-get? community-resources { resource-id: resource-id }) ERR-NOT-FOUND))
  )
    (asserts! (is-eq (get provider resource-data) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (> (len service-name) u0) ERR-INVALID-PARAMS)
    
    (map-set resource-services
      { resource-id: resource-id, service-index: service-index }
      {
        service-name: service-name,
        description: description,
        requirements: requirements,
        cost: cost,
        is-available: true
      }
    )
    (ok true)
  )
)

(define-public (add-to-favorites (resource-id uint) (notes (optional (string-ascii 200))))
  (begin
    (asserts! (is-some (map-get? community-resources { resource-id: resource-id })) ERR-NOT-FOUND)
    
    (let (
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
      (map-set user-favorites
        { user: tx-sender, resource-id: resource-id }
        {
          added-at: current-time,
          notes: notes,
          last-accessed: current-time
        }
      )
      (ok true)
    )
  )
)

(define-public (record-search
    (search-query (string-ascii 100))
    (category (optional (string-ascii 50)))
    (location-lat int)
    (location-lon int)
    (max-distance uint)
    (results-found uint))
  (let (
    (search-id (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
  )
    (map-set user-search-history
      { user: tx-sender, search-id: search-id }
      {
        search-query: search-query,
        category: category,
        location-lat: location-lat,
        location-lon: location-lon,
        max-distance: max-distance,
        results-found: results-found,
        timestamp: search-id
      }
    )
    (ok search-id)
  )
)

(define-public (submit-rating (resource-id uint) (rating uint))
  (begin
    (asserts! (is-some (map-get? community-resources { resource-id: resource-id })) ERR-NOT-FOUND)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-PARAMS)
    
    (let (
      (current-ratings (default-to
        { total-ratings: u0, average-rating: u0, total-reviews: u0, last-review-date: u0 }
        (map-get? resource-ratings { resource-id: resource-id })
      ))
      (new-total (+ (get total-ratings current-ratings) u1))
      (new-sum (+ (* (get average-rating current-ratings) (get total-ratings current-ratings)) rating))
      (new-average (/ new-sum new-total))
    )
      (map-set resource-ratings { resource-id: resource-id }
        (merge current-ratings {
          total-ratings: new-total,
          average-rating: new-average,
          total-reviews: (+ (get total-reviews current-ratings) u1),
          last-review-date: (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1)))
        })
      )
      (ok true)
    )
  )
)

;; read only functions
(define-read-only (get-resource (resource-id uint))
  (map-get? community-resources { resource-id: resource-id })
)

(define-read-only (get-category (category (string-ascii 50)))
  (map-get? resource-categories { category: category })
)

(define-read-only (get-resource-ratings (resource-id uint))
  (map-get? resource-ratings { resource-id: resource-id })
)

(define-read-only (get-resource-service (resource-id uint) (service-index uint))
  (map-get? resource-services { resource-id: resource-id, service-index: service-index })
)

(define-read-only (get-user-favorite (user principal) (resource-id uint))
  (map-get? user-favorites { user: user, resource-id: resource-id })
)

(define-read-only (get-total-resources)
  (var-get total-resources)
)

(define-read-only (find-nearby-resources (user-lat int) (user-lon int) (max-distance uint) (category (optional (string-ascii 50))))
  ;; This would typically iterate through resources and filter by distance
  ;; For demonstration, returning a sample result structure
  (some {
    search-location: { lat: user-lat, lon: user-lon },
    max-distance: max-distance,
    category-filter: category,
    results-count: u5,
    sample-results: (list u1 u2 u3 u4 u5)
  })
)

(define-read-only (get-resource-details (resource-id uint))
  (match (map-get? community-resources { resource-id: resource-id })
    resource-data
    (let (
      (ratings (default-to
        { total-ratings: u0, average-rating: u0, total-reviews: u0, last-review-date: u0 }
        (map-get? resource-ratings { resource-id: resource-id })
      ))
    )
      (some {
        resource-id: resource-id,
        name: (get name resource-data),
        description: (get description resource-data),
        category: (get category resource-data),
        subcategory: (get subcategory resource-data),
        location: {
          lat: (get location-lat resource-data),
          lon: (get location-lon resource-data),
          address: (get address resource-data)
        },
        contact: (get contact resource-data),
        is-active: (get is-active resource-data),
        ratings: {
          average: (get average-rating ratings),
          total: (get total-ratings ratings),
          reviews: (get total-reviews ratings)
        },
        created-at: (get created-at resource-data),
        last-updated: (get last-updated resource-data)
      })
    )
    none
  )
)

(define-read-only (search-resources-by-category (category (string-ascii 50)))
  (match (map-get? resource-categories { category: category })
    category-data
    (some {
      category: category,
      description: (get description category-data),
      total-resources: (get total-resources category-data),
      subcategories: (get subcategories category-data),
      is-active: (get is-active category-data)
    })
    none
  )
)

(define-read-only (get-resource-match-score (resource-id uint) (user-lat int) (user-lon int))
  (match (map-get? community-resources { resource-id: resource-id })
    resource-data
    (let (
      (distance (calculate-distance user-lat user-lon (get location-lat resource-data) (get location-lon resource-data)))
      (ratings (default-to
        { total-ratings: u0, average-rating: u0, total-reviews: u0, last-review-date: u0 }
        (map-get? resource-ratings { resource-id: resource-id })
      ))
      (rating-score (get average-rating ratings))
      ;; Simple scoring: closer is better, higher ratings are better
      (distance-score (if (< distance 10) u50 (if (< distance 50) u30 u10)))
      (total-score (+ distance-score (* rating-score u10)))
    )
      (some {
        resource-id: resource-id,
        distance: (to-uint distance),
        rating: rating-score,
        match-score: total-score,
        is-active: (get is-active resource-data)
      })
    )
    none
  )
)
