require "rails_helper"

RSpec.describe Bookmark, type: :model do
  describe "associations" do
    it { should belong_to(:user) }
    it { should belong_to(:event) }
  end

  describe "validations" do
    subject { create(:bookmark) }

    it { should validate_uniqueness_of(:event_id).scoped_to(:user_id).with_message("already bookmarked") }
  end

  describe "uniqueness constraint" do
    it "prevents a user from bookmarking the same event twice" do
      user = create(:user)
      event = create(:event)
      create(:bookmark, user: user, event: event)

      duplicate = Bookmark.new(user: user, event: event)
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:event_id]).to include("already bookmarked")
    end

    it "allows different users to bookmark the same event" do
      event = create(:event)
      create(:bookmark, user: create(:user), event: event)

      bookmark = Bookmark.new(user: create(:user), event: event)
      expect(bookmark).to be_valid
    end

    it "allows the same user to bookmark different events" do
      user = create(:user)
      create(:bookmark, user: user, event: create(:event))

      bookmark = Bookmark.new(user: user, event: create(:event))
      expect(bookmark).to be_valid
    end
  end
end
