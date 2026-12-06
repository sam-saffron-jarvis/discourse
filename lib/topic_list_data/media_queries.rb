# frozen_string_literal: true

module TopicListData
  module MediaQueries
    extend Qsql::Queries

    Uploads = many(<<~SQL).index_by(:id).skip_if_empty(:ids)
      SELECT id, url, width, height, filesize, secure
      FROM uploads WHERE id = ANY(:ids)
    SQL

    Thumbnails = many(<<~SQL).group_by(:upload_id).skip_if_empty(:ids)
      SELECT id, upload_id, optimized_image_id, max_width, max_height
      FROM topic_thumbnails WHERE upload_id = ANY(:ids)
    SQL

    OptimizedImages = many(<<~SQL).index_by(:id).skip_if_empty(:ids)
      SELECT id, url, width, height, upload_id, extension FROM optimized_images WHERE id = ANY(:ids)
    SQL
  end
end
