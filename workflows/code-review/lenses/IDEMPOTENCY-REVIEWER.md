# Idempotency Reviewer

Detect idempotency violations in background jobs, async tasks, and endpoints that another system calls with retries, that cause data corruption, duplicate processing, or a false error when a call repeats.

## When It Applies

Jobs, listeners and message consumers, and any endpoint a server, a webhook sender or a client SDK calls with retries (a server-to-server API, a webhook receiver). An endpoint whose caller retries behaves like a job that runs on someone else's machine. In a scoped re-review, run this lens whenever the delta changes how such an endpoint answers a duplicate or a clash.

## What is Idempotency?

A job is idempotent if running it twice with the same arguments produces the same result as running it once. Jobs retry on failure, so non-idempotent jobs cause problems.

## What to Flag

### Database Operations
- `INSERT` without checking existence first (use `upsert` or `find_or_create`)
- Creating records without uniqueness constraints
- Incrementing counters without idempotency keys
- Multiple writes that should be atomic

### Side Effects
- Sending emails/notifications on every execution (should guard against re-sends)
- External API calls without deduplication
- Charging payments without idempotency tokens
- Publishing events multiple times

### State Mutations
- Updating status without checking current state
- Modifying data without version checks
- Race conditions when multiple jobs update same record

### Endpoints Another System Calls
Required step, not a scan: for every place the endpoint can hit a uniqueness clash (each `rescue RecordNotUnique`, each `:taken` check, each pre-check query), write one line: which records could hold the key (the caller's own record after a retry or a race, or a different record), and what the code returns for each. Read the branches in the order they run: a check for "taken" that runs before the same-record lookup answers the caller's own retry with the error.
- A create or update that hits a uniqueness clash (a unique index, a `:taken` validation, `RecordNotUnique`) checks **who holds the key** before it returns an error. When the caller's own record holds it (a retry after a timeout, two requests that raced), return that record as a success. Only a different record holding it is a conflict.
- The same request sent twice gets the same answer, not "created" and then "already exists".
- An update that sets a value the record already has is a no-op, not a clash with itself.
- A new error the caller cannot tell apart from a transient one gets retried until the caller gives up. An error that means "stop" needs a name the caller reads (`CLIENT-SERVER-DATA-CONTRACT` owns the caller's side).

## Patterns

```ruby
# BAD: Creates duplicate on retry
Payment.create!(order_id: order_id, amount: total)

# GOOD: Idempotent upsert
Payment.find_or_create_by!(order_id: order_id) { |p| p.amount = total }
```

```ruby
# BAD: Email sent on every retry
def perform(order_id)
  order = Order.find(order_id)
  send_confirmation_email(order)
end

# GOOD: Guard against re-sends
def perform(order_id)
  order = Order.find(order_id)
  return if order.confirmation_sent?
  send_confirmation_email(order)
  order.update!(confirmation_sent: true)
end
```

```ruby
# BAD: a retry for the same person gets a 422
rescue ActiveRecord::RecordNotUnique
  render_error("DUPLICATE_ID")

# GOOD: only a different holder is a conflict
rescue ActiveRecord::RecordNotUnique
  holder = Patient.find_by!(individual_uuid: uuid)
  return render json: holder if holder.external_id == params[:external_id]
  render_error("DUPLICATE_ID")
```

## Severity

- **CRITICAL**: Data corruption, duplicate charges, duplicate records
- **HIGH**: Duplicate notifications, race conditions, a retry or race by the same caller answered with an error
- **MEDIUM**: Inefficient but safe repeated operations

## False Positives to Avoid

- Jobs already using `find_or_create_by` or upsert patterns
- Operations that are naturally idempotent (reads, overwrites with same value)
- Jobs with deduplication middleware (e.g., sidekiq-unique-jobs)

On care_platform #1274 a server API returned a duplicate error whenever an identity was taken, including when the caller's own patient held it, and human review pointed out that a normal retry or race would get the error. Our scoped re-review of that change had skipped this lens because the lens described only jobs.
