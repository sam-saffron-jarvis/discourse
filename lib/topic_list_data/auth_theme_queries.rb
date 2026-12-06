# frozen_string_literal: true

module TopicListData
  module AuthThemeQueries
    if defined?(Qsql)
      extend Qsql::Queries

      ThemeIds = column "SELECT id FROM themes"
      ParentThemeIds = column "SELECT id FROM themes WHERE NOT component"
      UserThemeIds = column "SELECT id FROM themes WHERE user_selectable OR id = :default_id"

      ThemeComponents = column <<~SQL
        SELECT child_theme_id FROM child_themes WHERE parent_theme_id = :parent_id
      SQL

      AllowedRemoteThemeIds = column <<~SQL
        SELECT t.id FROM themes t JOIN remote_themes r ON r.id = t.remote_theme_id
        WHERE r.remote_url = ANY(:urls)
      SQL

      ThemeAvailability = many <<~SQL
        SELECT t.id, t.enabled, r.minimum_discourse_version, r.maximum_discourse_version
        FROM themes t LEFT JOIN remote_themes r ON r.id = t.remote_theme_id
        WHERE t.id = ANY(:ids)
      SQL

      ThumbnailSizes = column <<~SQL
        SELECT topic_thumbnail_sizes FROM theme_modifier_sets
        WHERE theme_id = ANY(:ids) AND topic_thumbnail_sizes IS NOT NULL
      SQL

      SerializeExcerpts = value <<~SQL
        SELECT EXISTS (
          SELECT 1 FROM theme_modifier_sets WHERE theme_id = ANY(:ids) AND serialize_topic_excerpts
        ) AS enabled
      SQL

      SerializeOpLikesData = value <<~SQL
        SELECT EXISTS (
          SELECT 1 FROM theme_modifier_sets WHERE theme_id = ANY(:ids) AND serialize_topic_op_likes_data
        ) AS enabled
      SQL

      SerializeIsHot = value <<~SQL
        SELECT EXISTS (
          SELECT 1 FROM theme_modifier_sets WHERE theme_id = ANY(:ids) AND serialize_topic_is_hot
        ) AS enabled
      SQL
    end
  end
end
