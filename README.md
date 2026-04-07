# EventNest — Event Ticketing Platform API

A Rails 7 API-only application for managing events, ticket sales, and orders.

## Quick Setup (Docker — Recommended)

```bash
# Clone and enter the repo
git clone <repo-url> && cd eventnest

# Start the app and database
docker-compose up --build

# In a separate terminal, set up the database
docker-compose exec web rails db:create db:migrate db:seed

# Run the test suite
docker-compose exec web bundle exec rspec

# The API is now running at http://localhost:3000
```

## Manual Setup (without Docker)

Requires: Ruby 3.2+, PostgreSQL 15+, Bundler

```bash
# Run the setup script (installs deps, sets up DB, configures git hooks)
chmod +x bin/setup
./bin/setup

# Or do it manually:
bundle install
git config core.hooksPath .git-hooks
rails db:create db:migrate db:seed
bundle exec rspec
rails server
```

## AI Tool Conversation Tracking

**This repository is configured to automatically capture your AI coding tool conversation history with each git commit.** This includes conversations from Claude Code, Cursor, Aider, Continue.dev, Cody, Cline, and Windsurf.

This is part of the Ajackus evaluation process. We evaluate how you collaborate with AI tools — your prompting strategy, how you break down problems, and how you review AI suggestions. The captured conversations help us understand your workflow.

**How it works:**
- A pre-commit git hook runs automatically before each commit
- It copies conversation files from AI tool directories (e.g., `.claude/`, `.cursor/`) into `.ai-conversations/`
- These files are staged and included in your commit
- You don't need to do anything — it happens automatically

**What's captured:** Only AI tool conversation logs stored in the project directory. No system files, browsing history, or anything outside this repository.

**If you prefer a tool that doesn't store local conversations** (like browser-based ChatGPT), the screen recording will capture your interactions instead. No additional action needed from you.

## Seed Data

The seed file creates:
- 2 organizers (priya@eventnest.dev, rahul@eventnest.dev)
- 3 attendees (ananya@example.com, vikram@example.com, sneha@example.com)
- 5 events (3 published upcoming, 1 draft, 1 past)
- Multiple ticket tiers per event (some sold out)
- 4 sample orders with payments

All user passwords are: `password123`

## Authentication

Register or login to get a JWT token:

```bash
# Login as an attendee
curl -X POST http://localhost:3000/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"ananya@example.com","password":"password123"}'

# Use the returned token
curl -H "Authorization: Bearer <token>" http://localhost:3000/api/v1/events
```

## API Endpoints

### Auth
- `POST /api/v1/auth/register` — Create account
- `POST /api/v1/auth/login` — Sign in, get JWT

### Events
- `GET /api/v1/events` — List published upcoming events (public)
- `GET /api/v1/events/:id` — Event details (public)
- `POST /api/v1/events` — Create event (authenticated)
- `PUT /api/v1/events/:id` — Update event (authenticated)
- `DELETE /api/v1/events/:id` — Delete event (authenticated)

### Ticket Tiers
- `GET /api/v1/events/:event_id/ticket_tiers` — List tiers (public)
- `POST /api/v1/events/:event_id/ticket_tiers` — Create tier (authenticated)
- `PUT /api/v1/events/:event_id/ticket_tiers/:id` — Update tier (authenticated)
- `DELETE /api/v1/events/:event_id/ticket_tiers/:id` — Delete tier (authenticated)

### Orders
- `GET /api/v1/orders` — List orders (authenticated)
- `GET /api/v1/orders/:id` — Order details (authenticated)
- `POST /api/v1/orders` — Create order (authenticated)
- `POST /api/v1/orders/:id/cancel` — Cancel order (authenticated)

## What Was Completed

### Bugs Fixed (`EventsController`)

1. **SQL Injection (Critical)** — Replaced raw string interpolation in the `search` query with parameterized bind variables. Verified with before/after curl proof (see `review.md`).
2. **N+1 Query (High)** — Added `.includes(:user, :ticket_tiers)` to the events index query, reducing 1+N+N queries down to 3.
3. **Missing Pagination (Medium)** — Added `limit`/`offset` params to bound response size and prevent unbounded queries.
4. **Authorization on Update/Delete (High)** — Scoped `update` and `destroy` to `current_user.events` so only the event organizer can modify or delete their own events.

### Feature Added

5. **Bookmarks** — Full feature with model, migration (unique constraint on `user_id + event_id`), controller, routes, and tests:
   - Attendees can create/remove bookmarks on events
   - Organizers can view bookmark counts for their own events
   - Authorization enforced per role, duplicate bookmarks return 422

### Test Coverage

- Events controller: SQL injection prevention, N+1 query count, pagination, authorization
- Bookmarks controller: happy paths for create/delete/index, duplicates, unauthorized access
- Bookmark model: uniqueness validation at model and database level

---

## What I Would Do Next

Three issues were identified during review but not yet fixed due to time constraints:

### Issue 1 — Broken Access Control on Orders (Critical)

**File:** `app/controllers/api/v1/orders_controller.rb`, lines 6 and 21

The `index` action returns `Order.all` — every user sees every order in the system. The `show` action uses `Order.find(params[:id])` with no ownership check, and `cancel` does the same. Any authenticated user can view or cancel any other user's order.

**How I would fix it:** Scope all order queries to `current_user.orders`. For `index`: `current_user.orders.order(created_at: :desc)`. For `show` and `cancel`: `current_user.orders.find_by(id: params[:id])` with a 404 response when nil. Add tests for an attendee trying to view/cancel another user's order.

### Issue 2 — Race Condition in Ticket Reservation (High)

**File:** `app/models/ticket_tier.rb`, `reserve_tickets!` method

The `reserve_tickets!` method reads `available_quantity`, checks it, then increments `sold_count` and saves — a classic TOCTOU (time-of-check-time-of-use) race. Two concurrent orders for the last ticket can both pass the check, overselling inventory.

**How I would fix it:** Use a database-level atomic update with an optimistic locking approach:

```ruby
def reserve_tickets!(count)
  rows = self.class.where(id: id)
    .where("quantity - sold_count >= ?", count)
    .update_all("sold_count = sold_count + #{count.to_i}")
  raise "Not enough tickets available" if rows == 0
  reload
end
```

This makes the read-check-write a single atomic SQL statement — no two transactions can oversell. Add a test that simulates concurrent reservations (e.g., using threads or `ActiveRecord::Base.connection_pool`).

### Issue 3 — Missing Authorization on Events CRUD (High)

**File:** `app/controllers/api/v1/events_controller.rb`, `create` action

The `create` action allows any authenticated user (including attendees) to create events. While `update` and `destroy` are now scoped to the organizer, event creation should be restricted to users with the `organizer` role.

**How I would fix it:** Add a role check at the top of `create`:

```ruby
def create
  unless current_user.organizer?
    return render json: { error: "Only organizers can create events" }, status: :forbidden
  end
  # ... existing logic
end
```

Add tests: organizer creates event → 201, attendee creates event → 403.

## Tech Stack

- Ruby 3.2.2 / Rails 7.1
- PostgreSQL 15
- JWT authentication
- Sidekiq (background jobs)
- RSpec + FactoryBot (testing)
