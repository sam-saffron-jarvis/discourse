# frozen_string_literal: true

module TopicListData
  module TagsQueries
    if defined?(Qsql)
      extend Qsql::Queries

      fragment :group_visibility, <<~SQL
        NOT EXISTS (
          SELECT 1 FROM tag_group_memberships tgm
          JOIN tag_group_permissions tgp ON tgp.tag_group_id = tgm.tag_group_id
          WHERE tgm.tag_id = t.id
        ) OR EXISTS (
          SELECT 1 FROM tag_group_memberships tgm
          JOIN tag_group_permissions tgp ON tgp.tag_group_id = tgm.tag_group_id
          WHERE tgm.tag_id = t.id AND tgp.group_id = ANY(:group_ids)
        )
      SQL

      fragment :category_visibility, <<~SQL
        NOT EXISTS (SELECT 1 FROM category_tags ct WHERE ct.tag_id = t.id)
          AND NOT EXISTS (
            SELECT 1 FROM tag_group_memberships tgm
            JOIN category_tag_groups ctg ON ctg.tag_group_id = tgm.tag_group_id
            WHERE tgm.tag_id = t.id
          ) OR EXISTS (
            SELECT 1 FROM category_tags ct WHERE ct.tag_id = t.id AND ct.category_id = ANY(:category_ids)
          ) OR EXISTS (
            SELECT 1 FROM tag_group_memberships tgm
            JOIN category_tag_groups ctg ON ctg.tag_group_id = tgm.tag_group_id
            WHERE tgm.tag_id = t.id AND ctg.category_id = ANY(:category_ids)
          )
      SQL

      fragment :visibility, "({group_visibility}) AND ({category_visibility})"

      AllTagIds = column "SELECT id FROM tags"
      VisibleTagIds = column "SELECT t.id FROM tags t WHERE {visibility}"
      HiddenTagNames = column "SELECT t.name FROM tags t WHERE NOT ({group_visibility})"

      TopTags = many <<~SQL
        SELECT t.id, t.name, t.slug, t.locale, SUM(stats.topic_count) AS sum_topic_count
        FROM category_tag_stats stats
        JOIN tags t ON stats.tag_id = t.id AND stats.topic_count > 0
        WHERE stats.category_id = ANY(:scope_category_ids) AND t.target_tag_id IS NULL
        /*visibility_filter*/
        GROUP BY t.id
        ORDER BY sum_topic_count DESC, t.name ASC
        LIMIT :limit
      SQL

      TopTags.optional :visibility_filter, "AND {visibility}"
      TopVisibleTags = TopTags.variant(:visibility_filter)

      Localizations = many <<~SQL
        SELECT tag_id, locale, name FROM tag_localizations
        WHERE tag_id = ANY(:tag_ids)
      SQL
    end
  end
end
