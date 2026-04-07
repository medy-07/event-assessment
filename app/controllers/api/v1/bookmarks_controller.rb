module Api
  module V1
    class BookmarksController < ApplicationController
      before_action :set_event, only: [:create, :destroy]

      def index
        unless current_user.organizer?
          return render json: { error: "Only organizers can view bookmark counts" }, status: :forbidden
        end

        events = current_user.events.includes(:bookmarks)

        render json: events.map { |event|
          {
            event_id: event.id,
            title: event.title,
            bookmark_count: event.bookmarks.size
          }
        }
      end

      def create
        unless current_user.attendee?
          return render json: { error: "Only attendees can bookmark events" }, status: :forbidden
        end

        bookmark = current_user.bookmarks.build(event: @event)

        if bookmark.save
          render json: { id: bookmark.id, event_id: bookmark.event_id, created_at: bookmark.created_at }, status: :created
        else
          render json: { errors: bookmark.errors.full_messages }, status: :unprocessable_entity
        end
      end

      def destroy
        unless current_user.attendee?
          return render json: { error: "Only attendees can remove bookmarks" }, status: :forbidden
        end

        bookmark = current_user.bookmarks.find_by(id: params[:id], event_id: @event.id)

        if bookmark.nil?
          return render json: { error: "Bookmark not found" }, status: :not_found
        end

        bookmark.destroy
        head :no_content
      end

      private

      def set_event
        @event = Event.find(params[:event_id])
      end
    end
  end
end
