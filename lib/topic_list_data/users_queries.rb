# frozen_string_literal: true

module TopicListData
  module UsersQueries
    extend Qsql::Queries

    Posters = many(<<~SQL).index_by(:id).skip_if_empty(:ids)
      SELECT id, username, name, uploaded_avatar_id, primary_group_id, flair_group_id,
             admin, moderator, trust_level
      FROM users WHERE id = ANY(:ids)
    SQL

    PosterGroups = many(<<~SQL).index_by(:id).skip_if_empty(:ids)
      SELECT id, name, flair_icon, flair_upload_id, flair_bg_color, flair_color
      FROM groups WHERE id = ANY(:ids)
    SQL
  end
end
