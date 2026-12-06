# frozen_string_literal: true

module TopicListData
  module UsersQueries
    if defined?(Qsql)
      extend Qsql::Queries

      Posters = many <<~SQL
        SELECT id, username, name, uploaded_avatar_id, primary_group_id, flair_group_id,
               admin, moderator, trust_level
        FROM users WHERE id = ANY(:ids)
      SQL

      PosterGroups = many <<~SQL
        SELECT id, name, flair_icon, flair_upload_id, flair_bg_color, flair_color
        FROM groups WHERE id = ANY(:ids)
      SQL
    end
  end
end
