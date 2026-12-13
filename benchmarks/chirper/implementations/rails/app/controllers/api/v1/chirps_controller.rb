module Api
  module V1
    class ChirpsController < ApplicationController
      JSON_OPTIONS = {
        only: %i[id text author_id created_at updated_at],
        include: { author: { only: %i[id username created_at updated_at] } }
      }.freeze

      def index
        chirps = Chirp.includes(:author).order(id: :desc).page(params[:page]).per(50)

        render json: {
          data: chirps.as_json(JSON_OPTIONS),
          current_page: chirps.current_page,
          total_pages: chirps.total_pages,
          total_count: chirps.total_count,
          next_page_url: chirps.next_page && api_v1_chirps_path(page: chirps.next_page),
          prev_page_url: chirps.prev_page && api_v1_chirps_path(page: chirps.prev_page)
        }
      end

      def show
        chirp = Chirp.includes(:author).find(params[:id])
        render json: chirp, **JSON_OPTIONS
      end
    end
  end
end
