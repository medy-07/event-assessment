require "rails_helper"

RSpec.describe Api::V1::EventsController, type: :request do
  let(:organizer) { create(:user, :organizer) }
  let(:attendee) { create(:user) }

  def auth_headers(user)
    token = user.generate_jwt
    { "Authorization" => "Bearer #{token}" }
  end

  describe "GET /api/v1/events" do
    it "returns published upcoming events" do
      create(:event, status: "published", starts_at: 1.week.from_now, ends_at: 1.week.from_now + 3.hours)
      create(:event, status: "draft", starts_at: 2.weeks.from_now, ends_at: 2.weeks.from_now + 3.hours)

      get "/api/v1/events"

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body)
      expect(data.length).to eq(1)
    end

    context "SQL injection prevention" do
      let!(:event) do
        create(:event, title: "Ruby Conference", status: "published",
               starts_at: 1.week.from_now, ends_at: 1.week.from_now + 3.hours)
      end
      let!(:draft_event) do
        create(:event, title: "Secret Draft", status: "draft",
               starts_at: 2.weeks.from_now, ends_at: 2.weeks.from_now + 3.hours)
      end

      it "does not return non-published events when given a SQL injection payload" do
        get "/api/v1/events", params: { search: "' OR 1=1) --" }

        expect(response).to have_http_status(:ok)
        data = JSON.parse(response.body)
        titles = data.map { |e| e["title"] }
        expect(titles).not_to include("Secret Draft")
      end

      it "treats SQL metacharacters as literal search text" do
        get "/api/v1/events", params: { search: "' OR 1=1) --" }

        expect(response).to have_http_status(:ok)
        data = JSON.parse(response.body)
        expect(data).to be_empty
      end

      it "still returns legitimate search results" do
        get "/api/v1/events", params: { search: "Ruby" }

        expect(response).to have_http_status(:ok)
        data = JSON.parse(response.body)
        expect(data.length).to eq(1)
        expect(data.first["title"]).to eq("Ruby Conference")
      end
    end

    context "N+1 query prevention" do
      it "eager-loads users and ticket_tiers" do
        3.times do
          event = create(:event, status: "published",
                         starts_at: 1.week.from_now, ends_at: 1.week.from_now + 3.hours)
          create(:ticket_tier, event: event)
        end

        query_count = 0
        counter = lambda { |_name, _start, _finish, _id, payload|
          query_count += 1 unless payload[:name] == "SCHEMA" || payload[:sql].include?("SAVEPOINT")
        }

        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
          get "/api/v1/events"
        end

        # With eager loading: 1 (events) + 1 (users) + 1 (ticket_tiers) = 3 core queries
        # Without: 1 + 3 + 3 = 7 queries minimum
        expect(query_count).to be <= 5
      end
    end

    context "pagination" do
      before do
        5.times do |i|
          create(:event, title: "Event #{i}", status: "published",
                 starts_at: (i + 1).weeks.from_now,
                 ends_at: (i + 1).weeks.from_now + 3.hours)
        end
      end

      it "limits results with the limit parameter" do
        get "/api/v1/events", params: { limit: 2 }

        data = JSON.parse(response.body)
        expect(data.length).to eq(2)
      end

      it "offsets results with the offset parameter" do
        get "/api/v1/events", params: { limit: 2, offset: 0 }
        first_page = JSON.parse(response.body)

        get "/api/v1/events", params: { limit: 2, offset: 2 }
        second_page = JSON.parse(response.body)

        first_ids = first_page.map { |e| e["id"] }
        second_ids = second_page.map { |e| e["id"] }
        expect(first_ids & second_ids).to be_empty
      end

      it "returns different pages with different offsets" do
        get "/api/v1/events", params: { limit: 3, offset: 0 }
        page1 = JSON.parse(response.body)

        get "/api/v1/events", params: { limit: 3, offset: 3 }
        page2 = JSON.parse(response.body)

        expect(page1.length).to eq(3)
        expect(page2.length).to eq(2)
      end
    end
  end

  describe "POST /api/v1/events" do
    it "creates an event" do
      event_params = {
        event: {
          title: "Test Event",
          description: "A test event",
          venue: "Test Venue, Mumbai",
          starts_at: 1.week.from_now,
          ends_at: 1.week.from_now + 3.hours,
          category: "conference"
        }
      }

      post "/api/v1/events", params: event_params, headers: auth_headers(attendee)

      expect(response).to have_http_status(:created)
    end
  end

  describe "PUT /api/v1/events/:id" do
    it "updates an event" do
      event = create(:event, user: organizer)

      put "/api/v1/events/#{event.id}",
        params: { event: { title: "Updated Title" } },
        headers: auth_headers(organizer)

      expect(response).to have_http_status(:ok)
    end
  end

  describe "DELETE /api/v1/events/:id" do
    it "deletes an event" do
      event = create(:event, user: organizer)

      delete "/api/v1/events/#{event.id}", headers: auth_headers(organizer)

      expect(response).to have_http_status(:no_content)
    end
  end
end
