# frozen_string_literal: true

module TopicListData
  module MediaQueries
    extend Qsql::Queries

    Uploads = many <<~SQL
      SELECT id, url, width, height, thumbnail_width, thumbnail_height, secure, animated, extension
      FROM uploads WHERE id = ANY(:ids)
    SQL

    Thumbnails = many <<~SQL
      SELECT id, upload_id, optimized_image_id, max_width, max_height
      FROM topic_thumbnails WHERE upload_id = ANY(:ids)
    SQL

    OptimizedImages = many <<~SQL
      SELECT id, url, width, height, upload_id, extension FROM optimized_images WHERE id = ANY(:ids)
    SQL
  end
end
