# frozen_string_literal: true

module TopicListData
  module AccessQueries
    if defined?(Qsql)
      extend Qsql::Queries

      GroupIds = column "SELECT group_id FROM group_users WHERE user_id = :user_id"
      PublicCategoryIds = column "SELECT id FROM categories WHERE NOT read_restricted"
      AdminSecureCategoryIds = column "SELECT id FROM categories WHERE read_restricted ORDER BY id"

      SecureCategoryIds = column <<~SQL
        SELECT c.id
        FROM categories c
        WHERE c.id IN (
          SELECT cg.category_id FROM category_groups cg
          WHERE cg.group_id = :logged_in
          UNION
          SELECT cg.category_id FROM category_groups cg
          JOIN groups g ON g.id = cg.group_id
          JOIN group_users gu ON gu.group_id = g.id AND gu.user_id = :user_id
        )
        ORDER BY c.id
      SQL

      CanCreateTopic = value <<~SQL
        SELECT EXISTS (
          SELECT 1 FROM categories c
          WHERE
            /*uncategorized*/
            (
              /*staged*/
              (NOT c.read_restricted AND NOT EXISTS (
                SELECT 1 FROM category_groups WHERE category_id = c.id
              ))
              OR EXISTS (
                SELECT 1 FROM category_groups cg
                WHERE cg.category_id = c.id AND cg.permission_type = :full
                  AND (cg.group_id = :everyone OR cg.group_id = :logged_in OR cg.group_id IN (
                    SELECT group_id FROM group_users WHERE user_id = :user_id
                  ))
              )
            )
        ) AS allowed
      SQL

      CanCreateTopic.optional :uncategorized, "c.id <> :uncategorized AND"
      CanCreateTopic.optional :staged,
                              "(length(coalesce(c.email_in, '')) > 0 AND c.email_in_allow_strangers) OR"
      CanCreateTopicUncategorizedRestricted = CanCreateTopic.variant(:uncategorized)
      CanCreateTopicStaged = CanCreateTopic.variant(:staged)
      CanCreateTopicStagedUncategorizedRestricted = CanCreateTopic.variant(:staged, :uncategorized)

      ModeratedCategoryIds = column <<~SQL
        SELECT cmg.category_id
        FROM category_moderation_groups cmg
        JOIN groups g ON g.id = cmg.group_id
        JOIN group_users gu ON gu.group_id = g.id
        JOIN categories c ON c.id = cmg.category_id
        WHERE gu.user_id = :user_id
      SQL

      SpamStats = one <<~SQL
        SELECT COALESCE(SUM(rs.score), 0) AS total_spam_score,
               COUNT(DISTINCT rs.user_id) AS spam_user_count
        FROM reviewables r JOIN reviewable_scores rs ON rs.reviewable_id = r.id
        WHERE r.target_created_by_id = :user_id AND rs.reviewable_score_type = :spam_type
          AND rs.status IN (:pending, :agreed)
      SQL

      PluginValue = one <<~SQL
        SELECT type_name, value FROM plugin_store_rows WHERE plugin_name = :plugin_name AND key = :key
        LIMIT 1
      SQL
    end
  end
end
