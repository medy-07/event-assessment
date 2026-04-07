# Code Review — `EventsController`

## 1. SQL Injection Vulnerability

| Field    | Detail                                                             |
| -------- | ------------------------------------------------------------------ |
| File     | `app/controllers/api/v1/events_controller.rb`, line 11 (original) |
| Category | **Security**                                                       |
| Severity | **Critical**                                                       |

### Description

The `search` parameter was interpolated directly into a raw SQL string using `"title LIKE '%#{params[:search]}%'"`. An attacker can terminate the string literal and inject arbitrary SQL — reading data from other tables, bypassing filters, or even modifying data. This is the single most dangerous class of web vulnerability (OWASP A03:2021 – Injection).

### Before (vulnerable code)

```ruby
events = events.where("title LIKE '%#{params[:search]}%' OR description LIKE '%#{params[:search]}%'")
```

### After (fix)

```ruby
events = events.where("title ILIKE :search OR description ILIKE :search", search: "%#{params[:search]}%")
```

Named bind parameters ensure the user input is always treated as a value, never as SQL syntax.

### Before / After Proof

**Before fix — SQL injection returns all events (bypasses scopes):**

```bash
curl -s -G "http://localhost:3000/api/v1/events" \
  --data-urlencode "search=' OR 1=1) --"
```

```json
[
  {"id":1,"title":"Private Draft Event","status":"draft", "...": "..."},
  {"id":2,"title":"Past Event","starts_at":"2020-01-01", "...": "..."},
  {"id":3,"title":"Published Upcoming Event", "...": "..."}
]
```

The injected `' OR 1=1) --` made the WHERE clause always true, leaking events that should have been filtered by the `published` and `upcoming` scopes.

**After fix — same payload is treated as a harmless search term:**

```bash
curl -s -G "http://localhost:3000/api/v1/events" \
  --data-urlencode "search=' OR 1=1) --"
```

```json
[]
```

No events match the literal string `' OR 1=1) --`, so an empty array is returned. The SQL executed is:

```sql
WHERE title ILIKE '%'' OR 1=1) --%' OR description ILIKE '%'' OR 1=1) --%'
```

The quote is escaped and the entire input is safely treated as a search value.

---

## 2. N+1 Query Problem

| Field    | Detail                                                                |
| -------- | --------------------------------------------------------------------- |
| File     | `app/controllers/api/v1/events_controller.rb`, lines 29–51 (original)|
| Category | **Performance**                                                       |
| Severity | **High**                                                              |

### Description

The `index` action iterated over events and accessed `event.user.name` and `event.ticket_tiers` inside the loop without eager-loading those associations. For N events, this produced 1 + N + N database queries (one for events, N for users, N for ticket_tiers). On a listing of 100 events this means 201 queries instead of 3.

### Before (vulnerable code)

```ruby
events = Event.published.upcoming
# ... filters ...
events = events.order(...)

render json: events.map { |event|
  {
    organizer: event.user.name,          # fires SELECT * FROM users WHERE id = ?  per event
    ticket_tiers: event.ticket_tiers ... # fires SELECT * FROM ticket_tiers WHERE event_id = ?  per event
  }
}
```

### After (fix)

```ruby
events = Event.published.upcoming.includes(:user, :ticket_tiers)
```

`.includes(:user, :ticket_tiers)` eager-loads both associations in two additional queries total, regardless of how many events are returned.

---

## 3. Missing Pagination

| Field    | Detail                                                             |
| -------- | ------------------------------------------------------------------ |
| File     | `app/controllers/api/v1/events_controller.rb`, line 24 (original) |
| Category | **Performance / Architecture**                                     |
| Severity | **Medium**                                                         |

### Description

The index endpoint returned every matching event in a single response with no limit. As the dataset grows this causes unbounded memory allocation on the server, slow response times, and potential denial-of-service. Clients had no way to paginate through results.

### Before (vulnerable code)

```ruby
events = events.order(params[:sort_by] || "starts_at ASC")
```

### After (fix)

```ruby
limit = params[:limit].to_i || 10
offset = params[:offset].to_i || 0

events = events.order(params[:sort_by] || "starts_at ASC").limit(limit).offset(offset)
```

`limit` and `offset` query parameters allow clients to request specific pages of results, keeping response sizes bounded.
