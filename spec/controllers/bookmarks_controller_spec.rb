require "rails_helper"

RSpec.describe Api::V1::BookmarksController, type: :request do
  let(:organizer) { create(:user, :organizer) }
  let(:attendee) { create(:user) }
  let(:other_attendee) { create(:user) }
  let(:event) { create(:event, user: organizer, status: "published", starts_at: 1.week.from_now, ends_at: 1.week.from_now + 3.hours) }

  def auth_headers(user)
    token = user.generate_jwt
    { "Authorization" => "Bearer #{token}" }
  end

  describe "POST /api/v1/events/:event_id/bookmarks" do
    it "allows an attendee to bookmark an event" do
      post "/api/v1/events/#{event.id}/bookmarks", headers: auth_headers(attendee)

      expect(response).to have_http_status(:created)
      data = JSON.parse(response.body)
      expect(data["event_id"]).to eq(event.id)
    end

    it "returns 422 when attendee bookmarks the same event twice" do
      create(:bookmark, user: attendee, event: event)

      post "/api/v1/events/#{event.id}/bookmarks", headers: auth_headers(attendee)

      expect(response).to have_http_status(:unprocessable_entity)
      data = JSON.parse(response.body)
      expect(data["errors"]).to include("Event already bookmarked")
    end

    it "returns 403 when an organizer tries to bookmark" do
      post "/api/v1/events/#{event.id}/bookmarks", headers: auth_headers(organizer)

      expect(response).to have_http_status(:forbidden)
    end

    it "returns 401 when unauthenticated" do
      post "/api/v1/events/#{event.id}/bookmarks"

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "DELETE /api/v1/events/:event_id/bookmarks/:id" do
    it "allows an attendee to remove their own bookmark" do
      bookmark = create(:bookmark, user: attendee, event: event)

      delete "/api/v1/events/#{event.id}/bookmarks/#{bookmark.id}", headers: auth_headers(attendee)

      expect(response).to have_http_status(:no_content)
      expect(Bookmark.find_by(id: bookmark.id)).to be_nil
    end

    it "returns 404 when attendee tries to remove another user's bookmark" do
      bookmark = create(:bookmark, user: other_attendee, event: event)

      delete "/api/v1/events/#{event.id}/bookmarks/#{bookmark.id}", headers: auth_headers(attendee)

      expect(response).to have_http_status(:not_found)
      expect(Bookmark.find_by(id: bookmark.id)).to be_present
    end

    it "returns 403 when an organizer tries to remove a bookmark" do
      bookmark = create(:bookmark, user: attendee, event: event)

      delete "/api/v1/events/#{event.id}/bookmarks/#{bookmark.id}", headers: auth_headers(organizer)

      expect(response).to have_http_status(:forbidden)
    end

    it "returns 401 when unauthenticated" do
      bookmark = create(:bookmark, user: attendee, event: event)

      delete "/api/v1/events/#{event.id}/bookmarks/#{bookmark.id}"

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /api/v1/bookmarks" do
    it "returns bookmark counts for the organizer's own events" do
      create_list(:bookmark, 3, event: event)
      other_event = create(:event, user: organizer, status: "published",
                           starts_at: 2.weeks.from_now, ends_at: 2.weeks.from_now + 3.hours)
      create(:bookmark, event: other_event)

      get "/api/v1/bookmarks", headers: auth_headers(organizer)

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body)
      expect(data.length).to eq(2)

      event_entry = data.find { |e| e["event_id"] == event.id }
      expect(event_entry["bookmark_count"]).to eq(3)

      other_entry = data.find { |e| e["event_id"] == other_event.id }
      expect(other_entry["bookmark_count"]).to eq(1)
    end

    it "does not include events from other organizers" do
      other_organizer = create(:user, :organizer)
      other_event = create(:event, user: other_organizer, status: "published",
                           starts_at: 2.weeks.from_now, ends_at: 2.weeks.from_now + 3.hours)
      create(:bookmark, event: other_event)
      create(:bookmark, event: event)

      get "/api/v1/bookmarks", headers: auth_headers(organizer)

      data = JSON.parse(response.body)
      event_ids = data.map { |e| e["event_id"] }
      expect(event_ids).to include(event.id)
      expect(event_ids).not_to include(other_event.id)
    end

    it "returns 403 when an attendee tries to view bookmark counts" do
      get "/api/v1/bookmarks", headers: auth_headers(attendee)

      expect(response).to have_http_status(:forbidden)
    end

    it "returns 401 when unauthenticated" do
      get "/api/v1/bookmarks"

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
