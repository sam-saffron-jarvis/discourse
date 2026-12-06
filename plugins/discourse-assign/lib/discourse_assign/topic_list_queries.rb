# frozen_string_literal: true

module DiscourseAssign
  module TopicListQueries
    if defined?(Qsql)
      extend Qsql::Queries

      CategoryAssignGroups = tuples <<~SQL
        SELECT DISTINCT ON (category_id) category_id, value
        FROM category_custom_fields
        WHERE name = :name AND category_id = ANY(:category_ids)
        ORDER BY category_id, id
      SQL

      Assignments = many <<~SQL
        SELECT a.topic_id, a.target_id, a.target_type, a.assigned_to_id, a.assigned_to_type,
               a.status, p.post_number, (u.id IS NOT NULL OR g.id IS NOT NULL) AS assignee_exists,
               COALESCE(u.name, g.name) AS name, u.username, u.uploaded_avatar_id,
               g.flair_bg_color, g.flair_color, g.flair_icon, g.flair_upload_id
        FROM assignments a
        LEFT JOIN posts p ON a.target_type = 'Post' AND p.id = a.target_id AND p.deleted_at IS NULL
        LEFT JOIN users u ON a.assigned_to_type = 'User' AND u.id = a.assigned_to_id
        LEFT JOIN groups g ON a.assigned_to_type = 'Group' AND g.id = a.assigned_to_id
        WHERE a.active AND a.topic_id = ANY(:topic_ids)
        ORDER BY a.id
      SQL
    end
  end
end
